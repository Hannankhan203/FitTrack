import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/fit_track_animated_progress.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../../profile/domain/fitness_profile.dart';
import '../../profile/domain/personal_profile.dart';
import '../../profile/domain/profile_data_repositories.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/domain/profile_values.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../../weight/domain/weight_record.dart';
import '../../weight/domain/weight_repository.dart';
import '../../weight/domain/weight_values.dart';
import '../../weight/presentation/weight_repository_scope.dart';
import '../data/local_daily_step_activity_store.dart';
import '../data/local_step_checkpoint_store.dart';
import '../data/local_step_sync_queue_store.dart';
import '../domain/daily_step_activity.dart';
import '../domain/daily_step_checkpoint.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import '../domain/pending_step_sync_batch.dart';
import '../domain/step_checkpoint_store.dart';
import '../domain/step_goal.dart';
import '../domain/step_goal_history_entry.dart';
import '../domain/step_goal_progress.dart';
import '../domain/step_goal_streak.dart';
import '../domain/step_metrics_estimator.dart';
import '../domain/step_notification_service.dart';
import '../domain/step_sync_diagnostics.dart';
import '../domain/step_sync_queue_store.dart';
import '../domain/step_tracking_models.dart';
import 'automatic_step_tracker_controller.dart';
import 'automatic_step_tracker_scope.dart';
import 'daily_steps_activity_chart.dart';
import 'daily_steps_history_page.dart';
import 'daily_steps_record_form_page.dart';
import 'daily_steps_repository_scope.dart';
import 'daily_steps_streak_card.dart';
import 'step_formatters.dart';
import 'step_goal_form_page.dart';
import 'step_notification_coordinator.dart';
import 'step_notification_coordinator_scope.dart';

class DailyStepsPage extends StatefulWidget {
  const DailyStepsPage({
    this.repository,
    this.trackingController,
    this.notificationCoordinator,
    this.checkpointStore,
    this.syncQueueStore,
    this.activityStore,
    this.visible = true,
    super.key,
  });

  final DailyStepsRepository? repository;
  final AutomaticStepTrackerController? trackingController;
  final StepNotificationCoordinator? notificationCoordinator;
  final StepCheckpointStore? checkpointStore;
  final StepSyncQueueStore? syncQueueStore;
  final LocalDailyStepActivityStore? activityStore;
  final bool visible;

  @override
  State<DailyStepsPage> createState() => _DailyStepsPageState();
}

