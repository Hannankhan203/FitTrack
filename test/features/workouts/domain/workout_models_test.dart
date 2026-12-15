import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';

const owner = '123e4567-e89b-42d3-a456-426614174000';
const id2 = '123e4567-e89b-42d3-a456-426614174001';
final time = DateTime.utc(2026, 12, 8, 10);

void main() {
  group('WorkoutTemplate', () {
    test('serializes ordered exercises and round trips', () {
      final exercise = WorkoutTemplateExercise(
        id: id2,
        templateId: owner,
        exercise: WorkoutExerciseReference(
          exerciseId: 'bench_press',
          isCustom: false,
        ),
        order: 1,
        plannedSets: 3,
        targetRepetitions: 10,
        targetWeightKg: 22.5,
      );
      final template = WorkoutTemplate(
        id: owner,
        ownerId: owner,
        name: 'Push',
        exercises: [exercise],
        createdAt: time,
        updatedAt: time,
      );
      final restored = WorkoutTemplate.fromJson(template.toJson());
      expect(restored.exercises.single.exercise.exerciseId, 'bench_press');
      expect(restored.exercises.single.targetWeightKg, 22.5);
      expect(() => restored.exercises.add(exercise), throwsUnsupportedError);
    });

    test('rejects invalid ownership, order, sets, repetitions and weights', () {
      expect(
        () => WorkoutTemplate(
          id: 'bad',
          ownerId: owner,
          name: 'A',
          createdAt: time,
          updatedAt: time,
        ),
        throwsA(isA<WorkoutValidationException>()),
      );
      expect(
        () => WorkoutExerciseReference(exerciseId: 'bad-id', isCustom: false),
        throwsA(isA<WorkoutValidationException>()),
      );
      expect(
        () => WorkoutTemplateExercise(
          id: owner,
          templateId: id2,
          exercise: WorkoutExerciseReference(
            exerciseId: 'row',
            isCustom: false,
          ),
          order: 0,
          plannedSets: 1,
        ),
        throwsA(isA<WorkoutValidationException>()),
      );
      expect(
        () => WorkoutTemplateExercise(
          id: owner,
          templateId: id2,
          exercise: WorkoutExerciseReference(
            exerciseId: 'row',
            isCustom: false,
          ),
          order: 1,
          plannedSets: 0,
        ),
        throwsA(isA<WorkoutValidationException>()),
      );
      expect(
        () => WorkoutTemplateExercise(
          id: owner,
          templateId: id2,
          exercise: WorkoutExerciseReference(
            exerciseId: 'row',
            isCustom: false,
          ),
          order: 1,
          plannedSets: 1,
          targetRepetitions: 0,
        ),
        throwsA(isA<WorkoutValidationException>()),
      );
      expect(
        () => WorkoutTemplateExercise(
          id: owner,
          templateId: id2,
          exercise: WorkoutExerciseReference(
            exerciseId: 'row',
            isCustom: false,
          ),
          order: 1,
          plannedSets: 1,
          targetWeightKg: double.nan,
        ),
        throwsA(isA<WorkoutValidationException>()),
      );
    });
  });

  test('session status and completion time must agree', () {
    final session = WorkoutSession(
      id: owner,
      ownerId: owner,
      name: 'A',
      startedAt: time,
      status: WorkoutSessionStatus.unfinished,
    );
    expect(
      WorkoutSession.fromJson(session.toJson()).status,
      WorkoutSessionStatus.unfinished,
    );
    expect(
      () => WorkoutSession(
        id: owner,
        ownerId: owner,
        name: 'A',
        startedAt: time,
        completedAt: time,
        status: WorkoutSessionStatus.abandoned,
      ),
      throwsA(isA<WorkoutValidationException>()),
    );
    expect(
      () => WorkoutSession(
        id: owner,
        ownerId: owner,
        name: 'A',
        startedAt: time,
        status: WorkoutSessionStatus.completed,
      ),
      throwsA(isA<WorkoutValidationException>()),
    );
  });

  test('manual strength estimate is deterministic and round-trips', () {
    final sets = [
      WorkoutSetDraft(repetitions: 8, weightKg: 20, isCompleted: true),
      WorkoutSetDraft(repetitions: 6, weightKg: 25, isCompleted: true),
    ];
    final estimate = WorkoutDurationEstimator.estimate(sets);
    expect(estimate, 118);
    final session = WorkoutSession(
      id: owner,
      ownerId: owner,
      name: 'Squat',
      startedAt: time,
      completedAt: time,
      estimatedDurationSeconds: estimate,
      status: WorkoutSessionStatus.completed,
    );
    expect(
      WorkoutSession.fromJson(session.toJson()).estimatedDurationSeconds,
      estimate,
    );
    expect(
      () => WorkoutDurationEstimator.estimate([
        WorkoutSetDraft(repetitions: 2, weightKg: 1),
      ]),
      throwsA(isA<WorkoutValidationException>()),
    );
  });

  test('template batch estimates use only actual entered sets', () {
    final firstReference = WorkoutExerciseReference(
      exerciseId: 'bench_press',
      isCustom: false,
    );
    final secondReference = WorkoutExerciseReference(
      exerciseId: 'incline_dumbbell_press',
      isCustom: false,
    );
    final batch = WorkoutManualTemplateDraft(
      templateId: owner,
      exercises: [
        WorkoutManualExerciseDraft(
          exercise: firstReference,
          exerciseName: 'Bench Press',
          sets: [
            WorkoutSetDraft(repetitions: 8, weightKg: 20, isCompleted: true),
          ],
        ),
        WorkoutManualExerciseDraft(
          exercise: secondReference,
          exerciseName: 'Incline Press',
          sets: [
            WorkoutSetDraft(repetitions: 11, weightKg: 13, isCompleted: true),
          ],
        ),
      ],
    );
    expect(batch.exercises, hasLength(2));
    expect(batch.estimatedDurationSeconds, 73);
    expect(
      () => WorkoutManualTemplateDraft(templateId: owner, exercises: const []),
      throwsA(isA<WorkoutValidationException>()),
    );
    expect(
      () => WorkoutManualTemplateDraft(
        templateId: owner,
        exercises: [
          WorkoutManualExerciseDraft(
            exercise: firstReference,
            exerciseName: 'Bench Press',
            sets: [
              WorkoutSetDraft(repetitions: 8, weightKg: 20, isCompleted: true),
            ],
          ),
          WorkoutManualExerciseDraft(
            exercise: firstReference,
            exerciseName: 'Bench Press',
            sets: [
              WorkoutSetDraft(repetitions: 6, weightKg: 15, isCompleted: true),
            ],
          ),
        ],
      ),
      throwsA(isA<WorkoutValidationException>()),
    );
  });

  test('estimated duration is allowed only on completed sessions', () {
    expect(
      () => WorkoutSession(
        id: owner,
        ownerId: owner,
        name: 'Squat',
        startedAt: time,
        estimatedDurationSeconds: 60,
        status: WorkoutSessionStatus.unfinished,
      ),
      throwsA(isA<WorkoutValidationException>()),
    );
  });

  test('set serialization uses canonical kg and rejects invalid values', () {
    final set = WorkoutSet(
      id: owner,
      ownerId: owner,
      sessionExerciseId: id2,
      setNumber: 1,
      repetitions: 8,
      weightKg: 40,
      isCompleted: true,
      createdAt: time,
      updatedAt: time,
    );
    expect(set.toJson()['weight_kg'], 40);
    expect(WorkoutSet.fromJson(set.toJson()).weightKg, 40);
    expect(
      () => WorkoutSet(
        id: owner,
        ownerId: owner,
        sessionExerciseId: id2,
        setNumber: 0,
        repetitions: 0,
        weightKg: -1,
        isCompleted: false,
        createdAt: time,
        updatedAt: time,
      ),
      throwsA(isA<WorkoutValidationException>()),
    );
  });

  test('custom exercise reference requires a UUID owner', () {
    expect(
      () => WorkoutExerciseReference(exerciseId: owner, isCustom: true),
      throwsA(isA<WorkoutValidationException>()),
    );
    expect(
      WorkoutExerciseReference(
        exerciseId: id2,
        isCustom: true,
        ownerUserId: owner,
      ).toJson()['exercise_source'],
      'custom',
    );
  });
}
