import '../../profile/domain/profile_values.dart';
import '../domain/step_metrics_estimator.dart';

const String unavailableStepMetricLabel = '—';

String formatStepCount(int value) => value.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
  (match) => '${match[1]},',
);

String formatStepAverage(double value) {
  final rounded = value.roundToDouble();
  if (value == rounded) return formatStepCount(rounded.toInt());
  final parts = value.toStringAsFixed(1).split('.');
  return '${formatStepCount(int.parse(parts.first))}.${parts.last}';
}

String formatWalkingDistance(
  double distance, {
  required MeasurementSystem unit,
}) {
  if (!distance.isFinite || distance < 0) return unavailableStepMetricLabel;
  final suffix = unit == MeasurementSystem.imperial ? 'mi' : 'km';
  if (distance == 0) return '0 $suffix';

  final useOneDecimal =
      distance >= 10 ||
      (distance >= 9.99 && _roundHalfUpDecimal(distance, 2).$1 >= 10);
  final decimals = useOneDecimal ? 1 : 2;
  final (whole, fraction) = _roundHalfUpDecimal(distance, decimals);
  return '${formatStepCount(whole)}.$fraction $suffix';
}

/// Rounds a non-negative finite [value] using decimal half-up rounding to
/// [decimals] (1 or 2) fractional digits.
///
/// Rendering through `toStringAsFixed(12)` first snaps sub-`0.5e-12` IEEE-754
/// binary64 drift (for example `7.244999999999999` from `175 * 0.00414 * 10`)
/// to its exact decimal representation without shifting values that are
/// genuinely below a rounding boundary.
(int whole, String fraction) _roundHalfUpDecimal(double value, int decimals) {
  final fixed = value >= 1e15
      ? value.toStringAsFixed(decimals)
      : value.toStringAsFixed(12);
  final dot = fixed.indexOf('.');
  var whole = int.parse(fixed.substring(0, dot));
  final fracDigits = fixed.substring(dot + 1);
  final scale = decimals == 1 ? 10 : 100;
  var frac = int.parse(fracDigits.substring(0, decimals));
  if (fracDigits.length > decimals && fracDigits.codeUnitAt(decimals) >= 53) {
    frac += 1;
    if (frac >= scale) {
      frac = 0;
      whole += 1;
    }
  }
  return (whole, frac.toString().padLeft(decimals, '0'));
}

String formatWalkingDistanceKm(double distanceKm) =>
    formatWalkingDistance(distanceKm, unit: MeasurementSystem.metric);

String formatWalkingDistanceMiles(double distanceMiles) =>
    formatWalkingDistance(distanceMiles, unit: MeasurementSystem.imperial);

String formatWalkingDistanceResult(
  StepDistanceResult result, {
  required MeasurementSystem unit,
  String? unavailableLabel,
}) => switch (result) {
  StepDistanceAvailable() =>
    unit == MeasurementSystem.imperial
        ? formatWalkingDistanceMiles(result.distanceMiles)
        : formatWalkingDistanceKm(result.distanceKm),
  StepDistanceUnavailable(:final reason) =>
    unavailableLabel ?? formatUnavailableStepMetric(reason: reason),
};

String formatActiveCaloriesKcal(double caloriesKcal) {
  if (!caloriesKcal.isFinite || caloriesKcal < 0) {
    return unavailableStepMetricLabel;
  }
  return '${formatStepCount(caloriesKcal.round())} kcal';
}

String formatActiveCaloriesResult(
  StepActiveCaloriesResult result, {
  String? unavailableLabel,
}) => switch (result) {
  StepActiveCaloriesAvailable(:final activeCaloriesKcal) =>
    formatActiveCaloriesKcal(activeCaloriesKcal),
  StepActiveCaloriesUnavailable(:final reason) =>
    unavailableLabel ?? formatUnavailableStepMetric(reason: reason),
};

String formatUnavailableStepMetric({StepMetricUnavailableReason? reason}) =>
    switch (reason) {
      StepMetricUnavailableReason.missingSteps => 'Not recorded',
      StepMetricUnavailableReason.missingWeight ||
      StepMetricUnavailableReason.invalidWeight => 'Add weight to estimate',
      StepMetricUnavailableReason.invalidSteps ||
      StepMetricUnavailableReason.invalidResult ||
      null => unavailableStepMetricLabel,
    };

String? formatStrideEstimateNote(StepDistanceResult result) => switch (result) {
  StepDistanceAvailable(:final usedAverageStrideFallback) =>
    usedAverageStrideFallback ? 'Est. · average stride' : 'Est.',
  StepDistanceUnavailable() => null,
};

/// Formats an estimated walking duration compactly (e.g., `30s`, `2m`, `2m 15s`,
/// `1h 12m`). Returns [unavailableStepMetricLabel] when null or negative.
String formatEstimatedWalkingDuration(Duration? duration) {
  if (duration == null || duration.isNegative) {
    return unavailableStepMetricLabel;
  }
  final totalSeconds = duration.inSeconds;
  if (totalSeconds == 0) {
    return '0 min';
  }
  if (totalSeconds < 60) {
    return '${totalSeconds}s';
  }
  final totalMinutes = totalSeconds ~/ 60;
  final remSeconds = totalSeconds % 60;
  if (totalMinutes < 60) {
    if (remSeconds == 0 || totalMinutes >= 10) {
      return '${totalMinutes}m';
    }
    return '${totalMinutes}m ${remSeconds}s';
  }
  final hours = totalMinutes ~/ 60;
  final remMinutes = totalMinutes % 60;
  if (remMinutes == 0) {
    return '${hours}h';
  }
  return '${hours}h ${remMinutes}m';
}

/// Formats a local hour index (`0..23`) into a 12-hour label (`12 AM`–`11 PM`).
String formatLocalHourLabel(int hour) {
  final normalized = hour.clamp(0, 23);
  if (normalized == 0) return '12 AM';
  if (normalized < 12) return '$normalized AM';
  if (normalized == 12) return '12 PM';
  return '${normalized - 12} PM';
}

