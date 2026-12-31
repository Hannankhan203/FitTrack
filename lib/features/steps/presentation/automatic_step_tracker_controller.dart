import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../data/automatic_step_sync_coordinator.dart';
import '../data/local_daily_step_activity_store.dart';
import '../domain/daily_step_accumulator.dart';
import '../domain/daily_step_activity.dart';
import '../domain/daily_step_checkpoint.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import '../domain/step_checkpoint_store.dart';
import '../domain/step_connectivity_source.dart';
import '../domain/step_notification_service.dart';
import '../domain/step_sensor_source.dart';
import '../domain/step_sync_diagnostics.dart';
import '../domain/step_sync_retry_policy.dart';
import '../domain/step_tracking_models.dart';
import '../domain/step_tracking_preferences_store.dart';
import 'step_notification_content.dart';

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
    this.isBackgroundTrackingActive = false,
    this.capabilities = const StepSensorCapabilities.unsupported(),
    this.permissionState = StepPermissionState.unknown,
    this.status = StepTrackingStatus.idle,
    this.activeSensor = StepSensorKind.none,
    this.todaySteps,
    this.isManualBaseline = false,
    this.hasPendingSync = false,
    this.isSyncing = false,
    this.pendingSyncBatchCount = 0,
    this.syncStatus = StepSyncDisplayStatus.synced,
    this.isNetworkAvailable,
    this.hasSyncStorageIssue = false,
    this.hasAuthoritativeSyncConflict = false,
    this.syncActionRequiredReason,
    this.syncBlockedState,
    this.nextSyncRetryAt,
    this.pendingPriorDayDate,
    this.pendingPriorDaySteps,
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

  /// Whether the native Android foreground service has been confirmed active
  /// for [ownerUserId] and is eligible to retain tracking across background
  /// and detached lifecycle transitions.
  final bool isBackgroundTrackingActive;
  final StepSensorCapabilities capabilities;
  final StepPermissionState permissionState;
  final StepTrackingStatus status;
  final StepSensorKind activeSensor;

  /// Live daily step count for [activeDate], or `null` when unavailable,
  /// unrecorded, signed out, or cleared by deletion (never fabricates `0`).
  final int? todaySteps;
  final bool isManualBaseline;
  final bool hasPendingSync;

  /// Whether the sync coordinator currently has an active upload or queue
  /// synchronization pass in flight.
  final bool isSyncing;

  /// Number of durable pending-sync batches currently awaiting synchronization.
  final int pendingSyncBatchCount;

  /// User-facing synchronization state derived truthfully from durable local
  /// queue/checkpoint state, connectivity, retry schedule, and health signals.
  final StepSyncDisplayStatus syncStatus;

  /// Last known usable network availability (`true` online, `false` offline,
  /// or `null` when connectivity state is unavailable/not monitored).
  final bool? isNetworkAvailable;

  /// Whether durable pending-sync queue storage or native spool storage
  /// reported corruption, capacity exhaustion, or unavailability.
  final bool hasSyncStorageIssue;

  /// Whether at least one durable pending batch is preserved due to an
  /// authoritative remote conflict (such as a `health_integration` record).
  final bool hasAuthoritativeSyncConflict;

  /// Concise non-technical reason when [syncStatus] is
  /// [StepSyncDisplayStatus.actionRequired], or `null` otherwise.
  final StepSyncActionReason? syncActionRequiredReason;

  /// Earliest non-transient blocked synchronization state for [ownerUserId],
  /// or `null` when no queued batch is blocked.
  final StepSyncBlockedState? syncBlockedState;

  /// Next scheduled automatic retry timestamp for deferred transient batches,
  /// or `null` when no retry timer is currently armed.
  final DateTime? nextSyncRetryAt;

  /// Earlier calendar date whose unsynchronized checkpoint is blocking rollover
  /// in the single-active-checkpoint store, or `null` when rollover is clear.
  final DateTime? pendingPriorDayDate;

  /// Step count preserved locally for [pendingPriorDayDate], or `null` when
  /// no prior-day checkpoint is blocking rollover.
  final int? pendingPriorDaySteps;
  final DateTime? checkpointUpdatedAt;
  final DateTime? lastSyncedUpdatedAt;
  final DateTime? manualBaselineUpdatedAt;
  final String? errorMessage;

  bool get hasBlockedSync => syncBlockedState != null;

  bool get hasSyncActionRequired =>
      syncStatus == StepSyncDisplayStatus.actionRequired;

  bool get isRolloverBlocked => pendingPriorDayDate != null;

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
    required this._sensorSource,
    required this._preferencesStore,
    required this._syncCoordinator,
    this._connectivitySource,
    DailyStepAccumulator? accumulator,
    DateTime Function()? clock,
    bool initialForeground = true,
    this._backgroundStartPollInterval = const Duration(milliseconds: 50),
    this._backgroundStartReadinessTimeout = const Duration(milliseconds: 2000),
    this._metricsController,
    this._activityStore,
  }) : _accumulator = accumulator ?? DailyStepAccumulator(),
       _clock = clock ?? DateTime.now,
       _isForeground = initialForeground {
    _snapshot = AutomaticStepTrackingSnapshot(isForeground: initialForeground);
    _syncCoordinator.setStateObserver(_handleCoordinatorStateChanged);
    _metricsController?.addListener(_handleMetricsChanged);
  }

  final StepSensorSource _sensorSource;
  final StepTrackingPreferencesStore _preferencesStore;
  final AutomaticStepSyncCoordinator _syncCoordinator;
  final StepConnectivitySource? _connectivitySource;
  final DailyStepAccumulator _accumulator;
  final DateTime Function() _clock;
  final Duration _backgroundStartPollInterval;
  final Duration _backgroundStartReadinessTimeout;
  final StepNotificationMetricsController? _metricsController;
  final LocalDailyStepActivityStore? _activityStore;

  AuthSessionController? _authController;
  StreamSubscription<StepSensorReading>? _sensorSubscription;
  StreamSubscription<StepConnectivityRestoredEvent>? _connectivitySubscription;
  Future<void>? _inFlightConnectivityDrain;
  bool _pendingConnectivityFollowUp = false;
  Future<void> _eventQueue = Future<void>.value();

  late AutomaticStepTrackingSnapshot _snapshot;
  AutomaticStepTrackingSnapshot get snapshot => _snapshot;

  /// Bounded, redacted chronological diagnostics for the currently attached
  /// owner combining coordinator sync/queue/checkpoint events and native spool
  /// failures. Cleared on sign-out, owner switch, and disposal.
  List<StepSyncDiagnosticEntry> get syncDiagnostics {
    if (_disposed || _ownerId == null) {
      return const <StepSyncDiagnosticEntry>[];
    }
    final combined = <StepSyncDiagnosticEntry>[
      ..._syncCoordinator.diagnostics,
      ..._spoolDiagnostics.entries,
    ]..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    const maxEntries = StepSyncDiagnosticsBuffer.defaultMaxEntries;
    if (combined.length <= maxEntries) {
      return List<StepSyncDiagnosticEntry>.unmodifiable(combined);
    }
    return List<StepSyncDiagnosticEntry>.unmodifiable(
      combined.sublist(combined.length - maxEntries),
    );
  }

  String? _ownerId;
  int? _boundAuthGeneration;
  int _ownerGeneration = 0;
  int _foregroundGeneration = 0;
  bool _isForeground;
  bool _isInactiveTransient = false;
  bool _isDetached = false;
  bool _isStartingListening = false;
  bool _isStartingBackgroundService = false;
  bool _isDisabling = false;
  int _backgroundStartGeneration = 0;
  Future<void>? _inFlightBackgroundStart;
  bool _backgroundServiceActive = false;
  Future<void>? _inFlightRecovery;
  String? _lastPersistedBufferedOwner;
  int _lastPersistedBufferedSequence = 0;
  final Set<String> _appliedBufferedReadingIds = <String>{};
  DailyStepActivity? _currentActivity;
  final Map<DateTime, DailyStepActivity> _activityCacheByDate =
      <DateTime, DailyStepActivity>{};
  _BackgroundNotificationSyncKey? _lastConfirmedBackgroundNotification;
  _BackgroundNotificationSyncKey? _pendingBackgroundNotification;
  _BackgroundNotificationSyncKey? _inFlightBackgroundNotification;
  Future<void>? _backgroundNotificationFlushFuture;
  int _backgroundNotificationSyncGeneration = 0;
  int? _nativeSessionEpoch;

  /// Latest derived hourly activity breakdown for the currently attached owner.
  /// Returns `null` when signed out or before any activity is recorded/loaded.
  DailyStepActivity? get currentActivity {
    final owner = _ownerId;
    if (_disposed || owner == null) return null;
    final activity = _currentActivity;
    if (activity == null ||
        activity.ownerUserId.toLowerCase() != owner.toLowerCase()) {
      return null;
    }
    return activity;
  }

  /// Pending local unsynchronized step totals keyed by local calendar date for
  /// the currently attached owner, for streak calculation during offline periods.
  Map<DateTime, int> get pendingLocalStepsByDate {
    final owner = _ownerId;
    if (_disposed || owner == null) return const <DateTime, int>{};
    final result = <DateTime, int>{};
    for (final batch in _syncCoordinator.pendingBatches) {
      if (batch.ownerUserId.toLowerCase() == owner.toLowerCase()) {
        result[stepsCalendarDate(batch.calendarDate)] = batch.targetStepCount;
      }
    }
    return Map<DateTime, int>.unmodifiable(result);
  }

  /// Loads derived hourly activity for [calendarDate] scoped strictly to the
  /// currently attached owner.
  Future<DailyStepActivity?> loadActivityForDate(DateTime calendarDate) async {
    final owner = _ownerId;
    if (_disposed || owner == null) return null;
    final normalizedDate = stepsCalendarDate(calendarDate);
    final cached = _activityCacheByDate[normalizedDate];
    if (cached != null &&
        cached.ownerUserId.toLowerCase() == owner.toLowerCase()) {
      return cached;
    }
    final store = _activityStore;
    if (store == null) return null;
    final opGeneration = _ownerGeneration;
    final loaded = await store.loadForDate(
      ownerUserId: owner,
      calendarDate: normalizedDate,
    );
    if (_disposed || opGeneration != _ownerGeneration || _ownerId != owner) {
      return null;
    }
    if (loaded case StepActivityStoreSuccess<DailyStepActivity?>(
      :final value,
    )) {
      if (value != null &&
          value.ownerUserId.toLowerCase() == owner.toLowerCase()) {
        _activityCacheByDate[normalizedDate] = value;
        if (normalizedDate == _todayCarrier) {
          _currentActivity = value;
        }
        return value;
      }
    }
    return null;
  }

  void _clearOwnerActivityState() {
    _currentActivity = null;
    _activityCacheByDate.clear();
  }

  Future<void> _hydrateTodayActivity({
    required String owner,
    required DateTime today,
    required int opGeneration,
  }) async {
    final store = _activityStore;
    if (store == null) return;
    final loaded = await store.loadForDate(
      ownerUserId: owner,
      calendarDate: today,
    );
    if (_disposed || opGeneration != _ownerGeneration || _ownerId != owner) {
      return;
    }
    if (loaded case StepActivityStoreSuccess<DailyStepActivity?>(
      :final value,
    )) {
      if (value != null &&
          value.ownerUserId.toLowerCase() == owner.toLowerCase()) {
        _activityCacheByDate[today] = value;
        _currentActivity = value;
      }
    }
  }

  void _persistActivityBestEffort(DailyStepActivity activity) {
    final store = _activityStore;
    if (store == null) return;
    unawaited(store.save(activity));
  }

  DailyStepActivity? _recordAcceptedActivityDelta({
    required String owner,
    required StepAccumulationResult accumulation,
    required StepSensorReading reading,
    required DailyStepAccumulatorState? previousAccumulatorState,
    DateTime? firstEventTimestamp,
  }) {
    if (accumulation.addedSteps <= 0 ||
        reading.sensorKind == StepSensorKind.none) {
      return null;
    }
    final eventDate = stepsCalendarDate(reading.timestamp.toLocal());
    final priorForDate = _activityCacheByDate[eventDate];
    final previousActivity =
        priorForDate != null &&
            priorForDate.ownerUserId.toLowerCase() == owner.toLowerCase()
        ? priorForDate
        : (_currentActivity != null &&
                  _currentActivity!.calendarDate == eventDate &&
                  _currentActivity!.ownerUserId.toLowerCase() ==
                      owner.toLowerCase()
              ? _currentActivity
              : null);
    final nextActivity = DailyStepActivityEstimator.applyAcceptedDelta(
      current: previousActivity,
      ownerUserId: owner,
      addedSteps: accumulation.addedSteps,
      sensorKind: reading.sensorKind,
      eventTimestamp: reading.timestamp,
      firstEventTimestamp: firstEventTimestamp,
      elapsedRealtimeMs: reading.elapsedRealtimeMs,
      previousEventTimestamp: previousAccumulatorState?.lastEventTimestamp,
      previousElapsedRealtimeMs:
          previousAccumulatorState?.lastElapsedRealtimeMs,
      previousSensorKind: previousAccumulatorState?.sensorKind,
      updatedAt: _clock(),
    );
    if (nextActivity == null) return null;
    _activityCacheByDate[eventDate] = nextActivity;
    if (eventDate == _todayCarrier ||
        _currentActivity == null ||
        !eventDate.isBefore(_currentActivity!.calendarDate)) {
      _currentActivity = nextActivity;
    }
    return previousActivity;
  }

  void _restoreActivityForDate({
    required DateTime date,
    required DailyStepActivity? previousActivity,
    required DailyStepActivity? priorCurrentActivity,
  }) {
    if (previousActivity == null) {
      _activityCacheByDate.remove(date);
    } else {
      _activityCacheByDate[date] = previousActivity;
    }
    _currentActivity = priorCurrentActivity;
  }

  DisplayProjectionSeedPayload? _lastSeededDisplayProjection;
  DisplayProjectionSeedPayload? _pendingDisplayProjectionSeed;
  DisplayProjectionSeedPayload? _inFlightDisplayProjectionSeed;
  bool _pendingDisplayProjectionEpochLookup = false;
  int _displayProjectionSyncGeneration = 0;
  int _displayProjectionDeferCount = 0;
  bool get _deferDisplayProjectionSeeding => _displayProjectionDeferCount > 0;

  @visibleForTesting
  Future<void> waitForPendingBackgroundNotifications() async {
    Future<void>? current;
    while (!identical(current, _backgroundNotificationFlushFuture)) {
      current = _backgroundNotificationFlushFuture;
      if (current != null) {
        await current;
      }
    }
  }

  @visibleForTesting
  Future<void> waitForPendingDisplayProjectionSeeds() =>
      waitForPendingBackgroundNotifications();

  /// Refreshes owner-scoped profile and weight notification metrics for the
  /// active owner.
  Future<void> refreshNotificationMetrics() async {
    if (_disposed) return;
    final controller = _metricsController;
    final owner = _ownerId;
    if (controller == null || owner == null) return;
    await controller.refreshForOwner(owner, force: true);
  }

  void _handleMetricsChanged() {
    if (_disposed) return;
    _syncBackgroundNotificationIfActive(_snapshot);
  }

  bool? _isNetworkAvailable;
  String? _nativeSpoolFailureStatus;
  final StepSyncDiagnosticsBuffer _spoolDiagnostics =
      StepSyncDiagnosticsBuffer();
  bool _disposed = false;
  bool _syncingAuth = false;
  String? _initializingOwnerId;
  bool _recheckAuthAfterCurrent = false;
  String? _bootRestoreRetryOwner;
  int? _bootRestoreRetryAuthGeneration;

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

    final hasSessionIdentity =
        (status == AuthSessionStatus.authenticated ||
            (status == AuthSessionStatus.unavailable && userId != null)) &&
        userId != null;
    final normalizedOwner = hasSessionIdentity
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

    final previousOwner = _ownerId;
    final shouldFlushPreviousSpool =
        previousOwner != null &&
        previousOwner != normalizedOwner &&
        _canFlushOwnerSpoolBeforeDetach(previousOwner);
    _syncingAuth = true;
    _initializingOwnerId = normalizedOwner;
    final opGeneration = ++_ownerGeneration;
    if (previousOwner != normalizedOwner) {
      _backgroundServiceActive = false;
      _invalidateBackgroundNotificationSync();
      _metricsController?.clear();
    }

    // Cancel any previous owner's connectivity callback immediately before
    // tearing down sensor streams so stale network signals cannot fire across
    // owner switches.
    await _cancelConnectivitySubscription();
    if (_disposed || opGeneration != _ownerGeneration) {
      _finishAuthSyncIfCurrent(opGeneration);
      return;
    }

    // Immediately stop any active or previous owner's sensor stream first so no
    // live reading races while flushing previousOwner's durable native spool.
    if (previousOwner != null ||
        _sensorSubscription != null ||
        _snapshot.isListening) {
      await _stopSensorAndSubscription();
      if (_disposed || opGeneration != _ownerGeneration) {
        _finishAuthSyncIfCurrent(opGeneration);
        return;
      }
    }
    if (shouldFlushPreviousSpool) {
      await _flushPreviousOwnerSpoolBeforeDetach(
        owner: previousOwner,
        opGeneration: opGeneration,
      );
      if (_disposed || opGeneration != _ownerGeneration) {
        _finishAuthSyncIfCurrent(opGeneration);
        return;
      }
    }
    _resetBackgroundSessionState();
    _resetOwnerSyncObservability();
    if (previousOwner != null) {
      await _clearBackgroundOwnerSafely(
        ownerUserId: previousOwner,
        expectedGeneration: opGeneration,
      );
      if (_disposed || opGeneration != _ownerGeneration) {
        _finishAuthSyncIfCurrent(opGeneration);
        return;
      }
      await _clearBootRestoreSafely(
        ownerUserId: previousOwner,
        expectedGeneration: opGeneration,
      );
      if (_disposed || opGeneration != _ownerGeneration) {
        _finishAuthSyncIfCurrent(opGeneration);
        return;
      }
    }
    _accumulator.reset();
    _clearOwnerActivityState();
    await _syncCoordinator.detachOwner(flushPending: false);
    if (_disposed || opGeneration != _ownerGeneration) {
      _finishAuthSyncIfCurrent(opGeneration);
      return;
    }

    _ownerId = normalizedOwner;
    _boundAuthGeneration = generation;
    unawaited(
      _metricsController?.refreshForOwner(normalizedOwner, force: true),
    );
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

    _displayProjectionDeferCount++;
    try {
      // 0. Inspect native background state once for cold-start reconciliation.
      //    If a stale boot-restored service belongs to another owner, stop it
      //    and clear its boot eligibility WITHOUT draining or acknowledging it.
      var effectiveNativeState = await _safeGetBackgroundTrackingState();
      if (_disposed || opGeneration != _ownerGeneration) return;
      _captureNativeSessionEpochForOwner(effectiveNativeState, normalizedOwner);
      var stoppedStaleBootService = false;
      final trimmedNativeOwner = effectiveNativeState.activeOwnerUserId?.trim();
      if (trimmedNativeOwner != null &&
          trimmedNativeOwner.isNotEmpty &&
          trimmedNativeOwner.toLowerCase() != normalizedOwner) {
        if (effectiveNativeState.restoredFromBoot) {
          stoppedStaleBootService = await _stopStaleBootServiceAndClearSafely(
            staleOwnerUserId: trimmedNativeOwner,
            expectedGeneration: opGeneration,
          );
          if (_disposed || opGeneration != _ownerGeneration) return;
          if (stoppedStaleBootService) {
            effectiveNativeState = const BackgroundTrackingState.inactive();
          }
        } else if (effectiveNativeState.bootRestorePending) {
          await _clearBootRestoreSafely(
            ownerUserId: trimmedNativeOwner,
            expectedGeneration: opGeneration,
          );
          if (_disposed || opGeneration != _ownerGeneration) return;
        }
      }

      // 1. Load owner-scoped explicit opt-in preference (defaults to false).
      final prefResult = await _preferencesStore.loadEnabled(
        ownerUserId: normalizedOwner,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;

      final bool enabled;
      var prefLoadFailed = false;
      String? loadError;
      switch (prefResult) {
        case StepTrackingPreferenceSuccess<bool>(:final value):
          enabled = value;
        case StepTrackingPreferenceFailure<bool>():
          enabled = false;
          prefLoadFailed = true;
          loadError = 'Automatic tracking preference could not be loaded. Manual tracking still works.';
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
          loadError ??= 'Local step tracking progress could not be restored. Manual tracking still works.';
      }

      // 3. Query device capabilities and actual OS permission status before
      //    finalizing prior-day rollover when a durable queue is enabled, so
      //    pending native spool readings from the checkpoint's date combine
      //    with the restored checkpoint before rolling into the durable queue.
      final capResult = await _safeGetCapabilitiesWithStatus();
      if (_disposed || opGeneration != _ownerGeneration) return;
      final capabilities = capResult.capabilities;
      final permission = capabilities.isSupported
          ? await _safeCheckPermission()
          : StepPermissionState.unknown;
      if (_disposed || opGeneration != _ownerGeneration) return;

      // Handle calendar-date rollover if persisted checkpoint is from a prior day.
      final nowDate = _todayCarrier;
      await _hydrateTodayActivity(
        owner: normalizedOwner,
        today: nowDate,
        opGeneration: opGeneration,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;
      var rolloverBlocked = false;
      var attemptedQueueFlush = false;
      var deferredPriorDayRollover = false;
      final canRecoverPriorDaySpoolFirst =
          _syncCoordinator.hasDurableQueue &&
          enabled &&
          capabilities.isSupported &&
          permission.isAllowed;

      if (restoredCheckpoint?.lastAppliedSpoolSequence
          case final persistedSpoolSeq?) {
        _lastPersistedBufferedOwner = normalizedOwner;
        _lastPersistedBufferedSequence = persistedSpoolSeq;
      }

      if (restoredCheckpoint != null &&
          restoredCheckpoint.calendarDate.isBefore(nowDate)) {
        if (canRecoverPriorDaySpoolFirst) {
          // Keep the prior-day checkpoint active in the accumulator while
          // recovering any remaining native spool readings for that day (and
          // intermediate offline days), then finalize rollover afterward.
          deferredPriorDayRollover = true;
          _accumulator.restoreState(restoredCheckpoint.toAccumulatorState());
        } else if (restoredCheckpoint.pendingSync) {
          attemptedQueueFlush = _syncCoordinator.hasDurableQueue;
          final resolved = await _resolvePriorDayRollover(
            owner: normalizedOwner,
            targetDate: nowDate,
            opGeneration: opGeneration,
          );
          if (_disposed || opGeneration != _ownerGeneration) return;
          if (!resolved) {
            final preserved =
                _syncCoordinator.currentCheckpoint ?? restoredCheckpoint;
            restoredCheckpoint = preserved;
            rolloverBlocked = true;
            _accumulator.restoreState(preserved.toAccumulatorState());
            loadError ??= _pendingRolloverMessage(preserved);
          } else {
            restoredCheckpoint = null;
            _accumulator.reset();
          }
        } else {
          restoredCheckpoint = null;
          _accumulator.reset();
        }
      } else if (restoredCheckpoint != null) {
        _accumulator.restoreState(restoredCheckpoint.toAccumulatorState());
      } else {
        _accumulator.reset();
      }

      final status = _deriveStatus(
        capabilities: capabilities,
        permission: permission,
        enabled: enabled,
        listening: false,
      );

      if (_connectivitySource != null) {
        _isNetworkAvailable = await _safeIsUsableNetworkAvailable();
        if (_disposed || opGeneration != _ownerGeneration) return;
      }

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
      if (!_isDetached) {
        _ensureConnectivitySubscription(
          owner: normalizedOwner,
          opGeneration: opGeneration,
        );
      }

      // 4. Reconcile active/boot-restored native tracking against the verified
      //    authenticated session, preferences, permissions, and rollover state.
      final sameOwnerReady = _isNativeBackgroundActiveForOwner(
        effectiveNativeState,
        normalizedOwner,
      );
      final sameOwnerBootRestored =
          effectiveNativeState.restoredFromBoot && sameOwnerReady;
      final pendingBootRestoreForOwner =
          effectiveNativeState.bootRestorePending && !sameOwnerReady;

      if (!rolloverBlocked &&
          enabled &&
          capabilities.isSupported &&
          permission.isAllowed &&
          sameOwnerBootRestored) {
        // Case A: Same verified owner and boot-restored service is already
        // running — adopt in place without dispatching a duplicate start,
        // recover durable native spool readings, finalize any remaining
        // prior-day rollover into the durable queue, and push fresh text.
        await _recoverBufferedReadings(
          owner: normalizedOwner,
          opGeneration: opGeneration,
          prefetchedState: effectiveNativeState,
        );
        if (_disposed || opGeneration != _ownerGeneration) return;
        if (deferredPriorDayRollover) {
          attemptedQueueFlush = true;
          rolloverBlocked = await _finalizeDeferredPriorDayRollover(
            owner: normalizedOwner,
            opGeneration: opGeneration,
          );
          if (_disposed || opGeneration != _ownerGeneration) return;
        }
        final blockedAfterRecovery =
            rolloverBlocked ||
            _syncCoordinator.hasUnsynchronizedPriorDay(_todayCarrier);
        if (!blockedAfterRecovery && !_isDisabling && _snapshot.isEnabled) {
          if (_isForeground) {
            await _startListeningIfEligible(expectedGeneration: opGeneration);
            if (_disposed || opGeneration != _ownerGeneration) return;
          }
          if (!_isDisabling &&
              _snapshot.isEnabled &&
              _snapshot.permissionState.isAllowed) {
            await _applyBackgroundServiceConfirmedReady(
              owner: normalizedOwner,
              expectedGeneration: opGeneration,
              startGeneration: _backgroundStartGeneration,
              activeSensor: effectiveNativeState.activeSensor,
              payload: _buildBackgroundNotificationPayload(_snapshot),
              nativeIsListening: effectiveNativeState.isListening,
              sessionEpoch: effectiveNativeState.sessionEpoch,
              forceNotificationRefresh: true,
            );
            if (_disposed || opGeneration != _ownerGeneration) return;
          }
        }
        if (!_isDisabling &&
            _snapshot.isEnabled &&
            _snapshot.capabilities.isSupported &&
            _snapshot.permissionState.isAllowed) {
          await _syncBootRestoreStateSafely(
            ownerUserId: normalizedOwner,
            trackingEnabled: true,
            hasPendingPriorDayBlock: _syncCoordinator.hasUnsynchronizedPriorDay(
              _todayCarrier,
            ),
            lastKnownStepDate: _resolveLastKnownStepDate(),
            expectedGeneration: opGeneration,
          );
        }
      } else if (!rolloverBlocked &&
          enabled &&
          _isForeground &&
          capabilities.isSupported &&
          permission.isAllowed) {
        await _recoverBufferedReadings(
          owner: normalizedOwner,
          opGeneration: opGeneration,
          prefetchedState: effectiveNativeState,
        );
        if (_disposed || opGeneration != _ownerGeneration) return;
        if (deferredPriorDayRollover) {
          attemptedQueueFlush = true;
          rolloverBlocked = await _finalizeDeferredPriorDayRollover(
            owner: normalizedOwner,
            opGeneration: opGeneration,
          );
          if (_disposed || opGeneration != _ownerGeneration) return;
        }
        if (!rolloverBlocked) {
          await _startListeningIfEligible(expectedGeneration: opGeneration);
          if (_disposed || opGeneration != _ownerGeneration) return;
        }

        final alreadyRetriedPending =
            pendingBootRestoreForOwner &&
            _bootRestoreRetryOwner == normalizedOwner &&
            _bootRestoreRetryAuthGeneration == generation;
        if (!rolloverBlocked &&
            !alreadyRetriedPending &&
            !_isDisabling &&
            _snapshot.isEnabled &&
            _snapshot.permissionState.isAllowed &&
            !_syncCoordinator.hasUnsynchronizedPriorDay(_todayCarrier)) {
          if (pendingBootRestoreForOwner) {
            _bootRestoreRetryOwner = normalizedOwner;
            _bootRestoreRetryAuthGeneration = generation;
          }
          await _ensureBackgroundServiceReady(expectedGeneration: opGeneration);
          if (_disposed || opGeneration != _ownerGeneration) return;
        }
        if (!_isDisabling &&
            _snapshot.isEnabled &&
            _snapshot.capabilities.isSupported &&
            _snapshot.permissionState.isAllowed) {
          await _syncBootRestoreStateSafely(
            ownerUserId: normalizedOwner,
            trackingEnabled: true,
            hasPendingPriorDayBlock: _syncCoordinator.hasUnsynchronizedPriorDay(
              _todayCarrier,
            ),
            lastKnownStepDate: _resolveLastKnownStepDate(),
            expectedGeneration: opGeneration,
          );
        }
      } else if (!enabled ||
          !capabilities.isSupported ||
          !permission.isAllowed) {
        await _clearBackgroundOwnerSafely(
          ownerUserId: normalizedOwner,
          expectedGeneration: opGeneration,
          expectedOwnerId: normalizedOwner,
        );
        if (_disposed || opGeneration != _ownerGeneration) return;
        final definitivelyIneligible =
            (!enabled && !prefLoadFailed) ||
            (!capResult.failed && !capabilities.isSupported) ||
            permission == StepPermissionState.denied ||
            permission == StepPermissionState.permanentlyDenied;
        if (definitivelyIneligible) {
          await _clearBootRestoreSafely(
            ownerUserId: normalizedOwner,
            expectedGeneration: opGeneration,
            expectedOwnerId: normalizedOwner,
          );
        }
      } else if (rolloverBlocked) {
        _resetBackgroundSessionState();
        if (!_isOwnerCleanupCurrent(
          opGeneration: opGeneration,
          owner: normalizedOwner,
        )) {
          return;
        }
        if (enabled && capabilities.isSupported && permission.isAllowed) {
          await _syncBootRestoreStateSafely(
            ownerUserId: normalizedOwner,
            trackingEnabled: true,
            hasPendingPriorDayBlock: true,
            lastKnownStepDate: _resolveLastKnownStepDate(),
            expectedGeneration: opGeneration,
          );
          if (!_isOwnerCleanupCurrent(
            opGeneration: opGeneration,
            owner: normalizedOwner,
          )) {
            return;
          }
        }
        // Preserve unprocessed native buffered readings: the existing
        // stopBackgroundTracking() API clears readingBuffer unconditionally.
        if (effectiveNativeState.activeOwnerUserId == normalizedOwner &&
            effectiveNativeState.hasBufferedReadings) {
          return;
        }
        if (!stoppedStaleBootService &&
            (effectiveNativeState.activeOwnerUserId == null ||
                effectiveNativeState.activeOwnerUserId == normalizedOwner)) {
          await _stopBackgroundTrackingSafely(
            ownerUserId: normalizedOwner,
            expectedGeneration: opGeneration,
            expectedOwnerId: normalizedOwner,
          );
        }
      } else if (deferredPriorDayRollover) {
        // Enabled & eligible but currently backgrounded (not Case A): recover
        // any durable spool entries and finalize prior-day rollover cleanly.
        await _recoverBufferedReadings(
          owner: normalizedOwner,
          opGeneration: opGeneration,
          prefetchedState: effectiveNativeState,
        );
        if (_disposed || opGeneration != _ownerGeneration) return;
        attemptedQueueFlush = true;
        rolloverBlocked = await _finalizeDeferredPriorDayRollover(
          owner: normalizedOwner,
          opGeneration: opGeneration,
        );
        if (_disposed || opGeneration != _ownerGeneration) return;
      }

      if (!rolloverBlocked &&
          !attemptedQueueFlush &&
          _syncCoordinator.hasPendingQueuedBatches &&
          !_disposed &&
          opGeneration == _ownerGeneration &&
          _ownerId == normalizedOwner) {
        await _flushAndApplyReanchor(
          owner: normalizedOwner,
          opGeneration: opGeneration,
        );
      }
    } finally {
      _decrementDisplayProjectionDefer();
      if (!_disposed &&
          opGeneration == _ownerGeneration &&
          _ownerId == normalizedOwner &&
          !_deferDisplayProjectionSeeding &&
          _backgroundServiceActive) {
        _syncBackgroundNotificationIfActive(
          _snapshot,
          forceReseedProjection: true,
        );
      }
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
    final previousOwner = _ownerId;
    final shouldFlushPreviousSpool =
        previousOwner != null && _canFlushOwnerSpoolBeforeDetach(previousOwner);
    final opGeneration = ++_ownerGeneration;
    _backgroundServiceActive = false;
    _invalidateBackgroundNotificationSync();
    _metricsController?.clear();
    _syncingAuth = false;
    _initializingOwnerId = null;
    _recheckAuthAfterCurrent = false;
    _bootRestoreRetryOwner = null;
    _bootRestoreRetryAuthGeneration = null;

    await _cancelConnectivitySubscription();
    if (_disposed || opGeneration != _ownerGeneration) return;
    await _stopSensorAndSubscription();
    if (_disposed || opGeneration != _ownerGeneration) return;
    if (shouldFlushPreviousSpool) {
      await _flushPreviousOwnerSpoolBeforeDetach(
        owner: previousOwner,
        opGeneration: opGeneration,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;
    }

    _ownerId = null;
    _boundAuthGeneration = null;
    _resetBackgroundSessionState();
    _resetOwnerSyncObservability();

    if (previousOwner != null) {
      await _clearBackgroundOwnerSafely(
        ownerUserId: previousOwner,
        expectedGeneration: opGeneration,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;
      await _clearBootRestoreSafely(
        ownerUserId: previousOwner,
        expectedGeneration: opGeneration,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;
    } else if (clearForSignedOut) {
      // Cold-start signed-out Case B: stop any stale boot-restored service and
      // clear its persisted eligibility WITHOUT draining buffered readings.
      final nativeState = await _safeGetBackgroundTrackingState();
      if (_disposed || opGeneration != _ownerGeneration) return;
      final staleOwner = nativeState.activeOwnerUserId;
      if (staleOwner != null) {
        await _stopStaleBootServiceAndClearSafely(
          staleOwnerUserId: staleOwner,
          expectedGeneration: opGeneration,
        );
        if (_disposed || opGeneration != _ownerGeneration) return;
      }
    }
    _accumulator.reset();
    _clearOwnerActivityState();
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

  bool _isCurrentForegroundTransition({
    required int opGeneration,
    required int foregroundGeneration,
  }) =>
      !_disposed &&
      opGeneration == _ownerGeneration &&
      foregroundGeneration == _foregroundGeneration;

  /// Handles deliberate Flutter [AppLifecycleState] transitions without
  /// conflating transient interruptions (`inactive`) or background-service
  /// handoff (`paused`, `hidden`, `detached`) with explicit shutdown.
  Future<void> handleAppLifecycleState(AppLifecycleState state) async {
    if (_disposed) return;
    switch (state) {
      case AppLifecycleState.resumed:
        _isInactiveTransient = false;
        _isDetached = false;
        unawaited(_metricsController?.refreshForOwner(_ownerId, force: true));
        await setForeground(true, forceResumeRecovery: true);
      case AppLifecycleState.inactive:
        // Opening the notification shade or transient system UI must not stop
        // the sensor or background service.
        _isInactiveTransient = true;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _isInactiveTransient = false;
        _isDetached = false;
        await setForeground(false);
      case AppLifecycleState.detached:
        _isInactiveTransient = false;
        _isDetached = true;
        await _handleDetachedLifecycle();
    }
  }

  Future<void> _handleDetachedLifecycle() async {
    if (_disposed) return;
    _isForeground = false;
    final transitionGeneration = ++_foregroundGeneration;
    await _cancelConnectivitySubscription();
    if (_disposed || transitionGeneration != _foregroundGeneration) return;
    final owner = _ownerId;
    final opGeneration = _ownerGeneration;
    if (owner == null) {
      _updateSnapshot(_copySnapshot(isForeground: false));
      return;
    }

    if (_isStartingBackgroundService && _inFlightBackgroundStart != null) {
      await _inFlightBackgroundStart;
      if (!_isCurrentForegroundTransition(
        opGeneration: opGeneration,
        foregroundGeneration: transitionGeneration,
      )) {
        return;
      }
    }

    final nativeState = await _safeGetBackgroundTrackingState();
    if (!_isCurrentForegroundTransition(
      opGeneration: opGeneration,
      foregroundGeneration: transitionGeneration,
    )) {
      return;
    }

    final serviceOwnsTracking =
        _isNativeBackgroundActiveForOwner(nativeState, owner) &&
        _snapshot.isEnabled &&
        _snapshot.permissionState.isAllowed &&
        !_snapshot.isRolloverBlocked;

    if (serviceOwnsTracking) {
      _backgroundServiceActive = true;
      // Disconnect only the Dart stream subscription; native runtime atomically
      // retains the sensor registration and routes events to its bounded buffer.
      await _cancelSensorSubscription();
      if (!_isCurrentForegroundTransition(
        opGeneration: opGeneration,
        foregroundGeneration: transitionGeneration,
      )) {
        return;
      }
      _updateSnapshot(
        _copySnapshot(
          isForeground: false,
          isListening: nativeState.isListening,
          isBackgroundTrackingActive: true,
          status: _deriveStatus(
            capabilities: _snapshot.capabilities,
            permission: _snapshot.permissionState,
            enabled: _snapshot.isEnabled,
            listening: nativeState.isListening,
          ),
        ),
      );
      return;
    }

    _backgroundServiceActive = false;
    await _stopSensorAndSubscription();
    if (!_isCurrentForegroundTransition(
      opGeneration: opGeneration,
      foregroundGeneration: transitionGeneration,
    )) {
      return;
    }
    _updateSnapshot(
      _copySnapshot(
        isForeground: false,
        isListening: false,
        isBackgroundTrackingActive: false,
        status: _deriveStatus(
          capabilities: _snapshot.capabilities,
          permission: _snapshot.permissionState,
          enabled: _snapshot.isEnabled,
          listening: false,
        ),
      ),
    );
  }

  /// Updates foreground/background app lifecycle state.
  ///
  /// When leaving the foreground with a confirmed active native background
  /// service, retains the shared sensor registration and foreground stream
  /// without stopping tracking. Otherwise stops foreground listening cleanly.
  /// On resume, recovers buffered readings safely, rechecks owner, date
  /// rollover, capabilities, and OS permission before resuming.
  Future<void> setForeground(
    bool foreground, {
    bool forceResumeRecovery = false,
  }) async {
    if (_disposed) return;
    final wasForeground = _isForeground;
    _isForeground = foreground;
    final transitionGeneration = foreground != wasForeground
        ? ++_foregroundGeneration
        : _foregroundGeneration;

    final owner = _ownerId;
    final opGeneration = _ownerGeneration;
    if (owner == null) {
      _updateSnapshot(_copySnapshot(isForeground: foreground));
      return;
    }

    if (!foreground) {
      final wasEnabled = _snapshot.isEnabled;
      final canCheckService =
          wasEnabled &&
          _snapshot.permissionState.isAllowed &&
          !_snapshot.isRolloverBlocked;
      if (canCheckService) {
        if (_isStartingBackgroundService && _inFlightBackgroundStart != null) {
          await _inFlightBackgroundStart;
          if (!_isCurrentForegroundTransition(
            opGeneration: opGeneration,
            foregroundGeneration: transitionGeneration,
          )) {
            return;
          }
        }
        final nativeState = await _safeGetBackgroundTrackingState();
        if (!_isCurrentForegroundTransition(
          opGeneration: opGeneration,
          foregroundGeneration: transitionGeneration,
        )) {
          return;
        }
        if (_isNativeBackgroundActiveForOwner(nativeState, owner)) {
          _backgroundServiceActive = true;
          _updateSnapshot(
            _copySnapshot(
              isForeground: false,
              isListening: nativeState.isListening || _snapshot.isListening,
              isBackgroundTrackingActive: true,
              status: _deriveStatus(
                capabilities: _snapshot.capabilities,
                permission: _snapshot.permissionState,
                enabled: wasEnabled,
                listening: nativeState.isListening || _snapshot.isListening,
              ),
            ),
          );
          await _flushAndApplyReanchor(
            owner: owner,
            opGeneration: opGeneration,
            expectedForegroundGeneration: transitionGeneration,
          );
          return;
        }
      }

      _backgroundServiceActive = false;
      await _stopSensorAndSubscription();
      if (!_isCurrentForegroundTransition(
        opGeneration: opGeneration,
        foregroundGeneration: transitionGeneration,
      )) {
        return;
      }
      _updateSnapshot(
        _copySnapshot(
          isForeground: false,
          isListening: false,
          isBackgroundTrackingActive: false,
          status: _deriveStatus(
            capabilities: _snapshot.capabilities,
            permission: _snapshot.permissionState,
            enabled: wasEnabled,
            listening: false,
          ),
        ),
      );
      if (wasEnabled) {
        await _flushAndApplyReanchor(
          owner: owner,
          opGeneration: opGeneration,
          expectedForegroundGeneration: transitionGeneration,
        );
      }
      return;
    }

    // Moving into (or confirming) foreground.
    _updateSnapshot(_copySnapshot(isForeground: true));
    if (!wasForeground ||
        forceResumeRecovery ||
        (_snapshot.isEnabled &&
            (!_snapshot.isListening || !_backgroundServiceActive))) {
      await refreshCapabilities(
        expectedForegroundGeneration: transitionGeneration,
        isAppResume: !wasForeground || forceResumeRecovery,
      );
    } else if (_snapshot.initialized) {
      if (!_isDetached) {
        _ensureConnectivitySubscription(
          owner: owner,
          opGeneration: opGeneration,
        );
      }
      _syncCoordinator.recalculateRetrySchedule();
    }
  }

  /// Explicitly enables foreground automatic step tracking for the active owner.
  Future<void> enable() async {
    final owner = _ownerId;
    if (_disposed || owner == null || _snapshot.isBusy) return;
    final opGeneration = _ownerGeneration;

    _updateSnapshot(_copySnapshot(isBusy: true, errorMessage: null));
    unawaited(_metricsController?.refreshForOwner(owner, force: true));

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

    final rolloverBlocked = _syncCoordinator.hasUnsynchronizedPriorDay(
      _todayCarrier,
    );

    final capResult = await _safeGetCapabilitiesWithStatus();
    if (_disposed || opGeneration != _ownerGeneration) return;
    final capabilities = capResult.capabilities;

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
        errorMessage: !capabilities.isSupported
            ? 'This device does not support automatic step tracking. Manual entry remains available.'
            : rolloverBlocked
            ? _snapshot.errorMessage
            : null,
      ),
    );

    _bootRestoreRetryOwner = null;
    _bootRestoreRetryAuthGeneration = null;
    if (capabilities.isSupported && permission.isAllowed) {
      await _syncBootRestoreStateSafely(
        ownerUserId: owner,
        trackingEnabled: true,
        hasPendingPriorDayBlock: rolloverBlocked,
        lastKnownStepDate: _resolveLastKnownStepDate(),
        expectedGeneration: opGeneration,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;
    } else if ((!capResult.failed && !capabilities.isSupported) ||
        permission == StepPermissionState.denied ||
        permission == StepPermissionState.permanentlyDenied) {
      await _clearBootRestoreSafely(
        ownerUserId: owner,
        expectedGeneration: opGeneration,
        expectedOwnerId: owner,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;
    }

    if (!rolloverBlocked &&
        !_isDisabling &&
        _snapshot.isEnabled &&
        _isForeground &&
        capabilities.isSupported &&
        permission.isAllowed) {
      await _startListeningIfEligible(expectedGeneration: opGeneration);
      if (_disposed ||
          opGeneration != _ownerGeneration ||
          _isDisabling ||
          !_snapshot.isEnabled) {
        return;
      }
      await _ensureBackgroundServiceReady(expectedGeneration: opGeneration);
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

    _isDisabling = true;
    try {
      _updateSnapshot(_copySnapshot(isBusy: true, errorMessage: null));
      _resetBackgroundSessionState();
      await _stopSensorAndSubscription();
      if (!_isOwnerCleanupCurrent(opGeneration: opGeneration, owner: owner)) {
        return;
      }
      await _stopBackgroundTrackingSafely(
        ownerUserId: owner,
        expectedGeneration: opGeneration,
        expectedOwnerId: owner,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;

      _bootRestoreRetryOwner = null;
      _bootRestoreRetryAuthGeneration = null;
      await _clearBootRestoreSafely(
        ownerUserId: owner,
        expectedGeneration: opGeneration,
        expectedOwnerId: owner,
      );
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
      final pausedCheckpoint =
          pauseResult.checkpoint ?? _syncCoordinator.currentCheckpoint;
      final today = _todayCarrier;
      final pendingPriorDay = _isPriorDayPendingFor(today, pausedCheckpoint)
          ? pausedCheckpoint
          : null;

      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: owner,
          activeDate: today,
          checkpoint: pausedCheckpoint,
          initialized: _snapshot.initialized,
          isLoading: false,
          isBusy: false,
          isEnabled: prefSaved is StepTrackingPreferenceSuccess<void>
              ? false
              : _snapshot.isEnabled,
          isListening: false,
          isForeground: _isForeground,
          isBackgroundTrackingActive: false,
          capabilities: _snapshot.capabilities,
          permissionState: _snapshot.permissionState,
          status: StepTrackingStatus.idle,
          activeSensor: _snapshot.capabilities.preferredSensor,
          errorMessage: storageFailed
              ? 'Tracking stopped, but updated local preferences could not be saved.'
              : pendingPriorDay != null
              ? _pendingRolloverMessage(pendingPriorDay)
              : null,
        ),
      );
    } finally {
      _isDisabling = false;
    }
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
          errorMessage: 'This device does not support automatic step tracking. Manual entry remains available.',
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
        errorMessage: _snapshot.isRolloverBlocked
            ? _snapshot.errorMessage
            : null,
      ),
    );

    if (permission.isAllowed) {
      _bootRestoreRetryOwner = null;
      _bootRestoreRetryAuthGeneration = null;
      if (_snapshot.isEnabled) {
        await _syncBootRestoreStateSafely(
          ownerUserId: owner,
          trackingEnabled: true,
          hasPendingPriorDayBlock: _syncCoordinator.hasUnsynchronizedPriorDay(
            _todayCarrier,
          ),
          lastKnownStepDate: _resolveLastKnownStepDate(),
          expectedGeneration: opGeneration,
        );
        if (_disposed || opGeneration != _ownerGeneration) return;
      }
    } else if (permission == StepPermissionState.denied ||
        permission == StepPermissionState.permanentlyDenied) {
      await _clearBootRestoreSafely(
        ownerUserId: owner,
        expectedGeneration: opGeneration,
        expectedOwnerId: owner,
      );
      if (_disposed || opGeneration != _ownerGeneration) return;
    }

    if (!_isDisabling &&
        _snapshot.isEnabled &&
        _isForeground &&
        permission.isAllowed) {
      await _startListeningIfEligible(expectedGeneration: opGeneration);
      if (_disposed ||
          opGeneration != _ownerGeneration ||
          _isDisabling ||
          !_snapshot.isEnabled) {
        return;
      }
      await _ensureBackgroundServiceReady(expectedGeneration: opGeneration);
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
  Future<void> refreshCapabilities({
    int? expectedForegroundGeneration,
    bool isAppResume = false,
  }) async {
    final owner = _ownerId;
    if (_disposed || owner == null) return;
    final opGeneration = _ownerGeneration;
    final fgGeneration = expectedForegroundGeneration ?? _foregroundGeneration;
    if (_snapshot.initialized && !_isDetached) {
      _ensureConnectivitySubscription(owner: owner, opGeneration: opGeneration);
    }
    if (_connectivitySource != null) {
      final available = await _safeIsUsableNetworkAvailable();
      if (!_isCurrentForegroundTransition(
        opGeneration: opGeneration,
        foregroundGeneration: fgGeneration,
      )) {
        return;
      }
      _isNetworkAvailable = available;
    }

    await _checkDateRollover(owner: owner, opGeneration: opGeneration);
    if (!_isCurrentForegroundTransition(
      opGeneration: opGeneration,
      foregroundGeneration: fgGeneration,
    )) {
      return;
    }

    final today = _todayCarrier;
    final rolloverBlocked = _syncCoordinator.hasUnsynchronizedPriorDay(today);

    final capResult = await _safeGetCapabilitiesWithStatus();
    if (!_isCurrentForegroundTransition(
      opGeneration: opGeneration,
      foregroundGeneration: fgGeneration,
    )) {
      return;
    }
    final capabilities = capResult.capabilities;
    final permission = capabilities.isSupported
        ? await _safeCheckPermission()
        : StepPermissionState.unknown;
    if (!_isCurrentForegroundTransition(
      opGeneration: opGeneration,
      foregroundGeneration: fgGeneration,
    )) {
      return;
    }

    final serviceStillEligible =
        !rolloverBlocked &&
        _snapshot.isEnabled &&
        capabilities.isSupported &&
        permission.isAllowed;
    final stillEligible = serviceStillEligible && _isForeground;
    final retainBackgroundService =
        serviceStillEligible && _backgroundServiceActive;

    if (!serviceStillEligible &&
        (_snapshot.isListening || _backgroundServiceActive)) {
      _resetBackgroundSessionState();
      await _stopSensorAndSubscription();
      if (!_isCurrentForegroundTransition(
            opGeneration: opGeneration,
            foregroundGeneration: fgGeneration,
          ) ||
          _ownerId != owner) {
        return;
      }
      await _stopBackgroundTrackingSafely(
        ownerUserId: owner,
        expectedGeneration: opGeneration,
        expectedOwnerId: owner,
      );
      if (!_isCurrentForegroundTransition(
        opGeneration: opGeneration,
        foregroundGeneration: fgGeneration,
      )) {
        return;
      }
    } else if (!stillEligible &&
        !retainBackgroundService &&
        _snapshot.isListening) {
      await _stopSensorAndSubscription();
      if (!_isCurrentForegroundTransition(
        opGeneration: opGeneration,
        foregroundGeneration: fgGeneration,
      )) {
        return;
      }
    }

    final effectiveListening =
        (stillEligible || retainBackgroundService) && _snapshot.isListening;
    final status = _deriveStatus(
      capabilities: capabilities,
      permission: permission,
      enabled: _snapshot.isEnabled,
      listening: effectiveListening,
    );
    _updateSnapshot(
      _copySnapshot(
        activeDate: today,
        capabilities: capabilities,
        permissionState: permission,
        activeSensor: capabilities.preferredSensor,
        isListening: effectiveListening,
        isBackgroundTrackingActive: retainBackgroundService,
        status: status,
        errorMessage: rolloverBlocked
            ? _snapshot.errorMessage
            : _preservedSpoolFailureErrorMessage(),
      ),
    );

    if (!serviceStillEligible &&
        (!_snapshot.isEnabled ||
            (!capResult.failed && !capabilities.isSupported) ||
            permission == StepPermissionState.denied ||
            permission == StepPermissionState.permanentlyDenied)) {
      await _clearBootRestoreSafely(
        ownerUserId: owner,
        expectedGeneration: opGeneration,
        expectedOwnerId: owner,
      );
      if (!_isCurrentForegroundTransition(
        opGeneration: opGeneration,
        foregroundGeneration: fgGeneration,
      )) {
        return;
      }
    } else if (rolloverBlocked &&
        _snapshot.isEnabled &&
        capabilities.isSupported &&
        permission.isAllowed) {
      await _syncBootRestoreStateSafely(
        ownerUserId: owner,
        trackingEnabled: true,
        hasPendingPriorDayBlock: true,
        lastKnownStepDate: _resolveLastKnownStepDate(),
        expectedGeneration: opGeneration,
      );
      if (!_isCurrentForegroundTransition(
        opGeneration: opGeneration,
        foregroundGeneration: fgGeneration,
      )) {
        return;
      }
    }

    if (stillEligible) {
      _displayProjectionDeferCount++;
      try {
        await _recoverBufferedReadings(
          owner: owner,
          opGeneration: opGeneration,
          expectedForegroundGeneration: fgGeneration,
        );
        if (!_isCurrentForegroundTransition(
          opGeneration: opGeneration,
          foregroundGeneration: fgGeneration,
        )) {
          return;
        }
        if (!_snapshot.isListening &&
            !_isDisabling &&
            _snapshot.isEnabled &&
            !_syncCoordinator.hasUnsynchronizedPriorDay(_todayCarrier)) {
          await _startListeningIfEligible(
            expectedGeneration: opGeneration,
            expectedForegroundGeneration: fgGeneration,
          );
        }
        if (!_isCurrentForegroundTransition(
          opGeneration: opGeneration,
          foregroundGeneration: fgGeneration,
        )) {
          return;
        }
        if (!_isDisabling &&
            _snapshot.isEnabled &&
            _snapshot.permissionState.isAllowed &&
            !_syncCoordinator.hasUnsynchronizedPriorDay(_todayCarrier)) {
          await _ensureBackgroundServiceReady(
            expectedGeneration: opGeneration,
            expectedForegroundGeneration: fgGeneration,
          );
        }
        if (!_isCurrentForegroundTransition(
          opGeneration: opGeneration,
          foregroundGeneration: fgGeneration,
        )) {
          return;
        }
        if (!_isDisabling &&
            _snapshot.isEnabled &&
            _snapshot.capabilities.isSupported &&
            _snapshot.permissionState.isAllowed) {
          await _syncBootRestoreStateSafely(
            ownerUserId: owner,
            trackingEnabled: true,
            hasPendingPriorDayBlock: _syncCoordinator.hasUnsynchronizedPriorDay(
              _todayCarrier,
            ),
            lastKnownStepDate: _resolveLastKnownStepDate(),
            expectedGeneration: opGeneration,
          );
        }

        if (!rolloverBlocked &&
            _isCurrentForegroundTransition(
              opGeneration: opGeneration,
              foregroundGeneration: fgGeneration,
            )) {
          final hasPendingWork =
              _syncCoordinator.hasPendingQueuedBatches ||
              (_syncCoordinator.currentCheckpoint?.pendingSync ?? false);
          if (isAppResume) {
            if (hasPendingWork) {
              await _flushAndApplyReanchor(
                owner: owner,
                opGeneration: opGeneration,
                expectedForegroundGeneration: fgGeneration,
                trigger: _SyncDrainTrigger.appResumed,
              );
            } else {
              _syncCoordinator.recalculateRetrySchedule(forceReschedule: true);
            }
          } else if (_syncCoordinator.hasPendingQueuedBatches) {
            await _flushAndApplyReanchor(
              owner: owner,
              opGeneration: opGeneration,
              expectedForegroundGeneration: fgGeneration,
            );
          }
        }
      } finally {
        _decrementDisplayProjectionDefer();
        if (!_deferDisplayProjectionSeeding &&
            _backgroundServiceActive &&
            _isCurrentForegroundTransition(
              opGeneration: opGeneration,
              foregroundGeneration: fgGeneration,
            ) &&
            _ownerId == owner) {
          _syncBackgroundNotificationIfActive(
            _snapshot,
            forceReseedProjection: isAppResume,
          );
        }
      }
      return;
    }

    if (!rolloverBlocked &&
        _isCurrentForegroundTransition(
          opGeneration: opGeneration,
          foregroundGeneration: fgGeneration,
        )) {
      final hasPendingWork =
          _syncCoordinator.hasPendingQueuedBatches ||
          (_syncCoordinator.currentCheckpoint?.pendingSync ?? false);
      if (isAppResume) {
        if (hasPendingWork) {
          await _flushAndApplyReanchor(
            owner: owner,
            opGeneration: opGeneration,
            expectedForegroundGeneration: fgGeneration,
            trigger: _SyncDrainTrigger.appResumed,
          );
        } else {
          _syncCoordinator.recalculateRetrySchedule(forceReschedule: true);
        }
      } else if (_syncCoordinator.hasPendingQueuedBatches) {
        await _flushAndApplyReanchor(
          owner: owner,
          opGeneration: opGeneration,
          expectedForegroundGeneration: fgGeneration,
        );
      }
    }
  }

  /// Notifies the sync coordinator that the currently attached owner's
  /// authenticated session has been confirmed or refreshed so batches paused on
  /// authentication failure can resume eligible synchronization.
  Future<void> notifyAuthenticatedSessionRestored() async {
    final owner = _ownerId;
    if (_disposed || owner == null || !_snapshot.initialized) return;
    final opGeneration = _ownerGeneration;
    await _flushAndApplyReanchor(
      owner: owner,
      opGeneration: opGeneration,
      trigger: _SyncDrainTrigger.authSessionRestored,
    );
  }

  /// Notifies the sync coordinator that an explicit permission or account
  /// reconciliation occurred so batches blocked by permission or ownership
  /// errors can be re-evaluated once.
  Future<void> notifyPermissionOrAccountReconciled() async {
    final owner = _ownerId;
    if (_disposed || owner == null || !_snapshot.initialized) return;
    final opGeneration = _ownerGeneration;
    await _flushAndApplyReanchor(
      owner: owner,
      opGeneration: opGeneration,
      trigger: _SyncDrainTrigger.permissionReconciled,
    );
  }

  /// Awaits any connectivity-triggered queue drain currently in flight.
  @visibleForTesting
  Future<void> waitForPendingConnectivityDrain() async {
    await Future<void>.microtask(() {});
    Future<void>? pending;
    do {
      pending = _inFlightConnectivityDrain;
      if (pending != null) {
        await pending;
      }
    } while (pending != null &&
        !identical(pending, _inFlightConnectivityDrain));
  }

  /// Called ONLY after [DailyStepsRepository] successfully saves or updates a
  /// manual step record. Re-anchors today's automatic baseline or reconciles a
  /// queued historical batch without overwriting or double-counting the manual
  /// value.
  Future<void> notifyManualSaveSucceeded(DailyStepRecord record) async {
    final owner = _ownerId;
    if (_disposed || owner == null) return;
    if (record.ownerUserId.toLowerCase() != owner) return;

    final today = _todayCarrier;
    final existing = _syncCoordinator.currentCheckpoint;
    final isPendingPriorDay =
        _isPriorDayPendingFor(today, existing) &&
        existing!.calendarDate == record.calendarDate;
    final isQueuedHistoricalDay =
        record.calendarDate != today &&
        !isPendingPriorDay &&
        _syncCoordinator.hasPendingBatchForDate(record.calendarDate);
    if (record.calendarDate != today &&
        !isPendingPriorDay &&
        !isQueuedHistoricalDay) {
      return;
    }

    final opGeneration = _ownerGeneration;
    final result = await _syncCoordinator.reanchorFromManualMutation(
      StepManualSavedMutation(record),
    );
    if (_disposed || opGeneration != _ownerGeneration) return;

    if (isQueuedHistoricalDay) {
      if (result.outcome == StepSyncOutcome.localSaveFailed) {
        _updateSnapshot(
          _copySnapshot(
            errorMessage: 'Manual count saved, but the queued step batch could not be updated locally.',
          ),
        );
        return;
      }
      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: owner,
          activeDate: _snapshot.activeDate ?? today,
          checkpoint: _syncCoordinator.currentCheckpoint,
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
      return;
    }

    final checkpoint = result.checkpoint;
    if (isPendingPriorDay) {
      if (result.outcome == StepSyncOutcome.localSaveFailed) {
        _updateSnapshot(
          _copySnapshot(
            errorMessage: 'Manual count saved, but the pending prior-day checkpoint could not be updated locally.',
          ),
        );
        return;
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
          errorMessage: null,
        ),
      );
      if (_snapshot.isEnabled &&
          _snapshot.capabilities.isSupported &&
          _snapshot.permissionState.isAllowed) {
        await _syncBootRestoreStateSafely(
          ownerUserId: owner,
          trackingEnabled: true,
          hasPendingPriorDayBlock: false,
          lastKnownStepDate: formatStepsDate(today),
          expectedGeneration: opGeneration,
        );
      }
      return;
    }

    if (checkpoint != null) {
      _accumulator.restoreState(checkpoint.toAccumulatorState());
      _lastSeededDisplayProjection = null;
      if (record.calendarDate == today) {
        final existingActivity = _activityCacheByDate[today];
        if (existingActivity != null &&
            existingActivity.ownerUserId.toLowerCase() == owner.toLowerCase()) {
          final marked = DailyStepActivityEstimator.markPartial(
            existingActivity,
            updatedAt: _clock(),
          );
          if (marked != existingActivity) {
            _activityCacheByDate[today] = marked;
            _currentActivity = marked;
            _persistActivityBestEffort(marked);
          }
        }
      }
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
  /// record. Resets today's active automatic baseline or removes a queued
  /// historical batch so stale steps are never resurrected.
  Future<void> notifyManualDeleteSucceeded({
    required String ownerUserId,
    required DateTime calendarDate,
  }) async {
    final owner = _ownerId;
    if (_disposed || owner == null) return;
    if (ownerUserId.trim().toLowerCase() != owner) return;

    final today = _todayCarrier;
    final normalizedDate = stepsCalendarDate(calendarDate);
    final existing = _syncCoordinator.currentCheckpoint;
    final isPendingPriorDay =
        _isPriorDayPendingFor(today, existing) &&
        existing!.calendarDate == normalizedDate;
    final isQueuedHistoricalDay =
        normalizedDate != today &&
        !isPendingPriorDay &&
        _syncCoordinator.hasPendingBatchForDate(normalizedDate);
    if (normalizedDate != today &&
        !isPendingPriorDay &&
        !isQueuedHistoricalDay) {
      return;
    }

    final opGeneration = _ownerGeneration;
    final result = await _syncCoordinator.reanchorFromManualMutation(
      StepManualDeletedMutation(
        ownerUserId: owner,
        calendarDate: normalizedDate,
      ),
    );
    if (_disposed || opGeneration != _ownerGeneration) return;

    if (isQueuedHistoricalDay) {
      if (result.outcome == StepSyncOutcome.localSaveFailed) {
        _updateSnapshot(
          _copySnapshot(
            errorMessage: 'Record deleted, but the queued step batch could not be cleared locally.',
          ),
        );
        return;
      }
      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: owner,
          activeDate: _snapshot.activeDate ?? today,
          checkpoint: _syncCoordinator.currentCheckpoint,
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
      return;
    }

    final checkpoint = result.checkpoint;
    if (isPendingPriorDay) {
      if (result.outcome == StepSyncOutcome.localSaveFailed) {
        _updateSnapshot(
          _copySnapshot(
            errorMessage: 'Record deleted, but the pending prior-day checkpoint could not be cleared locally.',
          ),
        );
        return;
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
          errorMessage: null,
        ),
      );
      if (_snapshot.isEnabled &&
          _snapshot.capabilities.isSupported &&
          _snapshot.permissionState.isAllowed) {
        await _syncBootRestoreStateSafely(
          ownerUserId: owner,
          trackingEnabled: true,
          hasPendingPriorDayBlock: false,
          lastKnownStepDate: formatStepsDate(today),
          expectedGeneration: opGeneration,
        );
      }
      return;
    }

    if (checkpoint != null) {
      _accumulator.restoreState(checkpoint.toAccumulatorState());
      _lastSeededDisplayProjection = null;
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
    int? expectedForegroundGeneration,
  }) async {
    if (_disposed ||
        expectedGeneration != _ownerGeneration ||
        (expectedForegroundGeneration != null &&
            expectedForegroundGeneration != _foregroundGeneration) ||
        _ownerId == null ||
        _isDisabling ||
        !_snapshot.isEnabled ||
        !_isForeground ||
        !_snapshot.capabilities.isSupported ||
        !_snapshot.permissionState.isAllowed ||
        _snapshot.isListening ||
        _isStartingListening ||
        _syncCoordinator.hasUnsynchronizedPriorDay(_todayCarrier)) {
      return;
    }

    final owner = _ownerId!;
    _isStartingListening = true;
    try {
      final startResult = await _sensorSource.startListening();
      final ownerOrDisposedAfterStart =
          _disposed ||
          expectedGeneration != _ownerGeneration ||
          _isDisabling ||
          !_snapshot.isEnabled;
      final foregroundInvalidAfterStart =
          !_isForeground ||
          (expectedForegroundGeneration != null &&
              expectedForegroundGeneration != _foregroundGeneration);
      if (ownerOrDisposedAfterStart || foregroundInvalidAfterStart) {
        if (ownerOrDisposedAfterStart ||
            !_isForeground ||
            !_snapshot.isListening) {
          await _safeStopListening();
        }
        return;
      }

      if (!startResult.started) {
        final nextPermission =
            startResult.permissionState == StepPermissionState.unknown
            ? _snapshot.permissionState
            : startResult.permissionState;
        final permissionRevoked =
            nextPermission == StepPermissionState.denied ||
            nextPermission == StepPermissionState.permanentlyDenied;
        if (permissionRevoked) {
          _resetBackgroundSessionState();
          await _stopBackgroundTrackingSafely(
            ownerUserId: owner,
            expectedGeneration: expectedGeneration,
            expectedOwnerId: owner,
          );
          if (!_isOwnerCleanupCurrent(
            opGeneration: expectedGeneration,
            owner: owner,
          )) {
            return;
          }
          await _clearBootRestoreSafely(
            ownerUserId: owner,
            expectedGeneration: expectedGeneration,
            expectedOwnerId: owner,
          );
          if (_disposed || expectedGeneration != _ownerGeneration) return;
        }
        _updateSnapshot(
          _copySnapshot(
            isListening: false,
            isBackgroundTrackingActive: permissionRevoked
                ? false
                : _snapshot.isBackgroundTrackingActive,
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
      final ownerOrDisposedAfterCancel =
          _disposed ||
          expectedGeneration != _ownerGeneration ||
          _isDisabling ||
          !_snapshot.isEnabled;
      final foregroundInvalidAfterCancel =
          !_isForeground ||
          (expectedForegroundGeneration != null &&
              expectedForegroundGeneration != _foregroundGeneration);
      if (ownerOrDisposedAfterCancel || foregroundInvalidAfterCancel) {
        if (ownerOrDisposedAfterCancel ||
            !_isForeground ||
            !_snapshot.isListening) {
          await _safeStopListening();
        }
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
          errorMessage: _preservedSpoolFailureErrorMessage(),
        ),
      );
    } on Object {
      if (_disposed ||
          expectedGeneration != _ownerGeneration ||
          (expectedForegroundGeneration != null &&
              expectedForegroundGeneration != _foregroundGeneration)) {
        return;
      }
      _updateSnapshot(
        _copySnapshot(
          isListening: false,
          status: StepTrackingStatus.error,
          errorMessage: 'Step sensor is temporarily unavailable. Manual entry remains available.',
        ),
      );
    } finally {
      _isStartingListening = false;
    }
  }

  /// Waits for already-emitted sensor stream events to enter the serialized
  /// reading queue, then awaits completion of all queued reading, checkpoint,
  /// and triggered sync work.
  ///
  /// Inside `testWidgets` (`FakeAsync`), drive this future with
  /// `pumpUntilComplete` / `tester.pump()` rather than awaiting it directly.
  @visibleForTesting
  Future<void> waitForPendingReadings() async {
    await Future<void>.microtask(() {});
    Future<void> pending;
    do {
      pending = _eventQueue;
      await pending;
    } while (!identical(pending, _eventQueue));
  }

  void _enqueueReading(StepSensorReading reading, int expectedGeneration) {
    _eventQueue = _eventQueue
        .then((_) => _processReading(reading, expectedGeneration))
        .catchError((Object error, StackTrace stackTrace) {
          if (kDebugMode) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stackTrace,
                library: 'fittrack.steps',
                context: ErrorDescription(
                  'while processing an automatic step sensor reading',
                ),
              ),
            );
          }
        });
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
        !(_isForeground || _isInactiveTransient || _backgroundServiceActive)) {
      return;
    }

    final readingDate = stepsCalendarDate(reading.timestamp.toLocal());
    final previousCheckpoint = _syncCoordinator.currentCheckpoint;

    // Move yesterday's unsynchronized checkpoint into the durable queue (when
    // configured) before starting today; only block rollover if durable
    // queueing is unavailable or fails and flush cannot finish.
    if (_isPriorDayPendingFor(readingDate, previousCheckpoint)) {
      final resolved = await _resolvePriorDayRollover(
        owner: owner,
        targetDate: readingDate,
        opGeneration: expectedGeneration,
      );
      if (_disposed || expectedGeneration != _ownerGeneration) return;
      if (!resolved) {
        final preserved =
            _syncCoordinator.currentCheckpoint ?? previousCheckpoint!;
        _accumulator.restoreState(preserved.toAccumulatorState());
        _resetBackgroundSessionState();
        await _stopSensorAndSubscription();
        if (!_isOwnerCleanupCurrent(
          opGeneration: expectedGeneration,
          owner: owner,
        )) {
          return;
        }
        await _stopBackgroundTrackingSafely(
          ownerUserId: owner,
          expectedGeneration: expectedGeneration,
          expectedOwnerId: owner,
        );
        if (_disposed || expectedGeneration != _ownerGeneration) return;
        _updateSnapshot(
          _snapshotFromCheckpoint(
            ownerUserId: owner,
            activeDate: readingDate,
            checkpoint: preserved,
            initialized: true,
            isLoading: false,
            isBusy: _snapshot.isBusy,
            isEnabled: _snapshot.isEnabled,
            isListening: false,
            isForeground: _isForeground,
            isBackgroundTrackingActive: false,
            capabilities: _snapshot.capabilities,
            permissionState: _snapshot.permissionState,
            status: _deriveStatus(
              capabilities: _snapshot.capabilities,
              permission: _snapshot.permissionState,
              enabled: _snapshot.isEnabled,
              listening: false,
            ),
            activeSensor: _snapshot.activeSensor,
            errorMessage: _pendingRolloverMessage(preserved),
          ),
        );
        if (_snapshot.isEnabled &&
            _snapshot.capabilities.isSupported &&
            _snapshot.permissionState.isAllowed) {
          await _syncBootRestoreStateSafely(
            ownerUserId: owner,
            trackingEnabled: true,
            hasPendingPriorDayBlock: true,
            lastKnownStepDate: formatStepsDate(readingDate),
            expectedGeneration: expectedGeneration,
          );
        }
        return;
      }
      // Yesterday flushed cleanly: reset before processing today's reading so
      // cumulative counters anchor at 0 with no spurious 0-step remote write.
      _accumulator.reset();
    }

    final previousAccumulatorState = _accumulator.state;
    final accumulation = _accumulator.processReading(reading);
    final nextState = accumulation.state;

    if (nextState == null ||
        accumulation.outcome == StepAccumulationOutcome.ignoredInvalidReading ||
        accumulation.outcome == StepAccumulationOutcome.ignoredBackwardsClock) {
      return;
    }

    final priorCurrentActivity = _currentActivity;
    final previousActivityForDate = _recordAcceptedActivityDelta(
      owner: owner,
      accumulation: accumulation,
      reading: reading,
      previousAccumulatorState: previousAccumulatorState,
    );
    final updatedActivityForDate = accumulation.addedSteps > 0
        ? _activityCacheByDate[readingDate]
        : null;

    final syncResult = await _syncCoordinator.recordAutomaticUpdate(
      ownerUserId: owner,
      accumulatorState: nextState,
    );
    if (_disposed || expectedGeneration != _ownerGeneration) return;
    if (syncResult.outcome == StepSyncOutcome.localSaveFailed) {
      _accumulator.restoreState(previousAccumulatorState);
      if (accumulation.addedSteps > 0) {
        _restoreActivityForDate(
          date: readingDate,
          previousActivity: previousActivityForDate,
          priorCurrentActivity: priorCurrentActivity,
        );
      }
    } else if (updatedActivityForDate != null) {
      _persistActivityBestEffort(updatedActivityForDate);
    }

    if (syncResult.outcome == StepSyncOutcome.pendingPriorDaySync) {
      final preserved =
          syncResult.checkpoint ?? _syncCoordinator.currentCheckpoint;
      if (preserved != null) {
        _accumulator.restoreState(preserved.toAccumulatorState());
      }
      _resetBackgroundSessionState();
      await _stopSensorAndSubscription();
      if (!_isOwnerCleanupCurrent(
        opGeneration: expectedGeneration,
        owner: owner,
      )) {
        return;
      }
      await _stopBackgroundTrackingSafely(
        ownerUserId: owner,
        expectedGeneration: expectedGeneration,
        expectedOwnerId: owner,
      );
      if (_disposed || expectedGeneration != _ownerGeneration) return;
      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: owner,
          activeDate: readingDate,
          checkpoint: preserved,
          initialized: true,
          isLoading: false,
          isBusy: _snapshot.isBusy,
          isEnabled: _snapshot.isEnabled,
          isListening: false,
          isForeground: _isForeground,
          isBackgroundTrackingActive: false,
          capabilities: _snapshot.capabilities,
          permissionState: _snapshot.permissionState,
          status: _deriveStatus(
            capabilities: _snapshot.capabilities,
            permission: _snapshot.permissionState,
            enabled: _snapshot.isEnabled,
            listening: false,
          ),
          activeSensor: _snapshot.activeSensor,
          errorMessage: preserved != null ? _pendingRolloverMessage(preserved) : 'Automatic tracking is paused until previous steps finish syncing.',
        ),
      );
      if (_snapshot.isEnabled &&
          _snapshot.capabilities.isSupported &&
          _snapshot.permissionState.isAllowed) {
        await _syncBootRestoreStateSafely(
          ownerUserId: owner,
          trackingEnabled: true,
          hasPendingPriorDayBlock: true,
          lastKnownStepDate: formatStepsDate(readingDate),
          expectedGeneration: expectedGeneration,
        );
      }
      return;
    }

    if (syncResult.requiresAccumulatorReanchor &&
        syncResult.checkpoint != null) {
      _accumulator.restoreState(syncResult.checkpoint!.toAccumulatorState());
    }

    final activeCheckpoint =
        syncResult.checkpoint ?? _syncCoordinator.currentCheckpoint;
    if (activeCheckpoint == null) {
      if (syncResult.outcome == StepSyncOutcome.localSaveFailed) {
        _updateSnapshot(
          _copySnapshot(errorMessage: 'Could not save step progress locally.'),
        );
      }
      return;
    }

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
    final owner = _ownerId;
    if (_disposed || expectedGeneration != _ownerGeneration) return;
    if (_backgroundServiceActive && owner != null) {
      final nativeState = await _safeGetBackgroundTrackingState();
      if (_disposed || expectedGeneration != _ownerGeneration) return;
      if (_isNativeBackgroundActiveForOwner(nativeState, owner)) {
        await _cancelSensorSubscription();
        if (_disposed || expectedGeneration != _ownerGeneration) return;
        _updateSnapshot(
          _copySnapshot(
            isListening: nativeState.isListening,
            isBackgroundTrackingActive: true,
            status: StepTrackingStatus.error,
            errorMessage: 'Live step display was interrupted while background tracking stays active. Reopen FitTrack or log steps manually.',
          ),
        );
        return;
      }
      _backgroundServiceActive = false;
    }

    await _stopSensorAndSubscription();
    if (_disposed || expectedGeneration != _ownerGeneration) return;
    _updateSnapshot(
      _copySnapshot(
        isListening: false,
        isBackgroundTrackingActive: false,
        status: StepTrackingStatus.error,
        errorMessage: 'Step sensor stream was interrupted. Retry or continue logging steps manually.',
      ),
    );
  }

  bool _isPriorDayPendingFor(
    DateTime targetDate,
    DailyStepCheckpoint? checkpoint,
  ) =>
      checkpoint != null &&
      checkpoint.calendarDate.isBefore(targetDate) &&
      checkpoint.pendingSync;

  String _pendingRolloverMessage(DailyStepCheckpoint pending) =>
      'Automatic tracking is paused until ${pending.accumulatedSteps} '
      'unsynchronized steps from ${formatStepsDate(pending.calendarDate)} '
      'finish syncing. Retry to resume today’s tracking.';

  /// Resolves an unsynchronized prior-day active checkpoint before advancing
  /// tracking to [targetDate].
  ///
  /// When a durable pending-sync queue is configured, persists the prior day
  /// into the durable queue first so new-day tracking continues offline without
  /// halting, then attempts a best-effort flush. Falls back to blocking
  /// prior-day flush only when no durable queue exists or when queue
  /// persistence/finalization fails.
  Future<bool> _resolvePriorDayRollover({
    required String owner,
    required DateTime targetDate,
    required int opGeneration,
    bool allowRemoteFlush = true,
  }) async {
    final current = _syncCoordinator.currentCheckpoint;
    if (!_isPriorDayPendingFor(targetDate, current)) return true;

    if (_syncCoordinator.hasDurableQueue) {
      final rolled = await _syncCoordinator.rolloverPriorDayToQueue(
        ownerUserId: owner,
        targetDate: targetDate,
      );
      if (_disposed || opGeneration != _ownerGeneration) return false;
      final queuedSafely =
          rolled.outcome != StepSyncOutcome.pendingPriorDaySync &&
          rolled.outcome != StepSyncOutcome.localSaveFailed &&
          rolled.outcome != StepSyncOutcome.rejectedOwnerMismatch &&
          !_isPriorDayPendingFor(
            targetDate,
            _syncCoordinator.currentCheckpoint,
          );
      if (queuedSafely) {
        if (allowRemoteFlush) {
          await _syncCoordinator.flush(ownerUserId: owner);
          if (_disposed || opGeneration != _ownerGeneration) return false;
        }
        return !_isPriorDayPendingFor(
          targetDate,
          _syncCoordinator.currentCheckpoint,
        );
      }
    }

    if (!allowRemoteFlush) {
      return false;
    }

    return _attemptPriorDayFlush(
      owner: owner,
      targetDate: targetDate,
      opGeneration: opGeneration,
    );
  }

  Future<bool> _attemptPriorDayFlush({
    required String owner,
    required DateTime targetDate,
    required int opGeneration,
  }) async {
    final current = _syncCoordinator.currentCheckpoint;
    if (!_isPriorDayPendingFor(targetDate, current)) return true;

    await _syncCoordinator.flush(ownerUserId: owner);
    if (_disposed || opGeneration != _ownerGeneration) return false;

    return !_isPriorDayPendingFor(
      targetDate,
      _syncCoordinator.currentCheckpoint,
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
        final resolved = await _resolvePriorDayRollover(
          owner: owner,
          targetDate: today,
          opGeneration: opGeneration,
        );
        if (_disposed || opGeneration != _ownerGeneration) return;
        if (!resolved) {
          final preserved = _syncCoordinator.currentCheckpoint ?? current;
          _accumulator.restoreState(preserved.toAccumulatorState());
          if (_snapshot.isListening || _backgroundServiceActive) {
            _resetBackgroundSessionState();
            await _stopSensorAndSubscription();
            if (!_isOwnerCleanupCurrent(
              opGeneration: opGeneration,
              owner: owner,
            )) {
              return;
            }
            await _stopBackgroundTrackingSafely(
              ownerUserId: owner,
              expectedGeneration: opGeneration,
              expectedOwnerId: owner,
            );
            if (_disposed || opGeneration != _ownerGeneration) return;
          }
          _updateSnapshot(
            _snapshotFromCheckpoint(
              ownerUserId: owner,
              activeDate: today,
              checkpoint: preserved,
              initialized: _snapshot.initialized,
              isLoading: false,
              isBusy: _snapshot.isBusy,
              isEnabled: _snapshot.isEnabled,
              isListening: false,
              isForeground: _isForeground,
              isBackgroundTrackingActive: false,
              capabilities: _snapshot.capabilities,
              permissionState: _snapshot.permissionState,
              status: _deriveStatus(
                capabilities: _snapshot.capabilities,
                permission: _snapshot.permissionState,
                enabled: _snapshot.isEnabled,
                listening: false,
              ),
              activeSensor: _snapshot.activeSensor,
              errorMessage: _pendingRolloverMessage(preserved),
            ),
          );
          if (_snapshot.isEnabled &&
              _snapshot.capabilities.isSupported &&
              _snapshot.permissionState.isAllowed) {
            await _syncBootRestoreStateSafely(
              ownerUserId: owner,
              trackingEnabled: true,
              hasPendingPriorDayBlock: true,
              lastKnownStepDate: formatStepsDate(today),
              expectedGeneration: opGeneration,
            );
          }
          return;
        }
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
          errorMessage: _snapshot.isRolloverBlocked
              ? null
              : _snapshot.errorMessage,
        ),
      );
    } else if (_snapshot.activeDate != null &&
        _snapshot.activeDate!.isBefore(today)) {
      _accumulator.reset();
      _updateSnapshot(
        _copySnapshot(
          activeDate: today,
          clearTodaySteps: true,
          errorMessage: _snapshot.isRolloverBlocked
              ? null
              : _snapshot.errorMessage,
        ),
      );
    }
  }

  Future<void> _flushAndApplyReanchor({
    required String owner,
    required int opGeneration,
    int? expectedForegroundGeneration,
    _SyncDrainTrigger trigger = _SyncDrainTrigger.flush,
  }) async {
    final StepSyncResult result = switch (trigger) {
      _SyncDrainTrigger.flush => await _syncCoordinator.flush(
        ownerUserId: owner,
      ),
      _SyncDrainTrigger.appResumed => await _syncCoordinator.onAppResumed(
        ownerUserId: owner,
      ),
      _SyncDrainTrigger.connectivityRestored =>
        await _syncCoordinator.onConnectivityRestored(ownerUserId: owner),
      _SyncDrainTrigger.authSessionRestored =>
        await _syncCoordinator.notifyAuthenticatedSessionRestored(
          ownerUserId: owner,
        ),
      _SyncDrainTrigger.permissionReconciled =>
        await _syncCoordinator.notifyPermissionOrAccountReconciled(
          ownerUserId: owner,
        ),
    };
    if (_disposed || opGeneration != _ownerGeneration) return;
    if (result.requiresAccumulatorReanchor && result.checkpoint != null) {
      _accumulator.restoreState(result.checkpoint!.toAccumulatorState());
    }
    if (expectedForegroundGeneration != null &&
        expectedForegroundGeneration != _foregroundGeneration) {
      return;
    }
    final activeCheckpoint =
        result.checkpoint ?? _syncCoordinator.currentCheckpoint;
    final today = _todayCarrier;
    if (activeCheckpoint != null && activeCheckpoint.calendarDate == today) {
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
    } else if (_snapshot.isRolloverBlocked &&
        !_isPriorDayPendingFor(today, activeCheckpoint)) {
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
          errorMessage: _preservedSpoolFailureErrorMessage(),
        ),
      );
      if (_snapshot.isEnabled &&
          _snapshot.capabilities.isSupported &&
          _snapshot.permissionState.isAllowed) {
        await _syncBootRestoreStateSafely(
          ownerUserId: owner,
          trackingEnabled: true,
          hasPendingPriorDayBlock: false,
          lastKnownStepDate: formatStepsDate(today),
          expectedGeneration: opGeneration,
        );
      }
    } else if (!_snapshot.isRolloverBlocked &&
        activeCheckpoint == null &&
        (_snapshot.hasPendingSync != _syncCoordinator.hasPendingQueuedBatches ||
            _snapshot.syncBlockedState != _syncCoordinator.blockedState ||
            _snapshot.nextSyncRetryAt !=
                _syncCoordinator.nextScheduledRetryAt)) {
      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: owner,
          activeDate: _snapshot.activeDate ?? today,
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
    }
  }

  void _ensureConnectivitySubscription({
    required String owner,
    required int opGeneration,
  }) {
    final source = _connectivitySource;
    if (source == null ||
        _disposed ||
        _isDetached ||
        opGeneration != _ownerGeneration ||
        _ownerId != owner ||
        _connectivitySubscription != null) {
      return;
    }
    try {
      _connectivitySubscription = source.onConnectivityRestored.listen(
        (_) => _handleConnectivityRestored(
          owner: owner,
          opGeneration: opGeneration,
        ),
        onError: (Object _, StackTrace _) {
          // Connectivity monitoring is best-effort and must never interrupt
          // local step tracking or persistence.
        },
        cancelOnError: false,
      );
    } on Object {
      // Best-effort connectivity subscription; local tracking continues.
    }
  }

  Future<void> _cancelConnectivitySubscription() async {
    final active = _connectivitySubscription;
    _connectivitySubscription = null;
    if (active != null) {
      try {
        await active.cancel();
      } on Object {
        // Best-effort cancellation.
      }
    }
  }

  void _handleConnectivityRestored({
    required String owner,
    required int opGeneration,
  }) {
    if (_disposed ||
        opGeneration != _ownerGeneration ||
        _ownerId != owner ||
        !_snapshot.initialized) {
      return;
    }
    if (_isNetworkAvailable != true) {
      _isNetworkAvailable = true;
      _refreshSnapshotFromCurrentState(owner: owner);
    }
    if (_inFlightConnectivityDrain != null) {
      // Coalesce concurrent connectivity-restored signals into at most one
      // safe follow-up pass after the active serialized drain completes.
      _pendingConnectivityFollowUp = true;
      return;
    }
    final drainFuture = _runConnectivityRestoredDrain(
      owner: owner,
      opGeneration: opGeneration,
    );
    _inFlightConnectivityDrain = drainFuture;
    unawaited(
      drainFuture.whenComplete(() {
        if (identical(_inFlightConnectivityDrain, drainFuture)) {
          _inFlightConnectivityDrain = null;
        }
      }),
    );
  }

  Future<void> _runConnectivityRestoredDrain({
    required String owner,
    required int opGeneration,
  }) async {
    var ranFollowUp = false;
    while (true) {
      _pendingConnectivityFollowUp = false;
      if (_disposed ||
          opGeneration != _ownerGeneration ||
          _ownerId != owner ||
          !_snapshot.initialized) {
        return;
      }
      final hasPendingWork =
          _syncCoordinator.hasPendingQueuedBatches ||
          (_syncCoordinator.currentCheckpoint?.pendingSync ?? false);
      if (!hasPendingWork) {
        return;
      }
      try {
        await _flushAndApplyReanchor(
          owner: owner,
          opGeneration: opGeneration,
          trigger: _SyncDrainTrigger.connectivityRestored,
        );
      } on Object {
        // Connectivity-triggered sync is best-effort; pending batches remain
        // durably preserved in the queue.
      }
      if (ranFollowUp ||
          !_pendingConnectivityFollowUp ||
          _disposed ||
          opGeneration != _ownerGeneration ||
          _ownerId != owner ||
          !_snapshot.initialized) {
        _pendingConnectivityFollowUp = false;
        return;
      }
      ranFollowUp = true;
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

  Future<({StepSensorCapabilities capabilities, bool failed})>
  _safeGetCapabilitiesWithStatus() async {
    try {
      return (
        capabilities: await _sensorSource.getCapabilities(),
        failed: false,
      );
    } on Object {
      return (
        capabilities: const StepSensorCapabilities.unsupported(),
        failed: true,
      );
    }
  }

  Future<StepSensorCapabilities> _safeGetCapabilities() async =>
      (await _safeGetCapabilitiesWithStatus()).capabilities;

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

  Future<void> _ensureBackgroundServiceReady({
    required int expectedGeneration,
    int? expectedForegroundGeneration,
  }) async {
    final owner = _ownerId;
    if (_disposed ||
        expectedGeneration != _ownerGeneration ||
        (expectedForegroundGeneration != null &&
            expectedForegroundGeneration != _foregroundGeneration) ||
        owner == null ||
        _isDisabling ||
        !_isForeground ||
        !_snapshot.isEnabled ||
        !_snapshot.capabilities.isSupported ||
        !_snapshot.permissionState.isAllowed ||
        _syncCoordinator.hasUnsynchronizedPriorDay(_todayCarrier)) {
      return;
    }

    final existing = _inFlightBackgroundStart;
    if (_isStartingBackgroundService && existing != null) {
      await existing;
      return;
    }

    final startGeneration = ++_backgroundStartGeneration;
    final future = _runEnsureBackgroundServiceReady(
      owner: owner,
      expectedGeneration: expectedGeneration,
      startGeneration: startGeneration,
    );
    _isStartingBackgroundService = true;
    _inFlightBackgroundStart = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightBackgroundStart, future)) {
        _inFlightBackgroundStart = null;
        _isStartingBackgroundService = false;
      }
    }
  }

  Future<void> _runEnsureBackgroundServiceReady({
    required String owner,
    required int expectedGeneration,
    required int startGeneration,
  }) async {
    final payload = _buildBackgroundNotificationPayload(_snapshot);
    final sensorSource = _sensorSource;
    final dispatchedStructuredSnapshot =
        sensorSource is StructuredBackgroundStartStepSensorSource;
    final result = dispatchedStructuredSnapshot
        ? await sensorSource.startBackgroundTrackingWithSnapshot(
            ownerUserId: owner,
            trackingEnabled: true,
            notificationTitle: payload.title,
            notificationBody: payload.body,
            displaySnapshot: payload.displaySnapshot?.toChannelMap(),
          )
        : await sensorSource.startBackgroundTracking(
            ownerUserId: owner,
            trackingEnabled: true,
            notificationTitle: payload.title,
            notificationBody: payload.body,
          );
    if (_disposed ||
        expectedGeneration != _ownerGeneration ||
        startGeneration != _backgroundStartGeneration ||
        _ownerId != owner ||
        _isDisabling ||
        !_snapshot.isEnabled) {
      final shouldStopStaleStart =
          result.started &&
          (_disposed ||
              _ownerId != owner ||
              _isDisabling ||
              !_snapshot.isEnabled);
      if (shouldStopStaleStart) {
        unawaited(_stopBackgroundTrackingSafely(ownerUserId: owner));
      }
      return;
    }

    if (!result.started || !result.status.isActive) {
      _backgroundServiceActive = false;
      if (result.status == BackgroundTrackingStartStatus.unsupported) {
        // Non-Android platforms and unsupported test fakes stay foreground-only.
        if (_snapshot.isBackgroundTrackingActive) {
          _updateSnapshot(_copySnapshot(isBackgroundTrackingActive: false));
        }
        return;
      }
      await _applyBackgroundStartFailure(
        owner: owner,
        expectedGeneration: expectedGeneration,
        startGeneration: startGeneration,
        status: result.status,
        permissionState: result.permissionState,
        message: _backgroundStartErrorMessage(result.status),
      );
      return;
    }

    // Immediate authoritative confirmation (e.g. already_running with isReady == true).
    if (result.isReady &&
        result.sensorOwnership == StepSensorOwnership.backgroundService) {
      await _applyBackgroundServiceConfirmedReady(
        owner: owner,
        expectedGeneration: expectedGeneration,
        startGeneration: startGeneration,
        activeSensor: result.activeSensor,
        payload: payload,
        dispatchedDisplaySnapshot: dispatchedStructuredSnapshot,
        nativeIsListening: true,
        sessionEpoch: result.sessionEpoch,
      );
      return;
    }

    // Fresh startForegroundService() dispatch is asynchronous on Android; wait
    // with bounded polling for authoritative native readiness instead of
    // assuming readiness on dispatch.
    final readiness = await _awaitBackgroundServiceReadiness(
      owner: owner,
      expectedGeneration: expectedGeneration,
      startGeneration: startGeneration,
    );
    if (_disposed ||
        expectedGeneration != _ownerGeneration ||
        startGeneration != _backgroundStartGeneration ||
        _ownerId != owner ||
        _isDisabling ||
        !_snapshot.isEnabled) {
      final shouldStopStaleReady =
          readiness.isReady &&
          (_disposed ||
              _ownerId != owner ||
              _isDisabling ||
              !_snapshot.isEnabled);
      if (shouldStopStaleReady) {
        unawaited(_stopBackgroundTrackingSafely(ownerUserId: owner));
      }
      return;
    }

    if (readiness.isReady && readiness.state != null) {
      await _applyBackgroundServiceConfirmedReady(
        owner: owner,
        expectedGeneration: expectedGeneration,
        startGeneration: startGeneration,
        activeSensor: readiness.state!.activeSensor,
        payload: payload,
        dispatchedDisplaySnapshot: dispatchedStructuredSnapshot,
        nativeIsListening: readiness.state!.isListening,
        sessionEpoch: readiness.state!.sessionEpoch,
      );
      return;
    }

    if (readiness.cancelled) {
      return;
    }

    _backgroundServiceActive = false;
    final failureState = readiness.state;
    final failureStatus = readiness.timedOut
        ? BackgroundTrackingStartStatus.error
        : BackgroundTrackingStartStatus.fromId(
            failureState?.lastStartFailureStatus ?? 'error',
          );
    final errorMessage = readiness.timedOut
        ? 'Background step tracking did not finish starting. Foreground tracking and manual entry remain available.'
        : _backgroundStartErrorMessage(failureStatus);

    if (failureStatus == BackgroundTrackingStartStatus.permissionDenied ||
        failureStatus ==
            BackgroundTrackingStartStatus.permissionPermanentlyDenied) {
      await _applyBackgroundStartFailure(
        owner: owner,
        expectedGeneration: expectedGeneration,
        startGeneration: startGeneration,
        status: failureStatus,
        permissionState:
            failureStatus ==
                BackgroundTrackingStartStatus.permissionPermanentlyDenied
            ? StepPermissionState.permanentlyDenied
            : StepPermissionState.denied,
        message: errorMessage,
      );
      return;
    }

    // Keep foreground listening alive while attached; if the user already moved
    // away without a ready background service, stop the foreground-only listener.
    if (!_isForeground) {
      await _stopSensorAndSubscription();
      if (_disposed ||
          expectedGeneration != _ownerGeneration ||
          startGeneration != _backgroundStartGeneration) {
        return;
      }
      _updateSnapshot(
        _copySnapshot(
          isBackgroundTrackingActive: false,
          isListening: false,
          status: _deriveStatus(
            capabilities: _snapshot.capabilities,
            permission: _snapshot.permissionState,
            enabled: _snapshot.isEnabled,
            listening: false,
          ),
          errorMessage: errorMessage,
        ),
      );
      return;
    }

    _updateSnapshot(
      _copySnapshot(
        isBackgroundTrackingActive: false,
        errorMessage: errorMessage,
      ),
    );
  }

  Future<void> _applyBackgroundServiceConfirmedReady({
    required String owner,
    required int expectedGeneration,
    required int startGeneration,
    required StepSensorKind activeSensor,
    required StepNotificationPayload payload,
    bool dispatchedDisplaySnapshot = false,
    required bool nativeIsListening,
    int? sessionEpoch,
    bool forceNotificationRefresh = false,
  }) async {
    if (_disposed ||
        expectedGeneration != _ownerGeneration ||
        startGeneration != _backgroundStartGeneration ||
        _ownerId != owner ||
        _isDisabling ||
        !_snapshot.isEnabled) {
      return;
    }
    _backgroundServiceActive = true;
    _bootRestoreRetryOwner = null;
    _bootRestoreRetryAuthGeneration = null;
    if (sessionEpoch != null && sessionEpoch > 0) {
      _nativeSessionEpoch = sessionEpoch;
    } else {
      _nativeSessionEpoch = null;
    }
    _lastSeededDisplayProjection = null;
    _displayProjectionSyncGeneration++;
    final latestPayload = _buildBackgroundNotificationPayload(_snapshot);
    final activeDate = _snapshot.activeDate;
    final latestKey = activeDate != null
        ? _BackgroundNotificationSyncKey(
            ownerUserId: owner,
            activeDateKey: formatStepsDate(activeDate),
            title: latestPayload.title,
            body: latestPayload.body,
            displaySnapshot: latestPayload.displaySnapshot,
          )
        : null;
    final alreadyConfirmedLatest =
        !forceNotificationRefresh &&
        latestKey != null &&
        _lastConfirmedBackgroundNotification == latestKey;
    final supportsStructuredNotification =
        _sensorSource is StructuredBackgroundNotificationStepSensorSource;
    final matchesDispatched =
        latestPayload.title == payload.title &&
        latestPayload.body == payload.body &&
        (!supportsStructuredNotification ||
            (latestPayload.displaySnapshot == payload.displaySnapshot &&
                (dispatchedDisplaySnapshot ||
                    payload.displaySnapshot == null)));
    _lastConfirmedBackgroundNotification =
        alreadyConfirmedLatest ||
            (!forceNotificationRefresh &&
                matchesDispatched &&
                latestKey != null)
        ? latestKey
        : null;
    _backgroundNotificationSyncGeneration++;
    if (_isDetached) {
      await _cancelSensorSubscription();
      if (_disposed ||
          expectedGeneration != _ownerGeneration ||
          startGeneration != _backgroundStartGeneration) {
        return;
      }
    }
    final nextSensor = activeSensor == StepSensorKind.none
        ? _snapshot.activeSensor
        : activeSensor;
    _updateSnapshot(
      _copySnapshot(
        isForeground: _isForeground,
        isListening: nativeIsListening || _snapshot.isListening,
        isBackgroundTrackingActive: true,
        activeSensor: nextSensor,
        status: _deriveStatus(
          capabilities: _snapshot.capabilities,
          permission: _snapshot.permissionState,
          enabled: _snapshot.isEnabled,
          listening: nativeIsListening || _snapshot.isListening,
        ),
        errorMessage: _snapshot.isRolloverBlocked
            ? _snapshot.errorMessage
            : _preservedSpoolFailureErrorMessage(),
      ),
    );
  }

  Future<void> _applyBackgroundStartFailure({
    required String owner,
    required int expectedGeneration,
    required int startGeneration,
    required BackgroundTrackingStartStatus status,
    required StepPermissionState permissionState,
    required String message,
  }) async {
    final permissionRevoked =
        status == BackgroundTrackingStartStatus.permissionDenied ||
        status == BackgroundTrackingStartStatus.permissionPermanentlyDenied;
    final nextPermission = permissionRevoked
        ? (permissionState == StepPermissionState.unknown
              ? (status ==
                        BackgroundTrackingStartStatus
                            .permissionPermanentlyDenied
                    ? StepPermissionState.permanentlyDenied
                    : StepPermissionState.denied)
              : permissionState)
        : _snapshot.permissionState;
    if (permissionRevoked) {
      await _stopSensorAndSubscription();
      if (!_isOwnerCleanupCurrent(
            opGeneration: expectedGeneration,
            owner: owner,
          ) ||
          startGeneration != _backgroundStartGeneration) {
        return;
      }
      await _stopBackgroundTrackingSafely(
        ownerUserId: owner,
        expectedGeneration: expectedGeneration,
        expectedOwnerId: owner,
      );
      if (_disposed ||
          expectedGeneration != _ownerGeneration ||
          startGeneration != _backgroundStartGeneration) {
        return;
      }
      await _clearBootRestoreSafely(
        ownerUserId: owner,
        expectedGeneration: expectedGeneration,
        expectedOwnerId: owner,
      );
      if (_disposed ||
          expectedGeneration != _ownerGeneration ||
          startGeneration != _backgroundStartGeneration) {
        return;
      }
    }

    _updateSnapshot(
      _copySnapshot(
        isBackgroundTrackingActive: false,
        isListening: permissionRevoked ? false : _snapshot.isListening,
        permissionState: nextPermission,
        status: permissionRevoked
            ? _deriveStatus(
                capabilities: _snapshot.capabilities,
                permission: nextPermission,
                enabled: _snapshot.isEnabled,
                listening: false,
              )
            : _snapshot.status,
        errorMessage: message,
      ),
    );
  }

  Future<_BackgroundReadinessWaitResult> _awaitBackgroundServiceReadiness({
    required String owner,
    required int expectedGeneration,
    required int startGeneration,
  }) async {
    final pollMs = _backgroundStartPollInterval.inMilliseconds;
    final maxAttempts = _backgroundStartReadinessTimeout <= Duration.zero
        ? 0
        : (_backgroundStartReadinessTimeout.inMilliseconds /
                  (pollMs > 0 ? pollMs : 1))
              .ceil()
              .clamp(1, 200);
    final deadline = DateTime.now().add(_backgroundStartReadinessTimeout);
    var attempts = 0;

    while (true) {
      if (_disposed ||
          expectedGeneration != _ownerGeneration ||
          startGeneration != _backgroundStartGeneration ||
          _ownerId != owner ||
          _isDisabling ||
          !_snapshot.isEnabled ||
          !_snapshot.permissionState.isAllowed ||
          _syncCoordinator.hasUnsynchronizedPriorDay(_todayCarrier)) {
        return const _BackgroundReadinessWaitResult.cancelled();
      }

      final state = await _safeGetBackgroundTrackingState();
      if (_disposed ||
          expectedGeneration != _ownerGeneration ||
          startGeneration != _backgroundStartGeneration ||
          _ownerId != owner ||
          _isDisabling ||
          !_snapshot.isEnabled ||
          !_snapshot.permissionState.isAllowed) {
        return const _BackgroundReadinessWaitResult.cancelled();
      }

      if (_isNativeBackgroundActiveForOwner(state, owner)) {
        return _BackgroundReadinessWaitResult.ready(state);
      }

      if (state.servicePhase == BackgroundServiceStartPhase.failed) {
        return _BackgroundReadinessWaitResult.failed(state);
      }

      if (state.servicePhase == BackgroundServiceStartPhase.stopped &&
          attempts > 0) {
        return _BackgroundReadinessWaitResult.failed(state);
      }

      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero || attempts >= maxAttempts) {
        return _BackgroundReadinessWaitResult.timedOut(state);
      }

      attempts++;
      final delay = _backgroundStartPollInterval <= remaining
          ? _backgroundStartPollInterval
          : remaining;
      await Future<void>.delayed(delay);
    }
  }

  String _backgroundStartErrorMessage(BackgroundTrackingStartStatus status) {
    return switch (status) {
      BackgroundTrackingStartStatus.startNotAllowed => 'Background step tracking could not start right now. Keep FitTrack open to continue tracking.',
      BackgroundTrackingStartStatus.securityException => 'Android blocked background step tracking startup. Check app permissions and try again.',
      BackgroundTrackingStartStatus.permissionDenied ||
      BackgroundTrackingStartStatus.permissionPermanentlyDenied => 'Physical activity permission is required for background step tracking.',
      BackgroundTrackingStartStatus.registrationFailed => 'Background step sensor could not be registered. Manual entry remains available.',
      BackgroundTrackingStartStatus.invalidOwner =>
        'Sign in again to enable background step tracking.',
      _ => 'Background step tracking is temporarily unavailable. Foreground tracking and manual entry remain available.',
    };
  }

  Future<void> _recoverBufferedReadings({
    required String owner,
    required int opGeneration,
    int? expectedForegroundGeneration,
    BackgroundTrackingState? prefetchedState,
  }) async {
    final existing = _inFlightRecovery;
    if (existing != null) {
      await existing;
      return;
    }

    _displayProjectionDeferCount++;
    var recoveredAny = false;
    final future =
        _runBufferedReadingRecovery(
          owner: owner,
          opGeneration: opGeneration,
          expectedForegroundGeneration: expectedForegroundGeneration,
          prefetchedState: prefetchedState,
        ).then((completed) {
          recoveredAny = completed;
        });
    _inFlightRecovery = future;
    try {
      await future;
    } finally {
      _decrementDisplayProjectionDefer();
      if (identical(_inFlightRecovery, future)) {
        _inFlightRecovery = null;
      }
      if (recoveredAny &&
          !_deferDisplayProjectionSeeding &&
          !_disposed &&
          opGeneration == _ownerGeneration &&
          _ownerId == owner &&
          _backgroundServiceActive) {
        _syncBackgroundNotificationIfActive(
          _snapshot,
          forceReseedProjection: true,
        );
      }
    }
  }

  Future<bool> _runBufferedReadingRecovery({
    required String owner,
    required int opGeneration,
    int? expectedForegroundGeneration,
    BackgroundTrackingState? prefetchedState,
  }) async {
    if (_disposed ||
        opGeneration != _ownerGeneration ||
        _ownerId != owner ||
        !_snapshot.isEnabled ||
        !_snapshot.permissionState.isAllowed) {
      return false;
    }
    if (expectedForegroundGeneration != null &&
        expectedForegroundGeneration != _foregroundGeneration) {
      return false;
    }

    final nativeState =
        prefetchedState ?? await _safeGetBackgroundTrackingState();
    if (_disposed || opGeneration != _ownerGeneration || _ownerId != owner) {
      return false;
    }
    if (expectedForegroundGeneration != null &&
        expectedForegroundGeneration != _foregroundGeneration) {
      return false;
    }

    if (nativeState.activeOwnerUserId != owner) {
      if (nativeState.activeOwnerUserId == null &&
          _lastPersistedBufferedOwner == owner) {
        _lastPersistedBufferedOwner = null;
        _lastPersistedBufferedSequence = 0;
      }
      if (!nativeState.isServiceRunning && _backgroundServiceActive) {
        _backgroundServiceActive = false;
        _updateSnapshot(_copySnapshot(isBackgroundTrackingActive: false));
      }
      // Do NOT return early: an owner's durable native spool survives process
      // death, crashes, reboots, service stops, and account switches even when
      // no foreground service is currently active for that owner.
    } else {
      final confirmedReady = _isNativeBackgroundActiveForOwner(
        nativeState,
        owner,
      );
      _captureNativeSessionEpochForOwner(nativeState, owner);
      _backgroundServiceActive = confirmedReady;
      if (!confirmedReady && _snapshot.isBackgroundTrackingActive) {
        _updateSnapshot(_copySnapshot(isBackgroundTrackingActive: false));
      }
      if (nativeState.lastBufferedSequence < _lastPersistedBufferedSequence &&
          _lastPersistedBufferedOwner == owner) {
        _lastPersistedBufferedSequence = 0;
      }
      if (!nativeState.hasBufferedReadings &&
          nativeState.lastSpoolFailureStatus == null) {
        if (_nativeSpoolFailureStatus != null) {
          _nativeSpoolFailureStatus = null;
          _refreshSnapshotFromCurrentState(owner: owner, clearSpoolError: true);
        }
        return false;
      }
    }

    final drainResult = await _safeDrainBufferedReadings(ownerUserId: owner);
    if (_disposed || opGeneration != _ownerGeneration || _ownerId != owner) {
      return false;
    }
    if (expectedForegroundGeneration != null &&
        expectedForegroundGeneration != _foregroundGeneration) {
      return false;
    }

    if (drainResult.status == BufferedReadingsDrainStatus.corruptStorage) {
      _recordNativeSpoolFailure(
        status: 'corrupt_storage',
        code: 'spool_drain_corrupt_storage',
      );
      _updateSnapshot(
        _copySnapshot(
          errorMessage: 'Saved offline step readings could not be read safely and were preserved for protection. Manual entry remains available.',
        ),
      );
      return false;
    }
    if (drainResult.status == BufferedReadingsDrainStatus.storageUnavailable) {
      _recordNativeSpoolFailure(
        status: 'storage_unavailable',
        code: 'spool_drain_storage_unavailable',
      );
      _updateSnapshot(
        _copySnapshot(
          errorMessage: 'Device storage was temporarily unavailable while recovering offline step readings.',
        ),
      );
      return false;
    }
    if (drainResult.status != BufferedReadingsDrainStatus.ok ||
        drainResult.ownerUserId?.toLowerCase() != owner ||
        drainResult.readings.isEmpty) {
      if (nativeState.activeOwnerUserId == owner &&
          nativeState.lastSpoolFailureStatus != null) {
        _recordNativeSpoolFailure(
          status: nativeState.lastSpoolFailureStatus!,
          code: 'spool_native_${nativeState.lastSpoolFailureStatus!}',
        );
        _updateSnapshot(
          _copySnapshot(
            errorMessage:
                _snapshot.errorMessage ??
                _spoolFailureUserMessage(nativeState.lastSpoolFailureStatus!),
          ),
        );
      } else if (drainResult.status == BufferedReadingsDrainStatus.ok &&
          _nativeSpoolFailureStatus != null) {
        _nativeSpoolFailureStatus = null;
        _refreshSnapshotFromCurrentState(owner: owner, clearSpoolError: true);
      }
      return false;
    }

    // Validate the full batch before applying or acknowledging anything so a
    // malformed, duplicate-ID, or owner-mismatched entry can never be skipped
    // under a later sequence watermark.
    if (!_isBufferedBatchValid(owner: owner, readings: drainResult.readings)) {
      _recordNativeSpoolFailure(
        status: 'corrupt_storage',
        code: 'spool_batch_validation_failed',
      );
      _updateSnapshot(
        _copySnapshot(
          errorMessage: _spoolFailureUserMessage('corrupt_storage'),
        ),
      );
      return false;
    }

    if (drainResult.lastBufferedSequence < _lastPersistedBufferedSequence &&
        _lastPersistedBufferedOwner == owner) {
      _lastPersistedBufferedSequence = 0;
    }

    ({int sequence, String? lastReadingId})? watermarkToAck;
    // Serialize replay through _eventQueue so buffered recovery and live
    // EventChannel readings never interleave out of order.
    final replayFuture = _eventQueue.then((_) async {
      watermarkToAck = await _applyValidatedBufferedReadings(
        owner: owner,
        opGeneration: opGeneration,
        readings: drainResult.readings,
      );
    });
    _eventQueue = replayFuture.catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      if (kDebugMode) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'fittrack.steps',
            context: ErrorDescription(
              'while recovering buffered background step readings',
            ),
          ),
        );
      }
    });
    await _eventQueue;

    final ackWatermark = watermarkToAck;
    if (ackWatermark == null ||
        ackWatermark.sequence <= 0 ||
        _disposed ||
        opGeneration != _ownerGeneration ||
        _ownerId != owner) {
      return false;
    }

    try {
      final ackResult = await _acknowledgeBufferedReadingsVerified(
        ownerUserId: owner,
        upToSequence: ackWatermark.sequence,
        expectedLastReadingId: ackWatermark.lastReadingId,
      );
      if (_disposed || opGeneration != _ownerGeneration || _ownerId != owner) {
        return false;
      }
      if (ackResult.status == BufferedReadingsAckStatus.corruptStorage) {
        _recordNativeSpoolFailure(
          status: 'corrupt_storage',
          code: 'spool_ack_corrupt_storage',
        );
        _updateSnapshot(
          _copySnapshot(
            errorMessage: 'Saved offline step readings could not be updated safely and were preserved for protection.',
          ),
        );
      } else if (ackResult.status ==
          BufferedReadingsAckStatus.storageUnavailable) {
        _recordNativeSpoolFailure(
          status: 'storage_unavailable',
          code: 'spool_ack_storage_unavailable',
        );
        _updateSnapshot(
          _copySnapshot(
            errorMessage: 'Device storage was temporarily unavailable while confirming recovered step readings.',
          ),
        );
      } else if (ackResult.status ==
              BufferedReadingsAckStatus.invalidSequence ||
          ackResult.status == BufferedReadingsAckStatus.staleSequence) {
        _spoolDiagnostics.record(
          category: StepSyncDiagnosticCategory.nativeSpoolPersistenceFailure,
          occurredAt: _clock(),
          code: 'spool_ack_${ackResult.status.name}',
        );
      } else if (ackResult.status == BufferedReadingsAckStatus.ok &&
          nativeState.lastSpoolFailureStatus == null &&
          _nativeSpoolFailureStatus != null) {
        _nativeSpoolFailureStatus = null;
        _refreshSnapshotFromCurrentState(owner: owner, clearSpoolError: true);
      }
    } on Object {
      // Checkpoint, durable sync queue, and idempotency guards protect replay
      // if acknowledgement fails transiently.
    }
    if (!_disposed &&
        opGeneration == _ownerGeneration &&
        _ownerId == owner &&
        _backgroundServiceActive) {
      _lastSeededDisplayProjection = null;
      return true;
    }
    return false;
  }

  bool _canFlushOwnerSpoolBeforeDetach(String owner) =>
      _snapshot.initialized &&
      _snapshot.isEnabled &&
      _snapshot.permissionState.isAllowed &&
      _inFlightRecovery == null &&
      _syncCoordinator.attachedOwnerId == owner;

  /// Best-effort local recovery of [owner]'s durable native spool immediately
  /// before detaching [owner] on sign-out or account switch.
  ///
  /// Persists locally into checkpoint and durable pending-sync queue without
  /// issuing remote network writes. If draining or local persistence fails,
  /// readings remain unacknowledged inside [owner]'s durable on-disk spool.
  Future<void> _flushPreviousOwnerSpoolBeforeDetach({
    required String owner,
    required int opGeneration,
  }) async {
    if (_disposed ||
        opGeneration != _ownerGeneration ||
        _syncCoordinator.attachedOwnerId != owner) {
      return;
    }
    final drainResult = await _safeDrainBufferedReadings(ownerUserId: owner);
    if (_disposed ||
        opGeneration != _ownerGeneration ||
        _syncCoordinator.attachedOwnerId != owner) {
      return;
    }
    if (drainResult.status != BufferedReadingsDrainStatus.ok ||
        drainResult.ownerUserId?.toLowerCase() != owner ||
        drainResult.readings.isEmpty) {
      return;
    }
    if (!_isBufferedBatchValid(owner: owner, readings: drainResult.readings)) {
      return;
    }

    ({int sequence, String? lastReadingId})? watermarkToAck;
    final replayFuture = _eventQueue.then((_) async {
      watermarkToAck = await _applyValidatedBufferedReadings(
        owner: owner,
        opGeneration: opGeneration,
        readings: drainResult.readings,
        allowRemoteSync: false,
        isDetachingOwner: true,
      );
    });
    _eventQueue = replayFuture.catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      if (kDebugMode) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'fittrack.steps',
            context: ErrorDescription(
              'while persisting owner native spool before sign-out or account switch',
            ),
          ),
        );
      }
    });
    await _eventQueue;

    final ackWatermark = watermarkToAck;
    if (ackWatermark == null ||
        ackWatermark.sequence <= 0 ||
        _disposed ||
        opGeneration != _ownerGeneration ||
        _syncCoordinator.attachedOwnerId != owner) {
      return;
    }

    try {
      await _acknowledgeBufferedReadingsVerified(
        ownerUserId: owner,
        upToSequence: ackWatermark.sequence,
        expectedLastReadingId: ackWatermark.lastReadingId,
      );
    } on Object {
      // Unacknowledged entries remain safely preserved on disk and are
      // idempotently deduplicated if redelivered when this owner signs back in.
    }
  }

  /// Finalizes a deferred prior-day checkpoint after durable native spool
  /// recovery completes on startup.
  ///
  /// Returns `true` if rollover remains blocked, `false` if today's tracking
  /// can proceed cleanly.
  Future<bool> _finalizeDeferredPriorDayRollover({
    required String owner,
    required int opGeneration,
  }) async {
    final nowDate = _todayCarrier;
    final current = _syncCoordinator.currentCheckpoint;
    if (current == null || !current.calendarDate.isBefore(nowDate)) {
      return false;
    }

    if (current.pendingSync) {
      final resolved = await _resolvePriorDayRollover(
        owner: owner,
        targetDate: nowDate,
        opGeneration: opGeneration,
      );
      if (_disposed || opGeneration != _ownerGeneration || _ownerId != owner) {
        return true;
      }
      if (!resolved) {
        final preserved = _syncCoordinator.currentCheckpoint ?? current;
        _accumulator.restoreState(preserved.toAccumulatorState());
        _updateSnapshot(
          _snapshotFromCheckpoint(
            ownerUserId: owner,
            activeDate: nowDate,
            checkpoint: preserved,
            initialized: true,
            isLoading: false,
            isBusy: _snapshot.isBusy,
            isEnabled: _snapshot.isEnabled,
            isListening: false,
            isForeground: _isForeground,
            isBackgroundTrackingActive: false,
            capabilities: _snapshot.capabilities,
            permissionState: _snapshot.permissionState,
            status: _deriveStatus(
              capabilities: _snapshot.capabilities,
              permission: _snapshot.permissionState,
              enabled: _snapshot.isEnabled,
              listening: false,
            ),
            activeSensor: _snapshot.activeSensor,
            errorMessage: _pendingRolloverMessage(preserved),
          ),
        );
        return true;
      }
    }

    _accumulator.reset();
    final afterRolloverCheckpoint = _syncCoordinator.currentCheckpoint;
    final todayCheckpoint =
        afterRolloverCheckpoint != null &&
            afterRolloverCheckpoint.calendarDate == nowDate
        ? afterRolloverCheckpoint
        : null;
    _updateSnapshot(
      _snapshotFromCheckpoint(
        ownerUserId: owner,
        activeDate: nowDate,
        checkpoint: todayCheckpoint,
        initialized: true,
        isLoading: false,
        isBusy: _snapshot.isBusy,
        isEnabled: _snapshot.isEnabled,
        isListening: _snapshot.isListening,
        isForeground: _isForeground,
        isBackgroundTrackingActive: _backgroundServiceActive,
        capabilities: _snapshot.capabilities,
        permissionState: _snapshot.permissionState,
        status: _snapshot.status,
        activeSensor: _snapshot.activeSensor,
        errorMessage: _snapshot.errorMessage,
      ),
    );
    return false;
  }

  bool _isBufferedBatchValid({
    required String owner,
    required List<BufferedStepReading> readings,
  }) {
    var previousSequence = 0;
    final seenReadingIds = <String>{};
    for (final entry in readings) {
      if (entry.ownerUserId.toLowerCase() != owner ||
          entry.sequence <= previousSequence ||
          !_isBufferedReadingStructurallyValid(entry.reading)) {
        return false;
      }
      final readingId = entry.readingId;
      if (readingId != null && !seenReadingIds.add(readingId)) {
        return false;
      }
      previousSequence = entry.sequence;
    }
    return true;
  }

  String _spoolFailureUserMessage(String failureStatus) =>
      switch (failureStatus) {
        'corrupt_storage' || 'unsupported_schema' => 'Saved offline step readings could not be read safely and were preserved for protection. Manual entry remains available.',
        'storage_exhausted' => 'Device storage for offline step readings is full. Open FitTrack regularly to save pending activity.',
        _ => 'Device storage was temporarily unavailable while saving offline step readings.',
      };

  Future<({int sequence, String? lastReadingId})?>
  _applyValidatedBufferedReadings({
    required String owner,
    required int opGeneration,
    required List<BufferedStepReading> readings,
    bool allowRemoteSync = true,
    bool isDetachingOwner = false,
  }) async {
    ({int sequence, String? lastReadingId})? maxSafeWatermark;
    DailyStepCheckpoint? latestCheckpoint = _syncCoordinator.currentCheckpoint;
    var blockedByPriorDay = false;
    var abortedOnLocalSaveFailure = false;

    for (final entry in readings) {
      if (_disposed ||
          opGeneration != _ownerGeneration ||
          _syncCoordinator.attachedOwnerId != owner ||
          (!isDetachingOwner && (_ownerId != owner || !_snapshot.isEnabled))) {
        return null;
      }

      final readingId = entry.readingId;
      if ((_lastPersistedBufferedOwner == owner &&
              entry.sequence <= _lastPersistedBufferedSequence) ||
          (readingId != null &&
              _appliedBufferedReadingIds.contains(readingId))) {
        maxSafeWatermark = (sequence: entry.sequence, lastReadingId: readingId);
        continue;
      }

      final reading = entry.reading;
      final readingDate = stepsCalendarDate(reading.timestamp.toLocal());
      final currentCheckpoint = _syncCoordinator.currentCheckpoint;

      if (_shouldSkipAlreadyAppliedOrPreManual(
        reading: reading,
        readingDate: readingDate,
        checkpoint: currentCheckpoint,
      )) {
        _lastPersistedBufferedOwner = owner;
        _lastPersistedBufferedSequence = entry.sequence;
        if (readingId != null) {
          _appliedBufferedReadingIds.add(readingId);
        }
        maxSafeWatermark = (sequence: entry.sequence, lastReadingId: readingId);
        continue;
      }

      if (_isPriorDayPendingFor(readingDate, currentCheckpoint)) {
        final resolved = await _resolvePriorDayRollover(
          owner: owner,
          targetDate: readingDate,
          opGeneration: opGeneration,
          allowRemoteFlush: allowRemoteSync,
        );
        if (_disposed ||
            opGeneration != _ownerGeneration ||
            _syncCoordinator.attachedOwnerId != owner ||
            (!isDetachingOwner && _ownerId != owner)) {
          return null;
        }
        if (!resolved) {
          blockedByPriorDay = true;
          final preserved =
              _syncCoordinator.currentCheckpoint ?? currentCheckpoint!;
          _accumulator.restoreState(preserved.toAccumulatorState());
          if (!isDetachingOwner) {
            _resetBackgroundSessionState();
            await _stopSensorAndSubscription();
            if (!_isOwnerCleanupCurrent(
              opGeneration: opGeneration,
              owner: owner,
            )) {
              return null;
            }
            await _stopBackgroundTrackingSafely(
              ownerUserId: owner,
              expectedGeneration: opGeneration,
              expectedOwnerId: owner,
            );
            if (_disposed || opGeneration != _ownerGeneration) return null;
            _updateSnapshot(
              _snapshotFromCheckpoint(
                ownerUserId: owner,
                activeDate: readingDate,
                checkpoint: preserved,
                initialized: true,
                isLoading: false,
                isBusy: _snapshot.isBusy,
                isEnabled: _snapshot.isEnabled,
                isListening: false,
                isForeground: _isForeground,
                isBackgroundTrackingActive: false,
                capabilities: _snapshot.capabilities,
                permissionState: _snapshot.permissionState,
                status: _deriveStatus(
                  capabilities: _snapshot.capabilities,
                  permission: _snapshot.permissionState,
                  enabled: _snapshot.isEnabled,
                  listening: false,
                ),
                activeSensor: _snapshot.activeSensor,
                errorMessage: _pendingRolloverMessage(preserved),
              ),
            );
          }
          break;
        }
        _accumulator.reset();
      }

      final previousAccumulatorState = _accumulator.state;
      final accumulation = _accumulator.processReading(reading);
      if (accumulation.outcome ==
          StepAccumulationOutcome.ignoredInvalidReading) {
        // Stop before advancing watermark so unexpected invalid entries remain
        // visible rather than being silently acknowledged away.
        break;
      }
      if (accumulation.outcome ==
          StepAccumulationOutcome.ignoredBackwardsClock) {
        _lastPersistedBufferedOwner = owner;
        _lastPersistedBufferedSequence = entry.sequence;
        if (readingId != null) {
          _appliedBufferedReadingIds.add(readingId);
        }
        maxSafeWatermark = (sequence: entry.sequence, lastReadingId: readingId);
        continue;
      }

      final nextState = accumulation.state;
      if (nextState == null) {
        break;
      }

      final priorCurrentActivity = _currentActivity;
      final previousActivityForDate = _recordAcceptedActivityDelta(
        owner: owner,
        accumulation: accumulation,
        reading: reading,
        previousAccumulatorState: previousAccumulatorState,
        firstEventTimestamp: entry.firstTimestamp,
      );
      final updatedActivityForDate = accumulation.addedSteps > 0
          ? _activityCacheByDate[readingDate]
          : null;

      final syncResult = await _syncCoordinator.recordAutomaticUpdate(
        ownerUserId: owner,
        accumulatorState: nextState,
        allowRemoteSync: allowRemoteSync,
        appliedSpoolSequence: entry.sequence,
      );
      if (_disposed ||
          opGeneration != _ownerGeneration ||
          _syncCoordinator.attachedOwnerId != owner ||
          (!isDetachingOwner && _ownerId != owner)) {
        return null;
      }

      if (syncResult.outcome == StepSyncOutcome.rejectedOwnerMismatch) {
        if (accumulation.addedSteps > 0) {
          _restoreActivityForDate(
            date: readingDate,
            previousActivity: previousActivityForDate,
            priorCurrentActivity: priorCurrentActivity,
          );
        }
        return null;
      }

      if (syncResult.outcome == StepSyncOutcome.localSaveFailed) {
        _accumulator.restoreState(previousAccumulatorState);
        if (accumulation.addedSteps > 0) {
          _restoreActivityForDate(
            date: readingDate,
            previousActivity: previousActivityForDate,
            priorCurrentActivity: priorCurrentActivity,
          );
        }
        abortedOnLocalSaveFailure = true;
        // Never acknowledge when durable queue or checkpoint persistence failed.
        if (!isDetachingOwner) {
          _updateSnapshot(
            _copySnapshot(
              errorMessage: 'Could not save step progress locally.',
            ),
          );
        }
        break;
      }

      if (updatedActivityForDate != null) {
        _persistActivityBestEffort(updatedActivityForDate);
      }

      if (syncResult.outcome == StepSyncOutcome.pendingPriorDaySync) {
        blockedByPriorDay = true;
        final preserved =
            syncResult.checkpoint ?? _syncCoordinator.currentCheckpoint;
        if (preserved != null) {
          _accumulator.restoreState(preserved.toAccumulatorState());
        }
        if (!isDetachingOwner) {
          _resetBackgroundSessionState();
          await _stopSensorAndSubscription();
          if (!_isOwnerCleanupCurrent(
            opGeneration: opGeneration,
            owner: owner,
          )) {
            return null;
          }
          await _stopBackgroundTrackingSafely(
            ownerUserId: owner,
            expectedGeneration: opGeneration,
            expectedOwnerId: owner,
          );
          if (_disposed || opGeneration != _ownerGeneration) return null;
          _updateSnapshot(
            _snapshotFromCheckpoint(
              ownerUserId: owner,
              activeDate: readingDate,
              checkpoint: preserved,
              initialized: true,
              isLoading: false,
              isBusy: _snapshot.isBusy,
              isEnabled: _snapshot.isEnabled,
              isListening: false,
              isForeground: _isForeground,
              isBackgroundTrackingActive: false,
              capabilities: _snapshot.capabilities,
              permissionState: _snapshot.permissionState,
              status: _deriveStatus(
                capabilities: _snapshot.capabilities,
                permission: _snapshot.permissionState,
                enabled: _snapshot.isEnabled,
                listening: false,
              ),
              activeSensor: _snapshot.activeSensor,
              errorMessage: preserved != null
                  ? _pendingRolloverMessage(preserved)
                  : 'Automatic tracking is paused until previous steps finish syncing.',
            ),
          );
        }
        break;
      }

      if (syncResult.requiresAccumulatorReanchor &&
          syncResult.checkpoint != null) {
        _accumulator.restoreState(syncResult.checkpoint!.toAccumulatorState());
      }

      latestCheckpoint =
          syncResult.checkpoint ?? _syncCoordinator.currentCheckpoint;
      _lastPersistedBufferedOwner = owner;
      _lastPersistedBufferedSequence = entry.sequence;
      if (readingId != null) {
        _appliedBufferedReadingIds.add(readingId);
      }
      maxSafeWatermark = (sequence: entry.sequence, lastReadingId: readingId);
    }

    if (!isDetachingOwner &&
        !blockedByPriorDay &&
        latestCheckpoint != null &&
        !_disposed &&
        opGeneration == _ownerGeneration &&
        _ownerId == owner) {
      _updateSnapshot(
        _snapshotFromCheckpoint(
          ownerUserId: owner,
          activeDate: latestCheckpoint.calendarDate,
          checkpoint: latestCheckpoint,
          initialized: true,
          isLoading: false,
          isBusy: _snapshot.isBusy,
          isEnabled: _snapshot.isEnabled,
          isListening: _snapshot.isListening,
          isForeground: _isForeground,
          isBackgroundTrackingActive: _backgroundServiceActive,
          capabilities: _snapshot.capabilities,
          permissionState: _snapshot.permissionState,
          status: _snapshot.status,
          activeSensor: _snapshot.activeSensor,
          errorMessage: abortedOnLocalSaveFailure
              ? 'Could not save step progress locally.'
              : _snapshot.errorMessage,
        ),
      );
    }

    return abortedOnLocalSaveFailure ? null : maxSafeWatermark;
  }

  bool _isBufferedReadingStructurallyValid(StepSensorReading reading) {
    if (reading.sensorKind == StepSensorKind.none) return false;
    if (!reading.rawValue.isFinite || reading.rawValue < 0) return false;
    if (reading.rawValue > maxStepCount) return false;
    if (reading.eventCount < 1 || reading.eventCount > maxStepCount) {
      return false;
    }
    if (reading.elapsedRealtimeMs < 0) return false;
    final localTimestamp = reading.timestamp.toLocal();
    if (localTimestamp.year < 1970 || localTimestamp.year > 9999) {
      return false;
    }
    final receivedAt = reading.receivedAt;
    if (receivedAt != null) {
      final localReceived = receivedAt.toLocal();
      if (localReceived.year < 1970 || localReceived.year > 9999) {
        return false;
      }
    }
    if (reading.sensorKind == StepSensorKind.stepCounter) {
      if (reading.eventCount != 1) return false;
      if ((reading.rawValue - reading.rawValue.roundToDouble()).abs() > 1e-6) {
        return false;
      }
    } else if (reading.sensorKind == StepSensorKind.stepDetector) {
      if ((reading.rawValue - 1.0).abs() > 1e-6) {
        return false;
      }
    }
    return true;
  }

  bool _shouldSkipAlreadyAppliedOrPreManual({
    required StepSensorReading reading,
    required DateTime readingDate,
    required DailyStepCheckpoint? checkpoint,
  }) {
    if (checkpoint == null) return false;
    if (readingDate.isBefore(checkpoint.calendarDate)) return true;
    if (readingDate != checkpoint.calendarDate) return false;

    final readingUtc = reading.timestamp.toUtc();
    if (checkpoint.isManualBaseline &&
        checkpoint.manualBaselineUpdatedAt != null &&
        !readingUtc.isAfter(checkpoint.manualBaselineUpdatedAt!)) {
      return true;
    }

    final cpElapsed = checkpoint.lastElapsedRealtimeMs;
    final cpTimestamp = checkpoint.lastEventTimestamp;
    if (cpElapsed != null &&
        cpTimestamp != null &&
        reading.elapsedRealtimeMs <= cpElapsed &&
        !readingUtc.isAfter(cpTimestamp)) {
      return true;
    }

    if (reading.sensorKind == StepSensorKind.stepCounter &&
        checkpoint.lastCounterValue != null &&
        reading.rawValue.round() <= checkpoint.lastCounterValue! &&
        (cpTimestamp == null || !readingUtc.isAfter(cpTimestamp))) {
      return true;
    }

    return false;
  }

  bool _isNativeBackgroundActiveForOwner(
    BackgroundTrackingState state,
    String owner,
  ) => state.isAuthoritativelyReadyForOwner(owner);

  void _resetBackgroundSessionState() {
    _backgroundStartGeneration++;
    _backgroundServiceActive = false;
    _isStartingBackgroundService = false;
    _inFlightBackgroundStart = null;
    _lastPersistedBufferedOwner = null;
    _lastPersistedBufferedSequence = 0;
    _appliedBufferedReadingIds.clear();
    _invalidateBackgroundNotificationSync();
  }

  Future<BackgroundTrackingState> _safeGetBackgroundTrackingState() async {
    try {
      return await _sensorSource.getBackgroundTrackingState();
    } on Object {
      return const BackgroundTrackingState.inactive();
    }
  }

  Future<BufferedReadingsDrainResult> _safeDrainBufferedReadings({
    required String ownerUserId,
  }) async {
    try {
      return await _sensorSource.drainBufferedReadings(
        ownerUserId: ownerUserId,
      );
    } on Object {
      return BufferedReadingsDrainResult.empty(
        status: BufferedReadingsDrainStatus.error,
        ownerUserId: ownerUserId,
      );
    }
  }

  bool _isOwnerCleanupCurrent({
    required int opGeneration,
    required String owner,
  }) => !_disposed && opGeneration == _ownerGeneration && _ownerId == owner;

  Future<void> _stopBackgroundTrackingSafely({
    required String? ownerUserId,
    int? expectedGeneration,
    String? expectedOwnerId,
  }) async {
    final targetOwner = ownerUserId?.trim();
    if (targetOwner == null || targetOwner.isEmpty) return;
    if (expectedGeneration != null &&
        (_disposed || expectedGeneration != _ownerGeneration)) {
      return;
    }
    if (expectedOwnerId != null && _ownerId != expectedOwnerId) {
      return;
    }
    final nativeState = await _safeGetBackgroundTrackingState();
    if (expectedGeneration != null &&
        (_disposed || expectedGeneration != _ownerGeneration)) {
      return;
    }
    if (expectedOwnerId != null && _ownerId != expectedOwnerId) {
      return;
    }
    if (nativeState.activeOwnerUserId != null &&
        nativeState.activeOwnerUserId != targetOwner) {
      return;
    }
    try {
      await _sensorSource.stopBackgroundTracking(ownerUserId: targetOwner);
    } on Object {
      // Best-effort explicit shutdown.
    }
  }

  Future<void> _clearBackgroundOwnerSafely({
    required String? ownerUserId,
    int? expectedGeneration,
    String? expectedOwnerId,
  }) async {
    final targetOwner = ownerUserId?.trim();
    if (targetOwner == null || targetOwner.isEmpty) return;
    if (expectedGeneration != null &&
        (_disposed || expectedGeneration != _ownerGeneration)) {
      return;
    }
    if (expectedOwnerId != null && _ownerId != expectedOwnerId) {
      return;
    }
    final nativeState = await _safeGetBackgroundTrackingState();
    if (expectedGeneration != null &&
        (_disposed || expectedGeneration != _ownerGeneration)) {
      return;
    }
    if (expectedOwnerId != null && _ownerId != expectedOwnerId) {
      return;
    }
    if (nativeState.activeOwnerUserId != null &&
        nativeState.activeOwnerUserId != targetOwner) {
      return;
    }
    try {
      await _sensorSource.clearBackgroundOwnerState(ownerUserId: targetOwner);
    } on Object {
      // Best-effort owner-scoped cleanup.
    }
  }

  String _resolveLastKnownStepDate() {
    final activeDate = _snapshot.activeDate ?? _todayCarrier;
    return formatStepsDate(activeDate);
  }

  Future<void> _syncBootRestoreStateSafely({
    required String ownerUserId,
    required bool trackingEnabled,
    required bool hasPendingPriorDayBlock,
    required String? lastKnownStepDate,
    int? expectedGeneration,
  }) async {
    final targetOwner = ownerUserId.trim().toLowerCase();
    if (targetOwner.isEmpty) return;
    if (expectedGeneration != null &&
        (_disposed ||
            expectedGeneration != _ownerGeneration ||
            _ownerId != targetOwner)) {
      return;
    }
    try {
      await _sensorSource.syncBootRestoreState(
        ownerUserId: targetOwner,
        trackingEnabled: trackingEnabled,
        hasPendingPriorDayBlock: hasPendingPriorDayBlock,
        lastKnownStepDate: lastKnownStepDate,
      );
    } on Object {
      // Best-effort metadata sync; never disables tracking on transient failure.
    }
  }

  Future<void> _clearBootRestoreSafely({
    required String? ownerUserId,
    int? expectedGeneration,
    String? expectedOwnerId,
  }) async {
    final targetOwner = ownerUserId?.trim().toLowerCase();
    if (targetOwner == null || targetOwner.isEmpty) return;
    if (expectedGeneration != null &&
        (_disposed || expectedGeneration != _ownerGeneration)) {
      return;
    }
    if (expectedOwnerId != null && _ownerId != expectedOwnerId) {
      return;
    }
    try {
      await _sensorSource.clearBootRestoreState(ownerUserId: targetOwner);
    } on Object {
      // Best-effort owner-scoped cleanup.
    }
  }

  Future<bool> _stopStaleBootServiceAndClearSafely({
    required String staleOwnerUserId,
    required int expectedGeneration,
  }) async {
    final targetOwner = staleOwnerUserId.trim();
    if (targetOwner.isEmpty) return false;
    if (_disposed || expectedGeneration != _ownerGeneration) return false;
    var stopped = false;
    try {
      final result = await _sensorSource.stopBackgroundTracking(
        ownerUserId: targetOwner,
      );
      stopped =
          result.stopped ||
          result.status == BackgroundTrackingStopStatus.notActive;
    } on Object {
      // Best-effort owner-scoped stop of stale restored service.
    }
    if (_disposed || expectedGeneration != _ownerGeneration) return false;
    await _clearBootRestoreSafely(
      ownerUserId: targetOwner,
      expectedGeneration: expectedGeneration,
    );
    return stopped;
  }

  StepNotificationPayload _buildBackgroundNotificationPayload(
    AutomaticStepTrackingSnapshot snapshot,
  ) => buildStepNotificationPayload(
    snapshot,
    metrics: _metricsController?.metricsForOwner(snapshot.ownerUserId),
  );

  void _invalidateBackgroundNotificationSync() {
    _lastConfirmedBackgroundNotification = null;
    _pendingBackgroundNotification = null;
    _backgroundNotificationSyncGeneration++;
    _nativeSessionEpoch = null;
    _lastSeededDisplayProjection = null;
    _pendingDisplayProjectionSeed = null;
    _inFlightDisplayProjectionSeed = null;
    _pendingDisplayProjectionEpochLookup = false;
    _displayProjectionSyncGeneration++;
  }

  void _decrementDisplayProjectionDefer() {
    if (_displayProjectionDeferCount > 0) {
      _displayProjectionDeferCount--;
    }
  }

  void _captureNativeSessionEpochForOwner(
    BackgroundTrackingState state,
    String owner,
  ) {
    final nativeOwner = state.activeOwnerUserId?.trim().toLowerCase();
    if (nativeOwner == owner &&
        state.sessionEpoch != null &&
        state.sessionEpoch! > 0) {
      _nativeSessionEpoch = state.sessionEpoch;
    }
  }

  DisplayProjectionSeedPayload? _buildDisplayProjectionSeedForSnapshot(
    AutomaticStepTrackingSnapshot snapshot, {
    required int? sessionEpoch,
  }) => buildDisplayProjectionSeedPayload(
    snapshot: snapshot,
    checkpoint: _syncCoordinator.currentCheckpoint,
    sessionEpoch: sessionEpoch,
    metrics: _metricsController?.metricsForOwner(snapshot.ownerUserId),
  );

  void _queueDisplayProjectionSeedIfEligible(
    AutomaticStepTrackingSnapshot snapshot, {
    bool forceReseed = false,
  }) {
    if (_deferDisplayProjectionSeeding ||
        !_backgroundServiceActive ||
        _sensorSource is! DisplayProjectionStepSensorSource) {
      return;
    }
    if (forceReseed) {
      _lastSeededDisplayProjection = null;
    }
    final epoch = _nativeSessionEpoch;
    if (epoch == null || epoch <= 0) {
      _pendingDisplayProjectionEpochLookup = true;
      return;
    }
    _pendingDisplayProjectionEpochLookup = false;
    final seed = _buildDisplayProjectionSeedForSnapshot(
      snapshot,
      sessionEpoch: epoch,
    );
    if (seed == null) {
      _pendingDisplayProjectionSeed = null;
      return;
    }
    final hasFlushInFlight = _backgroundNotificationFlushFuture != null;
    if (!hasFlushInFlight && _lastSeededDisplayProjection == seed) {
      return;
    }
    if (_pendingDisplayProjectionSeed == seed) {
      return;
    }
    if (_pendingDisplayProjectionSeed == null &&
        _inFlightDisplayProjectionSeed == seed) {
      return;
    }
    _pendingDisplayProjectionSeed = seed;
  }

  void _syncBackgroundNotificationIfActive(
    AutomaticStepTrackingSnapshot snapshot, {
    bool forceReseedProjection = false,
  }) {
    final owner = snapshot.ownerUserId;
    final activeDate = snapshot.activeDate;
    final eligible =
        _backgroundServiceActive &&
        snapshot.initialized &&
        owner != null &&
        activeDate != null &&
        snapshot.isEnabled &&
        snapshot.permissionState.isAllowed &&
        (snapshot.status == StepTrackingStatus.listening ||
            snapshot.status == StepTrackingStatus.idle);
    if (!eligible) {
      _invalidateBackgroundNotificationSync();
      return;
    }

    if (forceReseedProjection &&
        _sensorSource is DisplayProjectionStepSensorSource) {
      _lastConfirmedBackgroundNotification = null;
    }
    final payload = _buildBackgroundNotificationPayload(snapshot);
    final key = _BackgroundNotificationSyncKey(
      ownerUserId: owner,
      activeDateKey: formatStepsDate(activeDate),
      title: payload.title,
      body: payload.body,
      displaySnapshot: payload.displaySnapshot,
    );
    final hasFlushInFlight = _backgroundNotificationFlushFuture != null;
    final needsNotification =
        !((!hasFlushInFlight && _lastConfirmedBackgroundNotification == key) ||
            _pendingBackgroundNotification == key ||
            (_pendingBackgroundNotification == null &&
                _inFlightBackgroundNotification == key));
    if (needsNotification) {
      _pendingBackgroundNotification = key;
    }

    _queueDisplayProjectionSeedIfEligible(
      snapshot,
      forceReseed: forceReseedProjection,
    );

    if (_pendingBackgroundNotification != null ||
        _pendingDisplayProjectionSeed != null ||
        _pendingDisplayProjectionEpochLookup) {
      _backgroundNotificationFlushFuture ??=
          _runBackgroundNotificationFlushLoop();
    }
  }

  Future<void> _runBackgroundNotificationFlushLoop() async {
    try {
      while (!_disposed) {
        final next = _pendingBackgroundNotification;
        if (next != null) {
          _pendingBackgroundNotification = null;

          if (_lastConfirmedBackgroundNotification == next) {
            continue;
          }

          final opGeneration = _ownerGeneration;
          final syncGeneration = _backgroundNotificationSyncGeneration;
          _inFlightBackgroundNotification = next;

          BackgroundNotificationUpdateResult? result;
          try {
            final sensorSource = _sensorSource;
            if (sensorSource
                is StructuredBackgroundNotificationStepSensorSource) {
              result = await sensorSource
                  .updateBackgroundNotificationWithSnapshot(
                    ownerUserId: next.ownerUserId,
                    title: next.title,
                    body: next.body,
                    displaySnapshot: next.displaySnapshot?.toChannelMap(),
                  );
            } else {
              result = await sensorSource.updateBackgroundNotification(
                ownerUserId: next.ownerUserId,
                title: next.title,
                body: next.body,
              );
            }
          } on Object {
            result = null;
          } finally {
            if (identical(_inFlightBackgroundNotification, next)) {
              _inFlightBackgroundNotification = null;
            }
          }

          if (_disposed ||
              opGeneration != _ownerGeneration ||
              syncGeneration != _backgroundNotificationSyncGeneration) {
            continue;
          }

          final succeeded =
              result != null &&
              result.status == BackgroundNotificationUpdateStatus.ok &&
              (result.updated || result.deduplicated);

          if (succeeded) {
            _lastConfirmedBackgroundNotification = next;
          } else {
            _lastConfirmedBackgroundNotification = null;
          }
          continue;
        }

        if (_deferDisplayProjectionSeeding || !_backgroundServiceActive) {
          break;
        }

        final source = _sensorSource;
        if (source is! DisplayProjectionStepSensorSource) {
          _pendingDisplayProjectionSeed = null;
          _pendingDisplayProjectionEpochLookup = false;
          break;
        }

        if (_pendingDisplayProjectionEpochLookup &&
            (_nativeSessionEpoch == null || _nativeSessionEpoch! <= 0)) {
          _pendingDisplayProjectionEpochLookup = false;
          final owner = _ownerId;
          final opGeneration = _ownerGeneration;
          final seedGeneration = _displayProjectionSyncGeneration;
          if (owner == null) {
            break;
          }
          final state = await _safeGetBackgroundTrackingState();
          if (_disposed ||
              opGeneration != _ownerGeneration ||
              seedGeneration != _displayProjectionSyncGeneration ||
              _ownerId != owner ||
              _deferDisplayProjectionSeeding ||
              !_backgroundServiceActive) {
            continue;
          }
          _captureNativeSessionEpochForOwner(state, owner);
          if (_nativeSessionEpoch != null && _nativeSessionEpoch! > 0) {
            _queueDisplayProjectionSeedIfEligible(_snapshot);
          }
          continue;
        }

        final nextSeed = _pendingDisplayProjectionSeed;
        if (nextSeed == null) break;
        _pendingDisplayProjectionSeed = null;

        if (_lastSeededDisplayProjection == nextSeed) {
          continue;
        }

        final opGeneration = _ownerGeneration;
        final seedGeneration = _displayProjectionSyncGeneration;
        _inFlightDisplayProjectionSeed = nextSeed;

        var seedToSend = nextSeed;
        var retriedStaleEpoch = false;
        while (!_disposed) {
          DisplayProjectionSeedResult? seedResult;
          try {
            seedResult = await source.seedDisplayProjection(seedToSend);
          } on Object catch (error, stackTrace) {
            seedResult = null;
            if (kDebugMode) {
              FlutterError.reportError(
                FlutterErrorDetails(
                  exception: error,
                  stack: stackTrace,
                  library: 'fittrack.steps',
                  context: ErrorDescription(
                    'while seeding native detached step notification projection',
                  ),
                ),
              );
            }
          }

          if (_disposed ||
              opGeneration != _ownerGeneration ||
              seedGeneration != _displayProjectionSyncGeneration ||
              _ownerId != seedToSend.ownerUserId ||
              _deferDisplayProjectionSeeding ||
              !_backgroundServiceActive) {
            break;
          }

          final accepted =
              seedResult != null &&
              seedResult.seeded &&
              seedResult.status == DisplayProjectionSeedStatus.accepted;
          if (accepted) {
            if (seedResult.sessionEpoch != null &&
                seedResult.sessionEpoch! > 0) {
              _nativeSessionEpoch = seedResult.sessionEpoch;
            }
            _lastSeededDisplayProjection = seedToSend;
            break;
          }

          _lastSeededDisplayProjection = null;
          final freshEpoch = seedResult?.sessionEpoch;
          if (!retriedStaleEpoch &&
              seedResult?.status == DisplayProjectionSeedStatus.staleSession &&
              freshEpoch != null &&
              freshEpoch > 0 &&
              freshEpoch != seedToSend.sessionEpoch) {
            retriedStaleEpoch = true;
            _nativeSessionEpoch = freshEpoch;
            final rebuilt = _buildDisplayProjectionSeedForSnapshot(
              _snapshot,
              sessionEpoch: freshEpoch,
            );
            if (rebuilt != null &&
                rebuilt.ownerUserId == seedToSend.ownerUserId) {
              seedToSend = rebuilt;
              _inFlightDisplayProjectionSeed = rebuilt;
              continue;
            }
          }

          if (kDebugMode && seedResult != null) {
            debugPrint(
              'FitTrack display projection seed rejected: '
              'status=${seedResult.status.id}',
            );
          }
          break;
        }

        if (identical(_inFlightDisplayProjectionSeed, seedToSend) ||
            identical(_inFlightDisplayProjectionSeed, nextSeed)) {
          _inFlightDisplayProjectionSeed = null;
        }
      }
    } finally {
      _inFlightBackgroundNotification = null;
      _inFlightDisplayProjectionSeed = null;
      _backgroundNotificationFlushFuture = null;
      if (!_disposed &&
          (_pendingBackgroundNotification != null ||
              (!_deferDisplayProjectionSeeding &&
                  _backgroundServiceActive &&
                  (_pendingDisplayProjectionSeed != null ||
                      _pendingDisplayProjectionEpochLookup)))) {
        _backgroundNotificationFlushFuture =
            _runBackgroundNotificationFlushLoop();
      }
    }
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
    bool? isBackgroundTrackingActive,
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
    final pendingPriorDay = _isPriorDayPendingFor(activeDate, checkpoint)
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

    final hasPendingSync =
        pendingPriorDay != null ||
        (matchingCheckpoint?.pendingSync ?? false) ||
        _syncCoordinator.hasPendingQueuedBatches;
    final isSyncing = _syncCoordinator.isSyncing;
    final pendingBatchCount = _syncCoordinator.pendingBatches.length;
    final blockedState = _syncCoordinator.blockedState;
    final nextRetryAt = _syncCoordinator.nextScheduledRetryAt;
    final hasStorageIssue =
        _syncCoordinator.hasQueueStorageIssue ||
        _nativeSpoolFailureStatus != null;
    final hasAuthoritativeConflict = _syncCoordinator.hasAuthoritativeConflict;
    final presentation = _deriveSyncPresentation(
      hasOwner: true,
      isSyncing: isSyncing,
      hasPendingSync: hasPendingSync,
      blockedState: blockedState,
      hasStorageIssue: hasStorageIssue,
      hasAuthoritativeConflict: hasAuthoritativeConflict,
      isRolloverBlocked: pendingPriorDay != null,
      nextSyncRetryAt: nextRetryAt,
      isNetworkAvailable: _isNetworkAvailable,
    );

    return AutomaticStepTrackingSnapshot(
      ownerUserId: ownerUserId,
      activeDate: activeDate,
      initialized: initialized,
      isLoading: isLoading,
      isBusy: isBusy,
      isEnabled: isEnabled,
      isListening: isListening,
      isForeground: isForeground,
      isBackgroundTrackingActive:
          isBackgroundTrackingActive ?? _backgroundServiceActive,
      capabilities: capabilities,
      permissionState: permissionState,
      status: status,
      activeSensor: activeSensor,
      todaySteps: visibleSteps,
      isManualBaseline: matchingCheckpoint?.isManualBaseline ?? false,
      hasPendingSync: hasPendingSync,
      isSyncing: isSyncing,
      pendingSyncBatchCount: pendingBatchCount,
      syncStatus: presentation.status,
      isNetworkAvailable: _isNetworkAvailable,
      hasSyncStorageIssue: hasStorageIssue,
      hasAuthoritativeSyncConflict: hasAuthoritativeConflict,
      syncActionRequiredReason: presentation.actionReason,
      syncBlockedState: blockedState,
      nextSyncRetryAt: nextRetryAt,
      pendingPriorDayDate: pendingPriorDay?.calendarDate,
      pendingPriorDaySteps: pendingPriorDay?.accumulatedSteps,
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
    bool? isBackgroundTrackingActive,
    StepSensorCapabilities? capabilities,
    StepPermissionState? permissionState,
    StepTrackingStatus? status,
    StepSensorKind? activeSensor,
    bool clearTodaySteps = false,
    Object? errorMessage = _sentinel,
  }) {
    final hasOwner = _ownerId != null;
    final pendingPriorDayDate = clearTodaySteps
        ? null
        : _snapshot.pendingPriorDayDate;
    final hasPendingSync = !hasOwner
        ? false
        : (clearTodaySteps
              ? _syncCoordinator.hasPendingQueuedBatches
              : (_snapshot.hasPendingSync ||
                    _syncCoordinator.hasPendingQueuedBatches));
    final isSyncing = hasOwner && _syncCoordinator.isSyncing;
    final pendingBatchCount = hasOwner
        ? _syncCoordinator.pendingBatches.length
        : 0;
    final blockedState = hasOwner ? _syncCoordinator.blockedState : null;
    final nextRetryAt = hasOwner ? _syncCoordinator.nextScheduledRetryAt : null;
    final hasStorageIssue =
        hasOwner &&
        (_syncCoordinator.hasQueueStorageIssue ||
            _nativeSpoolFailureStatus != null);
    final hasAuthoritativeConflict =
        hasOwner && _syncCoordinator.hasAuthoritativeConflict;
    final presentation = _deriveSyncPresentation(
      hasOwner: hasOwner,
      isSyncing: isSyncing,
      hasPendingSync: hasPendingSync,
      blockedState: blockedState,
      hasStorageIssue: hasStorageIssue,
      hasAuthoritativeConflict: hasAuthoritativeConflict,
      isRolloverBlocked: pendingPriorDayDate != null,
      nextSyncRetryAt: nextRetryAt,
      isNetworkAvailable: hasOwner ? _isNetworkAvailable : null,
    );

    return AutomaticStepTrackingSnapshot(
      ownerUserId: _snapshot.ownerUserId,
      activeDate: activeDate ?? _snapshot.activeDate,
      initialized: _snapshot.initialized,
      isLoading: _snapshot.isLoading,
      isBusy: isBusy ?? _snapshot.isBusy,
      isEnabled: isEnabled ?? _snapshot.isEnabled,
      isListening: isListening ?? _snapshot.isListening,
      isForeground: isForeground ?? _snapshot.isForeground,
      isBackgroundTrackingActive:
          isBackgroundTrackingActive ?? _snapshot.isBackgroundTrackingActive,
      capabilities: capabilities ?? _snapshot.capabilities,
      permissionState: permissionState ?? _snapshot.permissionState,
      status: status ?? _snapshot.status,
      activeSensor: activeSensor ?? _snapshot.activeSensor,
      todaySteps: clearTodaySteps ? null : _snapshot.todaySteps,
      isManualBaseline: clearTodaySteps ? false : _snapshot.isManualBaseline,
      hasPendingSync: hasPendingSync,
      isSyncing: isSyncing,
      pendingSyncBatchCount: pendingBatchCount,
      syncStatus: presentation.status,
      isNetworkAvailable: hasOwner ? _isNetworkAvailable : null,
      hasSyncStorageIssue: hasStorageIssue,
      hasAuthoritativeSyncConflict: hasAuthoritativeConflict,
      syncActionRequiredReason: presentation.actionReason,
      syncBlockedState: blockedState,
      nextSyncRetryAt: nextRetryAt,
      pendingPriorDayDate: pendingPriorDayDate,
      pendingPriorDaySteps: clearTodaySteps
          ? null
          : _snapshot.pendingPriorDaySteps,
      checkpointUpdatedAt: clearTodaySteps
          ? null
          : _snapshot.checkpointUpdatedAt,
      lastSyncedUpdatedAt: clearTodaySteps
          ? null
          : _snapshot.lastSyncedUpdatedAt,
      manualBaselineUpdatedAt: clearTodaySteps
          ? null
          : _snapshot.manualBaselineUpdatedAt,
      errorMessage: identical(errorMessage, _sentinel)
          ? _snapshot.errorMessage
          : errorMessage as String?,
    );
  }

  ({StepSyncDisplayStatus status, StepSyncActionReason? actionReason})
  _deriveSyncPresentation({
    required bool hasOwner,
    required bool isSyncing,
    required bool hasPendingSync,
    required StepSyncBlockedState? blockedState,
    required bool hasStorageIssue,
    required bool hasAuthoritativeConflict,
    required bool isRolloverBlocked,
    required DateTime? nextSyncRetryAt,
    required bool? isNetworkAvailable,
  }) {
    if (!hasOwner) {
      return (status: StepSyncDisplayStatus.synced, actionReason: null);
    }
    if (isSyncing) {
      return (status: StepSyncDisplayStatus.syncing, actionReason: null);
    }
    if (hasStorageIssue) {
      return (
        status: StepSyncDisplayStatus.actionRequired,
        actionReason: StepSyncActionReason.storageIssue,
      );
    }
    if (blockedState != null) {
      final reason = switch (blockedState.failureClass) {
        StepSyncFailureClass.authentication =>
          StepSyncActionReason.authentication,
        StepSyncFailureClass.permissionOrOwnership =>
          StepSyncActionReason.permissionOrOwnership,
        StepSyncFailureClass.authoritativeConflict =>
          StepSyncActionReason.authoritativeConflict,
        StepSyncFailureClass.permanentInvalidData ||
        StepSyncFailureClass.transient => StepSyncActionReason.invalidData,
      };
      return (
        status: StepSyncDisplayStatus.actionRequired,
        actionReason: reason,
      );
    }
    if (hasAuthoritativeConflict) {
      return (
        status: StepSyncDisplayStatus.actionRequired,
        actionReason: StepSyncActionReason.authoritativeConflict,
      );
    }
    if (isRolloverBlocked) {
      return (
        status: StepSyncDisplayStatus.actionRequired,
        actionReason: StepSyncActionReason.rolloverBlocked,
      );
    }
    if (!hasPendingSync) {
      return (status: StepSyncDisplayStatus.synced, actionReason: null);
    }
    if (isNetworkAvailable == false) {
      return (status: StepSyncDisplayStatus.offline, actionReason: null);
    }
    if (nextSyncRetryAt != null) {
      return (status: StepSyncDisplayStatus.retryScheduled, actionReason: null);
    }
    return (status: StepSyncDisplayStatus.pending, actionReason: null);
  }

  void _handleCoordinatorStateChanged(StepSyncResult? result) {
    final owner = _ownerId;
    if (_disposed || owner == null) return;
    if (result != null &&
        result.requiresAccumulatorReanchor &&
        result.checkpoint != null) {
      _accumulator.restoreState(result.checkpoint!.toAccumulatorState());
    }
    if (result != null &&
        result.outcome == StepSyncOutcome.failed &&
        (result.failureKind == DailyStepsFailureKind.unavailable ||
            result.failureKind == DailyStepsFailureKind.unexpected)) {
      unawaited(
        _refreshNetworkAvailability(
          owner: owner,
          opGeneration: _ownerGeneration,
        ),
      );
    }
    if (!_snapshot.initialized) return;
    _refreshSnapshotFromCurrentState(
      owner: owner,
      checkpointOverride: result?.checkpoint,
    );
  }

  String? _preservedSpoolFailureErrorMessage() {
    final spoolFailure = _nativeSpoolFailureStatus;
    if (spoolFailure == null) return null;
    return _snapshot.errorMessage ?? _spoolFailureUserMessage(spoolFailure);
  }

  void _refreshSnapshotFromCurrentState({
    required String owner,
    DailyStepCheckpoint? checkpointOverride,
    bool clearSpoolError = false,
  }) {
    if (_disposed || _ownerId != owner || !_snapshot.initialized) return;
    final today = _todayCarrier;
    final activeCheckpoint =
        checkpointOverride ?? _syncCoordinator.currentCheckpoint;
    final priorDayPending = _isPriorDayPendingFor(today, activeCheckpoint);
    final clearRolloverError = _snapshot.isRolloverBlocked && !priorDayPending;
    final clearError =
        clearRolloverError || (clearSpoolError && !priorDayPending);
    final next = _snapshotFromCheckpoint(
      ownerUserId: owner,
      activeDate:
          activeCheckpoint != null && activeCheckpoint.calendarDate == today
          ? activeCheckpoint.calendarDate
          : (_snapshot.activeDate ?? today),
      checkpoint: activeCheckpoint,
      initialized: _snapshot.initialized,
      isLoading: _snapshot.isLoading,
      isBusy: _snapshot.isBusy,
      isEnabled: _snapshot.isEnabled,
      isListening: _snapshot.isListening,
      isForeground: _isForeground,
      isBackgroundTrackingActive: _snapshot.isBackgroundTrackingActive,
      capabilities: _snapshot.capabilities,
      permissionState: _snapshot.permissionState,
      status: _snapshot.status,
      activeSensor: _snapshot.activeSensor,
      errorMessage: clearError ? null : _snapshot.errorMessage,
    );
    if (!_snapshotsEquivalent(_snapshot, next)) {
      _updateSnapshot(next);
    }
  }

  Future<void> _refreshNetworkAvailability({
    required String owner,
    required int opGeneration,
  }) async {
    if (_connectivitySource == null ||
        _disposed ||
        opGeneration != _ownerGeneration ||
        _ownerId != owner) {
      return;
    }
    final available = await _safeIsUsableNetworkAvailable();
    if (_disposed || opGeneration != _ownerGeneration || _ownerId != owner) {
      return;
    }
    if (_isNetworkAvailable == available) return;
    _isNetworkAvailable = available;
    _refreshSnapshotFromCurrentState(owner: owner);
  }

  Future<bool?> _safeIsUsableNetworkAvailable() async {
    final source = _connectivitySource;
    if (source == null) return null;
    try {
      return await source.isUsableNetworkAvailable();
    } on Object {
      return null;
    }
  }

  Future<BufferedReadingsAckResult> _acknowledgeBufferedReadingsVerified({
    required String ownerUserId,
    required int upToSequence,
    String? expectedLastReadingId,
  }) {
    final source = _sensorSource;
    if (source is VerifiedSpoolAckStepSensorSource) {
      return source.acknowledgeBufferedReadingsVerified(
        ownerUserId: ownerUserId,
        upToSequence: upToSequence,
        expectedLastReadingId: expectedLastReadingId,
      );
    }
    return source.acknowledgeBufferedReadings(
      ownerUserId: ownerUserId,
      upToSequence: upToSequence,
    );
  }

  void _recordNativeSpoolFailure({
    required String status,
    required String code,
  }) {
    _nativeSpoolFailureStatus = status;
    _spoolDiagnostics.record(
      category: StepSyncDiagnosticCategory.nativeSpoolPersistenceFailure,
      occurredAt: _clock(),
      code: code,
    );
  }

  void _resetOwnerSyncObservability() {
    _pendingConnectivityFollowUp = false;
    _isNetworkAvailable = null;
    _nativeSpoolFailureStatus = null;
    _spoolDiagnostics.clear();
  }

  bool _snapshotsEquivalent(
    AutomaticStepTrackingSnapshot a,
    AutomaticStepTrackingSnapshot b,
  ) =>
      a.ownerUserId == b.ownerUserId &&
      a.activeDate == b.activeDate &&
      a.initialized == b.initialized &&
      a.isLoading == b.isLoading &&
      a.isBusy == b.isBusy &&
      a.isEnabled == b.isEnabled &&
      a.isListening == b.isListening &&
      a.isForeground == b.isForeground &&
      a.isBackgroundTrackingActive == b.isBackgroundTrackingActive &&
      a.capabilities.isSupported == b.capabilities.isSupported &&
      a.capabilities.hasStepCounter == b.capabilities.hasStepCounter &&
      a.capabilities.hasStepDetector == b.capabilities.hasStepDetector &&
      a.capabilities.preferredSensor == b.capabilities.preferredSensor &&
      a.permissionState == b.permissionState &&
      a.status == b.status &&
      a.activeSensor == b.activeSensor &&
      a.todaySteps == b.todaySteps &&
      a.isManualBaseline == b.isManualBaseline &&
      a.hasPendingSync == b.hasPendingSync &&
      a.isSyncing == b.isSyncing &&
      a.pendingSyncBatchCount == b.pendingSyncBatchCount &&
      a.syncStatus == b.syncStatus &&
      a.isNetworkAvailable == b.isNetworkAvailable &&
      a.hasSyncStorageIssue == b.hasSyncStorageIssue &&
      a.hasAuthoritativeSyncConflict == b.hasAuthoritativeSyncConflict &&
      a.syncActionRequiredReason == b.syncActionRequiredReason &&
      a.syncBlockedState == b.syncBlockedState &&
      a.nextSyncRetryAt == b.nextSyncRetryAt &&
      a.pendingPriorDayDate == b.pendingPriorDayDate &&
      a.pendingPriorDaySteps == b.pendingPriorDaySteps &&
      a.checkpointUpdatedAt == b.checkpointUpdatedAt &&
      a.lastSyncedUpdatedAt == b.lastSyncedUpdatedAt &&
      a.manualBaselineUpdatedAt == b.manualBaselineUpdatedAt &&
      a.errorMessage == b.errorMessage;

  void _updateSnapshot(AutomaticStepTrackingSnapshot next) {
    if (_disposed) return;
    _snapshot = next;
    _syncBackgroundNotificationIfActive(next);
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final owner = _ownerId;
    _ownerId = null;
    _ownerGeneration++;
    _syncCoordinator.setStateObserver(null);
    _metricsController?.removeListener(_handleMetricsChanged);
    _authController?.removeListener(_handleAuthChanged);
    _authController = null;
    _resetBackgroundSessionState();
    _resetOwnerSyncObservability();
    _clearOwnerActivityState();
    unawaited(_cancelConnectivitySubscription());
    unawaited(_stopSensorAndSubscription());
    if (owner != null) {
      unawaited(_stopBackgroundTrackingSafely(ownerUserId: owner));
    }
    _syncCoordinator.dispose();
    super.dispose();
  }
}

