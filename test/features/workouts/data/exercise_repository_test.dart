import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/workouts/data/custom_exercise_gateway.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';

const _userId = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  test(
    'built-in catalog is available offline without authentication',
    () async {
      const repository = LocalExerciseRepository();
      expect(repository.categories, hasLength(12));
      expect(repository.getAllBuiltInExercises(), hasLength(54));
      expect(repository.getBuiltInExercisesByCategory('biceps'), hasLength(5));
      expect(
        repository.getBuiltInExerciseById('barbell_curl')?.name,
        'Barbell Curl',
      );
      expect(repository.getBuiltInExerciseById('unknown'), isNull);
      expect(
        await repository.getExerciseById('barbell_curl'),
        isA<ExerciseRepositorySuccess<Exercise?>>().having(
          (result) => result.value?.name,
          'exercise name',
          'Barbell Curl',
        ),
      );
      expect(
        await repository.getCustomExercises(),
        isA<ExerciseRepositoryFailure<List<Exercise>>>().having(
          (result) => result.kind,
          'kind',
          ExerciseRepositoryFailureKind.unavailable,
        ),
      );
    },
  );

  test('returns only the active user custom exercises', () async {
    final gateway = _FakeCustomExerciseGateway(_userId)
      ..rows = [_customRow(_userId)];
    final repository = LocalExerciseRepository(customGateway: gateway);

    final result = await repository.getCustomExercises();

    expect(result, isA<ExerciseRepositorySuccess<List<Exercise>>>());
    final exercises =
        (result as ExerciseRepositorySuccess<List<Exercise>>).value;
    expect(exercises, hasLength(1));
    expect(exercises.single.id, '223e4567-e89b-42d3-a456-426614174001');
    expect(exercises.single.source, ExerciseSource.custom);
    expect(exercises.single.ownerUserId, _userId);
    expect(gateway.requestedUserId, _userId);
    expect(
      await repository.getExerciseById(exercises.single.id),
      isA<ExerciseRepositorySuccess<Exercise?>>().having(
        (result) => result.value?.name,
        'exercise name',
        'My Cable Press',
      ),
    );
  });

  test(
    'rejects a row whose owner does not match the authenticated user',
    () async {
      final gateway = _FakeCustomExerciseGateway(_userId)
        ..rows = [_customRow('323e4567-e89b-42d3-a456-426614174002')];
      final repository = LocalExerciseRepository(customGateway: gateway);

      final result = await repository.getCustomExercises();

      expect(result, isA<ExerciseRepositoryFailure<List<Exercise>>>());
      expect(
        (result as ExerciseRepositoryFailure<List<Exercise>>).kind,
        ExerciseRepositoryFailureKind.invalidData,
      );
    },
  );

  test(
    'returns empty custom list for a signed-in user with no records',
    () async {
      final repository = LocalExerciseRepository(
        customGateway: _FakeCustomExerciseGateway(_userId),
      );
      expect(
        await repository.getCustomExercises(),
        isA<ExerciseRepositorySuccess<List<Exercise>>>().having(
          (result) => result.value,
          'value',
          isEmpty,
        ),
      );
    },
  );

  test(
    'session change prevents returning previously scoped custom records',
    () async {
      final gateway = _FakeCustomExerciseGateway(_userId)
        ..rows = [_customRow(_userId)]
        ..changeUserAfterRead = true;
      final repository = LocalExerciseRepository(customGateway: gateway);

      final result = await repository.getCustomExercises();

      expect(
        (result as ExerciseRepositoryFailure<List<Exercise>>).kind,
        ExerciseRepositoryFailureKind.ownershipMismatch,
      );
      expect(repository.getAllBuiltInExercises(), hasLength(54));
    },
  );

  test('sanitizes custom query failures', () async {
    final gateway = _FakeCustomExerciseGateway(_userId)
      ..failure = const CustomExerciseGatewayException(
        ExerciseRepositoryFailureKind.permissionDenied,
      );
    final repository = LocalExerciseRepository(customGateway: gateway);
    final result = await repository.getCustomExercises();
    expect(
      (result as ExerciseRepositoryFailure<List<Exercise>>).kind,
      ExerciseRepositoryFailureKind.permissionDenied,
    );
  });
}

Map<String, dynamic> _customRow(String owner) => {
  'id': '223e4567-e89b-42d3-a456-426614174001',
  'user_id': owner,
  'name': 'My Cable Press',
  'category_id': 'chest',
  'description': 'A custom cable press variation.',
  'instructions': [
    'Set the pulleys at chest height.',
    'Press forward with control.',
  ],
  'primary_muscles': ['Chest'],
  'secondary_muscles': ['Triceps'],
  'equipment': ['cable_machine'],
  'difficulty': 'beginner',
  'exercise_type': 'strength',
  'created_at': '2026-12-08T00:00:00.000Z',
  'updated_at': '2026-12-08T00:00:00.000Z',
};

class _FakeCustomExerciseGateway implements CustomExerciseGateway {
  _FakeCustomExerciseGateway(this._userId);

  final String? _userId;
  bool changeUserAfterRead = false;
  bool _changedUser = false;

  @override
  String? get authenticatedUserId =>
      _changedUser ? '323e4567-e89b-42d3-a456-426614174002' : _userId;

  List<ExerciseDataRow> rows = [];
  Exception? failure;
  String? requestedUserId;

  @override
  Future<List<ExerciseDataRow>> selectOwned(String userId) async {
    requestedUserId = userId;
    if (failure case final error?) throw error;
    final result = List<ExerciseDataRow>.of(rows);
    _changedUser = changeUserAfterRead;
    return result;
  }
}
