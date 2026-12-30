import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_metrics_estimator.dart';
import 'package:fittrack/features/steps/presentation/step_formatters.dart';
import 'package:fittrack/features/weight/domain/bmi_calculator.dart';
import 'package:fittrack/features/weight/domain/weight_values.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StepMetricsEstimator — distance calculations', () {
    test(
      'calculates distance from valid profile height in metric and imperial',
      () {
        final estimate = StepMetricsEstimator.estimate(
          steps: 10000,
          heightCm: 175,
          weightKg: 70,
        );

        final distance = estimate.distance as StepDistanceAvailable;
        expect(distance.basis, StepDistanceBasis.profileHeight);
        expect(distance.usedAverageStrideFallback, isFalse);
        expect(distance.stepLengthMeters, closeTo(175 * 0.00414, 1e-12));
        expect(distance.distanceMeters, closeTo(7245, 1e-9));
        expect(distance.distanceKm, closeTo(7.245, 1e-12));
        expect(distance.distanceMiles, closeTo(7.245 / 1.609344, 1e-12));
      },
    );

    test('uses average-stride fallback when height is missing', () {
      final estimate = StepMetricsEstimator.estimate(
        steps: 5000,
        heightCm: null,
        weightKg: 70,
      );

      final distance = estimate.distance as StepDistanceAvailable;
      expect(distance.basis, StepDistanceBasis.averageStrideFallback);
      expect(distance.usedAverageStrideFallback, isTrue);
      expect(distance.stepLengthMeters, fallbackWalkingStepLengthMeters);
      expect(distance.distanceMeters, closeTo(3600, 1e-9));
      expect(distance.distanceKm, closeTo(3.6, 1e-12));
      expect(distance.distanceMiles, closeTo(3.6 / 1.609344, 1e-12));
    });

    test('accepts exact minimum and maximum valid height bounds', () {
      final minHeight = StepMetricsEstimator.estimate(
        steps: 1000,
        heightCm: minBmiHeightCm,
        weightKg: 50,
      );
      final maxHeight = StepMetricsEstimator.estimate(
        steps: 1000,
        heightCm: maxBmiHeightCm,
        weightKg: 90,
      );

      expect(
        (minHeight.distance as StepDistanceAvailable).basis,
        StepDistanceBasis.profileHeight,
      );
      expect(
        (maxHeight.distance as StepDistanceAvailable).basis,
        StepDistanceBasis.profileHeight,
      );
    });

    test(
      'returns zero distance for zero steps and keeps missing steps distinct',
      () {
        final zeroEstimate = StepMetricsEstimator.estimate(
          steps: 0,
          heightCm: 170,
          weightKg: null,
        );
        final missingEstimate = StepMetricsEstimator.estimate(
          steps: null,
          heightCm: 170,
          weightKg: 70,
        );

        final zeroDistance = zeroEstimate.distance as StepDistanceAvailable;
        expect(zeroDistance.distanceMeters, 0);
        expect(zeroDistance.distanceKm, 0);
        expect(zeroDistance.distanceMiles, 0);

        expect(
          missingEstimate.distance,
          isA<StepDistanceUnavailable>().having(
            (r) => r.reason,
            'reason',
            StepMetricUnavailableReason.missingSteps,
          ),
        );
        expect(
          missingEstimate.activeCalories,
          isA<StepActiveCaloriesUnavailable>().having(
            (r) => r.reason,
            'reason',
            StepMetricUnavailableReason.missingSteps,
          ),
        );
      },
    );

    test('handles very large valid step counts with finite values', () {
      final estimate = StepMetricsEstimator.estimate(
        steps: maxStepCount,
        heightCm: maxBmiHeightCm,
        weightKg: maxWeightKg,
      );

      final distance = estimate.distance as StepDistanceAvailable;
      final calories = estimate.activeCalories as StepActiveCaloriesAvailable;
      expect(distance.distanceMeters.isFinite, isTrue);
      expect(distance.distanceKm.isFinite, isTrue);
      expect(distance.distanceMiles.isFinite, isTrue);
      expect(calories.activeCaloriesKcal.isFinite, isTrue);
      expect(distance.distanceKm, greaterThan(0));
      expect(calories.activeCaloriesKcal, greaterThan(0));
    });
  });

  group('StepMetricsEstimator — active calorie calculations', () {
    test('computes net active walking calories without BMR or TDEE', () {
      final estimate = StepMetricsEstimator.estimate(
        steps: 10000,
        heightCm: null,
        weightKg: 70,
      );

      // 10,000 * 0.72m = 7.2 km; 70 kg * 7.2 km * 0.50 kcal/(kg·km) = 252 kcal.
      final calories = estimate.activeCalories as StepActiveCaloriesAvailable;
      expect(calories.basis, StepDistanceBasis.averageStrideFallback);
      expect(calories.usedAverageStrideFallback, isTrue);
      expect(calories.activeCaloriesKcal, closeTo(252.0, 1e-9));
    });

    test('scales linearly across different valid body weights', () {
      final lighter = StepMetricsEstimator.estimate(
        steps: 8000,
        heightCm: 170,
        weightKg: 60,
      );
      final heavier = StepMetricsEstimator.estimate(
        steps: 8000,
        heightCm: 170,
        weightKg: 90,
      );

      final lightKcal = (lighter.activeCalories as StepActiveCaloriesAvailable)
          .activeCaloriesKcal;
      final heavyKcal = (heavier.activeCalories as StepActiveCaloriesAvailable)
          .activeCaloriesKcal;
      expect(heavyKcal / lightKcal, closeTo(1.5, 1e-12));
    });

    test('returns zero active calories for zero steps even when weight is missing or invalid', () {
      final missingWeight = StepMetricsEstimator.estimate(
        steps: 0,
        heightCm: 170,
        weightKg: null,
      );
      final invalidWeight = StepMetricsEstimator.estimate(
        steps: 0,
        heightCm: 170,
        weightKg: -5,
      );

      expect(
        (missingWeight.activeCalories as StepActiveCaloriesAvailable)
            .activeCaloriesKcal,
        0,
      );
      expect(
        (invalidWeight.activeCalories as StepActiveCaloriesAvailable)
            .activeCaloriesKcal,
        0,
      );
    });

    test('returns unavailable active calories when weight is missing while keeping distance available', () {
      final estimate = StepMetricsEstimator.estimate(
        steps: 4000,
        heightCm: 175,
        weightKg: null,
      );

      expect(estimate.distance, isA<StepDistanceAvailable>());
      expect(
        estimate.activeCalories,
        isA<StepActiveCaloriesUnavailable>().having(
          (r) => r.reason,
          'reason',
          StepMetricUnavailableReason.missingWeight,
        ),
      );
    });
  });

  group('StepMetricsEstimator — validation and fallbacks', () {
    test('falls back to average stride for invalid height values while still calculating calories', () {
      for (final badHeight in <double>[
        minBmiHeightCm - 0.1,
        maxBmiHeightCm + 0.1,
        0,
        -170,
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        final estimate = StepMetricsEstimator.estimate(
          steps: 1000,
          heightCm: badHeight,
          weightKg: 70,
        );

        final distance = estimate.distance as StepDistanceAvailable;
        expect(distance.basis, StepDistanceBasis.averageStrideFallback);
        expect(distance.stepLengthMeters, fallbackWalkingStepLengthMeters);
        expect(
          (estimate.activeCalories as StepActiveCaloriesAvailable)
              .activeCaloriesKcal,
          closeTo(70 * 0.72 * 0.50, 1e-9),
        );
      }
    });

    test('returns invalidWeight for invalid or non-finite weights without fabricating defaults', () {
      for (final badWeight in <double>[
        0,
        -1,
        minWeightKg - 0.005,
        maxWeightKg + 0.01,
        70.123, // Exceeds canonical 2-decimal precision in validateWeightKg.
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        final estimate = StepMetricsEstimator.estimate(
          steps: 2000,
          heightCm: 170,
          weightKg: badWeight,
        );

        expect(estimate.distance, isA<StepDistanceAvailable>());
        expect(
          estimate.activeCalories,
          isA<StepActiveCaloriesUnavailable>().having(
            (r) => r.reason,
            'reason',
            StepMetricUnavailableReason.invalidWeight,
          ),
        );
      }
    });

    test('rejects negative and above-max step counts safely', () {
      for (final badSteps in <int>[-1, -1000, maxStepCount + 1]) {
        final estimate = StepMetricsEstimator.estimate(
          steps: badSteps,
          heightCm: 170,
          weightKg: 70,
        );

        expect(
          estimate.distance,
          isA<StepDistanceUnavailable>().having(
            (r) => r.reason,
            'reason',
            StepMetricUnavailableReason.invalidSteps,
          ),
        );
        expect(
          estimate.activeCalories,
          isA<StepActiveCaloriesUnavailable>().having(
            (r) => r.reason,
            'reason',
            StepMetricUnavailableReason.invalidSteps,
          ),
        );
      }
    });

    test('accepts exact minimum and maximum valid weight bounds', () {
      final minWeight = StepMetricsEstimator.estimate(
        steps: 1000,
        heightCm: 170,
        weightKg: minWeightKg,
      );
      final maxWeight = StepMetricsEstimator.estimate(
        steps: 1000,
        heightCm: 170,
        weightKg: maxWeightKg,
      );

      expect(minWeight.activeCalories, isA<StepActiveCaloriesAvailable>());
      expect(maxWeight.activeCalories, isA<StepActiveCaloriesAvailable>());
    });
  });

  group('step_formatters — distance and active calorie helpers', () {
    test(
      'formats metric and imperial distances with appropriate precision',
      () {
        expect(formatWalkingDistanceKm(0), '0 km');
        expect(formatWalkingDistanceMiles(0), '0 mi');
        expect(formatWalkingDistanceKm(4.824), '4.82 km');
        expect(formatWalkingDistanceMiles(2.994), '2.99 mi');
        expect(formatWalkingDistanceKm(9.996), '10.0 km');
        expect(formatWalkingDistanceKm(12.36), '12.4 km');
        expect(formatWalkingDistanceMiles(1234.54), '1,234.5 mi');
        expect(formatWalkingDistanceKm(double.nan), unavailableStepMetricLabel);
        expect(formatWalkingDistanceMiles(-1), unavailableStepMetricLabel);
      },
    );

    test('applies decimal half-up rounding consistently at boundaries', () {
      // Exact literal and IEEE-754 computed 7.245 both round half up.
      expect(formatWalkingDistanceKm(7.245), '7.25 km');
      expect(
        formatWalkingDistanceKm((10000 * (175 * 0.00414)) / 1000.0),
        '7.25 km',
      );
      expect(formatWalkingDistanceKm(1.005), '1.01 km');
      expect(formatWalkingDistanceKm(0.005), '0.01 km');

      // Values genuinely below the rounding boundary stay rounded down.
      expect(formatWalkingDistanceKm(7.244999), '7.24 km');
      expect(formatWalkingDistanceKm(7.2449999999), '7.24 km');
      expect(formatWalkingDistanceKm(7.244999999999), '7.24 km');
      expect(formatWalkingDistanceKm(0.004999), '0.00 km');

      // Transition around 10 km switches cleanly from 2 decimals to 1 decimal.
      expect(formatWalkingDistanceKm(9.994999), '9.99 km');
      expect(formatWalkingDistanceKm(9.995), '10.0 km');
      expect(formatWalkingDistanceKm(9.996), '10.0 km');
      expect(formatWalkingDistanceKm(10.049999), '10.0 km');
      expect(formatWalkingDistanceKm(10.05), '10.1 km');

      // One-decimal midpoint above 10 and comma grouping.
      expect(formatWalkingDistanceKm(12.349999), '12.3 km');
      expect(formatWalkingDistanceKm(12.35), '12.4 km');
      expect(formatWalkingDistanceMiles(1234.55), '1,234.6 mi');
      expect(
        formatWalkingDistanceKm(double.infinity),
        unavailableStepMetricLabel,
      );
    });

    test(
      'formats whole kcal active calories and explicit unavailable labels',
      () {
        expect(formatActiveCaloriesKcal(0), '0 kcal');
        expect(formatActiveCaloriesKcal(251.6), '252 kcal');
        expect(formatActiveCaloriesKcal(1240.2), '1,240 kcal');
        expect(
          formatActiveCaloriesKcal(double.infinity),
          unavailableStepMetricLabel,
        );
        expect(formatActiveCaloriesKcal(-10), unavailableStepMetricLabel);
        expect(
          formatUnavailableStepMetric(
            reason: StepMetricUnavailableReason.missingSteps,
          ),
          'Not recorded',
        );
        expect(
          formatUnavailableStepMetric(
            reason: StepMetricUnavailableReason.missingWeight,
          ),
          'Add weight to estimate',
        );
      },
    );

    test('formats sealed results and stride estimate notes', () {
      final profileEstimate = StepMetricsEstimator.estimate(
        steps: 10000,
        heightCm: 175,
        weightKg: 70,
      );
      final fallbackEstimate = StepMetricsEstimator.estimate(
        steps: 5000,
        heightCm: null,
        weightKg: null,
      );
      final missingEstimate = StepMetricsEstimator.estimate(
        steps: null,
        heightCm: 175,
        weightKg: 70,
      );

      expect(
        formatWalkingDistanceResult(
          profileEstimate.distance,
          unit: MeasurementSystem.metric,
        ),
        '7.25 km',
      );
      expect(
        formatWalkingDistanceResult(
          profileEstimate.distance,
          unit: MeasurementSystem.imperial,
        ),
        '4.50 mi',
      );
      expect(
        formatActiveCaloriesResult(profileEstimate.activeCalories),
        '254 kcal',
      );
      expect(formatStrideEstimateNote(profileEstimate.distance), 'Est.');
      expect(
        formatStrideEstimateNote(fallbackEstimate.distance),
        'Est. · average stride',
      );
      expect(
        formatActiveCaloriesResult(fallbackEstimate.activeCalories),
        'Add weight to estimate',
      );
      expect(
        formatWalkingDistanceResult(
          missingEstimate.distance,
          unit: MeasurementSystem.metric,
        ),
        'Not recorded',
      );
      expect(formatStrideEstimateNote(missingEstimate.distance), isNull);
    });
  });
}
