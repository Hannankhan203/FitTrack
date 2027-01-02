import 'package:fittrack/core/constants/safe_integer.dart';
import 'package:fittrack/features/workouts/data/exercise_catalog.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/strength_duration_estimator.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

Exercise _catalogExercise(String id) =>
    ExerciseCatalog.builtInExercises.firstWhere((e) => e.id == id);

void main() {
  group('resolveStrengthExerciseProfile', () {
    test('maps catalog metadata deterministically without ID hardcoding', () {
      expect(
        resolveStrengthExerciseProfile(null),
        StrengthExerciseProfile.general,
      );
      expect(
        resolveStrengthExerciseProfile(_catalogExercise('barbell_bench_press')),
        StrengthExerciseProfile.compound,
      );
      expect(
        resolveStrengthExerciseProfile(
          _catalogExercise('incline_dumbbell_chest_press'),
        ),
        StrengthExerciseProfile.compound,
      );
      expect(
        resolveStrengthExerciseProfile(_catalogExercise('barbell_back_squat')),
        StrengthExerciseProfile.compound,
      );
      expect(
        resolveStrengthExerciseProfile(
          _catalogExercise('close_grip_bench_press'),
        ),
        StrengthExerciseProfile.compound,
      );
      expect(
        resolveStrengthExerciseProfile(_catalogExercise('leg_press')),
        StrengthExerciseProfile.machineOrCable,
      );
      expect(
        resolveStrengthExerciseProfile(
          _catalogExercise('dumbbell_lateral_raise'),
        ),
        StrengthExerciseProfile.isolation,
      );
      expect(
        resolveStrengthExerciseProfile(_catalogExercise('hammer_curl')),
        StrengthExerciseProfile.isolation,
      );
      expect(
        resolveStrengthExerciseProfile(_catalogExercise('push_up')),
        StrengthExerciseProfile.bodyweight,
      );
    });
  });

  group('estimateStrengthDurationSeconds', () {
    test('returns null for empty input', () {
      expect(estimateStrengthDurationSeconds(const []), isNull);
    });

    test('returns null when all sets have zero or negative repetitions', () {
      expect(
        estimateStrengthDurationSeconds(const [
          StrengthSetDurationInput(repetitions: 0, weightKg: 40),
          StrengthSetDurationInput(repetitions: -5, weightKg: 80),
        ]),
        isNull,
      );
    });

    test('ignores invalid sets while estimating valid sets', () {
      final result = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 0, weightKg: 100),
        StrengthSetDurationInput(repetitions: 10, weightKg: 0),
        StrengthSetDurationInput(repetitions: -2, weightKg: 120),
        StrengthSetDurationInput(repetitions: 10, weightKg: 0),
      ]);
      // general profile, 2 valid sets of 10 reps at 0 kg:
      // setup (60) + active (40 + 40) + rest (120) = 260s.
      expect(result, 260);
    });

    test('calibrated scenario: dumbbell chest press 3x10 at 12.5 kg/hand', () {
      final exercise = _catalogExercise('incline_dumbbell_chest_press');
      final totalKg = WorkoutLoadNormalizer.normalizeMassKg(
        loadValue: 12.5,
        unit: WorkoutLoadUnit.kg,
        basis: WorkoutLoadBasis.perHand,
      );
      expect(totalKg, 25.0);

      final result = estimateStrengthDurationSeconds(
        List.generate(
          3,
          (_) => StrengthSetDurationInput(repetitions: 10, weightKg: totalKg),
        ),
        exercise: exercise,
      );
      // compound: setup (120) + 3 * (10 * 5) + 2 * (165 + 15) = 630s (10m 30s).
      expect(result, 630);
    });

    test('calibrated scenario: barbell back squat 5x5 at 100 kg', () {
      final exercise = _catalogExercise('barbell_back_squat');
      final result = estimateStrengthDurationSeconds(
        List.generate(
          5,
          (_) => const StrengthSetDurationInput(repetitions: 5, weightKg: 100),
        ),
        exercise: exercise,
      );
      // compound: setup (120) + 5 * (5 * 5) + 4 * (165 + 45) = 1085s (18m 5s).
      expect(result, 1085);
    });

    test('calibrated scenario: dumbbell lateral raise 3x12 at 5 kg/hand', () {
      final lateralRaise = _catalogExercise('dumbbell_lateral_raise');
      final chestPress = _catalogExercise('incline_dumbbell_chest_press');
      final totalKg = WorkoutLoadNormalizer.normalizeMassKg(
        loadValue: 5,
        unit: WorkoutLoadUnit.kg,
        basis: WorkoutLoadBasis.perHand,
      );

      final lateralSeconds = estimateStrengthDurationSeconds(
        List.generate(
          3,
          (_) => StrengthSetDurationInput(repetitions: 12, weightKg: totalKg),
        ),
        exercise: lateralRaise,
      );
      final pressSeconds = estimateStrengthDurationSeconds(
        List.generate(
          3,
          (_) => StrengthSetDurationInput(repetitions: 12, weightKg: totalKg),
        ),
        exercise: chestPress,
      );
      // isolation: setup (60) + 3 * (12 * 4) + 2 * (90 + 0) = 384s (6m 24s).
      expect(lateralSeconds, 384);
      expect(lateralSeconds!, lessThan(pressSeconds!));
    });

    test(
      'calibrated scenario: machine leg press 4x10 with and without mass',
      () {
        final legPress = _catalogExercise('leg_press');
        final loaded120 = estimateStrengthDurationSeconds(
          List.generate(
            4,
            (_) =>
                const StrengthSetDurationInput(repetitions: 10, weightKg: 120),
          ),
          exercise: legPress,
        );
        final loaded80 = estimateStrengthDurationSeconds(
          List.generate(
            4,
            (_) =>
                const StrengthSetDurationInput(repetitions: 10, weightKg: 80),
          ),
          exercise: legPress,
        );
        final nonMass = estimateStrengthDurationSeconds(
          List.generate(
            4,
            (_) => const StrengthSetDurationInput(repetitions: 10),
          ),
          exercise: legPress,
        );
        // machineOrCable: setup (90) + 4 * (10 * 4) + 3 * (120 + adj).
        expect(loaded120, 745); // 12m 25s
        expect(loaded80, 700); // 11m 40s
        expect(nonMass, 610); // 10m 10s
      },
    );

    test(
      'calibrated scenario: bodyweight push-ups ignore load adjustments',
      () {
        final pushUp = _catalogExercise('push_up');
        final unweighted = estimateStrengthDurationSeconds(
          List.generate(
            3,
            (_) => const StrengthSetDurationInput(repetitions: 15),
          ),
          exercise: pushUp,
        );
        final withStrayHeavyLoad = estimateStrengthDurationSeconds(
          List.generate(
            3,
            (_) =>
                const StrengthSetDurationInput(repetitions: 15, weightKg: 200),
          ),
          exercise: pushUp,
        );
        // bodyweight: setup (45) + 3 * (15 * 4) + 2 * 90 = 405s (6m 45s).
        expect(unweighted, 405);
        expect(withStrayHeavyLoad, unweighted);
      },
    );

    test(
      'single set includes setup and active time with no between-set rest',
      () {
        final expectedByProfile = <StrengthExerciseProfile, int>{
          StrengthExerciseProfile.compound: 160, // 120 + 8*5
          StrengthExerciseProfile.machineOrCable: 122, // 90 + 8*4
          StrengthExerciseProfile.isolation: 92, // 60 + 8*4
          StrengthExerciseProfile.bodyweight: 77, // 45 + 8*4
          StrengthExerciseProfile.general: 92, // 60 + 8*4
        };

        for (final entry in expectedByProfile.entries) {
          final unweighted = estimateStrengthDurationSeconds(const [
            StrengthSetDurationInput(repetitions: 8),
          ], profile: entry.key);
          final heavilyLoaded = estimateStrengthDurationSeconds(const [
            StrengthSetDurationInput(repetitions: 8, weightKg: 200),
          ], profile: entry.key);
          expect(unweighted, entry.value);
          expect(heavilyLoaded, entry.value);
        }
      },
    );

    test('multiple sets insert rest only between consecutive sets', () {
      final twoSets = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: 0),
        StrengthSetDurationInput(repetitions: 10, weightKg: 0),
      ]);
      final threeSets = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: 0),
        StrengthSetDurationInput(repetitions: 10, weightKg: 0),
        StrengthSetDurationInput(repetitions: 10, weightKg: 0),
      ]);
      // general: 2 sets = 60 + 80 + 120 = 260s; 3 sets = 60 + 120 + 240 = 420s.
      expect(twoSets, 260);
      expect(threeSets, 420);
      expect(threeSets! - twoSets!, 160);
    });

    test('higher repetition counts increase estimate up to per-set cap', () {
      final lowReps = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 5, weightKg: 0),
        StrengthSetDurationInput(repetitions: 5, weightKg: 0),
      ]);
      final moderateReps = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 15, weightKg: 0),
        StrengthSetDurationInput(repetitions: 15, weightKg: 0),
      ]);
      final cappedReps = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 75, weightKg: 0),
      ]);
      final extremeReps = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 2147483647, weightKg: 0),
      ]);
      expect(moderateReps!, greaterThan(lowReps!));
      // general: setup (60) + capped active (300) = 360s.
      expect(cappedReps, 360);
      expect(extremeReps, cappedReps);
    });

    test('handles missing, zero, negative, and non-finite weights safely', () {
      final missingWeight = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10),
        StrengthSetDurationInput(repetitions: 10),
      ]);
      final zeroWeight = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: 0),
        StrengthSetDurationInput(repetitions: 10, weightKg: 0),
      ]);
      final negativeWeight = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: -20),
        StrengthSetDurationInput(repetitions: 10, weightKg: -20),
      ]);
      final nanWeight = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: double.nan),
        StrengthSetDurationInput(repetitions: 10, weightKg: double.nan),
      ]);
      final infWeight = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: double.infinity),
        StrengthSetDurationInput(repetitions: 10, weightKg: double.infinity),
      ]);

      expect(missingWeight, 260);
      expect(zeroWeight, missingWeight);
      expect(negativeWeight, missingWeight);
      expect(nanWeight, missingWeight);
      expect(infWeight, missingWeight);
    });

    test('weight adjustment is bounded per profile', () {
      final light = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: 20),
        StrengthSetDurationInput(repetitions: 10, weightKg: 20),
      ]);
      final moderate = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: 40),
        StrengthSetDurationInput(repetitions: 10, weightKg: 40),
      ]);
      final heavy = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: 80),
        StrengthSetDurationInput(repetitions: 10, weightKg: 80),
      ]);
      final veryHeavy = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: 120),
        StrengthSetDurationInput(repetitions: 10, weightKg: 120),
      ]);
      final extreme = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 10, weightKg: 999999.999),
        StrengthSetDurationInput(repetitions: 10, weightKg: 999999.999),
      ]);

      // general: setup (60) + active (80) + rest (120 + adj).
      expect(light, 260);
      expect(moderate, 275);
      expect(heavy, 290);
      expect(veryHeavy, 305);
      expect(extreme, veryHeavy);
    });

    test('kg and lb canonical conversions produce consistent estimates', () {
      final exercise = _catalogExercise('barbell_bench_press');
      final kgTotal = WorkoutLoadNormalizer.normalizeMassKg(
        loadValue: 40,
        unit: WorkoutLoadUnit.kg,
        basis: WorkoutLoadBasis.total,
      );
      final lbEquivalentTotal = WorkoutLoadNormalizer.normalizeMassKg(
        loadValue: 88.185,
        unit: WorkoutLoadUnit.lb,
        basis: WorkoutLoadBasis.total,
      );

      final fromKg = estimateStrengthDurationSeconds([
        StrengthSetDurationInput(repetitions: 8, weightKg: kgTotal),
        StrengthSetDurationInput(repetitions: 8, weightKg: kgTotal),
      ], exercise: exercise);
      final fromLb = estimateStrengthDurationSeconds([
        StrengthSetDurationInput(repetitions: 8, weightKg: lbEquivalentTotal),
        StrengthSetDurationInput(repetitions: 8, weightKg: lbEquivalentTotal),
      ], exercise: exercise);

      expect(fromLb, fromKg);
    });

    test('per-hand dumbbell drafts match canonical total mass inputs', () {
      final exercise = _catalogExercise('incline_dumbbell_chest_press');
      final drafts = List.generate(
        3,
        (_) => WorkoutSetDraft.mass(
          repetitions: 10,
          value: 12.5,
          unit: WorkoutLoadUnit.kg,
          basis: WorkoutLoadBasis.perHand,
          isCompleted: true,
        ),
      );
      final previewInputs = List.generate(
        3,
        (_) => const StrengthSetDurationInput(repetitions: 10, weightKg: 25),
      );

      final savedEstimate = estimateStrengthDurationSecondsFromDrafts(
        drafts,
        exercise: exercise,
      );
      final previewEstimate = estimateStrengthDurationSeconds(
        previewInputs,
        exercise: exercise,
      );

      expect(savedEstimate, 630);
      expect(savedEstimate, previewEstimate);
    });

    test('upper bound prevents unreasonably large durations', () {
      final hugeSetList = List.generate(
        1000,
        (_) => const StrengthSetDurationInput(repetitions: 100, weightKg: 120),
      );
      final result = estimateStrengthDurationSeconds(hugeSetList);
      expect(result, StrengthDurationHeuristic.maxEstimatedDurationSeconds);
      expect(result!, lessThanOrEqualTo(maxSafeJavaScriptInteger));
      expect(result, greaterThanOrEqualTo(1));
    });

    test('returns deterministic output for identical inputs', () {
      final exercise = _catalogExercise('barbell_bench_press');
      const sets = [
        StrengthSetDurationInput(repetitions: 12, weightKg: 50),
        StrengthSetDurationInput(repetitions: 10, weightKg: 60),
        StrengthSetDurationInput(repetitions: 8, weightKg: 80),
      ];
      final first = estimateStrengthDurationSeconds(sets, exercise: exercise);
      final second = estimateStrengthDurationSeconds(sets, exercise: exercise);
      expect(first, second);
      // compound: setup (120) + (12+10+8)*5 (150) + (165+30)*2 (390) = 660s.
      expect(first, 660);
    });

    test(
      'draft adapter excludes incomplete sets and handles non-mass loads',
      () {
        final result = estimateStrengthDurationSecondsFromDrafts([
          WorkoutSetDraft(repetitions: 10, weightKg: 40, isCompleted: true),
          WorkoutSetDraft(repetitions: 10, weightKg: 120, isCompleted: false),
          WorkoutSetDraft.plateCount(
            repetitions: 10,
            plates: 5,
            isCompleted: true,
          ),
        ]);
        // general, 2 completed sets: setup (60) + active (80) + rest (120 + 15) = 275s.
        expect(result, 275);
      },
    );

    test(
      'classifies compound overhead shoulder presses as compound and barbell curls as isolation',
      () {
        expect(
          resolveStrengthExerciseProfile(
            _catalogExercise('seated_dumbbell_shoulder_press'),
          ),
          StrengthExerciseProfile.compound,
        );
        expect(
          resolveStrengthExerciseProfile(_catalogExercise('arnold_press')),
          StrengthExerciseProfile.compound,
        );
        expect(
          resolveStrengthExerciseProfile(_catalogExercise('barbell_curl')),
          StrengthExerciseProfile.isolation,
        );
        expect(
          resolveStrengthExerciseProfile(_catalogExercise('preacher_curl')),
          StrengthExerciseProfile.isolation,
        );

        // Even a legacy/custom overhead shoulder press listing only Triceps
        // as secondary and no defaultRestSeconds resolves to compound.
        final customOverheadPress = Exercise(
          id: '223e4567-e89b-42d3-a456-426614174110',
          name: 'Custom Dumbbell Overhead Press',
          categoryId: 'shoulders',
          description: 'Overhead dumbbell shoulder press.',
          instructions: const ['Bring weights to shoulders.', 'Press overhead.'],
          primaryMuscles: const ['Shoulders'],
          secondaryMuscles: const ['Triceps'],
          equipment: const [Equipment.dumbbell],
          difficulty: ExerciseDifficulty.intermediate,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        );
        expect(
          resolveStrengthExerciseProfile(customOverheadPress),
          StrengthExerciseProfile.compound,
        );
        expect(resolveBaseRestSeconds(exercise: customOverheadPress), 165);

        // Built-in seated dumbbell shoulder press uses its explicit 135s rest
        // with compound setup (120s), tempo (5s/rep), and weight adj (+15s at 30kg).
        final builtInPress = _catalogExercise('seated_dumbbell_shoulder_press');
        final pressEstimate = estimateStrengthDurationSeconds(
          const [
            StrengthSetDurationInput(repetitions: 10, weightKg: 30),
            StrengthSetDurationInput(repetitions: 10, weightKg: 30),
            StrengthSetDurationInput(repetitions: 10, weightKg: 30),
          ],
          exercise: builtInPress,
        );
        // 120 + 3*(10*5) + 2*(135 + 15) = 120 + 150 + 300 = 570s.
        expect(pressEstimate, 570);
      },
    );

    test(
      'prefers explicit exercise defaultRestSeconds without double-counting and falls back deterministically when null',
      () {
        final explicitRestExercise = Exercise(
          id: '223e4567-e89b-42d3-a456-426614174111',
          name: 'Heavy Custom Squat',
          categoryId: 'legs',
          description: 'Custom compound squat with explicit 180s rest.',
          instructions: const ['Brace trunk.', 'Squat to depth and stand.'],
          primaryMuscles: const ['Quadriceps'],
          secondaryMuscles: const ['Glutes', 'Hamstrings'],
          equipment: const [Equipment.barbell],
          difficulty: ExerciseDifficulty.intermediate,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
          defaultRestSeconds: 180,
        );
        final nullRestExercise = Exercise(
          id: '223e4567-e89b-42d3-a456-426614174112',
          name: 'Legacy Custom Squat',
          categoryId: 'legs',
          description: 'Custom compound squat without explicit rest.',
          instructions: const ['Brace trunk.', 'Squat to depth and stand.'],
          primaryMuscles: const ['Quadriceps'],
          secondaryMuscles: const ['Glutes', 'Hamstrings'],
          equipment: const [Equipment.barbell],
          difficulty: ExerciseDifficulty.intermediate,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        );

        const twoSets = [
          StrengthSetDurationInput(repetitions: 5, weightKg: 100),
          StrengthSetDurationInput(repetitions: 5, weightKg: 100),
        ];

        // Explicit 180s: setup (120) + 2*(5*5) (50) + 1*(180 + 45) (225) = 395s.
        expect(resolveBaseRestSeconds(exercise: explicitRestExercise), 180);
        expect(
          estimateStrengthDurationSeconds(
            twoSets,
            exercise: explicitRestExercise,
          ),
          395,
        );

        // Null fallback (compound 165s): 120 + 50 + (165 + 45) = 380s.
        expect(resolveBaseRestSeconds(exercise: nullRestExercise), 165);
        expect(
          estimateStrengthDurationSeconds(twoSets, exercise: nullRestExercise),
          380,
        );

        // Single set never adds rest even when defaultRestSeconds is set.
        expect(
          estimateStrengthDurationSeconds(
            const [StrengthSetDurationInput(repetitions: 5, weightKg: 100)],
            exercise: explicitRestExercise,
          ),
          145, // 120 + 25
        );
      },
    );
  });
}
