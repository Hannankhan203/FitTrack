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

  test('manual strength duration is optional, recorded and round-trips', () {
    final sets = [
      WorkoutSetDraft(repetitions: 8, weightKg: 20, isCompleted: true),
      WorkoutSetDraft(repetitions: 6, weightKg: 25, isCompleted: true),
    ];
    final session = WorkoutSession(
      id: owner,
      ownerId: owner,
      name: 'Squat',
      startedAt: time,
      completedAt: time,
      recordedDurationSeconds: 300,
      isManualLog: true,
      status: WorkoutSessionStatus.completed,
    );
    expect(
      WorkoutSession.fromJson(session.toJson()).recordedDurationSeconds,
      300,
    );
    expect(WorkoutSession.fromJson(session.toJson()).isManualLog, isTrue);
    final unknownDuration = WorkoutSession(
      id: id2,
      ownerId: owner,
      name: 'Historic workout',
      startedAt: time,
      completedAt: time.add(const Duration(minutes: 40)),
      status: WorkoutSessionStatus.completed,
    );
    expect(unknownDuration.recordedDurationSeconds, isNull);
    expect(unknownDuration.toJson()['recorded_duration_seconds'], isNull);
    expect(
      () => WorkoutManualExerciseDraft(
        exercise: WorkoutExerciseReference(
          exerciseId: 'squat',
          isCustom: false,
        ),
        exerciseName: 'Squat',
        sets: sets,
        recordedDurationSeconds: 0,
      ),
      throwsA(isA<WorkoutValidationException>()),
    );
  });

  test('template batch duration stays optional and validates actual sets', () {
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
      recordedDurationSeconds: 420,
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
    expect(batch.recordedDurationSeconds, 420);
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

  test(
    'manual flag and recorded duration are valid only for completed logs',
    () {
      expect(
        () => WorkoutSession(
          id: owner,
          ownerId: owner,
          name: 'Squat',
          startedAt: time,
          isManualLog: true,
          status: WorkoutSessionStatus.unfinished,
        ),
        throwsA(isA<WorkoutValidationException>()),
      );
      expect(
        () => WorkoutSession(
          id: owner,
          ownerId: owner,
          name: 'Squat',
          startedAt: time,
          completedAt: time,
          recordedDurationSeconds: -1,
          status: WorkoutSessionStatus.completed,
        ),
        throwsA(isA<WorkoutValidationException>()),
      );
    },
  );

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

  test('exercise reference JSON rejects invalid source and field types', () {
    final invalidPayloads = <Map<String, dynamic>>[
      {'exercise_id': 'bench_press', 'exercise_owner_id': null},
      {
        'exercise_id': 'bench_press',
        'exercise_source': null,
        'exercise_owner_id': null,
      },
      {
        'exercise_id': 'bench_press',
        'exercise_source': 'legacy',
        'exercise_owner_id': null,
      },
      {
        'exercise_id': 42,
        'exercise_source': 'built_in',
        'exercise_owner_id': null,
      },
      {
        'exercise_id': id2,
        'exercise_source': 'custom',
        'exercise_owner_id': 99,
      },
    ];
    for (final payload in invalidPayloads) {
      expect(
        () => WorkoutExerciseReference.fromJson(payload),
        throwsA(isA<WorkoutValidationException>()),
      );
    }
  });

  group('WorkoutLoadNormalizer & canonical load metadata', () {
    test('matches SQL normalization vectors exactly', () {
      expect(
        WorkoutLoadNormalizer.normalizeMassKg(
          loadValue: 12.5,
          unit: WorkoutLoadUnit.kg,
          basis: WorkoutLoadBasis.perHand,
        ),
        25.0,
      );
      expect(
        WorkoutLoadNormalizer.normalizeMassKg(
          loadValue: 25,
          unit: WorkoutLoadUnit.kg,
          basis: WorkoutLoadBasis.total,
        ),
        25.0,
      );
      expect(
        WorkoutLoadNormalizer.normalizeMassKg(
          loadValue: 25,
          unit: WorkoutLoadUnit.lb,
          basis: WorkoutLoadBasis.total,
        ),
        11.34,
      );
      expect(
        WorkoutLoadNormalizer.normalizeMassKg(
          loadValue: 12.5,
          unit: WorkoutLoadUnit.lb,
          basis: WorkoutLoadBasis.perHand,
        ),
        11.34,
      );
      expect(WorkoutLoadNormalizer.roundTo3Decimals(10.0005), 10.001);
      expect(
        () => WorkoutLoadNormalizer.normalizeMassKg(
          loadValue: 600000,
          unit: WorkoutLoadUnit.kg,
          basis: WorkoutLoadBasis.perHand,
        ),
        throwsArgumentError,
      );
      expect(
        WorkoutLoadNormalizer.isCanonicalMassMatch(
          persistedWeightKg: 25.0,
          loadValue: 12.5,
          unit: WorkoutLoadUnit.kg,
          basis: WorkoutLoadBasis.perHand,
        ),
        isTrue,
      );
      expect(
        WorkoutLoadNormalizer.isCanonicalMassMatch(
          persistedWeightKg: 12.5,
          loadValue: 12.5,
          unit: WorkoutLoadUnit.kg,
          basis: WorkoutLoadBasis.legacyUnspecified,
        ),
        isTrue,
      );
      expect(
        WorkoutLoadNormalizer.isCanonicalMassMatch(
          persistedWeightKg: 12.5,
          loadValue: 12.5,
          unit: WorkoutLoadUnit.lb,
          basis: WorkoutLoadBasis.legacyUnspecified,
        ),
        isFalse,
      );
    });

    test(
      'supports non-mass set drafts and rejects legacyUnspecified drafts',
      () {
        final perHand = WorkoutSetDraft.mass(
          repetitions: 10,
          value: 12.5,
          unit: WorkoutLoadUnit.lb,
          basis: WorkoutLoadBasis.perHand,
          isCompleted: true,
        );
        expect(perHand.weightKg, 11.34);
        expect(perHand.loadUnit, WorkoutLoadUnit.lb);
        expect(perHand.loadBasis, WorkoutLoadBasis.perHand);
        expect(perHand.toLoadRpcFields()['weight_kg'], 11.34);

        final plates = WorkoutSetDraft.plateCount(
          repetitions: 12,
          plates: 6,
          isCompleted: true,
        );
        expect(plates.weightKg, isNull);
        expect(plates.loadType, WorkoutLoadType.plateCount);
        expect(plates.loadValue, 6);
        expect(plates.loadUnit, WorkoutLoadUnit.plate);
        expect(plates.loadBasis, WorkoutLoadBasis.notApplicable);

        final level = WorkoutSetDraft.resistanceLevel(
          repetitions: 15,
          level: 8,
          isCompleted: true,
        );
        expect(level.weightKg, isNull);
        expect(level.loadType, WorkoutLoadType.resistanceLevel);
        expect(level.loadUnit, WorkoutLoadUnit.level);

        final bw = WorkoutSetDraft.bodyweight(
          repetitions: 20,
          isCompleted: true,
        );
        expect(bw.weightKg, isNull);
        expect(bw.loadType, WorkoutLoadType.bodyweight);
        expect(bw.loadValue, 0);
        expect(bw.loadUnit, WorkoutLoadUnit.none);

        expect(
          () => WorkoutSetDraft(
            repetitions: 8,
            loadType: WorkoutLoadType.mass,
            loadValue: 20,
            loadUnit: WorkoutLoadUnit.kg,
            loadBasis: WorkoutLoadBasis.legacyUnspecified,
          ),
          throwsA(isA<WorkoutValidationException>()),
        );
        expect(
          () => WorkoutSetDraft(
            repetitions: 8,
            weightKg: 20,
            loadType: WorkoutLoadType.plateCount,
            loadValue: 4,
            loadUnit: WorkoutLoadUnit.plate,
            loadBasis: WorkoutLoadBasis.notApplicable,
          ),
          throwsA(isA<WorkoutValidationException>()),
        );
      },
    );

    test(
      'parses pre-022 legacy JSON without doubling and validates post-022 rows',
      () {
        final legacySet = WorkoutSet.fromJson({
          'id': owner,
          'owner_user_id': owner,
          'session_exercise_id': id2,
          'set_number': 1,
          'repetitions': 10,
          'weight_kg': 22.5,
          'is_completed': true,
          'created_at': time.toIso8601String(),
          'updated_at': time.toIso8601String(),
        });
        expect(legacySet.weightKg, 22.5);
        expect(legacySet.loadType, WorkoutLoadType.mass);
        expect(legacySet.loadUnit, WorkoutLoadUnit.kg);
        expect(legacySet.loadBasis, WorkoutLoadBasis.legacyUnspecified);

        final plateSet = WorkoutSet.fromJson({
          'id': owner,
          'owner_user_id': owner,
          'session_exercise_id': id2,
          'set_number': 1,
          'repetitions': 12,
          'weight_kg': null,
          'load_type': 'plate_count',
          'load_value': 5,
          'load_unit': 'plate',
          'load_basis': 'not_applicable',
          'is_completed': true,
          'created_at': time.toIso8601String(),
          'updated_at': time.toIso8601String(),
        });
        expect(plateSet.weightKg, isNull);
        expect(plateSet.loadType, WorkoutLoadType.plateCount);
        expect(WorkoutSet.fromJson(plateSet.toJson()).loadValue, 5);

        expect(
          () => WorkoutSet.fromJson({
            'id': owner,
            'owner_user_id': owner,
            'session_exercise_id': id2,
            'set_number': 1,
            'repetitions': 10,
            'weight_kg': 99.0,
            'load_type': 'mass',
            'load_value': 12.5,
            'load_unit': 'kg',
            'load_basis': 'per_hand',
            'is_completed': true,
            'created_at': time.toIso8601String(),
            'updated_at': time.toIso8601String(),
          }),
          throwsA(isA<WorkoutValidationException>()),
        );
      },
    );
  });

  group('WorkoutSession & manual draft duration provenance', () {
    test('infers legacy_unspecified when omitted in JSON and preserves explicit sources', () {
      final legacySession = WorkoutSession.fromJson({
        'id': owner,
        'owner_user_id': owner,
        'workout_name': 'Legacy',
        'started_at': time.toIso8601String(),
        'completed_at': time.add(const Duration(minutes: 30)).toIso8601String(),
        'recorded_duration_seconds': 1800,
        'status': 'completed',
      });
      expect(
        legacySession.durationSource,
        WorkoutDurationSource.legacyUnspecified,
      );
      expect(legacySession.hasMeasuredOrUserDuration, isFalse);

      final estimatedSession = WorkoutSession(
        id: owner,
        ownerId: owner,
        name: 'Manual Estimated',
        startedAt: time,
        completedAt: time,
        recordedDurationSeconds: 180,
        durationSource: WorkoutDurationSource.estimated,
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      );
      expect(estimatedSession.isEstimatedDuration, isTrue);
      expect(estimatedSession.hasMeasuredOrUserDuration, isFalse);
      expect(
        WorkoutSession.fromJson(estimatedSession.toJson()).durationSource,
        WorkoutDurationSource.estimated,
      );

      final timerSession = WorkoutSession(
        id: id2,
        ownerId: owner,
        name: 'Active',
        startedAt: time,
        completedAt: time.add(const Duration(minutes: 45)),
        recordedDurationSeconds: 2700,
        durationSource: WorkoutDurationSource.activeTimer,
        status: WorkoutSessionStatus.completed,
      );
      expect(timerSession.hasMeasuredOrUserDuration, isTrue);

      expect(
        () => WorkoutManualExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: 'squat',
            isCustom: false,
          ),
          exerciseName: 'Squat',
          sets: [
            WorkoutSetDraft.bodyweight(repetitions: 10, isCompleted: true),
          ],
          recordedDurationSeconds: 120,
          durationSource: WorkoutDurationSource.activeTimer,
        ),
        throwsA(isA<WorkoutValidationException>()),
      );
    });
  });
}
