import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../../cardio/domain/cardio_activity.dart';
import '../../cardio/domain/cardio_activity_repository.dart';
import '../../progress/domain/tracking_schedule.dart';
import '../../settings/domain/tracking_schedule_preference.dart';
import '../../settings/presentation/tracking_preferences_controller.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../../workouts/domain/workout_models.dart';
import '../../workouts/domain/workout_repositories.dart';
import '../domain/workout_reminder_repository.dart';
import '../domain/workout_reminder_settings.dart';

enum WorkoutReminderControllerStatus {
  initial,
  loading,
  ready,
  unavailable,
  error,
}

/// Lifecycle-aware coordinator managing Gym and Cardio Reminder state,
/// authenticated-owner isolation, Tracking Preferences effective-dated weekday
/// synchronization, daily workout/cardio completion suppression, notification
/// permissions, and notification tap navigation.
///
/// Native Android SharedPreferences remain the single persistent copy of
/// reminder timing/frequency preferences, and `TrackingPreferencesController`
/// (`TrackingScheduleCategory.training`) remains the single source of truth for
/// selected training weekdays.
class WorkoutReminderController extends ChangeNotifier {
  WorkoutReminderController({
    required this._repository,
    this._workoutHistoryRepository,
    this._cardioRepository,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final WorkoutReminderRepository _repository;
  final WorkoutHistoryRepository? _workoutHistoryRepository;
  final CardioActivityRepository? _cardioRepository;
  final DateTime Function() _now;

  WorkoutReminderControllerStatus _status =
      WorkoutReminderControllerStatus.initial;
  String? _activeOwnerUserId;
  WorkoutReminderState? _reminderState;
  WorkoutReminderSettings _settings =
      const WorkoutReminderSettings.defaults();
  WorkoutReminderRuntimeState _runtimeState =
      const WorkoutReminderRuntimeState.empty();
  WorkoutNotificationPermissionSnapshot _permission =
      const WorkoutNotificationPermissionSnapshot.unavailable();
  WorkoutReminderFailureKind? _lastErrorKind;
  List<WorkoutSettingsValidationError> _lastValidationErrors =
      const <WorkoutSettingsValidationError>[];
  String? _errorMessage;
  String? _syncedCompletionDateKey;
  String? _lastSyncedTrackingSignature;

  bool _isSaving = false;
  bool _isSyncingCompletion = false;
  bool _isSyncingSchedule = false;
  bool _isRequestingPermission = false;
  bool _hasSettledSignedOut = false;
  bool _disposed = false;
  bool _isDestinationListenerActive = false;
  bool _consumedColdStartDestination = false;
  WorkoutNotificationDestination? _pendingDestination;

  int _ownerGeneration = 0;
  int _completionCommitToken = 0;
  Future<void>? _operationQueue;
  Future<void>? _inFlightOwnerSync;
  String? _inFlightOwnerTarget;
  bool _hasInFlightOwnerTarget = false;
  Future<void>? _inFlightResumeRefresh;
  String? _inFlightResumeKey;
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>?
  _inFlightPermissionRequest;

  AuthSessionController? _authController;
  TrackingPreferencesController? _trackingPreferencesController;

  WorkoutReminderControllerStatus get status => _status;
  String? get activeOwnerUserId => _activeOwnerUserId;
  WorkoutReminderState? get reminderState => _reminderState;
  WorkoutReminderSettings get settings => _settings;
  WorkoutReminderRuntimeState get runtimeState => _runtimeState;
  WorkoutNotificationPermissionSnapshot get permission => _permission;
  WorkoutScheduleSyncStatus? get scheduleStatus =>
      _reminderState?.scheduleStatus;
  bool get hasPendingAlarm => _reminderState?.hasPendingAlarm ?? false;
  WorkoutPlanReason? get planReason => _reminderState?.planReason;
  int? get nextTriggerEpochMs => _reminderState?.nextTriggerEpochMs;
  String? get nextTriggerDateKey => _reminderState?.nextTriggerDateKey;
  bool get isTodayScheduled => _reminderState?.isTodayScheduled ?? false;
  bool get isCompletedToday => _reminderState?.isCompletedToday ?? false;
  WorkoutReminderDailyCompletionSnapshot? get completionSnapshot =>
      _runtimeState.completionSnapshot;

  WorkoutReminderFailureKind? get lastErrorKind => _lastErrorKind;
  List<WorkoutSettingsValidationError> get lastValidationErrors =>
      _lastValidationErrors;
  String? get errorMessage => _errorMessage;
  String? get syncedCompletionDateKey => _syncedCompletionDateKey;

  bool get isSaving => _isSaving;
  bool get isSyncingCompletion => _isSyncingCompletion;
  bool get isSyncingSchedule => _isSyncingSchedule;
  bool get isRequestingPermission => _isRequestingPermission;
  bool get isBusy =>
      _status == WorkoutReminderControllerStatus.loading ||
      _isSaving ||
      _isSyncingCompletion ||
      _isSyncingSchedule ||
      _isRequestingPermission;
  WorkoutNotificationDestination? get pendingDestination => _pendingDestination;
  bool get isDisposed => _disposed;

  /// Currently resolved active Training schedule from [TrackingPreferencesController]
  /// when bound and initialized for the active owner, or `null` otherwise.
  TrackingSchedule? get activeTrainingSchedule {
    final tracking = _trackingPreferencesController;
    final owner = _activeOwnerUserId;
    if (tracking == null ||
        owner == null ||
        !tracking.initialized ||
        tracking.loading ||
        tracking.loadError != null ||
        !_sameOwner(tracking.activeOwnerId, owner)) {
      return null;
    }
    return tracking.history.resolveForDate(
      TrackingScheduleCategory.training,
      _now(),
    );
  }

  /// Future pending Training schedule change (e.g. effective next Monday) from
  /// [TrackingPreferencesController], if any.
  TrackingScheduleEntry? get pendingTrainingScheduleEntry {
    final tracking = _trackingPreferencesController;
    final owner = _activeOwnerUserId;
    if (tracking == null ||
        owner == null ||
        !tracking.initialized ||
        tracking.loading ||
        tracking.loadError != null ||
        !_sameOwner(tracking.activeOwnerId, owner)) {
      return null;
    }
    return tracking.history.pendingAfter(
      TrackingScheduleCategory.training,
      _now(),
    );
  }

  /// Resolves the active ISO weekdays (`1..7`) for [localDate] using the
  /// synchronized effective-dated weekday schedule.
  Set<int> effectiveWeekdaysForDate(DateTime localDate) =>
      _settings.resolvedWeekdaysForDate(
        formatWorkoutReminderLocalDate(localDate),
      );

  /// Binds to [authController] so session restoration, sign-in, account
  /// switches, and sign-out activate/clear native workout reminder state.
  void bindAuthController(AuthSessionController authController) {
    if (_disposed) return;
    if (identical(_authController, authController)) return;
    _authController?.removeListener(_handleAuthSessionChanged);
    _authController = authController;
    authController.addListener(_handleAuthSessionChanged);
    _handleAuthSessionChanged();
  }

  /// Binds to [trackingController] so `TrackingScheduleCategory.training`
  /// fixed-weekday configurations synchronize automatically to native Android
  /// while preserving Monday-effective transitions and keeping reminders inactive
  /// for `unconfigured` or `flexibleWeekly` schedules.
  void bindTrackingPreferencesController(
    TrackingPreferencesController trackingController,
  ) {
    if (_disposed) return;
    if (identical(_trackingPreferencesController, trackingController)) return;
    _trackingPreferencesController?.removeListener(
      _handleTrackingPreferencesChanged,
    );
    _trackingPreferencesController = trackingController;
    trackingController.addListener(_handleTrackingPreferencesChanged);
    _handleTrackingPreferencesChanged();
  }

  void _handleAuthSessionChanged() {
    final auth = _authController;
    if (_disposed || auth == null) return;
    if (auth.status == AuthSessionStatus.initializing) {
      return;
    }
    if (auth.status == AuthSessionStatus.unavailable) {
      // Transient auth restoration or stream errors must not clear the active
      // owner or cancel locally scheduled workout reminders.
      return;
    }
    final nextOwner = auth.status == AuthSessionStatus.authenticated
        ? normalizeWorkoutReminderOwner(auth.userId)
        : null;
    unawaited(syncOwner(nextOwner));
  }

  void _handleTrackingPreferencesChanged() {
    if (_disposed) return;
    final owner = _activeOwnerUserId;
    final tracking = _trackingPreferencesController;
    if (owner == null || tracking == null) return;
    if (!tracking.initialized ||
        tracking.loading ||
        tracking.loadError != null) {
      return;
    }
    if (!_sameOwner(tracking.activeOwnerId, owner)) return;
    if (!_repository.isSupported) return;
    unawaited(syncTrainingWeekdayScheduleFromTracking());
  }

  /// Synchronizes the native active owner account.
  ///
  /// When [ownerUserId] is `null`, clears transient Flutter state immediately
  /// and calls native `signOut()` so pending alarms and active notifications are
  /// cancelled while dormant per-owner preferences remain intact.
  Future<void> syncOwner(
    String? ownerUserId, {
    bool syncScheduleAndCompletion = true,
  }) {
    if (_disposed) return Future<void>.value();
    final nextOwner = normalizeWorkoutReminderOwner(ownerUserId);

    if (nextOwner == null) {
      if (_hasInFlightOwnerTarget &&
          _inFlightOwnerTarget == null &&
          _inFlightOwnerSync != null) {
        return _inFlightOwnerSync!;
      }
      if (_activeOwnerUserId == null &&
          _hasSettledSignedOut &&
          _inFlightOwnerSync == null) {
        return Future<void>.value();
      }

      _ownerGeneration++;
      _completionCommitToken++;
      _inFlightResumeRefresh = null;
      _inFlightResumeKey = null;
      _hasSettledSignedOut = true;
      _resetOwnerScopedState(
        nextOwner: null,
        nextStatus: WorkoutReminderControllerStatus.ready,
        preservePendingDestination: false,
      );

      final generation = _ownerGeneration;
      final completer = Completer<void>();
      final future = completer.future;
      _hasInFlightOwnerTarget = true;
      _inFlightOwnerTarget = null;
      _inFlightOwnerSync = future;

      _enqueue(() async {
        try {
          if (_disposed || generation != _ownerGeneration) return;
          final result = await _safeSignOut();
          if (_disposed || generation != _ownerGeneration) return;
          switch (result) {
            case WorkoutReminderSuccess<WorkoutReminderState>(:final value):
              _reminderState = value;
              _settings = const WorkoutReminderSettings.defaults();
              _runtimeState = value.runtimeState;
              _permission = value.permission;
              _status = value.isSchemaSupported
                  ? WorkoutReminderControllerStatus.ready
                  : WorkoutReminderControllerStatus.unavailable;
              _clearError();
              _notifySafely();
            case WorkoutReminderFailure<WorkoutReminderState>(
              :final kind,
              :final state,
              :final validationErrors,
              :final message,
            ):
              if (kind == WorkoutReminderFailureKind.unsupportedPlatform ||
                  kind == WorkoutReminderFailureKind.unavailable) {
                _status = WorkoutReminderControllerStatus.unavailable;
                _permission =
                    const WorkoutNotificationPermissionSnapshot.unavailable();
                _clearError();
              } else {
                if (state != null) {
                  _reminderState = state;
                  _runtimeState = state.runtimeState;
                  _permission = state.permission;
                }
                _status = WorkoutReminderControllerStatus.error;
                _setError(
                  kind,
                  validationErrors: validationErrors,
                  message: message,
                );
              }
              _notifySafely();
          }
        } finally {
          if (identical(_inFlightOwnerSync, future)) {
            _inFlightOwnerSync = null;
            _hasInFlightOwnerTarget = false;
            _inFlightOwnerTarget = null;
          }
          if (!completer.isCompleted) {
            completer.complete();
          }
        }
      });

      return future;
    }

    if (_hasInFlightOwnerTarget &&
        _inFlightOwnerTarget == nextOwner &&
        _inFlightOwnerSync != null) {
      return _inFlightOwnerSync!;
    }

    final todayKey = formatWorkoutReminderLocalDate(_now());
    if (_activeOwnerUserId == nextOwner &&
        _status == WorkoutReminderControllerStatus.ready &&
        _reminderState != null &&
        _syncedCompletionDateKey == todayKey) {
      return Future<void>.value();
    }

    final wasSignedOut = _hasSettledSignedOut;
    final previousOwner = _activeOwnerUserId;
    _hasSettledSignedOut = false;
    final ownerChanged = previousOwner != nextOwner;
    if (ownerChanged) {
      _ownerGeneration++;
      _completionCommitToken++;
      _inFlightResumeRefresh = null;
      _inFlightResumeKey = null;
      _resetOwnerScopedState(
        nextOwner: nextOwner,
        nextStatus: WorkoutReminderControllerStatus.loading,
        preservePendingDestination: previousOwner == null && !wasSignedOut,
      );
    } else if (_status == WorkoutReminderControllerStatus.initial ||
        _reminderState == null) {
      _status = WorkoutReminderControllerStatus.loading;
      _notifySafely();
    }

    final generation = _ownerGeneration;
    final completer = Completer<void>();
    final future = completer.future;
    _hasInFlightOwnerTarget = true;
    _inFlightOwnerTarget = nextOwner;
    _inFlightOwnerSync = future;

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != nextOwner) {
          return;
        }
        final activateResult = await _safeActivateOwner(nextOwner);
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != nextOwner) {
          return;
        }
        _applyStateResult(activateResult, expectedOwner: nextOwner);
        if (activateResult is! WorkoutReminderSuccess<WorkoutReminderState> ||
            !activateResult.value.isSchemaSupported) {
          _notifySafely();
          return;
        }

        if (syncScheduleAndCompletion) {
          final scheduleResult = await _syncTrackingScheduleLocked(
            expectedOwner: nextOwner,
            generation: generation,
          );
          if (_disposed ||
              generation != _ownerGeneration ||
              _activeOwnerUserId != nextOwner) {
            return;
          }
          if (scheduleResult is WorkoutReminderFailure<WorkoutReminderState>) {
            _notifySafely();
            return;
          }
          await _syncCompletionLocked(
            expectedOwner: nextOwner,
            generation: generation,
            resolvedDateKey: todayKey,
          );
        }

        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != nextOwner) {
          return;
        }
        _notifySafely();
      } finally {
        if (identical(_inFlightOwnerSync, future)) {
          _inFlightOwnerSync = null;
          _hasInFlightOwnerTarget = false;
          _inFlightOwnerTarget = null;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });

    return future;
  }

  /// Refreshes native permission status, reminder state, effective weekday
  /// schedule, and today's completion snapshot on app resume without prompting
  /// for OS permissions.
  Future<void> handleAppResumed() => refreshScheduleAndCompletion();

  Future<void> refreshScheduleAndCompletion({bool force = false}) {
    if (_disposed) return Future<void>.value();
    final owner = _activeOwnerUserId;
    final todayKey = formatWorkoutReminderLocalDate(_now());
    final resumeKey = '$_ownerGeneration:${owner ?? 'signed_out'}:$todayKey';
    final existing = _inFlightResumeRefresh;
    if (!force && existing != null && _inFlightResumeKey == resumeKey) {
      return existing;
    }

    final generation = _ownerGeneration;
    final completer = Completer<void>();
    final future = completer.future;
    _inFlightResumeKey = resumeKey;
    _inFlightResumeRefresh = future;

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          return;
        }

        if (owner == null) {
          await _refreshPermissionLocked(
            expectedOwner: null,
            generation: generation,
          );
          return;
        }

        if (!_isOwnerActiveNatively(owner)) {
          final activateResult = await _safeActivateOwner(owner);
          if (_disposed ||
              generation != _ownerGeneration ||
              _activeOwnerUserId != owner) {
            return;
          }
          _applyStateResult(activateResult, expectedOwner: owner);
          if (activateResult
                  is! WorkoutReminderSuccess<WorkoutReminderState> ||
              !activateResult.value.isSchemaSupported) {
            _notifySafely();
            return;
          }
        } else {
          final getResult = await _safeGetSettings(ownerUserId: owner);
          if (_disposed ||
              generation != _ownerGeneration ||
              _activeOwnerUserId != owner) {
            return;
          }
          _applyStateResult(getResult, expectedOwner: owner);
          if (getResult is WorkoutReminderFailure<WorkoutReminderState>) {
            if (getResult.state == null &&
                getResult.kind !=
                    WorkoutReminderFailureKind.unsupportedPlatform &&
                getResult.kind != WorkoutReminderFailureKind.unavailable) {
              await _refreshPermissionLocked(
                expectedOwner: owner,
                generation: generation,
              );
            }
            _notifySafely();
            return;
          }
        }

        final scheduleResult = await _syncTrackingScheduleLocked(
          expectedOwner: owner,
          generation: generation,
        );
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          return;
        }
        if (scheduleResult is WorkoutReminderFailure<WorkoutReminderState>) {
          _notifySafely();
          return;
        }

        await _syncCompletionLocked(
          expectedOwner: owner,
          generation: generation,
          resolvedDateKey: todayKey,
        );
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          return;
        }
        _notifySafely();
      } finally {
        if (identical(_inFlightResumeRefresh, future)) {
          _inFlightResumeRefresh = null;
          _inFlightResumeKey = null;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });

    return future;
  }

  /// Synchronizes the training weekday schedule from the bound
  /// [TrackingPreferencesController] to native Android when initialized and
  /// cleanly loaded for the current owner.
  Future<WorkoutReminderResult<WorkoutReminderState>?>
  syncTrainingWeekdayScheduleFromTracking() {
    if (_disposed) {
      return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(null);
    }
    final owner = _activeOwnerUserId;
    final tracking = _trackingPreferencesController;
    if (owner == null || tracking == null) {
      return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(null);
    }
    if (!tracking.initialized ||
        tracking.loading ||
        tracking.loadError != null) {
      return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(null);
    }
    if (!_sameOwner(tracking.activeOwnerId, owner)) {
      return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(null);
    }

    final generation = _ownerGeneration;
    final completer = Completer<WorkoutReminderResult<WorkoutReminderState>?>();

    _enqueue(() async {
      try {
        final result = await _syncTrackingScheduleLocked(
          expectedOwner: owner,
          generation: generation,
        );
        if (!_disposed &&
            generation == _ownerGeneration &&
            _activeOwnerUserId == owner &&
            result != null) {
          _notifySafely();
        }
        completer.complete(result);
      } finally {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      }
    });

    return completer.future;
  }

  /// Evaluates or records today's workout/cardio completion status and syncs
  /// [WorkoutReminderDailyCompletionSnapshot] to native Android.
  ///
  /// - Preserves unknown completion state whenever workout/cardio reads fail
  ///   or no authoritative source is available (never fabricates
  ///   `completed = false`).
  /// - Rejects stale owner or non-today date responses so older async queries
  ///   never overwrite newer snapshots or cross date boundaries.
  /// - Supports re-evaluation after workout/cardio deletion (`knownCompleted == null`)
  ///   or across local midnight rollovers.
  Future<WorkoutReminderResult<WorkoutReminderState>?> syncCompletionIfPresent({
    String? ownerUserId,
    DateTime? localDate,
    String? dateKey,
    bool? knownCompleted,
    Future<bool?> Function(String ownerUserId, String dateKey)? completionQuery,
    int? capturedAtEpochMs,
  }) {
    if (_disposed) {
      return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(
        const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.unavailable,
        ),
      );
    }

    final activeOwner = _activeOwnerUserId;
    if (activeOwner == null) {
      return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(null);
    }
    if (ownerUserId != null) {
      final normalizedProvidedOwner = normalizeWorkoutReminderOwner(
        ownerUserId,
      );
      if (normalizedProvidedOwner == null ||
          normalizedProvidedOwner != activeOwner) {
        return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(
          const WorkoutReminderFailure<WorkoutReminderState>(
            WorkoutReminderFailureKind.ownerMismatch,
          ),
        );
      }
    }

    if (capturedAtEpochMs != null && capturedAtEpochMs < 0) {
      return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(
        const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.invalidSnapshot,
        ),
      );
    }

    final String requestedDateKey;
    if (dateKey != null) {
      final normalizedDateKey = normalizeWorkoutReminderIsoDate(dateKey);
      if (normalizedDateKey == null) {
        return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(
          const WorkoutReminderFailure<WorkoutReminderState>(
            WorkoutReminderFailureKind.invalidSnapshot,
          ),
        );
      }
      requestedDateKey = normalizedDateKey;
    } else if (localDate != null) {
      requestedDateKey = formatWorkoutReminderLocalDate(localDate);
    } else {
      requestedDateKey = formatWorkoutReminderLocalDate(_now());
    }

    final generation = _ownerGeneration;
    final completer = Completer<WorkoutReminderResult<WorkoutReminderState>?>();

    _enqueue(() async {
      try {
        final result = await _syncCompletionLocked(
          expectedOwner: activeOwner,
          generation: generation,
          resolvedDateKey: requestedDateKey,
          knownCompleted: knownCompleted,
          completionQuery: completionQuery,
          capturedAtEpochMs: capturedAtEpochMs,
        );
        if (!_disposed &&
            generation == _ownerGeneration &&
            _activeOwnerUserId == activeOwner &&
            result != null) {
          _notifySafely();
        }
        completer.complete(result);
      } finally {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      }
    });

    return completer.future;
  }

  /// Loads the active owner's authoritative reminder state from native storage.
  Future<WorkoutReminderResult<WorkoutReminderState>> loadSettings() {
    if (_disposed) {
      return _completedUnavailableState();
    }
    final owner = _activeOwnerUserId;
    if (owner == null) {
      return _completedFailureState(WorkoutReminderFailureKind.invalidOwner);
    }

    final generation = _ownerGeneration;
    final completer = Completer<WorkoutReminderResult<WorkoutReminderState>>();

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const WorkoutReminderFailure<WorkoutReminderState>(
              WorkoutReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }
        if (!_isOwnerActiveNatively(owner)) {
          final activateResult = await _safeActivateOwner(owner);
          if (_disposed ||
              generation != _ownerGeneration ||
              _activeOwnerUserId != owner) {
            completer.complete(
              const WorkoutReminderFailure<WorkoutReminderState>(
                WorkoutReminderFailureKind.ownerMismatch,
              ),
            );
            return;
          }
          _applyStateResult(activateResult, expectedOwner: owner);
          _notifySafely();
          completer.complete(activateResult);
          return;
        }

        final result = await _safeGetSettings(ownerUserId: owner);
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const WorkoutReminderFailure<WorkoutReminderState>(
              WorkoutReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }
        _applyStateResult(result, expectedOwner: owner);
        _notifySafely();
        completer.complete(result);
      } finally {
        if (!completer.isCompleted) {
          completer.complete(
            const WorkoutReminderFailure<WorkoutReminderState>(
              WorkoutReminderFailureKind.unexpected,
            ),
          );
        }
      }
    });

    return completer.future;
  }

  /// Persists reminder settings for the active owner. UI state reflects the
  /// native response strictly so local validation or native scheduling failures
  /// never fabricate success.
  Future<WorkoutReminderResult<WorkoutReminderState>> saveSettings(
    WorkoutReminderSettings nextSettings, {
    bool includeScheduleHistory = false,
  }) {
    final errors = nextSettings.validate();
    if (errors.isNotEmpty) {
      final failure = WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidSettings,
        validationErrors: errors,
        message: WorkoutReminderSettings.messageForValidationError(
          errors.first,
        ),
      );
      _setError(
        failure.kind,
        validationErrors: errors,
        message: failure.message,
      );
      _notifySafely();
      return Future<WorkoutReminderResult<WorkoutReminderState>>.value(
        failure,
      );
    }

    return _runOwnerMutation(
      action: (owner) => _safeSaveSettings(
        ownerUserId: owner,
        settings: nextSettings,
        includeScheduleHistory: includeScheduleHistory,
      ),
    );
  }

  /// Updates only the master switch natively while preserving all saved window,
  /// daily count, spacing, and weekday settings.
  Future<WorkoutReminderResult<WorkoutReminderState>> setMasterEnabled(
    bool masterEnabled,
  ) => _runOwnerMutation(
    action: (owner) => _safeSetMasterEnabled(
      ownerUserId: owner,
      masterEnabled: masterEnabled,
    ),
  );

  /// Cancels any pending native workout reminder alarm and active notification
  /// for the current owner without modifying saved settings.
  Future<WorkoutReminderResult<WorkoutReminderState>>
  cancelPendingReminders() =>
      _runOwnerMutation(action: (_) => _safeCancelPendingReminders());

  /// Reads the current native notification permission and channel status without
  /// triggering an OS permission prompt.
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  refreshPermission() {
    if (_disposed) {
      return Future<
        WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>
      >.value(
        const WorkoutReminderFailure<WorkoutNotificationPermissionSnapshot>(
          WorkoutReminderFailureKind.unavailable,
        ),
      );
    }
    final owner = _activeOwnerUserId;
    final generation = _ownerGeneration;
    final completer =
        Completer<
          WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>
        >();

    _enqueue(() async {
      try {
        final result = await _refreshPermissionLocked(
          expectedOwner: owner,
          generation: generation,
        );
        completer.complete(result);
      } finally {
        if (!completer.isCompleted) {
          completer.complete(
            const WorkoutReminderFailure<WorkoutNotificationPermissionSnapshot>(
              WorkoutReminderFailureKind.unexpected,
            ),
          );
        }
      }
    });

    return completer.future;
  }

  /// Requests OS notification permission strictly from an explicit user action.
  /// Never called automatically on startup.
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  requestPermission() {
    if (_disposed) {
      return Future<
        WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>
      >.value(
        const WorkoutReminderFailure<WorkoutNotificationPermissionSnapshot>(
          WorkoutReminderFailureKind.unavailable,
        ),
      );
    }
    final existing = _inFlightPermissionRequest;
    if (existing != null) return existing;

    final completer =
        Completer<
          WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>
        >();
    final future = completer.future;
    _inFlightPermissionRequest = future;
    _isRequestingPermission = true;
    _notifySafely();

    final owner = _activeOwnerUserId;
    final generation = _ownerGeneration;

    _enqueue(() async {
      try {
        final result = await _safeRequestPermission();
        if (_disposed || generation != _ownerGeneration) {
          completer.complete(result);
          return;
        }
        if (result case WorkoutReminderSuccess<
          WorkoutNotificationPermissionSnapshot
        >(:final value)) {
          _permission = value;
          if (owner != null &&
              _activeOwnerUserId == owner &&
              _settings.masterEnabled &&
              value.canShowNotification) {
            final synced = await _safeActivateOwner(owner);
            if (!_disposed &&
                generation == _ownerGeneration &&
                _activeOwnerUserId == owner) {
              _applyStateResult(synced, expectedOwner: owner);
              if (synced is WorkoutReminderFailure<WorkoutReminderState> &&
                  synced.state == null) {
                _permission = value;
              }
            }
          }
        }
        completer.complete(result);
      } finally {
        if (identical(_inFlightPermissionRequest, future)) {
          _inFlightPermissionRequest = null;
        }
        if (!_disposed) {
          _isRequestingPermission = false;
          _notifySafely();
        }
        if (!completer.isCompleted) {
          completer.complete(
            const WorkoutReminderFailure<WorkoutNotificationPermissionSnapshot>(
              WorkoutReminderFailureKind.unexpected,
            ),
          );
        }
      }
    });

    return future;
  }

  Future<WorkoutReminderResult<bool>> openNotificationSettings() async {
    if (_disposed) {
      return const WorkoutReminderFailure<bool>(
        WorkoutReminderFailureKind.unavailable,
      );
    }
    try {
      return await _repository.openNotificationSettings();
    } on Object {
      return const WorkoutReminderFailure<bool>(
        WorkoutReminderFailureKind.unexpected,
      );
    }
  }

  /// Registers the warm-start `onOpenDestination` handler and checks once for
  /// a pending cold-start workout notification tap without prompting.
  Future<void> startDestinationListening() async {
    if (_disposed || _isDestinationListenerActive) return;
    _isDestinationListenerActive = true;
    _repository.setDestinationHandler(_handleNativeDestination);
    if (_consumedColdStartDestination) return;
    _consumedColdStartDestination = true;
    try {
      final initial = await _repository.consumePendingDestination();
      if (_disposed || initial == null) return;
      _handleNativeDestination(initial);
    } on Object {
      // Destination consumption failures must never disrupt app startup.
    }
  }

  Future<WorkoutNotificationDestination?> consumePendingDestination() =>
      _repository.consumePendingDestination();

  void setDestinationHandler(
    void Function(WorkoutNotificationDestination destination)? handler,
  ) {
    if (_disposed) return;
    _isDestinationListenerActive = handler != null;
    _repository.setDestinationHandler(handler);
  }

  void _handleNativeDestination(WorkoutNotificationDestination destination) {
    if (_disposed || !destination.isWorkouts) return;
    final auth = _authController;
    if (auth != null &&
        auth.status != AuthSessionStatus.initializing &&
        auth.status != AuthSessionStatus.authenticated &&
        auth.status != AuthSessionStatus.unavailable) {
      _pendingDestination = null;
      return;
    }
    if (auth == null && _hasSettledSignedOut && _activeOwnerUserId == null) {
      _pendingDestination = null;
      return;
    }
    if (_pendingDestination == destination) return;
    _pendingDestination = destination;
    _notifySafely();
  }

  /// Consumes and clears the buffered workout notification destination only
  /// when an active authenticated owner matches [expectedOwnerUserId].
  WorkoutNotificationDestination? takePendingDestinationIfReady({
    String? expectedOwnerUserId,
  }) {
    if (_disposed) return null;
    final destination = _pendingDestination;
    if (destination == null) return null;
    final auth = _authController;
    if (auth != null && auth.status != AuthSessionStatus.authenticated) {
      if (auth.status != AuthSessionStatus.initializing &&
          auth.status != AuthSessionStatus.unavailable) {
        _pendingDestination = null;
      }
      return null;
    }
    final activeOwner = _activeOwnerUserId;
    if (activeOwner == null) return null;
    if (expectedOwnerUserId != null &&
        !_sameOwner(activeOwner, expectedOwnerUserId)) {
      return null;
    }
    _pendingDestination = null;
    return destination;
  }

  void clearPendingDestination() {
    if (_pendingDestination == null) return;
    _pendingDestination = null;
    _notifySafely();
  }

  void clearError() {
    if (_lastErrorKind == null &&
        _lastValidationErrors.isEmpty &&
        _errorMessage == null) {
      return;
    }
    _clearError();
    if (_status == WorkoutReminderControllerStatus.error &&
        _reminderState != null) {
      _status = _reminderState!.isSchemaSupported
          ? WorkoutReminderControllerStatus.ready
          : WorkoutReminderControllerStatus.unavailable;
    }
    _notifySafely();
  }

  @visibleForTesting
  Future<void> waitForPendingOperations() async {
    Future<void>? current;
    while (!identical(current, _operationQueue)) {
      current = _operationQueue;
      if (current != null) {
        await current;
      }
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>?>
  _syncTrackingScheduleLocked({
    required String expectedOwner,
    required int generation,
  }) async {
    if (_disposed ||
        generation != _ownerGeneration ||
        _activeOwnerUserId != expectedOwner) {
      return null;
    }
    final tracking = _trackingPreferencesController;
    if (tracking == null ||
        !tracking.initialized ||
        tracking.loading ||
        tracking.loadError != null ||
        !_sameOwner(tracking.activeOwnerId, expectedOwner)) {
      return null;
    }

    final mapped = _buildWeekdayScheduleFromTracking(tracking, _now());
    final currentSettings = _reminderState?.settings ?? _settings;
    final signature = _scheduleSignature(mapped.weekdays, mapped.history);

    final alreadyMatchesNative =
        _reminderState?.settings != null &&
        setEquals(currentSettings.weekdays, mapped.weekdays) &&
        listEquals(currentSettings.scheduleHistory, mapped.history);
    if (alreadyMatchesNative) {
      _lastSyncedTrackingSignature = signature;
      return null;
    }
    if (_lastSyncedTrackingSignature == signature &&
        _lastErrorKind == null &&
        _reminderState != null) {
      return null;
    }

    _isSyncingSchedule = true;
    try {
      final result = await _safeSyncWeekdaySchedule(
        ownerUserId: expectedOwner,
        weekdays: mapped.weekdays,
        scheduleHistory: mapped.history,
      );
      if (_disposed ||
          generation != _ownerGeneration ||
          _activeOwnerUserId != expectedOwner) {
        return const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.ownerMismatch,
        );
      }
      _applyStateResult(result, expectedOwner: expectedOwner);
      if (result is WorkoutReminderSuccess<WorkoutReminderState>) {
        _lastSyncedTrackingSignature = signature;
      }
      return result;
    } finally {
      _isSyncingSchedule = false;
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>?> _syncCompletionLocked({
    required String expectedOwner,
    required int generation,
    required String resolvedDateKey,
    bool? knownCompleted,
    Future<bool?> Function(String ownerUserId, String dateKey)? completionQuery,
    int? capturedAtEpochMs,
  }) async {
    if (_disposed ||
        generation != _ownerGeneration ||
        _activeOwnerUserId != expectedOwner) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.ownerMismatch,
      );
    }

    final evaluationNow = _now();
    final currentTodayKey = formatWorkoutReminderLocalDate(evaluationNow);
    if (resolvedDateKey != currentTodayKey) {
      // Stale date requests must never overwrite the current local day state.
      return null;
    }

    final startingCommitToken = _completionCommitToken;
    final resolvedTimestamp =
        capturedAtEpochMs ??
        evaluationNow.millisecondsSinceEpoch.clamp(0, 0x7fffffffffffffff);

    _isSyncingCompletion = true;
    try {
      final bool? resolvedCompleted;
      if (knownCompleted != null) {
        resolvedCompleted = knownCompleted;
      } else if (completionQuery != null) {
        resolvedCompleted = await _safeRunCompletionQuery(
          completionQuery,
          expectedOwner,
          resolvedDateKey,
        );
      } else {
        resolvedCompleted = await _evaluateTodayCompletionFromRepositories(
          expectedOwner: expectedOwner,
          localDate: stepsCalendarDate(evaluationNow),
        );
      }

      if (_disposed ||
          generation != _ownerGeneration ||
          _activeOwnerUserId != expectedOwner) {
        return const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.ownerMismatch,
        );
      }

      final postQueryTodayKey = formatWorkoutReminderLocalDate(_now());
      if (resolvedDateKey != postQueryTodayKey) {
        // Midnight rollover occurred while evaluating completion -> stale.
        return null;
      }

      if (resolvedCompleted == null) {
        // Authoritative completion could not be confirmed: preserve unknown
        // state without fabricating `completed = false`.
        return null;
      }

      // Reject older or overtaken snapshots when an authoritative newer commit
      // already settled for the same owner & date.
      if (knownCompleted == null &&
          startingCommitToken != _completionCommitToken) {
        return null;
      }
      final existingSnapshot = _runtimeState.completionSnapshot;
      if (existingSnapshot != null &&
          existingSnapshot.matchesOwnerAndDate(
            expectedOwner,
            resolvedDateKey,
          ) &&
          resolvedTimestamp < existingSnapshot.capturedAtEpochMs) {
        return null;
      }

      final snapshot = WorkoutReminderDailyCompletionSnapshot(
        ownerUserId: expectedOwner,
        dateKey: resolvedDateKey,
        completed: resolvedCompleted,
        capturedAtEpochMs: resolvedTimestamp,
      );

      _completionCommitToken++;
      final result = await _safeSyncCompletionSnapshot(
        ownerUserId: expectedOwner,
        snapshot: snapshot,
      );
      if (_disposed ||
          generation != _ownerGeneration ||
          _activeOwnerUserId != expectedOwner) {
        return const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.ownerMismatch,
        );
      }

      _applyStateResult(result, expectedOwner: expectedOwner);
      if (result is WorkoutReminderSuccess<WorkoutReminderState>) {
        _syncedCompletionDateKey = resolvedDateKey;
      }
      return result;
    } finally {
      _isSyncingCompletion = false;
    }
  }

  /// Evaluates whether [expectedOwner] has completed at least one gym workout
  /// session or cardio activity on local [localDate]. Returns:
  /// - `true` if either source has an owned completed activity today
  /// - `false` only if at least one source is configured and all configured
  ///   sources succeed with zero owned records for today
  /// - `null` when no source is configured or a failure prevents proving absence
  Future<bool?> _evaluateTodayCompletionFromRepositories({
    required String expectedOwner,
    required DateTime localDate,
  }) async {
    final workoutRepo = _workoutHistoryRepository;
    final cardioRepo = _cardioRepository;
    if (workoutRepo == null && cardioRepo == null) {
      return null;
    }

    final dayStartLocal = DateTime(
      localDate.year,
      localDate.month,
      localDate.day,
    );
    final nextDayStartLocal = DateTime(
      localDate.year,
      localDate.month,
      localDate.day + 1,
    );
    final fromUtc = dayStartLocal.toUtc();
    final throughExclusiveUtc = nextDayStartLocal.toUtc();
    final throughInclusiveUtc = throughExclusiveUtc.subtract(
      const Duration(microseconds: 1),
    );

    bool? hasWorkout;
    bool? hasCardio;

    final results = await Future.wait<Object?>(<Future<Object?>>[
      if (workoutRepo != null)
        _safeQueryCompletedWorkouts(
          workoutRepo,
          fromUtc: fromUtc,
          throughInclusiveUtc: throughInclusiveUtc,
        )
      else
        Future<Object?>.value(null),
      if (cardioRepo != null)
        _safeQueryCardioActivities(
          cardioRepo,
          fromUtc: fromUtc,
          throughExclusiveUtc: throughExclusiveUtc,
        )
      else
        Future<Object?>.value(null),
    ]);

    if (workoutRepo != null) {
      final workoutResult = results[0] as WorkoutResult<List<WorkoutSession>>?;
      if (workoutResult is WorkoutSuccess<List<WorkoutSession>>) {
        hasWorkout = workoutResult.value.any((session) {
          if (!_sameOwner(session.ownerId, expectedOwner)) return false;
          if (session.status != WorkoutSessionStatus.completed) return false;
          final startedAt = session.startedAt;
          return !startedAt.isBefore(fromUtc) &&
              startedAt.isBefore(throughExclusiveUtc);
        });
      }
    }

    if (cardioRepo != null) {
      final cardioResult = results[1] as CardioResult<List<CardioActivity>>?;
      if (cardioResult is CardioSuccess<List<CardioActivity>>) {
        hasCardio = cardioResult.value.any((activity) {
          if (!_sameOwner(activity.ownerUserId, expectedOwner)) return false;
          return !activity.activityAt.isBefore(fromUtc) &&
              activity.activityAt.isBefore(throughExclusiveUtc);
        });
      }
    }

    if (hasWorkout == true || hasCardio == true) {
      return true;
    }

    final workoutFailed = workoutRepo != null && hasWorkout == null;
    final cardioFailed = cardioRepo != null && hasCardio == null;
    if (workoutFailed || cardioFailed) {
      return null;
    }

    return false;
  }

  Future<WorkoutReminderResult<WorkoutReminderState>> _runOwnerMutation({
    required Future<WorkoutReminderResult<WorkoutReminderState>> Function(
      String ownerUserId,
    )
    action,
  }) {
    if (_disposed) {
      return _completedUnavailableState();
    }
    final owner = _activeOwnerUserId;
    if (owner == null) {
      return _completedFailureState(WorkoutReminderFailureKind.invalidOwner);
    }

    final generation = _ownerGeneration;
    final completer = Completer<WorkoutReminderResult<WorkoutReminderState>>();

    _isSaving = true;
    _clearError();
    _notifySafely();

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const WorkoutReminderFailure<WorkoutReminderState>(
              WorkoutReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }
        final result = await action(owner);
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const WorkoutReminderFailure<WorkoutReminderState>(
              WorkoutReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }
        _applyStateResult(result, expectedOwner: owner);
        completer.complete(result);
      } finally {
        if (!_disposed && generation == _ownerGeneration) {
          _isSaving = false;
          _notifySafely();
        }
        if (!completer.isCompleted) {
          completer.complete(
            const WorkoutReminderFailure<WorkoutReminderState>(
              WorkoutReminderFailureKind.unexpected,
            ),
          );
        }
      }
    });

    return completer.future;
  }

  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  _refreshPermissionLocked({
    required String? expectedOwner,
    required int generation,
  }) async {
    final result = await _safeGetPermissionStatus();
    if (_disposed ||
        generation != _ownerGeneration ||
        _activeOwnerUserId != expectedOwner) {
      return result;
    }
    switch (result) {
      case WorkoutReminderSuccess<WorkoutNotificationPermissionSnapshot>(
        :final value,
      ):
        if (_permission != value) {
          _permission = value;
          _notifySafely();
        }
      case WorkoutReminderFailure<WorkoutNotificationPermissionSnapshot>(
        :final kind,
      ):
        if (kind == WorkoutReminderFailureKind.unsupportedPlatform ||
            kind == WorkoutReminderFailureKind.unavailable) {
          const unavailable =
              WorkoutNotificationPermissionSnapshot.unavailable();
          if (_permission != unavailable) {
            _permission = unavailable;
            _notifySafely();
          }
        }
    }
    return result;
  }

  void _applyStateResult(
    WorkoutReminderResult<WorkoutReminderState> result, {
    required String expectedOwner,
  }) {
    switch (result) {
      case WorkoutReminderSuccess<WorkoutReminderState>(:final value):
        if (value.activeOwnerUserId != null &&
            !_sameOwner(value.activeOwnerUserId, expectedOwner)) {
          _setError(WorkoutReminderFailureKind.ownerMismatch);
          _status = WorkoutReminderControllerStatus.error;
          return;
        }
        _applyStateSnapshot(value);
        if (!value.isSchemaSupported) {
          _status = WorkoutReminderControllerStatus.unavailable;
          _setError(WorkoutReminderFailureKind.storageError);
          return;
        }
        _status = WorkoutReminderControllerStatus.ready;
        _clearError();

      case WorkoutReminderFailure<WorkoutReminderState>(
        :final kind,
        :final state,
        :final validationErrors,
        :final message,
      ):
        if (kind == WorkoutReminderFailureKind.unsupportedPlatform ||
            kind == WorkoutReminderFailureKind.unavailable) {
          _reminderState = null;
          _permission =
              const WorkoutNotificationPermissionSnapshot.unavailable();
          _status = WorkoutReminderControllerStatus.unavailable;
          _setError(
            kind,
            validationErrors: validationErrors,
            message: kind == WorkoutReminderFailureKind.unsupportedPlatform
                ? null
                : message,
          );
          return;
        }
        if (state != null &&
            (state.activeOwnerUserId == null ||
                _sameOwner(state.activeOwnerUserId, expectedOwner))) {
          _applyStateSnapshot(state);
        }
        _status = WorkoutReminderControllerStatus.error;
        _setError(
          kind,
          validationErrors: validationErrors,
          message: message,
        );
    }
  }

  void _applyStateSnapshot(WorkoutReminderState state) {
    _reminderState = state;
    _permission = state.permission;
    _runtimeState = state.runtimeState;
    if (state.settings != null) {
      _settings = state.settings!;
    }
  }

  bool _isOwnerActiveNatively(String ownerUserId) {
    final current = _reminderState;
    if (current == null || !current.hasActiveOwner) return false;
    return _sameOwner(current.activeOwnerUserId, ownerUserId);
  }

  void _resetOwnerScopedState({
    required String? nextOwner,
    required WorkoutReminderControllerStatus nextStatus,
    bool preservePendingDestination = false,
  }) {
    _activeOwnerUserId = nextOwner;
    _status = nextStatus;
    _reminderState = null;
    _settings = const WorkoutReminderSettings.defaults();
    _runtimeState = const WorkoutReminderRuntimeState.empty();
    _syncedCompletionDateKey = null;
    _lastSyncedTrackingSignature = null;
    _clearError();
    _isSaving = false;
    _isSyncingCompletion = false;
    _isSyncingSchedule = false;
    if (!preservePendingDestination) {
      _pendingDestination = null;
    }
    _notifySafely();
  }

  void _clearError() {
    _lastErrorKind = null;
    _lastValidationErrors = const <WorkoutSettingsValidationError>[];
    _errorMessage = null;
  }

  void _setError(
    WorkoutReminderFailureKind kind, {
    List<WorkoutSettingsValidationError> validationErrors =
        const <WorkoutSettingsValidationError>[],
    String? message,
  }) {
    _lastErrorKind = kind;
    _lastValidationErrors = List<WorkoutSettingsValidationError>.unmodifiable(
      validationErrors,
    );
    _errorMessage = _messageForFailure(
      kind,
      validationErrors: validationErrors,
      explicitMessage: message,
    );
  }

  void _enqueue(Future<void> Function() task) {
    final previous = _operationQueue;
    late final Future<void> queued;
    queued =
        (previous == null
                ? Future<void>.sync(task)
                : previous.then((_) => task()))
            .catchError((_) {
              // Background reminder coordination failures stay isolated and non-fatal.
            });
    _operationQueue = queued;
    queued.whenComplete(() {
      if (identical(_operationQueue, queued)) {
        _operationQueue = null;
      }
    });
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>> _safeActivateOwner(
    String ownerUserId,
  ) async {
    try {
      return await _repository.activateOwner(ownerUserId);
    } on Object {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unexpected,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>> _safeSignOut() async {
    try {
      return await _repository.signOut();
    } on Object {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unexpected,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>> _safeGetSettings({
    String? ownerUserId,
  }) async {
    try {
      return await _repository.getSettings(ownerUserId: ownerUserId);
    } on Object {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unexpected,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>> _safeSaveSettings({
    required String ownerUserId,
    required WorkoutReminderSettings settings,
    required bool includeScheduleHistory,
  }) async {
    try {
      return await _repository.saveSettings(
        ownerUserId: ownerUserId,
        settings: settings,
        includeScheduleHistory: includeScheduleHistory,
      );
    } on Object {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unexpected,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>> _safeSetMasterEnabled({
    required String ownerUserId,
    required bool masterEnabled,
  }) async {
    try {
      return await _repository.setMasterEnabled(
        ownerUserId: ownerUserId,
        masterEnabled: masterEnabled,
      );
    } on Object {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unexpected,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>>
  _safeSyncWeekdaySchedule({
    required String ownerUserId,
    required Set<int> weekdays,
    required List<WorkoutWeekdayScheduleEntry> scheduleHistory,
  }) async {
    try {
      return await _repository.syncWeekdaySchedule(
        ownerUserId: ownerUserId,
        weekdays: weekdays,
        scheduleHistory: scheduleHistory,
      );
    } on Object {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unexpected,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>>
  _safeSyncCompletionSnapshot({
    required String ownerUserId,
    required WorkoutReminderDailyCompletionSnapshot snapshot,
  }) async {
    try {
      return await _repository.syncCompletionSnapshot(
        ownerUserId: ownerUserId,
        snapshot: snapshot,
      );
    } on Object {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unexpected,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>>
  _safeCancelPendingReminders() async {
    try {
      return await _repository.cancelPendingReminders();
    } on Object {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unexpected,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  _safeGetPermissionStatus() async {
    try {
      return await _repository.getNotificationPermissionStatus();
    } on Object {
      return const WorkoutReminderFailure<
        WorkoutNotificationPermissionSnapshot
      >(WorkoutReminderFailureKind.unexpected);
    }
  }

  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  _safeRequestPermission() async {
    try {
      return await _repository.requestNotificationPermission();
    } on Object {
      return const WorkoutReminderFailure<
        WorkoutNotificationPermissionSnapshot
      >(WorkoutReminderFailureKind.unexpected);
    }
  }

  Future<bool?> _safeRunCompletionQuery(
    Future<bool?> Function(String ownerUserId, String dateKey) query,
    String ownerUserId,
    String dateKey,
  ) async {
    try {
      return await query(ownerUserId, dateKey);
    } on Object {
      return null;
    }
  }

  Future<WorkoutResult<List<WorkoutSession>>> _safeQueryCompletedWorkouts(
    WorkoutHistoryRepository repository, {
    required DateTime fromUtc,
    required DateTime throughInclusiveUtc,
  }) async {
    try {
      return await repository.history(
        status: WorkoutSessionStatus.completed,
        from: fromUtc,
        through: throughInclusiveUtc,
        limit: 20,
      );
    } on Object {
      return const WorkoutFailure<List<WorkoutSession>>(
        WorkoutFailureKind.unexpected,
      );
    }
  }

  Future<CardioResult<List<CardioActivity>>> _safeQueryCardioActivities(
    CardioActivityRepository repository, {
    required DateTime fromUtc,
    required DateTime throughExclusiveUtc,
  }) async {
    try {
      return await repository.list(
        from: fromUtc,
        through: throughExclusiveUtc,
        limit: 20,
      );
    } on Object {
      return const CardioFailure<List<CardioActivity>>(
        CardioFailureKind.unexpected,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>>
  _completedUnavailableState() =>
      Future<WorkoutReminderResult<WorkoutReminderState>>.value(
        const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.unavailable,
        ),
      );

  Future<WorkoutReminderResult<WorkoutReminderState>> _completedFailureState(
    WorkoutReminderFailureKind kind,
  ) => Future<WorkoutReminderResult<WorkoutReminderState>>.value(
    WorkoutReminderFailure<WorkoutReminderState>(kind),
  );

  static ({Set<int> weekdays, List<WorkoutWeekdayScheduleEntry> history})
  _buildWeekdayScheduleFromTracking(
    TrackingPreferencesController tracking,
    DateTime referenceDate,
  ) {
    final activeSchedule = tracking.history.resolveForDate(
      TrackingScheduleCategory.training,
      referenceDate,
    );
    final activeWeekdays = switch (activeSchedule) {
      FixedWeekdaysTrackingSchedule(:final sortedWeekdays) =>
        Set<int>.unmodifiable(sortedWeekdays.toSet()),
      FlexibleWeeklyTrackingSchedule() ||
      UnconfiguredTrackingSchedule() => const <int>{},
    };

    final entries = tracking.history.entriesFor(
      TrackingScheduleCategory.training,
    );
    final rawHistory = <WorkoutWeekdayScheduleEntry>[
      for (final entry in entries)
        WorkoutWeekdayScheduleEntry(
          effectiveFromDateKey: formatStepsDate(entry.effectiveFrom),
          weekdays: switch (entry.schedule) {
            FixedWeekdaysTrackingSchedule(:final sortedWeekdays) =>
              sortedWeekdays.toSet(),
            FlexibleWeeklyTrackingSchedule() ||
            UnconfiguredTrackingSchedule() => const <int>{},
          },
        ),
    ];
    final normalizedHistory =
        WorkoutEffectiveScheduleResolver.normalizeHistory(rawHistory) ??
        const <WorkoutWeekdayScheduleEntry>[];
    return (weekdays: activeWeekdays, history: normalizedHistory);
  }

  static String _scheduleSignature(
    Set<int> weekdays,
    List<WorkoutWeekdayScheduleEntry> history,
  ) {
    final sortedDays = weekdays.toList()..sort();
    final historyPart = history
        .map(
          (entry) =>
              '${entry.effectiveFromDateKey ?? ''}:${entry.sortedWeekdays.join(',')}',
        )
        .join(';');
    return '${sortedDays.join(',')}|$historyPart';
  }

  static bool _sameOwner(String? left, String? right) {
    final normalizedLeft = normalizeWorkoutReminderOwner(left);
    final normalizedRight = normalizeWorkoutReminderOwner(right);
    return normalizedLeft != null && normalizedLeft == normalizedRight;
  }

  static String _messageForFailure(
    WorkoutReminderFailureKind kind, {
    List<WorkoutSettingsValidationError> validationErrors =
        const <WorkoutSettingsValidationError>[],
    String? explicitMessage,
  }) {
    if (validationErrors.isNotEmpty) {
      return WorkoutReminderSettings.messageForValidationError(
        validationErrors.first,
      );
    }
    return switch (kind) {
      WorkoutReminderFailureKind.unsupportedPlatform =>
        'Workout reminders are supported on Android devices only.',
      WorkoutReminderFailureKind.unavailable =>
        'Workout reminder scheduling is currently unavailable.',
      WorkoutReminderFailureKind.invalidOwner ||
      WorkoutReminderFailureKind.ownerMismatch =>
        'Sign in again to manage workout reminders for your account.',
      WorkoutReminderFailureKind.invalidSettings =>
        explicitMessage ??
            'Check your workout reminder time window, daily count, spacing, and weekdays.',
      WorkoutReminderFailureKind.invalidSnapshot ||
      WorkoutReminderFailureKind.invalidArguments =>
        'Workout reminder update could not be validated. Please try again.',
      WorkoutReminderFailureKind.schedulingFailed =>
        'Reminder settings were saved, but the next Android workout alarm could not be scheduled.',
      WorkoutReminderFailureKind.storageError =>
        'Unable to read or save local workout reminder settings.',
      WorkoutReminderFailureKind.unexpected =>
        'Workout reminders encountered an unexpected error. Please retry.',
    };
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _ownerGeneration++;
    _completionCommitToken++;
    _isDestinationListenerActive = false;
    _pendingDestination = null;
    _authController?.removeListener(_handleAuthSessionChanged);
    _authController = null;
    _trackingPreferencesController?.removeListener(
      _handleTrackingPreferencesChanged,
    );
    _trackingPreferencesController = null;
    _repository.setDestinationHandler(null);
    super.dispose();
  }
}
