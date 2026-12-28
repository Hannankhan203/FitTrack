import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../data/automatic_step_sync_coordinator.dart';
import '../domain/daily_step_accumulator.dart';
import '../domain/daily_step_checkpoint.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_values.dart';
import '../domain/step_checkpoint_store.dart';
import '../domain/step_sensor_source.dart';
import '../domain/step_tracking_models.dart';
import '../domain/step_tracking_preferences_store.dart';

/// Immutable UI-facing snapshot of foreground automatic step tracking.
@immutable
final class AutomaticStepTrackingSnapshot {
  const AutomaticStepTrackingSnapshot({
    this.ownerUserId,
    this.activeDate,
    this.initialized = false,
    this.isLoading = false,
    this.isBusy = false,
    this.isEnabled = false,
    this.isListening = false,
    this.isForeground = true,
    this.capabilities = const StepSensorCapabilities.unsupported(),
    this.permissionState = StepPermissionState.unknown,
    this.status = StepTrackingStatus.idle,
    this.activeSensor = StepSensorKind.none,
    this.todaySteps,
    this.isManualBaseline = false,
    this.hasPendingSync = false,
    this.checkpointUpdatedAt,
    this.lastSyncedUpdatedAt,
    this.manualBaselineUpdatedAt,
    this.errorMessage,
  });

  final String? ownerUserId;

  /// Date-only UTC carrier matching [DailyStepRecord.calendarDate].
  final DateTime? activeDate;
  final bool initialized;
  final bool isLoading;
  final bool isBusy;
  final bool isEnabled;
  final bool isListening;
  final bool isForeground;
  final StepSensorCapabilities capabilities;
  final StepPermissionState permissionState;
  final StepTrackingStatus status;
  final StepSensorKind activeSensor;

  /// Live daily step count for [activeDate], or `null` when unavailable,
  /// unrecorded, signed out, or cleared by deletion (never fabricates `0`).
  final int? todaySteps;
  final bool isManualBaseline;
  final bool hasPendingSync;
  final DateTime? checkpointUpdatedAt;
  final DateTime? lastSyncedUpdatedAt;
  final DateTime? manualBaselineUpdatedAt;
  final String? errorMessage;

  bool get canOpenAppSettings =>
      capabilities.isSupported &&
      permissionState == StepPermissionState.permanentlyDenied;

  bool get needsPermissionRequest =>
      capabilities.isSupported &&
      !permissionState.isAllowed &&
      permissionState != StepPermissionState.permanentlyDenied;

  bool get hasLiveDeviceSteps =>
      ownerUserId != null && activeDate != null && todaySteps != null;
}

/// App-level controller owning foreground automatic step tracking for the
/// currently authenticated FitTrack account.
///
/// Orchestrates Prompt 1's [StepSensorSource] and [DailyStepAccumulator] with
/// Prompt 2's [StepCheckpointStore] and [AutomaticStepSyncCoordinator], plus
/// owner-scoped opt-in preferences ([StepTrackingPreferencesStore]).
///
/// Strictly foreground-only: no background services, persistent notifications,
/// boot receivers, or multi-day offline queues are started here.
class AutomaticStepTrackerController extends ChangeNotifier {
  AutomaticStepTrackerController({
    required StepSensorSource sensorSource,
    required StepTrackingPreferencesStore preferencesStore,
    required AutomaticStepSyncCoordinator syncCoordinator,
    DailyStepAccumulator? accumulator,
    DateTime Function()? clock,
    bool initialForeground = true,
  }) : _sensorSource = sensorSource,
       _preferencesStore = preferencesStore,
       _syncCoordinator = syncCoordinator,
       _accumulator = accumulator ?? DailyStepAccumulator(),
       _clock = clock ?? DateTime.now,
       _isForeground = initialForeground {
    _snapshot = AutomaticStepTrackingSnapshot(isForeground: initialForeground);
  }

  final StepSensorSource _sensorSource;
  final StepTrackingPreferencesStore _preferencesStore;
  final AutomaticStepSyncCoordinator _syncCoordinator;
  final DailyStepAccumulator _accumulator;
  final DateTime Function() _clock;

  AuthSessionController? _authController;
  StreamSubscription<StepSensorReading>? _sensorSubscription;
  Future<void> _eventQueue = Future<void>.value();

  late AutomaticStepTrackingSnapshot _snapshot;
  AutomaticStepTrackingSnapshot get snapshot => _snapshot;

  String? _ownerId;
  int? _boundAuthGeneration;
  int _ownerGeneration = 0;
  bool _isForeground;
  bool _isStartingListening = false;
  bool _disposed = false;
  bool _syncingAuth = false;
  String? _initializingOwnerId;
  bool _recheckAuthAfterCurrent = false;

