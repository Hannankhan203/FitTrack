import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../profile/domain/fitness_profile.dart';
import '../../profile/domain/personal_profile.dart';
import '../../profile/domain/profile_data_repositories.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/domain/profile_values.dart';
import '../../weight/domain/weight_record.dart';
import '../../weight/domain/weight_repository.dart';
import '../../weight/domain/weight_values.dart';
import '../domain/daily_step_checkpoint.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import '../domain/step_goal.dart';
import '../domain/step_goal_history_entry.dart';
import '../domain/step_metrics_estimator.dart';
import '../domain/step_notification_service.dart';
import '../domain/step_tracking_models.dart';
import 'automatic_step_tracker_controller.dart';
import 'step_formatters.dart';

/// Normalizes an owner user ID for strict account-isolation checks.
String? normalizeStepNotificationOwner(String? ownerUserId) {
  if (ownerUserId == null) return null;
  final normalized = ownerUserId.trim().toLowerCase();
  return normalized.isEmpty ? null : normalized;
}

/// Immutable owner-scoped profile, weight, unit, and dynamic daily step goal
/// context used to derive daily metrics and goal progress for FitTrack's
/// persistent notification.
@immutable
final class StepNotificationMetricsContext {
  const StepNotificationMetricsContext({
    this.ownerUserId,
    this.heightCm,
    this.weightKg,
    this.measurementUnit = MeasurementSystem.metric,
    this.dailyGoal,
  });

  const StepNotificationMetricsContext.empty({this.ownerUserId})
    : heightCm = null,
      weightKg = null,
      measurementUnit = MeasurementSystem.metric,
      dailyGoal = null;

  final String? ownerUserId;
  final double? heightCm;
  final double? weightKg;
  final MeasurementSystem measurementUnit;

  /// Effective daily step goal for the active owner, or `null` when no goal
  /// is configured. Never defaults to a hardcoded target.
  final int? dailyGoal;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepNotificationMetricsContext &&
          normalizeStepNotificationOwner(other.ownerUserId) ==
              normalizeStepNotificationOwner(ownerUserId) &&
          other.heightCm == heightCm &&
          other.weightKg == weightKg &&
          other.measurementUnit == measurementUnit &&
          other.dailyGoal == dailyGoal;

  @override
  int get hashCode => Object.hash(
    normalizeStepNotificationOwner(ownerUserId),
    heightCm,
    weightKg,
    measurementUnit,
    dailyGoal,
  );
}

/// Shared notification payload builder used by both foreground and background
/// notification paths so displayed steps, distance, active calories, and
/// dynamic daily goal progress match FitTrack's Dashboard calculations exactly.
StepNotificationPayload buildStepNotificationPayload(
  AutomaticStepTrackingSnapshot snapshot, {
  StepNotificationMetricsContext? metrics,
}) {
  final rawSteps = snapshot.todaySteps;
  final validSteps = rawSteps != null && rawSteps >= 0 ? rawSteps : null;
  if (validSteps == null) {
    return StepNotificationPayload(
      title: StepNotificationPayload.defaultTitle,
      body: StepNotificationPayload.fallbackBody,
      stepCount: null,
    );
  }

  final snapshotOwner = normalizeStepNotificationOwner(snapshot.ownerUserId);
  final metricsOwner = normalizeStepNotificationOwner(metrics?.ownerUserId);
  final effectiveMetrics =
      snapshotOwner != null && metrics != null && metricsOwner == snapshotOwner
      ? metrics
      : const StepNotificationMetricsContext.empty();
  final validatedGoal = _validatedDailyGoal(effectiveMetrics.dailyGoal);
  final hasValidWeight =
      _tryValidateWeightKg(effectiveMetrics.weightKg) != null;

  final estimate = StepMetricsEstimator.estimate(
    steps: validSteps,
    heightCm: effectiveMetrics.heightCm,
    weightKg: effectiveMetrics.weightKg,
  );

  final stepsText = '${formatStepCount(validSteps)} steps';
  final distance = estimate.distance;
  if (distance is! StepDistanceAvailable) {
    return StepNotificationPayload(
      title: StepNotificationPayload.defaultTitle,
      body: stepsText,
      stepCount: validSteps,
      displaySnapshot: StepNotificationDisplaySnapshot.create(
        stepCount: validSteps,
        distanceText: null,
        caloriesText: null,
        measurementUnit: effectiveMetrics.measurementUnit.name,
        dailyGoal: validatedGoal,
      ),
    );
  }

  final distanceText = formatWalkingDistanceResult(
    distance,
    unit: effectiveMetrics.measurementUnit,
  );
  final calories = estimate.activeCalories;
  final legacyCaloriesText = calories is StepActiveCaloriesAvailable
      ? formatActiveCaloriesResult(calories)
      : null;
  final body = legacyCaloriesText != null
      ? '$stepsText · Est. $distanceText · ~$legacyCaloriesText'
      : '$stepsText · Est. $distanceText';

  // Never fabricate 0 kcal in the redesigned snapshot when valid weight is missing.
  final snapshotCaloriesText =
      hasValidWeight && calories is StepActiveCaloriesAvailable
      ? formatActiveCaloriesResult(calories)
      : null;

  return StepNotificationPayload(
    title: StepNotificationPayload.defaultTitle,
    body: body,
    stepCount: validSteps,
    displaySnapshot: StepNotificationDisplaySnapshot.create(
      stepCount: validSteps,
      distanceText: distanceText,
      caloriesText: snapshotCaloriesText,
      measurementUnit: effectiveMetrics.measurementUnit.name,
      dailyGoal: validatedGoal,
    ),
  );
}

