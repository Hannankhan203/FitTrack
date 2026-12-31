import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/cached_data_banner.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../../hydration/presentation/hydration_page.dart';
import '../../hydration/presentation/hydration_repository_scope.dart';
import '../../profile/domain/fitness_profile.dart';
import '../../profile/domain/personal_profile.dart';
import '../../profile/domain/profile_data_repositories.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/domain/profile_values.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../../steps/data/local_step_checkpoint_store.dart';
import '../../steps/data/local_step_sync_queue_store.dart';
import '../../steps/domain/daily_step_checkpoint.dart';
import '../../steps/domain/daily_step_record.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../../steps/domain/pending_step_sync_batch.dart';
import '../../steps/domain/step_checkpoint_store.dart';
import '../../steps/domain/step_goal.dart';
import '../../steps/domain/step_metrics_estimator.dart';
import '../../steps/domain/step_sync_queue_store.dart';
import '../../steps/presentation/automatic_step_tracker_controller.dart';
import '../../steps/presentation/automatic_step_tracker_scope.dart';
import '../../steps/presentation/daily_steps_page.dart';
import '../../steps/presentation/daily_steps_repository_scope.dart';
import '../../weight/domain/weight_values.dart';
import '../../weight/presentation/weight_management_page.dart';
import '../../weight/presentation/weight_repository_scope.dart';
import '../data/local_home_daily_summary_cache.dart';
import '../domain/home_dashboard.dart';
import '../domain/home_dashboard_repository.dart';
import 'home_dashboard_content.dart';
import 'home_dashboard_repository_scope.dart';

/// Daily overview built from the shared dashboard aggregation service.
class HomePage extends StatefulWidget {
  const HomePage({
    this.visible = true,
    this.refreshVersion = 0,
    this.dashboardRepository,
    this.trackingController,
    this.checkpointStore,
    this.syncQueueStore,
    this.dailySummaryCache,
    this.clock,
    this.timerFactory,
    this.onOpenWorkouts,
    this.onOpenNutrition,
    this.onOpenProgress,
    super.key,
  });

  final bool visible;
  final int refreshVersion;
  final HomeDashboardRepository? dashboardRepository;
  final AutomaticStepTrackerController? trackingController;
  final StepCheckpointStore? checkpointStore;
  final StepSyncQueueStore? syncQueueStore;
  final LocalHomeDailySummaryCache? dailySummaryCache;
  final DateTime Function()? clock;
  final Timer Function(Duration, void Function())? timerFactory;
  final VoidCallback? onOpenWorkouts;
  final VoidCallback? onOpenNutrition;
  final VoidCallback? onOpenProgress;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  Timer? _dateBoundaryTimer;
  HomeDashboardRepository? _repository;
  AuthSessionController? _sessionController;
  AutomaticStepTrackerController? _trackingController;
  ProfileDataRepositories? _profileRepositories;
  StreamSubscription<String?>? _ownerSubscription;
  HomeDashboardDailySummary? _summary;
  String? _displayName;
  WeightUnit _weightUnit = WeightUnit.kg;
  MeasurementSystem _measurementUnit = MeasurementSystem.metric;
  double? _heightCm;
  double? _fitnessProfileWeightKg;
  String? _loadError;
  String? _knownOwner;
  bool _loading = true;
  bool _repositoryInitialized = false;
  bool _profileRepositoriesInitialized = false;
  bool _navigating = false;
  bool _wasBackgrounded = false;
  bool _pendingResumeRefresh = false;
  int _loadRevision = 0;
  int _profileRevision = 0;
  int _profileMetricsRevision = 0;
  DateTime? _lastDailyRequestDate;
  DateTime? _automaticBoundaryRefreshAt;
  DateTime? _automaticBoundaryRefreshDate;
  StepCheckpointStore? _defaultCheckpointStore;
  StepSyncQueueStore? _defaultSyncQueueStore;
  LocalHomeDailySummaryCache? _defaultDailySummaryCache;
  String? _stepsSummaryOwner;
  DateTime? _stepsSummaryDate;
  bool _stepsRecordFromLocalFallback = false;
  DateTime? _homeSummaryCachedAt;
  DateTime? _lastOnlineSummaryAt;

  static bool _sameOwner(String? left, String? right) {
    if (left == null && right == null) return true;
    if (left == null || right == null) return false;
    return left.toLowerCase() == right.toLowerCase();
  }

