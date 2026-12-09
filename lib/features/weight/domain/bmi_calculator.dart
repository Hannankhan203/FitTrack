import '../../profile/domain/personal_profile.dart';
import 'weight_record.dart';
import 'weight_values.dart';

const double minBmiHeightCm = 30;
const double maxBmiHeightCm = 300;

enum BmiUnavailableReason { missingWeight, missingHeight, invalidMeasurement }

sealed class BmiCalculationResult {
  const BmiCalculationResult();
}

final class BmiAvailable extends BmiCalculationResult {
  const BmiAvailable(this.value);
  final double value;
}

final class BmiUnavailable extends BmiCalculationResult {
  const BmiUnavailable(this.reason);
  final BmiUnavailableReason reason;
}

/// Calculates a raw BMI only. Classification and medical interpretation are
/// deliberately outside this foundation.
abstract final class BmiCalculator {
  static BmiCalculationResult calculate({
    required double? weightKg,
    required double? heightCm,
  }) {
    if (weightKg == null) {
      return const BmiUnavailable(BmiUnavailableReason.missingWeight);
    }
    if (heightCm == null) {
      return const BmiUnavailable(BmiUnavailableReason.missingHeight);
    }
    var validWeight = false;
    try {
      validateWeightKg(weightKg, 'weight_kg');
      validWeight = true;
    } on WeightValidationException {
      // BMI accepts the same canonical kilogram values as saved records.
    }
    if (!validWeight ||
        !heightCm.isFinite ||
        heightCm < minBmiHeightCm ||
        heightCm > maxBmiHeightCm) {
      return const BmiUnavailable(BmiUnavailableReason.invalidMeasurement);
    }
    final heightMeters = heightCm / 100;
    final value = weightKg / (heightMeters * heightMeters);
    return value.isFinite
        ? BmiAvailable(value)
        : const BmiUnavailable(BmiUnavailableReason.invalidMeasurement);
  }

  /// Reuses the existing personal profile's canonical centimeter height and
  /// the latest saved weight record as the weight input.
  static BmiCalculationResult forProfile({
    required WeightRecord? latestWeight,
    required PersonalProfile? profile,
  }) =>
      calculate(weightKg: latestWeight?.weightKg, heightCm: profile?.heightCm);
}
