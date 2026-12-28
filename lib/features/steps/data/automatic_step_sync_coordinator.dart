import 'dart:async';

import '../domain/daily_step_checkpoint.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import '../domain/step_checkpoint_store.dart';
import '../domain/step_tracking_models.dart';

/// Configurable throttling and debounce policy for automatic step sync.
final class AutomaticStepSyncPolicy {
  const AutomaticStepSyncPolicy({
    this.stepThreshold = defaultStepThreshold,
    this.debounceInterval = defaultDebounceInterval,
  }) : assert(stepThreshold >= 1, 'stepThreshold must be at least 1');

  static const int defaultStepThreshold = 25;
  static const Duration defaultDebounceInterval = Duration(seconds: 30);

  /// Minimum step delta since the last successful remote sync that triggers an
  /// immediate synchronization attempt.
  final int stepThreshold;

  /// Maximum duration a dirty local checkpoint waits before triggering a
  /// debounced synchronization attempt.
  final Duration debounceInterval;
}

/// Classification of an automatic step synchronization or reconciliation call.
enum StepSyncOutcome {
  synced,
  skippedUnchanged,
  deferredLocalOnly,
  reconciledManualAuthoritative,
  reconciledManualDeletion,
  reconciledRemoteDevice,
  reconciledRemoteDeletion,
  localSaveFailed,
  pendingPriorDaySync,
  failed,
  rejectedOwnerMismatch,
}

/// Structured result returned by [AutomaticStepSyncCoordinator] operations.
final class StepSyncResult {
  const StepSyncResult({
    required this.outcome,
    this.checkpoint,
    this.syncedRecord,
    this.failureKind,
  });

  final StepSyncOutcome outcome;
  final DailyStepCheckpoint? checkpoint;
  final DailyStepRecord? syncedRecord;
  final DailyStepsFailureKind? failureKind;

  bool get didSyncRemotely => outcome == StepSyncOutcome.synced;

  /// True when the local automatic baseline changed due to an authoritative
  /// manual edit, manual deletion, remote deletion, or remote device state and
  /// the caller's live [DailyStepAccumulator] should re-anchor from [checkpoint].
  bool get requiresAccumulatorReanchor =>
      outcome == StepSyncOutcome.reconciledManualAuthoritative ||
      outcome == StepSyncOutcome.reconciledManualDeletion ||
      outcome == StepSyncOutcome.reconciledRemoteDevice ||
      outcome == StepSyncOutcome.reconciledRemoteDeletion;
}

/// Explicit user-driven manual step mutation passed into
/// [AutomaticStepSyncCoordinator.reanchorFromManualMutation].
sealed class StepManualMutation {
  const StepManualMutation();
}

/// Authoritative manual create or edit persisted through [DailyStepsRepository].
final class StepManualSavedMutation extends StepManualMutation {
  const StepManualSavedMutation(this.record);

  final DailyStepRecord record;
}

/// Authoritative manual deletion for [calendarDate].
final class StepManualDeletedMutation extends StepManualMutation {
  StepManualDeletedMutation({
    required String ownerUserId,
    required DateTime calendarDate,
  }) : ownerUserId = stepsUuid(ownerUserId, 'owner_user_id'),
       calendarDate = stepsCalendarDate(calendarDate);

  final String ownerUserId;
  final DateTime calendarDate;
}

/// Coordinates owner-scoped local checkpoint persistence and serialized,
/// throttled Supabase synchronization for automatic step tracking.
///
/// ### Core guarantees
/// - Persists local checkpoints before treating synchronization as complete.
/// - Serializes remote writes so at most one automatic write is in flight.
/// - Writes automatic records exclusively with [StepRecordingSource.device].
/// - Preserves explicit manual saves and deletions as authoritative (never
///   applying a blind `max(local, remote)` overwrite over a newer manual edit).
/// - Bounds optimistic-concurrency conflict recovery to at most one retry.
/// - Isolates all state and storage by authenticated `ownerUserId`.
class AutomaticStepSyncCoordinator {
  AutomaticStepSyncCoordinator({
    required this._repository,
    required this._checkpointStore,
    this.policy = const AutomaticStepSyncPolicy(),
    DateTime Function()? clock,
    Timer Function(Duration, void Function())? timerFactory,
    this._onSyncResult,
  }) : _clock = clock ?? DateTime.now,
       _timerFactory = timerFactory ?? Timer.new {
    if (policy.stepThreshold < 1) {
      throw ArgumentError.value(
        policy.stepThreshold,
        'policy.stepThreshold',
        'Must be at least 1.',
      );
    }
    if (policy.debounceInterval.isNegative) {
      throw ArgumentError.value(
        policy.debounceInterval,
        'policy.debounceInterval',
        'Must not be negative.',
      );
    }
  }

