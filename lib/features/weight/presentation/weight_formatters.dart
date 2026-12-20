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

/// Formats a signed weight delta with the kilograms unit, omitting `+` for zero.
String formatSignedWeightDeltaKg(double value) {
  final formatted = formatWeightValue(value);
  if (formatted == '0') return '0 kg';
  return value > 0 ? '+$formatted kg' : '$formatted kg';
}