class _DailyStepsPageState extends State<DailyStepsPage>
    with WidgetsBindingObserver {
  DailyStepsRepository? _repository;
  ProfileDataRepositories? _profileRepositories;
  WeightRepositories? _weightRepositories;
  AuthSessionController? _sessionController;
  AutomaticStepTrackerController? _trackingController;
  StepNotificationCoordinator? _notificationCoordinator;
  DailyStepRecord? _record;
  StepGoal? _goal;
  List<DailyStepRecord> _streakRecords = const <DailyStepRecord>[];
  List<StepGoalHistoryEntry> _goalHistory = const <StepGoalHistoryEntry>[];
  bool _streakHistoryPartial = false;
  bool _streakHistoryUnavailable = false;
  DailyStepActivity? _loadedActivity;
  double? _heightCm;
  double? _resolvedWeightKg;
  MeasurementSystem _measurementUnit = MeasurementSystem.metric;
  String? _knownOwner;
  String? _dataOwner;
  DateTime? _loadedDate;
  bool _isOfflineFallback = false;
  int? _offlineLocalSteps;
  DateTime? _offlineLocalUpdatedAt;
  String? _offlineLocalSourceLabel;
  bool _loading = true;
  String? _error;
  int _request = 0;
  int _metricsRequest = 0;
  StepCheckpointStore? _defaultCheckpointStore;
  StepSyncQueueStore? _defaultSyncQueueStore;
  LocalDailyStepActivityStore? _defaultActivityStore;

  DateTime? _renderedDate;
  double? _renderedSteps;
  double? _renderedVisualProgress;
  double? _renderedAchievedPercent;
  double? _renderedRemainingSteps;
  Color? _renderedProgressColor;
  bool? _renderedHasGoal;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static bool _sameOwner(String? left, String? right) {
    if (left == null && right == null) return true;
    if (left == null || right == null) return false;
    return left.toLowerCase() == right.toLowerCase();
  }

  String? _resolveOwner() {
    final session = _sessionController;
    if (session != null) {
      final hasSessionIdentity =
          session.status == AuthSessionStatus.authenticated ||
          (session.status == AuthSessionStatus.unavailable &&
              session.userId != null);
      return hasSessionIdentity ? session.userId : null;
    }
    return _profileRepositories?.profile.currentUserId ??
        _profileRepositories?.fitnessProfile.currentUserId ??
        _weightRepositories?.currentUserId;
  }

  void _clearAccountState() {
    _request++;
    _metricsRequest++;
    _record = null;
    _goal = null;
    _streakRecords = const <DailyStepRecord>[];
    _goalHistory = const <StepGoalHistoryEntry>[];
    _streakHistoryPartial = false;
    _streakHistoryUnavailable = false;
    _loadedActivity = null;
    _heightCm = null;
    _resolvedWeightKg = null;
    _measurementUnit = MeasurementSystem.metric;
    _metricsOwner = null;
    _dataOwner = null;
    _loadedDate = null;
    _isOfflineFallback = false;
    _offlineLocalSteps = null;
    _offlineLocalUpdatedAt = null;
    _offlineLocalSourceLabel = null;
    _error = null;
    _clearMotionBaselines();
  }

  void _clearMotionBaselines() {
    _renderedDate = null;
    _renderedSteps = null;
    _renderedVisualProgress = null;
    _renderedAchievedPercent = null;
    _renderedRemainingSteps = null;
    _renderedProgressColor = null;
    _renderedHasGoal = null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextRepository =
        widget.repository ?? DailyStepsRepositoryScope.maybeOf(context);
    final nextProfileRepositories = ProfileRepositoryScope.maybeOf(context);
    final nextWeightRepositories = WeightRepositoryScope.maybeOf(context);
    final nextSessionController = AuthRepositoryScope.maybeControllerOf(
      context,
    );

    final repositoryChanged =
        _request > 0 && !identical(_repository, nextRepository);
    final metricsScopeChanged =
        !identical(_profileRepositories, nextProfileRepositories) ||
        !identical(_weightRepositories, nextWeightRepositories);

    _repository = nextRepository;
    _profileRepositories = nextProfileRepositories;
    _weightRepositories = nextWeightRepositories;

    if (!identical(_sessionController, nextSessionController)) {
      _sessionController?.removeListener(_handleAuthChanged);
      _sessionController = nextSessionController;
      _sessionController?.addListener(_handleAuthChanged);
    }

    final nextTracker =
        widget.trackingController ?? AutomaticStepTrackerScope.maybeOf(context);
    if (!identical(_trackingController, nextTracker)) {
      _trackingController?.removeListener(_handleTrackingChanged);
      _trackingController = nextTracker;
      _trackingController?.addListener(_handleTrackingChanged);
    }
    final nextNotificationCoordinator =
        widget.notificationCoordinator ??
        StepNotificationCoordinatorScope.maybeOf(context);
    if (!identical(_notificationCoordinator, nextNotificationCoordinator)) {
      _notificationCoordinator?.removeListener(_handleTrackingChanged);
      _notificationCoordinator = nextNotificationCoordinator;
      _notificationCoordinator?.addListener(_handleTrackingChanged);
    }

    final nextOwner = _resolveOwner();
    final ownerChanged = _request > 0 && !_sameOwner(_knownOwner, nextOwner);
    _knownOwner = nextOwner;

    if (_request == 0 || repositoryChanged || ownerChanged) {
      if (repositoryChanged || ownerChanged) {
        _clearAccountState();
      }
      _load();
    } else if (metricsScopeChanged) {
      _metricsRequest++;
      _heightCm = null;
      _resolvedWeightKg = null;
      _measurementUnit = MeasurementSystem.metric;
      _metricsOwner = null;
      unawaited(_loadMetrics());
    }
  }

  @override
  void didUpdateWidget(covariant DailyStepsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.repository, widget.repository)) {
      final nextRepository =
          widget.repository ?? DailyStepsRepositoryScope.maybeOf(context);
      if (!identical(_repository, nextRepository)) {
        _repository = nextRepository;
        _clearAccountState();
        unawaited(_load());
      }
    }
    if (!identical(oldWidget.trackingController, widget.trackingController)) {
      final nextTracker =
          widget.trackingController ??
          AutomaticStepTrackerScope.maybeOf(context);
      if (!identical(_trackingController, nextTracker)) {
        _trackingController?.removeListener(_handleTrackingChanged);
        _trackingController = nextTracker;
        _trackingController?.addListener(_handleTrackingChanged);
      }
    }
    if (!identical(
      oldWidget.notificationCoordinator,
      widget.notificationCoordinator,
    )) {
      final nextNotificationCoordinator =
          widget.notificationCoordinator ??
          StepNotificationCoordinatorScope.maybeOf(context);
      if (!identical(_notificationCoordinator, nextNotificationCoordinator)) {
        _notificationCoordinator?.removeListener(_handleTrackingChanged);
        _notificationCoordinator = nextNotificationCoordinator;
        _notificationCoordinator?.addListener(_handleTrackingChanged);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    final nextOwner = _resolveOwner();
    if (!_sameOwner(_knownOwner, nextOwner)) {
      _knownOwner = nextOwner;
      _clearAccountState();
      unawaited(_load());
      return;
    }
    if (_loadedDate != null && _today != _loadedDate) {
      _clearMotionBaselines();
      unawaited(_load());
      return;
    }
    unawaited(_loadMetrics());
  }

  @override
  void dispose() {
    _request++;
    _metricsRequest++;
    WidgetsBinding.instance.removeObserver(this);
    _sessionController?.removeListener(_handleAuthChanged);
    _notificationCoordinator?.removeListener(_handleTrackingChanged);
    _trackingController?.removeListener(_handleTrackingChanged);
    super.dispose();
  }

  void _handleAuthChanged() {
    if (!mounted) return;
    final nextOwner = _resolveOwner();
    if (_sameOwner(_knownOwner, nextOwner)) return;
    setState(() {
      _knownOwner = nextOwner;
      _clearAccountState();
      _loading = nextOwner != null && _repository != null;
      if (nextOwner == null && _sessionController != null) {
        _error = _failureMessage(DailyStepsFailureKind.unauthenticated);
      }
    });
    if (nextOwner != null) {
      unawaited(_load());
    }
  }

  void _handleTrackingChanged() {
    if (!mounted) return;
    setState(() {});
  }

  bool _preferOfflineLocalOverRecord(DateTime today, DailyStepRecord record) =>
      _isOfflineFallback &&
      _loadedDate == today &&
      _offlineLocalSteps != null &&
      record.source == StepRecordingSource.device &&
      _offlineLocalUpdatedAt != null &&
      !_offlineLocalUpdatedAt!.isBefore(record.updatedAt);

  bool _liveSnapshotMatchesOwner(AutomaticStepTrackingSnapshot? live) {
    final snapshotOwner = live?.ownerUserId;
    if (snapshotOwner == null || snapshotOwner.trim().isEmpty) return false;
    final knownOwner = _knownOwner;
    if (knownOwner != null) {
      return _sameOwner(snapshotOwner, knownOwner);
    }
    if (_sessionController != null) return false;
    final recordOwner = _record?.ownerUserId;
    if (recordOwner != null) {
      return _sameOwner(snapshotOwner, recordOwner);
    }
    return true;
  }

  int? _resolveDisplayedSteps(
    DateTime today,
    AutomaticStepTrackingSnapshot? live,
  ) {
    final record = _record;
    final todayCarrier = stepsCalendarDate(today);
    final liveMatchesToday =
        live != null &&
        _liveSnapshotMatchesOwner(live) &&
        live.activeDate == todayCarrier &&
        live.todaySteps != null;
    if (!liveMatchesToday) {
      if (record != null) {
        return _preferOfflineLocalOverRecord(today, record)
            ? _offlineLocalSteps
            : record.stepCount;
      }
      if (_isOfflineFallback && _loadedDate == today) {
        return _offlineLocalSteps;
      }
      return null;
    }
    if (record == null) {
      if (_isOfflineFallback &&
          _loadedDate == today &&
          _offlineLocalSteps != null) {
        final liveIsNewer =
            live.isEnabled &&
            live.checkpointUpdatedAt != null &&
            (_offlineLocalUpdatedAt == null ||
                !live.checkpointUpdatedAt!.isBefore(_offlineLocalUpdatedAt!));
        return liveIsNewer ? live.todaySteps : _offlineLocalSteps;
      }
      return live.isEnabled &&
              live.todaySteps! > 0 &&
              (!live.isManualBaseline || live.lastSyncedUpdatedAt == null)
          ? live.todaySteps
          : null;
    }
    if (record.source == StepRecordingSource.manual) {
      final incrementedAfterManual =
          live.manualBaselineUpdatedAt != null &&
          live.manualBaselineUpdatedAt!.isAtSameMomentAs(record.updatedAt) &&
          live.todaySteps != record.stepCount;
      return incrementedAfterManual ? live.todaySteps : record.stepCount;
    }
    if (record.source == StepRecordingSource.device) {
      final isFresh =
          live.checkpointUpdatedAt != null &&
          !live.checkpointUpdatedAt!.isBefore(record.updatedAt) &&
          (live.lastSyncedUpdatedAt == null ||
              !record.updatedAt.isAfter(live.lastSyncedUpdatedAt!));
      if (isFresh) return live.todaySteps;
      if (_preferOfflineLocalOverRecord(today, record)) {
        return _offlineLocalSteps;
      }
      return record.stepCount;
    }
    return record.stepCount;
  }

  String? _resolveDisplayedSourceLabel(
    DateTime today,
    AutomaticStepTrackingSnapshot? live,
  ) {
    final record = _record;
    if (record == null) {
      if (_isOfflineFallback &&
          _loadedDate == today &&
          _offlineLocalSteps != null) {
        return _offlineLocalSourceLabel ?? 'Saved on device · Offline';
      }
      if (live != null &&
          _liveSnapshotMatchesOwner(live) &&
          live.activeDate == stepsCalendarDate(today) &&
          live.isEnabled &&
          live.todaySteps != null &&
          live.todaySteps! > 0 &&
          (!live.isManualBaseline || live.lastSyncedUpdatedAt == null)) {
        return 'Automatic device tracking';
      }
      return null;
    }
    if (_preferOfflineLocalOverRecord(today, record)) {
      return _offlineLocalSourceLabel ?? 'Saved on device · Offline';
    }
    if (record.source == StepRecordingSource.manual) {
      final incrementedAfterManual =
          live != null &&
          _liveSnapshotMatchesOwner(live) &&
          live.activeDate == stepsCalendarDate(today) &&
          live.manualBaselineUpdatedAt != null &&
          live.manualBaselineUpdatedAt!.isAtSameMomentAs(record.updatedAt) &&
          live.todaySteps != null &&
          live.todaySteps != record.stepCount;
      return incrementedAfterManual
          ? 'Automatic tracking from manual baseline'
          : 'Manual entry';
    }
    return switch (record.source) {
      StepRecordingSource.device => 'Automatic device tracking',
      StepRecordingSource.healthIntegration => 'Health integration',
      StepRecordingSource.manual => 'Manual entry',
    };
  }

  double? _validatedWeightKg(double? value) {
    if (value == null) return null;
    try {
      return validateWeightKg(value, 'weight_kg');
    } on WeightValidationException {
      return null;
    }
  }

  String? _metricsOwner;

  static bool _isTransientProfileFailure(ProfileFailureKind kind) =>
      kind == ProfileFailureKind.unavailable ||
      kind == ProfileFailureKind.unexpected;

  static bool _isTransientWeightFailure(WeightFailureKind kind) =>
      kind == WeightFailureKind.unavailable ||
      kind == WeightFailureKind.unexpected;

  Future<void> _loadMetrics() async {
    final request = ++_metricsRequest;
    final owner = _resolveOwner();
    final profileRepos = _profileRepositories;
    final weightRepos = _weightRepositories;
    if (owner == null || (profileRepos == null && weightRepos == null)) {
      if (!mounted || request != _metricsRequest) return;
      _metricsOwner = null;
      if (_heightCm != null ||
          _resolvedWeightKg != null ||
          _measurementUnit != MeasurementSystem.metric) {
        setState(() {
          _heightCm = null;
          _resolvedWeightKg = null;
          _measurementUnit = MeasurementSystem.metric;
        });
      }
      return;
    }

    final profileRepo = profileRepos?.profile;
    final fitnessRepo = profileRepos?.fitnessProfile;
    final weightRecordRepo = weightRepos?.records;

    final canReadProfile =
        profileRepo != null &&
        (profileRepo.currentUserId == null ||
            _sameOwner(profileRepo.currentUserId, owner));
    final canReadFitness =
        fitnessRepo != null &&
        (fitnessRepo.currentUserId == null ||
            _sameOwner(fitnessRepo.currentUserId, owner));
    final weightOwnerMismatchBeforeRead =
        weightRepos?.currentUserId != null &&
        !_sameOwner(weightRepos?.currentUserId, owner);
    final canReadWeight =
        weightRecordRepo != null && !weightOwnerMismatchBeforeRead;

    Future<({PersonalProfile? profile, bool transientFailure})>
    readPersonalProfile() async {
      final repo = profileRepo;
      if (repo == null || !canReadProfile) {
        return (profile: null, transientFailure: false);
      }
      try {
        final result = await repo.loadCurrentProfile();
        if (request != _metricsRequest ||
            !_sameOwner(_resolveOwner(), owner) ||
            (repo.currentUserId != null &&
                !_sameOwner(repo.currentUserId, owner))) {
          return (profile: null, transientFailure: false);
        }
        switch (result) {
          case ProfileDataSuccess<PersonalProfile?>(:final value):
            if (value != null && !_sameOwner(value.userId, owner)) {
              return (profile: null, transientFailure: false);
            }
            return (profile: value, transientFailure: false);
          case ProfileDataFailure<PersonalProfile?>(:final kind):
            return (
              profile: null,
              transientFailure: _isTransientProfileFailure(kind),
            );
        }
      } on Object {
        return (profile: null, transientFailure: true);
      }
    }

    Future<({FitnessProfile? profile, bool transientFailure})>
    readFitnessProfile() async {
      final repo = fitnessRepo;
      if (repo == null || !canReadFitness) {
        return (profile: null, transientFailure: false);
      }
      try {
        final result = await repo.loadCurrentFitnessProfile();
        if (request != _metricsRequest ||
            !_sameOwner(_resolveOwner(), owner) ||
            (repo.currentUserId != null &&
                !_sameOwner(repo.currentUserId, owner))) {
          return (profile: null, transientFailure: false);
        }
        switch (result) {
          case ProfileDataSuccess<FitnessProfile?>(:final value):
            if (value != null && !_sameOwner(value.userId, owner)) {
              return (profile: null, transientFailure: false);
            }
            return (profile: value, transientFailure: false);
          case ProfileDataFailure<FitnessProfile?>(:final kind):
            return (
              profile: null,
              transientFailure: _isTransientProfileFailure(kind),
            );
        }
      } on Object {
        return (profile: null, transientFailure: true);
      }
    }

    Future<({WeightRecord? record, bool blocked, bool transientFailure})>
    readLatestWeight() async {
      final repo = weightRecordRepo;
      if (weightOwnerMismatchBeforeRead) {
        return (record: null, blocked: true, transientFailure: false);
      }
      if (repo == null || !canReadWeight) {
        return (record: null, blocked: false, transientFailure: false);
      }
      try {
        final result = await repo.getLatest();
        if (request != _metricsRequest || !_sameOwner(_resolveOwner(), owner)) {
          return (record: null, blocked: false, transientFailure: false);
        }
        if (weightRepos?.currentUserId != null &&
            !_sameOwner(weightRepos?.currentUserId, owner)) {
          return (record: null, blocked: true, transientFailure: false);
        }
        switch (result) {
          case WeightSuccess<WeightRecord?>(:final value):
            if (value != null && !_sameOwner(value.ownerUserId, owner)) {
              return (record: null, blocked: true, transientFailure: false);
            }
            return (record: value, blocked: false, transientFailure: false);
          case WeightFailure<WeightRecord?>(:final kind):
            final blocked =
                kind == WeightFailureKind.unauthenticated ||
                kind == WeightFailureKind.ownershipMismatch;
            return (
              record: null,
              blocked: blocked,
              transientFailure: !blocked && _isTransientWeightFailure(kind),
            );
        }
      } on Object {
        return (record: null, blocked: false, transientFailure: true);
      }
    }

    final results = await Future.wait<Object?>([
      readPersonalProfile(),
      readFitnessProfile(),
      readLatestWeight(),
    ]);

    if (!mounted || request != _metricsRequest) return;
    if (!_sameOwner(_resolveOwner(), owner) ||
        !_sameOwner(_knownOwner, owner)) {
      return;
    }

    final personalRead =
        results[0] as ({PersonalProfile? profile, bool transientFailure});
    final fitnessRead =
        results[1] as ({FitnessProfile? profile, bool transientFailure});
    final weightRead =
        results[2]
            as ({WeightRecord? record, bool blocked, bool transientFailure});

    final hasPriorForOwner = _sameOwner(_metricsOwner, owner);
    final priorHeightCm = hasPriorForOwner ? _heightCm : null;
    final priorUnit = hasPriorForOwner
        ? _measurementUnit
        : MeasurementSystem.metric;
    final priorWeightKg = hasPriorForOwner ? _resolvedWeightKg : null;

    final nextHeightCm = personalRead.transientFailure
        ? priorHeightCm
        : personalRead.profile?.heightCm;
    final nextUnit = personalRead.transientFailure
        ? priorUnit
        : (personalRead.profile?.preferredMeasurementUnit ??
              MeasurementSystem.metric);

    final double? nextWeightKg;
    if (weightRead.blocked) {
      nextWeightKg = null;
    } else {
      final latestWeightKg = _validatedWeightKg(weightRead.record?.weightKg);
      final fitnessWeightKg = _validatedWeightKg(
        fitnessRead.profile?.currentWeightKg,
      );
      if (latestWeightKg != null) {
        nextWeightKg = latestWeightKg;
      } else if (weightRead.transientFailure) {
        nextWeightKg = priorWeightKg ?? fitnessWeightKg;
      } else if (fitnessWeightKg != null) {
        nextWeightKg = fitnessWeightKg;
      } else if (fitnessRead.transientFailure) {
        nextWeightKg = priorWeightKg;
      } else {
        nextWeightKg = null;
      }
    }

    setState(() {
      _metricsOwner = owner;
      _heightCm = nextHeightCm;
      _measurementUnit = nextUnit;
      _resolvedWeightKg = nextWeightKg;
    });
  }

  static bool _isTransientStepsFailure(DailyStepsFailureKind kind) =>
      kind == DailyStepsFailureKind.unavailable ||
      kind == DailyStepsFailureKind.unexpected;

  StepCheckpointStore get _checkpointStore =>
      widget.checkpointStore ??
      (_defaultCheckpointStore ??= LocalStepCheckpointStore());

  StepSyncQueueStore get _syncQueueStore =>
      widget.syncQueueStore ??
      (_defaultSyncQueueStore ??= LocalStepSyncQueueStore());

  LocalDailyStepActivityStore get _activityStore =>
      widget.activityStore ??
      (_defaultActivityStore ??= LocalDailyStepActivityStore());

  Future<
    ({
      int? localSteps,
      DateTime? localUpdatedAt,
      String? sourceLabel,
      DailyStepActivity? activity,
    })
  >
  _loadLocalOfflineFallback({
    required String owner,
    required DateTime todayCarrier,
    required int request,
  }) async {
    Future<DailyStepCheckpoint?> readCheckpoint() async {
      try {
        final result = await _checkpointStore.load(ownerUserId: owner);
        if (request != _request || !_sameOwner(_resolveOwner(), owner)) {
          return null;
        }
        if (result case StepCheckpointStoreSuccess<DailyStepCheckpoint?>(
          :final value,
        )) {
          if (value != null &&
              _sameOwner(value.ownerUserId, owner) &&
              value.calendarDate == todayCarrier) {
            return value;
          }
        }
      } on Object {
        // Ignore unavailable/corrupt local checkpoint store during fallback.
      }
      return null;
    }

    Future<PendingStepSyncBatch?> readTodayBatch() async {
      try {
        final result = await _syncQueueStore.load(ownerUserId: owner);
        if (request != _request || !_sameOwner(_resolveOwner(), owner)) {
          return null;
        }
        if (result case StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>(
          :final value,
        )) {
          for (final batch in value) {
            if (_sameOwner(batch.ownerUserId, owner) &&
                batch.calendarDate == todayCarrier) {
              return batch;
            }
          }
        }
      } on Object {
        // Ignore unavailable/corrupt local sync queue store during fallback.
      }
      return null;
    }

    Future<DailyStepActivity?> readTodayActivity() async {
      try {
        final tracker = _trackingController;
        if (tracker != null && widget.activityStore == null) {
          final tracked = await tracker.loadActivityForDate(todayCarrier);
          if (request != _request || !_sameOwner(_resolveOwner(), owner)) {
            return null;
          }
          if (tracked != null &&
              _sameOwner(tracked.ownerUserId, owner) &&
              tracked.calendarDate == todayCarrier) {
            return tracked;
          }
        }
      } on Object {
        // Fall through to direct owner-scoped local activity store read.
      }
      try {
        final result = await _activityStore.loadForDate(
          ownerUserId: owner,
          calendarDate: todayCarrier,
        );
        if (request != _request || !_sameOwner(_resolveOwner(), owner)) {
          return null;
        }
        if (result case StepActivityStoreSuccess<DailyStepActivity?>(
          :final value,
        )) {
          if (value != null &&
              _sameOwner(value.ownerUserId, owner) &&
              value.calendarDate == todayCarrier) {
            return value;
          }
        }
      } on Object {
        // Ignore unavailable/corrupt local activity store during fallback.
      }
      return null;
    }

    final results = await Future.wait<Object?>([
      readCheckpoint(),
      readTodayBatch(),
      readTodayActivity(),
    ]);
    if (!mounted ||
        request != _request ||
        !_sameOwner(_resolveOwner(), owner)) {
      return (
        localSteps: null,
        localUpdatedAt: null,
        sourceLabel: null,
        activity: null,
      );
    }

    final checkpoint = results[0] as DailyStepCheckpoint?;
    final batch = results[1] as PendingStepSyncBatch?;
    final activity = results[2] as DailyStepActivity?;

    // Checkpoints and queued sync batches both hold cumulative daily step
    // totals for the same calendar date (never deltas). Select the single
    // freshest authoritative candidate instead of summing overlapping stores.
    final usableCheckpoint =
        checkpoint != null &&
            (checkpoint.accumulatedSteps > 0 ||
                checkpoint.pendingSync ||
                checkpoint.lastSyncedSteps != null ||
                checkpoint.isManualBaseline)
        ? checkpoint
        : null;

    int? resolvedSteps;
    DateTime? resolvedUpdatedAt;
    String? sourceLabel;

    if (usableCheckpoint != null && batch != null) {
      final preferBatch =
          batch.lastUpdatedAt.isAfter(usableCheckpoint.updatedAt) ||
          (batch.lastUpdatedAt.isAtSameMomentAs(usableCheckpoint.updatedAt) &&
              batch.targetStepCount >= usableCheckpoint.accumulatedSteps);
      if (preferBatch) {
        resolvedSteps = batch.targetStepCount;
        resolvedUpdatedAt = batch.lastUpdatedAt;
        sourceLabel = 'Saved on device · Pending sync';
      } else {
        resolvedSteps = usableCheckpoint.accumulatedSteps;
        resolvedUpdatedAt = usableCheckpoint.updatedAt;
        sourceLabel = usableCheckpoint.pendingSync
            ? 'Saved on device · Pending sync'
            : 'Saved on device · Offline';
      }
    } else if (batch != null) {
      resolvedSteps = batch.targetStepCount;
      resolvedUpdatedAt = batch.lastUpdatedAt;
      sourceLabel = 'Saved on device · Pending sync';
    } else if (usableCheckpoint != null) {
      resolvedSteps = usableCheckpoint.accumulatedSteps;
      resolvedUpdatedAt = usableCheckpoint.updatedAt;
      sourceLabel = usableCheckpoint.pendingSync
          ? 'Saved on device · Pending sync'
          : 'Saved on device · Offline';
    }

    // DailyStepActivity is strictly a non-authoritative hourly breakdown and
    // is never added onto or substituted for the cumulative daily step total.
    return (
      localSteps: resolvedSteps,
      localUpdatedAt: resolvedUpdatedAt,
      sourceLabel: sourceLabel,
      activity: activity,
    );
  }

  Future<void> _load() async {
    final owner = _resolveOwner();
    if (!_sameOwner(_knownOwner, owner)) {
      _clearAccountState();
    }
    final request = ++_request;
    _knownOwner = owner;
    final today = _today;
    final todayCarrier = stepsCalendarDate(today);
    final repository = _repository;
    if (repository == null) {
      _clearMotionBaselines();
      setState(() {
        _loading = false;
        _error = null;
        _record = null;
        _goal = null;
        _dataOwner = null;
        _isOfflineFallback = false;
        _offlineLocalSteps = null;
        _offlineLocalUpdatedAt = null;
        _offlineLocalSourceLabel = null;
        _heightCm = null;
        _resolvedWeightKg = null;
        _measurementUnit = MeasurementSystem.metric;
        _loadedDate = today;
      });
      return;
    }
    if (_sessionController != null && owner == null) {
      _clearMotionBaselines();
      setState(() {
        _loading = false;
        _error = _failureMessage(DailyStepsFailureKind.unauthenticated);
        _record = null;
        _goal = null;
        _dataOwner = null;
        _isOfflineFallback = false;
        _offlineLocalSteps = null;
        _offlineLocalUpdatedAt = null;
        _offlineLocalSourceLabel = null;
        _heightCm = null;
        _resolvedWeightKg = null;
        _measurementUnit = MeasurementSystem.metric;
        _loadedDate = today;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final metricsFuture = _loadMetrics();

    DailyStepsResult<DailyStepRecord?>? recordResult;
    DailyStepsResult<StepGoal?>? goalResult;
    DailyStepsFailureKind? thrownFailure;
    try {
      final results = await Future.wait<Object>([
        repository.getForDate(today),
        repository.getGoal(),
      ]);
      recordResult = results[0] as DailyStepsResult<DailyStepRecord?>;
      goalResult = results[1] as DailyStepsResult<StepGoal?>;
    } on Object {
      thrownFailure = DailyStepsFailureKind.unexpected;
    }

    await metricsFuture;
    if (!mounted || request != _request) return;
    if (!_sameOwner(_resolveOwner(), owner)) return;

    final recordFailureKind = thrownFailure ??
        (recordResult is DailyStepsFailure<DailyStepRecord?>
            ? recordResult.kind
            : null);
    final goalFailureKind = thrownFailure ??
        (goalResult is DailyStepsFailure<StepGoal?> ? goalResult.kind : null);

    // Non-transient failures (unauthenticated, permissionDenied,
    // ownershipMismatch, notFound, invalidData, conflict) fail closed.
    if (recordFailureKind != null &&
        !_isTransientStepsFailure(recordFailureKind)) {
      _clearMotionBaselines();
      setState(() {
        _loading = false;
        _isOfflineFallback = false;
        _offlineLocalSteps = null;
        _offlineLocalUpdatedAt = null;
        _offlineLocalSourceLabel = null;
        _error = _failureMessage(recordFailureKind);
      });
      return;
    }
    if (goalFailureKind != null && !_isTransientStepsFailure(goalFailureKind)) {
      _clearMotionBaselines();
      setState(() {
        _loading = false;
        _isOfflineFallback = false;
        _offlineLocalSteps = null;
        _offlineLocalUpdatedAt = null;
        _offlineLocalSourceLabel = null;
        _error = _failureMessage(goalFailureKind);
      });
      return;
    }

    if (recordFailureKind != null || goalFailureKind != null) {
      final failureKind = recordFailureKind ?? goalFailureKind!;
      if (owner == null) {
        _clearMotionBaselines();
        setState(() {
          _loading = false;
          _isOfflineFallback = false;
          _offlineLocalSteps = null;
          _offlineLocalUpdatedAt = null;
          _offlineLocalSourceLabel = null;
          _error = _failureMessage(failureKind);
        });
        return;
      }

      final fallback = await _loadLocalOfflineFallback(
        owner: owner,
        todayCarrier: todayCarrier,
        request: request,
      );
      if (!mounted || request != _request) return;
      if (!_sameOwner(_resolveOwner(), owner)) return;

      final hasPriorOwner = _sameOwner(_dataOwner, owner);
      final hasPriorSameDay = hasPriorOwner && _loadedDate == today;
      final preservedRecord = recordFailureKind == null
          ? (recordResult as DailyStepsSuccess<DailyStepRecord?>).value
          : (hasPriorSameDay ? _record : null);
      final preservedGoal = goalFailureKind == null
          ? (goalResult as DailyStepsSuccess<StepGoal?>).value
          : (hasPriorOwner ? _goal : null);
      final priorActivity =
          hasPriorSameDay && _loadedActivity?.calendarDate == todayCarrier
          ? _loadedActivity
          : null;
      final nextActivity = fallback.activity ?? priorActivity;
      final nextLocalSteps = recordFailureKind != null
          ? fallback.localSteps
          : null;
      final nextLocalUpdatedAt = recordFailureKind != null
          ? fallback.localUpdatedAt
          : null;
      final nextLocalSourceLabel = recordFailureKind != null
          ? fallback.sourceLabel
          : null;
      final hasUsableData =
          recordFailureKind == null ||
          goalFailureKind == null ||
          preservedRecord != null ||
          preservedGoal != null ||
          nextLocalSteps != null ||
          (nextActivity != null && nextActivity.hasHourlyBreakdown);

      if (!hasUsableData) {
        _clearMotionBaselines();
        setState(() {
          _loading = false;
          _isOfflineFallback = false;
          _offlineLocalSteps = null;
          _offlineLocalUpdatedAt = null;
          _offlineLocalSourceLabel = null;
          _error = _failureMessage(failureKind);
        });
        return;
      }

      setState(() {
        _record = preservedRecord;
        _goal = preservedGoal;
        _loadedActivity = nextActivity;
        _dataOwner = owner;
        _loadedDate = today;
        _isOfflineFallback = true;
        _offlineLocalSteps = nextLocalSteps;
        _offlineLocalUpdatedAt = nextLocalUpdatedAt;
        _offlineLocalSourceLabel = nextLocalSourceLabel;
        _streakRecords = hasPriorSameDay
            ? _streakRecords
            : const <DailyStepRecord>[];
        _goalHistory = hasPriorSameDay
            ? _goalHistory
            : const <StepGoalHistoryEntry>[];
        _streakHistoryPartial = hasPriorSameDay
            ? _streakHistoryPartial
            : true;
        _streakHistoryUnavailable = hasPriorSameDay
            ? _streakHistoryUnavailable
            : true;
        _loading = false;
        _error = null;
      });
      return;
    }

    final goal = (goalResult as DailyStepsSuccess<StepGoal?>).value;
    final activity = await _trackingController?.loadActivityForDate(
      todayCarrier,
    );
    if (!mounted || request != _request) return;
    if (!_sameOwner(_resolveOwner(), owner)) return;

    final streakLoaded = await _loadStreakInputs(
      repository: repository,
      today: todayCarrier,
      goal: goal,
      owner: owner,
      request: request,
    );
    if (!mounted || request != _request) return;
    if (!_sameOwner(_resolveOwner(), owner)) return;

    setState(() {
      _record = (recordResult as DailyStepsSuccess<DailyStepRecord?>).value;
      _goal = goal;
      _loadedActivity = activity;
      _dataOwner = owner;
      _isOfflineFallback = false;
      _offlineLocalSteps = null;
      _offlineLocalUpdatedAt = null;
      _offlineLocalSourceLabel = null;
      _streakRecords = streakLoaded.records;
      _goalHistory = streakLoaded.goalHistory;
      _streakHistoryPartial = streakLoaded.isPartial;
      _streakHistoryUnavailable = streakLoaded.historyUnavailable;
      _loadedDate = today;
      _loading = false;
      _error = null;
    });
  }

  Future<
    ({
      List<DailyStepRecord> records,
      List<StepGoalHistoryEntry> goalHistory,
      bool isPartial,
      bool historyUnavailable,
    })
  >
  _loadStreakInputs({
    required DailyStepsRepository repository,
    required DateTime today,
    required StepGoal? goal,
    required String? owner,
    required int request,
  }) async {
    var goalHistory = const <StepGoalHistoryEntry>[];
    var historyUnavailable = false;
    if (repository is StepGoalHistoryRepository) {
      final historyResult = await repository.listGoalHistory(through: today);
      if (!mounted ||
          request != _request ||
          !_sameOwner(_resolveOwner(), owner)) {
        return (
          records: const <DailyStepRecord>[],
          goalHistory: const <StepGoalHistoryEntry>[],
          isPartial: true,
          historyUnavailable: true,
        );
      }
      switch (historyResult) {
        case DailyStepsSuccess<List<StepGoalHistoryEntry>>(:final value):
          goalHistory = value;
        case DailyStepsFailure<List<StepGoalHistoryEntry>>():
          historyUnavailable = true;
      }
    }

    if (historyUnavailable || (goal == null && goalHistory.isEmpty)) {
      return (
        records: const <DailyStepRecord>[],
        goalHistory: goalHistory,
        isPartial: historyUnavailable,
        historyUnavailable: historyUnavailable,
      );
    }

    // Load all records starting from the earliest known effective goal date
    // (supports streaks > 30 days via pagination with a generous safety cap).
    final fromDate = goalHistory.isEmpty
        ? today
        : goalHistory.first.effectiveDate;
    final collected = <DailyStepRecord>[];
    DateTime? beforeDate;
    var isPartial = false;
    const pageLimit = 100;
    const maxPages = 12;

    for (var page = 0; page < maxPages; page++) {
      final pageResult = await repository.list(
        from: fromDate,
        through: today,
        beforeDate: beforeDate,
        limit: pageLimit,
      );
      if (!mounted ||
          request != _request ||
          !_sameOwner(_resolveOwner(), owner)) {
        return (
          records: const <DailyStepRecord>[],
          goalHistory: goalHistory,
          isPartial: true,
          historyUnavailable: true,
        );
      }
      switch (pageResult) {
        case DailyStepsSuccess<List<DailyStepRecord>>(:final value):
          collected.addAll(value);
          if (value.length < pageLimit ||
              !value.last.calendarDate.isAfter(fromDate)) {
            return (
              records: List<DailyStepRecord>.unmodifiable(collected),
              goalHistory: goalHistory,
              isPartial: isPartial,
              historyUnavailable: false,
            );
          }
          beforeDate = value.last.calendarDate;
        case DailyStepsFailure<List<DailyStepRecord>>():
          isPartial = true;
          return (
            records: List<DailyStepRecord>.unmodifiable(collected),
            goalHistory: goalHistory,
            isPartial: isPartial,
            historyUnavailable: collected.isEmpty,
          );
      }
    }

    return (
      records: List<DailyStepRecord>.unmodifiable(collected),
      goalHistory: goalHistory,
      isPartial: true,
      historyUnavailable: false,
    );
  }

  String _failureMessage(DailyStepsFailureKind kind) => switch (kind) {
    DailyStepsFailureKind.unauthenticated =>
      'Sign in again to view your daily steps.',
    DailyStepsFailureKind.permissionDenied ||
    DailyStepsFailureKind.ownershipMismatch =>
      'Daily steps are unavailable for the current account.',
    DailyStepsFailureKind.notFound => 'This daily steps record is unavailable.',
    DailyStepsFailureKind.invalidData =>
      'Saved daily steps data could not be read.',
    DailyStepsFailureKind.conflict =>
      'Daily steps changed elsewhere. Retry to refresh.',
    DailyStepsFailureKind.unavailable || DailyStepsFailureKind.unexpected =>
      'Daily Steps is temporarily unavailable. Please retry.',
  };

  Future<void> _recordSteps() async {
    final repository = _repository;
    if (repository == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => DailyStepsRecordFormPage(
          repository: repository,
          initialDate: _today,
          trackingController: _trackingController,
        ),
      ),
    );
    if (mounted && saved == true) await _load();
  }

  Future<void> _manageGoal() async {
    final repository = _repository;
    if (repository == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => StepGoalFormPage(repository: repository),
      ),
    );
    if (mounted && saved == true) await _load();
  }

  Future<void> _openHistory() async {
    final repository = _repository;
    if (repository == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DailyStepsHistoryPage(
          repository: repository,
          trackingController: _trackingController,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final repository = _repository;
    final tracker = _trackingController;
    final liveSnapshot = tracker?.snapshot;
    final today = _today;
    final currentOwner = _resolveOwner();
    final ownerMatches = _sameOwner(_knownOwner, currentOwner);
    final showSignedOut =
        !ownerMatches && _sessionController != null && currentOwner == null;
    final showLoading = _loading || (!ownerMatches && !showSignedOut);
    final effectiveError = showSignedOut
        ? _failureMessage(DailyStepsFailureKind.unauthenticated)
        : _error;
    final displayedSteps = ownerMatches
        ? _resolveDisplayedSteps(today, liveSnapshot)
        : null;
    final displayedSourceLabel = ownerMatches
        ? _resolveDisplayedSourceLabel(today, liveSnapshot)
        : null;
    final metricsEstimate = StepMetricsEstimator.estimate(
      steps: displayedSteps,
      heightCm: ownerMatches ? _heightCm : null,
      weightKg: ownerMatches ? _resolvedWeightKg : null,
    );
    final effectiveMeasurementUnit = ownerMatches
        ? _measurementUnit
        : MeasurementSystem.metric;
    final effectiveGoal = ownerMatches ? _goal : null;
    final progress = StepGoalProgress.calculate(
      recordedSteps: displayedSteps,
      goal: effectiveGoal?.dailyTarget,
    );
    final todayCarrier = stepsCalendarDate(today);
    final liveActivity = ownerMatches ? tracker?.currentActivity : null;
    final displayedActivity =
        liveActivity != null && liveActivity.calendarDate == todayCarrier
        ? liveActivity
        : (ownerMatches && _loadedActivity?.calendarDate == todayCarrier
              ? _loadedActivity
              : null);
    final streakResult = StepGoalStreakCalculator.calculate(
      records: ownerMatches ? _streakRecords : const <DailyStepRecord>[],
      goalHistory: ownerMatches ? _goalHistory : const <StepGoalHistoryEntry>[],
      currentGoal: effectiveGoal,
      todayOverride: todayCarrier,
      liveTodaySteps: displayedSteps,
      localPendingStepsByDate: ownerMatches
          ? tracker?.pendingLocalStepsByDate
          : null,
      isPartial: ownerMatches && _streakHistoryPartial,
      historyUnavailable: ownerMatches && _streakHistoryUnavailable,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily Steps'),
        actions: [
          if (repository != null)
            IconButton(
              key: const Key('refresh_daily_steps'),
              tooltip: 'Refresh steps',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: repository == null
            ? _Unavailable(onBack: () => Navigator.maybePop(context))
            : RefreshIndicator(
                onRefresh: _load,
                child: SingleChildScrollView(
                  key: const Key('daily_steps_scroll'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSizes.pageContentCompact,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _formatDate(context, _today),
                            key: const Key('daily_steps_today_date'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          if (showLoading)
                            const Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: AppSpacing.xl,
                              ),
                              child: Center(
                                child: AppLoadingIndicator(
                                  key: Key('daily_steps_loading'),
                                  presentation: LoadingPresentation.page,
                                  message: 'Loading daily steps…',
                                ),
                              ),
                            )
                          else if (effectiveError != null)
                            _ErrorCard(message: effectiveError, onRetry: _load)
                          else ...[
                            if (ownerMatches && _isOfflineFallback) ...[
                              _OfflineBanner(
                                message:
                                    displayedSteps != null || _record != null
                                    ? 'Offline · Showing saved on-device data for today.'
                                    : 'Offline · Showing available local data.',
                                onRetry: _load,
                              ),
                              const SizedBox(height: AppSpacing.md),
                            ],
                            Builder(
                              builder: (context) {
                                final today = _today;
                                final hasSameDayBaseline =
                                    _renderedDate == today;
                                if (!hasSameDayBaseline) {
                                  _clearMotionBaselines();
                                }
                                final colors = Theme.of(context).colorScheme;
                                final semantic = Theme.of(context)
                                    .extension<AppSemanticColors>();
                                final achievedColor =
                                    semantic?.success ?? colors.primary;
                                final targetColor = progress.goalReached
                                    ? achievedColor
                                    : colors.primary;
                                final initialSteps =
                                    hasSameDayBaseline && displayedSteps != null
                                    ? _renderedSteps
                                    : null;
                                final initialProgress =
                                    hasSameDayBaseline && _goal != null
                                    ? (_renderedVisualProgress ??
                                          (_renderedHasGoal == false
                                              ? 0.0
                                              : null))
                                    : null;
                                final initialColor =
                                    hasSameDayBaseline && _goal != null
                                    ? (_renderedProgressColor ?? targetColor)
                                    : null;
                                final initialPercent =
                                    hasSameDayBaseline &&
                                        _goal != null &&
                                        progress.hasRecord
                                    ? _renderedAchievedPercent
                                    : null;
                                final initialRemaining =
                                    hasSameDayBaseline &&
                                        _goal != null &&
                                        progress.hasRecord &&
                                        !progress.goalReached
                                    ? _renderedRemainingSteps
                                    : null;

                                _renderedDate = today;
                                _renderedHasGoal = _goal != null;
                                _renderedProgressColor = _goal == null
                                    ? null
                                    : targetColor;
                                if (displayedSteps == null) {
                                  _renderedSteps = null;
                                  _renderedAchievedPercent = null;
                                  _renderedRemainingSteps = null;
                                }
                                if (_goal == null) {
                                  _renderedVisualProgress = null;
                                  _renderedAchievedPercent = null;
                                  _renderedRemainingSteps = null;
                                }

                                return _SummaryCard(
                                  date: today,
                                  displayedSteps: displayedSteps,
                                  sourceLabel: displayedSourceLabel,
                                  metricsEstimate: metricsEstimate,
                                  measurementUnit: effectiveMeasurementUnit,
                                  goal: effectiveGoal,
                                  progress: progress,
                                  visible: widget.visible,
                                  initialSteps: initialSteps,
                                  initialVisualProgress: initialProgress,
                                  initialProgressColor: initialColor,
                                  initialAchievedPercent: initialPercent,
                                  initialRemainingSteps: initialRemaining,
                                  onStepsChanged: (v) => _renderedSteps = v,
                                  onVisualProgressChanged: (v) =>
                                      _renderedVisualProgress = v,
                                  onAchievedPercentChanged: (v) =>
                                      _renderedAchievedPercent = v,
                                  onRemainingStepsChanged: (v) =>
                                      _renderedRemainingSteps = v,
                                );
                              },
                            ),
                            const SizedBox(height: AppSpacing.md),
                            DailyStepsStreakCard(streak: streakResult),
                            const SizedBox(height: AppSpacing.md),
                            DailyStepsHourlyActivityCard(
                              activity: displayedActivity,
                              isManualEntry:
                                  _record?.source ==
                                      StepRecordingSource.manual &&
                                  (displayedActivity == null ||
                                      !displayedActivity.hasHourlyBreakdown),
                              hasDailySteps:
                                  displayedSteps != null && displayedSteps > 0,
                            ),
                            if (tracker != null && liveSnapshot != null) ...[
                              const SizedBox(height: AppSpacing.md),
                              _AutomaticTrackingCard(
                                snapshot: liveSnapshot,
                                notificationPermission:
                                    _notificationCoordinator?.cachedPermission,
                                isRequestingNotificationPermission:
                                    _notificationCoordinator
                                        ?.isRequestingPermission ??
                                    false,
                                onToggle: () => liveSnapshot.isEnabled
                                    ? tracker.disable()
                                    : tracker.enable(),
                                onRequestPermission: tracker.requestPermission,
                                onOpenSettings: tracker.openAppSettings,
                                onRefresh: tracker.refreshCapabilities,
                                onRequestNotificationPermission:
                                    _notificationCoordinator == null
                                    ? null
                                    : () => unawaited(
                                        _notificationCoordinator!
                                            .requestPermission(),
                                      ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            AppActionButton(
                              key: const Key('record_daily_steps'),
                              label: _record == null
                                  ? 'Record today’s steps'
                                  : 'Update today’s steps',
                              leadingIcon: Icons.edit_note,
                              expand: true,
                              onPressed: _recordSteps,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            AppActionButton(
                              key: const Key('manage_step_goal'),
                              label: _goal == null
                                  ? 'Set daily goal'
                                  : 'Manage daily goal',
                              leadingIcon: Icons.flag_outlined,
                              variant: AppButtonVariant.secondary,
                              expand: true,
                              onPressed: _manageGoal,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            AppActionButton(
                              key: const Key('open_step_history'),
                              label: 'Step history',
                              leadingIcon: Icons.calendar_month_outlined,
                              variant: AppButtonVariant.text,
                              expand: true,
                              onPressed: _openHistory,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.date,
    required this.displayedSteps,
    this.sourceLabel,
    required this.metricsEstimate,
    required this.measurementUnit,
    required this.goal,
    required this.progress,
    required this.visible,
    this.initialSteps,
    this.initialVisualProgress,
    this.initialProgressColor,
    this.initialAchievedPercent,
    this.initialRemainingSteps,
    this.onStepsChanged,
    this.onVisualProgressChanged,
    this.onAchievedPercentChanged,
    this.onRemainingStepsChanged,
  });

  final DateTime date;
  final int? displayedSteps;
  final String? sourceLabel;
  final StepMetricsEstimate metricsEstimate;
  final MeasurementSystem measurementUnit;
  final StepGoal? goal;
  final StepGoalProgress progress;
  final bool visible;
  final double? initialSteps;
  final double? initialVisualProgress;
  final Color? initialProgressColor;
  final double? initialAchievedPercent;
  final double? initialRemainingSteps;
  final ValueChanged<double>? onStepsChanged;
  final ValueChanged<double>? onVisualProgressChanged;
  final ValueChanged<double>? onAchievedPercentChanged;
  final ValueChanged<double>? onRemainingStepsChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final isDark = theme.brightness == Brightness.dark;
    final achievedColor = semantic?.success ?? colors.primary;
    final hasRecord = displayedSteps != null;
    final barColor = progress.goalReached ? achievedColor : colors.primary;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AmbientMotionHost(
            key: const Key('daily_steps_summary_motion_host'),
            visible: visible,
            duration: FitTrackMotion.ambientDrift,
            isolateRepaint: false,
            builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
              key: const Key('daily_steps_summary_motion_backdrop'),
              progress: sharedProgress,
              primaryStyle: FitTrackAmbientStyle.flowingLines,
              secondaryStyle: progress.goalReached
                  ? FitTrackAmbientStyle.energyPulse
                  : null,
              accentColor: progress.goalReached
                  ? achievedColor
                  : colors.primary,
              intensity: progress.goalReached ? 0.42 : 0.32,
              opacity: isDark ? 0.14 : 0.08,
              borderRadius: BorderRadius.circular(AppRadii.control),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              visible: visible,
              child: SectionHeader(
                title: 'Today’s steps',
                leading: ExcludeSemantics(
                  child: Icon(
                    Icons.directions_walk_outlined,
                    color: colors.primary,
                    size: AppIconSizes.standard,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          !hasRecord
              ? Text(
                  'Not recorded',
                  key: const Key('daily_steps_count'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                )
              : Semantics(
                  container: true,
                  label: formatStepCount(displayedSteps!),
                  excludeSemantics: true,
                  child: FitTrackAnimatedNumber(
                    key: const ValueKey('daily_steps_count_animated'),
                    value: displayedSteps!.toDouble(),
                    initialFromValue: initialSteps,
                    resetKey: date,
                    onValueChanged: onStepsChanged,
                    builder: (context, animatedSteps) => Text(
                      formatStepCount(animatedSteps.round()),
                      key: const Key('daily_steps_count'),
                      style: AppTypography.metricLarge(theme.brightness)
                          .copyWith(color: colors.primary),
                    ),
                  ),
                ),
          if (!hasRecord) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'No step count has been recorded for today.',
              key: const Key('daily_steps_unrecorded'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ] else if (sourceLabel != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              sourceLabel!,
              key: const Key('daily_steps_source_label'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          _WalkingMetricsSection(
            key: const Key('daily_steps_estimates'),
            estimate: metricsEstimate,
            measurementUnit: measurementUnit,
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(
            height: 1,
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: AppSpacing.md),
          if (goal == null)
            Text(
              'Set a daily step goal to see your remaining steps and goal progress.',
              key: const Key('daily_steps_no_goal'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else ...[
            Text(
              'Daily goal · ${formatStepCount(goal!.dailyTarget)} steps',
              key: const Key('daily_steps_goal'),
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              label: progress.achievedPercent == null
                  ? 'Goal progress is unavailable until today’s steps are recorded.'
                  : '${progress.achievedPercent!.toStringAsFixed(0)} percent of daily step goal achieved',
              child: FitTrackAnimatedLinearProgress(
                indicatorKey: const Key('daily_steps_progress_indicator'),
                value: progress.visualProgress,
                initialFromValue: initialVisualProgress,
                initialFromColor: initialProgressColor,
                resetKey: date,
                minHeight: 10,
                backgroundColor: colors.surfaceContainerHighest,
                color: barColor,
                useValueColor: true,
                borderRadius: BorderRadius.circular(AppRadii.compact),
                onProgressChanged: onVisualProgressChanged,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            FitTrackAnimatedStateSwitch(
              child: !progress.hasRecord
                  ? Text(
                      'Progress will appear after recording today’s steps.',
                      key: const ValueKey('steps_status_unrecorded'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    )
                  : progress.goalReached
                  ? Row(
                      key: const ValueKey('steps_status_complete'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(
                          child: Icon(
                            Icons.check_circle_outline,
                            size: AppIconSizes.standard,
                            color: achievedColor,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Semantics(
                            label:
                                'Daily goal reached · ${progress.achievedPercent!.toStringAsFixed(0)}% achieved',
                            excludeSemantics: true,
                            child: FitTrackAnimatedNumber(
                              value: progress.achievedPercent!,
                              initialFromValue: initialAchievedPercent,
                              resetKey: date,
                              onValueChanged: onAchievedPercentChanged,
                              builder: (context, animatedPercent) => Text(
                                'Daily goal reached · ${animatedPercent.toStringAsFixed(0)}% achieved',
                                key: const Key('daily_steps_goal_complete'),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: achievedColor,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Semantics(
                      key: const ValueKey('steps_status_remaining'),
                      label:
                          '${formatStepCount(progress.remainingSteps!)} steps remaining · ${progress.achievedPercent!.toStringAsFixed(0)}% achieved',
                      excludeSemantics: true,
                      child: FitTrackAnimatedNumber(
                        value: progress.remainingSteps!.toDouble(),
                        initialFromValue: initialRemainingSteps,
                        resetKey: date,
                        onValueChanged: onRemainingStepsChanged,
                        builder: (context, animatedRemaining) =>
                            FitTrackAnimatedNumber(
                              value: progress.achievedPercent!,
                              initialFromValue: initialAchievedPercent,
                              resetKey: date,
                              onValueChanged: onAchievedPercentChanged,
                              builder: (context, animatedPercent) => Text(
                                '${formatStepCount(animatedRemaining.round())} steps remaining · ${animatedPercent.toStringAsFixed(0)}% achieved',
                                key: const Key('daily_steps_remaining'),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                      ),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WalkingMetricsSection extends StatelessWidget {
  const _WalkingMetricsSection({
    required this.estimate,
    required this.measurementUnit,
    super.key,
  });

  final StepMetricsEstimate estimate;
  final MeasurementSystem measurementUnit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final distance = estimate.distance;
    final calories = estimate.activeCalories;
    final distanceValueText = formatWalkingDistanceResult(
      distance,
      unit: measurementUnit,
      unavailableLabel: unavailableStepMetricLabel,
    );
    final caloriesUnavailableOverride = switch (calories) {
      StepActiveCaloriesUnavailable(
        reason: StepMetricUnavailableReason.missingSteps,
      ) =>
        unavailableStepMetricLabel,
      _ => null,
    };
    final caloriesValueText = formatActiveCaloriesResult(
      calories,
      unavailableLabel: caloriesUnavailableOverride,
    );
    final strideNote = formatStrideEstimateNote(distance);
    final isCaloriesPrompt = switch (calories) {
      StepActiveCaloriesUnavailable(
        reason: StepMetricUnavailableReason.missingWeight ||
            StepMetricUnavailableReason.invalidWeight,
      ) =>
        true,
      _ => false,
    };

    final distanceSemantics = switch (distance) {
      StepDistanceAvailable(:final usedAverageStrideFallback) =>
        usedAverageStrideFallback
            ? 'Estimated walking distance: $distanceValueText, estimated using average stride'
            : 'Estimated walking distance: $distanceValueText',
      StepDistanceUnavailable() => 'Estimated walking distance unavailable',
    };
    final caloriesSemantics = switch (calories) {
      StepActiveCaloriesAvailable() =>
        'Estimated active walking calories: $caloriesValueText',
      StepActiveCaloriesUnavailable(
        reason: StepMetricUnavailableReason.missingWeight ||
            StepMetricUnavailableReason.invalidWeight,
      ) =>
        'Estimated active walking calories unavailable. Add weight to estimate.',
      StepActiveCaloriesUnavailable() =>
        'Estimated active walking calories unavailable',
    };

    final distanceTile = Semantics(
      container: true,
      label: distanceSemantics,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Est. distance',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            distanceValueText,
            key: const Key('daily_steps_estimated_distance'),
            style: theme.textTheme.titleMedium?.copyWith(
              color: distance is StepDistanceAvailable
                  ? colors.onSurface
                  : colors.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    final caloriesTile = Semantics(
      container: true,
      label: caloriesSemantics,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Est. active calories',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            caloriesValueText,
            key: const Key('daily_steps_estimated_calories'),
            style:
                (isCaloriesPrompt
                        ? theme.textTheme.bodyMedium
                        : theme.textTheme.titleMedium)
                    ?.copyWith(
                      color: calories is StepActiveCaloriesAvailable
                          ? colors.onSurface
                          : colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14)
                .clamp(1.0, 3.0);
            final stackVertically =
                constraints.maxWidth < 300 || textScale >= 1.35;
            if (stackVertically) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  distanceTile,
                  const SizedBox(height: AppSpacing.sm),
                  caloriesTile,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: distanceTile),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: caloriesTile),
              ],
            );
          },
        ),
        if (strideNote != null) ...[
          const SizedBox(height: AppSpacing.xs),
          ExcludeSemantics(
            child: Text(
              strideNote,
              key: const Key('daily_steps_estimate_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final accent = semantic?.warning ?? colors.onSurfaceVariant;
    final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
      1.0,
      3.0,
    );
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        key: const Key('daily_steps_offline_banner'),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.8),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stack = constraints.maxWidth < 300 || textScale >= 1.35;
              final notice = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.cloud_off_outlined,
                      size: AppIconSizes.standard,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                ],
              );
              final retry = AppActionButton(
                key: const Key('retry_daily_steps'),
                label: 'Retry',
                variant: AppButtonVariant.text,
                onPressed: onRetry,
              );
              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    notice,
                    const SizedBox(height: AppSpacing.xs),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: retry,
                    ),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: notice),
                  const SizedBox(width: AppSpacing.sm),
                  retry,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppCard(
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.error_outline,
                        color: colors.onErrorContainer,
                        size: AppIconSizes.standard,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        message,
                        key: const Key('daily_steps_error'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AppActionButton(
                key: const Key('retry_daily_steps'),
                label: 'Retry',
                leadingIcon: Icons.refresh,
                variant: AppButtonVariant.secondary,
                onPressed: onRetry,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSizes.pageContentCompact,
          ),
          child: AppCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.cloud_off_outlined,
                    size: AppIconSizes.emptyState,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Semantics(
                  header: true,
                  child: Text(
                    'Daily Steps is unavailable',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Step storage is not configured for this session.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                AppActionButton(
                  label: 'Back',
                  variant: AppButtonVariant.secondary,
                  onPressed: onBack,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AutomaticTrackingCard extends StatelessWidget {
  const _AutomaticTrackingCard({
    required this.snapshot,
    this.notificationPermission,
    this.isRequestingNotificationPermission = false,
    required this.onToggle,
    required this.onRequestPermission,
    required this.onOpenSettings,
    required this.onRefresh,
    this.onRequestNotificationPermission,
  });

  final AutomaticStepTrackingSnapshot snapshot;
  final StepNotificationPermissionResult? notificationPermission;
  final bool isRequestingNotificationPermission;
  final VoidCallback onToggle;
  final VoidCallback onRequestPermission;
  final VoidCallback onOpenSettings;
  final VoidCallback onRefresh;
  final VoidCallback? onRequestNotificationPermission;

  String _statusLabel() {
    if (snapshot.isLoading || !snapshot.initialized) return 'Checking status…';
    if (!snapshot.capabilities.isSupported) return 'Sensor unavailable';
    if (snapshot.permissionState == StepPermissionState.permanentlyDenied) {
      return 'Permission denied';
    }
    if (!snapshot.permissionState.isAllowed && snapshot.isEnabled) {
      return 'Permission needed';
    }
    if (snapshot.isRolloverBlocked) return 'Sync pending';
    if (snapshot.status == StepTrackingStatus.error) return 'Unavailable';
    if (!snapshot.isEnabled) return 'Off';
    if (snapshot.isListening) return 'Active (foreground)';
    return 'Ready';
  }

  String _statusDetail() {
    if (snapshot.isLoading || !snapshot.initialized) {
      return 'Checking hardware step sensor and permission status.';
    }
    if (snapshot.errorMessage != null) return snapshot.errorMessage!;
    if (!snapshot.capabilities.isSupported) {
      return 'This device does not provide a supported step sensor. Manual step entry remains available.';
    }
    if (snapshot.permissionState == StepPermissionState.permanentlyDenied) {
      return 'Activity recognition permission is blocked. Open Settings to allow automatic step tracking.';
    }
    if (!snapshot.permissionState.isAllowed && snapshot.isEnabled) {
      return 'Allow activity recognition permission to count steps automatically while FitTrack is open.';
    }
    if (!snapshot.isEnabled) {
      return 'Automatic tracking is off. Enable it to count steps while FitTrack is open.';
    }
    final sensorName = switch (snapshot.activeSensor) {
      StepSensorKind.stepCounter => 'Step counter',
      StepSensorKind.stepDetector => 'Step detector',
      StepSensorKind.none => 'Step sensor',
    };
    if (snapshot.isListening) {
      return '$sensorName active while FitTrack is open.';
    }
    return '$sensorName ready. Tracking resumes when FitTrack is active.';
  }

  bool _shouldShowSyncStatus() =>
      snapshot.initialized &&
      !snapshot.isLoading &&
      (snapshot.isEnabled ||
          snapshot.hasPendingSync ||
          snapshot.syncStatus != StepSyncDisplayStatus.synced);

  String _syncStatusLabel() => switch (snapshot.syncStatus) {
    StepSyncDisplayStatus.synced => 'Synced',
    StepSyncDisplayStatus.pending =>
      snapshot.pendingSyncBatchCount > 1
          ? 'Saved on device · ${snapshot.pendingSyncBatchCount} days pending sync'
          : 'Saved on device · Pending sync',
    StepSyncDisplayStatus.syncing => 'Syncing steps…',
    StepSyncDisplayStatus.offline =>
      snapshot.pendingSyncBatchCount > 1
          ? 'Saved on device · Offline (${snapshot.pendingSyncBatchCount} days pending)'
          : 'Saved on device · Offline',
    StepSyncDisplayStatus.retryScheduled => 'Saved on device · Retry scheduled',
    StepSyncDisplayStatus.actionRequired =>
      switch (snapshot.syncActionRequiredReason) {
        StepSyncActionReason.authentication =>
          'Action required · Sign in again to sync steps',
        StepSyncActionReason.permissionOrOwnership =>
          'Action required · Account check needed to sync',
        StepSyncActionReason.authoritativeConflict =>
          'Action required · Sync conflict kept safely on device',
        StepSyncActionReason.storageIssue =>
          'Action required · Local step storage needs attention',
        StepSyncActionReason.invalidData =>
          'Action required · Some saved steps need review',
        StepSyncActionReason.rolloverBlocked =>
          'Action required · Sync previous steps to continue',
        null => 'Action required · Step sync needs attention',
      },
  };

  IconData _syncStatusIcon() => switch (snapshot.syncStatus) {
    StepSyncDisplayStatus.synced => Icons.cloud_done_outlined,
    StepSyncDisplayStatus.pending => Icons.cloud_queue_outlined,
    StepSyncDisplayStatus.syncing => Icons.sync_rounded,
    StepSyncDisplayStatus.offline => Icons.cloud_off_outlined,
    StepSyncDisplayStatus.retryScheduled => Icons.schedule_rounded,
    StepSyncDisplayStatus.actionRequired => Icons.info_outline_rounded,
  };

  Color _syncStatusColor(ColorScheme colors, AppSemanticColors? semantic) =>
      switch (snapshot.syncStatus) {
        StepSyncDisplayStatus.synced =>
          semantic?.success ?? colors.onSurfaceVariant,
        StepSyncDisplayStatus.syncing => colors.primary,
        StepSyncDisplayStatus.pending ||
        StepSyncDisplayStatus.offline ||
        StepSyncDisplayStatus.retryScheduled => colors.onSurfaceVariant,
        StepSyncDisplayStatus.actionRequired =>
          semantic?.warning ?? colors.error,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final showDeviceTotal =
        snapshot.isEnabled &&
        snapshot.todaySteps != null &&
        (!snapshot.isManualBaseline || snapshot.lastSyncedUpdatedAt == null);
    final showSyncStatus = _shouldShowSyncStatus();
    final syncColor = _syncStatusColor(colors, semantic);
    final canRetry =
        snapshot.isRolloverBlocked ||
        snapshot.status == StepTrackingStatus.error ||
        (!snapshot.capabilities.isSupported && snapshot.initialized);

    return AppCard(
      key: const Key('automatic_steps_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Automatic tracking',
            leading: ExcludeSemantics(
              child: Icon(
                snapshot.isListening
                    ? Icons.sensors_rounded
                    : Icons.sensors_off_outlined,
                color: snapshot.isListening
                    ? colors.primary
                    : colors.onSurfaceVariant,
                size: AppIconSizes.standard,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _statusLabel(),
            key: const Key('automatic_steps_status'),
            style: theme.textTheme.titleSmall?.copyWith(
              color: snapshot.isListening ? colors.primary : colors.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _statusDetail(),
            key: const Key('automatic_steps_detail'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (showSyncStatus) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              key: const Key('automatic_steps_sync_status_row'),
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ExcludeSemantics(
                  child: Icon(_syncStatusIcon(), size: 16, color: syncColor),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    _syncStatusLabel(),
                    key: const Key('automatic_steps_sync_status'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color:
                          snapshot.syncStatus ==
                              StepSyncDisplayStatus.actionRequired
                          ? syncColor
                          : colors.onSurfaceVariant,
                      fontWeight:
                          snapshot.syncStatus ==
                              StepSyncDisplayStatus.actionRequired
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (showDeviceTotal) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Device-tracked today · ${formatStepCount(snapshot.todaySteps!)} steps',
              key: const Key('automatic_steps_device_total'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              AppActionButton(
                key: const Key('automatic_steps_toggle'),
                label: snapshot.isEnabled
                    ? 'Disable automatic tracking'
                    : 'Enable automatic tracking',
                variant: snapshot.isEnabled
                    ? AppButtonVariant.secondary
                    : AppButtonVariant.primary,
                isLoading: snapshot.isBusy,
                onPressed: snapshot.isBusy || snapshot.isLoading
                    ? null
                    : onToggle,
              ),
              if (snapshot.needsPermissionRequest && snapshot.isEnabled)
                AppActionButton(
                  key: const Key('automatic_steps_request_permission'),
                  label: 'Allow permission',
                  variant: AppButtonVariant.secondary,
                  onPressed: snapshot.isBusy ? null : onRequestPermission,
                ),
              if (snapshot.canOpenAppSettings)
                AppActionButton(
                  key: const Key('automatic_steps_open_settings'),
                  label: 'Open settings',
                  variant: AppButtonVariant.secondary,
                  onPressed: snapshot.isBusy ? null : onOpenSettings,
                ),
              if (canRetry)
                AppActionButton(
                  key: const Key('automatic_steps_refresh'),
                  label: snapshot.isRolloverBlocked
                      ? 'Retry sync'
                      : 'Refresh status',
                  variant: AppButtonVariant.text,
                  onPressed: snapshot.isBusy ? null : onRefresh,
                ),
            ],
          ),
          if (_shouldShowNotificationHint()) ...[
            const SizedBox(height: AppSpacing.md),
            Divider(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              _notificationPermissionDetail()!,
              key: const Key('automatic_steps_notification_detail'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (_canRequestNotificationRuntimePermission()) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppActionButton(
                  key: const Key('automatic_steps_notification_request'),
                  label: 'Allow notifications',
                  variant: AppButtonVariant.secondary,
                  isLoading: isRequestingNotificationPermission,
                  onPressed:
                      isRequestingNotificationPermission ||
                          onRequestNotificationPermission == null
                      ? null
                      : onRequestNotificationPermission,
                ),
              ),
            ] else if (!snapshot.canOpenAppSettings) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppActionButton(
                  key: const Key('automatic_steps_notification_open_settings'),
                  label: 'Open settings',
                  variant: AppButtonVariant.secondary,
                  onPressed: snapshot.isBusy ? null : onOpenSettings,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  bool _shouldShowNotificationHint() {
    final permission = notificationPermission;
    if (permission == null ||
        !snapshot.capabilities.isSupported ||
        !snapshot.isEnabled ||
        permission.canShowNotification) {
      return false;
    }
    return permission.state == StepNotificationPermissionState.denied ||
        permission.state == StepNotificationPermissionState.permanentlyDenied;
  }

  bool _canRequestNotificationRuntimePermission() {
    final permission = notificationPermission;
    return permission != null &&
        permission.state == StepNotificationPermissionState.denied &&
        permission.notificationsEnabled &&
        onRequestNotificationPermission != null;
  }

  String? _notificationPermissionDetail() {
    final permission = notificationPermission;
    if (permission == null) return null;
    if (permission.state == StepNotificationPermissionState.permanentlyDenied) {
      return 'Notifications are blocked for FitTrack. Enable them in Android app settings to keep a visible status notification while automatic step tracking is active. Step tracking still works without it.';
    }
    if (!permission.notificationsEnabled) {
      return 'Notifications are turned off in Android settings. Turn them on in app settings to keep a visible status notification while automatic step tracking is active. Step tracking still works without it.';
    }
    return 'Notification permission lets FitTrack keep a visible status notification while automatic step tracking is active. Step tracking still works without it.';
  }
}

String _formatDate(BuildContext context, DateTime localDate) =>
    MaterialLocalizations.of(context).formatFullDate(localDate);
