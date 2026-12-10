import 'meal_entry.dart';

abstract interface class MealRepository {
  String? get currentUserId;
  Future<MealRepositoryResult<MealEntry>> add(MealEntryDraft draft);
  Future<MealRepositoryResult<List<MealEntry>>> listForDate(
    DateTime date, {
    MealType? mealType,
    int limit = 100,
  });
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  });
  Future<MealRepositoryResult<MealEntry>> update(
    String id,
    MealEntryDraft draft, {
    DateTime? expectedUpdatedAt,
  });
  Future<MealRepositoryResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  });
}

sealed class MealRepositoryResult<T> {
  const MealRepositoryResult();
}

final class MealRepositorySuccess<T> extends MealRepositoryResult<T> {
  const MealRepositorySuccess(this.value);
  final T value;
}

final class MealRepositoryFailure<T> extends MealRepositoryResult<T> {
  const MealRepositoryFailure(this.kind);
  final MealRepositoryFailureKind kind;
}

enum MealRepositoryFailureKind {
  unauthenticated,
  permissionDenied,
  ownershipMismatch,
  invalidData,
  notFound,
  conflict,
  unavailable,
  unexpected,
}
