import 'dart:math';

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
  bool get canManageCustomExercises => _activeUserId != null;

  String? get _activeUserId {
    final userId = customGateway?.authenticatedUserId;
    return userId != null && _uuid.hasMatch(userId) ? userId : null;
  }

  @override
  bool canManageExercise(Exercise exercise) =>
      exercise.source == ExerciseSource.custom &&
      _sameUuid(exercise.ownerUserId, _activeUserId);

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
    if (!_uuid.hasMatch(exerciseId)) {
      return const domain.ExerciseRepositorySuccess(null);
    }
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
    final userId = _activeUserId;
    if (userId == null) {
      return const domain.ExerciseRepositoryFailure(
        domain.ExerciseRepositoryFailureKind.unauthenticated,
      );
    }
    try {
      final rows = await gateway.selectOwned(userId);
      if (!_sameUuid(gateway.authenticatedUserId, userId)) {
        return const domain.ExerciseRepositoryFailure(
          domain.ExerciseRepositoryFailureKind.ownershipMismatch,
        );
      }
      final exercises = rows
          .map((row) => _parseCustomExercise(row, userId))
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

  @override
  Future<domain.ExerciseRepositoryResult<Exercise>> createCustomExercise(
    domain.ExerciseDraft draft,
  ) async {
    final gateway = customGateway;
    final userId = _activeUserId;
    if (gateway == null) {
      return _failure(domain.ExerciseRepositoryFailureKind.unavailable);
    }
    if (userId == null) {
      return _failure(domain.ExerciseRepositoryFailureKind.unauthenticated);
    }
    try {
      final existing = await getCustomExercises();
      if (existing case domain.ExerciseRepositoryFailure<List<Exercise>>(
        :final kind,
      )) {
        return _failure(kind);
      }
      if (!_sameUuid(gateway.authenticatedUserId, userId)) {
        return _failure(domain.ExerciseRepositoryFailureKind.ownershipMismatch);
      }
      final exercises =
          (existing as domain.ExerciseRepositorySuccess<List<Exercise>>).value;
      if (_duplicateName(exercises, draft.name)) {
        return _failure(domain.ExerciseRepositoryFailureKind.duplicateName);
      }
      final exercise = Exercise(
        id: _newUuid(),
        name: draft.name,
        categoryId: draft.categoryId,
        description: draft.description,
        instructions: draft.instructions,
        primaryMuscles: draft.primaryMuscles,
        secondaryMuscles: draft.secondaryMuscles,
        equipment: draft.equipment,
        difficulty: draft.difficulty,
        type: draft.type,
        source: ExerciseSource.custom,
        ownerUserId: userId,
        defaultLoadType: draft.defaultLoadType,
        defaultLoadBasis: draft.defaultLoadBasis,
      );
      _validateForStorage(exercise);
      final row = await gateway.insertOwned(userId, _toStorageRow(exercise));
      if (!_sameUuid(gateway.authenticatedUserId, userId)) {
        return _failure(domain.ExerciseRepositoryFailureKind.ownershipMismatch);
      }
      return domain.ExerciseRepositorySuccess(
        _parseCustomExercise(row, userId),
      );
    } on ExerciseValidationException {
      return _failure(domain.ExerciseRepositoryFailureKind.invalidData);
    } on CustomExerciseGatewayException catch (error) {
      return _failure(error.kind);
    } on FormatException {
      return _failure(domain.ExerciseRepositoryFailureKind.invalidData);
    } catch (_) {
      return _failure(domain.ExerciseRepositoryFailureKind.unexpected);
    }
  }

  @override
  Future<domain.ExerciseRepositoryResult<Exercise>> updateCustomExercise(
    Exercise exercise,
  ) async {
    final gateway = customGateway;
    final userId = _activeUserId;
    if (gateway == null) {
      return _failure(domain.ExerciseRepositoryFailureKind.unavailable);
    }
    if (userId == null) {
      return _failure(domain.ExerciseRepositoryFailureKind.unauthenticated);
    }
    if (!canManageExercise(exercise)) {
      return _failure(domain.ExerciseRepositoryFailureKind.ownershipMismatch);
    }
    try {
      _validateForStorage(exercise);
      final existing = await getCustomExercises();
      if (existing case domain.ExerciseRepositoryFailure<List<Exercise>>(
        :final kind,
      )) {
        return _failure(kind);
      }
      if (!_sameUuid(gateway.authenticatedUserId, userId)) {
        return _failure(domain.ExerciseRepositoryFailureKind.ownershipMismatch);
      }
      final exercises =
          (existing as domain.ExerciseRepositorySuccess<List<Exercise>>).value;
      if (_duplicateName(exercises, exercise.name, exceptId: exercise.id)) {
        return _failure(domain.ExerciseRepositoryFailureKind.duplicateName);
      }
      final row = await gateway.updateOwned(
        userId,
        exercise.id,
        _toStorageRow(exercise),
      );
      if (!_sameUuid(gateway.authenticatedUserId, userId)) {
        return _failure(domain.ExerciseRepositoryFailureKind.ownershipMismatch);
      }
      if (row == null) {
        return _failure(domain.ExerciseRepositoryFailureKind.ownershipMismatch);
      }
      return domain.ExerciseRepositorySuccess(
        _parseCustomExercise(row, userId),
      );
    } on ExerciseValidationException {
      return _failure(domain.ExerciseRepositoryFailureKind.invalidData);
    } on CustomExerciseGatewayException catch (error) {
      return _failure(error.kind);
    } on FormatException {
      return _failure(domain.ExerciseRepositoryFailureKind.invalidData);
    } catch (_) {
      return _failure(domain.ExerciseRepositoryFailureKind.unexpected);
    }
  }

  @override
  Future<domain.ExerciseRepositoryResult<void>> deleteCustomExercise(
    String id,
  ) async {
    final gateway = customGateway;
    final userId = _activeUserId;
    if (gateway == null) {
      return _failure(domain.ExerciseRepositoryFailureKind.unavailable);
    }
    if (userId == null) {
      return _failure(domain.ExerciseRepositoryFailureKind.unauthenticated);
    }
    if (!_uuid.hasMatch(id)) {
      return _failure(domain.ExerciseRepositoryFailureKind.invalidData);
    }
    try {
      final result = await getCustomExercises();
      if (result case domain.ExerciseRepositoryFailure<List<Exercise>>(
        :final kind,
      )) {
        return _failure(kind);
      }
      if (!_sameUuid(gateway.authenticatedUserId, userId)) {
        return _failure(domain.ExerciseRepositoryFailureKind.ownershipMismatch);
      }
      final exercises =
          (result as domain.ExerciseRepositorySuccess<List<Exercise>>).value;
      if (!exercises.any(
        (exercise) => exercise.id == id && canManageExercise(exercise),
      )) {
        return _failure(domain.ExerciseRepositoryFailureKind.ownershipMismatch);
      }
      final deleted = await gateway.deleteOwned(userId, id);
      if (!_sameUuid(gateway.authenticatedUserId, userId)) {
        return _failure(domain.ExerciseRepositoryFailureKind.ownershipMismatch);
      }
      if (!deleted) {
        return _failure(domain.ExerciseRepositoryFailureKind.ownershipMismatch);
      }
      return const domain.ExerciseRepositorySuccess(null);
    } on CustomExerciseGatewayException catch (error) {
      return _failure(error.kind);
    } catch (_) {
      return _failure(domain.ExerciseRepositoryFailureKind.unexpected);
    }
  }
}

