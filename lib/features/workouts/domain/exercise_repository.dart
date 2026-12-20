import 'exercise.dart';
import 'exercise_category.dart';

abstract interface class ExerciseRepository {
  bool get canManageCustomExercises;

  bool canManageExercise(Exercise exercise);

  List<ExerciseCategory> get categories;

  List<Exercise> getAllBuiltInExercises();

  List<Exercise> getBuiltInExercisesByCategory(String categoryId);

  Exercise? getBuiltInExerciseById(String exerciseId);

  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  );

  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises();

  Future<ExerciseRepositoryResult<Exercise>> createCustomExercise(
    ExerciseDraft draft,
  );

  Future<ExerciseRepositoryResult<Exercise>> updateCustomExercise(
    Exercise exercise,
  );

  Future<ExerciseRepositoryResult<void>> deleteCustomExercise(String id);
}

/// User-entered values for creating a custom exercise; ownership and ID are
/// assigned by the repository from the active session.
class ExerciseDraft {
  const ExerciseDraft({
    required this.name,
    required this.categoryId,
    required this.description,
    required this.instructions,
    required this.primaryMuscles,
    required this.secondaryMuscles,
    required this.equipment,
    required this.difficulty,
    required this.type,
    this.defaultLoadType,
    this.defaultLoadBasis,
  });

  final String name;
  final String categoryId;
  final String description;
  final List<String> instructions;
  final List<String> primaryMuscles;
  final List<String> secondaryMuscles;
  final List<Equipment> equipment;
  final ExerciseDifficulty difficulty;
  final ExerciseType type;
  final WorkoutLoadType? defaultLoadType;
  final WorkoutLoadBasis? defaultLoadBasis;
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
  duplicateName,
  unavailable,
  unexpected,
}
