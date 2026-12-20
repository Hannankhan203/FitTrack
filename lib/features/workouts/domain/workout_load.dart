/// Canonical load-measurement types, duration provenance, and fixed-point
/// mass normalization matching the Supabase workout schema (migrations 022/023).
library;

const double maxWorkoutLoadValue = 999999.999;
const double maxWorkoutMassKg = 999999.999;
final BigInt _maxMilliValue = BigInt.from(999999999);
final BigInt _lbToKgFactorNumerator = BigInt.from(
  45359237,
); // 0.45359237 * 10^8
final BigInt _lbToKgDivisor = BigInt.from(100000000); // 10^8
final BigInt _two = BigInt.from(2);

enum WorkoutLoadType {
  mass('mass'),
  plateCount('plate_count'),
  resistanceLevel('resistance_level'),
  bodyweight('bodyweight');

  const WorkoutLoadType(this.storageValue);
  final String storageValue;

  static WorkoutLoadType fromStorage(String value) {
    for (final entry in values) {
      if (entry.storageValue == value) return entry;
    }
    throw FormatException('Unknown WorkoutLoadType: $value');
  }
}

enum WorkoutLoadUnit {
  kg('kg'),
  lb('lb'),
  plate('plate'),
  level('level'),
  none('none');

  const WorkoutLoadUnit(this.storageValue);
  final String storageValue;

  static WorkoutLoadUnit fromStorage(String value) {
    for (final entry in values) {
      if (entry.storageValue == value) return entry;
    }
    throw FormatException('Unknown WorkoutLoadUnit: $value');
  }
}

enum WorkoutLoadBasis {
  total('total'),
  perHand('per_hand'),
  notApplicable('not_applicable'),
  legacyUnspecified('legacy_unspecified');

  const WorkoutLoadBasis(this.storageValue);
  final String storageValue;

  static WorkoutLoadBasis fromStorage(String value) {
    for (final entry in values) {
      if (entry.storageValue == value) return entry;
    }
    throw FormatException('Unknown WorkoutLoadBasis: $value');
  }
}

enum WorkoutDurationSource {
  none('none'),
  activeTimer('active_timer'),
  userEntered('user_entered'),
  estimated('estimated'),
  legacyUnspecified('legacy_unspecified');

  const WorkoutDurationSource(this.storageValue);
  final String storageValue;

  static WorkoutDurationSource fromStorage(String value) {
    for (final entry in values) {
      if (entry.storageValue == value) return entry;
    }
    throw FormatException('Unknown WorkoutDurationSource: $value');
  }
}

/// Deterministic, exact decimal fixed-point helper matching PostgreSQL
/// `round(numeric, 3)` (half away from zero for non-negative values) and
/// `fittrack_normalize_mass_kg(numeric, text, text)`.
abstract final class WorkoutLoadNormalizer {
  /// Rounds a finite non-negative [value] to 3 decimal places using half-up
  /// (half away from zero) decimal arithmetic matching `numeric(9,3)`.
  ///
  /// Throws [ArgumentError] if [value] is negative, non-finite, or exceeds
  /// [maxWorkoutLoadValue] after rounding.
  static double roundTo3Decimals(double value) {
    final milli = _toRoundedMilli(value, fieldName: 'value');
    return milli.toInt() / 1000.0;
  }

  /// Normalizes a mass entry in [unit] (`kg` or `lb`) and [basis] (`total` or
  /// `perHand`) to canonical total external mass in kilograms rounded to
  /// `numeric(9,3)`.
  ///
  /// For `perHand`, doubles the rounded input value before converting `lb` to
  /// `kg` via exact `0.45359237`, matching `fittrack_normalize_mass_kg`.
  /// Rejects `legacyUnspecified` or non-mass units/bases.
  static double normalizeMassKg({
    required double loadValue,
    required WorkoutLoadUnit unit,
    required WorkoutLoadBasis basis,
  }) {
    final milli = _normalizeMassMilli(
      loadValue: loadValue,
      unit: unit,
      basis: basis,
    );
    return milli.toInt() / 1000.0;
  }