  DateTime _now() => (widget.clock ?? DateTime.now)();
  DateTime _calendarDay(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleDateBoundaryRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
      return;
    }
    if (state != AppLifecycleState.resumed || !mounted) return;
    final returningFromBackground = _wasBackgrounded;
    _wasBackgrounded = false;
    final owner = _repository?.currentUserId();
    if (!_sameOwner(owner, _knownOwner)) {
      _checkAccountIdentity();
      return;
    }
    if (!widget.visible || !returningFromBackground) return;
    if (_pendingResumeRefresh) return;
    _pendingResumeRefresh = true;
    final resumeRefreshVersion = widget.refreshVersion;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingResumeRefresh = false;
      if (!mounted || !widget.visible) return;
      // When AppShell handles resume for the active destination it increments
      // refreshVersion in the same cycle, triggering _loadDashboard() (which
      // already refreshes profile metrics). Skip the duplicate read.
      if (widget.refreshVersion != resumeRefreshVersion) return;
      final currentOwner = _repository?.currentUserId();
      if (!_sameOwner(currentOwner, _knownOwner)) {
        _checkAccountIdentity();
        return;
      }
      final currentDay = _calendarDay(_now());
      if (_lastDailyRequestDate != null &&
          _lastDailyRequestDate != currentDay) {
        unawaited(_refreshOverview());
        return;
      }
      unawaited(_loadProfileMetrics());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _scheduleDateBoundaryRefresh() {
    _dateBoundaryTimer?.cancel();
    final now = _now();
    final nextDate = DateTime(now.year, now.month, now.day + 1);
    void refreshDateBoundary() {
      if (!mounted) return;
      final current = _now();
      final dateChanged =
          current.year != now.year ||
          current.month != now.month ||
          current.day != now.day;
      if (dateChanged && _lastDailyRequestDate != _calendarDay(current)) {
        _automaticBoundaryRefreshAt = current;
        _automaticBoundaryRefreshDate = _calendarDay(current);
        unawaited(_refreshOverview());
      }
      _scheduleDateBoundaryRefresh();
    }

    _dateBoundaryTimer = (widget.timerFactory ?? Timer.new)(
      nextDate.difference(now),
      refreshDateBoundary,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profileRepositories = ProfileRepositoryScope.maybeOf(context);
    final profileRepositoriesChanged =
        !_profileRepositoriesInitialized ||
        !identical(profileRepositories, _profileRepositories);
    if (profileRepositoriesChanged) {
      _profileRepositoriesInitialized = true;
      _profileRepositories = profileRepositories;
    }

    final repository =
        widget.dashboardRepository ??
        HomeDashboardRepositoryScope.maybeOf(context);
    var triggeredDashboardLoad = false;
    if (!_repositoryInitialized || !identical(repository, _repository)) {
      _repositoryInitialized = true;
      _ownerSubscription?.cancel();
      _loadRevision++;
      _profileMetricsRevision++;
      _repository = repository;
      _knownOwner = repository?.currentUserId();
      _summary = null;
      _stepsSummaryOwner = null;
      _stepsSummaryDate = null;
      _stepsRecordFromLocalFallback = false;
      _homeSummaryCachedAt = null;
      _lastOnlineSummaryAt = null;
      _weightUnit = WeightUnit.kg;
      _measurementUnit = MeasurementSystem.metric;
      _heightCm = null;
      _fitnessProfileWeightKg = null;
      _profileMetricsOwner = null;
      _loadError = null;
      _loading = true;
      _ownerSubscription = repository?.authenticatedUserChanges?.listen(
        (_) => _checkAccountIdentity(),
      );
      triggeredDashboardLoad = true;
      unawaited(_loadDashboard());
    }

    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (!identical(controller, _sessionController)) {
      _sessionController?.removeListener(_handleAuthSessionChanged);
      _sessionController = controller;
      _sessionController?.addListener(_handleAuthSessionChanged);
      _loadDisplayName();
    }

    final tracker =
        widget.trackingController ?? AutomaticStepTrackerScope.maybeOf(context);
    if (!identical(tracker, _trackingController)) {
      _trackingController?.removeListener(_handleTrackingChanged);
      _trackingController = tracker;
      _trackingController?.addListener(_handleTrackingChanged);
    }

    if (profileRepositoriesChanged && !triggeredDashboardLoad) {
      unawaited(_loadProfileMetrics());
    }
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final repositoryChanged =
        oldWidget.dashboardRepository != widget.dashboardRepository;
    final refreshVersionChanged =
        oldWidget.refreshVersion != widget.refreshVersion;
    if (repositoryChanged || refreshVersionChanged) {
      final repository =
          widget.dashboardRepository ??
          HomeDashboardRepositoryScope.maybeOf(context);
      if (!identical(repository, _repository)) {
        _ownerSubscription?.cancel();
        _repository = repository;
        _knownOwner = repository?.currentUserId();
        _ownerSubscription = repository?.authenticatedUserChanges?.listen(
          (_) => _checkAccountIdentity(),
        );
        _profileMetricsRevision++;
        _summary = null;
        _stepsSummaryOwner = null;
        _stepsSummaryDate = null;
        _stepsRecordFromLocalFallback = false;
        _homeSummaryCachedAt = null;
        _lastOnlineSummaryAt = null;
        _weightUnit = WeightUnit.kg;
        _measurementUnit = MeasurementSystem.metric;
        _heightCm = null;
        _fitnessProfileWeightKg = null;
        _profileMetricsOwner = null;
      }
      final boundaryRefreshJustRan =
          !repositoryChanged &&
          refreshVersionChanged &&
          _consumeRecentBoundaryRefresh();
      if (!boundaryRefreshJustRan) {
        unawaited(_loadDashboard());
      }
      if (repositoryChanged) {
        _automaticBoundaryRefreshAt = null;
        _automaticBoundaryRefreshDate = null;
        _loadDisplayName();
      }
    }
    if (!identical(oldWidget.trackingController, widget.trackingController)) {
      final tracker =
          widget.trackingController ??
          AutomaticStepTrackerScope.maybeOf(context);
      if (!identical(tracker, _trackingController)) {
        _trackingController?.removeListener(_handleTrackingChanged);
        _trackingController = tracker;
        _trackingController?.addListener(_handleTrackingChanged);
      }
    }
  }

  void _handleTrackingChanged() {
    if (!mounted || _summary == null) return;
    setState(() {});
  }

  HomeDashboardDailySummary _applyLiveSteps(HomeDashboardDailySummary base) {
    final live = _trackingController?.snapshot;
    final knownOwner = _knownOwner;
    if (live == null ||
        knownOwner == null ||
        live.ownerUserId == null ||
        !_sameOwner(live.ownerUserId, knownOwner) ||
        live.activeDate != base.date ||
        live.todaySteps == null) {
      return base;
    }
    final stepsSection = base.steps;
    if (stepsSection is! HomeDashboardAvailable<HomeDashboardStepsSummary>) {
      return base;
    }
    final stepsValue = stepsSection.value;
    final baseRecord = stepsValue.record;

    bool shouldOverlay = false;
    if (baseRecord == null) {
      shouldOverlay =
          live.isEnabled &&
          live.todaySteps! > 0 &&
          (!live.isManualBaseline || live.lastSyncedUpdatedAt == null);
    } else if (baseRecord.source == StepRecordingSource.manual) {
      shouldOverlay =
          live.manualBaselineUpdatedAt != null &&
          live.manualBaselineUpdatedAt!.isAtSameMomentAs(
            baseRecord.updatedAt,
          ) &&
          live.todaySteps! != baseRecord.stepCount;
    } else if (baseRecord.source == StepRecordingSource.device) {
      shouldOverlay =
          live.todaySteps! != baseRecord.stepCount &&
          live.checkpointUpdatedAt != null &&
          !live.checkpointUpdatedAt!.isBefore(baseRecord.updatedAt) &&
          (_stepsRecordFromLocalFallback ||
              live.lastSyncedUpdatedAt == null ||
              !baseRecord.updatedAt.isAfter(live.lastSyncedUpdatedAt!));
    }

    if (!shouldOverlay) return base;

    final ts = (live.checkpointUpdatedAt ?? _now()).toUtc();
    final overlayRecord = DailyStepRecord(
      id: baseRecord?.id ?? '00000000-0000-4000-8000-000000000000',
      ownerUserId: knownOwner,
      calendarDate: base.date,
      stepCount: live.todaySteps!,
      source: StepRecordingSource.device,
      createdAt: baseRecord?.createdAt ?? ts,
      updatedAt: baseRecord != null && baseRecord.updatedAt.isAfter(ts)
          ? baseRecord.updatedAt
          : ts,
    );
    return HomeDashboardDailySummary(
      date: base.date,
      workouts: base.workouts,
      nutrition: base.nutrition,
      hydration: base.hydration,
      steps: HomeDashboardAvailable(
        HomeDashboardStepsSummary(record: overlayRecord, goal: stepsValue.goal),
        partial: stepsSection.partial,
      ),
      weight: base.weight,
      fitnessTargets: base.fitnessTargets,
    );
  }

  bool _consumeRecentBoundaryRefresh() {
    final refreshedAt = _automaticBoundaryRefreshAt;
    final refreshedDate = _automaticBoundaryRefreshDate;
    final now = _now();
    final sameDate =
        refreshedDate != null && refreshedDate == _calendarDay(now);
    final recent =
        refreshedAt != null &&
        now.difference(refreshedAt).abs() <= const Duration(seconds: 2);
    _automaticBoundaryRefreshAt = null;
    _automaticBoundaryRefreshDate = null;
    return sameDate && recent;
  }

  @override
  void dispose() {
    _loadRevision++;
    _profileRevision++;
    _profileMetricsRevision++;
    WidgetsBinding.instance.removeObserver(this);
    _dateBoundaryTimer?.cancel();
    _sessionController?.removeListener(_handleAuthSessionChanged);
    _trackingController?.removeListener(_handleTrackingChanged);
    _scrollController.dispose();
    unawaited(_ownerSubscription?.cancel());
    super.dispose();
  }

  void _handleAuthSessionChanged() {
    if (!mounted) return;
    _checkAccountIdentity();
    final controller = _sessionController;
    final hasSessionIdentity =
        controller != null &&
        (controller.status == AuthSessionStatus.authenticated ||
            (controller.status == AuthSessionStatus.unavailable &&
                controller.userId != null));
    if (controller != null && !hasSessionIdentity) {
      final unauthenticated =
          controller.status == AuthSessionStatus.unauthenticated;
      _profileRevision++;
      _profileMetricsRevision++;
      if (unauthenticated) {
        _loadRevision++;
      }
      setState(() {
        if (unauthenticated) {
          _summary = null;
          _stepsSummaryOwner = null;
          _stepsSummaryDate = null;
          _stepsRecordFromLocalFallback = false;
          _homeSummaryCachedAt = null;
          _lastOnlineSummaryAt = null;
          _knownOwner = null;
          _loading = false;
        }
        _displayName = null;
        _weightUnit = WeightUnit.kg;
        _measurementUnit = MeasurementSystem.metric;
        _heightCm = null;
        _fitnessProfileWeightKg = null;
        _profileMetricsOwner = null;
      });
    }
  }

  void _checkAccountIdentity() {
    final owner = _repository?.currentUserId();
    if (_sameOwner(owner, _knownOwner)) return;
    _knownOwner = owner;
    _loadRevision++;
    _profileRevision++;
    _profileMetricsRevision++;
    setState(() {
      _summary = null;
      _stepsSummaryOwner = null;
      _stepsSummaryDate = null;
      _stepsRecordFromLocalFallback = false;
      _homeSummaryCachedAt = null;
      _lastOnlineSummaryAt = null;
      _displayName = null;
      _weightUnit = WeightUnit.kg;
      _measurementUnit = MeasurementSystem.metric;
      _heightCm = null;
      _fitnessProfileWeightKg = null;
      _profileMetricsOwner = null;
      _loadError = null;
      _loading = true;
    });
    _loadDisplayName();
    unawaited(_loadProfileMetrics());
    unawaited(_loadDashboard());
  }

  double? _validatedWeightKg(double? value) {
    if (value == null) return null;
    try {
      return validateWeightKg(value, 'weight_kg');
    } on WeightValidationException {
      return null;
    }
  }

  String? _profileMetricsOwner;

  static bool _isTransientProfileFailure(ProfileFailureKind kind) =>
      kind == ProfileFailureKind.unavailable ||
      kind == ProfileFailureKind.unexpected;

  Future<void> _loadProfileMetrics() async {
    final revision = ++_profileMetricsRevision;
    final profileRepository = _profileRepositories?.profile;
    final fitnessRepository = _profileRepositories?.fitnessProfile;
    if (profileRepository == null && fitnessRepository == null) {
      _profileMetricsOwner = null;
      if (mounted &&
          (_weightUnit != WeightUnit.kg ||
              _measurementUnit != MeasurementSystem.metric ||
              _heightCm != null ||
              _fitnessProfileWeightKg != null)) {
        setState(() {
          _weightUnit = WeightUnit.kg;
          _measurementUnit = MeasurementSystem.metric;
          _heightCm = null;
          _fitnessProfileWeightKg = null;
        });
      }
      return;
    }

    final dashboardOwner = _repository?.currentUserId();
    final owner = _repository != null
        ? dashboardOwner
        : (profileRepository?.currentUserId ??
              fitnessRepository?.currentUserId);
    if (owner == null) {
      _profileMetricsOwner = null;
      if (mounted &&
          (_weightUnit != WeightUnit.kg ||
              _measurementUnit != MeasurementSystem.metric ||
              _heightCm != null ||
              _fitnessProfileWeightKg != null)) {
        setState(() {
          _weightUnit = WeightUnit.kg;
          _measurementUnit = MeasurementSystem.metric;
          _heightCm = null;
          _fitnessProfileWeightKg = null;
        });
      }
      return;
    }

    Future<({PersonalProfile? profile, bool transientFailure})>
    readPersonalProfile() async {
      final repo = profileRepository;
      if (repo == null) return (profile: null, transientFailure: false);
      final repoOwner = repo.currentUserId;
      if (repoOwner == null || !_sameOwner(repoOwner, owner)) {
        return (profile: null, transientFailure: false);
      }
      try {
        final result = await repo.loadCurrentProfile();
        final currentDashboardOwner = _repository?.currentUserId();
        if (revision != _profileMetricsRevision ||
            !_sameOwner(repo.currentUserId, repoOwner) ||
            (_repository != null &&
                !_sameOwner(currentDashboardOwner, owner)) ||
            !_sameOwner(_knownOwner, owner)) {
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
      final repo = fitnessRepository;
      if (repo == null) return (profile: null, transientFailure: false);
      final repoOwner = repo.currentUserId;
      if (repoOwner == null || !_sameOwner(repoOwner, owner)) {
        return (profile: null, transientFailure: false);
      }
      try {
        final result = await repo.loadCurrentFitnessProfile();
        final currentDashboardOwner = _repository?.currentUserId();
        if (revision != _profileMetricsRevision ||
            !_sameOwner(repo.currentUserId, repoOwner) ||
            (_repository != null &&
                !_sameOwner(currentDashboardOwner, owner)) ||
            !_sameOwner(_knownOwner, owner)) {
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

    final results = await Future.wait<Object?>([
      readPersonalProfile(),
      readFitnessProfile(),
    ]);
    if (!mounted || revision != _profileMetricsRevision) return;
    final currentDashboardOwner = _repository?.currentUserId();
    if ((_repository != null && !_sameOwner(currentDashboardOwner, owner)) ||
        !_sameOwner(_knownOwner, owner)) {
      return;
    }

    final personalRead =
        results[0] as ({PersonalProfile? profile, bool transientFailure});
    final fitnessRead =
        results[1] as ({FitnessProfile? profile, bool transientFailure});
    final hasPriorForOwner = _sameOwner(_profileMetricsOwner, owner);

    final nextWeightUnit = fitnessRead.transientFailure && hasPriorForOwner
        ? _weightUnit
        : (fitnessRead.profile?.preferredWeightUnit ?? WeightUnit.kg);
    final nextMeasurementUnit =
        personalRead.transientFailure && hasPriorForOwner
        ? _measurementUnit
        : (personalRead.profile?.preferredMeasurementUnit ??
              MeasurementSystem.metric);
    final nextHeightCm = personalRead.transientFailure && hasPriorForOwner
        ? _heightCm
        : personalRead.profile?.heightCm;
    final nextFitnessWeightKg = fitnessRead.transientFailure && hasPriorForOwner
        ? _fitnessProfileWeightKg
        : _validatedWeightKg(fitnessRead.profile?.currentWeightKg);

    _profileMetricsOwner = owner;
    if (_weightUnit != nextWeightUnit ||
        _measurementUnit != nextMeasurementUnit ||
        _heightCm != nextHeightCm ||
        _fitnessProfileWeightKg != nextFitnessWeightKg) {
      setState(() {
        _weightUnit = nextWeightUnit;
        _measurementUnit = nextMeasurementUnit;
        _heightCm = nextHeightCm;
        _fitnessProfileWeightKg = nextFitnessWeightKg;
      });
    }
  }

  Future<void> _loadDisplayName() async {
    final revision = ++_profileRevision;
    final controller = _sessionController;
    final hasSessionIdentity =
        controller != null &&
        (controller.status == AuthSessionStatus.authenticated ||
            (controller.status == AuthSessionStatus.unavailable &&
                controller.userId != null));
    if (!hasSessionIdentity) {
      if (mounted) setState(() => _displayName = null);
      return;
    }
    final AuthAccountResult result;
    try {
      result = await controller.getAccountProfile();
    } on Object {
      if (!mounted || revision != _profileRevision) return;
      setState(() => _displayName = null);
      return;
    }
    if (!mounted || revision != _profileRevision) return;
    final name = result is AuthAccountLoaded
        ? result.profile.fullName?.trim()
        : null;
    setState(() => _displayName = name == null || name.isEmpty ? null : name);
  }

  StepCheckpointStore get _checkpointStore =>
      widget.checkpointStore ??
      (_defaultCheckpointStore ??= LocalStepCheckpointStore());

  StepSyncQueueStore get _syncQueueStore =>
      widget.syncQueueStore ??
      (_defaultSyncQueueStore ??= LocalStepSyncQueueStore());

  LocalHomeDailySummaryCache get _dailySummaryCache =>
      widget.dailySummaryCache ??
      (_defaultDailySummaryCache ??= LocalHomeDailySummaryCache(
        clock: widget.clock,
      ));

  static bool _isTransientStepsReason(HomeDashboardUnavailableReason reason) =>
      reason == HomeDashboardUnavailableReason.unavailable ||
      reason == HomeDashboardUnavailableReason.unexpected;

  HomeDashboardAvailable<StepGoal?>? _extractPriorSameOwnerGoal(String owner) {
    if (!_sameOwner(_stepsSummaryOwner, owner)) return null;
    final priorSteps = _summary?.steps;
    if (priorSteps is! HomeDashboardAvailable<HomeDashboardStepsSummary>) {
      return null;
    }
    final priorGoal = priorSteps.value.goal;
    if (priorGoal is! HomeDashboardAvailable<StepGoal?>) return null;
    final goalValue = priorGoal.value;
    if (goalValue != null && !_sameOwner(goalValue.userId, owner)) {
      return null;
    }
    return priorGoal;
  }

  DailyStepRecord? _extractPriorSameDayStepRecord(
    String owner,
    DateTime todayCarrier,
  ) {
    if (!_sameOwner(_stepsSummaryOwner, owner) ||
        _stepsSummaryDate != todayCarrier) {
      return null;
    }
    final priorSteps = _summary?.steps;
    if (priorSteps is! HomeDashboardAvailable<HomeDashboardStepsSummary>) {
      return null;
    }
    final record = priorSteps.value.record;
    if (record == null ||
        !_sameOwner(record.ownerUserId, owner) ||
        record.calendarDate != todayCarrier) {
      return null;
    }
    return record;
  }

  Future<DailyStepRecord?> _loadLocalStepsRecord({
    required String owner,
    required DateTime todayCarrier,
    required int revision,
  }) async {
    Future<DailyStepCheckpoint?> readCheckpoint() async {
      try {
        final result = await _checkpointStore.load(ownerUserId: owner);
        if (revision != _loadRevision ||
            !_sameOwner(_repository?.currentUserId(), owner)) {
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
        // Ignore unavailable or corrupt local checkpoint storage during fallback.
      }
      return null;
    }

    Future<PendingStepSyncBatch?> readTodayBatch() async {
      try {
        final result = await _syncQueueStore.load(ownerUserId: owner);
        if (revision != _loadRevision ||
            !_sameOwner(_repository?.currentUserId(), owner)) {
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
        // Ignore unavailable or corrupt local sync queue storage during fallback.
      }
      return null;
    }

    final results = await Future.wait<Object?>([
      readCheckpoint(),
      readTodayBatch(),
    ]);
    if (!mounted ||
        revision != _loadRevision ||
        !_sameOwner(_repository?.currentUserId(), owner) ||
        !_sameOwner(_knownOwner, owner)) {
      return null;
    }

    final checkpoint = results[0] as DailyStepCheckpoint?;
    final batch = results[1] as PendingStepSyncBatch?;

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

    final int resolvedSteps;
    final DateTime resolvedUpdatedAt;
    if (usableCheckpoint != null && batch != null) {
      final preferBatch =
          batch.lastUpdatedAt.isAfter(usableCheckpoint.updatedAt) ||
          (batch.lastUpdatedAt.isAtSameMomentAs(usableCheckpoint.updatedAt) &&
              batch.targetStepCount >= usableCheckpoint.accumulatedSteps);
      if (preferBatch) {
        resolvedSteps = batch.targetStepCount;
        resolvedUpdatedAt = batch.lastUpdatedAt.toUtc();
      } else {
        resolvedSteps = usableCheckpoint.accumulatedSteps;
        resolvedUpdatedAt = usableCheckpoint.updatedAt.toUtc();
      }
    } else if (batch != null) {
      resolvedSteps = batch.targetStepCount;
      resolvedUpdatedAt = batch.lastUpdatedAt.toUtc();
    } else if (usableCheckpoint != null) {
      resolvedSteps = usableCheckpoint.accumulatedSteps;
      resolvedUpdatedAt = usableCheckpoint.updatedAt.toUtc();
    } else {
      return null;
    }

    try {
      return DailyStepRecord(
        id: '00000000-0000-4000-8000-000000000000',
        ownerUserId: owner,
        calendarDate: todayCarrier,
        stepCount: resolvedSteps,
        source: StepRecordingSource.device,
        createdAt: resolvedUpdatedAt,
        updatedAt: resolvedUpdatedAt,
      );
    } on DailyStepsValidationException {
      return null;
    }
  }

  Future<
    ({
      HomeDashboardAvailable<HomeDashboardStepsSummary> section,
      bool usedLocal,
    })?
  >
  _resolveStepsFallbackSection({
    required String owner,
    required DateTime todayCarrier,
    required int revision,
    required HomeDashboardUnavailableReason failureReason,
  }) async {
    final priorGoalSection = _extractPriorSameOwnerGoal(owner);
    final priorRecord = _extractPriorSameDayStepRecord(owner, todayCarrier);
    final localRecord = await _loadLocalStepsRecord(
      owner: owner,
      todayCarrier: todayCarrier,
      revision: revision,
    );
    if (!mounted ||
        revision != _loadRevision ||
        !_sameOwner(_repository?.currentUserId(), owner) ||
        !_sameOwner(_knownOwner, owner)) {
      return null;
    }

    DailyStepRecord? nextRecord;
    var usedLocal = false;
    if (priorRecord != null) {
      if (priorRecord.source != StepRecordingSource.device) {
        nextRecord = priorRecord;
      } else if (localRecord != null &&
          !localRecord.updatedAt.isBefore(priorRecord.updatedAt)) {
        nextRecord = localRecord;
        usedLocal = true;
      } else {
        nextRecord = priorRecord;
      }
    } else if (localRecord != null) {
      nextRecord = localRecord;
      usedLocal = true;
    }

    final nextGoal =
        priorGoalSection ?? HomeDashboardUnavailable<StepGoal?>(failureReason);
    if (nextRecord == null && priorGoalSection == null) {
      return null;
    }
    return (
      section: HomeDashboardAvailable<HomeDashboardStepsSummary>(
        HomeDashboardStepsSummary(record: nextRecord, goal: nextGoal),
        partial: true,
      ),
      usedLocal: usedLocal,
    );
  }

  static HomeDashboardDailySummary _replaceStepsSection(
    HomeDashboardDailySummary base,
    HomeDashboardSection<HomeDashboardStepsSummary> steps,
  ) => HomeDashboardDailySummary(
    date: base.date,
    workouts: base.workouts,
    nutrition: base.nutrition,
    hydration: base.hydration,
    steps: steps,
    weight: base.weight,
    fitnessTargets: base.fitnessTargets,
  );

  Future<void> _handleTransientLoadDailyFailure({
    required HomeDashboardRepository repository,
    required String? owner,
    required DateTime todayCarrier,
    required int revision,
  }) async {
    if (owner != null) {
      final restored = await _resolveStepsFallbackSection(
        owner: owner,
        todayCarrier: todayCarrier,
        revision: revision,
        failureReason: HomeDashboardUnavailableReason.unavailable,
      );
      if (!mounted || revision != _loadRevision) return;
      if (!_sameOwner(repository.currentUserId(), owner)) {
        _checkAccountIdentity();
        return;
      }

      final priorSameDaySummary =
          _summary != null &&
              _sameOwner(_stepsSummaryOwner, owner) &&
              _stepsSummaryDate == todayCarrier &&
              _summary!.date == todayCarrier
          ? _summary!
          : null;

      if (restored != null) {
        var nextSummary = priorSameDaySummary != null
            ? _replaceStepsSection(priorSameDaySummary, restored.section)
            : HomeDashboardDailySummary(
                date: todayCarrier,
                workouts: const HomeDashboardUnavailable(
                  HomeDashboardUnavailableReason.unavailable,
                ),
                nutrition: const HomeDashboardUnavailable(
                  HomeDashboardUnavailableReason.unavailable,
                ),
                hydration: const HomeDashboardUnavailable(
                  HomeDashboardUnavailableReason.unavailable,
                ),
                steps: restored.section,
                weight: const HomeDashboardUnavailable(
                  HomeDashboardUnavailableReason.unavailable,
                ),
                fitnessTargets: const HomeDashboardUnavailable(
                  HomeDashboardUnavailableReason.unavailable,
                ),
              );
        DateTime? cachedAt = priorSameDaySummary != null
            ? (_homeSummaryCachedAt ?? _lastOnlineSummaryAt)
            : null;
        if (LocalHomeDailySummaryCache.hasTransientNonStepsFailure(
          nextSummary,
        )) {
          final restoredNonSteps = await _dailySummaryCache
              .restoreTransientSections(owner, liveSummary: nextSummary);
          if (!mounted || revision != _loadRevision) return;
          if (!_sameOwner(repository.currentUserId(), owner)) {
            _checkAccountIdentity();
            return;
          }
          if (restoredNonSteps.usedCache) {
            nextSummary = restoredNonSteps.summary;
            cachedAt ??= restoredNonSteps.oldestCachedAt;
          }
        }
        setState(() {
          _summary = nextSummary;
          _stepsSummaryOwner = owner;
          _stepsSummaryDate = todayCarrier;
          _stepsRecordFromLocalFallback = restored.usedLocal;
          _homeSummaryCachedAt = cachedAt;
          _loading = false;
          _loadError = priorSameDaySummary != null
              ? 'Today’s dashboard could not be loaded. Try again.'
              : null;
        });
        return;
      }

      final cachedOnly = await _dailySummaryCache.restoreForFullTransientFailure(
        owner,
        date: todayCarrier,
        stepsSection: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
      );
      if (!mounted || revision != _loadRevision) return;
      if (!_sameOwner(repository.currentUserId(), owner)) {
        _checkAccountIdentity();
        return;
      }
      if (cachedOnly != null) {
        setState(() {
          _summary = cachedOnly.summary;
          _stepsSummaryOwner = owner;
          _stepsSummaryDate = todayCarrier;
          _stepsRecordFromLocalFallback = false;
          _homeSummaryCachedAt = cachedOnly.oldestCachedAt;
          _loading = false;
          _loadError = null;
        });
        return;
      }
      if (priorSameDaySummary != null) {
        setState(() {
          _homeSummaryCachedAt = _homeSummaryCachedAt ?? _lastOnlineSummaryAt;
          _loading = false;
          _loadError = 'Today’s dashboard could not be loaded. Try again.';
        });
        return;
      }
    }

    setState(() {
      _loading = false;
      _loadError = 'Today’s dashboard could not be loaded. Try again.';
    });
  }

  Future<void> _loadDashboard() async {
    final repository = _repository;
    final revision = ++_loadRevision;
    final owner = repository?.currentUserId();
    final selectedDate = _now();
    final todayCarrier = stepsCalendarDate(selectedDate);
    _lastDailyRequestDate = _calendarDay(selectedDate);
    setState(() {
      _loading = true;
      _loadError = null;
      if (!_sameOwner(owner, _knownOwner)) {
        _knownOwner = owner;
        _profileRevision++;
        _profileMetricsRevision++;
        _summary = null;
        _stepsSummaryOwner = null;
        _stepsSummaryDate = null;
        _stepsRecordFromLocalFallback = false;
        _homeSummaryCachedAt = null;
        _lastOnlineSummaryAt = null;
        _displayName = null;
        _weightUnit = WeightUnit.kg;
        _measurementUnit = MeasurementSystem.metric;
        _heightCm = null;
        _fitnessProfileWeightKg = null;
        _profileMetricsOwner = null;
      }
    });
    unawaited(_loadProfileMetrics());
    if (repository == null) {
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _loading = false;
        _loadError = 'Daily dashboard data is unavailable right now.';
      });
      return;
    }

    final HomeDashboardLoadResult result;
    try {
      result = await repository.loadDaily(selectedDate);
    } on Object {
      if (!mounted || revision != _loadRevision) return;
      if (!_sameOwner(repository.currentUserId(), owner)) {
        _checkAccountIdentity();
        return;
      }
      await _handleTransientLoadDailyFailure(
        repository: repository,
        owner: owner,
        todayCarrier: todayCarrier,
        revision: revision,
      );
      return;
    }
    if (!mounted || revision != _loadRevision) return;
    if (!_sameOwner(repository.currentUserId(), owner)) {
      _checkAccountIdentity();
      return;
    }
    switch (result) {
      case HomeDashboardLoaded(:final summary):
        var nextSummary = summary;
        var usedLocalFallback = false;
        final stepsSection = summary.steps;
        if (owner != null) {
          switch (stepsSection) {
            case HomeDashboardUnavailable<HomeDashboardStepsSummary>(
              :final reason,
            ):
              if (_isTransientStepsReason(reason)) {
                final restored = await _resolveStepsFallbackSection(
                  owner: owner,
                  todayCarrier: summary.date,
                  revision: revision,
                  failureReason: reason,
                );
                if (!mounted || revision != _loadRevision) return;
                if (!_sameOwner(repository.currentUserId(), owner)) {
                  _checkAccountIdentity();
                  return;
                }
                if (restored != null) {
                  nextSummary = _replaceStepsSection(summary, restored.section);
                  usedLocalFallback = restored.usedLocal;
                }
              }
            case HomeDashboardAvailable<HomeDashboardStepsSummary>(
              :final value,
            ):
              final goalSection = value.goal;
              if (goalSection is HomeDashboardUnavailable<StepGoal?> &&
                  _isTransientStepsReason(goalSection.reason)) {
                final priorGoalSection = _extractPriorSameOwnerGoal(owner);
                if (priorGoalSection != null) {
                  nextSummary = _replaceStepsSection(
                    summary,
                    HomeDashboardAvailable<HomeDashboardStepsSummary>(
                      HomeDashboardStepsSummary(
                        record: value.record,
                        goal: priorGoalSection,
                      ),
                      partial: true,
                    ),
                  );
                }
              }
          }
        }
        DateTime? homeCachedAt;
        final now = _now();
        if (owner != null) {
          if (LocalHomeDailySummaryCache.hasTransientNonStepsFailure(
            nextSummary,
          )) {
            final cachedRestore = await _dailySummaryCache
                .restoreTransientSections(owner, liveSummary: nextSummary);
            if (!mounted || revision != _loadRevision) return;
            if (!_sameOwner(repository.currentUserId(), owner)) {
              _checkAccountIdentity();
              return;
            }
            if (cachedRestore.usedCache) {
              nextSummary = cachedRestore.summary;
              homeCachedAt = cachedRestore.oldestCachedAt;
            }
          }
          unawaited(
            _dailySummaryCache.writeAvailableSections(
              owner,
              summary: summary,
              cachedAt: now,
            ),
          );
        }
        setState(() {
          _summary = nextSummary;
          _stepsSummaryOwner = owner;
          _stepsSummaryDate = nextSummary.date;
          _stepsRecordFromLocalFallback = usedLocalFallback;
          _homeSummaryCachedAt = homeCachedAt;
          if (homeCachedAt == null) {
            _lastOnlineSummaryAt = now;
          }
          _loading = false;
          _loadError = null;
        });
      case HomeDashboardLoadFailure(:final reason):
        if (reason == HomeDashboardLoadFailureReason.unexpected) {
          await _handleTransientLoadDailyFailure(
            repository: repository,
            owner: owner,
            todayCarrier: todayCarrier,
            revision: revision,
          );
          return;
        }
        setState(() {
          if (reason == HomeDashboardLoadFailureReason.unauthenticated ||
              reason == HomeDashboardLoadFailureReason.ownershipMismatch ||
              reason == HomeDashboardLoadFailureReason.permissionDenied) {
            _summary = null;
            _stepsSummaryOwner = null;
            _stepsSummaryDate = null;
            _stepsRecordFromLocalFallback = false;
            _homeSummaryCachedAt = null;
            _lastOnlineSummaryAt = null;
          }
          _loading = false;
          _loadError = 'Today’s dashboard could not be loaded. Try again.';
        });
      case HomeDashboardSuperseded():
        if (!_sameOwner(repository.currentUserId(), _knownOwner)) {
          _checkAccountIdentity();
        }
    }
  }

  Future<void> _refreshOverview() async {
    await _loadDashboard();
  }

  Future<T?> _pushRoute<T>(Route<T> route) async {
    if (_navigating || !mounted) return null;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return null;
    _navigating = true;
    try {
      return await Navigator.of(context).push<T>(route);
    } finally {
      _navigating = false;
    }
  }

  void _openWorkouts() {
    if (_navigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final onOpenWorkouts = widget.onOpenWorkouts;
    if (onOpenWorkouts != null) {
      onOpenWorkouts();
    } else {
      _showUnavailableFeature('Workouts');
    }
  }

  void _openNutrition() {
    if (_navigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final onOpenNutrition = widget.onOpenNutrition;
    if (onOpenNutrition != null) {
      onOpenNutrition();
    } else {
      _showUnavailableFeature('Nutrition');
    }
  }

  Future<void> _openHydration() async {
    if (_navigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    await _pushRoute<void>(
      MaterialPageRoute<void>(
        builder: (_) => HydrationPage(
          entryRepository: HydrationRepositoryScope.entriesOf(context),
          goalRepository: HydrationRepositoryScope.goalsOf(context),
        ),
      ),
    );
    if (mounted) await _refreshOverview();
  }

  Future<void> _openSteps() async {
    if (_navigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    await _pushRoute<void>(
      MaterialPageRoute<void>(
        builder: (_) => DailyStepsPage(
          repository: DailyStepsRepositoryScope.maybeOf(context),
          trackingController: _trackingController,
        ),
      ),
    );
    if (mounted) await _refreshOverview();
  }

  Future<void> _openWeight() async {
    if (_navigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    await _pushRoute<void>(
      MaterialPageRoute<void>(
        builder: (_) => WeightManagementPage(
          repositories: WeightRepositoryScope.maybeOf(context),
        ),
      ),
    );
    if (mounted) await _refreshOverview();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final brand = context.brandColors;
    final date = _now();
    final currentOwner = _repository?.currentUserId();
    final signedOut =
        _sessionController != null &&
        _sessionController!.status == AuthSessionStatus.unauthenticated;
    final ownerMatches = !signedOut && _sameOwner(_knownOwner, currentOwner);
    final summary = ownerMatches ? _summary : null;
    final effectiveDisplayName = ownerMatches ? _displayName : null;
    final effectiveLoading = !signedOut && (_loading || !ownerMatches);
    final backgroundGradientColors = isDark
        ? [
            AppColors.midnightNavy.withValues(alpha: 0.78),
            AppColors.darkSurfaceElevated.withValues(alpha: 0.45),
            brand.electricLime.withValues(alpha: 0.16),
          ]
        : [
            AppColors.lightSurfaceRaised.withValues(alpha: 0.72),
            AppColors.dataBlue.withValues(alpha: 0.22),
            AppColors.midnightNavy.withValues(alpha: 0.14),
          ];
    final headerDecoration = BoxDecoration(
      color: isDark
          ? AppColors.midnightNavy.withValues(alpha: 0.56)
          : AppColors.lightSurfaceLow.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(AppRadii.card),
      border: Border.all(
        color: isDark
            ? brand.electricLime.withValues(alpha: 0.18)
            : theme.colorScheme.outlineVariant.withValues(alpha: 0.42),
      ),
    );

    return AmbientMotionHost(
      visible: widget.visible,
      duration: FitTrackMotion.ambientDrift,
      isolateRepaint: false,
      child: FitTrackAmbientBackdrop(
        key: const Key('home_dashboard_background_backdrop'),
        primaryStyle: FitTrackAmbientStyle.animatedGradient,
        gradientColors: backgroundGradientColors,
        intensity: isDark ? 0.60 : 0.48,
        opacity: isDark ? 0.14 : 0.10,
        visible: widget.visible,
        child: RefreshIndicator(
          onRefresh: _refreshOverview,
          child: SingleChildScrollView(
            key: const Key('home_dashboard_scroll_view'),
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentWide,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FitTrackAmbientBackdrop(
                      key: const Key('home_header_motion_backdrop'),
                      primaryStyle: FitTrackAmbientStyle.flowingLines,
                      accentColor: isDark
                          ? brand.electricLime
                          : AppColors.midnightNavy,
                      secondaryAccentColor: isDark
                          ? AppColors.darkDataBlue
                          : brand.electricLime,
                      intensity: isDark ? 0.68 : 0.72,
                      opacity: isDark ? 0.15 : 0.14,
                      visible: widget.visible,
                      staticBackgroundDecoration: headerDecoration,
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final compact = constraints.maxWidth < 480;
                          final introduction = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                effectiveDisplayName == null
                                    ? 'Welcome back'
                                    : 'Welcome, $effectiveDisplayName',
                                key: const Key('home_welcome_heading'),
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                MaterialLocalizations.of(context)
                                    .formatFullDate(date),
                                key: const Key('home_dashboard_date'),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          );
                          final refresh = IconButton(
                            key: const Key('home_dashboard_refresh'),
                            tooltip: 'Refresh dashboard',
                            onPressed: _loading
                                ? null
                                : () => _refreshOverview(),
                            icon: const Icon(Icons.refresh_rounded),
                          );
                          final brandWell = ExcludeSemantics(
                            child: SizedBox.square(
                              key: const Key('home_header_brand_well'),
                              dimension: AppSizes.compactIconWell,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: brand.surface,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.control,
                                  ),
                                  border: isDark
                                      ? Border.all(
                                          color: brand.electricLime.withValues(
                                            alpha: 0.35,
                                          ),
                                        )
                                      : null,
                                ),
                                child: Icon(
                                  Icons.home_rounded,
                                  color: brand.electricLime,
                                  size: AppIconSizes.standard,
                                ),
                              ),
                            ),
                          );
                          if (compact) {
                            final scaledBody = MediaQuery.textScalerOf(context)
                                .scale(14);
                            if (scaledBody >= 22) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [brandWell, refresh],
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  introduction,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                brandWell,
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(child: introduction),
                                refresh,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              brandWell,
                              const SizedBox(width: AppSpacing.md),
                              Expanded(child: introduction),
                              refresh,
                            ],
                          );
                        },
                      ),
                    ),
                    if (effectiveLoading && summary != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      const LinearProgressIndicator(
                        key: Key('home_dashboard_refreshing'),
                        semanticsLabel: 'Refreshing dashboard',
                      ),
                    ],
                    if (!signedOut &&
                        ownerMatches &&
                        summary != null &&
                        _homeSummaryCachedAt != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      CachedDataBanner(
                        key: const Key('home_cached_banner'),
                        cachedAt: _homeSummaryCachedAt!,
                        retryKey: const Key('home_cached_retry'),
                        onRetry: _loading ? null : _refreshOverview,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    if (effectiveLoading && summary == null)
                      const HomeDashboardLoadingContent(
                        key: Key('home_dashboard_loading_content'),
                      )
                    else if (summary == null)
                      _DashboardErrorState(
                        message:
                            _loadError ??
                            'Today’s dashboard could not be loaded. Try again.',
                        onRetry: _loadDashboard,
                        onOpenWorkouts:
                            widget.onOpenWorkouts ??
                            () => _showUnavailableFeature('Workouts'),
                        onOpenNutrition:
                            widget.onOpenNutrition ??
                            () => _showUnavailableFeature('Nutrition'),
                        onOpenHydration: _openHydration,
                        onOpenSteps: _openSteps,
                        onOpenWeight: _openWeight,
                        onOpenProgress:
                            widget.onOpenProgress ??
                            () => _showUnavailableFeature('Progress'),
                      )
                    else
                      Builder(
                        builder: (context) {
                          final effectiveSummary = _applyLiveSteps(summary);
                          final stepEstimate = _resolveStepEstimate(
                            effectiveSummary,
                          );
                          return HomeDashboardContent(
                            summary: effectiveSummary,
                            weightUnit: _weightUnit,
                            measurementUnit: _measurementUnit,
                            stepEstimate: stepEstimate,
                            onOpenWorkouts: _openWorkouts,
                            onOpenNutrition: _openNutrition,
                            onOpenHydration: _openHydration,
                            onOpenSteps: _openSteps,
                            onOpenWeight: _openWeight,
                          );
                        },
                      ),
                    if (_loadError != null &&
                        summary != null &&
                        _homeSummaryCachedAt == null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      _DashboardInlineError(
                        message: _loadError!,
                        onRetry: _loadDashboard,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xl),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  StepMetricsEstimate? _resolveStepEstimate(HomeDashboardDailySummary summary) {
    if (_repository != null &&
        !_sameOwner(_knownOwner, _repository!.currentUserId())) {
      return null;
    }
    final stepsSection = summary.steps;
    if (stepsSection is! HomeDashboardAvailable<HomeDashboardStepsSummary>) {
      return null;
    }
    final displayedSteps = stepsSection.value.record?.stepCount;
    final resolvedWeightKg = switch (summary.weight) {
      HomeDashboardAvailable<HomeDashboardWeightSummary>(:final value) =>
        _validatedWeightKg(
              value.latest != null &&
                      _sameOwner(value.latest!.ownerUserId, _knownOwner)
                  ? value.latest!.weightKg
                  : null,
            ) ??
            _fitnessProfileWeightKg,
      HomeDashboardUnavailable<HomeDashboardWeightSummary>(
        reason: HomeDashboardUnavailableReason.unauthenticated ||
            HomeDashboardUnavailableReason.ownershipMismatch,
      ) =>
        null,
      HomeDashboardUnavailable<HomeDashboardWeightSummary>() =>
        _fitnessProfileWeightKg,
    };
    return StepMetricsEstimator.estimate(
      steps: displayedSteps,
      heightCm: _heightCm,
      weightKg: resolvedWeightKg,
    );
  }

  void _showUnavailableFeature(String feature) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Open $feature from the navigation bar.')),
    );
  }
}

class _DashboardErrorState extends StatelessWidget {
  const _DashboardErrorState({
    required this.message,
    required this.onRetry,
    required this.onOpenWorkouts,
    required this.onOpenNutrition,
    required this.onOpenHydration,
    required this.onOpenSteps,
    required this.onOpenWeight,
    this.onOpenProgress,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOpenWorkouts;
  final VoidCallback onOpenNutrition;
  final VoidCallback onOpenHydration;
  final VoidCallback onOpenSteps;
  final VoidCallback onOpenWeight;
  final VoidCallback? onOpenProgress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: AppSizes.compactIconWell,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.errorContainer,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Icon(
                        Icons.cloud_off_outlined,
                        size: AppIconSizes.standard,
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Unable to load dashboard',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        message,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            AppActionButton(
              key: const Key('home_dashboard_retry'),
              label: 'Try again',
              leadingIcon: Icons.refresh,
              onPressed: onRetry,
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                TextButton(
                  onPressed: onOpenWorkouts,
                  child: const Text('Workouts'),
                ),
                TextButton(
                  onPressed: onOpenNutrition,
                  child: const Text('Nutrition'),
                ),
                TextButton(
                  key: const Key('home_open_hydration'),
                  onPressed: onOpenHydration,
                  child: const Text('Hydration'),
                ),
                TextButton(
                  key: const Key('home_open_daily_steps'),
                  onPressed: onOpenSteps,
                  child: const Text('Daily Steps'),
                ),
                TextButton(
                  key: const Key('home_open_weight_management'),
                  onPressed: onOpenWeight,
                  child: const Text('Weight Management'),
                ),
                if (onOpenProgress != null)
                  TextButton(
                    key: const Key('home_open_progress'),
                    onPressed: onOpenProgress,
                    child: const Text('Progress'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardInlineError extends StatelessWidget {
  const _DashboardInlineError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: AppCard(
        color: colors.errorContainer,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.sync_problem_outlined,
                size: AppIconSizes.standard,
                color: colors.onErrorContainer,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: colors.onErrorContainer,
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