enum _SyncDrainTrigger {
  flush,
  appResumed,
  connectivityRestored,
  authSessionRestored,
  permissionReconciled,
}

@immutable
final class _BackgroundNotificationSyncKey {
  const _BackgroundNotificationSyncKey({
    required this.ownerUserId,
    required this.activeDateKey,
    required this.title,
    required this.body,
    this.displaySnapshot,
  });

  final String ownerUserId;
  final String activeDateKey;
  final String title;
  final String body;
  final StepNotificationDisplaySnapshot? displaySnapshot;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _BackgroundNotificationSyncKey &&
          other.ownerUserId == ownerUserId &&
          other.activeDateKey == activeDateKey &&
          other.title == title &&
          other.body == body &&
          other.displaySnapshot == displaySnapshot;

  @override
  int get hashCode =>
      Object.hash(ownerUserId, activeDateKey, title, body, displaySnapshot);
}

@immutable
final class _BackgroundReadinessWaitResult {
  const _BackgroundReadinessWaitResult._({
    required this.isReady,
    required this.cancelled,
    required this.timedOut,
    this.state,
  });

  const _BackgroundReadinessWaitResult.ready(BackgroundTrackingState state)
    : this._(isReady: true, cancelled: false, timedOut: false, state: state);

  const _BackgroundReadinessWaitResult.failed(BackgroundTrackingState state)
    : this._(isReady: false, cancelled: false, timedOut: false, state: state);

  const _BackgroundReadinessWaitResult.timedOut(BackgroundTrackingState state)
    : this._(isReady: false, cancelled: false, timedOut: true, state: state);

  const _BackgroundReadinessWaitResult.cancelled()
    : this._(isReady: false, cancelled: true, timedOut: false);

  final bool isReady;
  final bool cancelled;
  final bool timedOut;
  final BackgroundTrackingState? state;
}

const Object _sentinel = Object();