  /// Returns `true` when [persistedWeightKg] matches the canonical mass kg
  /// normalized from [loadValue], [unit], and [basis].
  ///
  /// Allows [WorkoutLoadBasis.legacyUnspecified] ONLY when [unit] is
  /// [WorkoutLoadUnit.kg] and [persistedWeightKg] equals [loadValue] verbatim
  /// without doubling or unit conversion.
  static bool isCanonicalMassMatch({
    required double? persistedWeightKg,
    required double loadValue,
    required WorkoutLoadUnit unit,
    required WorkoutLoadBasis basis,
  }) {
    if (persistedWeightKg == null ||
        !persistedWeightKg.isFinite ||
        persistedWeightKg < 0 ||
        !loadValue.isFinite ||
        loadValue < 0) {
      return false;
    }
    if (basis == WorkoutLoadBasis.legacyUnspecified) {
      if (unit != WorkoutLoadUnit.kg) return false;
      if (loadValue > maxWorkoutMassKg ||
          persistedWeightKg > maxWorkoutMassKg) {
        return false;
      }
      return (persistedWeightKg - loadValue).abs() <= 1e-9;
    }
    if ((unit != WorkoutLoadUnit.kg && unit != WorkoutLoadUnit.lb) ||
        (basis != WorkoutLoadBasis.total &&
            basis != WorkoutLoadBasis.perHand)) {
      return false;
    }
    try {
      final expectedMilli = _normalizeMassMilli(
        loadValue: loadValue,
        unit: unit,
        basis: basis,
      );
      final expectedKg = expectedMilli.toInt() / 1000.0;
      return (persistedWeightKg - expectedKg).abs() <= 1e-9;
    } on ArgumentError {
      return false;
    }
  }

  static BigInt _normalizeMassMilli({
    required double loadValue,
    required WorkoutLoadUnit unit,
    required WorkoutLoadBasis basis,
  }) {
    if (unit != WorkoutLoadUnit.kg && unit != WorkoutLoadUnit.lb) {
      throw ArgumentError.value(unit, 'unit', 'Mass unit must be kg or lb.');
    }
    if (basis != WorkoutLoadBasis.total && basis != WorkoutLoadBasis.perHand) {
      throw ArgumentError.value(
        basis,
        'basis',
        'Mass normalization requires total or perHand basis.',
      );
    }
    final baseMilli = _toRoundedMilli(loadValue, fieldName: 'loadValue');
    final multipliedMilli = basis == WorkoutLoadBasis.perHand
        ? baseMilli * _two
        : baseMilli;
    final BigInt resultMilli;
    if (unit == WorkoutLoadUnit.kg) {
      resultMilli = multipliedMilli;
    } else {
      final numerator = multipliedMilli * _lbToKgFactorNumerator;
      final quotient = numerator ~/ _lbToKgDivisor;
      final remainder = numerator % _lbToKgDivisor;
      resultMilli = (remainder * _two >= _lbToKgDivisor)
          ? quotient + BigInt.one
          : quotient;
    }
    if (resultMilli > _maxMilliValue) {
      throw ArgumentError.value(
        loadValue,
        'loadValue',
        'Normalized mass exceeds $maxWorkoutMassKg kg.',
      );
    }
    return resultMilli;
  }

  static BigInt _toRoundedMilli(double value, {required String fieldName}) {
    if (!value.isFinite || value < 0) {
      throw ArgumentError.value(
        value,
        fieldName,
        'Load value must be finite and non-negative.',
      );
    }
    final parsed = _parseNonNegativeDecimal(value);
    final BigInt milli;
    if (parsed.scale <= 3) {
      milli = parsed.mantissa * BigInt.from(10).pow(3 - parsed.scale);
    } else {
      final divisor = BigInt.from(10).pow(parsed.scale - 3);
      final quotient = parsed.mantissa ~/ divisor;
      final remainder = parsed.mantissa % divisor;
      milli = (remainder * _two >= divisor) ? quotient + BigInt.one : quotient;
    }
    if (milli > _maxMilliValue) {
      throw ArgumentError.value(
        value,
        fieldName,
        'Value exceeds $maxWorkoutLoadValue after 3-decimal rounding.',
      );
    }
    return milli;
  }

  static ({BigInt mantissa, int scale}) _parseNonNegativeDecimal(double value) {
    if (value == 0) return (mantissa: BigInt.zero, scale: 0);
    final raw = value.toString();
    final eIndex = raw.indexOf(RegExp(r'[eE]'));
    final mantissaPart = eIndex == -1 ? raw : raw.substring(0, eIndex);
    final exponent = eIndex == -1 ? 0 : int.parse(raw.substring(eIndex + 1));
    final dotIndex = mantissaPart.indexOf('.');
    final digits = dotIndex == -1
        ? mantissaPart
        : '${mantissaPart.substring(0, dotIndex)}${mantissaPart.substring(dotIndex + 1)}';
    final fractionalDigits = dotIndex == -1
        ? 0
        : mantissaPart.length - dotIndex - 1;
    var mantissa = BigInt.parse(digits);
    var scale = fractionalDigits - exponent;
    if (scale < 0) {
      mantissa *= BigInt.from(10).pow(-scale);
      scale = 0;
    }
    return (mantissa: mantissa, scale: scale);
  }
}