int? _validatedDailyGoal(int? goal) {
  if (goal == null || goal < 1 || goal > maxDailyStepGoal) {
    return null;
  }
  return goal;
}

double? _tryValidateWeightKg(double? weightKg) {
  if (weightKg == null) return null;
  try {
    return validateWeightKg(weightKg, 'weight_kg');
  } on WeightValidationException {
    return null;
  }
}

const int _projectionMaxStepCount = 1000000;
const double _projectionMinHeightCm = 30.0;
const double _projectionMaxHeightCm = 300.0;
final RegExp _projectionUuidRegex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

/// Builds a confirmed, owner-scoped, non-authoritative
/// [DisplayProjectionSeedPayload] from authoritative Dart tracker state and
/// cached [StepNotificationMetricsContext].
///
/// Returns `null` whenever state is incomplete, speculative, unowned,
/// non-canonical, rolled over/blocked, or lacks a valid sensor mode.
DisplayProjectionSeedPayload? buildDisplayProjectionSeedPayload({
  required AutomaticStepTrackingSnapshot snapshot,
  required DailyStepCheckpoint? checkpoint,
  required int? sessionEpoch,
  StepNotificationMetricsContext? metrics,
}) {
  if (!snapshot.initialized ||
      !snapshot.isEnabled ||
      !snapshot.permissionState.isAllowed ||
      snapshot.isRolloverBlocked ||
      snapshot.activeDate == null ||
      (snapshot.status != StepTrackingStatus.listening &&
          snapshot.status != StepTrackingStatus.idle)) {
    return null;
  }

  final owner = normalizeStepNotificationOwner(snapshot.ownerUserId);
  if (owner == null || !_projectionUuidRegex.hasMatch(owner)) {
    return null;
  }
  if (sessionEpoch == null || sessionEpoch <= 0) {
    return null;
  }

  final activeDate = snapshot.activeDate!;
  final matchingCheckpoint =
      checkpoint != null &&
          normalizeStepNotificationOwner(checkpoint.ownerUserId) == owner &&
          checkpoint.calendarDate == activeDate
      ? checkpoint
      : null;

  final int? baseAccumulatedSteps;
  if (snapshot.todaySteps != null && snapshot.todaySteps! >= 0) {
    baseAccumulatedSteps = snapshot.todaySteps;
  } else if (matchingCheckpoint != null &&
      matchingCheckpoint.accumulatedSteps >= 0) {
    baseAccumulatedSteps = matchingCheckpoint.accumulatedSteps;
  } else {
    baseAccumulatedSteps = null;
  }
  if (baseAccumulatedSteps == null ||
      baseAccumulatedSteps < 0 ||
      baseAccumulatedSteps > _projectionMaxStepCount) {
    return null;
  }

  final StepSensorKind sensorMode;
  if (matchingCheckpoint != null &&
      (matchingCheckpoint.sensorKind == StepSensorKind.stepCounter ||
          matchingCheckpoint.sensorKind == StepSensorKind.stepDetector)) {
    sensorMode = matchingCheckpoint.sensorKind;
  } else if (snapshot.activeSensor == StepSensorKind.stepCounter ||
      snapshot.activeSensor == StepSensorKind.stepDetector) {
    sensorMode = snapshot.activeSensor;
  } else {
    return null;
  }

  double? baseCounterValue;
  int? baseElapsedRealtimeMs;
  if (sensorMode == StepSensorKind.stepCounter &&
      matchingCheckpoint != null &&
      matchingCheckpoint.sensorKind == StepSensorKind.stepCounter &&
      matchingCheckpoint.lastCounterValue != null &&
      matchingCheckpoint.lastElapsedRealtimeMs != null) {
    final counter = matchingCheckpoint.lastCounterValue!;
    final elapsed = matchingCheckpoint.lastElapsedRealtimeMs!;
    if (counter >= 0 && counter <= _projectionMaxStepCount && elapsed >= 0) {
      baseCounterValue = counter.toDouble();
      baseElapsedRealtimeMs = elapsed;
    }
  }

  final metricsOwner = normalizeStepNotificationOwner(metrics?.ownerUserId);
  final effectiveMetrics = metrics != null && metricsOwner == owner
      ? metrics
      : const StepNotificationMetricsContext.empty();

  final rawHeight = effectiveMetrics.heightCm;
  final heightCm =
      rawHeight != null &&
          rawHeight.isFinite &&
          rawHeight >= _projectionMinHeightCm &&
          rawHeight <= _projectionMaxHeightCm
      ? rawHeight
      : null;

  double? weightKg;
  final rawWeight = effectiveMetrics.weightKg;
  if (rawWeight != null) {
    try {
      weightKg = validateWeightKg(rawWeight, 'weight_kg');
    } on WeightValidationException {
      weightKg = null;
    }
  }

  return DisplayProjectionSeedPayload(
    ownerUserId: owner,
    sessionEpoch: sessionEpoch,
    activeLocalDate: formatStepsDate(activeDate),
    baseAccumulatedSteps: baseAccumulatedSteps,
    sensorMode: sensorMode,
    baseCounterValue: baseCounterValue,
    baseElapsedRealtimeMs: baseElapsedRealtimeMs,
    heightCm: heightCm,
    weightKg: weightKg,
    measurementUnit: effectiveMetrics.measurementUnit.name,
    dailyGoal: _validatedDailyGoal(effectiveMetrics.dailyGoal),
  );
}

