import 'hydration_entry.dart';
import 'hydration_goal.dart';

abstract interface class HydrationEntryRepository {
  Future<HydrationResult<HydrationEntry>> create(HydrationEntryDraft draft);
  Future<HydrationResult<HydrationEntry>> update(
    String id,
    HydrationEntryDraft draft, {
    required DateTime expectedUpdatedAt,
  });
  Future<HydrationResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  });
  Future<HydrationResult<List<HydrationEntry>>> getForDate(DateTime date);

  /// Newest-first; the exclusive cursor is `(consumedDate, id)`.
  Future<HydrationResult<List<HydrationEntry>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  });
  Future<HydrationResult<int>> totalForDate(DateTime date);
}

abstract interface class HydrationGoalRepository {
  Future<HydrationResult<HydrationGoal?>> getCurrent();
  Future<HydrationResult<HydrationGoal>> create(HydrationGoalDraft draft);
  Future<HydrationResult<HydrationGoal>> update(
    HydrationGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  });
}

sealed class HydrationResult<T> {
  const HydrationResult();
}

final class HydrationSuccess<T> extends HydrationResult<T> {
  const HydrationSuccess(this.value);
  final T value;
}

final class HydrationFailure<T> extends HydrationResult<T> {
  const HydrationFailure(this.kind);
  final HydrationFailureKind kind;
}

enum HydrationFailureKind {
  unauthenticated,
  permissionDenied,
  ownershipMismatch,
  notFound,
  invalidData,
  conflict,
  unavailable,
  unexpected,
}
