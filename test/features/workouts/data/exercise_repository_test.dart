import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fittrack/features/workouts/data/custom_exercise_gateway.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/data/exercise_catalog.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';

const _userId = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  test(
    'Supabase custom-exercise gateway rejects a non-session owner',
    () async {
      final client = SupabaseClient(
        'https://fittrack-test.supabase.co',
        'test-publishable-key',
      );
      addTearDown(client.dispose);
      final gateway = SupabaseCustomExerciseGateway(client);

      await expectLater(
        gateway.selectOwned(_userId),
        throwsA(
          isA<CustomExerciseGatewayException>().having(
            (error) => error.kind,
            'failure kind',
            ExerciseRepositoryFailureKind.permissionDenied,
          ),
        ),
      );
    },
  );

  test(
    'built-in catalog is available offline without authentication',
    () async {
      const repository = LocalExerciseRepository();
      expect(repository.categories, hasLength(12));
      expect(repository.getAllBuiltInExercises(), hasLength(56));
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
        await repository.getExerciseById('missing_exercise'),
        isA<ExerciseRepositorySuccess<Exercise?>>().having(
          (result) => result.value,
          'exercise',
          isNull,
        ),
      );
      expect(
        await repository.getExerciseById(
          '223e4567-e89b-42d3-a456-426614174001',
        ),
        isA<ExerciseRepositoryFailure<Exercise?>>().having(
          (result) => result.kind,
          'kind',
          ExerciseRepositoryFailureKind.unavailable,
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
      expect(repository.getAllBuiltInExercises(), hasLength(56));
    },
  );

  test('creates a validated custom exercise for the current owner', () async {
    final gateway = _FakeCustomExerciseGateway(_userId);
    final repository = LocalExerciseRepository(customGateway: gateway);
    final result = await repository.createCustomExercise(_draft());

    expect(result, isA<ExerciseRepositorySuccess<Exercise>>());
    final exercise = (result as ExerciseRepositorySuccess<Exercise>).value;
    expect(exercise.source, ExerciseSource.custom);
    expect(exercise.ownerUserId, _userId);
    expect(exercise.id, matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(gateway.insertedRow?['user_id'], _userId);
    expect(gateway.insertedRow?.containsKey('source'), isFalse);
    expect(gateway.insertedRow?.containsKey('owner_user_id'), isFalse);
    expect(repository.canManageExercise(exercise), isTrue);
  });

  test('rejects invalid or duplicate names before writing', () async {
    final gateway = _FakeCustomExerciseGateway(_userId)
      ..rows = [_customRow(_userId)];
    final repository = LocalExerciseRepository(customGateway: gateway);
    final duplicate = await repository.createCustomExercise(
      _draft(name: ' my CABLE press '),
    );
    expect(
      (duplicate as ExerciseRepositoryFailure<Exercise>).kind,
      ExerciseRepositoryFailureKind.duplicateName,
    );
    final invalid = await repository.createCustomExercise(_draft(name: ' '));
    expect(
      (invalid as ExerciseRepositoryFailure<Exercise>).kind,
      ExerciseRepositoryFailureKind.invalidData,
    );
    expect(gateway.insertCount, 0);
  });

  test('updates and deletes owned custom exercises only', () async {
    final gateway = _FakeCustomExerciseGateway(_userId)
      ..rows = [_customRow(_userId)];
    final repository = LocalExerciseRepository(customGateway: gateway);
    final current = Exercise.fromJson(_customRow(_userId));
    final changed = Exercise(
      id: current.id,
      name: 'Cable Press Updated',
      categoryId: current.categoryId,
      description: 'Updated description.',
      instructions: const ['Set up carefully.', 'Press with control.'],
      primaryMuscles: current.primaryMuscles,
      secondaryMuscles: current.secondaryMuscles,
      equipment: current.equipment,
      difficulty: current.difficulty,
      type: current.type,
      source: ExerciseSource.custom,
      ownerUserId: _userId,
      createdAt: current.createdAt,
      updatedAt: current.updatedAt,
    );
    final update = await repository.updateCustomExercise(changed);
    expect(
      (update as ExerciseRepositorySuccess<Exercise>).value.name,
      changed.name,
    );
    expect(gateway.updatedUserId, _userId);

    final wrongOwner = Exercise(
      id: changed.id,
      name: changed.name,
      categoryId: changed.categoryId,
      description: changed.description,
      instructions: changed.instructions,
      primaryMuscles: changed.primaryMuscles,
      secondaryMuscles: changed.secondaryMuscles,
      equipment: changed.equipment,
      difficulty: changed.difficulty,
      type: changed.type,
      source: ExerciseSource.custom,
      ownerUserId: '323e4567-e89b-42d3-a456-426614174002',
    );
    final unauthorized = await repository.updateCustomExercise(wrongOwner);
    expect(
      (unauthorized as ExerciseRepositoryFailure<Exercise>).kind,
      ExerciseRepositoryFailureKind.ownershipMismatch,
    );
    expect(
      repository.canManageExercise(ExerciseCatalog.builtInExercises.first),
      isFalse,
    );
    final builtInUpdate = await repository.updateCustomExercise(
      ExerciseCatalog.builtInExercises.first,
    );
    expect(
      (builtInUpdate as ExerciseRepositoryFailure<Exercise>).kind,
      ExerciseRepositoryFailureKind.ownershipMismatch,
    );

    final deleted = await repository.deleteCustomExercise(changed.id);
    expect(deleted, isA<ExerciseRepositorySuccess<void>>());
    expect(gateway.rows, isEmpty);
    expect(gateway.deletedUserId, _userId);
    final builtInDelete = await repository.deleteCustomExercise('barbell_curl');
    expect(
      (builtInDelete as ExerciseRepositoryFailure<void>).kind,
      ExerciseRepositoryFailureKind.invalidData,
    );
    expect(repository.getAllBuiltInExercises(), hasLength(56));
  });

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

  test('creates, reads, and updates cardio custom exercise without optional muscles, equipment, or instructions', () async {
    final gateway = _FakeCustomExerciseGateway(_userId);
    final repository = LocalExerciseRepository(customGateway: gateway);

    final createResult = await repository.createCustomExercise(
      const ExerciseDraft(
        name: 'Recovery Walk',
        categoryId: 'cardio',
        description: 'Low-intensity outdoor recovery walk.',
        instructions: [],
        primaryMuscles: [],
        secondaryMuscles: [],
        equipment: [],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.cardio,
      ),
    );

    expect(createResult, isA<ExerciseRepositorySuccess<Exercise>>());
    final created = (createResult as ExerciseRepositorySuccess<Exercise>).value;
    expect(created.categoryId, 'cardio');
    expect(created.primaryMuscles, isEmpty);
    expect(created.secondaryMuscles, isEmpty);
    expect(created.equipment, isEmpty);
    expect(created.instructions, isEmpty);

    final updatedResult = await repository.updateCustomExercise(
      Exercise(
        id: created.id,
        name: 'Recovery Walk',
        categoryId: 'cardio',
        description: 'Updated recovery walk.',
        instructions: const ['Walk at an easy pace for 30 minutes.'],
        primaryMuscles: const ['Legs'],
        secondaryMuscles: const [],
        equipment: const [],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.cardio,
        source: ExerciseSource.custom,
        ownerUserId: _userId,
        createdAt: created.createdAt,
        updatedAt: created.updatedAt,
      ),
    );
    expect(updatedResult, isA<ExerciseRepositorySuccess<Exercise>>());
    final updated =
        (updatedResult as ExerciseRepositorySuccess<Exercise>).value;
    expect(updated.instructions, ['Walk at an easy pace for 30 minutes.']);
    expect(updated.primaryMuscles, ['Legs']);

    // Existing Cardio rows with null/omitted optional arrays also load cleanly.
    gateway.rows.add({
      'id': '223e4567-e89b-42d3-a456-426614174055',
      'user_id': _userId,
      'name': 'Hill Sprints',
      'category_id': 'cardio',
      'description': 'Short uphill sprint efforts.',
      'instructions': null,
      'primary_muscles': null,
      'secondary_muscles': null,
      'equipment': null,
      'difficulty': 'advanced',
      'exercise_type': 'cardio',
      'created_at': _time,
      'updated_at': _time,
    });
    final loadedResult = await repository.getCustomExercises();
    expect(loadedResult, isA<ExerciseRepositorySuccess<List<Exercise>>>());
    final loaded =
        (loadedResult as ExerciseRepositorySuccess<List<Exercise>>).value;
    final sprints = loaded.firstWhere((e) => e.name == 'Hill Sprints');
    expect(sprints.instructions, isEmpty);
    expect(sprints.primaryMuscles, isEmpty);
    expect(sprints.secondaryMuscles, isEmpty);
    expect(sprints.equipment, isEmpty);
  });

  test('creates and reads custom exercise with defaultLoadType and defaultLoadBasis', () async {
    final gateway = _FakeCustomExerciseGateway(_userId);
    final repository = LocalExerciseRepository(customGateway: gateway);

    final result = await repository.createCustomExercise(
      const ExerciseDraft(
        name: 'Incline DB Row',
        categoryId: 'back',
        description: 'Chest-supported dumbbell row.',
        instructions: ['Set bench to 30 degrees.', 'Row both dumbbells up.'],
        primaryMuscles: ['Lats'],
        secondaryMuscles: [],
        equipment: [Equipment.dumbbell, Equipment.bench],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        defaultLoadType: WorkoutLoadType.mass,
        defaultLoadBasis: WorkoutLoadBasis.perHand,
      ),
    );
    expect(result, isA<ExerciseRepositorySuccess<Exercise>>());
    final created = (result as ExerciseRepositorySuccess<Exercise>).value;
    expect(created.defaultLoadType, WorkoutLoadType.mass);
    expect(created.defaultLoadBasis, WorkoutLoadBasis.perHand);
    expect(gateway.insertedRow?['default_load_type'], 'mass');
    expect(gateway.insertedRow?['default_load_basis'], 'per_hand');

    final invalidResult = await repository.createCustomExercise(
      const ExerciseDraft(
        name: 'Bad Default Load',
        categoryId: 'back',
        description: 'Invalid default load metadata.',
        instructions: ['Step 1', 'Step 2'],
        primaryMuscles: ['Lats'],
        secondaryMuscles: [],
        equipment: [Equipment.machine],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.strength,
        defaultLoadType: WorkoutLoadType.plateCount,
        defaultLoadBasis: WorkoutLoadBasis.perHand,
      ),
    );
    expect(
      (invalidResult as ExerciseRepositoryFailure<Exercise>).kind,
      ExerciseRepositoryFailureKind.invalidData,
    );
  });

  test(
    'rejects duplicate names even when stored name has surrounding whitespace',
    () async {
      final gateway = _FakeCustomExerciseGateway(_userId)
        ..rows = [
          {..._customRow(_userId), 'name': '  My Cable Press  '},
        ];
      final repository = LocalExerciseRepository(customGateway: gateway);

      final duplicate = await repository.createCustomExercise(
        _draft(name: 'my cable press'),
      );

      expect(
        (duplicate as ExerciseRepositoryFailure<Exercise>).kind,
        ExerciseRepositoryFailureKind.duplicateName,
      );
      expect(gateway.insertCount, 0);
    },
  );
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
  ExerciseDataRow? insertedRow;
  int insertCount = 0;
  String? updatedUserId;
  String? deletedUserId;

  @override
  Future<List<ExerciseDataRow>> selectOwned(String userId) async {
    requestedUserId = userId;
    if (failure case final error?) throw error;
    final result = List<ExerciseDataRow>.of(rows);
    _changedUser = changeUserAfterRead;
    return result;
  }

  @override
  Future<ExerciseDataRow> insertOwned(
    String userId,
    ExerciseDataRow row,
  ) async {
    insertCount++;
    insertedRow = {
      ...row,
      'user_id': userId,
      'created_at': _time,
      'updated_at': _time,
    };
    rows.add(insertedRow!);
    return insertedRow!;
  }

  @override
  Future<ExerciseDataRow?> updateOwned(
    String userId,
    String exerciseId,
    ExerciseDataRow row,
  ) async {
    updatedUserId = userId;
    final index = rows.indexWhere(
      (row) => row['id'] == exerciseId && row['user_id'] == userId,
    );
    if (index < 0) return null;
    rows[index] = {
      ...rows[index],
      ...row,
      'user_id': userId,
      'updated_at': '2026-12-08T01:00:00.000Z',
    };
    return rows[index];
  }

  @override
  Future<bool> deleteOwned(String userId, String exerciseId) async {
    deletedUserId = userId;
    final length = rows.length;
    rows.removeWhere(
      (row) => row['id'] == exerciseId && row['user_id'] == userId,
    );
    return rows.length < length;
  }
}

const _time = '2026-12-08T00:00:00.000Z';

ExerciseDraft _draft({String name = 'My Cable Press'}) => ExerciseDraft(
  name: name,
  categoryId: 'chest',
  description: 'A custom cable press variation.',
  instructions: const [
    'Set the pulleys at chest height.',
    'Press forward with control.',
  ],
  primaryMuscles: const ['Chest'],
  secondaryMuscles: const ['Triceps'],
  equipment: const [Equipment.cableMachine],
  difficulty: ExerciseDifficulty.beginner,
  type: ExerciseType.strength,
);