/// Lightweight, owner-isolated loader and cache of profile height, unit
/// preference, resolved weight, and effective dynamic daily step goal for
/// FitTrack's persistent step notification.
///
/// Mirrors FitTrack Dashboard weight precedence (latest valid saved weight
/// record, then fitness profile fallback weight when permitted), reads the
/// owner's effective daily goal from [DailyStepsRepository] (preferring
/// effective-dated [StepGoalHistoryRepository] entries), and discards stale
/// asynchronous responses across owner transitions and sign-out.
class StepNotificationMetricsController extends ChangeNotifier {
  StepNotificationMetricsController({
    this._profileRepositories,
    this._weightRepositories,
    this._dailyStepsRepository,
  });

  final ProfileDataRepositories? _profileRepositories;
  final WeightRepositories? _weightRepositories;
  final DailyStepsRepository? _dailyStepsRepository;

  String? _currentOwner;
  int _requestGeneration = 0;
  StepNotificationMetricsContext _metrics =
      const StepNotificationMetricsContext.empty();
  Future<void>? _inFlightLoad;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  /// Current normalized owner attached to this metrics context, if any.
  String? get currentOwner => _currentOwner;

  /// Latest cached metrics context, or an empty context when signed out.
  StepNotificationMetricsContext get metrics => _metrics;

  /// Returns cached metrics strictly scoped to [ownerUserId], or an empty
  /// context when signed out or owned by a different account.
  StepNotificationMetricsContext metricsForOwner(String? ownerUserId) {
    if (_disposed) return const StepNotificationMetricsContext.empty();
    final normalized = normalizeStepNotificationOwner(ownerUserId);
    if (normalized == null || normalized != _currentOwner) {
      return const StepNotificationMetricsContext.empty();
    }
    if (normalizeStepNotificationOwner(_metrics.ownerUserId) != normalized) {
      return StepNotificationMetricsContext.empty(ownerUserId: normalized);
    }
    return _metrics;
  }

  /// Synchronously clears cached metrics and invalidates any in-flight reads.
  void clear() {
    if (_disposed) return;
    _requestGeneration++;
    final hadState =
        _currentOwner != null ||
        _metrics != const StepNotificationMetricsContext.empty();
    _currentOwner = null;
    _metrics = const StepNotificationMetricsContext.empty();
    if (hadState) {
      notifyListeners();
    }
  }