  DateTime get _todayCarrier => stepsCalendarDate(_clock());

  /// Safely and idempotently binds this controller to [authController].
  void bindAuthController(AuthSessionController? authController) {
    if (_disposed) return;
    if (identical(_authController, authController)) {
      _handleAuthChanged();
      return;
    }
    _authController?.removeListener(_handleAuthChanged);
    _authController = authController;
    _authController?.addListener(_handleAuthChanged);
    _handleAuthChanged();
  }

  void _handleAuthChanged() {
    final auth = _authController;
    if (_disposed || auth == null) return;
    unawaited(
      syncWithAuthSession(
        status: auth.status,
        userId: auth.userId,
        generation: auth.generation,
      ),
    );
  }

  /// Synchronizes tracking lifecycle with an authentication session transition.
  Future<void> syncWithAuthSession({
    required AuthSessionStatus status,
    required String? userId,
    required int generation,
  }) async {
    if (_disposed) return;

    final normalizedOwner =
        status == AuthSessionStatus.authenticated && userId != null
        ? userId.trim().toLowerCase()
        : null;

    if (normalizedOwner == null) {
      await _detachCurrentOwner(clearForSignedOut: true);
      return;
    }

    // Ignore duplicate notifications for an already-attached or in-progress owner.
    if (_ownerId == normalizedOwner &&
        _boundAuthGeneration == generation &&
        (_snapshot.initialized || _initializingOwnerId == normalizedOwner)) {
      return;
    }

    if (_syncingAuth && _initializingOwnerId == normalizedOwner) {
      _recheckAuthAfterCurrent = true;
      return;
    }

    _syncingAuth = true;
    _initializingOwnerId = normalizedOwner;
    final opGeneration = ++_ownerGeneration;

    // Immediately stop the previous owner's sensor stream and wipe visible state
    // so zero checkpoint or step data can leak across accounts.
    await _stopSensorAndSubscription();
    _accumulator.reset();
    await _syncCoordinator.detachOwner(flushPending: false);
    if (_disposed || opGeneration != _ownerGeneration) {
      _finishAuthSyncIfCurrent(opGeneration);
      return;
    }

    _ownerId = normalizedOwner;
    _boundAuthGeneration = generation;
    final today = _todayCarrier;
    _updateSnapshot(
      AutomaticStepTrackingSnapshot(
        ownerUserId: normalizedOwner,
        activeDate: today,
        initialized: false,
        isLoading: true,
        isForeground: _isForeground,
      ),
    );

    try {
      // 1. Load owner-scoped explicit opt-in preference (defaults to false).
      final prefResult = await _preferencesStore.loadEnabled(
        ownerUserId: normalizedOwner,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;

      final bool enabled;
      String? loadError;
      switch (prefResult) {
        case StepTrackingPreferenceSuccess<bool>(:final value):
          enabled = value;
        case StepTrackingPreferenceFailure<bool>():
          enabled = false;
          loadError =
              'Automatic tracking preference could not be loaded. Manual tracking still works.';
      }

      // 2. Attach coordinator and load owner-scoped checkpoint BEFORE restoring
      //    accumulator state or accepting any sensor events.
      final checkpointResult = await _syncCoordinator.attachOwner(
        normalizedOwner,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;

      DailyStepCheckpoint? restoredCheckpoint;
      switch (checkpointResult) {
        case StepCheckpointStoreSuccess<DailyStepCheckpoint?>(:final value):
          restoredCheckpoint = value;
        case StepCheckpointStoreFailure<DailyStepCheckpoint?>():
          restoredCheckpoint = null;
          loadError ??=
              'Local step tracking progress could not be restored. Manual tracking still works.';
      }

      // Handle calendar-date rollover if persisted checkpoint is from a prior day.
      final nowDate = _todayCarrier;
      if (restoredCheckpoint != null &&
          restoredCheckpoint.calendarDate.isBefore(nowDate)) {
        if (restoredCheckpoint.pendingSync) {
          await _syncCoordinator.flush(ownerUserId: normalizedOwner);
          if (_disposed || opGeneration != _ownerGeneration) return;
        }
        restoredCheckpoint = null;
        _accumulator.reset();
      } else if (restoredCheckpoint != null) {
        _accumulator.restoreState(restoredCheckpoint.toAccumulatorState());
      } else {
        _accumulator.reset();
      }

      // 3. Query device capabilities and actual OS permission status.
      final capabilities = await _safeGetCapabilities();
      if (_disposed || opGeneration != _ownerGeneration) return;
      final permission = capabilities.isSupported
          ? await _safeCheckPermission()
          : StepPermissionState.unknown;
      if (_disposed || opGeneration != _ownerGeneration) return;

      final status = _deriveStatus(
        capabilities: capabilities,
        permission: permission,
        enabled: enabled,
        listening: false,
      );

      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: normalizedOwner,
          activeDate: nowDate,
          checkpoint: restoredCheckpoint,
          initialized: true,
          isLoading: false,
          isBusy: false,
          isEnabled: enabled,
          isListening: false,
          isForeground: _isForeground,
          capabilities: capabilities,
          permissionState: permission,
          status: status,
          activeSensor: capabilities.preferredSensor,
          errorMessage: loadError,
        ),
      );

      // 4. Start listening ONLY when explicitly opted in, foregrounded,
      //    supported, and permitted.
      if (enabled &&
          _isForeground &&
          capabilities.isSupported &&
          permission.isAllowed) {
        await _startListeningIfEligible(expectedGeneration: opGeneration);
      }
    } finally {
      _finishAuthSyncIfCurrent(opGeneration);
      if (_recheckAuthAfterCurrent && !_disposed) {
        _recheckAuthAfterCurrent = false;
        _handleAuthChanged();
      }
    }
  }