  final DailyStepsRepository _repository;
  final StepCheckpointStore _checkpointStore;
  final AutomaticStepSyncPolicy policy;
  final DateTime Function() _clock;
  final Timer Function(Duration, void Function()) _timerFactory;
  final void Function(StepSyncResult result)? _onSyncResult;

  String? _attachedOwnerId;
  int _attachmentGeneration = 0;
  int _mutationVersion = 0;
  bool _lastMutationWasDeletion = false;
  DailyStepCheckpoint? _currentCheckpoint;
  DateTime? _dirtySince;
  Timer? _debounceTimer;
  Future<StepSyncResult>? _inFlightSync;
  bool _followUpRequested = false;

  String? get attachedOwnerId => _attachedOwnerId;
  DailyStepCheckpoint? get currentCheckpoint => _currentCheckpoint;
  bool get hasSyncInFlight => _inFlightSync != null;

  /// True when the active local checkpoint belongs to a calendar date earlier
  /// than [targetDate] and still has unsynchronized changes.
  bool hasUnsynchronizedPriorDay(DateTime targetDate) {
    final normalizedDate = stepsCalendarDate(targetDate);
    final existing = _currentCheckpoint;
    return existing != null &&
        existing.calendarDate.isBefore(normalizedDate) &&
        existing.pendingSync;
  }

  /// Attaches this coordinator to one authenticated account and loads that
  /// account's persisted local checkpoint.
  ///
  /// Clears in-memory state for any previously attached account without
  /// deleting persisted checkpoints belonging to other accounts.
  Future<StepCheckpointStoreResult<DailyStepCheckpoint?>> attachOwner(
    String ownerUserId,
  ) async {
    final String validatedOwner;
    try {
      validatedOwner = stepsUuid(ownerUserId, 'owner_user_id');
    } on DailyStepsValidationException {
      return const StepCheckpointStoreFailure(
        StepCheckpointStoreFailureKind.invalidOwner,
      );
    }

    _cancelDebounceTimer();
    final generation = ++_attachmentGeneration;
    _mutationVersion++;
    _lastMutationWasDeletion = false;
    _attachedOwnerId = validatedOwner;
    _currentCheckpoint = null;
    _dirtySince = null;
    _followUpRequested = false;

    final loaded = await _checkpointStore.load(ownerUserId: validatedOwner);
    if (_attachmentGeneration != generation ||
        !_isAttachedOwner(validatedOwner)) {
      return const StepCheckpointStoreSuccess(null);
    }

    if (loaded case StepCheckpointStoreSuccess<DailyStepCheckpoint?>(
      :final value,
    )) {
      _currentCheckpoint = value;
      if (value != null && value.pendingSync) {
        _dirtySince = value.updatedAt;
      }
    }
    return loaded;
  }

  /// Detaches the current owner and clears in-memory state without removing
  /// persisted checkpoints belonging to this or any other account.
  Future<void> detachOwner({bool flushPending = false}) async {
    final owner = _attachedOwnerId;
    if (flushPending && owner != null) {
      await flush(ownerUserId: owner);
    }
    _cancelDebounceTimer();
    _attachmentGeneration++;
    _mutationVersion++;
    _lastMutationWasDeletion = false;
    _attachedOwnerId = null;
    _currentCheckpoint = null;
    _dirtySince = null;
    _followUpRequested = false;
  }

