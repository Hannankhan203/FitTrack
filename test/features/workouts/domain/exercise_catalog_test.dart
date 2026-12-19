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
    'contains exactly 54 unique complete exercises with balanced categories',
    () {
      final exercises = ExerciseCatalog.builtInExercises;
      expect(exercises, hasLength(54));
      expect(exercises.map((exercise) => exercise.id).toSet(), hasLength(54));
      expect(
        exercises.map((exercise) => exercise.name.toLowerCase()).toSet(),
        hasLength(54),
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
        'chest': 5,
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
}
