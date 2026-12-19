import 'package:fittrack/core/constants/safe_integer.dart';
import 'package:fittrack/features/workouts/domain/strength_duration_estimator.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
      // 2 valid sets of 10 reps at 0 kg: 30 + 60 + 30 = 120s (invalid sets skipped).
      expect(result, 120);
    });

    test('single completed set adds no trailing rest and respects floor', () {
      expect(
        estimateStrengthDurationSeconds(const [
          StrengthSetDurationInput(repetitions: 1, weightKg: 150),
        ]),
        30,
      );
      expect(
        estimateStrengthDurationSeconds(const [
          StrengthSetDurationInput(repetitions: 10, weightKg: 150),
        ]),
        30,
      );
      expect(
        estimateStrengthDurationSeconds(const [
          StrengthSetDurationInput(repetitions: 20, weightKg: 150),
        ]),
        60,
      );
    });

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
      // 2 sets: (2 * 30) + (1 * 60) = 120s.
      expect(twoSets, 120);
      // 3 sets: (3 * 30) + (2 * 60) = 210s.
      expect(threeSets, 210);
      expect(threeSets! - twoSets!, 90);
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
        StrengthSetDurationInput(repetitions: 100, weightKg: 0),
      ]);
      final extremeReps = estimateStrengthDurationSeconds(const [
        StrengthSetDurationInput(repetitions: 2147483647, weightKg: 0),
      ]);
      expect(moderateReps!, greaterThan(lowReps!));
      expect(cappedReps, 300);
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

      expect(missingWeight, 120);
      expect(zeroWeight, missingWeight);
      expect(negativeWeight, missingWeight);
      expect(nanWeight, missingWeight);
      expect(infWeight, missingWeight);
    });

    test('weight adjustment is conservative and strictly bounded', () {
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

      expect(light, 120);
      expect(moderate, 130);
      expect(heavy, 140);
      expect(veryHeavy, 150);
      expect(extreme, veryHeavy);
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
      const sets = [
        StrengthSetDurationInput(repetitions: 12, weightKg: 50),
        StrengthSetDurationInput(repetitions: 10, weightKg: 60),
        StrengthSetDurationInput(repetitions: 8, weightKg: 80),
      ];
      final first = estimateStrengthDurationSeconds(sets);
      final second = estimateStrengthDurationSeconds(sets);
      expect(first, second);
      // Active: (12 + 10 + 8) * 3 = 90s
      // Rest: (60 + 10) after set 1 + (60 + 10) after set 2 = 140s
      expect(first, 230);
    });

    test('draft adapter excludes incomplete sets', () {
      final result = estimateStrengthDurationSecondsFromDrafts([
        WorkoutSetDraft(repetitions: 10, weightKg: 40, isCompleted: true),
        WorkoutSetDraft(repetitions: 10, weightKg: 120, isCompleted: false),
        WorkoutSetDraft(repetitions: 10, weightKg: 40, isCompleted: true),
      ]);
      // Only the 2 completed sets at 40 kg count: 30 + (60 + 10) + 30 = 130s.
      expect(result, 130);
    });
  });
}
