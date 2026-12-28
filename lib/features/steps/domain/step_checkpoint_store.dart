import 'daily_step_checkpoint.dart';

enum StepCheckpointStoreFailureKind {
  invalidOwner,
  invalidData,
  storageUnavailable,
}

sealed class StepCheckpointStoreResult<T> {
  const StepCheckpointStoreResult();
}

final class StepCheckpointStoreSuccess<T> extends StepCheckpointStoreResult<T> {
  const StepCheckpointStoreSuccess(this.value);
  final T value;
}

final class StepCheckpointStoreFailure<T> extends StepCheckpointStoreResult<T> {
  const StepCheckpointStoreFailure(this.kind);
  final StepCheckpointStoreFailureKind kind;
}

/// Owner-scoped local checkpoint storage contract.
///
/// Implementations must namespace persistence by authenticated `ownerUserId`,
/// never expose another account's checkpoint, and never report a failed write
/// as succeeded.
abstract interface class StepCheckpointStore {
  Future<StepCheckpointStoreResult<DailyStepCheckpoint?>> load({
    required String ownerUserId,
  });

  Future<StepCheckpointStoreResult<void>> save(DailyStepCheckpoint checkpoint);

  Future<StepCheckpointStoreResult<DailyStepCheckpoint>> update({
    required String ownerUserId,
    required DailyStepCheckpoint Function(DailyStepCheckpoint? existing)
    transform,
  });

  Future<StepCheckpointStoreResult<void>> clear({required String ownerUserId});
}
