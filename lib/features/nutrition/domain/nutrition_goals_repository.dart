import 'nutrition_goals.dart';

abstract interface class NutritionGoalsRepository {
  String? get currentUserId;
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent();
  Future<NutritionGoalsResult<NutritionGoals>> save(
    NutritionGoalsDraft draft, {
    DateTime? expectedUpdatedAt,
  });
}

sealed class NutritionGoalsResult<T> {
  const NutritionGoalsResult();
}

final class NutritionGoalsSuccess<T> extends NutritionGoalsResult<T> {
  const NutritionGoalsSuccess(this.value);
  final T value;
}

final class NutritionGoalsFailure<T> extends NutritionGoalsResult<T> {
  const NutritionGoalsFailure(this.kind);
  final NutritionGoalsFailureKind kind;
}

enum NutritionGoalsFailureKind {
  unauthenticated,
  ownershipMismatch,
  permissionDenied,
  invalidData,
  conflict,
  unavailable,
  unexpected,
}
