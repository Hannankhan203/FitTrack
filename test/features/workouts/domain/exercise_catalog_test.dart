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
}
