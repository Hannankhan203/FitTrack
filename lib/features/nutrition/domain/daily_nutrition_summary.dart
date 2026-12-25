import '../../progress/domain/goal_completion_analytics.dart';
import '../../steps/domain/daily_steps_values.dart';
import 'meal_entry.dart';

/// A date-scoped aggregate over persisted meal snapshots.
final class DailyNutritionSummary {
  DailyNutritionSummary({
    required DateTime date,
    required this.caloriesKcal,
    required this.proteinG,
    required this.carbohydratesG,
    required this.fatG,
    required this.entryCount,
    required Map<MealType, int> mealCounts,
    required Map<MealType, double> mealCalories,
  }) : date = stepsCalendarDate(date),
       mealCounts = Map.unmodifiable(mealCounts),
       mealCalories = Map.unmodifiable(mealCalories) {
    if ([
          caloriesKcal,
          proteinG,
          carbohydratesG,
          fatG,
        ].any((value) => !value.isFinite || value < 0) ||
        entryCount < 0) {
      throw ArgumentError('Summary values must be finite and non-negative.');
    }
  }

  factory DailyNutritionSummary.calculate(
    DateTime date,
    Iterable<MealEntry> entries,
  ) {
    final day = stepsCalendarDate(date);
    var calories = 0.0;
    var protein = 0.0;
    var carbs = 0.0;
    var fat = 0.0;
    var count = 0;
    final mealCounts = {for (final type in MealType.values) type: 0};
    final mealCalories = {for (final type in MealType.values) type: 0.0};
    final seenEntryIds = <String>{};
    for (final entry in entries) {
      if (entry.calendarDate.year != day.year ||
          entry.calendarDate.month != day.month ||
          entry.calendarDate.day != day.day ||
          !seenEntryIds.add(entry.id)) {
        continue;
      }
      calories += entry.nutrition.caloriesKcal!;
      protein += entry.nutrition.proteinG!;
      carbs += entry.nutrition.carbohydratesG!;
      fat += entry.nutrition.fatG!;
      count++;
      mealCounts[entry.mealType] = mealCounts[entry.mealType]! + 1;
      mealCalories[entry.mealType] =
          mealCalories[entry.mealType]! + entry.nutrition.caloriesKcal!;
    }
    return DailyNutritionSummary(
      date: day,
      caloriesKcal: calories,
      proteinG: protein,
      carbohydratesG: carbs,
      fatG: fat,
      entryCount: count,
      mealCounts: mealCounts,
      mealCalories: mealCalories,
    );
  }

  final DateTime date;
  final double caloriesKcal;
  final double proteinG;
  final double carbohydratesG;
  final double fatG;
  final int entryCount;
  final Map<MealType, int> mealCounts;
  final Map<MealType, double> mealCalories;
}

/// Progress math shared by calories and each macro display.
///
/// When [metric] is supplied, goal completion and upper-limit distinctions
/// delegate directly to [DailyProgressGoalMetric.evaluate] so Daily Nutrition,
/// Home, and Progress share identical semantics.
final class NutritionProgress {
  NutritionProgress({
    required this.consumed,
    required this.target,
    this.metric,
  }) {
    final configuredTarget = target;
    if (!consumed.isFinite ||
        consumed < 0 ||
        (configuredTarget != null &&
            (!configuredTarget.isFinite || configuredTarget <= 0))) {
      throw ArgumentError('Nutrition progress values are invalid.');
    }
  }

  final double consumed;
  final double? target;
  final DailyProgressGoalMetric? metric;

  DailyProgressGoalStatus? get status =>
      metric?.evaluate(actual: consumed, target: target);

  DailyProgressGoalStatus evaluateFor(DailyProgressGoalMetric goalMetric) =>
      goalMetric.evaluate(actual: consumed, target: target);

  double? get remaining {
    final configuredTarget = target;
    if (configuredTarget == null) return null;
    final diff = configuredTarget - consumed;
    if (diff.abs() <= kGoalComparisonEpsilon || diff <= 0) return 0.0;
    return diff;
  }

  double? get percentage {
    final configuredTarget = target;
    if (configuredTarget == null) return null;
    final ratio = consumed / configuredTarget;
    if (!ratio.isFinite || ratio > double.maxFinite / 100) {
      return double.maxFinite;
    }
    return ratio * 100;
  }

  double get visualProgress =>
      target == null ? 0 : (consumed / target!).clamp(0, 1).toDouble();

  /// True only when the target itself was achieved:
  /// - When [metric] is provided, delegates to
  ///   [DailyProgressGoalStatus.isAchieved] (`limitReached` for upper-limit
  ///   metrics; `met` for minimum metrics). Positive intake strictly below an
  ///   upper limit returns `false`.
  /// - When [metric] is omitted, checks exact target match within
  ///   [kGoalComparisonEpsilon].
  bool get isComplete {
    final configuredMetric = metric;
    if (configuredMetric != null) {
      return configuredMetric
          .evaluate(actual: consumed, target: target)
          .isAchieved;
    }
    final configuredTarget = target;
    return configuredTarget != null &&
        (consumed - configuredTarget).abs() <= kGoalComparisonEpsilon;
  }

  /// True for upper-limit metrics with positive intake at or below the limit.
  bool get isWithinLimit => status?.isWithinLimit ?? false;

  /// True for upper-limit metrics matching the limit within tolerance.
  bool get isLimitReached => status == DailyProgressGoalStatus.limitReached;

  bool get isOverTarget {
    final configuredTarget = target;
    return configuredTarget != null &&
        (consumed - configuredTarget) > kGoalComparisonEpsilon;
  }
}
