const int maxStepCount = 2147483647;
const int maxDailyStepGoal = 100000;

final RegExp _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);
final RegExp _dateOnly = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// Earliest supported PostgreSQL `date` in the app's YYYY-MM-DD contract.
DateTime get earliestStepsCalendarDate => _utcCalendarDate(1, 1, 1);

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
/// Dart's DateTime constructors remap years 0–99 into 1900–1999, so construct
/// early calendar years from a year-100 anchor instead.
DateTime stepsCalendarDate(DateTime value) =>
    _utcCalendarDate(value.year, value.month, value.day);

/// Copies the input's displayed calendar components into a local [DateTime]
/// (for example, for Flutter's `showDatePicker` without UTC/local drift).
/// Requires years >= 100 because Dart remaps years 0–99 in local constructors.
DateTime localCalendarDate(DateTime value) {
  final normalized = stepsCalendarDate(value);
  if (normalized.year < 100) {
    throw const DailyStepsValidationException('record_date');
  }
  return DateTime(normalized.year, normalized.month, normalized.day);
}

DateTime _utcCalendarDate(int year, int month, int day) {
  if (year < 1 || year > 9999 || month < 1 || month > 12 || day < 1) {
    throw const DailyStepsValidationException('record_date');
  }
  if (year >= 100) {
    final date = DateTime.utc(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      throw const DailyStepsValidationException('record_date');
    }
    return date;
  }

  const daysBeforeMonth = [
    0,
    31,
    59,
    90,
    120,
    151,
    181,
    212,
    243,
    273,
    304,
    334,
  ];
  final leapYear = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
  final dayOfYear =
      daysBeforeMonth[month - 1] + day - 1 + (leapYear && month > 2 ? 1 : 0);
  final monthLength = switch (month) {
    2 => leapYear ? 29 : 28,
    4 || 6 || 9 || 11 => 30,
    _ => 31,
  };
  if (day > monthLength) {
    throw const DailyStepsValidationException('record_date');
  }
  final daysToYear100 = _daysBeforeYear(100) - _daysBeforeYear(year);
  return DateTime.utc(100).subtract(Duration(days: daysToYear100 - dayOfYear));
}

int _daysBeforeYear(int year) {
  final priorYear = year - 1;
  return priorYear * 365 + priorYear ~/ 4 - priorYear ~/ 100 + priorYear ~/ 400;
}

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
  return _utcCalendarDate(year, month, day);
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
