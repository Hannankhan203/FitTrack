import '../../profile/domain/profile_unit_conversion.dart';
import '../../profile/domain/profile_values.dart';
import '../domain/weight_values.dart';

/// Returns the short unit suffix for the given weight unit (`kg` or `lb`).
String weightUnitSuffix(WeightUnit unit) =>
    unit == WeightUnit.lb ? 'lb' : 'kg';

/// Returns the readable unit name for accessibility and helper copy.
String weightUnitName(WeightUnit unit) =>
    unit == WeightUnit.lb ? 'pounds' : 'kilograms';

/// Returns true when [value] has no more than [weightDecimalPlaces] decimal places.
bool hasAtMostTwoWeightDecimals(double value) {
  final scaled = value * 100;
  return (scaled - scaled.round()).abs() <= 0.000001;
}

/// Converts a canonical kilogram value into [unit] for display.
///
/// Uses [poundsFromKilograms] for positive values and [kilogramsPerPound]
/// directly for zero or signed deltas so deltas never throw [FormatException].
double weightValueInUnit(double weightKg, WeightUnit unit) {
  if (unit == WeightUnit.kg || !weightKg.isFinite) return weightKg;
  if (weightKg > 0) return poundsFromKilograms(weightKg);
  return weightKg / kilogramsPerPound;
}

/// Converts a user-entered weight in [unit] back into canonical kilograms,
/// rounded to [weightDecimalPlaces] decimal places for storage validation.
///
/// Throws [FormatException] when [value] is non-finite or not above zero.
double weightKgFromInput(double value, WeightUnit unit) {
  if (!value.isFinite || value <= 0) {
    throw const FormatException('Weight must be above zero.');
  }
  final rawKg = unit == WeightUnit.lb ? kilogramsFromPounds(value) : value;
  return (rawKg * 100).round() / 100;
}

/// Minimum supported display value for [unit], derived from [minWeightKg].
double minWeightForUnit(WeightUnit unit) => unit == WeightUnit.lb
    ? (poundsFromKilograms(minWeightKg) * 100).round() / 100
    : minWeightKg;

/// Maximum supported display value for [unit], derived from [maxWeightKg].
double maxWeightForUnit(WeightUnit unit) => unit == WeightUnit.lb
    ? (poundsFromKilograms(maxWeightKg) * 100).round() / 100
    : maxWeightKg;

/// Formats a weight in kilograms for editable numeric inputs without
/// unnecessary trailing zeros or grouping commas.
String formatWeightInput(double value) {
  final normalized = value.abs() < 0.000001 ? 0.0 : value;
  final fixed = normalized.toStringAsFixed(2);
  if (fixed == '-0.00' || fixed == '0.00') return '0';
  if (fixed.endsWith('.00')) return fixed.substring(0, fixed.length - 3);
  if (fixed.endsWith('0')) return fixed.substring(0, fixed.length - 1);
  return fixed;
}

/// Formats a canonical kilogram weight for editable numeric inputs in [unit].
String formatWeightInputInUnit(double weightKg, WeightUnit unit) =>
    formatWeightInput(weightValueInUnit(weightKg, unit));

/// Formats a weight value for display, dropping unnecessary trailing zeros while
/// keeping meaningful precision up to two decimal places.
String formatWeightValue(double value) {
  final raw = formatWeightInput(value);
  final negative = raw.startsWith('-');
  final unsigned = negative ? raw.substring(1) : raw;
  final parts = unsigned.split('.');
  final groupedInteger = parts[0].replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (match) => '${match[1]},',
  );
  final result = parts.length == 2
      ? '$groupedInteger.${parts[1]}'
      : groupedInteger;
  return negative ? '-$result' : result;
}

/// Formats a weight value with the kilograms unit.
String formatWeightKg(double value) => '${formatWeightValue(value)} kg';

/// Formats a canonical kilogram weight in the selected [unit].
String formatWeight(double weightKg, {WeightUnit unit = WeightUnit.kg}) =>
    '${formatWeightValue(weightValueInUnit(weightKg, unit))} ${weightUnitSuffix(unit)}';

/// Formats a signed weight delta with the kilograms unit, omitting `+` for zero.
String formatSignedWeightDeltaKg(double value) {
  final formatted = formatWeightValue(value);
  if (formatted == '0') return '0 kg';
  return value > 0 ? '+$formatted kg' : '$formatted kg';
}

/// Formats a signed canonical kilogram delta in [unit], omitting `+` for zero.
String formatSignedWeightDelta(
  double deltaKg, {
  WeightUnit unit = WeightUnit.kg,
}) {
  final converted = weightValueInUnit(deltaKg, unit);
  final formatted = formatWeightValue(converted);
  final suffix = weightUnitSuffix(unit);
  if (formatted == '0') return '0 $suffix';
  return converted > 0 ? '+$formatted $suffix' : '$formatted $suffix';
}
