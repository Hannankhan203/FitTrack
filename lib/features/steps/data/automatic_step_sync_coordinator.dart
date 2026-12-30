import 'dart:async';

import '../domain/daily_step_checkpoint.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import '../domain/pending_step_sync_batch.dart';
import '../domain/step_checkpoint_store.dart';
import '../domain/step_sync_diagnostics.dart';
import '../domain/step_sync_queue_store.dart';
import '../domain/step_sync_retry_policy.dart';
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
    this._reanchorActiveCheckpoint,
  });

  final StepSyncOutcome outcome;
  final DailyStepCheckpoint? checkpoint;
  final DailyStepRecord? syncedRecord;
  final DailyStepsFailureKind? failureKind;
  final bool? _reanchorActiveCheckpoint;

  bool get didSyncRemotely => outcome == StepSyncOutcome.synced;

  /// True when the active day's local automatic baseline changed due to an
  /// authoritative manual edit, manual deletion, remote deletion, or remote
  /// device state and the caller's live [DailyStepAccumulator] should
  /// re-anchor from [checkpoint].
  ///
  /// Returns `false` for historical queued batch reconciliations that left
  /// today's active checkpoint untouched.
  bool get requiresAccumulatorReanchor =>
      _reanchorActiveCheckpoint ??
      (outcome == StepSyncOutcome.reconciledManualAuthoritative ||
          outcome == StepSyncOutcome.reconciledManualDeletion ||
          outcome == StepSyncOutcome.reconciledRemoteDevice ||
          outcome == StepSyncOutcome.reconciledRemoteDeletion);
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
    this._syncQueueStore,
    this.policy = const AutomaticStepSyncPolicy(),
    this.retryPolicy = const StepSyncRetryPolicy(),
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
    if (retryPolicy.backoffSchedule.isEmpty) {
      throw ArgumentError.value(
        retryPolicy.backoffSchedule,
        'retryPolicy.backoffSchedule',
        'Must not be empty.',
      );
    }
    for (final delay in retryPolicy.backoffSchedule) {
      if (delay.isNegative) {
        throw ArgumentError.value(
          delay,
          'retryPolicy.backoffSchedule',
          'Backoff delays must not be negative.',
        );
      }
    }
  }

  final DailyStepsRepository _repository;
  final StepCheckpointStore _checkpointStore;
  final StepSyncQueueStore? _syncQueueStore;
  final AutomaticStepSyncPolicy policy;
  final StepSyncRetryPolicy retryPolicy;
  final DateTime Function() _clock;
  final Timer Function(Duration, void Function()) _timerFactory;
  final void Function(StepSyncResult result)? _onSyncResult;

  String? _attachedOwnerId;
  int _attachmentGeneration = 0;
  int _mutationVersion = 0;
  bool _lastMutationWasDeletion = false;
  final Map<String, int> _dateMutationVersions = <String, int>{};
  final Map<String, bool> _dateLastMutationWasDeletion = <String, bool>{};
  DailyStepCheckpoint? _currentCheckpoint;
  List<PendingStepSyncBatch> _pendingBatches = const <PendingStepSyncBatch>[];
  DateTime? _inFlightBatchDate;
  String? _inFlightBatchId;
  DateTime? _dirtySince;
  Timer? _debounceTimer;
  Timer? _retryTimer;
  DateTime? _scheduledRetryAt;
  bool _authSessionConfirmedForRetry = false;
  bool _permissionReconciledForRetry = false;
  Future<StepSyncResult>? _inFlightSync;
  bool _isSyncing = false;
  bool _followUpRequested = false;
  bool _followUpIgnoreRetrySchedule = false;
  StepSyncQueueStoreFailureKind? _queueHealthFailure;
  final StepSyncDiagnosticsBuffer _diagnostics = StepSyncDiagnosticsBuffer();
  void Function(StepSyncResult? result)? _stateObserver;

  String? get attachedOwnerId => _attachedOwnerId;
  DailyStepCheckpoint? get currentCheckpoint => _currentCheckpoint;
  bool get hasSyncInFlight => _inFlightSync != null;
  bool get isSyncing => _isSyncing;
  bool get hasDurableQueue => _syncQueueStore != null;
  List<PendingStepSyncBatch> get pendingBatches => _pendingBatches;
  int get pendingBatchCount => _pendingBatches.length;
  bool get hasPendingQueuedBatches => _pendingBatches.isNotEmpty;
  DateTime? get inFlightBatchDate => _inFlightBatchDate;
  String? get inFlightBatchId => _inFlightBatchId;
  bool get hasScheduledRetry => _retryTimer != null;
  DateTime? get nextScheduledRetryAt => _scheduledRetryAt;
  StepSyncQueueStoreFailureKind? get queueHealthFailure => _queueHealthFailure;
  bool get hasQueueStorageIssue => _queueHealthFailure != null;
  List<StepSyncDiagnosticEntry> get diagnostics => _diagnostics.entries;

  /// Registers or clears a lightweight state observer invoked when upload
  /// activity starts/finishes, retry scheduling updates, or queue storage
  /// health changes.
  void setStateObserver(void Function(StepSyncResult? result)? observer) {
    _stateObserver = observer;
  }

  /// True when one or more queued batches are held in an authoritative
  /// conflict state (such as a remote `health_integration` record) and remain
  /// unsynchronized without automatic retry spinning.
  bool get hasAuthoritativeConflict => _pendingBatches.any(
    (batch) => batch.lastFailureKind == DailyStepsFailureKind.conflict,
  );

  /// True when queued synchronization is paused after an authentication
  /// failure (`unauthenticated`) and is waiting for authenticated session
  /// restoration rather than running a backoff timer.
  bool get isWaitingForAuthSession =>
      !_authSessionConfirmedForRetry &&
      _pendingBatches.any(
        (batch) =>
            batch.lastFailureKind == DailyStepsFailureKind.unauthenticated,
      );

  /// True when one or more queued batches are blocked by a permission or
  /// ownership failure and require explicit reconciliation before retrying.
  bool get hasPermissionOrOwnershipBlock =>
      !_permissionReconciledForRetry &&
      _pendingBatches.any(
        (batch) =>
            batch.lastFailureKind == DailyStepsFailureKind.permissionDenied ||
            batch.lastFailureKind == DailyStepsFailureKind.ownershipMismatch,
      );

  /// True when one or more queued batches are preserved in a permanent
  /// invalid-data blocked state for diagnosis or explicit recovery.
  bool get hasPermanentInvalidDataBlock => _pendingBatches.any(
    (batch) => batch.lastFailureKind == DailyStepsFailureKind.invalidData,
  );

  /// Diagnosable non-transient blocked batches currently preserved in the
  /// owner's durable queue, ordered chronologically.
  List<StepSyncBlockedState> get blockedBatches {
    final blocked = <StepSyncBlockedState>[];
    for (final batch in _pendingBatches) {
      final state = StepSyncRetryPolicy.blockedStateForBatch(batch);
      if (state == null) continue;
      if (state.failureClass == StepSyncFailureClass.authentication &&
          _authSessionConfirmedForRetry) {
        continue;
      }
      if (state.failureClass == StepSyncFailureClass.permissionOrOwnership &&
          _permissionReconciledForRetry) {
        continue;
      }
      blocked.add(state);
    }
    return List<StepSyncBlockedState>.unmodifiable(blocked);
  }

  /// Earliest diagnosable blocked synchronization state for the attached
  /// owner, or `null` when no pending batch is blocked.
  StepSyncBlockedState? get blockedState {
    final all = blockedBatches;
    return all.isEmpty ? null : all.first;
  }

  /// True when at least one pending batch is in a non-transient blocked state.
  bool get hasBlockedBatches => blockedBatches.isNotEmpty;

  /// True when the durable pending-sync queue holds a batch for [date].
  bool hasPendingBatchForDate(DateTime date) {
    final normalized = stepsCalendarDate(date);
    return _pendingBatches.any((batch) => batch.calendarDate == normalized);
  }

  /// True when either the active checkpoint or the durable queue has
  /// unsynchronized work for [date].
  bool hasPendingWorkFor(DateTime date) {
    final normalized = stepsCalendarDate(date);
    final checkpoint = _currentCheckpoint;
    return (checkpoint != null &&
            checkpoint.calendarDate == normalized &&
            checkpoint.pendingSync) ||
        hasPendingBatchForDate(normalized);
  }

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
  /// account's persisted local checkpoint and durable pending-sync queue.
  ///
  /// Clears in-memory state for any previously attached account without
  /// deleting persisted checkpoints or queues belonging to other accounts.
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
    _cancelRetryTimer();
    final generation = ++_attachmentGeneration;
    _mutationVersion++;
    _lastMutationWasDeletion = false;
    _dateMutationVersions.clear();
    _dateLastMutationWasDeletion.clear();
    _attachedOwnerId = validatedOwner;
    _currentCheckpoint = null;
    _pendingBatches = const <PendingStepSyncBatch>[];
    _inFlightBatchDate = null;
    _inFlightBatchId = null;
    _dirtySince = null;
    _authSessionConfirmedForRetry = true;
    _permissionReconciledForRetry = false;
    _followUpRequested = false;
    _followUpIgnoreRetrySchedule = false;
    _isSyncing = false;
    _queueHealthFailure = null;
    _diagnostics.clear();

    final loaded = await _checkpointStore.load(ownerUserId: validatedOwner);
    if (_attachmentGeneration != generation ||
        !_isAttachedOwner(validatedOwner)) {
      return const StepCheckpointStoreSuccess(null);
    }

    switch (loaded) {
      case StepCheckpointStoreSuccess<DailyStepCheckpoint?>(:final value):
        _currentCheckpoint = value;
        if (value != null && value.pendingSync) {
          _dirtySince = value.updatedAt;
        }
      case StepCheckpointStoreFailure<DailyStepCheckpoint?>(:final kind):
        _recordDiagnostic(
          category:
              StepSyncDiagnosticCategory.localCheckpointPersistenceFailure,
          code: 'checkpoint_load_${kind.name}',
        );
    }

    final queueStore = _syncQueueStore;
    if (queueStore != null) {
      final loadedQueue = await queueStore.load(ownerUserId: validatedOwner);
      if (_attachmentGeneration != generation ||
          !_isAttachedOwner(validatedOwner)) {
        return const StepCheckpointStoreSuccess(null);
      }
      switch (loadedQueue) {
        case StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>(
          :final value,
        ):
          _queueHealthFailure = null;
          _pendingBatches = value;
        case StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>(:final kind):
          // Never silently convert corrupt or unreadable durable queue storage
          // into an empty synced state; preserve the storage health failure.
          _pendingBatches = const <PendingStepSyncBatch>[];
          _recordQueueStoreFailure(kind, operation: 'load');
      }
      _recalculateRetrySchedule(
        ownerUserId: validatedOwner,
        generation: generation,
      );
    }

    return loaded;
  }

  /// Detaches the current owner and clears in-memory state without removing
  /// persisted checkpoints or durable queues belonging to this or any other
  /// account.
  Future<void> detachOwner({bool flushPending = false}) async {
    final owner = _attachedOwnerId;
    if (flushPending && owner != null) {
      await flush(ownerUserId: owner);
    }
    _cancelDebounceTimer();
    _cancelRetryTimer();
    _attachmentGeneration++;
    _mutationVersion++;
    _lastMutationWasDeletion = false;
    _dateMutationVersions.clear();
    _dateLastMutationWasDeletion.clear();
    _attachedOwnerId = null;
    _currentCheckpoint = null;
    _pendingBatches = const <PendingStepSyncBatch>[];
    _inFlightBatchDate = null;
    _inFlightBatchId = null;
    _dirtySince = null;
    _authSessionConfirmedForRetry = false;
    _permissionReconciledForRetry = false;
    _followUpRequested = false;
    _followUpIgnoreRetrySchedule = false;
    _isSyncing = false;
    _queueHealthFailure = null;
    _diagnostics.clear();
  }

  /// Durably moves an unsynchronized prior-day active checkpoint into the
  /// owner's pending-sync queue so tracking can continue for [targetDate]
  /// while offline.
  ///
  /// The active checkpoint is cleared ONLY AFTER durable queue persistence
  /// succeeds. If no durable queue is configured or persistence fails, the
  /// prior-day checkpoint remains untouched and [StepSyncOutcome.pendingPriorDaySync]
  /// is returned.
  Future<StepSyncResult> rolloverPriorDayToQueue({
    required String ownerUserId,
    required DateTime targetDate,
  }) async {
    if (!_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }

    final normalizedTarget = stepsCalendarDate(targetDate);
    final existing = _currentCheckpoint;
    if (existing == null ||
        !existing.calendarDate.isBefore(normalizedTarget) ||
        !existing.pendingSync) {
      return StepSyncResult(
        outcome: StepSyncOutcome.skippedUnchanged,
        checkpoint: existing,
      );
    }

    final queueStore = _syncQueueStore;
    if (queueStore == null) {
      return StepSyncResult(
        outcome: StepSyncOutcome.pendingPriorDaySync,
        checkpoint: existing,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }

    final generation = _attachmentGeneration;
    _cancelDebounceTimer();

    final PendingStepSyncBatch priorBatch;
    try {
      priorBatch = PendingStepSyncBatch.fromCheckpoint(
        existing,
        queuedAt: _clock(),
      );
    } on DailyStepsValidationException {
      return StepSyncResult(
        outcome: StepSyncOutcome.pendingPriorDaySync,
        checkpoint: existing,
        failureKind: DailyStepsFailureKind.invalidData,
      );
    }

    final enqueued = await queueStore.enqueueOrCoalesce(batch: priorBatch);
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (enqueued case StepSyncQueueStoreFailure<PendingStepSyncBatch>(
      :final kind,
    )) {
      _recordQueueStoreFailure(
        kind,
        operation: 'rollover_enqueue',
        calendarDate: existing.calendarDate,
      );
      _notifyStateObserver(null);
      return StepSyncResult(
        outcome: StepSyncOutcome.pendingPriorDaySync,
        checkpoint: existing,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }

    _queueHealthFailure = null;
    final persistedBatch =
        (enqueued as StepSyncQueueStoreSuccess<PendingStepSyncBatch>).value;
    _upsertInMemoryBatch(persistedBatch);

    final cleared = await _checkpointStore.clear(
      ownerUserId: _attachedOwnerId!,
    );
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (cleared case StepCheckpointStoreFailure<void>(:final kind)) {
      _recordDiagnostic(
        category: StepSyncDiagnosticCategory.localCheckpointPersistenceFailure,
        code: 'checkpoint_clear_${kind.name}',
        calendarDate: existing.calendarDate,
      );
      return StepSyncResult(
        outcome: StepSyncOutcome.pendingPriorDaySync,
        checkpoint: existing,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }

    _currentCheckpoint = null;
    _dirtySince = null;
    _recalculateRetrySchedule(
      ownerUserId: _attachedOwnerId!,
      generation: generation,
    );
    return const StepSyncResult(outcome: StepSyncOutcome.deferredLocalOnly);
  }

  /// Records a new automatic accumulator snapshot locally and triggers or
  /// schedules remote synchronization according to [policy].
  ///
  /// When [allowRemoteSync] is `false`, persists durable queue and checkpoint
  /// state locally without scheduling timers or invoking remote repository
  /// writes (used during sign-out/account-switch spool handoff).
  Future<StepSyncResult> recordAutomaticUpdate({
    required String ownerUserId,
    required DailyStepAccumulatorState accumulatorState,
    bool forceFlush = false,
    bool allowRemoteSync = true,
    int? appliedSpoolSequence,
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
    final queueStore = _syncQueueStore;

    if (existing != null &&
        existing.calendarDate.isBefore(accumulatorState.calendarDate) &&
        existing.pendingSync) {
      if (queueStore == null) {
        return StepSyncResult(
          outcome: StepSyncOutcome.pendingPriorDaySync,
          checkpoint: existing,
          failureKind: DailyStepsFailureKind.unavailable,
        );
      }

      final PendingStepSyncBatch priorBatch;
      try {
        priorBatch = PendingStepSyncBatch.fromCheckpoint(
          existing,
          queuedAt: now,
        );
      } on DailyStepsValidationException {
        return StepSyncResult(
          outcome: StepSyncOutcome.pendingPriorDaySync,
          checkpoint: existing,
          failureKind: DailyStepsFailureKind.invalidData,
        );
      }

      final enqueuedPrior = await queueStore.enqueueOrCoalesce(
        batch: priorBatch,
      );
      if (_attachmentGeneration != generation ||
          !_isAttachedOwner(ownerUserId)) {
        return const StepSyncResult(
          outcome: StepSyncOutcome.rejectedOwnerMismatch,
          failureKind: DailyStepsFailureKind.ownershipMismatch,
        );
      }
      if (enqueuedPrior case StepSyncQueueStoreFailure<PendingStepSyncBatch>(
        :final kind,
      )) {
        _recordQueueStoreFailure(
          kind,
          operation: 'record_rollover_enqueue',
          calendarDate: existing.calendarDate,
        );
        _notifyStateObserver(null);
        return StepSyncResult(
          outcome: StepSyncOutcome.pendingPriorDaySync,
          checkpoint: existing,
          failureKind: DailyStepsFailureKind.unavailable,
        );
      }
      _queueHealthFailure = null;
      _upsertInMemoryBatch(
        (enqueuedPrior as StepSyncQueueStoreSuccess<PendingStepSyncBatch>)
            .value,
      );
    }

    final sameDate =
        existing != null &&
        existing.calendarDate == accumulatorState.calendarDate;
    final existingQueuedForTarget = sameDate
        ? null
        : _findQueuedBatch(accumulatorState.calendarDate);

    final lastSyncedSteps = sameDate
        ? existing.lastSyncedSteps
        : existingQueuedForTarget?.lastSyncedSteps;
    final lastSyncedRecordId = sameDate
        ? existing.lastSyncedRecordId
        : existingQueuedForTarget?.lastSyncedRecordId;
    final lastSyncedUpdatedAt = sameDate
        ? existing.lastSyncedUpdatedAt
        : existingQueuedForTarget?.lastSyncedUpdatedAt;
    final manualBaselineUpdatedAt = sameDate
        ? existing.manualBaselineUpdatedAt
        : existingQueuedForTarget?.manualBaselineUpdatedAt;

    // Never create an unprompted 0-step device record before actual movement.
    final hasMeaningfulRemoteDelta = lastSyncedSteps == null
        ? accumulatorState.accumulatedSteps > 0
        : accumulatorState.accumulatedSteps != lastSyncedSteps;

    final existingSpoolSeq = existing?.lastAppliedSpoolSequence;
    final nextAppliedSpoolSequence = appliedSpoolSequence == null
        ? existingSpoolSeq
        : (existingSpoolSeq == null || appliedSpoolSequence > existingSpoolSeq
              ? appliedSpoolSequence
              : existingSpoolSeq);

    final nextCheckpoint = DailyStepCheckpoint.fromAccumulatorState(
      ownerUserId: _attachedOwnerId!,
      accumulatorState: accumulatorState,
      updatedAt: now,
      lastSyncedSteps: lastSyncedSteps,
      lastSyncedRecordId: lastSyncedRecordId,
      lastSyncedUpdatedAt: lastSyncedUpdatedAt,
      pendingSync: hasMeaningfulRemoteDelta,
      manualBaselineUpdatedAt: manualBaselineUpdatedAt,
      lastAppliedSpoolSequence: nextAppliedSpoolSequence,
    );

    if (queueStore != null && nextCheckpoint.pendingSync) {
      final PendingStepSyncBatch targetBatch;
      try {
        targetBatch = PendingStepSyncBatch.fromCheckpoint(
          nextCheckpoint,
          queuedAt: now,
        );
      } on DailyStepsValidationException {
        return StepSyncResult(
          outcome: StepSyncOutcome.localSaveFailed,
          checkpoint: _currentCheckpoint,
          failureKind: DailyStepsFailureKind.invalidData,
        );
      }

      final enqueuedCurrent = await queueStore.enqueueOrCoalesce(
        batch: targetBatch,
      );
      if (_attachmentGeneration != generation ||
          !_isAttachedOwner(ownerUserId)) {
        return const StepSyncResult(
          outcome: StepSyncOutcome.rejectedOwnerMismatch,
          failureKind: DailyStepsFailureKind.ownershipMismatch,
        );
      }
      if (enqueuedCurrent case StepSyncQueueStoreFailure<PendingStepSyncBatch>(
        :final kind,
      )) {
        _recordQueueStoreFailure(
          kind,
          operation: 'record_enqueue',
          calendarDate: nextCheckpoint.calendarDate,
        );
        _notifyStateObserver(null);
        return StepSyncResult(
          outcome: StepSyncOutcome.localSaveFailed,
          checkpoint: _currentCheckpoint,
          failureKind: DailyStepsFailureKind.unavailable,
        );
      }
      _queueHealthFailure = null;
      _upsertInMemoryBatch(
        (enqueuedCurrent as StepSyncQueueStoreSuccess<PendingStepSyncBatch>)
            .value,
      );
    }

    final saveResult = await _checkpointStore.save(nextCheckpoint);
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (saveResult case StepCheckpointStoreFailure<void>(:final kind)) {
      _recordDiagnostic(
        category: StepSyncDiagnosticCategory.localCheckpointPersistenceFailure,
        code: 'checkpoint_save_${kind.name}',
        calendarDate: nextCheckpoint.calendarDate,
      );
      return StepSyncResult(
        outcome: StepSyncOutcome.localSaveFailed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }

    _currentCheckpoint = nextCheckpoint;

    if (!nextCheckpoint.pendingSync) {
      _dirtySince = null;
      if (forceFlush && queueStore != null && _pendingBatches.isNotEmpty) {
        _cancelDebounceTimer();
        return _enqueueSync(
          ownerUserId: _attachedOwnerId!,
          generation: generation,
          respectRetrySchedule: true,
        );
      }
      if (_pendingBatches.isEmpty) {
        _cancelDebounceTimer();
      }
      _recalculateRetrySchedule(
        ownerUserId: _attachedOwnerId!,
        generation: generation,
      );
      return StepSyncResult(
        outcome: StepSyncOutcome.skippedUnchanged,
        checkpoint: nextCheckpoint,
      );
    }

    if (!allowRemoteSync) {
      _cancelDebounceTimer();
      _cancelRetryTimer();
      _dirtySince ??= now;
      return StepSyncResult(
        outcome: StepSyncOutcome.deferredLocalOnly,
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
        respectRetrySchedule: true,
      );
    }

    _scheduleDebounceIfNeeded(
      ownerUserId: _attachedOwnerId!,
      generation: generation,
      now: now,
    );
    _recalculateRetrySchedule(
      ownerUserId: _attachedOwnerId!,
      generation: generation,
    );
    return StepSyncResult(
      outcome: StepSyncOutcome.deferredLocalOnly,
      checkpoint: nextCheckpoint,
    );
  }

  /// Synchronizes any eligible pending automatic checkpoint and durable queued
  /// batches for [ownerUserId] in chronological order while respecting
  /// persisted retry backoff and non-transient blocked states.
  Future<StepSyncResult> flush({
    required String ownerUserId,
    bool respectRetrySchedule = true,
  }) async {
    if (!_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }

    final generation = _attachmentGeneration;
    _cancelDebounceTimer();

    final current = _currentCheckpoint;
    final queueStore = _syncQueueStore;

    if (queueStore != null) {
      if (current != null && current.pendingSync) {
        final ensured = await _ensureCheckpointInQueue(
          ownerUserId: _attachedOwnerId!,
          generation: generation,
          checkpoint: current,
        );
        if (ensured != null) {
          return ensured;
        }
      }
      if (_pendingBatches.isEmpty) {
        if (_inFlightSync != null) {
          return _inFlightSync!;
        }
        _cancelRetryTimer();
        return StepSyncResult(
          outcome: StepSyncOutcome.skippedUnchanged,
          checkpoint: current,
        );
      }
      return _enqueueSync(
        ownerUserId: _attachedOwnerId!,
        generation: generation,
        respectRetrySchedule: respectRetrySchedule,
      );
    }

    if (current == null || !current.pendingSync) {
      if (_inFlightSync != null) {
        return _inFlightSync!;
      }
      return StepSyncResult(
        outcome: StepSyncOutcome.skippedUnchanged,
        checkpoint: current,
      );
    }

    return _enqueueSync(
      ownerUserId: _attachedOwnerId!,
      generation: generation,
      respectRetrySchedule: respectRetrySchedule,
    );
  }

  /// Evaluates the durable pending queue and drains only batches eligible at
  /// the current clock time, arming or updating the single serialized retry
  /// timer for any deferred transient backoff batch.
  Future<StepSyncResult> drainEligiblePendingBatches({
    required String ownerUserId,
  }) => flush(ownerUserId: ownerUserId, respectRetrySchedule: true);

  /// Re-evaluates pending queue eligibility and recalculates the retry timer
  /// after the application returns to the foreground.
  Future<StepSyncResult> onAppResumed({required String ownerUserId}) async {
    if (!_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    final generation = _attachmentGeneration;
    if (_syncQueueStore != null && _pendingBatches.isEmpty) {
      final current = _currentCheckpoint;
      if (current == null || !current.pendingSync) {
        _cancelRetryTimer();
        return StepSyncResult(
          outcome: StepSyncOutcome.skippedUnchanged,
          checkpoint: current,
        );
      }
    }
    final result = await flush(
      ownerUserId: ownerUserId,
      respectRetrySchedule: true,
    );
    if (_attachmentGeneration == generation && _isAttachedOwner(ownerUserId)) {
      _recalculateRetrySchedule(
        ownerUserId: _attachedOwnerId!,
        generation: generation,
        forceReschedule: true,
      );
    }
    return result;
  }

  /// Re-evaluates pending queue eligibility when usable network connectivity
  /// is restored. Respects persisted `nextRetryAt` backoff and blocked states
  /// while reusing the coordinator's single serialized queue runner.
  Future<StepSyncResult> onConnectivityRestored({
    required String ownerUserId,
  }) => flush(ownerUserId: ownerUserId, respectRetrySchedule: true);

  /// Marks the attached owner's authenticated session as confirmed/restored so
  /// any batch paused after [DailyStepsFailureKind.unauthenticated] can resume
  /// eligible synchronization.
  Future<StepSyncResult> notifyAuthenticatedSessionRestored({
    required String ownerUserId,
  }) async {
    if (!_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    final generation = _attachmentGeneration;
    _authSessionConfirmedForRetry = true;
    while (_inFlightSync != null) {
      await _inFlightSync!;
      if (_attachmentGeneration != generation ||
          !_isAttachedOwner(ownerUserId)) {
        return const StepSyncResult(
          outcome: StepSyncOutcome.rejectedOwnerMismatch,
          failureKind: DailyStepsFailureKind.ownershipMismatch,
        );
      }
    }
    return flush(ownerUserId: ownerUserId, respectRetrySchedule: true);
  }

  /// Marks an explicit account or permission reconciliation event so batches
  /// blocked by [DailyStepsFailureKind.permissionDenied] or
  /// [DailyStepsFailureKind.ownershipMismatch] can be re-evaluated once.
  Future<StepSyncResult> notifyPermissionOrAccountReconciled({
    required String ownerUserId,
  }) async {
    if (!_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    final generation = _attachmentGeneration;
    _permissionReconciledForRetry = true;
    while (_inFlightSync != null) {
      await _inFlightSync!;
      if (_attachmentGeneration != generation ||
          !_isAttachedOwner(ownerUserId)) {
        return const StepSyncResult(
          outcome: StepSyncOutcome.rejectedOwnerMismatch,
          failureKind: DailyStepsFailureKind.ownershipMismatch,
        );
      }
    }
    return flush(ownerUserId: ownerUserId, respectRetrySchedule: true);
  }

  /// Recalculates the single serialized retry timer from current durable queue
  /// state and clock time.
  void recalculateRetrySchedule({bool forceReschedule = false}) {
    final owner = _attachedOwnerId;
    if (owner == null || _syncQueueStore == null) {
      _cancelRetryTimer();
      return;
    }
    _recalculateRetrySchedule(
      ownerUserId: owner,
      generation: _attachmentGeneration,
      forceReschedule: forceReschedule,
    );
  }

  /// Re-anchors local checkpoint and durable queue state to an explicit manual
  /// create, edit, or delete so user corrections remain authoritative and stale
  /// automatic counts are never restored or duplicated.
  Future<StepSyncResult> reanchorFromManualMutation(
    StepManualMutation mutation,
  ) async {
    final String ownerId;
    final DateTime mutationDate;
    final bool isDeletion;
    switch (mutation) {
      case StepManualSavedMutation(:final record):
        ownerId = record.ownerUserId;
        mutationDate = record.calendarDate;
        isDeletion = false;
      case StepManualDeletedMutation(:final ownerUserId, :final calendarDate):
        ownerId = ownerUserId;
        mutationDate = calendarDate;
        isDeletion = true;
    }

    if (!_isAttachedOwner(ownerId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }

    final generation = _attachmentGeneration;
    final dateKey = formatStepsDate(mutationDate);
    _mutationVersion++;
    _lastMutationWasDeletion = isDeletion;
    _dateMutationVersions[dateKey] = (_dateMutationVersions[dateKey] ?? 0) + 1;
    _dateLastMutationWasDeletion[dateKey] = isDeletion;

    final now = _clock();
    final queueStore = _syncQueueStore;
    if (queueStore != null) {
      final removed = await queueStore.removeBatch(
        ownerUserId: _attachedOwnerId!,
        calendarDate: mutationDate,
      );
      if (_attachmentGeneration != generation || !_isAttachedOwner(ownerId)) {
        return const StepSyncResult(
          outcome: StepSyncOutcome.rejectedOwnerMismatch,
          failureKind: DailyStepsFailureKind.ownershipMismatch,
        );
      }
      if (removed case StepSyncQueueStoreFailure<bool>(:final kind)) {
        _recordQueueStoreFailure(
          kind,
          operation: 'manual_remove',
          calendarDate: mutationDate,
        );
        _notifyStateObserver(null);
        return StepSyncResult(
          outcome: StepSyncOutcome.localSaveFailed,
          checkpoint: _currentCheckpoint,
          failureKind: DailyStepsFailureKind.unavailable,
        );
      }
      _queueHealthFailure = null;
      _removeInMemoryBatch(mutationDate);
    }

    final activeCheckpoint = _currentCheckpoint;
    final isHistoricalMutation =
        activeCheckpoint != null &&
        mutationDate.isBefore(activeCheckpoint.calendarDate);
    if (isHistoricalMutation) {
      _recalculateRetrySchedule(
        ownerUserId: _attachedOwnerId!,
        generation: generation,
      );
      return StepSyncResult(
        outcome: isDeletion
            ? StepSyncOutcome.reconciledManualDeletion
            : StepSyncOutcome.reconciledManualAuthoritative,
        checkpoint: activeCheckpoint,
        syncedRecord: switch (mutation) {
          StepManualSavedMutation(:final record) => record,
          StepManualDeletedMutation() => null,
        },
        reanchorActiveCheckpoint: false,
      );
    }

    _cancelDebounceTimer();
    if (_pendingBatches.isEmpty) {
      _followUpRequested = false;
      _cancelRetryTimer();
    } else {
      _recalculateRetrySchedule(
        ownerUserId: _attachedOwnerId!,
        generation: generation,
      );
    }

    final existingSensor = activeCheckpoint?.sensorKind ?? StepSensorKind.none;

    final DailyStepCheckpoint reanchored;
    final StepSyncOutcome outcome;
    DailyStepRecord? authoritativeRecord;

    final preservedSpoolSeq = activeCheckpoint?.lastAppliedSpoolSequence;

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
          lastAppliedSpoolSequence: preservedSpoolSeq,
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
          lastAppliedSpoolSequence: preservedSpoolSeq,
        );
        outcome = StepSyncOutcome.reconciledManualDeletion;
        authoritativeRecord = null;
    }

    final saved = await _checkpointStore.save(reanchored);
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (saved case StepCheckpointStoreFailure<void>(:final kind)) {
      _recordDiagnostic(
        category: StepSyncDiagnosticCategory.localCheckpointPersistenceFailure,
        code: 'checkpoint_manual_save_${kind.name}',
        calendarDate: reanchored.calendarDate,
      );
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
      reanchorActiveCheckpoint: true,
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
    _cancelRetryTimer();
    _attachmentGeneration++;
    _mutationVersion++;
    _lastMutationWasDeletion = false;
    _dateMutationVersions.clear();
    _dateLastMutationWasDeletion.clear();
    _attachedOwnerId = null;
    _currentCheckpoint = null;
    _pendingBatches = const <PendingStepSyncBatch>[];
    _inFlightBatchDate = null;
    _inFlightBatchId = null;
    _dirtySince = null;
    _authSessionConfirmedForRetry = false;
    _permissionReconciledForRetry = false;
    _followUpRequested = false;
    _followUpIgnoreRetrySchedule = false;
    _isSyncing = false;
    _queueHealthFailure = null;
    _diagnostics.clear();
    _stateObserver = null;
  }

  Future<StepSyncResult> _enqueueSync({
    required String ownerUserId,
    required int generation,
    bool respectRetrySchedule = true,
  }) {
    final active = _inFlightSync;
    if (active != null) {
      // Coalesce concurrent triggers (connectivity restoration, app resume,
      // retry timer, or new readings) into at most one safe follow-up pass
      // executed inside the active serialized runner after the current pass
      // finishes. Never bypass persisted retry eligibility unless an explicit
      // `respectRetrySchedule: false` caller requested it.
      _followUpRequested = true;
      if (!respectRetrySchedule) {
        _followUpIgnoreRetrySchedule = true;
      }
      return active.then((result) {
        if (_attachmentGeneration != generation ||
            !_isAttachedOwner(ownerUserId)) {
          return const StepSyncResult(
            outcome: StepSyncOutcome.rejectedOwnerMismatch,
            failureKind: DailyStepsFailureKind.ownershipMismatch,
          );
        }
        return result;
      });
    }

    final future = _runSerializedSyncLoop(
      ownerUserId: ownerUserId,
      generation: generation,
      initialRespectRetrySchedule: respectRetrySchedule,
    );
    _inFlightSync = future;
    return future.whenComplete(() {
      if (identical(_inFlightSync, future)) {
        _inFlightSync = null;
      }
    });
  }

  Future<StepSyncResult> _runSerializedSyncLoop({
    required String ownerUserId,
    required int generation,
    required bool initialRespectRetrySchedule,
  }) async {
    final usesDurableQueue = _syncQueueStore != null;
    var respectRetrySchedule = initialRespectRetrySchedule;
    var ranFollowUp = false;
    late StepSyncResult lastResult;

    final shouldNotifySyncing = _hasEligibleWorkForPass(
      usesDurableQueue: usesDurableQueue,
      respectRetrySchedule: respectRetrySchedule,
    );
    if (shouldNotifySyncing && !_isSyncing) {
      _isSyncing = true;
      _notifyStateObserver(null);
    }

    try {
      while (true) {
        _followUpRequested = false;
        _followUpIgnoreRetrySchedule = false;

        lastResult = usesDurableQueue
            ? await _executeQueueSyncPass(
                ownerUserId: ownerUserId,
                generation: generation,
                respectRetrySchedule: respectRetrySchedule,
              )
            : await _executeSingleSync(
                ownerUserId: ownerUserId,
                generation: generation,
              );

        if (ranFollowUp ||
            !_followUpRequested ||
            _attachmentGeneration != generation ||
            !_isAttachedOwner(ownerUserId)) {
          break;
        }

        final nextRespectRetrySchedule = !_followUpIgnoreRetrySchedule;
        final canRunFollowUp = _hasEligibleWorkForPass(
          usesDurableQueue: usesDurableQueue,
          respectRetrySchedule: nextRespectRetrySchedule,
        );
        if (!canRunFollowUp) {
          _followUpRequested = false;
          _followUpIgnoreRetrySchedule = false;
          break;
        }

        ranFollowUp = true;
        respectRetrySchedule = nextRespectRetrySchedule;
      }
    } finally {
      _isSyncing = false;
      _followUpRequested = false;
      _followUpIgnoreRetrySchedule = false;
    }

    if (usesDurableQueue &&
        _attachmentGeneration == generation &&
        _isAttachedOwner(ownerUserId)) {
      _recalculateRetrySchedule(
        ownerUserId: ownerUserId,
        generation: generation,
      );
    }
    if (_attachmentGeneration == generation && _isAttachedOwner(ownerUserId)) {
      _notifyStateObserver(lastResult);
    }
    return lastResult;
  }

  bool _hasEligibleWorkForPass({
    required bool usesDurableQueue,
    required bool respectRetrySchedule,
  }) {
    final checkpoint = _currentCheckpoint;
    if (!usesDurableQueue) {
      return checkpoint != null && checkpoint.pendingSync;
    }
    if (!_authSessionConfirmedForRetry) {
      return false;
    }
    if (checkpoint != null &&
        checkpoint.pendingSync &&
        _findQueuedBatch(checkpoint.calendarDate) == null) {
      return true;
    }
    final now = _clock();
    for (final batch in _pendingBatches) {
      final failureKind = batch.lastFailureKind;
      if (failureKind != null) {
        final failureClass = StepSyncRetryPolicy.classifyFailure(failureKind);
        switch (failureClass) {
          case StepSyncFailureClass.authentication:
            if (!_authSessionConfirmedForRetry) return false;
          case StepSyncFailureClass.permissionOrOwnership:
            if (!_permissionReconciledForRetry) return false;
          case StepSyncFailureClass.permanentInvalidData:
          case StepSyncFailureClass.authoritativeConflict:
            continue;
          case StepSyncFailureClass.transient:
            break;
        }
      }
      if (respectRetrySchedule &&
          retryPolicy.isDeferredByBackoff(batch, now: now)) {
        return false;
      }
      return true;
    }
    return false;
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
        final failureClass = StepSyncRetryPolicy.classifyFailure(kind);
        final diagnosticCategory = switch (failureClass) {
          StepSyncFailureClass.authentication =>
            StepSyncDiagnosticCategory.authenticationPause,
          StepSyncFailureClass.permissionOrOwnership =>
            StepSyncDiagnosticCategory.permissionOrOwnershipBlock,
          StepSyncFailureClass.authoritativeConflict =>
            StepSyncDiagnosticCategory.authoritativeRecordConflict,
          StepSyncFailureClass.transient ||
          StepSyncFailureClass.permanentInvalidData =>
            StepSyncDiagnosticCategory.remoteSyncFailure,
        };
        _recordDiagnostic(
          category: diagnosticCategory,
          code: 'remote_${kind.name}',
          calendarDate: snapshot.calendarDate,
        );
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
      _recordDiagnostic(
        category: StepSyncDiagnosticCategory.authoritativeRecordConflict,
        code: 'remote_health_integration_conflict',
        calendarDate: snapshot.calendarDate,
      );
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
      lastAppliedSpoolSequence: _currentCheckpoint?.lastAppliedSpoolSequence,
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
    _recordDiagnostic(
      category: StepSyncDiagnosticCategory.authoritativeRecordConflict,
      code: 'reconciled_manual_authoritative',
      calendarDate: remote.calendarDate,
    );
    return StepSyncResult(
      outcome: StepSyncOutcome.reconciledManualAuthoritative,
      checkpoint: reanchored,
      syncedRecord: remote,
      reanchorActiveCheckpoint: true,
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
      lastAppliedSpoolSequence: _currentCheckpoint?.lastAppliedSpoolSequence,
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
      reanchorActiveCheckpoint: true,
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
      lastAppliedSpoolSequence: _currentCheckpoint?.lastAppliedSpoolSequence,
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
      reanchorActiveCheckpoint: true,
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
    if (saved case StepCheckpointStoreFailure<void>(:final kind)) {
      _recordDiagnostic(
        category: StepSyncDiagnosticCategory.localCheckpointPersistenceFailure,
        code: 'checkpoint_save_${kind.name}',
        calendarDate: checkpoint.calendarDate,
      );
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
    final hasWork =
        (current != null && current.pendingSync) ||
        (_syncQueueStore != null && _pendingBatches.isNotEmpty);
    if (!hasWork) return;
    final result = await _enqueueSync(
      ownerUserId: ownerUserId,
      generation: generation,
      respectRetrySchedule: true,
    );
    if (_attachmentGeneration == generation && _isAttachedOwner(ownerUserId)) {
      _onSyncResult?.call(result);
    }
  }

  void _cancelDebounceTimer() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
  }

  void _recalculateRetrySchedule({
    required String ownerUserId,
    required int generation,
    bool forceReschedule = false,
  }) {
    if (_syncQueueStore == null ||
        _attachmentGeneration != generation ||
        !_isAttachedOwner(ownerUserId) ||
        !_authSessionConfirmedForRetry) {
      _cancelRetryTimer();
      return;
    }

    final ordered = List<PendingStepSyncBatch>.of(_pendingBatches)
      ..sort((a, b) => a.calendarDate.compareTo(b.calendarDate));
    if (ordered.isEmpty) {
      _cancelRetryTimer();
      return;
    }

    final nowUtc = _clock().toUtc();
    final hadActiveRetryTimer = _retryTimer != null;
    DateTime? targetRetryAt;

    for (final batch in ordered) {
      final failureKind = batch.lastFailureKind;
      if (failureKind != null) {
        final failureClass = StepSyncRetryPolicy.classifyFailure(failureKind);
        switch (failureClass) {
          case StepSyncFailureClass.permanentInvalidData:
          case StepSyncFailureClass.authoritativeConflict:
            // Date-scoped non-auto-retryable batches never block later dates
            // from scheduling their own transient retries.
            continue;
          case StepSyncFailureClass.authentication:
            if (!_authSessionConfirmedForRetry) {
              _cancelRetryTimer();
              return;
            }
          case StepSyncFailureClass.permissionOrOwnership:
            if (!_permissionReconciledForRetry) {
              _cancelRetryTimer();
              return;
            }
          case StepSyncFailureClass.transient:
            break;
        }
      }

      if (batch.nextRetryAt != null) {
        targetRetryAt = batch.nextRetryAt!.toUtc();
        break;
      }

      // If an earlier deferred batch was removed (for example via manual edit
      // or deletion) while a retry timer was armed, trigger immediate drain
      // for the newly unblocked head batch unless it is today's active
      // checkpoint already governed by the debounce timer.
      if (hadActiveRetryTimer) {
        final active = _currentCheckpoint;
        final waitingOnDebounce =
            _debounceTimer != null &&
            active != null &&
            active.calendarDate == batch.calendarDate;
        if (!waitingOnDebounce) {
          targetRetryAt = nowUtc;
        }
      }
      break;
    }

    if (targetRetryAt == null) {
      _cancelRetryTimer();
      return;
    }

    if (!forceReschedule &&
        _retryTimer != null &&
        _scheduledRetryAt != null &&
        _scheduledRetryAt!.isAtSameMomentAs(targetRetryAt)) {
      return;
    }

    _cancelRetryTimer();
    final remaining = targetRetryAt.difference(nowUtc);
    final delay = remaining.isNegative ? Duration.zero : remaining;
    _scheduledRetryAt = targetRetryAt;
    _recordDiagnostic(
      category: StepSyncDiagnosticCategory.scheduledRetry,
      code: 'retry_timer_armed',
      nextRetryAt: targetRetryAt,
    );
    _retryTimer = _timerFactory(delay, () {
      _retryTimer = null;
      _scheduledRetryAt = null;
      unawaited(
        _onRetryTimerFired(ownerUserId: ownerUserId, generation: generation),
      );
    });
  }

  Future<void> _onRetryTimerFired({
    required String ownerUserId,
    required int generation,
  }) async {
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return;
    }
    if (_syncQueueStore == null || _pendingBatches.isEmpty) {
      return;
    }
    final result = await _enqueueSync(
      ownerUserId: ownerUserId,
      generation: generation,
      respectRetrySchedule: true,
    );
    if (_attachmentGeneration == generation && _isAttachedOwner(ownerUserId)) {
      _onSyncResult?.call(result);
    }
  }

  void _cancelRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _scheduledRetryAt = null;
  }

  bool _isAttachedOwner(String ownerUserId) {
    final attached = _attachedOwnerId;
    return attached != null &&
        attached.toLowerCase() == ownerUserId.trim().toLowerCase();
  }

  Future<StepSyncResult?> _ensureCheckpointInQueue({
    required String ownerUserId,
    required int generation,
    required DailyStepCheckpoint checkpoint,
  }) async {
    final queueStore = _syncQueueStore;
    if (queueStore == null || !checkpoint.pendingSync) return null;

    final existingQueued = _findQueuedBatch(checkpoint.calendarDate);
    if (existingQueued != null &&
        existingQueued.targetStepCount >= checkpoint.accumulatedSteps) {
      return null;
    }

    final PendingStepSyncBatch batch;
    try {
      batch = PendingStepSyncBatch.fromCheckpoint(
        checkpoint,
        queuedAt: _clock(),
      );
    } on DailyStepsValidationException {
      return StepSyncResult(
        outcome: StepSyncOutcome.localSaveFailed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.invalidData,
      );
    }

    final enqueued = await queueStore.enqueueOrCoalesce(batch: batch);
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if (enqueued case StepSyncQueueStoreFailure<PendingStepSyncBatch>(
      :final kind,
    )) {
      _recordQueueStoreFailure(
        kind,
        operation: 'ensure_enqueue',
        calendarDate: checkpoint.calendarDate,
      );
      _notifyStateObserver(null);
      return StepSyncResult(
        outcome: StepSyncOutcome.localSaveFailed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }
    _queueHealthFailure = null;
    _upsertInMemoryBatch(
      (enqueued as StepSyncQueueStoreSuccess<PendingStepSyncBatch>).value,
    );
    return null;
  }

  Future<StepSyncResult> _executeQueueSyncPass({
    required String ownerUserId,
    required int generation,
    required bool respectRetrySchedule,
  }) async {
    final current = _currentCheckpoint;
    if (current != null && current.pendingSync) {
      final ensured = await _ensureCheckpointInQueue(
        ownerUserId: ownerUserId,
        generation: generation,
        checkpoint: current,
      );
      if (ensured != null) {
        return ensured;
      }
    }

    final orderedSnapshot = List<PendingStepSyncBatch>.of(_pendingBatches)
      ..sort((a, b) => a.calendarDate.compareTo(b.calendarDate));
    if (orderedSnapshot.isEmpty) {
      return StepSyncResult(
        outcome: StepSyncOutcome.skippedUnchanged,
        checkpoint: _currentCheckpoint,
      );
    }

    if (!_authSessionConfirmedForRetry) {
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.unauthenticated,
      );
    }

    StepSyncResult? lastCompletedResult;
    StepSyncResult? firstNonBlockingFailure;

    for (final snapshotBatch in orderedSnapshot) {
      if (_attachmentGeneration != generation ||
          !_isAttachedOwner(ownerUserId)) {
        return const StepSyncResult(
          outcome: StepSyncOutcome.rejectedOwnerMismatch,
          failureKind: DailyStepsFailureKind.ownershipMismatch,
        );
      }

      final latestBatch = _findQueuedBatch(snapshotBatch.calendarDate);
      if (latestBatch == null) {
        continue;
      }

      final priorFailure = latestBatch.lastFailureKind;
      if (priorFailure != null) {
        final failureClass = StepSyncRetryPolicy.classifyFailure(priorFailure);
        switch (failureClass) {
          case StepSyncFailureClass.authentication:
            if (!_authSessionConfirmedForRetry) {
              return StepSyncResult(
                outcome: StepSyncOutcome.failed,
                checkpoint: _currentCheckpoint,
                failureKind: priorFailure,
              );
            }
          case StepSyncFailureClass.permissionOrOwnership:
            if (!_permissionReconciledForRetry) {
              return StepSyncResult(
                outcome: StepSyncOutcome.failed,
                checkpoint: _currentCheckpoint,
                failureKind: priorFailure,
              );
            }
          case StepSyncFailureClass.permanentInvalidData:
            // Preserve invalid batch safely without repeated retries or
            // starving eligible later dates.
            firstNonBlockingFailure ??= StepSyncResult(
              outcome: StepSyncOutcome.failed,
              checkpoint: _currentCheckpoint,
              failureKind: priorFailure,
            );
            continue;
          case StepSyncFailureClass.authoritativeConflict:
            // Preserve existing Prompt 2 conflict semantics (e.g.
            // health_integration) without spinning in automatic retries or
            // blocking later dates.
            firstNonBlockingFailure ??= StepSyncResult(
              outcome: StepSyncOutcome.failed,
              checkpoint: _currentCheckpoint,
              failureKind: priorFailure,
            );
            continue;
          case StepSyncFailureClass.transient:
            break;
        }
      }

      if (respectRetrySchedule &&
          retryPolicy.isDeferredByBackoff(latestBatch, now: _clock())) {
        return lastCompletedResult ??
            firstNonBlockingFailure ??
            StepSyncResult(
              outcome: StepSyncOutcome.deferredLocalOnly,
              checkpoint: _currentCheckpoint,
            );
      }

      final result = await _syncSingleQueuedBatch(
        ownerUserId: ownerUserId,
        generation: generation,
        sentBatch: latestBatch,
      );

      if (result.outcome == StepSyncOutcome.rejectedOwnerMismatch ||
          result.outcome == StepSyncOutcome.localSaveFailed) {
        return result;
      }

      if (result.outcome == StepSyncOutcome.failed) {
        if (_shouldHaltQueuePassOnFailure(result.failureKind)) {
          return result;
        }
        firstNonBlockingFailure ??= result;
        continue;
      }

      lastCompletedResult = result;
    }

    if (_permissionReconciledForRetry &&
        !_pendingBatches.any(
          (batch) =>
              batch.lastFailureKind == DailyStepsFailureKind.permissionDenied ||
              batch.lastFailureKind == DailyStepsFailureKind.ownershipMismatch,
        )) {
      _permissionReconciledForRetry = false;
    }

    return firstNonBlockingFailure ??
        lastCompletedResult ??
        StepSyncResult(
          outcome: StepSyncOutcome.skippedUnchanged,
          checkpoint: _currentCheckpoint,
        );
  }

  Future<StepSyncResult> _syncSingleQueuedBatch({
    required String ownerUserId,
    required int generation,
    required PendingStepSyncBatch sentBatch,
  }) async {
    final dateKey = formatStepsDate(sentBatch.calendarDate);
    final startDateMutationVersion = _dateMutationVersions[dateKey] ?? 0;

    _inFlightBatchDate = sentBatch.calendarDate;
    _inFlightBatchId = sentBatch.batchId;

    try {
      if (sentBatch.lastSyncedSteps != null &&
          sentBatch.lastSyncedSteps == sentBatch.targetStepCount) {
        final removed = await _syncQueueStore!.removeBatch(
          ownerUserId: ownerUserId,
          calendarDate: sentBatch.calendarDate,
          expectedBatchId: sentBatch.batchId,
        );
        if (_attachmentGeneration != generation ||
            !_isAttachedOwner(ownerUserId)) {
          return const StepSyncResult(
            outcome: StepSyncOutcome.rejectedOwnerMismatch,
            failureKind: DailyStepsFailureKind.ownershipMismatch,
          );
        }
        if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
          return _supersededManualResultForDate(dateKey);
        }
        if (removed is StepSyncQueueStoreFailure<bool>) {
          return StepSyncResult(
            outcome: StepSyncOutcome.localSaveFailed,
            checkpoint: _currentCheckpoint,
            failureKind: DailyStepsFailureKind.unavailable,
          );
        }
        if ((removed as StepSyncQueueStoreSuccess<bool>).value) {
          _removeInMemoryBatch(sentBatch.calendarDate);
          final active = _currentCheckpoint;
          if (active != null &&
              active.calendarDate == sentBatch.calendarDate &&
              active.accumulatedSteps == sentBatch.targetStepCount &&
              active.pendingSync) {
            final clean = active.copyWith(
              pendingSync: false,
              updatedAt: _clock(),
            );
            final persisted = await _persistCheckpointForDateIfStillValid(
              ownerUserId: ownerUserId,
              generation: generation,
              dateKey: dateKey,
              startDateMutationVersion: startDateMutationVersion,
              checkpoint: clean,
            );
            if (persisted != _PersistStatus.saved) {
              return _nonSavedResultForDate(persisted, dateKey: dateKey);
            }
            _dirtySince = null;
          }
        }
        return StepSyncResult(
          outcome: StepSyncOutcome.skippedUnchanged,
          checkpoint: _currentCheckpoint,
        );
      }

      final DailyStepRecordDraft draft;
      try {
        draft = DailyStepRecordDraft(
          calendarDate: sentBatch.calendarDate,
          stepCount: sentBatch.targetStepCount,
          source: StepRecordingSource.device,
        );
      } on DailyStepsValidationException {
        await _recordBatchAttemptFailure(
          ownerUserId: ownerUserId,
          generation: generation,
          dateKey: dateKey,
          startDateMutationVersion: startDateMutationVersion,
          calendarDate: sentBatch.calendarDate,
          failureKind: DailyStepsFailureKind.invalidData,
        );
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
          updateRecordId: sentBatch.lastSyncedRecordId,
          expectedUpdatedAt: sentBatch.lastSyncedUpdatedAt,
        );
      } on Object {
        if (_attachmentGeneration != generation ||
            !_isAttachedOwner(ownerUserId)) {
          return const StepSyncResult(
            outcome: StepSyncOutcome.rejectedOwnerMismatch,
            failureKind: DailyStepsFailureKind.ownershipMismatch,
          );
        }
        if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
          return _supersededManualResultForDate(dateKey);
        }
        await _recordBatchAttemptFailure(
          ownerUserId: ownerUserId,
          generation: generation,
          dateKey: dateKey,
          startDateMutationVersion: startDateMutationVersion,
          calendarDate: sentBatch.calendarDate,
          failureKind: DailyStepsFailureKind.unexpected,
        );
        return StepSyncResult(
          outcome: StepSyncOutcome.failed,
          checkpoint: _currentCheckpoint,
          failureKind: DailyStepsFailureKind.unexpected,
        );
      }

      if (_attachmentGeneration != generation ||
          !_isAttachedOwner(ownerUserId)) {
        return const StepSyncResult(
          outcome: StepSyncOutcome.rejectedOwnerMismatch,
          failureKind: DailyStepsFailureKind.ownershipMismatch,
        );
      }
      if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
        return _supersededManualResultForDate(dateKey);
      }

      switch (response) {
        case DailyStepsSuccess<DailyStepRecord>(:final value):
          return await _completeSuccessfulBatchSync(
            ownerUserId: ownerUserId,
            generation: generation,
            dateKey: dateKey,
            startDateMutationVersion: startDateMutationVersion,
            sentBatch: sentBatch,
            record: value,
          );
        case DailyStepsFailure<DailyStepRecord>(:final kind):
          if (kind == DailyStepsFailureKind.notFound &&
              sentBatch.lastSyncedRecordId != null) {
            return await _reconcileBatchRemoteDeletion(
              ownerUserId: ownerUserId,
              generation: generation,
              dateKey: dateKey,
              startDateMutationVersion: startDateMutationVersion,
              sentBatch: sentBatch,
            );
          }
          if (kind == DailyStepsFailureKind.conflict) {
            return await _recoverBatchFromConflict(
              ownerUserId: ownerUserId,
              generation: generation,
              dateKey: dateKey,
              startDateMutationVersion: startDateMutationVersion,
              sentBatch: sentBatch,
            );
          }
          await _recordBatchAttemptFailure(
            ownerUserId: ownerUserId,
            generation: generation,
            dateKey: dateKey,
            startDateMutationVersion: startDateMutationVersion,
            calendarDate: sentBatch.calendarDate,
            failureKind: kind,
          );
          return StepSyncResult(
            outcome: StepSyncOutcome.failed,
            checkpoint: _currentCheckpoint,
            failureKind: kind,
          );
      }
    } finally {
      if (_inFlightBatchId == sentBatch.batchId &&
          _inFlightBatchDate == sentBatch.calendarDate) {
        _inFlightBatchDate = null;
        _inFlightBatchId = null;
      }
    }
  }

  Future<StepSyncResult> _recoverBatchFromConflict({
    required String ownerUserId,
    required int generation,
    required String dateKey,
    required int startDateMutationVersion,
    required PendingStepSyncBatch sentBatch,
  }) async {
    final DailyStepsResult<DailyStepRecord?> fetchResult;
    try {
      fetchResult = await _repository.getForDate(sentBatch.calendarDate);
    } on Object {
      if (_attachmentGeneration != generation ||
          !_isAttachedOwner(ownerUserId)) {
        return const StepSyncResult(
          outcome: StepSyncOutcome.rejectedOwnerMismatch,
          failureKind: DailyStepsFailureKind.ownershipMismatch,
        );
      }
      if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
        return _supersededManualResultForDate(dateKey);
      }
      await _recordBatchAttemptFailure(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        calendarDate: sentBatch.calendarDate,
        failureKind: DailyStepsFailureKind.unexpected,
      );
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
    if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
      return _supersededManualResultForDate(dateKey);
    }

    if (fetchResult case DailyStepsFailure<DailyStepRecord?>(:final kind)) {
      await _recordBatchAttemptFailure(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        calendarDate: sentBatch.calendarDate,
        failureKind: kind,
      );
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: kind,
      );
    }

    final remote = (fetchResult as DailyStepsSuccess<DailyStepRecord?>).value;

    if (remote == null) {
      if (sentBatch.lastSyncedRecordId != null) {
        return _reconcileBatchRemoteDeletion(
          ownerUserId: ownerUserId,
          generation: generation,
          dateKey: dateKey,
          startDateMutationVersion: startDateMutationVersion,
          sentBatch: sentBatch,
        );
      }
      final retryBatch = _latestBatchOrFallback(sentBatch);
      return _performSingleBoundedBatchRetry(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        sentBatch: retryBatch,
        targetSteps: _latestTargetForBatch(retryBatch),
        updateRecordId: null,
        expectedUpdatedAt: null,
      );
    }

    if (remote.ownerUserId.toLowerCase() != ownerUserId.toLowerCase()) {
      await _recordBatchAttemptFailure(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        calendarDate: sentBatch.calendarDate,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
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
          sentBatch.lastSyncedRecordId == remote.id &&
          sentBatch.lastSyncedUpdatedAt != null &&
          sentBatch.lastSyncedUpdatedAt!.isAtSameMomentAs(remote.updatedAt);

      if (!isAlreadyAnchoredBaseline) {
        return _adoptAuthoritativeManualRemoteForBatch(
          ownerUserId: ownerUserId,
          generation: generation,
          dateKey: dateKey,
          startDateMutationVersion: startDateMutationVersion,
          remote: remote,
        );
      }

      final retryBatch = _latestBatchOrFallback(sentBatch);
      final latestTarget = _latestTargetForBatch(retryBatch);
      if (latestTarget == remote.stepCount) {
        return _completeSuccessfulBatchSync(
          ownerUserId: ownerUserId,
          generation: generation,
          dateKey: dateKey,
          startDateMutationVersion: startDateMutationVersion,
          sentBatch: retryBatch,
          record: remote,
          preserveManualFlag: true,
        );
      }

      return _performSingleBoundedBatchRetry(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        sentBatch: retryBatch,
        targetSteps: latestTarget,
        updateRecordId: remote.id,
        expectedUpdatedAt: remote.updatedAt,
      );
    }

    // 2. External health integration records are never blindly overwritten by
    // automatic device sync; keep queued batch recoverable with conflict state.
    if (remote.source == StepRecordingSource.healthIntegration) {
      await _recordBatchAttemptFailure(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        calendarDate: sentBatch.calendarDate,
        failureKind: DailyStepsFailureKind.conflict,
      );
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.conflict,
      );
    }

    // 3. Automatic (`device`) conflict: reconcile without duplicating increments.
    final retryBatch = _latestBatchOrFallback(sentBatch);
    final latestTarget = _latestTargetForBatch(retryBatch);
    if (remote.stepCount == latestTarget) {
      return _completeSuccessfulBatchSync(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        sentBatch: retryBatch,
        record: remote,
      );
    }

    if (latestTarget > remote.stepCount) {
      return _performSingleBoundedBatchRetry(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        sentBatch: retryBatch,
        targetSteps: latestTarget,
        updateRecordId: remote.id,
        expectedUpdatedAt: remote.updatedAt,
      );
    }

    return _adoptHigherRemoteDeviceForBatch(
      ownerUserId: ownerUserId,
      generation: generation,
      dateKey: dateKey,
      startDateMutationVersion: startDateMutationVersion,
      remote: remote,
    );
  }

  Future<StepSyncResult> _performSingleBoundedBatchRetry({
    required String ownerUserId,
    required int generation,
    required String dateKey,
    required int startDateMutationVersion,
    required PendingStepSyncBatch sentBatch,
    required int targetSteps,
    required String? updateRecordId,
    required DateTime? expectedUpdatedAt,
  }) async {
    final DailyStepRecordDraft retryDraft;
    try {
      retryDraft = DailyStepRecordDraft(
        calendarDate: sentBatch.calendarDate,
        stepCount: targetSteps,
        source: StepRecordingSource.device,
      );
    } on DailyStepsValidationException {
      await _recordBatchAttemptFailure(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        calendarDate: sentBatch.calendarDate,
        failureKind: DailyStepsFailureKind.invalidData,
      );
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
      if (_attachmentGeneration != generation ||
          !_isAttachedOwner(ownerUserId)) {
        return const StepSyncResult(
          outcome: StepSyncOutcome.rejectedOwnerMismatch,
          failureKind: DailyStepsFailureKind.ownershipMismatch,
        );
      }
      if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
        return _supersededManualResultForDate(dateKey);
      }
      await _recordBatchAttemptFailure(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        calendarDate: sentBatch.calendarDate,
        failureKind: DailyStepsFailureKind.unexpected,
      );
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
    if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
      return _supersededManualResultForDate(dateKey);
    }

    switch (retryResponse) {
      case DailyStepsSuccess<DailyStepRecord>(:final value):
        return _completeSuccessfulBatchSync(
          ownerUserId: ownerUserId,
          generation: generation,
          dateKey: dateKey,
          startDateMutationVersion: startDateMutationVersion,
          sentBatch: sentBatch,
          record: value,
        );
      case DailyStepsFailure<DailyStepRecord>(:final kind):
        await _recordBatchAttemptFailure(
          ownerUserId: ownerUserId,
          generation: generation,
          dateKey: dateKey,
          startDateMutationVersion: startDateMutationVersion,
          calendarDate: sentBatch.calendarDate,
          failureKind: kind,
        );
        return StepSyncResult(
          outcome: StepSyncOutcome.failed,
          checkpoint: _currentCheckpoint,
          failureKind: kind,
        );
    }
  }

  Future<StepSyncResult> _completeSuccessfulBatchSync({
    required String ownerUserId,
    required int generation,
    required String dateKey,
    required int startDateMutationVersion,
    required PendingStepSyncBatch sentBatch,
    required DailyStepRecord record,
    bool preserveManualFlag = false,
  }) async {
    if (record.ownerUserId.toLowerCase() != ownerUserId.toLowerCase()) {
      await _recordBatchAttemptFailure(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        calendarDate: sentBatch.calendarDate,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
      return StepSyncResult(
        outcome: StepSyncOutcome.failed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }

    final now = _clock();
    var grewInFlight = false;
    final queueUpdate = await _syncQueueStore!.updateBatch(
      ownerUserId: ownerUserId,
      calendarDate: sentBatch.calendarDate,
      transform: (existing) {
        if (existing.batchId == sentBatch.batchId &&
            existing.targetStepCount <= record.stepCount) {
          return null;
        }
        grewInFlight = true;
        return existing.withConfirmedBaseline(
          record: record,
          updatedAt: now,
          preserveManualFlag: preserveManualFlag,
        );
      },
    );

    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
      return _supersededManualResultForDate(dateKey);
    }
    if (queueUpdate case StepSyncQueueStoreFailure<PendingStepSyncBatch?>(
      :final kind,
    )) {
      _recordQueueStoreFailure(
        kind,
        operation: 'complete_sync_update',
        calendarDate: sentBatch.calendarDate,
      );
      _notifyStateObserver(null);
      return StepSyncResult(
        outcome: StepSyncOutcome.localSaveFailed,
        checkpoint: _currentCheckpoint,
        syncedRecord: record,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }

    _queueHealthFailure = null;
    final remainingBatch =
        (queueUpdate as StepSyncQueueStoreSuccess<PendingStepSyncBatch?>).value;
    if (remainingBatch == null) {
      _removeInMemoryBatch(sentBatch.calendarDate);
    } else {
      _upsertInMemoryBatch(remainingBatch);
    }

    final active = _currentCheckpoint;
    if (active != null && active.calendarDate == record.calendarDate) {
      final stillDirty =
          grewInFlight || active.accumulatedSteps != record.stepCount;
      final updated = active.copyWith(
        updatedAt: now,
        lastSyncedSteps: record.stepCount,
        lastSyncedRecordId: record.id,
        lastSyncedUpdatedAt: record.updatedAt,
        pendingSync: stillDirty,
        isManualBaseline: preserveManualFlag ? active.isManualBaseline : false,
      );

      final persisted = await _persistCheckpointForDateIfStillValid(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        checkpoint: updated,
      );
      if (persisted != _PersistStatus.saved) {
        return _nonSavedResultForDate(
          persisted,
          dateKey: dateKey,
          syncedRecord: record,
        );
      }

      if (!stillDirty) {
        _dirtySince = null;
      } else if (!_followUpRequested) {
        _dirtySince ??= now;
        _scheduleDebounceIfNeeded(
          ownerUserId: ownerUserId,
          generation: generation,
          now: now,
        );
      }

      return StepSyncResult(
        outcome: StepSyncOutcome.synced,
        checkpoint: updated,
        syncedRecord: record,
      );
    }

    if (grewInFlight && !_followUpRequested) {
      _dirtySince ??= now;
      _scheduleDebounceIfNeeded(
        ownerUserId: ownerUserId,
        generation: generation,
        now: now,
      );
    }

    return StepSyncResult(
      outcome: StepSyncOutcome.synced,
      checkpoint: _currentCheckpoint,
      syncedRecord: record,
    );
  }

  Future<StepSyncResult> _adoptAuthoritativeManualRemoteForBatch({
    required String ownerUserId,
    required int generation,
    required String dateKey,
    required int startDateMutationVersion,
    required DailyStepRecord remote,
  }) async {
    final removed = await _syncQueueStore!.removeBatch(
      ownerUserId: ownerUserId,
      calendarDate: remote.calendarDate,
    );
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
      return _supersededManualResultForDate(dateKey);
    }
    if (removed case StepSyncQueueStoreFailure<bool>(:final kind)) {
      _recordQueueStoreFailure(
        kind,
        operation: 'manual_conflict_remove',
        calendarDate: remote.calendarDate,
      );
      _notifyStateObserver(null);
      return StepSyncResult(
        outcome: StepSyncOutcome.localSaveFailed,
        checkpoint: _currentCheckpoint,
        syncedRecord: remote,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }
    _queueHealthFailure = null;
    _removeInMemoryBatch(remote.calendarDate);
    _recordDiagnostic(
      category: StepSyncDiagnosticCategory.authoritativeRecordConflict,
      code: 'reconciled_manual_authoritative',
      calendarDate: remote.calendarDate,
    );

    final active = _currentCheckpoint;
    if (active != null && active.calendarDate == remote.calendarDate) {
      final reanchored = DailyStepCheckpoint(
        ownerUserId: ownerUserId,
        calendarDate: remote.calendarDate,
        accumulatedSteps: remote.stepCount,
        sensorKind: active.sensorKind,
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
        lastAppliedSpoolSequence: active.lastAppliedSpoolSequence,
      );

      final persisted = await _persistCheckpointForDateIfStillValid(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        checkpoint: reanchored,
      );
      if (persisted != _PersistStatus.saved) {
        return _nonSavedResultForDate(
          persisted,
          dateKey: dateKey,
          syncedRecord: remote,
        );
      }

      _dirtySince = null;
      return StepSyncResult(
        outcome: StepSyncOutcome.reconciledManualAuthoritative,
        checkpoint: reanchored,
        syncedRecord: remote,
        reanchorActiveCheckpoint: true,
      );
    }

    return StepSyncResult(
      outcome: StepSyncOutcome.reconciledManualAuthoritative,
      checkpoint: _currentCheckpoint,
      syncedRecord: remote,
      reanchorActiveCheckpoint: false,
    );
  }

  Future<StepSyncResult> _adoptHigherRemoteDeviceForBatch({
    required String ownerUserId,
    required int generation,
    required String dateKey,
    required int startDateMutationVersion,
    required DailyStepRecord remote,
  }) async {
    final now = _clock();
    var grewAboveRemote = false;
    final queueUpdate = await _syncQueueStore!.updateBatch(
      ownerUserId: ownerUserId,
      calendarDate: remote.calendarDate,
      transform: (existing) {
        if (existing.targetStepCount <= remote.stepCount) {
          return null;
        }
        grewAboveRemote = true;
        return existing.withConfirmedBaseline(record: remote, updatedAt: now);
      },
    );
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
      return _supersededManualResultForDate(dateKey);
    }
    if (queueUpdate case StepSyncQueueStoreFailure<PendingStepSyncBatch?>(
      :final kind,
    )) {
      _recordQueueStoreFailure(
        kind,
        operation: 'remote_device_update',
        calendarDate: remote.calendarDate,
      );
      _notifyStateObserver(null);
      return StepSyncResult(
        outcome: StepSyncOutcome.localSaveFailed,
        checkpoint: _currentCheckpoint,
        syncedRecord: remote,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }

    _queueHealthFailure = null;
    final remaining =
        (queueUpdate as StepSyncQueueStoreSuccess<PendingStepSyncBatch?>).value;
    if (remaining == null) {
      _removeInMemoryBatch(remote.calendarDate);
    } else {
      _upsertInMemoryBatch(remaining);
    }

    final active = _currentCheckpoint;
    if (active != null && active.calendarDate == remote.calendarDate) {
      if (grewAboveRemote && active.accumulatedSteps > remote.stepCount) {
        final updated = active.copyWith(
          updatedAt: now,
          lastSyncedSteps: remote.stepCount,
          lastSyncedRecordId: remote.id,
          lastSyncedUpdatedAt: remote.updatedAt,
          pendingSync: true,
          isManualBaseline: false,
        );
        final persisted = await _persistCheckpointForDateIfStillValid(
          ownerUserId: ownerUserId,
          generation: generation,
          dateKey: dateKey,
          startDateMutationVersion: startDateMutationVersion,
          checkpoint: updated,
        );
        if (persisted != _PersistStatus.saved) {
          return _nonSavedResultForDate(
            persisted,
            dateKey: dateKey,
            syncedRecord: remote,
          );
        }
        if (!_followUpRequested) {
          _dirtySince ??= now;
          _scheduleDebounceIfNeeded(
            ownerUserId: ownerUserId,
            generation: generation,
            now: now,
          );
        }
        return StepSyncResult(
          outcome: StepSyncOutcome.reconciledRemoteDevice,
          checkpoint: updated,
          syncedRecord: remote,
          reanchorActiveCheckpoint: false,
        );
      }

      final reanchored = DailyStepCheckpoint(
        ownerUserId: ownerUserId,
        calendarDate: remote.calendarDate,
        accumulatedSteps: remote.stepCount,
        sensorKind: active.sensorKind,
        lastCounterValue: null,
        lastEventTimestamp: null,
        lastElapsedRealtimeMs: null,
        updatedAt: now,
        lastSyncedSteps: remote.stepCount,
        lastSyncedRecordId: remote.id,
        lastSyncedUpdatedAt: remote.updatedAt,
        pendingSync: false,
        isManualBaseline: false,
        manualBaselineUpdatedAt: null,
        lastAppliedSpoolSequence: active.lastAppliedSpoolSequence,
      );
      final persisted = await _persistCheckpointForDateIfStillValid(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        checkpoint: reanchored,
      );
      if (persisted != _PersistStatus.saved) {
        return _nonSavedResultForDate(
          persisted,
          dateKey: dateKey,
          syncedRecord: remote,
        );
      }
      _dirtySince = null;
      return StepSyncResult(
        outcome: StepSyncOutcome.reconciledRemoteDevice,
        checkpoint: reanchored,
        syncedRecord: remote,
        reanchorActiveCheckpoint: true,
      );
    }

    if (remaining != null && !_followUpRequested) {
      _dirtySince ??= now;
      _scheduleDebounceIfNeeded(
        ownerUserId: ownerUserId,
        generation: generation,
        now: now,
      );
    }

    return StepSyncResult(
      outcome: StepSyncOutcome.reconciledRemoteDevice,
      checkpoint: _currentCheckpoint,
      syncedRecord: remote,
      reanchorActiveCheckpoint: false,
    );
  }

  Future<StepSyncResult> _reconcileBatchRemoteDeletion({
    required String ownerUserId,
    required int generation,
    required String dateKey,
    required int startDateMutationVersion,
    required PendingStepSyncBatch sentBatch,
  }) async {
    final now = _clock();
    var grewInFlight = false;
    final queueUpdate = await _syncQueueStore!.updateBatch(
      ownerUserId: ownerUserId,
      calendarDate: sentBatch.calendarDate,
      transform: (existing) {
        if (existing.batchId == sentBatch.batchId) {
          return null;
        }
        grewInFlight = true;
        return existing.withClearedBaseline(updatedAt: now);
      },
    );
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return const StepSyncResult(
        outcome: StepSyncOutcome.rejectedOwnerMismatch,
        failureKind: DailyStepsFailureKind.ownershipMismatch,
      );
    }
    if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
      return _supersededManualResultForDate(dateKey);
    }
    if (queueUpdate case StepSyncQueueStoreFailure<PendingStepSyncBatch?>(
      :final kind,
    )) {
      _recordQueueStoreFailure(
        kind,
        operation: 'remote_delete_update',
        calendarDate: sentBatch.calendarDate,
      );
      _notifyStateObserver(null);
      return StepSyncResult(
        outcome: StepSyncOutcome.localSaveFailed,
        checkpoint: _currentCheckpoint,
        failureKind: DailyStepsFailureKind.unavailable,
      );
    }

    _queueHealthFailure = null;
    final remaining =
        (queueUpdate as StepSyncQueueStoreSuccess<PendingStepSyncBatch?>).value;
    if (remaining == null) {
      _removeInMemoryBatch(sentBatch.calendarDate);
    } else {
      _upsertInMemoryBatch(remaining);
    }

    final active = _currentCheckpoint;
    if (active != null && active.calendarDate == sentBatch.calendarDate) {
      if (grewInFlight) {
        final updated = active.copyWith(
          updatedAt: now,
          clearLastSyncedSteps: true,
          clearLastSyncedRecordId: true,
          clearLastSyncedUpdatedAt: true,
          pendingSync: true,
          isManualBaseline: false,
        );
        final persisted = await _persistCheckpointForDateIfStillValid(
          ownerUserId: ownerUserId,
          generation: generation,
          dateKey: dateKey,
          startDateMutationVersion: startDateMutationVersion,
          checkpoint: updated,
        );
        if (persisted != _PersistStatus.saved) {
          return _nonSavedResultForDate(persisted, dateKey: dateKey);
        }
        if (!_followUpRequested) {
          _dirtySince ??= now;
          _scheduleDebounceIfNeeded(
            ownerUserId: ownerUserId,
            generation: generation,
            now: now,
          );
        }
        return StepSyncResult(
          outcome: StepSyncOutcome.reconciledRemoteDeletion,
          checkpoint: updated,
          reanchorActiveCheckpoint: false,
        );
      }

      final resetCheckpoint = DailyStepCheckpoint(
        ownerUserId: ownerUserId,
        calendarDate: sentBatch.calendarDate,
        accumulatedSteps: 0,
        sensorKind: active.sensorKind,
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
        lastAppliedSpoolSequence: active.lastAppliedSpoolSequence,
      );
      final persisted = await _persistCheckpointForDateIfStillValid(
        ownerUserId: ownerUserId,
        generation: generation,
        dateKey: dateKey,
        startDateMutationVersion: startDateMutationVersion,
        checkpoint: resetCheckpoint,
      );
      if (persisted != _PersistStatus.saved) {
        return _nonSavedResultForDate(persisted, dateKey: dateKey);
      }
      _dirtySince = null;
      return StepSyncResult(
        outcome: StepSyncOutcome.reconciledRemoteDeletion,
        checkpoint: resetCheckpoint,
        reanchorActiveCheckpoint: true,
      );
    }

    if (grewInFlight && !_followUpRequested) {
      _dirtySince ??= now;
      _scheduleDebounceIfNeeded(
        ownerUserId: ownerUserId,
        generation: generation,
        now: now,
      );
    }

    return StepSyncResult(
      outcome: StepSyncOutcome.reconciledRemoteDeletion,
      checkpoint: _currentCheckpoint,
      reanchorActiveCheckpoint: false,
    );
  }

  Future<void> _recordBatchAttemptFailure({
    required String ownerUserId,
    required int generation,
    required String dateKey,
    required int startDateMutationVersion,
    required DateTime calendarDate,
    required DailyStepsFailureKind failureKind,
  }) async {
    final queueStore = _syncQueueStore;
    if (queueStore == null) return;
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return;
    }
    if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
      return;
    }
    final failureClass = StepSyncRetryPolicy.classifyFailure(failureKind);
    if (failureClass == StepSyncFailureClass.authentication) {
      _authSessionConfirmedForRetry = false;
    } else if (failureClass == StepSyncFailureClass.permissionOrOwnership) {
      _permissionReconciledForRetry = false;
    }

    final attemptedAt = _clock().toUtc();
    DateTime? computedNextRetryAt;
    int? computedAttemptCount;
    final updated = await queueStore.updateBatch(
      ownerUserId: ownerUserId,
      calendarDate: calendarDate,
      transform: (existing) {
        final nextAttemptCount = existing.attemptCount < maxStepCount
            ? existing.attemptCount + 1
            : maxStepCount;
        final nextRetryAt = retryPolicy.computeNextRetryAt(
          failureKind: failureKind,
          nextAttemptCount: nextAttemptCount,
          attemptedAt: attemptedAt,
        );
        computedAttemptCount = nextAttemptCount;
        computedNextRetryAt = nextRetryAt;
        return existing.recordAttemptFailure(
          failureKind: failureKind,
          attemptedAt: attemptedAt,
          nextRetryAt: nextRetryAt,
        );
      },
    );
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return;
    }
    if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
      return;
    }
    switch (updated) {
      case StepSyncQueueStoreSuccess<PendingStepSyncBatch?>(:final value):
        _queueHealthFailure = null;
        if (value != null) {
          _upsertInMemoryBatch(value);
        }
      case StepSyncQueueStoreFailure<PendingStepSyncBatch?>(:final kind):
        _recordQueueStoreFailure(
          kind,
          operation: 'record_failure',
          calendarDate: calendarDate,
        );
    }

    final diagnosticCategory = switch (failureClass) {
      StepSyncFailureClass.authentication =>
        StepSyncDiagnosticCategory.authenticationPause,
      StepSyncFailureClass.permissionOrOwnership =>
        StepSyncDiagnosticCategory.permissionOrOwnershipBlock,
      StepSyncFailureClass.authoritativeConflict =>
        StepSyncDiagnosticCategory.authoritativeRecordConflict,
      StepSyncFailureClass.transient ||
      StepSyncFailureClass.permanentInvalidData =>
        StepSyncDiagnosticCategory.remoteSyncFailure,
    };
    _recordDiagnostic(
      category: diagnosticCategory,
      code: 'remote_${failureKind.name}',
      calendarDate: calendarDate,
      attemptCount: computedAttemptCount,
      nextRetryAt: computedNextRetryAt,
    );
  }

  Future<_PersistStatus> _persistCheckpointForDateIfStillValid({
    required String ownerUserId,
    required int generation,
    required String dateKey,
    required int startDateMutationVersion,
    required DailyStepCheckpoint checkpoint,
  }) async {
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return _PersistStatus.ownerChanged;
    }
    if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
      return _PersistStatus.supersededByManual;
    }
    final saved = await _checkpointStore.save(checkpoint);
    if (saved case StepCheckpointStoreFailure<void>(:final kind)) {
      _recordDiagnostic(
        category: StepSyncDiagnosticCategory.localCheckpointPersistenceFailure,
        code: 'checkpoint_save_${kind.name}',
        calendarDate: checkpoint.calendarDate,
      );
      return _PersistStatus.storageFailed;
    }
    if (_attachmentGeneration != generation || !_isAttachedOwner(ownerUserId)) {
      return _PersistStatus.ownerChanged;
    }
    if ((_dateMutationVersions[dateKey] ?? 0) != startDateMutationVersion) {
      return _PersistStatus.supersededByManual;
    }
    _currentCheckpoint = checkpoint;
    return _PersistStatus.saved;
  }

  StepSyncResult _nonSavedResultForDate(
    _PersistStatus status, {
    required String dateKey,
    DailyStepRecord? syncedRecord,
  }) => switch (status) {
    _PersistStatus.ownerChanged => const StepSyncResult(
      outcome: StepSyncOutcome.rejectedOwnerMismatch,
      failureKind: DailyStepsFailureKind.ownershipMismatch,
    ),
    _PersistStatus.supersededByManual => _supersededManualResultForDate(
      dateKey,
    ),
    _PersistStatus.storageFailed || _PersistStatus.saved => StepSyncResult(
      outcome: StepSyncOutcome.localSaveFailed,
      checkpoint: _currentCheckpoint,
      syncedRecord: syncedRecord,
      failureKind: DailyStepsFailureKind.unavailable,
    ),
  };

  StepSyncResult _supersededManualResultForDate(String dateKey) {
    final active = _currentCheckpoint;
    final affectsActive =
        active != null && formatStepsDate(active.calendarDate) == dateKey;
    return StepSyncResult(
      outcome: (_dateLastMutationWasDeletion[dateKey] ?? false)
          ? StepSyncOutcome.reconciledManualDeletion
          : StepSyncOutcome.reconciledManualAuthoritative,
      checkpoint: active,
      reanchorActiveCheckpoint: affectsActive,
    );
  }

  void _recordQueueStoreFailure(
    StepSyncQueueStoreFailureKind kind, {
    required String operation,
    DateTime? calendarDate,
  }) {
    _queueHealthFailure = kind;
    final category = switch (kind) {
      StepSyncQueueStoreFailureKind.corruptStorage =>
        StepSyncDiagnosticCategory.pendingQueueCorruption,
      StepSyncQueueStoreFailureKind.capacityExceeded =>
        StepSyncDiagnosticCategory.pendingQueueCapacityExhausted,
      StepSyncQueueStoreFailureKind.storageUnavailable ||
      StepSyncQueueStoreFailureKind.invalidOwner ||
      StepSyncQueueStoreFailureKind.invalidData =>
        StepSyncDiagnosticCategory.pendingQueueCorruption,
    };
    _recordDiagnostic(
      category: category,
      code: 'queue_${operation}_${kind.name}',
      calendarDate: calendarDate,
    );
  }

  void _recordDiagnostic({
    required StepSyncDiagnosticCategory category,
    required String code,
    DateTime? calendarDate,
    int? attemptCount,
    DateTime? nextRetryAt,
  }) {
    _diagnostics.record(
      category: category,
      occurredAt: _clock(),
      code: code,
      calendarDate: calendarDate,
      attemptCount: attemptCount,
      nextRetryAt: nextRetryAt,
    );
  }

  void _notifyStateObserver(StepSyncResult? result) {
    final observer = _stateObserver;
    if (observer == null) return;
    try {
      observer(result);
    } on Object {
      // Observer errors must never interrupt durable sync state transitions.
    }
  }

  bool _shouldHaltQueuePassOnFailure(DailyStepsFailureKind? kind) =>
      switch (kind) {
        DailyStepsFailureKind.unavailable ||
        DailyStepsFailureKind.unexpected ||
        DailyStepsFailureKind.unauthenticated ||
        DailyStepsFailureKind.permissionDenied ||
        DailyStepsFailureKind.ownershipMismatch ||
        null => true,
        DailyStepsFailureKind.conflict ||
        DailyStepsFailureKind.invalidData ||
        DailyStepsFailureKind.notFound => false,
      };

  PendingStepSyncBatch? _findQueuedBatch(DateTime calendarDate) {
    final normalized = stepsCalendarDate(calendarDate);
    for (final batch in _pendingBatches) {
      if (batch.calendarDate == normalized) {
        return batch;
      }
    }
    return null;
  }

  PendingStepSyncBatch _latestBatchOrFallback(PendingStepSyncBatch fallback) =>
      _findQueuedBatch(fallback.calendarDate) ?? fallback;

  int _latestTargetForBatch(PendingStepSyncBatch fallback) {
    var best = fallback.targetStepCount;
    final queued = _findQueuedBatch(fallback.calendarDate);
    if (queued != null && queued.targetStepCount > best) {
      best = queued.targetStepCount;
    }
    final active = _currentCheckpoint;
    if (active != null &&
        active.calendarDate == fallback.calendarDate &&
        active.accumulatedSteps > best) {
      best = active.accumulatedSteps;
    }
    return best;
  }

  void _upsertInMemoryBatch(PendingStepSyncBatch batch) {
    final next = <PendingStepSyncBatch>[
      for (final existing in _pendingBatches)
        if (existing.calendarDate != batch.calendarDate) existing,
      batch,
    ]..sort((a, b) => a.calendarDate.compareTo(b.calendarDate));
    _pendingBatches = List<PendingStepSyncBatch>.unmodifiable(next);
  }

  void _removeInMemoryBatch(DateTime calendarDate) {
    final normalized = stepsCalendarDate(calendarDate);
    if (!_pendingBatches.any((batch) => batch.calendarDate == normalized)) {
      return;
    }
    final next = <PendingStepSyncBatch>[
      for (final existing in _pendingBatches)
        if (existing.calendarDate != normalized) existing,
    ];
    _pendingBatches = List<PendingStepSyncBatch>.unmodifiable(next);
  }
}

enum _PersistStatus { saved, ownerChanged, supersededByManual, storageFailed }