domain.ExerciseRepositoryFailure<T> _failure<T>(
  domain.ExerciseRepositoryFailureKind kind,
) => domain.ExerciseRepositoryFailure<T>(kind);

Exercise _parseCustomExercise(ExerciseDataRow row, String userId) {
  final exercise = Exercise.fromJson(row);
  if (exercise.source != ExerciseSource.custom ||
      !_sameUuid(exercise.ownerUserId, userId)) {
    throw const ExerciseValidationException(
      'owner_user_id',
      'Custom exercise owner does not match the active account.',
    );
  }
  if (!ExerciseCatalog.categories.any(
    (category) => category.id == exercise.categoryId,
  )) {
    throw const ExerciseValidationException(
      'category_id',
      'Custom exercise references an unknown category.',
    );
  }
  _validateForStorage(exercise);
  return exercise;
}

void _validateForStorage(Exercise exercise) {
  if (exercise.source != ExerciseSource.custom ||
      exercise.instructions.length > 20 ||
      exercise.primaryMuscles.length > 10) {
    throw const ExerciseValidationException(
      'exercise',
      'The exercise exceeds storage limits.',
    );
  }
}

ExerciseDataRow _toStorageRow(Exercise exercise) => {
  'id': exercise.id,
  'name': exercise.name.trim(),
  'category_id': exercise.categoryId,
  'description': exercise.description.trim(),
  'instructions': exercise.instructions,
  'primary_muscles': exercise.primaryMuscles,
  'secondary_muscles': exercise.secondaryMuscles,
  'equipment': exercise.equipment
      .map(
        (value) => value.name.replaceAllMapped(
          RegExp(r'[A-Z]'),
          (match) => '_${match[0]!.toLowerCase()}',
        ),
      )
      .toList(growable: false),
  'difficulty': exercise.difficulty.name,
  'exercise_type': exercise.type.name,
  'default_load_type': exercise.defaultLoadType?.storageValue,
  'default_load_basis': exercise.defaultLoadBasis?.storageValue,
};

bool _duplicateName(List<Exercise> exercises, String name, {String? exceptId}) {
  final normalized = name.trim().toLowerCase();
  return exercises.any(
    (exercise) =>
        exercise.id != exceptId &&
        exercise.name.trim().toLowerCase() == normalized,
  );
}

String _newUuid() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

Exercise? _findById(List<Exercise> exercises, String exerciseId) {
  for (final exercise in exercises) {
    if (exercise.id == exerciseId) return exercise;
  }
  return null;
}

bool _sameUuid(Object? left, String? right) =>
    left is String &&
    right != null &&
    left.toLowerCase() == right.toLowerCase();

final RegExp _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);
