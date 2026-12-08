import 'exercise.dart';
import 'exercise_category.dart';

abstract interface class ExerciseRepository {
  List<ExerciseCategory> get categories;

  List<Exercise> getAllBuiltInExercises();

  List<Exercise> getBuiltInExercisesByCategory(String categoryId);

  Exercise? getBuiltInExerciseById(String exerciseId);

  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  );

  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises();
}

sealed class ExerciseRepositoryResult<T> {
  const ExerciseRepositoryResult();
}

class ExerciseRepositorySuccess<T> extends ExerciseRepositoryResult<T> {
  const ExerciseRepositorySuccess(this.value);

  final T value;
}

class ExerciseRepositoryFailure<T> extends ExerciseRepositoryResult<T> {
  const ExerciseRepositoryFailure(this.kind);

  final ExerciseRepositoryFailureKind kind;
}

enum ExerciseRepositoryFailureKind {
  unauthenticated,
  permissionDenied,
  ownershipMismatch,
  invalidData,
  unavailable,
  unexpected,
}
