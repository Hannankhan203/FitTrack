import 'pending_step_sync_batch.dart';

enum StepSyncQueueStoreFailureKind {
  invalidOwner,
  invalidData,
  capacityExceeded,
  corruptStorage,
  storageUnavailable,
}

sealed class StepSyncQueueStoreResult<T> {
  const StepSyncQueueStoreResult();
}

final class StepSyncQueueStoreSuccess<T> extends StepSyncQueueStoreResult<T> {
  const StepSyncQueueStoreSuccess(this.value);
  final T value;
}

final class StepSyncQueueStoreFailure<T> extends StepSyncQueueStoreResult<T> {
  const StepSyncQueueStoreFailure(this.kind);
  final StepSyncQueueStoreFailureKind kind;
}

/// Owner-scoped durable pending step synchronization queue contract.
///
/// Implementations must namespace persistence by canonical lowercase
/// `ownerUserId`, preserve chronological ordering by calendar date, never merge
/// records across different accounts, never silently truncate unsynchronized
/// batches on capacity limits, and never silently wipe stored data on malformed
/// payloads or failed writes.
abstract interface class StepSyncQueueStore {
  int get maxPendingBatches;

  /// Loads all valid pending synchronization batches for [ownerUserId], sorted
  /// chronologically ascending by calendar date.
  Future<StepSyncQueueStoreResult<List<PendingStepSyncBatch>>> load({
    required String ownerUserId,
  });

  /// Atomically replaces [ownerUserId]'s durable queue with [batches], sorted
  /// chronologically ascending by calendar date.
  Future<StepSyncQueueStoreResult<List<PendingStepSyncBatch>>> saveAll({
    required String ownerUserId,
    required List<PendingStepSyncBatch> batches,
  });

  /// Enqueues [batch] or coalesces it into the existing batch for the same
  /// `(ownerUserId, calendarDate)` and persists the updated queue atomically.
  Future<StepSyncQueueStoreResult<PendingStepSyncBatch>> enqueueOrCoalesce({
    required PendingStepSyncBatch batch,
  });

  /// Atomically transforms the queued batch for `(ownerUserId, calendarDate)`.
  ///
  /// Returns `null` when no batch exists for [calendarDate] or when [transform]
  /// returns `null` to remove the entry.
  Future<StepSyncQueueStoreResult<PendingStepSyncBatch?>> updateBatch({
    required String ownerUserId,
    required DateTime calendarDate,
    required PendingStepSyncBatch? Function(PendingStepSyncBatch existing)
    transform,
  });

  /// Removes the queued batch for `(ownerUserId, calendarDate)`.
  ///
  /// When [expectedBatchId] is provided, removes the entry ONLY if the
  /// persisted batch's `batchId` still matches [expectedBatchId], preventing an
  /// older response from deleting a newer in-flight target. Returns `true` when
  /// a matching entry was removed and `false` when no matching entry was
  /// removed.
  Future<StepSyncQueueStoreResult<bool>> removeBatch({
    required String ownerUserId,
    required DateTime calendarDate,
    String? expectedBatchId,
  });

  /// Explicitly clears only [ownerUserId]'s durable queue key.
  Future<StepSyncQueueStoreResult<void>> clear({required String ownerUserId});
}