  void _finishAuthSyncIfCurrent(int opGeneration) {
    if (opGeneration == _ownerGeneration) {
      _syncingAuth = false;
      _initializingOwnerId = null;
    }
  }

  Future<void> _detachCurrentOwner({required bool clearForSignedOut}) async {
    final opGeneration = ++_ownerGeneration;
    _syncingAuth = false;
    _initializingOwnerId = null;
    _recheckAuthAfterCurrent = false;
    _ownerId = null;
    _boundAuthGeneration = null;

    await _stopSensorAndSubscription();
    _accumulator.reset();
    // Never write or flush after sign-out / unauthenticated transition.
    await _syncCoordinator.detachOwner(flushPending: false);

    if (_disposed || opGeneration != _ownerGeneration) return;
    if (clearForSignedOut) {
      _updateSnapshot(
        AutomaticStepTrackingSnapshot(
          isForeground: _isForeground,
          initialized: false,
          isLoading: false,
        ),
      );
    }
  }

  /// Updates foreground/background app lifecycle state.
  ///
  /// When leaving the foreground, stops sensor listening immediately and flushes
  /// pending automatic sync if safe. On resume, rechecks owner, date rollover,
  /// capabilities, and actual OS permission status before resuming.
  Future<void> setForeground(bool foreground) async {
    if (_disposed) return;
    final wasForeground = _isForeground;
    _isForeground = foreground;

    final owner = _ownerId;
    final opGeneration = _ownerGeneration;
    if (owner == null) {
      _updateSnapshot(_copySnapshot(isForeground: foreground));
      return;
    }

    if (!foreground) {
      final wasEnabled = _snapshot.isEnabled;
      await _stopSensorAndSubscription();
      if (_disposed || opGeneration != _ownerGeneration) return;
      _updateSnapshot(
        _copySnapshot(
          isForeground: false,
          isListening: false,
          status: _deriveStatus(
            capabilities: _snapshot.capabilities,
            permission: _snapshot.permissionState,
            enabled: wasEnabled,
            listening: false,
          ),
        ),
      );
      if (wasEnabled) {
        await _flushAndApplyReanchor(owner: owner, opGeneration: opGeneration);
      }
      return;
    }

    // Moving into (or confirming) foreground.
    _updateSnapshot(_copySnapshot(isForeground: true));
    if (!wasForeground || (_snapshot.isEnabled && !_snapshot.isListening)) {
      await refreshCapabilities();
    }
  }

  /// Explicitly enables foreground automatic step tracking for the active owner.
  Future<void> enable() async {
    final owner = _ownerId;
    if (_disposed || owner == null || _snapshot.isBusy) return;
    final opGeneration = _ownerGeneration;

    _updateSnapshot(_copySnapshot(isBusy: true, errorMessage: null));

    final prefSaved = await _preferencesStore.setEnabled(
      ownerUserId: owner,
      enabled: true,
    );
    if (_disposed || opGeneration != _ownerGeneration) return;
    if (prefSaved is StepTrackingPreferenceFailure<void>) {
      _updateSnapshot(
        _copySnapshot(
          isBusy: false,
          errorMessage:
              'Could not save automatic tracking preference. Please try again.',
        ),
      );
      return;
    }

    await _checkDateRollover(owner: owner, opGeneration: opGeneration);
    if (_disposed || opGeneration != _ownerGeneration) return;

    final capabilities = await _safeGetCapabilities();
    if (_disposed || opGeneration != _ownerGeneration) return;

    var permission = capabilities.isSupported
        ? await _safeCheckPermission()
        : StepPermissionState.unknown;
    if (_disposed || opGeneration != _ownerGeneration) return;

    // Enabling is an explicit user action, so request permission if needed and
    // not permanently denied.
    if (capabilities.isSupported &&
        !permission.isAllowed &&
        permission != StepPermissionState.permanentlyDenied) {
      permission = await _safeRequestPermission();
      if (_disposed || opGeneration != _ownerGeneration) return;
    }

    final status = _deriveStatus(
      capabilities: capabilities,
      permission: permission,
      enabled: true,
      listening: false,
    );

    _updateSnapshot(
      _copySnapshot(
        isBusy: false,
        isEnabled: true,
        capabilities: capabilities,
        permissionState: permission,
        activeSensor: capabilities.preferredSensor,
        status: status,
        errorMessage: capabilities.isSupported
            ? null
            : 'This device does not support automatic step tracking. Manual entry remains available.',
      ),
    );

    if (_isForeground && capabilities.isSupported && permission.isAllowed) {
      await _startListeningIfEligible(expectedGeneration: opGeneration);
    }
  }

