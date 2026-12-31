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

  Map<String, Object?> toJson() => {
    'date': formatStepsDate(date),
    'calories_kcal': caloriesKcal,
    'protein_g': proteinG,
    'carbohydrates_g': carbohydratesG,
    'fat_g': fatG,
    'entry_count': entryCount,
    'meal_counts': {
      for (final type in MealType.values) type.id: mealCounts[type] ?? 0,
    },
    'meal_calories': {
      for (final type in MealType.values) type.id: mealCalories[type] ?? 0.0,
    },
  };

  factory DailyNutritionSummary.fromJson(Map<String, dynamic> json) {
    final rawDate = json['date'];
    if (rawDate is! String) {
      throw const FormatException('Invalid nutrition summary date.');
    }
    final date = parseStepsDate(rawDate);

    double reqDouble(String key) {
      final value = json[key];
      if (value is! num) throw FormatException('Invalid $key.');
      final result = value.toDouble();
      if (!result.isFinite || result < 0) {
        throw FormatException('Invalid $key.');
      }
      return result;
    }

    int reqInt(String key) {
      final value = json[key];
      if (value is! int || value < 0) {
        throw FormatException('Invalid $key.');
      }
      return value;
    }

    final rawCounts = json['meal_counts'];
    final rawCalories = json['meal_calories'];
    if (rawCounts is! Map || rawCalories is! Map) {
      throw const FormatException('Invalid meal breakdown.');
    }
    final mealCounts = <MealType, int>{};
    final mealCalories = <MealType, double>{};
    var countSum = 0;
    for (final type in MealType.values) {
      final countVal = rawCounts[type.id];
      final calVal = rawCalories[type.id];
      if (countVal is! int || countVal < 0) {
        throw const FormatException('Invalid meal count.');
      }
      if (calVal is! num || !calVal.toDouble().isFinite || calVal < 0) {
        throw const FormatException('Invalid meal calories.');
      }
      mealCounts[type] = countVal;
      mealCalories[type] = calVal.toDouble();
      countSum += countVal;
    }
    final entryCount = reqInt('entry_count');
    if (countSum != entryCount) {
      throw const FormatException('Meal count total mismatch.');
    }
    return DailyNutritionSummary(
      date: date,
      caloriesKcal: reqDouble('calories_kcal'),
      proteinG: reqDouble('protein_g'),
      carbohydratesG: reqDouble('carbohydrates_g'),
      fatG: reqDouble('fat_g'),
      entryCount: entryCount,
      mealCounts: mealCounts,
      mealCalories: mealCalories,
    );
  }
}

/// Progress math shared by calories and each macro display.
///
/// When [metric] is supplied, goal completion delegates directly to
/// [DailyProgressGoalMetric.evaluate] so Daily Nutrition, Home, and Progress
/// share identical minimum-target (`consumed >= target`) semantics.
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
    if (consumed == 0) return configuredTarget;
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

  /// True when intake reaches or exceeds the configured target:
  /// - When [metric] is provided, delegates to
  ///   [DailyProgressGoalStatus.isAchieved] (`met` when `consumed >= target`).
  /// - When [metric] is omitted, checks `consumed >= target` within
  ///   [kGoalComparisonEpsilon] while keeping zero intake (`consumed == 0`)
  ///   not complete.
  bool get isComplete {
    final configuredMetric = metric;
    if (configuredMetric != null) {
      return configuredMetric
          .evaluate(actual: consumed, target: target)
          .isAchieved;
    }
    final configuredTarget = target;
    if (configuredTarget == null || consumed == 0) return false;
    return (consumed - configuredTarget) >= -kGoalComparisonEpsilon;
  }

  /// Retained for backward compatibility with legacy upper-limit checks; always
  /// false under unified minimum-target evaluation. Prefer [status] or
  /// [isComplete].
  bool get isWithinLimit => status?.isWithinLimit ?? false;

  /// Retained for backward compatibility with legacy upper-limit checks; always
  /// false under unified minimum-target evaluation. Prefer [status],
  /// [isComplete], or [isOverTarget].
  bool get isLimitReached => status == DailyProgressGoalStatus.limitReached;

  bool get isOverTarget {
    final configuredTarget = target;
    return configuredTarget != null &&
        (consumed - configuredTarget) > kGoalComparisonEpsilon;
  }
}