  /// Attaches [ownerUserId] (clearing immediately on null or owner change) and
  /// loads the owner's height, unit preference, and resolved weight.
  Future<void> syncOwner(
    String? ownerUserId, {
    bool forceRefresh = false,
  }) async {
    if (_disposed) return;
    final nextOwner = normalizeStepNotificationOwner(ownerUserId);
    if (nextOwner == null) {
      clear();
      return;
    }

    if (nextOwner != _currentOwner) {
      final generation = ++_requestGeneration;
      _currentOwner = nextOwner;
      final cleared = StepNotificationMetricsContext.empty(
        ownerUserId: nextOwner,
      );
      final changed = _metrics != cleared;
      _metrics = cleared;
      if (changed) {
        notifyListeners();
      }
      await _startLoad(owner: nextOwner, generation: generation);
      return;
    }

    if (!forceRefresh) {
      await _inFlightLoad;
      return;
    }

    final generation = ++_requestGeneration;
    await _startLoad(owner: nextOwner, generation: generation);
  }

  /// Forces a fresh owner-scoped load of profile and weight metrics.
  Future<void> refreshForOwner(String? ownerUserId, {bool force = true}) =>
      syncOwner(ownerUserId, forceRefresh: force);

  @visibleForTesting
  Future<void> waitForPendingLoads() async {
    Future<void>? current;
    while (!identical(current, _inFlightLoad)) {
      current = _inFlightLoad;
      if (current != null) {
        await current;
      }
    }
  }