  /// Explicitly disables automatic step tracking for the active owner without
  /// deleting existing records or manual step history.
  ///
  /// Cancels pending sync timers and clears the hardware counter anchor so steps
  /// taken while disabled are never counted upon re-enabling.
  Future<void> disable() async {
    final owner = _ownerId;
    if (_disposed || owner == null || _snapshot.isBusy) return;
    final opGeneration = _ownerGeneration;

    _updateSnapshot(_copySnapshot(isBusy: true, errorMessage: null));
    await _stopSensorAndSubscription();
    if (_disposed || opGeneration != _ownerGeneration) return;

    final prefSaved = await _preferencesStore.setEnabled(
      ownerUserId: owner,
      enabled: false,
    );
    if (_disposed || opGeneration != _ownerGeneration) return;

    final pauseResult = await _syncCoordinator.pauseAndClearCounterAnchor(
      ownerUserId: owner,
    );
    if (_disposed || opGeneration != _ownerGeneration) return;

    if (pauseResult.checkpoint != null) {
      _accumulator.restoreState(pauseResult.checkpoint!.toAccumulatorState());
    }

    final storageFailed =
        prefSaved is StepTrackingPreferenceFailure<void> ||
        pauseResult.outcome == StepSyncOutcome.localSaveFailed;

    _updateSnapshot(
      _snapshotFromCheckpoint(
        ownerUserId: owner,
        activeDate: _todayCarrier,
        checkpoint: pauseResult.checkpoint ?? _syncCoordinator.currentCheckpoint,
        initialized: _snapshot.initialized,
        isLoading: false,
        isBusy: false,
        isEnabled: prefSaved is StepTrackingPreferenceSuccess<void>
            ? false
            : _snapshot.isEnabled,
        isListening: false,
        isForeground: _isForeground,
        capabilities: _snapshot.capabilities,
        permissionState: _snapshot.permissionState,
        status: StepTrackingStatus.idle,
        activeSensor: _snapshot.capabilities.preferredSensor,
        errorMessage: storageFailed
            ? 'Tracking stopped, but updated local preferences could not be saved.'
            : null,
      ),
    );
  }

  /// Explicitly requests step-recognition permission after a user tap.
  Future<void> requestPermission() async {
    final owner = _ownerId;
    if (_disposed || owner == null || _snapshot.isBusy) return;
    final opGeneration = _ownerGeneration;

    _updateSnapshot(_copySnapshot(isBusy: true, errorMessage: null));
    final capabilities = await _safeGetCapabilities();
    if (_disposed || opGeneration != _ownerGeneration) return;

    if (!capabilities.isSupported) {
      _updateSnapshot(
        _copySnapshot(
          isBusy: false,
          capabilities: capabilities,
          permissionState: StepPermissionState.unknown,
          activeSensor: StepSensorKind.none,
          status: StepTrackingStatus.unsupported,
          errorMessage:
              'This device does not support automatic step tracking. Manual entry remains available.',
        ),
      );
      return;
    }

    final permission = await _safeRequestPermission();
    if (_disposed || opGeneration != _ownerGeneration) return;

    final status = _deriveStatus(
      capabilities: capabilities,
      permission: permission,
      enabled: _snapshot.isEnabled,
      listening: _snapshot.isListening,
    );
    _updateSnapshot(
      _copySnapshot(
        isBusy: false,
        capabilities: capabilities,
        permissionState: permission,
        activeSensor: capabilities.preferredSensor,
        status: status,
        errorMessage: null,
      ),
    );

    if (_snapshot.isEnabled && _isForeground && permission.isAllowed) {
      await _startListeningIfEligible(expectedGeneration: opGeneration);
    }
  }

  /// Opens the platform app-settings page so the user can restore a permanently
  /// denied activity-recognition permission.
  Future<bool> openAppSettings() async {
    if (_disposed) return false;
    try {
      return await _sensorSource.openAppSettings();
    } on Object {
      return false;
    }
  }

