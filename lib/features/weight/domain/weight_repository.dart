import 'weight_goal.dart';
import 'weight_record.dart';

abstract interface class WeightRecordRepository {
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft);
  Future<WeightResult<WeightRecord?>> get(String id);
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  });
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  });

  /// Newest first, with an exclusive `(measuredOn, id)` cursor.
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  });

  Future<WeightResult<WeightRecord?>> getLatest();
}

abstract interface class WeightGoalRepository {
  Future<WeightResult<WeightGoal?>> getCurrent();
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft);
  Future<WeightResult<WeightGoal>> update(
    String id,
    WeightGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  });
}

class WeightRepositories {
  const WeightRepositories({
    required this.records,
    required this.goals,
    this.authenticatedUserId,
  });
  final WeightRecordRepository records;
  final WeightGoalRepository goals;

  /// Reads the current owner from the same authenticated client used by both
  /// repositories. UI caches use it only to invalidate stale display state.
  final String? Function()? authenticatedUserId;

  String? get currentUserId => authenticatedUserId?.call();
}

enum WeightFailureKind {
  unauthenticated,
  ownershipMismatch,
  permissionDenied,
  notFound,
  invalidData,
  conflict,
  unavailable,
  unexpected,
}

sealed class WeightResult<T> {
  const WeightResult();
}

final class WeightSuccess<T> extends WeightResult<T> {
  const WeightSuccess(this.value);
  final T value;
}

final class WeightFailure<T> extends WeightResult<T> {
  const WeightFailure(this.kind);
  final WeightFailureKind kind;
}