  /// Records a new automatic accumulator snapshot locally and triggers or
  /// schedules remote synchronization according to [policy].
  Future<StepSyncResult> recordAutomaticUpdate({
    required String ownerUserId,
    required DailyStepAccumulatorState accumulatorState,
    bool forceFlush = false,
  }) async {
    if (!_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }

    final generation = _attachmentGeneration;
    final now = _clock();
    final existing = _currentCheckpoint;
    if (existing != null &&
        existing.calendarDate.isBefore(accumulatorState.calendarDate) &&
        existing.pendingSync) {
      return StepSyncResult(
        outcome: StepSyncOutcome.pendingPriorDaySync,
        checkpoint: existing,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }
    final sameDate =
        existing != null &&
        existing.calendarDate == accumulatorState.calendarDate;

    final lastSyncedSteps = sameDate ? existing.lastSyncedSteps : null;
    final lastSyncedRecordId = sameDate ? existing.lastSyncedRecordId : null;
    final lastSyncedUpdatedAt = sameDate ? existing.lastSyncedUpdatedAt : null;
    final manualBaselineUpdatedAt = sameDate
        ? existing.manualBaselineUpdatedAt
        : null;

    // Never create an unprompted 0-step device record before actual movement.
    final hasMeaningfulRemoteDelta = lastSyncedSteps == null
        ? accumulatorState.accumulatedSteps > 0
        : accumulatorState.accumulatedSteps != lastSyncedSteps;

    final nextCheckpoint = DailyStepCheckpoint.fromAccumulatorState(
      ownerUserId: _attachedOwnerId!,
      accumulatorState: accumulatorState,
      updatedAt: now,
      lastSyncedSteps: lastSyncedSteps,
      lastSyncedRecordId: lastSyncedRecordId,
      lastSyncedUpdatedAt: lastSyncedUpdatedAt,
      pendingSync: hasMeaningfulRemoteDelta,
      manualBaselineUpdatedAt: manualBaselineUpdatedAt,
    );

    final saveResult = await _checkpointStore.save(nextCheckpoint);
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (saveResult is StepCheckpointStoreFailure<void>) {
      return StepSyncResult(
        outcome: StepSyncOutcome.localSaveFailed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }

    _currentCheckpoint = nextCheckpoint;

    if (!nextCheckpoint.pendingSync) {
      _dirtySince = null;
      _cancelDebounceTimer();
      return StepSyncResult(
        outcome: StepSyncOutcome.skippedUnchanged,
        checkpoint: nextCheckpoint,
      );
    }

    _dirtySince ??= now;
    final deltaSinceSync = lastSyncedSteps == null
        ? nextCheckpoint.accumulatedSteps
        : (nextCheckpoint.accumulatedSteps - lastSyncedSteps).abs();
    final elapsedDirty = now.difference(_dirtySince!);
    final shouldSyncNow =
        forceFlush ||
        deltaSinceSync >= policy.stepThreshold ||
        elapsedDirty >= policy.debounceInterval;

    if (shouldSyncNow) {
      _cancelDebounceTimer();
      return _enqueueSync(
        ownerUserId: _attachedOwnerId!,
        generation: generation,
      );
    }

    _scheduleDebounceIfNeeded(
      ownerUserId: _attachedOwnerId!,
      generation: generation,
      now: now,
    );
    return StepSyncResult(
      outcome: StepSyncOutcome.deferredLocalOnly,
      checkpoint: nextCheckpoint,
    );
  }

  /// Immediately flushes any pending automatic checkpoint for [ownerUserId].
  ///
  /// Designed for explicit lifecycle calls (app pause, sign-out, day rollover)
  /// in Prompt 3.
  Future<StepSyncResult> flush({required String ownerUserId}) async {
    if (!_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }

    final generation = _attachmentGeneration;
    _cancelDebounceTimer();

    final current = _currentCheckpoint;
    if (current == null || !current.pendingSync) {
      if (_inFlightSync != null) {
        return _inFlightSync!;
      }
      return StepSyncResult(
        outcome: StepSyncOutcome.skippedUnchanged,
        checkpoint: current,
      );
    }

    return _enqueueSync(ownerUserId: _attachedOwnerId!, generation: generation);
  }

  /// Re-anchors local checkpoint state to an explicit manual create, edit, or
  /// delete so user corrections remain authoritative and stale automatic counts
  /// are never restored or duplicated.
  Future<StepSyncResult> reanchorFromManualMutation(
    StepManualMutation mutation,
  ) async {
    final String ownerId;
    switch (mutation) {
      case StepManualSavedMutation(:final record):
        ownerId = record.ownerUserId;
      case StepManualDeletedMutation(:final ownerUserId):
        ownerId = ownerUserId;
    }

    if (!_isAttachedOwner(ownerId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }

    final generation = _attachmentGeneration;
    _cancelDebounceTimer();
    _followUpRequested = false;
    _mutationVersion++;

    final now = _clock();
    final existingSensor =
        _currentCheckpoint?.sensorKind ?? StepSensorKind.none;

    final DailyStepCheckpoint reanchored;
    final StepSyncOutcome outcome;
    DailyStepRecord? authoritativeRecord;

    switch (mutation) {
      case StepManualSavedMutation(:final record):
        reanchored = DailyStepCheckpoint(
          ownerUserId: record.ownerUserId,
          calendarDate: record.calendarDate,
          accumulatedSteps: record.stepCount,
          sensorKind: existingSensor,
          lastCounterValue: null,
          lastEventTimestamp: null,
          lastElapsedRealtimeMs: null,
          updatedAt: now,
          lastSyncedSteps: record.stepCount,
          lastSyncedRecordId: record.id,
          lastSyncedUpdatedAt: record.updatedAt,
          pendingSync: false,
          isManualBaseline: true,
          manualBaselineUpdatedAt: record.updatedAt,
        );
        outcome = StepSyncOutcome.reconciledManualAuthoritative;
        authoritativeRecord = record;
      case StepManualDeletedMutation(:final ownerUserId, :final calendarDate):
        reanchored = DailyStepCheckpoint(
          ownerUserId: ownerUserId,
          calendarDate: calendarDate,
          accumulatedSteps: 0,
          sensorKind: existingSensor,
          lastCounterValue: null,
          lastEventTimestamp: null,
          lastElapsedRealtimeMs: null,
          updatedAt: now,
          lastSyncedSteps: null,
          lastSyncedRecordId: null,
          lastSyncedUpdatedAt: null,
          pendingSync: false,
          isManualBaseline: true,
          manualBaselineUpdatedAt: now,
        );
        outcome = StepSyncOutcome.reconciledManualDeletion;
        authoritativeRecord = null;
    }
    _lastMutationWasDeletion =
        outcome == StepSyncOutcome.reconciledManualDeletion;

    final saved = await _checkpointStore.save(reanchored);
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (saved is StepCheckpointStoreFailure<void>) {
      return StepSyncResult(
        outcome: StepSyncOutcome.localSaveFailed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }

    _currentCheckpoint = reanchored;
    _dirtySince = null;
    return StepSyncResult(
      outcome: outcome,
      checkpoint: reanchored,
      syncedRecord: authoritativeRecord,
    );
  }

  /// Cancels scheduled automatic sync timers and clears the hardware counter
  /// baseline while preserving today's accumulated total and sync metadata.
  ///
  /// Used when the user disables automatic tracking so steps walked while
  /// disabled are never added upon re-enabling, and existing remote records or
  /// manual step history remain untouched.
  Future<StepSyncResult> pauseAndClearCounterAnchor({
    required String ownerUserId,
  }) async {
    if (!_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }

    final generation = _attachmentGeneration;
    _cancelDebounceTimer();
    _followUpRequested = false;

    final existing = _currentCheckpoint;
    if (existing == null) {
      return const StepSyncResult(outcome: StepSyncOutcome.skippedUnchanged);
    }

    final paused = existing.copyWith(
      clearLastCounterValue: true,
      clearLastEventTimestamp: true,
      clearLastElapsedRealtimeMs: true,
      updatedAt: _clock(),
    );

    final saved = await _checkpointStore.save(paused);
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (saved is StepCheckpointStoreFailure<void>) {
      return StepSyncResult(
        outcome: StepSyncOutcome.localSaveFailed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }

    _currentCheckpoint = paused;
    return StepSyncResult(
      outcome: StepSyncOutcome.skippedUnchanged,
      checkpoint: paused,
    );
  }

  /// Releases timers and invalidates in-flight callbacks.
  void dispose() {
    _cancelDebounceTimer();
    _attachmentGeneration++;
    _mutationVersion++;
    _lastMutationWasDeletion = false;
    _attachedOwnerId = null;
    _currentCheckpoint = null;
    _dirtySince = null;
    _followUpRequested = false;
  }

  Future<StepSyncResult> _enqueueSync({
    required String ownerUserId,
    required int generation,
  }) async {
    if (_inFlightSync != null) {
      _followUpRequested = true;
      late StepSyncResult awaitedResult;
      while (_inFlightSync != null) {
        awaitedResult = await _inFlightSync!;
      }
      if (_attachmentGeneration != generation ||
          !_isAttachedOwner(ownerUserId)) {
        return const StepSyncResult(
          outcome: StepSyncOutcome.rejectedOwnerMismatch,
          failureKind: DailyStepsFailureKind.ownershipMismatch,
        );
      }
      final latest = _currentCheckpoint;
      if (latest == null || !latest.pendingSync) {
        return awaitedResult;
      }
      if (awaitedResult.outcome != StepSyncOutcome.synced) {
        return awaitedResult;
      }
    }

    late StepSyncResult lastResult;
    while (true) {
      _followUpRequested = false;
      final future = _executeSingleSync(
        ownerUserId: ownerUserId,
        generation: generation,
      );
      _inFlightSync = future;
      try {
        lastResult = await future;
      } finally {
        if (identical(_inFlightSync, future)) {
          _inFlightSync = null;
        }
      }

      final latest = _currentCheckpoint;
      final shouldRunFollowUp =
          _followUpRequested &&
          _attachmentGeneration == generation &&
          _isAttachedOwner(ownerUserId) &&
          latest != null &&
          latest.pendingSync &&
          lastResult.outcome == StepSyncOutcome.synced;
      if (!shouldRunFollowUp) {
        break;
      }
    }
    return lastResult;
  }

  Future<StepSyncResult> _executeSingleSync({
    required String ownerUserId,
    required int generation,
  }) async {
    final snapshot = _currentCheckpoint;
    final startMutationVersion = _mutationVersion;

    if (snapshot == null || !snapshot.pendingSync) {
      return StepSyncResult(
        outcome: StepSyncOutcome.skippedUnchanged,
        checkpoint: snapshot,
      );
    }

    if (snapshot.lastSyncedSteps != null &&
        snapshot.lastSyncedSteps == snapshot.accumulatedSteps) {
      final clean = snapshot.copyWith(pendingSync: false, updatedAt: _clock());
      final persisted = await _persistIfStillValid(
        ownerUserId: ownerUserId,
        generation: generation,
        startMutationVersion: startMutationVersion,
        checkpoint: clean,
      );
      if (persisted != _PersistStatus.saved) {
        return _nonSavedResult(persisted);
      }
      _dirtySince = null;
      return StepSyncResult(
        outcome: StepSyncOutcome.skippedUnchanged,
        checkpoint: clean,
      );
    }

    final DailyStepRecordDraft draft;
    try {
      draft = DailyStepRecordDraft(
        calendarDate: snapshot.calendarDate,
        stepCount: snapshot.accumulatedSteps,
        source: StepRecordingSource.device,
      );
    } on DailyStepsValidationException {
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.invalidData,
      );
    }

    final DailyStepsResult<DailyStepRecord> response;
    try {
      response = await _repository.saveForDate(
        draft,
        updateRecordId: snapshot.lastSyncedRecordId,
        expectedUpdatedAt: snapshot.lastSyncedUpdatedAt,
      );
    } on Object {
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.unexpected,
      );
    }

    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (_mutationVersion != startMutationVersion) {
      return _supersededManualResult();
    }

    switch (response) {
      case DailyStepsSuccess<DailyStepRecord>(:final value):
        return _completeSuccessfulSync(
          ownerUserId: ownerUserId,
          generation: generation,
          startMutationVersion: startMutationVersion,
          record: value,
        );
      case DailyStepsFailure<DailyStepRecord>(:final kind):
        if (kind == DailyStepsFailureKind.notFound &&
            snapshot.lastSyncedRecordId != null) {
          return _reconcileRemoteDeletion(
            ownerUserId: ownerUserId,
            generation: generation,
            startMutationVersion: startMutationVersion,
            calendarDate: snapshot.calendarDate,
          );
        }
        if (kind == DailyStepsFailureKind.conflict) {
          return _recoverFromConflict(
            ownerUserId: ownerUserId,
            generation: generation,
            startMutationVersion: startMutationVersion,
            snapshot: snapshot,
          );
        }
        return StepSyncResult(
          outcome: StepSyncOutcome.failed,
          checkpoint: _currentCheckpoint,
          failureKind: kind,
        );
    }
  }

  /// Bounded conflict recovery: fetches the latest remote row once, respects
  /// any newer explicit manual edit or deletion as authoritative, and retries
  /// a recoverable automatic conflict at most once.
  Future<StepSyncResult> _recoverFromConflict({
    required String ownerUserId,
    required int generation,
    required int startMutationVersion,
    required DailyStepCheckpoint snapshot,
  }) async {
    final DailyStepsResult<DailyStepRecord?> fetchResult;
    try {
      fetchResult = await _repository.getForDate(snapshot.calendarDate);
    } on Object {
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.unexpected,
      );
    }

    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (_mutationVersion != startMutationVersion) {
      return _supersededManualResult();
    }

    if (fetchResult case DailyStepsFailure<DailyStepRecord?>(:final kind)) {
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: kind,
      );
    }

    final remote = (fetchResult as DailyStepsSuccess<DailyStepRecord?>).value;

    if (remote == null) {
      if (snapshot.lastSyncedRecordId != null) {
        return _reconcileRemoteDeletion(
          ownerUserId: ownerUserId,
          generation: generation,
          startMutationVersion: startMutationVersion,
          calendarDate: snapshot.calendarDate,
        );
      }
      // Transient race where a row vanished before fetch; allow one bounded create retry.
      return _performSingleBoundedRetry(
        ownerUserId: ownerUserId,
        generation: generation,
        startMutationVersion: startMutationVersion,
        calendarDate: snapshot.calendarDate,
        targetSteps: _latestLocalStepsForDate(snapshot),
        updateRecordId: null,
        expectedUpdatedAt: null,
      );
    }

    if (remote.ownerUserId.toLowerCase() != ownerUserId.toLowerCase()) {
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }

    // 1. Authoritative manual record check: never overwrite a newer explicit
    // manual save merely because local automatic steps are larger.
    if (remote.source == StepRecordingSource.manual) {
      final isAlreadyAnchoredBaseline =
          snapshot.lastSyncedRecordId == remote.id &&
          snapshot.lastSyncedUpdatedAt != null &&
          snapshot.lastSyncedUpdatedAt!.isAtSameMomentAs(remote.updatedAt);

      if (!isAlreadyAnchoredBaseline) {
        return _adoptAuthoritativeManualRemote(
          ownerUserId: ownerUserId,
          generation: generation,
          startMutationVersion: startMutationVersion,
          remote: remote,
        );
      }

      final latestSteps = _latestLocalStepsForDate(snapshot);
      if (latestSteps == remote.stepCount) {
        return _completeSuccessfulSync(
          ownerUserId: ownerUserId,
          generation: generation,
          startMutationVersion: startMutationVersion,
          record: remote,
          preserveManualFlag: true,
        );
      }

      return _performSingleBoundedRetry(
        ownerUserId: ownerUserId,
        generation: generation,
        startMutationVersion: startMutationVersion,
        calendarDate: snapshot.calendarDate,
        targetSteps: latestSteps,
        updateRecordId: remote.id,
        expectedUpdatedAt: remote.updatedAt,
      );
    }

    // 2. External health integration records are not blindly overwritten by
    // automatic device sync; keep local pending and report conflict honestly.
    if (remote.source == StepRecordingSource.healthIntegration) {
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.conflict,
      );
    }

    // 3. Automatic (`device`) conflict: reconcile without duplicating increments.
    final latestSteps = _latestLocalStepsForDate(snapshot);
    if (remote.stepCount == latestSteps) {
      return _completeSuccessfulSync(
        ownerUserId: ownerUserId,
        generation: generation,
        startMutationVersion: startMutationVersion,
        record: remote,
      );
    }

    if (latestSteps > remote.stepCount) {
      return _performSingleBoundedRetry(
        ownerUserId: ownerUserId,
        generation: generation,
        startMutationVersion: startMutationVersion,
        calendarDate: snapshot.calendarDate,
        targetSteps: latestSteps,
        updateRecordId: remote.id,
        expectedUpdatedAt: remote.updatedAt,
      );
    }

    // Remote device count is already ahead of our local automatic checkpoint:
    // adopt remote as the synced device baseline and clear counter anchor so
    // future sensor deltas add cleanly on top without duplicating.
    return _adoptHigherRemoteDevice(
      ownerUserId: ownerUserId,
      generation: generation,
      startMutationVersion: startMutationVersion,
      remote: remote,
    );
  }

