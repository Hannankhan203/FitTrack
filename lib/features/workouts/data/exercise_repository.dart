import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart' as domain;
import 'custom_exercise_gateway.dart';
import 'exercise_catalog.dart';

/// Local-first repository: all built-ins are available synchronously/offline.
class LocalExerciseRepository implements domain.ExerciseRepository {
  const LocalExerciseRepository({this.customGateway});

  final CustomExerciseGateway? customGateway;

  @override
  List<ExerciseCategory> get categories => ExerciseCatalog.categories;

  @override
  List<Exercise> getAllBuiltInExercises() => ExerciseCatalog.builtInExercises;

  @override
  List<Exercise> getBuiltInExercisesByCategory(String categoryId) =>
      List.unmodifiable(
        ExerciseCatalog.builtInExercises.where(
          (exercise) => exercise.categoryId == categoryId,
        ),
      );

  @override
  Exercise? getBuiltInExerciseById(String exerciseId) {
    for (final exercise in ExerciseCatalog.builtInExercises) {
      if (exercise.id == exerciseId) return exercise;
    }
    return null;
  }

  @override
  Future<domain.ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  ) async {
    final builtIn = getBuiltInExerciseById(exerciseId);
    if (builtIn != null) return domain.ExerciseRepositorySuccess(builtIn);
    final customResult = await getCustomExercises();
    return switch (customResult) {
      domain.ExerciseRepositoryFailure(:final kind) =>
        domain.ExerciseRepositoryFailure(kind),
      domain.ExerciseRepositorySuccess(:final value) =>
        domain.ExerciseRepositorySuccess(_findById(value, exerciseId)),
    };
  }

  @override
  Future<domain.ExerciseRepositoryResult<List<Exercise>>>
  getCustomExercises() async {
    final gateway = customGateway;
    if (gateway == null) {
      return const domain.ExerciseRepositoryFailure(
        domain.ExerciseRepositoryFailureKind.unavailable,
      );
    }
    final userId = gateway.authenticatedUserId;
    if (userId == null || !_uuid.hasMatch(userId)) {
      return const domain.ExerciseRepositoryFailure(
        domain.ExerciseRepositoryFailureKind.unauthenticated,
      );
    }
    try {
      final rows = await gateway.selectOwned(userId);
      if (gateway.authenticatedUserId != userId) {
        return const domain.ExerciseRepositoryFailure(
          domain.ExerciseRepositoryFailureKind.ownershipMismatch,
        );
      }
      final categoryIds = categories.map((category) => category.id).toSet();
      final exercises = rows
          .map((row) {
            final exercise = Exercise.fromJson(row);
            if (exercise.source != ExerciseSource.custom ||
                exercise.ownerUserId != userId) {
              throw const ExerciseValidationException(
                'owner_user_id',
                'Custom exercise owner does not match the active account.',
              );
            }
            if (!categoryIds.contains(exercise.categoryId)) {
              throw const ExerciseValidationException(
                'category_id',
                'Custom exercise references an unknown category.',
              );
            }
            return exercise;
          })
          .toList(growable: false);
      return domain.ExerciseRepositorySuccess(List.unmodifiable(exercises));
    } on CustomExerciseGatewayException catch (error) {
      return domain.ExerciseRepositoryFailure(error.kind);
    } on ExerciseValidationException {
      return const domain.ExerciseRepositoryFailure(
        domain.ExerciseRepositoryFailureKind.invalidData,
      );
    } on FormatException {
      return const domain.ExerciseRepositoryFailure(
        domain.ExerciseRepositoryFailureKind.invalidData,
      );
    } catch (_) {
      return const domain.ExerciseRepositoryFailure(
        domain.ExerciseRepositoryFailureKind.unexpected,
      );
    }
  }
}

Exercise? _findById(List<Exercise> exercises, String exerciseId) {
  for (final exercise in exercises) {
    if (exercise.id == exerciseId) return exercise;
  }
  return null;
}

final RegExp _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);
