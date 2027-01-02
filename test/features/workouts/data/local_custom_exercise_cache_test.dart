import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/storage/owner_scoped_json_cache.dart';
import 'package:fittrack/features/workouts/data/exercise_catalog.dart';
import 'package:fittrack/features/workouts/data/local_custom_exercise_cache.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174000';
const _ownerB = '223e4567-e89b-42d3-a456-426614174000';

void main() {
  test(
    'round-trips owned custom exercises with all Phase 2 fields and preserves unknown legacy labels',
    () async {
      final store = _MemoryKeyValueStore();
      final cachedAt = DateTime.utc(2027, 1, 1, 12, 30);
      final cache = LocalCustomExerciseCache(
        store: store,
        nowUtc: () => cachedAt,
      );

      final strength = Exercise(
        id: '323e4567-e89b-42d3-a456-426614174001',
        name: 'Incline Cable Press',
        categoryId: 'chest',
        description: 'Controlled upper-chest cable pressing movement.',
        instructions: const [
          'Set bench to a 30-degree incline.',
          'Press cables smoothly without locking elbows.',
        ],
        primaryMuscles: const ['Upper Chest', 'Serratus Anterior'],
        secondaryMuscles: const ['Triceps'],
        primaryMuscleGroups: const [MuscleGroup.upperChest],
        secondaryMuscleGroups: const [MuscleGroup.triceps],
        equipment: const [Equipment.cableMachine, Equipment.bench],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        source: ExerciseSource.custom,
        ownerUserId: _ownerA,
        defaultLoadType: WorkoutLoadType.mass,
        defaultLoadBasis: WorkoutLoadBasis.perHand,
        defaultRestSeconds: 90,
        safetyTips: const ['Keep shoulders pinned back into the bench.'],
        commonMistakes: const ['Flaring elbows past 75 degrees.'],
        createdAt: DateTime.utc(2027, 1, 1, 10),
        updatedAt: DateTime.utc(2027, 1, 1, 11),
      );
      final cardio = Exercise(
        id: '323e4567-e89b-42d3-a456-426614174002',
        name: 'Tempo Trail Run',
        categoryId: 'cardio',
        description: 'Steady aerobic trail pacing.',
        instructions: const [],
        primaryMuscles: const [],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.cardio,
        source: ExerciseSource.custom,
        ownerUserId: _ownerA,
      );

      final wrote = await cache.writeExercises(
        _ownerA.toUpperCase(),
        exercises: [strength, cardio],
      );
      expect(wrote, isTrue);

      final cached = await cache.readExercises(_ownerA);
      expect(cached, isNotNull);
      expect(cached!.cachedAt, cachedAt);
      expect(cached.value, hasLength(2));

      final restoredStrength = cached.value.first;
      expect(restoredStrength.name, 'Incline Cable Press');
      expect(restoredStrength.primaryMuscles, [
        'Upper Chest',
        'Serratus Anterior',
      ]);
      expect(restoredStrength.primaryMuscleGroups, [MuscleGroup.upperChest]);
      expect(restoredStrength.secondaryMuscleGroups, [MuscleGroup.triceps]);
      expect(restoredStrength.defaultLoadType, WorkoutLoadType.mass);
      expect(restoredStrength.defaultLoadBasis, WorkoutLoadBasis.perHand);
      expect(restoredStrength.defaultRestSeconds, 90);
      expect(restoredStrength.safetyTips, [
        'Keep shoulders pinned back into the bench.',
      ]);
      expect(restoredStrength.commonMistakes, [
        'Flaring elbows past 75 degrees.',
      ]);

      final restoredCardio = cached.value[1];
      expect(restoredCardio.isCardio, isTrue);
      expect(restoredCardio.defaultRestSeconds, isNull);
      expect(restoredCardio.defaultLoadType, isNull);
      expect(restoredCardio.defaultLoadBasis, isNull);
    },
  );

  test(
    'isolates cached custom exercises strictly by owner and rejects tampered payloads',
    () async {
      final store = _MemoryKeyValueStore();
      final cache = LocalCustomExerciseCache(store: store);

      final exerciseA = _ownedCustomExercise(
        id: '323e4567-e89b-42d3-a456-426614174011',
        ownerUserId: _ownerA,
        name: 'Account A Press',
      );
      final exerciseB = _ownedCustomExercise(
        id: '323e4567-e89b-42d3-a456-426614174012',
        ownerUserId: _ownerB,
        name: 'Account B Row',
      );

      expect(
        await cache.writeExercises(_ownerA, exercises: [exerciseA]),
        isTrue,
      );
      expect(
        await cache.readExercises(_ownerB),
        isNull,
        reason: 'Account B must never see Account A cached exercises.',
      );

      // Refuses to write cross-owner or built-in exercises under Account A.
      expect(
        await cache.writeExercises(_ownerA, exercises: [exerciseB]),
        isFalse,
      );
      expect(
        await cache.writeExercises(
          _ownerA,
          exercises: [ExerciseCatalog.builtInExercises.first],
        ),
        isFalse,
      );

      // Clearing Account A does not affect Account B.
      expect(
        await cache.writeExercises(_ownerB, exercises: [exerciseB]),
        isTrue,
      );
      await cache.clearExercises(_ownerA);
      expect(await cache.readExercises(_ownerA), isNull);
      expect((await cache.readExercises(_ownerB))?.value.single.name, 'Account B Row');

      // Tampered payload containing another owner's exercise under Account B's key fails closed.
      final keyB = store.values.keys.single;
      store.values[keyB] = jsonEncode({
        'schema_version': LocalCustomExerciseCache.schemaVersion,
        'owner_user_id': _ownerB,
        'cached_at': DateTime.utc(2027, 1, 1).toIso8601String(),
        'payload': {
          'exercises': [exerciseA.toJson()],
        },
      });
      expect(await cache.readExercises(_ownerB), isNull);
    },
  );

  test(
    'fails closed on malformed JSON, schema mismatch, duplicate IDs, and storage errors',
    () async {
      final store = _MemoryKeyValueStore();
      final cache = LocalCustomExerciseCache(store: store);
      const keyA = 'fittrack.workouts.custom_exercises.v1.$_ownerA';

      store.values[keyA] = '{not-valid-json';
      expect(await cache.readExercises(_ownerA), isNull);

      store.values[keyA] = jsonEncode({
        'schema_version': 999,
        'owner_user_id': _ownerA,
        'cached_at': DateTime.utc(2027, 1, 1).toIso8601String(),
        'payload': {'exercises': []},
      });
      expect(await cache.readExercises(_ownerA), isNull);

      final item = _ownedCustomExercise(
        id: '323e4567-e89b-42d3-a456-426614174021',
        ownerUserId: _ownerA,
        name: 'Duplicate Check Press',
      );
      expect(
        await cache.writeExercises(_ownerA, exercises: [item, item]),
        isFalse,
      );
      expect(await cache.readExercises('not-a-uuid'), isNull);
      expect(
        await cache.writeExercises('not-a-uuid', exercises: [item]),
        isFalse,
      );

      final throwingCache = LocalCustomExerciseCache(
        store: _ThrowingKeyValueStore(),
      );
      expect(await throwingCache.readExercises(_ownerA), isNull);
      expect(
        await throwingCache.writeExercises(_ownerA, exercises: [item]),
        isFalse,
      );
      await throwingCache.clearExercises(_ownerA);
    },
  );
}

Exercise _ownedCustomExercise({
  required String id,
  required String ownerUserId,
  required String name,
}) => Exercise(
  id: id,
  name: name,
  categoryId: 'chest',
  description: 'Custom exercise.',
  instructions: const ['Set posture.', 'Move with control.'],
  primaryMuscles: const ['Chest'],
  difficulty: ExerciseDifficulty.beginner,
  type: ExerciseType.strength,
  source: ExerciseSource.custom,
  ownerUserId: ownerUserId,
);

class _MemoryKeyValueStore implements LocalJsonKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _ThrowingKeyValueStore implements LocalJsonKeyValueStore {
  @override
  Future<String?> readString(String key) async =>
      throw StateError('storage read failure');

  @override
  Future<bool> writeString(String key, String value) async =>
      throw StateError('storage write failure');

  @override
  Future<bool> remove(String key) async =>
      throw StateError('storage remove failure');
}
