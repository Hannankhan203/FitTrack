const int maxStepCount = 2147483647;
const int maxDailyStepGoal = 100000;

final RegExp _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);
final RegExp _dateOnly = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

final class DailyStepsValidationException implements Exception {
  const DailyStepsValidationException(this.field);
  final String field;
}

String stepsUuid(String value, String field) {
  if (!_uuid.hasMatch(value)) throw DailyStepsValidationException(field);
  return value;
}

int stepsNonNegativeCount(int value, String field) {
  if (value < 0 || value > maxStepCount) {
    throw DailyStepsValidationException(field);
  }
  return value;
}

int validateStepGoal(int value) {
  if (value < 1 || value > maxDailyStepGoal) {
    throw const DailyStepsValidationException('daily_target');
  }
  return value;
}

/// Copies the input's displayed calendar components and does not shift zones.
DateTime stepsCalendarDate(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

DateTime validateStepsEntryDate(DateTime value) {
  final date = stepsCalendarDate(value);
  final now = DateTime.now();
  final today = DateTime.utc(now.year, now.month, now.day);
  if (date.isAfter(today)) {
    throw const DailyStepsValidationException('record_date');
  }
  return date;
}

String formatStepsDate(DateTime value) {
  final date = stepsCalendarDate(value);
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

DateTime parseStepsDate(Object? value) {
  if (value is! String) {
    throw const DailyStepsValidationException('record_date');
  }
  final match = _dateOnly.firstMatch(value);
  if (match == null) {
    throw const DailyStepsValidationException('record_date');
  }
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final date = DateTime.utc(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    throw const DailyStepsValidationException('record_date');
  }
  return date;
}

String stepsRequiredString(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value is! String || value.trim().isEmpty) {
    throw DailyStepsValidationException(field);
  }
  return value;
}

int stepsRequiredInt(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value is! int) throw DailyStepsValidationException(field);
  return value;
}

DateTime stepsRequiredTimestamp(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value is! String) throw DailyStepsValidationException(field);
  try {
    return DateTime.parse(value).toUtc();
  } on FormatException {
    throw DailyStepsValidationException(field);
  }
}