  /// Re-checks date rollover, sensor capabilities, and actual OS permission,
  /// resuming foreground tracking automatically if eligible.
  Future<void> refreshCapabilities() async {
    final owner = _ownerId;
    if (_disposed || owner == null) return;
    final opGeneration = _ownerGeneration;

    await _checkDateRollover(owner: owner, opGeneration: opGeneration);
    if (_disposed || opGeneration != _ownerGeneration) return;

    final capabilities = await _safeGetCapabilities();
    if (_disposed || opGeneration != _ownerGeneration) return;
    final permission = capabilities.isSupported
        ? await _safeCheckPermission()
        : StepPermissionState.unknown;
    if (_disposed || opGeneration != _ownerGeneration) return;

    final stillEligible =
        _snapshot.isEnabled &&
        _isForeground &&
        capabilities.isSupported &&
        permission.isAllowed;

    if (!stillEligible && _snapshot.isListening) {
      await _stopSensorAndSubscription();
      if (_disposed || opGeneration != _ownerGeneration) return;
    }

    final status = _deriveStatus(
      capabilities: capabilities,
      permission: permission,
      enabled: _snapshot.isEnabled,
      listening: stillEligible && _snapshot.isListening,
    );
    _updateSnapshot(
      _copySnapshot(
        activeDate: _todayCarrier,
        capabilities: capabilities,
        permissionState: permission,
        activeSensor: capabilities.preferredSensor,
        isListening: stillEligible && _snapshot.isListening,
        status: status,
        errorMessage: null,
      ),
    );

    if (stillEligible && !_snapshot.isListening) {
      await _startListeningIfEligible(expectedGeneration: opGeneration);
    }
  }

