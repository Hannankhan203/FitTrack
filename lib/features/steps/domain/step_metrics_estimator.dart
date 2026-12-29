import '../../weight/domain/bmi_calculator.dart';
import '../../weight/domain/weight_values.dart';
import 'daily_steps_values.dart';

/// Gender-neutral factor converting height in centimetres to walking step
/// length in metres (`stepLengthMetres = heightCm * 0.00414`).
const double walkingStepLengthHeightFactor = 0.00414;

/// Conservative adult average walking step length in metres used when height
/// is missing or outside `[minBmiHeightCm, maxBmiHeightCm]`.
const double fallbackWalkingStepLengthMeters = 0.72;

/// Exact international mile conversion factor.
const double kilometersPerMile = 1.609344;

/// Conservative net active energy cost of level walking in kcal/(kg·km).
///
/// Excludes resting metabolic rate (RMR/BMR) and does not represent total daily
/// energy expenditure (TDEE).
const double walkingActiveKcalPerKgPerKm = 0.50;

/// Indicates whether walking distance used the user's profile height or the
/// average-stride fallback.
enum StepDistanceBasis { profileHeight, averageStrideFallback }

/// Explicit reasons why a derived walking metric cannot be produced.
enum StepMetricUnavailableReason {
  missingSteps,
  invalidSteps,
  missingWeight,
  invalidWeight,
  invalidResult,
}

sealed class StepDistanceResult {
  const StepDistanceResult();
}

final class StepDistanceAvailable extends StepDistanceResult {
  const StepDistanceAvailable({
    required this.distanceMeters,
    required this.distanceKm,
    required this.stepLengthMeters,
    required this.basis,
  });

  final double distanceMeters;
  final double distanceKm;
  final double stepLengthMeters;
  final StepDistanceBasis basis;

  double get distanceMiles => distanceKm / kilometersPerMile;

  bool get usedAverageStrideFallback =>
      basis == StepDistanceBasis.averageStrideFallback;
}

final class StepDistanceUnavailable extends StepDistanceResult {
  const StepDistanceUnavailable(this.reason);

  final StepMetricUnavailableReason reason;
}

sealed class StepActiveCaloriesResult {
  const StepActiveCaloriesResult();
}

final class StepActiveCaloriesAvailable extends StepActiveCaloriesResult {
  const StepActiveCaloriesAvailable({
    required this.activeCaloriesKcal,
    required this.basis,
  });

  final double activeCaloriesKcal;
  final StepDistanceBasis basis;

  bool get usedAverageStrideFallback =>
      basis == StepDistanceBasis.averageStrideFallback;
}

final class StepActiveCaloriesUnavailable extends StepActiveCaloriesResult {
  const StepActiveCaloriesUnavailable(this.reason);

  final StepMetricUnavailableReason reason;
}

/// Combined immutable estimate for a single step count.
final class StepMetricsEstimate {
  const StepMetricsEstimate({
    required this.distance,
    required this.activeCalories,
  });

  final StepDistanceResult distance;
  final StepActiveCaloriesResult activeCalories;
}

/// Pure-Dart estimator for walking distance and net active walking calories.
///
/// Keeps derived estimates strictly separate from resting metabolism/TDEE,
/// dietary nutrition intake, and manually logged cardio activities. Never
/// fabricates a default body weight or treats unrecorded (`null`) steps as `0`.
abstract final class StepMetricsEstimator {
  static StepMetricsEstimate estimate({
    required int? steps,
    double? heightCm,
    double? weightKg,
  }) {
    if (steps == null) {
      return const StepMetricsEstimate(
        distance: StepDistanceUnavailable(
          StepMetricUnavailableReason.missingSteps,
        ),
        activeCalories: StepActiveCaloriesUnavailable(
          StepMetricUnavailableReason.missingSteps,
        ),
      );
    }

    if (steps < 0 || steps > maxStepCount) {
      return const StepMetricsEstimate(
        distance: StepDistanceUnavailable(
          StepMetricUnavailableReason.invalidSteps,
        ),
        activeCalories: StepActiveCaloriesUnavailable(
          StepMetricUnavailableReason.invalidSteps,
        ),
      );
    }

    final (stepLengthMeters, basis) = _resolveStepLength(heightCm);

    if (steps == 0) {
      return StepMetricsEstimate(
        distance: StepDistanceAvailable(
          distanceMeters: 0,
          distanceKm: 0,
          stepLengthMeters: stepLengthMeters,
          basis: basis,
        ),
        activeCalories: StepActiveCaloriesAvailable(
          activeCaloriesKcal: 0,
          basis: basis,
        ),
      );
    }

    final distanceMeters = steps * stepLengthMeters;
    final distanceKm = distanceMeters / 1000.0;
    final distanceMiles = distanceKm / kilometersPerMile;

    if (!distanceMeters.isFinite ||
        !distanceKm.isFinite ||
        !distanceMiles.isFinite ||
        distanceMeters < 0 ||
        distanceKm < 0) {
      return const StepMetricsEstimate(
        distance: StepDistanceUnavailable(
          StepMetricUnavailableReason.invalidResult,
        ),
        activeCalories: StepActiveCaloriesUnavailable(
          StepMetricUnavailableReason.invalidResult,
        ),
      );
    }

    final distance = StepDistanceAvailable(
      distanceMeters: distanceMeters,
      distanceKm: distanceKm,
      stepLengthMeters: stepLengthMeters,
      basis: basis,
    );

    final activeCalories = _estimateActiveCalories(
      distanceKm: distanceKm,
      basis: basis,
      weightKg: weightKg,
    );

    return StepMetricsEstimate(
      distance: distance,
      activeCalories: activeCalories,
    );
  }

  static (double, StepDistanceBasis) _resolveStepLength(double? heightCm) {
    if (heightCm != null &&
        heightCm.isFinite &&
        heightCm >= minBmiHeightCm &&
        heightCm <= maxBmiHeightCm) {
      return (
        heightCm * walkingStepLengthHeightFactor,
        StepDistanceBasis.profileHeight,
      );
    }
    return (
      fallbackWalkingStepLengthMeters,
      StepDistanceBasis.averageStrideFallback,
    );
  }

  static StepActiveCaloriesResult _estimateActiveCalories({
    required double distanceKm,
    required StepDistanceBasis basis,
    required double? weightKg,
  }) {
    if (weightKg == null) {
      return const StepActiveCaloriesUnavailable(
        StepMetricUnavailableReason.missingWeight,
      );
    }

    final double validatedWeightKg;
    try {
      validatedWeightKg = validateWeightKg(weightKg, 'weight_kg');
    } on WeightValidationException {
      return const StepActiveCaloriesUnavailable(
        StepMetricUnavailableReason.invalidWeight,
      );
    }

    final activeCaloriesKcal =
        validatedWeightKg * distanceKm * walkingActiveKcalPerKgPerKm;
    if (!activeCaloriesKcal.isFinite || activeCaloriesKcal < 0) {
      return const StepActiveCaloriesUnavailable(
        StepMetricUnavailableReason.invalidResult,
      );
    }

    return StepActiveCaloriesAvailable(
      activeCaloriesKcal: activeCaloriesKcal,
      basis: basis,
    );
  }
}
