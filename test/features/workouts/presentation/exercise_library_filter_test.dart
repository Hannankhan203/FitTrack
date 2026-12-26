import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/presentation/exercise_library_filter.dart';

void main() {
  final fixtures = <Exercise>[
    Exercise(
      id: 'bench_press',
      name: 'Barbell Bench Press',
      categoryId: 'chest',
      description: 'Press a loaded barbell from the chest to full lockout.',
      instructions: const [
        'Set feet firmly and brace the core.',
        'Lower under control and press smoothly.',
      ],
      primaryMuscles: const ['Pectoralis Major'],
      secondaryMuscles: const ['Anterior Deltoid', 'Triceps'],
      equipment: const [Equipment.barbell, Equipment.bench],
      difficulty: ExerciseDifficulty.intermediate,
      type: ExerciseType.strength,
      source: ExerciseSource.builtIn,
    ),
    Exercise(
      id: 'lat_pulldown',
      name: 'Lat Pulldown',
      categoryId: 'back',
      description: 'Pull the overhead bar down toward the upper chest.',
      instructions: const [
        'Grip the bar wider than shoulder width.',
        'Drive elbows down toward the ribs.',
      ],
      primaryMuscles: const ['Latissimus Dorsi'],
      secondaryMuscles: const ['Biceps', 'Rhomboids'],
      equipment: const [Equipment.cableMachine],
      difficulty: ExerciseDifficulty.beginner,
      type: ExerciseType.strength,
      source: ExerciseSource.builtIn,
    ),
    Exercise(
      id: 'push_up',
      name: 'Push-Up',
      categoryId: 'chest',
      description: 'Classic bodyweight press from a rigid plank position.',
      instructions: const [
        'Place hands beneath shoulders.',
        'Lower chest close to the floor and press up.',
      ],
      primaryMuscles: const ['Pectoralis Major'],
      secondaryMuscles: const ['Core', 'Triceps'],
      equipment: const [Equipment.none],
      difficulty: ExerciseDifficulty.beginner,
      type: ExerciseType.bodyweight,
      source: ExerciseSource.builtIn,
    ),
    Exercise(
      id: 'hammer_curl',
      name: 'Hammer Curl',
      categoryId: 'biceps',
      description: 'Neutral-grip arm flexion focusing on the forearms.',
      instructions: const [
        'Hold weights with palms facing inward.',
        'Curl elbows without swinging the torso.',
      ],
      primaryMuscles: const ['Brachialis', 'Biceps'],
      secondaryMuscles: const ['Forearms'],
      equipment: const [Equipment.dumbbell],
      difficulty: ExerciseDifficulty.beginner,
      type: ExerciseType.strength,
      source: ExerciseSource.builtIn,
    ),
  ];

  test('returns all exercises when category and query are empty', () {
    final result = filterExercises(
      exercises: fixtures,
      categoryId: null,
      query: '',
    );

    expect(result.map((e) => e.id), [
      'bench_press',
      'lat_pulldown',
      'push_up',
      'hammer_curl',
    ]);
    expect(() => result.add(fixtures.first), throwsUnsupportedError);
  });

  test('matches exercise names', () {
    final result = filterExercises(
      exercises: fixtures,
      categoryId: null,
      query: 'Pulldown',
    );

    expect(result.map((e) => e.id), ['lat_pulldown']);
  });

  test('matches primary and secondary muscles', () {
    final primaryMatch = filterExercises(
      exercises: fixtures,
      categoryId: null,
      query: 'Latissimus',
    );
    expect(primaryMatch.map((e) => e.id), ['lat_pulldown']);

    final secondaryMatch = filterExercises(
      exercises: fixtures,
      categoryId: null,
      query: 'Rhomboids',
    );
    expect(secondaryMatch.map((e) => e.id), ['lat_pulldown']);

    final sharedSecondary = filterExercises(
      exercises: fixtures,
      categoryId: null,
      query: 'Triceps',
    );
    expect(sharedSecondary.map((e) => e.id), ['bench_press', 'push_up']);
  });

  test('matches formatted equipment labels', () {
    final cableResult = filterExercises(
      exercises: fixtures,
      categoryId: null,
      query: 'Cable Machine',
    );
    expect(cableResult.map((e) => e.id), ['lat_pulldown']);

    final bodyweightResult = filterExercises(
      exercises: fixtures,
      categoryId: null,
      query: 'Bodyweight',
    );
    expect(bodyweightResult.map((e) => e.id), ['push_up']);
  });

  test('filters by category only', () {
    final result = filterExercises(
      exercises: fixtures,
      categoryId: 'chest',
      query: '',
    );

    expect(result.map((e) => e.id), ['bench_press', 'push_up']);
  });

  test('combines category and query filters', () {
    final result = filterExercises(
      exercises: fixtures,
      categoryId: 'chest',
      query: 'triceps',
    );
    expect(result.map((e) => e.id), ['bench_press', 'push_up']);

    final narrowed = filterExercises(
      exercises: fixtures,
      categoryId: 'chest',
      query: 'barbell',
    );
    expect(narrowed.map((e) => e.id), ['bench_press']);

    final crossCategory = filterExercises(
      exercises: fixtures,
      categoryId: 'biceps',
      query: 'barbell',
    );
    expect(crossCategory, isEmpty);
  });

  test('matches queries case-insensitively', () {
    final result = filterExercises(
      exercises: fixtures,
      categoryId: null,
      query: 'bRaChIaLiS',
    );

    expect(result.map((e) => e.id), ['hammer_curl']);
  });

  test('treats empty and whitespace-only queries as unfiltered', () {
    final whitespaceAll = filterExercises(
      exercises: fixtures,
      categoryId: null,
      query: '   \t  ',
    );
    expect(whitespaceAll.length, fixtures.length);

    final whitespaceWithCategory = filterExercises(
      exercises: fixtures,
      categoryId: 'chest',
      query: '   ',
    );
    expect(whitespaceWithCategory.map((e) => e.id), ['bench_press', 'push_up']);
  });

  test('returns an empty list when no exercises match', () {
    final result = filterExercises(
      exercises: fixtures,
      categoryId: null,
      query: 'kettlebell swing',
    );

    expect(result, isEmpty);
  });

  test('returns an empty list safely for an empty exercise collection', () {
    final result = filterExercises(
      exercises: const [],
      categoryId: 'chest',
      query: 'press',
    );

    expect(result, isEmpty);
  });
}