  /// Called ONLY after [DailyStepsRepository] successfully saves or updates a
  /// manual step record. Re-anchors today's automatic baseline without
  /// overwriting or double-counting the manual value.
  Future<void> notifyManualSaveSucceeded(DailyStepRecord record) async {
    final owner = _ownerId;
    if (_disposed || owner == null) return;
    if (record.ownerUserId.toLowerCase() != owner) return;

    final today = _todayCarrier;
    if (record.calendarDate != today) return;

    final opGeneration = _ownerGeneration;
    final result = await _syncCoordinator.reanchorFromManualMutation(
      StepManualSavedMutation(record),
    );
    if (_disposed || opGeneration != _ownerGeneration) return;

    final checkpoint = result.checkpoint;
    if (checkpoint != null) {
      _accumulator.restoreState(checkpoint.toAccumulatorState());
      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: owner,
          activeDate: today,
          checkpoint: checkpoint,
          initialized: _snapshot.initialized,
          isLoading: false,
          isBusy: _snapshot.isBusy,
          isEnabled: _snapshot.isEnabled,
          isListening: _snapshot.isListening,
          isForeground: _isForeground,
          capabilities: _snapshot.capabilities,
          permissionState: _snapshot.permissionState,
          status: _snapshot.status,
          activeSensor: _snapshot.activeSensor,
          errorMessage: result.outcome == StepSyncOutcome.localSaveFailed
              ? 'Manual count saved, but automatic baseline could not be updated locally.'
              : null,
        ),
      );
    }
  }

  /// Called ONLY after [DailyStepsRepository] successfully deletes a step
  /// record. Resets today's active automatic baseline so stale steps are never
  /// resurrected.
  Future<void> notifyManualDeleteSucceeded({
    required String ownerUserId,
    required DateTime calendarDate,
  }) async {
    final owner = _ownerId;
    if (_disposed || owner == null) return;
    if (ownerUserId.trim().toLowerCase() != owner) return;

    final today = _todayCarrier;
    final normalizedDate = stepsCalendarDate(calendarDate);
    if (normalizedDate != today) return;

    final opGeneration = _ownerGeneration;
    final result = await _syncCoordinator.reanchorFromManualMutation(
      StepManualDeletedMutation(ownerUserId: owner, calendarDate: today),
    );
    if (_disposed || opGeneration != _ownerGeneration) return;

    final checkpoint = result.checkpoint;
    if (checkpoint != null) {
      _accumulator.restoreState(checkpoint.toAccumulatorState());
      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: owner,
          activeDate: today,
          checkpoint: checkpoint,
          initialized: _snapshot.initialized,
          isLoading: false,
          isBusy: _snapshot.isBusy,
          isEnabled: _snapshot.isEnabled,
          isListening: _snapshot.isListening,
          isForeground: _isForeground,
          capabilities: _snapshot.capabilities,
          permissionState: _snapshot.permissionState,
          status: _snapshot.status,
          activeSensor: _snapshot.activeSensor,
          errorMessage: result.outcome == StepSyncOutcome.localSaveFailed
              ? 'Record deleted, but automatic baseline could not be reset locally.'
              : null,
        ),
      );
    }
  }

  Future<void> _startListeningIfEligible({
    required int expectedGeneration,
  }) async {
    if (_disposed ||
        expectedGeneration != _ownerGeneration ||
        _ownerId == null ||
        !_snapshot.isEnabled ||
        !_isForeground ||
        !_snapshot.capabilities.isSupported ||
        !_snapshot.permissionState.isAllowed ||
        _snapshot.isListening ||
        _isStartingListening) {
      return;
    }

    _isStartingListening = true;
    try {
      final startResult = await _sensorSource.startListening();
      if (_disposed || expectedGeneration != _ownerGeneration) {
        await _safeStopListening();
        return;
      }

      if (!startResult.started) {
        final nextPermission =
            startResult.permissionState == StepPermissionState.unknown
            ? _snapshot.permissionState
            : startResult.permissionState;
        _updateSnapshot(
          _copySnapshot(
            isListening: false,
            permissionState: nextPermission,
            status: startResult.status,
            activeSensor: startResult.activeSensor,
            errorMessage: startResult.status == StepTrackingStatus.error
                ? 'Step sensor could not be started. Manual entry remains available.'
                : null,
          ),
        );
        return;
      }

      // Guarantee at most one active stream subscription.
      await _cancelSensorSubscription();
      if (_disposed || expectedGeneration != _ownerGeneration) {
        await _safeStopListening();
        return;
      }

      _sensorSubscription = _sensorSource.readings.listen(
        (reading) => _enqueueReading(reading, expectedGeneration),
        onError: (Object _, StackTrace _) {
          unawaited(_handleSensorStreamError(expectedGeneration));
        },
        cancelOnError: false,
      );

      _updateSnapshot(
        _copySnapshot(
          isListening: true,
          status: StepTrackingStatus.listening,
          activeSensor: startResult.activeSensor,
          permissionState:
              startResult.permissionState == StepPermissionState.unknown
              ? _snapshot.permissionState
              : startResult.permissionState,
          errorMessage: null,
        ),
      );
    } on Object {
      if (_disposed || expectedGeneration != _ownerGeneration) return;
      _updateSnapshot(
        _copySnapshot(
          isListening: false,
          status: StepTrackingStatus.error,
          errorMessage:
              'Step sensor is temporarily unavailable. Manual entry remains available.',
        ),
      );
    } finally {
      _isStartingListening = false;
    }
  }

  void _enqueueReading(StepSensorReading reading, int expectedGeneration) {
    _eventQueue = _eventQueue
        .then((_) => _processReading(reading, expectedGeneration))
        .catchError((Object _) {});
  }

  Future<void> _processReading(
    StepSensorReading reading,
    int expectedGeneration,
  ) async {
    final owner = _ownerId;
    if (_disposed ||
        expectedGeneration != _ownerGeneration ||
        owner == null ||
        !_snapshot.isEnabled ||
        !_isForeground) {
      return;
    }

    final previousCheckpoint = _syncCoordinator.currentCheckpoint;
    final accumulation = _accumulator.processReading(reading);
    final nextState = accumulation.state;

    if (nextState == null ||
        accumulation.outcome == StepAccumulationOutcome.ignoredInvalidReading ||
        accumulation.outcome == StepAccumulationOutcome.ignoredBackwardsClock) {
      return;
    }

    // Midnight rollover detected via sensor event: flush yesterday's pending
    // sync before replacing the coordinator's active checkpoint with today's.
    if (accumulation.outcome == StepAccumulationOutcome.rolledOverToNewDay &&
        previousCheckpoint != null &&
        previousCheckpoint.pendingSync) {
      await _syncCoordinator.flush(ownerUserId: owner);
      if (_disposed || expectedGeneration != _ownerGeneration) return;
    }

    final syncResult = await _syncCoordinator.recordAutomaticUpdate(
      ownerUserId: owner,
      accumulatorState: nextState,
    );
    if (_disposed || expectedGeneration != _ownerGeneration) return;

    if (syncResult.requiresAccumulatorReanchor &&
        syncResult.checkpoint != null) {
      _accumulator.restoreState(syncResult.checkpoint!.toAccumulatorState());
    }

    final activeCheckpoint =
        syncResult.checkpoint ?? _syncCoordinator.currentCheckpoint;
    if (activeCheckpoint == null) return;

    _updateSnapshot(
      _snapshotFromCheckpoint(
        ownerUserId: owner,
        activeDate: activeCheckpoint.calendarDate,
        checkpoint: activeCheckpoint,
        initialized: true,
        isLoading: false,
        isBusy: _snapshot.isBusy,
        isEnabled: _snapshot.isEnabled,
        isListening: _snapshot.isListening,
        isForeground: _isForeground,
        capabilities: _snapshot.capabilities,
        permissionState: _snapshot.permissionState,
        status: _snapshot.status,
        activeSensor: _snapshot.activeSensor,
        errorMessage: syncResult.outcome == StepSyncOutcome.localSaveFailed
            ? 'Could not save step progress locally.'
            : null,
      ),
    );
  }

  Future<void> _handleSensorStreamError(int expectedGeneration) async {
    if (_disposed || expectedGeneration != _ownerGeneration) return;
    await _stopSensorAndSubscription();
    if (_disposed || expectedGeneration != _ownerGeneration) return;
    _updateSnapshot(
      _copySnapshot(
        isListening: false,
        status: StepTrackingStatus.error,
        errorMessage:
            'Step sensor stream was interrupted. Retry or continue logging steps manually.',
      ),
    );
  }

  Future<void> _checkDateRollover({
    required String owner,
    required int opGeneration,
  }) async {
    final today = _todayCarrier;
    final current = _syncCoordinator.currentCheckpoint;
    if (current != null && current.calendarDate.isBefore(today)) {
      if (current.pendingSync) {
        await _syncCoordinator.flush(ownerUserId: owner);
        if (_disposed || opGeneration != _ownerGeneration) return;
      }
      _accumulator.reset();
      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: owner,
          activeDate: today,
          checkpoint: null,
          initialized: _snapshot.initialized,
          isLoading: false,
          isBusy: _snapshot.isBusy,
          isEnabled: _snapshot.isEnabled,
          isListening: _snapshot.isListening,
          isForeground: _isForeground,
          capabilities: _snapshot.capabilities,
          permissionState: _snapshot.permissionState,
          status: _snapshot.status,
          activeSensor: _snapshot.activeSensor,
          errorMessage: _snapshot.errorMessage,
        ),
      );
    } else if (_snapshot.activeDate != null &&
        _snapshot.activeDate!.isBefore(today)) {
      _accumulator.reset();
      _updateSnapshot(_copySnapshot(activeDate: today, clearTodaySteps: true));
    }
  }

  Future<void> _flushAndApplyReanchor({
    required String owner,
    required int opGeneration,
  }) async {
    final result = await _syncCoordinator.flush(ownerUserId: owner);
    if (_disposed || opGeneration != _ownerGeneration) return;
    if (result.requiresAccumulatorReanchor && result.checkpoint != null) {
      _accumulator.restoreState(result.checkpoint!.toAccumulatorState());
    }
    final activeCheckpoint =
        result.checkpoint ?? _syncCoordinator.currentCheckpoint;
    if (activeCheckpoint != null &&
        activeCheckpoint.calendarDate == _todayCarrier) {
      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: owner,
          activeDate: activeCheckpoint.calendarDate,
          checkpoint: activeCheckpoint,
          initialized: _snapshot.initialized,
          isLoading: false,
          isBusy: _snapshot.isBusy,
          isEnabled: _snapshot.isEnabled,
          isListening: _snapshot.isListening,
          isForeground: _isForeground,
          capabilities: _snapshot.capabilities,
          permissionState: _snapshot.permissionState,
          status: _snapshot.status,
          activeSensor: _snapshot.activeSensor,
          errorMessage: _snapshot.errorMessage,
        ),
      );
    }
  }

  Future<void> _stopSensorAndSubscription() async {
    await _cancelSensorSubscription();
    await _safeStopListening();
  }

  Future<void> _cancelSensorSubscription() async {
    final active = _sensorSubscription;
    _sensorSubscription = null;
    if (active != null) {
      try {
        await active.cancel();
      } on Object {
        // Best-effort cancellation.
      }
    }
  }

  Future<void> _safeStopListening() async {
    try {
      await _sensorSource.stopListening();
    } on Object {
      // Best-effort stop.
    }
  }

  Future<StepSensorCapabilities> _safeGetCapabilities() async {
    try {
      return await _sensorSource.getCapabilities();
    } on Object {
      return const StepSensorCapabilities.unsupported();
    }
  }

  Future<StepPermissionState> _safeCheckPermission() async {
    try {
      return await _sensorSource.checkPermission();
    } on Object {
      return StepPermissionState.unknown;
    }
  }

  Future<StepPermissionState> _safeRequestPermission() async {
    try {
      return await _sensorSource.requestPermission();
    } on Object {
      return StepPermissionState.unknown;
    }
  }

  StepTrackingStatus _deriveStatus({
    required StepSensorCapabilities capabilities,
    required StepPermissionState permission,
    required bool enabled,
    required bool listening,
  }) {
    if (!capabilities.isSupported) return StepTrackingStatus.unsupported;
    if (permission == StepPermissionState.permanentlyDenied) {
      return StepTrackingStatus.permissionPermanentlyDenied;
    }
    if (!permission.isAllowed) {
      return enabled
          ? StepTrackingStatus.permissionRequired
          : StepTrackingStatus.idle;
    }
    if (enabled && listening) return StepTrackingStatus.listening;
    return StepTrackingStatus.idle;
  }

  AutomaticStepTrackingSnapshot _snapshotFromCheckpoint({
    required String ownerUserId,
    required DateTime activeDate,
    required DailyStepCheckpoint? checkpoint,
    required bool initialized,
    required bool isLoading,
    required bool isBusy,
    required bool isEnabled,
    required bool isListening,
    required bool isForeground,
    required StepSensorCapabilities capabilities,
    required StepPermissionState permissionState,
    required StepTrackingStatus status,
    required StepSensorKind activeSensor,
    String? errorMessage,
  }) {
    final matchingCheckpoint =
        checkpoint != null && checkpoint.calendarDate == activeDate
        ? checkpoint
        : null;
    // Never fabricate 0 for an unrecorded initial anchor or deleted baseline.
    final int? visibleSteps;
    if (matchingCheckpoint == null) {
      visibleSteps = null;
    } else if (matchingCheckpoint.accumulatedSteps > 0) {
      visibleSteps = matchingCheckpoint.accumulatedSteps;
    } else if (matchingCheckpoint.lastSyncedSteps == 0 &&
        matchingCheckpoint.lastSyncedRecordId != null) {
      visibleSteps = 0;
    } else {
      visibleSteps = null;
    }

    return AutomaticStepTrackingSnapshot(
      ownerUserId: ownerUserId,
      activeDate: activeDate,
      initialized: initialized,
      isLoading: isLoading,
      isBusy: isBusy,
      isEnabled: isEnabled,
      isListening: isListening,
      isForeground: isForeground,
      capabilities: capabilities,
      permissionState: permissionState,
      status: status,
      activeSensor: activeSensor,
      todaySteps: visibleSteps,
      isManualBaseline: matchingCheckpoint?.isManualBaseline ?? false,
      hasPendingSync: matchingCheckpoint?.pendingSync ?? false,
      checkpointUpdatedAt: matchingCheckpoint?.updatedAt,
      lastSyncedUpdatedAt: matchingCheckpoint?.lastSyncedUpdatedAt,
      manualBaselineUpdatedAt: matchingCheckpoint?.manualBaselineUpdatedAt,
      errorMessage: errorMessage,
    );
  }

  AutomaticStepTrackingSnapshot _copySnapshot({
    DateTime? activeDate,
    bool? isBusy,
    bool? isEnabled,
    bool? isListening,
    bool? isForeground,
    StepSensorCapabilities? capabilities,
    StepPermissionState? permissionState,
    StepTrackingStatus? status,
    StepSensorKind? activeSensor,
    bool clearTodaySteps = false,
    Object? errorMessage = _sentinel,
  }) => AutomaticStepTrackingSnapshot(
    ownerUserId: _snapshot.ownerUserId,
    activeDate: activeDate ?? _snapshot.activeDate,
    initialized: _snapshot.initialized,
    isLoading: _snapshot.isLoading,
    isBusy: isBusy ?? _snapshot.isBusy,
    isEnabled: isEnabled ?? _snapshot.isEnabled,
    isListening: isListening ?? _snapshot.isListening,
    isForeground: isForeground ?? _snapshot.isForeground,
    capabilities: capabilities ?? _snapshot.capabilities,
    permissionState: permissionState ?? _snapshot.permissionState,
    status: status ?? _snapshot.status,
    activeSensor: activeSensor ?? _snapshot.activeSensor,
    todaySteps: clearTodaySteps ? null : _snapshot.todaySteps,
    isManualBaseline: clearTodaySteps ? false : _snapshot.isManualBaseline,
    hasPendingSync: clearTodaySteps ? false : _snapshot.hasPendingSync,
    checkpointUpdatedAt: clearTodaySteps ? null : _snapshot.checkpointUpdatedAt,
    lastSyncedUpdatedAt: clearTodaySteps ? null : _snapshot.lastSyncedUpdatedAt,
    manualBaselineUpdatedAt: clearTodaySteps
        ? null
        : _snapshot.manualBaselineUpdatedAt,
    errorMessage: identical(errorMessage, _sentinel)
        ? _snapshot.errorMessage
        : errorMessage as String?,
  );

  void _updateSnapshot(AutomaticStepTrackingSnapshot next) {
    if (_disposed) return;
    _snapshot = next;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _ownerGeneration++;
    _authController?.removeListener(_handleAuthChanged);
    _authController = null;
    unawaited(_stopSensorAndSubscription());
    _syncCoordinator.dispose();
    super.dispose();
  }
}

const Object _sentinel = Object();
