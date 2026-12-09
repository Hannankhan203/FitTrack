import '../../steps/domain/daily_steps_values.dart' as steps;

/// Individual drink records are capped at 5 L; a manually chosen daily goal
/// is capped at 15 L. These are storage safety limits, not recommendations.
const int maxHydrationEntryMl = 5000;
const int maxHydrationGoalMl = 15000;
const int maxHydrationTotalMl = 0x7fffffffffffffff;

final class HydrationValidationException implements Exception {
  const HydrationValidationException(this.field);
  final String field;
}

String hydrationUuid(String value, String field) {
  try {
    return steps.stepsUuid(value, field);
  } on steps.DailyStepsValidationException {
    throw HydrationValidationException(field);
  }
}

int validateHydrationAmount(int value, String field) {
  if (value < 1 || value > maxHydrationEntryMl) {
    throw HydrationValidationException(field);
  }
  return value;
}

int validateHydrationGoal(int value) {
  if (value < 1 || value > maxHydrationGoalMl) {
    throw const HydrationValidationException('target_ml');
  }
  return value;
}

/// Adds canonical ml totals without allowing signed integer overflow.
int addHydrationTotal(int totalMl, int amountMl) {
  if (totalMl < 0 || amountMl < 0 || totalMl > maxHydrationTotalMl - amountMl) {
    throw const HydrationValidationException('total_ml');
  }
  return totalMl + amountMl;
}

/// A UTC-midnight carrier for local calendar components, matching Daily Steps.
DateTime hydrationCalendarDate(DateTime value) =>
    _stepsDate(() => steps.stepsCalendarDate(value), 'consumed_date');

/// Validates a user-entered local calendar date using Daily Steps' rule that
/// hydration can be recorded today or in the past, never in the future.
DateTime validateHydrationEntryDate(DateTime value) =>
    _stepsDate(() => steps.validateStepsEntryDate(value), 'consumed_date');

DateTime _stepsDate(DateTime Function() operation, String field) {
  try {
    return operation();
  } on steps.DailyStepsValidationException {
    throw HydrationValidationException(field);
  }
}

String formatHydrationDate(DateTime value) => steps.formatStepsDate(value);

DateTime parseHydrationDate(Object? value) {
  try {
    return steps.parseStepsDate(value);
  } on steps.DailyStepsValidationException {
    throw const HydrationValidationException('consumed_date');
  }
}

String hydrationRequiredString(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value is! String || value.trim().isEmpty) {
    throw HydrationValidationException(field);
  }
  return value;
}

int hydrationRequiredInt(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value is! int) throw HydrationValidationException(field);
  return value;
}

DateTime hydrationRequiredTimestamp(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value is! String) throw HydrationValidationException(field);
  try {
    return DateTime.parse(value).toUtc();
  } on FormatException {
    throw HydrationValidationException(field);
  }
}
