import '../../../core/constants/safe_integer.dart';
import '../../progress/domain/goal_completion_analytics.dart';
import '../../steps/domain/daily_steps_values.dart' as steps;

/// Individual drink records are capped at 5 L; a manually chosen daily goal
/// is capped at 15 L. These are storage safety limits, not recommendations.
const int maxHydrationEntryMl = 5000;
const int maxHydrationGoalMl = 15000;
const int maxHydrationTotalMl = maxSafeJavaScriptInteger;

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
  if (totalMl < 0 ||
      totalMl > maxHydrationTotalMl ||
      amountMl < 0 ||
      amountMl > maxHydrationTotalMl ||
      totalMl > maxHydrationTotalMl - amountMl) {
    throw const HydrationValidationException('total_ml');
  }
  return totalMl + amountMl;
}

/// Deterministic progress for a recorded daily amount against an explicit goal.
/// The percentage keeps over-goal values; only the indicator value is clamped.
final class HydrationGoalProgress {
  HydrationGoalProgress.calculate({
    required this.consumedMl,
    required this.targetMl,
  }) {
    if (consumedMl < 0 ||
        consumedMl > maxHydrationTotalMl ||
        (targetMl != null && targetMl! <= 0)) {
      throw const HydrationValidationException('progress');
    }
  }

  final int consumedMl;
  final int? targetMl;

  double? get achievedPercent {
    final target = targetMl;
    if (target == null) return null;
    return consumedMl / target * 100;
  }

  double get visualProgress {
    final target = targetMl;
    if (target == null) return 0;
    return (consumedMl / target).clamp(0.0, 1.0).toDouble();
  }

  int? get remainingMl {
    final target = targetMl;
    if (target == null || consumedMl >= target) {
      return target == null ? null : 0;
    }
    return target - consumedMl;
  }

  int? get exceededMl {
    final target = targetMl;
    if (target == null || consumedMl <= target) {
      return target == null ? null : 0;
    }
    return consumedMl - target;
  }

  bool get isAchieved => DailyProgressGoalMetric.hydration.isMet(
    actual: consumedMl.toDouble(),
    target: targetMl?.toDouble(),
  );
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
