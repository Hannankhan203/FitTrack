import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/workouts/data/exercise_catalog.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_category.dart';

void main() {
  test('defines exactly the stable twelve exercise categories', () {
    expect(ExerciseCatalog.categories, hasLength(12));
    expect(ExerciseCatalog.categories.map((category) => category.id).toList(), [
      'chest',
      'back',
      'shoulders',
      'biceps',
      'triceps',
      'forearms',
      'legs',
      'glutes',
      'calves',
      'core',
      'cardio',
      'full_body',
    ]);
    expect(ExerciseCatalog.categories.map((category) => category.displayName), [
      'Chest',
      'Back',
      'Shoulders',
      'Biceps',
      'Triceps',
      'Forearms',
      'Legs',
      'Glutes',
      'Calves',
      'Core',
      'Cardio',
      'Full Body',
    ]);
    expect(
      ExerciseCatalog.categories.every(
        (category) => category.iconName.isNotEmpty,
      ),
      isTrue,
    );
  });

  test(
    'contains exactly 56 unique complete exercises with balanced categories',
    () {
      final exercises = ExerciseCatalog.builtInExercises;
      expect(exercises, hasLength(56));
      expect(exercises.map((exercise) => exercise.id).toSet(), hasLength(56));
      expect(
        exercises.map((exercise) => exercise.name.toLowerCase()).toSet(),
        hasLength(56),
      );
      expect(
        exercises.map((exercise) => exercise.name),
        containsAll([
          'Barbell Curl',
          'Incline Dumbbell Curl',
          'Hammer Curl',
          'Preacher Curl',
          'Lat Pulldown',
          'Incline Bench Press',
          'Incline Dumbbell Chest Press',
          'Butterfly',
          'Leg Press',
          'Bulgarian Split Squat',
          'Pec Deck',
        ]),
      );
      expect(
        exercises.map((exercise) => exercise.categoryId).toSet(),
        ExerciseCatalog.categories.map((category) => category.id).toSet(),
      );
      final counts = <String, int>{};
      for (final exercise in exercises) {
        counts.update(
          exercise.categoryId,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
        expect(exercise.name.trim(), isNotEmpty);
        expect(exercise.description.trim(), isNotEmpty);
        expect(exercise.instructions.length, greaterThanOrEqualTo(2));
        expect(
          exercise.instructions.every((step) => step.trim().isNotEmpty),
          isTrue,
        );
        expect(exercise.primaryMuscles, isNotEmpty);
        expect(exercise.source, ExerciseSource.builtIn);
        expect(exercise.ownerUserId, isNull);
        expect(exercise.id, matches(RegExp(r'^[a-z0-9]+(?:_[a-z0-9]+)*$')));
      }
      expect(counts, {
        'chest': 7,
        'back': 5,
        'shoulders': 5,
        'biceps': 5,
        'triceps': 4,
        'forearms': 4,
        'legs': 5,
        'glutes': 4,
        'calves': 4,
        'core': 5,
        'cardio': 4,
        'full_body': 4,
      });
    },
  );

  test(
    'exercise and category serialize and deserialize their stable fields',
    () {
      final exercise = ExerciseCatalog.builtInExercises.firstWhere(
        (item) => item.id == 'barbell_curl',
      );
      expect(Exercise.fromJson(exercise.toJson()).toJson(), exercise.toJson());
      const category = ExerciseCategory(
        id: 'chest',
        displayName: 'Chest',
        iconName: 'fitness_center',
      );
      expect(
        ExerciseCategory.fromJson(category.toJson()).toJson(),
        category.toJson(),
      );
    },
  );

  test(
    'model rejects missing required exercise details and invalid ownership',
    () {
      expect(
        () => Exercise(
          id: 'bad_id',
          name: ' ',
          categoryId: 'chest',
          description: 'Description',
          instructions: const ['Set up', 'Move'],
          primaryMuscles: const ['Chest'],
          difficulty: ExerciseDifficulty.beginner,
          type: ExerciseType.strength,
          source: ExerciseSource.builtIn,
        ),
        throwsA(isA<ExerciseValidationException>()),
      );
      expect(
        () => Exercise(
          id: 'custom_one',
          name: 'Custom',
          categoryId: 'chest',
          description: 'Description',
          instructions: const ['Set up', 'Move'],
          primaryMuscles: const ['Chest'],
          difficulty: ExerciseDifficulty.beginner,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
        ),
        throwsA(isA<ExerciseValidationException>()),
      );
    },
  );

  test('equipment storage names are normalized and round-trip', () {
    final exercise = ExerciseCatalog.builtInExercises.firstWhere(
      (item) => item.id == 'lat_pulldown',
    );
    expect(exercise.toJson()['equipment'], ['cable_machine']);
    expect(Exercise.fromJson(exercise.toJson()).equipment, [
      Equipment.cableMachine,
    ]);
  });

  test('malformed exercise serialization reports a safe format error', () {
    final json = ExerciseCatalog.builtInExercises.first.toJson()
      ..['difficulty'] = 'expert';
    expect(() => Exercise.fromJson(json), throwsA(isA<FormatException>()));
  });

  test(
    'cardio category allows optional muscles, equipment, and instructions while preserving strength rules',
    () {
      final minimalCardio = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174088',
        name: 'Zone 2 Jog',
        categoryId: 'cardio',
        description: 'Easy aerobic run at conversational pace.',
        instructions: const [],
        primaryMuscles: const [],
        secondaryMuscles: const [],
        equipment: const [],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.cardio,
        source: ExerciseSource.custom,
        ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
      );
      expect(minimalCardio.instructions, isEmpty);
      expect(minimalCardio.primaryMuscles, isEmpty);
      expect(minimalCardio.equipment, isEmpty);

      final singleStepCardio = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174089',
        name: 'Steady Walk',
        categoryId: 'cardio',
        description: 'Brisk outdoor walk.',
        instructions: const ['Maintain an upright posture and steady stride.'],
        primaryMuscles: const ['Legs'],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.cardio,
        source: ExerciseSource.custom,
        ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
      );
      expect(singleStepCardio.instructions, hasLength(1));

      expect(
        () => Exercise(
          id: '223e4567-e89b-42d3-a456-426614174090',
          name: 'Blank Step Cardio',
          categoryId: 'cardio',
          description: 'Cardio with invalid blank step.',
          instructions: const ['   '],
          primaryMuscles: const [],
          difficulty: ExerciseDifficulty.beginner,
          type: ExerciseType.cardio,
          source: ExerciseSource.custom,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        ),
        throwsA(isA<ExerciseValidationException>()),
      );

      expect(
        () => Exercise(
          id: '223e4567-e89b-42d3-a456-426614174091',
          name: 'Strength No Muscles',
          categoryId: 'chest',
          description: 'Strength exercise without primary muscles.',
          instructions: const ['Step 1', 'Step 2'],
          primaryMuscles: const [],
          difficulty: ExerciseDifficulty.beginner,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        ),
        throwsA(isA<ExerciseValidationException>()),
      );

      expect(
        () => Exercise(
          id: '223e4567-e89b-42d3-a456-426614174092',
          name: 'Strength One Step',
          categoryId: 'chest',
          description: 'Strength exercise with fewer than two steps.',
          instructions: const ['Only one step'],
          primaryMuscles: const ['Chest'],
          difficulty: ExerciseDifficulty.beginner,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        ),
        throwsA(isA<ExerciseValidationException>()),
      );
    },
  );

  test(
    'cardio exercise deserializes cleanly when optional arrays are null or omitted',
    () {
      final decoded = Exercise.fromJson({
        'id': '223e4567-e89b-42d3-a456-426614174093',
        'user_id': '123e4567-e89b-42d3-a456-426614174000',
        'name': 'Tempo Erg',
        'category_id': 'cardio',
        'description': 'Sustained aerobic rowing pace.',
        'instructions': null,
        'primary_muscles': null,
        'difficulty': 'intermediate',
        'exercise_type': 'cardio',
      });
      expect(decoded.instructions, isEmpty);
      expect(decoded.primaryMuscles, isEmpty);
      expect(decoded.secondaryMuscles, isEmpty);
      expect(decoded.equipment, isEmpty);
    },
  );

  test(
    'built-in catalog assigns canonical defaultLoadType and defaultLoadBasis',
    () {
      final byId = {
        for (final e in ExerciseCatalog.builtInExercises) e.id: e,
      };
      final barbellBench = byId['barbell_bench_press']!;
      expect(barbellBench.defaultLoadType, WorkoutLoadType.mass);
      expect(barbellBench.defaultLoadBasis, WorkoutLoadBasis.total);

      final inclineDbChestPress = byId['incline_dumbbell_chest_press']!;
      expect(inclineDbChestPress.categoryId, 'chest');
      expect(inclineDbChestPress.equipment, [Equipment.dumbbell, Equipment.bench]);
      expect(inclineDbChestPress.defaultLoadType, WorkoutLoadType.mass);
      expect(inclineDbChestPress.defaultLoadBasis, WorkoutLoadBasis.perHand);

      final butterfly = byId['butterfly']!;
      expect(butterfly.categoryId, 'chest');
      expect(butterfly.equipment, [Equipment.machine]);
      expect(butterfly.defaultLoadType, isNull);
      expect(butterfly.defaultLoadBasis, isNull);

      final pushUp = byId['push_up']!;
      expect(pushUp.defaultLoadType, WorkoutLoadType.bodyweight);
      expect(pushUp.defaultLoadBasis, WorkoutLoadBasis.notApplicable);

      final latPulldown = byId['lat_pulldown']!;
      expect(latPulldown.defaultLoadType, isNull);
      expect(latPulldown.defaultLoadBasis, isNull);

      final running = byId['treadmill_run']!;
      expect(running.defaultLoadType, isNull);
      expect(running.defaultLoadBasis, isNull);
    },
  );

  test(
    'custom Exercise validates defaultLoadType and defaultLoadBasis consistency',
    () {
      final valid = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174094',
        name: 'Custom DB Fly',
        categoryId: 'chest',
        description: 'Dumbbell chest fly.',
        instructions: const ['Lie on bench.', 'Lower dumbbells with soft elbows.'],
        primaryMuscles: const ['Chest'],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        source: ExerciseSource.custom,
        ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        defaultLoadType: WorkoutLoadType.mass,
        defaultLoadBasis: WorkoutLoadBasis.perHand,
      );
      final restored = Exercise.fromJson(valid.toJson());
      expect(restored.defaultLoadType, WorkoutLoadType.mass);
      expect(restored.defaultLoadBasis, WorkoutLoadBasis.perHand);

      expect(
        () => Exercise(
          id: '223e4567-e89b-42d3-a456-426614174095',
          name: 'Invalid Basis Without Type',
          categoryId: 'chest',
          description: 'Invalid default load.',
          instructions: const ['Step 1', 'Step 2'],
          primaryMuscles: const ['Chest'],
          difficulty: ExerciseDifficulty.beginner,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
          defaultLoadBasis: WorkoutLoadBasis.total,
        ),
        throwsA(isA<ExerciseValidationException>()),
      );
      expect(
        () => Exercise(
          id: '223e4567-e89b-42d3-a456-426614174096',
          name: 'Invalid Legacy Default',
          categoryId: 'chest',
          description: 'Legacy basis forbidden as default.',
          instructions: const ['Step 1', 'Step 2'],
          primaryMuscles: const ['Chest'],
          difficulty: ExerciseDifficulty.beginner,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
          defaultLoadType: WorkoutLoadType.mass,
          defaultLoadBasis: WorkoutLoadBasis.legacyUnspecified,
        ),
        throwsA(isA<ExerciseValidationException>()),
      );
      expect(
        () => Exercise(
          id: '223e4567-e89b-42d3-a456-426614174097',
          name: 'Invalid Plate Basis',
          categoryId: 'chest',
          description: 'Plate count cannot use total basis.',
          instructions: const ['Step 1', 'Step 2'],
          primaryMuscles: const ['Chest'],
          difficulty: ExerciseDifficulty.beginner,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
          defaultLoadType: WorkoutLoadType.plateCount,
          defaultLoadBasis: WorkoutLoadBasis.total,
        ),
        throwsA(isA<ExerciseValidationException>()),
      );
    },
  );
}