  Future<StepSyncResult> _performSingleBoundedRetry({
    required String ownerUserId,
    required int generation,
    required int startMutationVersion,
    required DateTime calendarDate,
    required int targetSteps,
    required String? updateRecordId,
    required DateTime? expectedUpdatedAt,
  }) async {
    final DailyStepRecordDraft retryDraft;
    try {
      retryDraft = DailyStepRecordDraft(
        calendarDate: calendarDate,
        stepCount: targetSteps,
        source: StepRecordingSource.device,
      );
    } on DailyStepsValidationException {
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.invalidData,
      );
    }

    final DailyStepsResult<DailyStepRecord> retryResponse;
    try {
      retryResponse = await _repository.saveForDate(
        retryDraft,
        updateRecordId: updateRecordId,
        expectedUpdatedAt: expectedUpdatedAt,
      );
    } on Object {
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.unexpected,
      );
    }

    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (_mutationVersion != startMutationVersion) {
      return _supersededManualResult();
    }

    return switch (retryResponse) {
      DailyStepsSuccess<DailyStepRecord>(:final value) =>
        _completeSuccessfulSync(
          ownerUserId: ownerUserId,
          generation: generation,
          startMutationVersion: startMutationVersion,
          record: value,
        ),
      DailyStepsFailure<DailyStepRecord>(:final kind) => StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: kind,
      ),
    };
  }

  Future<StepSyncResult> _completeSuccessfulSync({
    required String ownerUserId,
    required int generation,
    required int startMutationVersion,
    required DailyStepRecord record,
    bool preserveManualFlag = false,
  }) async {
    if (record.ownerUserId.toLowerCase() != ownerUserId.toLowerCase()) {
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }

    final latest = _currentCheckpoint;
    final stillDirty =
        latest != null &&
        latest.calendarDate == record.calendarDate &&
        latest.accumulatedSteps != record.stepCount;

    final updated =
        (latest != null && latest.calendarDate == record.calendarDate
                ? latest
                : DailyStepCheckpoint(
                    ownerUserId: ownerUserId,
                    calendarDate: record.calendarDate,
                    accumulatedSteps: record.stepCount,
                    sensorKind: latest?.sensorKind ?? StepSensorKind.none,
                    updatedAt: _clock(),
                    pendingSync: false,
                  ))
            .copyWith(
              updatedAt: _clock(),
              lastSyncedSteps: record.stepCount,
              lastSyncedRecordId: record.id,
              lastSyncedUpdatedAt: record.updatedAt,
              pendingSync: stillDirty,
              isManualBaseline: preserveManualFlag
                  ? (latest?.isManualBaseline ?? true)
                  : false,
            );

    final persisted = await _persistIfStillValid(
      ownerUserId: ownerUserId,
      generation: generation,
      startMutationVersion: startMutationVersion,
      checkpoint: updated,
    );
    if (persisted != _PersistStatus.saved) {
      return _nonSavedResult(persisted, syncedRecord: record);
    }

    if (!stillDirty) {
      _dirtySince = null;
    }
    return StepSyncResult(
      outcome: StepSyncOutcome.synced,
      checkpoint: updated,
      syncedRecord: record,
    );
  }

  Future<StepSyncResult> _adoptAuthoritativeManualRemote({
    required String ownerUserId,
    required int generation,
    required int startMutationVersion,
    required DailyStepRecord remote,
  }) async {
    final reanchored = DailyStepCheckpoint(
      ownerUserId: ownerUserId,
      calendarDate: remote.calendarDate,
      accumulatedSteps: remote.stepCount,
      sensorKind: _currentCheckpoint?.sensorKind ?? StepSensorKind.none,
      lastCounterValue: null,
      lastEventTimestamp: null,
      lastElapsedRealtimeMs: null,
      updatedAt: _clock(),
      lastSyncedSteps: remote.stepCount,
      lastSyncedRecordId: remote.id,
      lastSyncedUpdatedAt: remote.updatedAt,
      pendingSync: false,
      isManualBaseline: true,
      manualBaselineUpdatedAt: remote.updatedAt,
    );

    final persisted = await _persistIfStillValid(
      ownerUserId: ownerUserId,
      generation: generation,
      startMutationVersion: startMutationVersion,
      checkpoint: reanchored,
    );
    if (persisted != _PersistStatus.saved) {
      return _nonSavedResult(persisted, syncedRecord: remote);
    }

    _dirtySince = null;
    return StepSyncResult(
      outcome: StepSyncOutcome.reconciledManualAuthoritative,
      checkpoint: reanchored,
      syncedRecord: remote,
    );
  }

  Future<StepSyncResult> _adoptHigherRemoteDevice({
    required String ownerUserId,
    required int generation,
    required int startMutationVersion,
    required DailyStepRecord remote,
  }) async {
    final reanchored = DailyStepCheckpoint(
      ownerUserId: ownerUserId,
      calendarDate: remote.calendarDate,
      accumulatedSteps: remote.stepCount,
      sensorKind: _currentCheckpoint?.sensorKind ?? StepSensorKind.none,
      lastCounterValue: null,
      lastEventTimestamp: null,
      lastElapsedRealtimeMs: null,
      updatedAt: _clock(),
      lastSyncedSteps: remote.stepCount,
      lastSyncedRecordId: remote.id,
      lastSyncedUpdatedAt: remote.updatedAt,
      pendingSync: false,
      isManualBaseline: false,
      manualBaselineUpdatedAt: null,
    );

    final persisted = await _persistIfStillValid(
      ownerUserId: ownerUserId,
      generation: generation,
      startMutationVersion: startMutationVersion,
      checkpoint: reanchored,
    );
    if (persisted != _PersistStatus.saved) {
      return _nonSavedResult(persisted, syncedRecord: remote);
    }

    _dirtySince = null;
    return StepSyncResult(
      outcome: StepSyncOutcome.reconciledRemoteDevice,
      checkpoint: reanchored,
      syncedRecord: remote,
    );
  }

  Future<StepSyncResult> _reconcileRemoteDeletion({
    required String ownerUserId,
    required int generation,
    required int startMutationVersion,
    required DateTime calendarDate,
  }) async {
    final now = _clock();
    final resetCheckpoint = DailyStepCheckpoint(
      ownerUserId: ownerUserId,
      calendarDate: calendarDate,
      accumulatedSteps: 0,
      sensorKind: _currentCheckpoint?.sensorKind ?? StepSensorKind.none,
      lastCounterValue: null,
      lastEventTimestamp: null,
      lastElapsedRealtimeMs: null,
      updatedAt: now,
      lastSyncedSteps: null,
      lastSyncedRecordId: null,
      lastSyncedUpdatedAt: null,
      pendingSync: false,
      isManualBaseline: true,
      manualBaselineUpdatedAt: now,
    );

    final persisted = await _persistIfStillValid(
      ownerUserId: ownerUserId,
      generation: generation,
      startMutationVersion: startMutationVersion,
      checkpoint: resetCheckpoint,
    );
    if (persisted != _PersistStatus.saved) {
      return _nonSavedResult(persisted);
    }

    _dirtySince = null;
    return StepSyncResult(
      outcome: StepSyncOutcome.reconciledRemoteDeletion,
      checkpoint: resetCheckpoint,
    );
  }

  Future<_PersistStatus> _persistIfStillValid({
    required String ownerUserId,
    required int generation,
    required int startMutationVersion,
    required DailyStepCheckpoint checkpoint,
  }) async {
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return _PersistStatus.ownerChanged;
    }
    if (_mutationVersion != startMutationVersion) {
      return _PersistStatus.supersededByManual;
    }
    final saved = await _checkpointStore.save(checkpoint);
    if (saved is StepCheckpointStoreFailure<void>) {
      return _PersistStatus.storageFailed;
    }
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return _PersistStatus.ownerChanged;
    }
    if (_mutationVersion != startMutationVersion) {
      return _PersistStatus.supersededByManual;
    }
    _currentCheckpoint = checkpoint;
    return _PersistStatus.saved;
  }

  StepSyncResult _nonSavedResult(
    _PersistStatus status, {
    DailyStepRecord? syncedRecord,
  }) => switch (status) {
    _PersistStatus.ownerChanged => const StepSyncResult(
      outcome: StepSyncOutcome.rejectedOwnerMismatch,
      failureKind: DailyStepsFailureKind.ownershipMismatch,
    ),
    _PersistStatus.supersededByManual => _supersededManualResult(),
    _PersistStatus.storageFailed || _PersistStatus.saved => StepSyncResult(
      outcome: StepSyncOutcome.localSaveFailed,
      checkpoint: _currentCheckpoint,
      syncedRecord: syncedRecord,
      failureKind: DailyStepsFailureKind.unavailable,
    ),
  };

  StepSyncResult _supersededManualResult() => StepSyncResult(
    outcome: _lastMutationWasDeletion
        ? StepSyncOutcome.reconciledManualDeletion
        : StepSyncOutcome.reconciledManualAuthoritative,
    checkpoint: _currentCheckpoint,
  );

  int _latestLocalStepsForDate(DailyStepCheckpoint fallback) {
    final latest = _currentCheckpoint;
    if (latest != null && latest.calendarDate == fallback.calendarDate) {
      return latest.accumulatedSteps;
    }
    return fallback.accumulatedSteps;
  }

  void _scheduleDebounceIfNeeded({
    required String ownerUserId,
    required int generation,
    required DateTime now,
  }) {
    if (_debounceTimer != null) return;
    final dirtySince = _dirtySince ?? now;
    final elapsed = now.difference(dirtySince);
    final remaining = policy.debounceInterval - elapsed;
    final delay = remaining.isNegative ? Duration.zero : remaining;
    _debounceTimer = _timerFactory(delay, () {
      _debounceTimer = null;
      unawaited(
        _onDebounceFired(ownerUserId: ownerUserId, generation: generation),
      );
    });
  }

  Future<void> _onDebounceFired({
    required String ownerUserId,
    required int generation,
  }) async {
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return;
    }
    final current = _currentCheckpoint;
    if (current == null || !current.pendingSync) return;
    final result = await _enqueueSync(
      ownerUserId: ownerUserId,
      generation: generation,
    );
    if (_attachmentGeneration == generation && _isAttachedOwner(ownerUserId)) {
      _onSyncResult?.call(result);
    }
  }

  void _cancelDebounceTimer() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
  }

  bool _isAttachedOwner(String ownerUserId) {
    final attached = _attachedOwnerId;
    return attached != null &&
        attached.toLowerCase() == ownerUserId.trim().toLowerCase();
  }
}

enum _PersistStatus { saved, ownerChanged, supersededByManual, storageFailed }
