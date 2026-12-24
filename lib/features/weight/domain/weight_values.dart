import '../../steps/domain/daily_steps_values.dart' as steps;

/// Canonical weight storage is kilograms to two decimal places.
const double minWeightKg = 0.01;
const double maxWeightKg = 1000.00;
const int weightDecimalPlaces = 2;

final class WeightValidationException implements Exception {
  const WeightValidationException(this.field);
  final String field;
}

String weightUuid(String value, String field) {
  try {
    return steps.stepsUuid(value, field);
  } on steps.DailyStepsValidationException {
    throw WeightValidationException(field);
  }
}

double validateWeightKg(double value, String field) {
  if (!value.isFinite || value < minWeightKg || value > maxWeightKg) {
    throw WeightValidationException(field);
  }
  final scaled = value * 100;
  if ((scaled - scaled.round()).abs() > 0.000001) {
    throw WeightValidationException(field);
  }
  return scaled.round() / 100;
}

DateTime weightCalendarDate(DateTime value) {
  try {
    return steps.stepsCalendarDate(value);
  } on steps.DailyStepsValidationException {
    throw const WeightValidationException('measured_on');
  }
}

DateTime validateWeightMeasurementDate(DateTime value) {
  try {
    return steps.validateStepsEntryDate(value);
  } on steps.DailyStepsValidationException {
    throw const WeightValidationException('measured_on');
  }
}

DateTime validateWeightGoalDate(DateTime value) {
  final date = weightCalendarDate(value);
  final now = DateTime.now();
  final today = DateTime.utc(now.year, now.month, now.day);
  if (date.isAfter(today)) {
    throw const WeightValidationException('goal_created_on');
  }
  return date;
}

String formatWeightDate(DateTime value) => steps.formatStepsDate(value);

DateTime parseWeightDate(Object? value) {
  try {
    return steps.parseStepsDate(value);
  } on steps.DailyStepsValidationException {
    throw const WeightValidationException('measured_on');
  }
}

String weightRequiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw WeightValidationException(key);
  }
  return value;
}

double weightRequiredNumber(Map<String, dynamic> json, String key) {
  final value = json[key];
  final parsed = switch (value) {
    num n => n.toDouble(),
    String s => double.tryParse(s),
    _ => null,
  };
  if (parsed == null) throw WeightValidationException(key);
  return validateWeightKg(parsed, key);
}

double? weightOptionalNumber(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  final parsed = switch (value) {
    num n => n.toDouble(),
    String s => double.tryParse(s),
    _ => null,
  };
  if (parsed == null) throw WeightValidationException(key);
  return validateWeightKg(parsed, key);
}

DateTime weightRequiredTimestamp(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) throw WeightValidationException(key);
  final parsed = DateTime.tryParse(value);
  if (parsed == null) throw WeightValidationException(key);
  return parsed.toUtc();
}

void validateWeightTimestamps(DateTime createdAt, DateTime updatedAt) {
  if (updatedAt.isBefore(createdAt)) {
    throw const WeightValidationException('timestamps');
  }
}