  Future<void> _startLoad({
    required String owner,
    required int generation,
  }) async {
    final future = _loadMetrics(owner: owner, generation: generation);
    _inFlightLoad = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightLoad, future)) {
        _inFlightLoad = null;
      }
    }
  }

  Future<void> _loadMetrics({
    required String owner,
    required int generation,
  }) async {
    if (_disposed ||
        generation != _requestGeneration ||
        _currentOwner != owner) {
      return;
    }

    final profileRepo = _profileRepositories?.profile;
    final fitnessRepo = _profileRepositories?.fitnessProfile;
    final weightRepos = _weightRepositories;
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
      if (profileRepo == null || !canReadProfile) {
        return (profile: null, transientFailure: false);
      }
      try {
        final result = await profileRepo.loadCurrentProfile();
        if (_disposed ||
            generation != _requestGeneration ||
            _currentOwner != owner ||
            (profileRepo.currentUserId != null &&
                !_sameOwner(profileRepo.currentUserId, owner))) {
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
              transientFailure:
                  kind == ProfileFailureKind.unavailable ||
                  kind == ProfileFailureKind.unexpected,
            );
        }
      } on Object {
        return (profile: null, transientFailure: true);
      }
    }

    Future<({FitnessProfile? profile, bool transientFailure})>
    readFitnessProfile() async {
      if (fitnessRepo == null || !canReadFitness) {
        return (profile: null, transientFailure: false);
      }
      try {
        final result = await fitnessRepo.loadCurrentFitnessProfile();
        if (_disposed ||
            generation != _requestGeneration ||
            _currentOwner != owner ||
            (fitnessRepo.currentUserId != null &&
                !_sameOwner(fitnessRepo.currentUserId, owner))) {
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
              transientFailure:
                  kind == ProfileFailureKind.unavailable ||
                  kind == ProfileFailureKind.unexpected,
            );
        }
      } on Object {
        return (profile: null, transientFailure: true);
      }
    }

    Future<({WeightRecord? record, bool blocked, bool transientFailure})>
    readLatestWeight() async {
      if (weightOwnerMismatchBeforeRead) {
        return (record: null, blocked: true, transientFailure: false);
      }
      if (weightRecordRepo == null || !canReadWeight) {
        return (record: null, blocked: false, transientFailure: false);
      }
      try {
        final result = await weightRecordRepo.getLatest();
        if (_disposed ||
            generation != _requestGeneration ||
            _currentOwner != owner) {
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
            final isTransient =
                !blocked &&
                (kind == WeightFailureKind.unavailable ||
                    kind == WeightFailureKind.unexpected);
            return (
              record: null,
              blocked: blocked,
              transientFailure: isTransient,
            );
        }
      } on Object {
        return (record: null, blocked: false, transientFailure: true);
      }
    }

    Future<({int? goal, bool transientFailure})>
    readEffectiveDailyGoal() async {
      final repo = _dailyStepsRepository;
      if (repo == null) return (goal: null, transientFailure: false);
      final now = DateTime.now();
      final localToday = DateTime(now.year, now.month, now.day);
      var historyTransientFailure = false;

      if (repo is StepGoalHistoryRepository) {
        try {
          final historyResult = await repo.listGoalHistory(through: localToday);
          if (_disposed ||
              generation != _requestGeneration ||
              _currentOwner != owner) {
            return (goal: null, transientFailure: true);
          }
          if (historyResult case DailyStepsSuccess<List<StepGoalHistoryEntry>>(
            :final value,
          )) {
            StepGoalHistoryEntry? effective;
            final todayKey = stepsCalendarDate(localToday);
            for (final entry in value) {
              if (!_sameOwner(entry.ownerUserId, owner)) continue;
              if (entry.effectiveDate.isAfter(todayKey)) continue;
              if (effective == null ||
                  !entry.effectiveDate.isBefore(effective.effectiveDate)) {
                effective = entry;
              }
            }
            if (effective != null) {
              return (
                goal: _validatedDailyGoal(effective.dailyTarget),
                transientFailure: false,
              );
            }
          } else if (historyResult
              case DailyStepsFailure<List<StepGoalHistoryEntry>>(:final kind)) {
            if (kind == DailyStepsFailureKind.unauthenticated ||
                kind == DailyStepsFailureKind.ownershipMismatch ||
                kind == DailyStepsFailureKind.permissionDenied) {
              return (goal: null, transientFailure: false);
            }
            if (kind == DailyStepsFailureKind.unavailable ||
                kind == DailyStepsFailureKind.unexpected) {
              historyTransientFailure = true;
            }
          }
        } on Object {
          // Fall through safely to getGoal() below if history query fails transiently.
          historyTransientFailure = true;
        }
      }

      try {
        final goalResult = await repo.getGoal();
        if (_disposed ||
            generation != _requestGeneration ||
            _currentOwner != owner) {
          return (goal: null, transientFailure: true);
        }
        if (goalResult case DailyStepsSuccess<StepGoal?>(:final value)) {
          if (value == null) {
            return (goal: null, transientFailure: historyTransientFailure);
          }
          if (!_sameOwner(value.userId, owner)) {
            return (goal: null, transientFailure: false);
          }
          return (
            goal: _validatedDailyGoal(value.dailyTarget),
            transientFailure: false,
          );
        }
        if (goalResult case DailyStepsFailure<StepGoal?>(:final kind)) {
          final isTransient =
              kind == DailyStepsFailureKind.unavailable ||
              kind == DailyStepsFailureKind.unexpected;
          return (goal: null, transientFailure: isTransient);
        }
      } on Object {
        return (goal: null, transientFailure: true);
      }
      return (goal: null, transientFailure: false);
    }

    final results = await Future.wait<Object?>([
      readPersonalProfile(),
      readFitnessProfile(),
      readLatestWeight(),
      readEffectiveDailyGoal(),
    ]);

    if (_disposed ||
        generation != _requestGeneration ||
        _currentOwner != owner) {
      return;
    }

    final personalRead =
        results[0] as ({PersonalProfile? profile, bool transientFailure});
    final fitnessRead =
        results[1] as ({FitnessProfile? profile, bool transientFailure});
    final weightRead =
        results[2]
            as ({WeightRecord? record, bool blocked, bool transientFailure});
    final goalRead = results[3] as ({int? goal, bool transientFailure});

    final hasPriorForOwner = _sameOwner(_metrics.ownerUserId, owner);
    final priorHeightCm = hasPriorForOwner ? _metrics.heightCm : null;
    final priorMeasurementUnit = hasPriorForOwner
        ? _metrics.measurementUnit
        : MeasurementSystem.metric;
    final priorWeightKg = hasPriorForOwner ? _metrics.weightKg : null;
    final priorGoal = hasPriorForOwner ? _metrics.dailyGoal : null;

    final effectiveDailyGoal = goalRead.transientFailure
        ? priorGoal
        : goalRead.goal;
    final nextHeightCm = personalRead.transientFailure
        ? priorHeightCm
        : personalRead.profile?.heightCm;
    final nextMeasurementUnit = personalRead.transientFailure
        ? priorMeasurementUnit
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

    final nextContext = StepNotificationMetricsContext(
      ownerUserId: owner,
      heightCm: nextHeightCm,
      weightKg: nextWeightKg,
      measurementUnit: nextMeasurementUnit,
      dailyGoal: effectiveDailyGoal,
    );

    if (_metrics != nextContext) {
      _metrics = nextContext;
      notifyListeners();
    }
  }

  static bool _sameOwner(String? a, String? b) {
    final normalizedA = normalizeStepNotificationOwner(a);
    final normalizedB = normalizeStepNotificationOwner(b);
    return normalizedA != null && normalizedA == normalizedB;
  }

  static double? _validatedWeightKg(double? weightKg) {
    if (weightKg == null) return null;
    try {
      return validateWeightKg(weightKg, 'weight_kg');
    } on WeightValidationException {
      return null;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _requestGeneration++;
    _currentOwner = null;
    _metrics = const StepNotificationMetricsContext.empty();
    super.dispose();
  }
}
