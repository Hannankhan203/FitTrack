import '../../progress/domain/goal_completion_analytics.dart';
import '../../steps/domain/daily_steps_values.dart';
import 'daily_nutrition_summary.dart';
import 'meal_entry.dart';
import 'nutrition_goals.dart';

enum NutritionMetric {
  calories(DailyProgressGoalMetric.calories),
  protein(DailyProgressGoalMetric.protein),
  carbohydrates(DailyProgressGoalMetric.carbohydrates),
  fat(DailyProgressGoalMetric.fat);

  const NutritionMetric(this.goalMetric);

  final DailyProgressGoalMetric goalMetric;
}

/// Target comparison uses the user's currently configured targets and shares
/// daily evaluation semantics with [DailyProgressGoalMetric.evaluate].
/// Completion counts partition recorded days:
/// - [achievedDays] counts days where the target was met or exceeded
///   ([DailyProgressGoalStatus.met]).
/// - [underTargetDays] counts days strictly below target
///   ([DailyProgressGoalStatus.notMet]), including zero intake.
/// - [withinLimitDays] is retained at `0` for backward compatibility (`null`
///   when partial or empty).
/// - [overTargetDays] independently counts days strictly above target
///   (`actual - target > kGoalComparisonEpsilon`) as a subset of
///   [achievedDays], preserving over-target visibility.
/// All counts are null when the source is partial or empty.
final class NutritionTargetSummary {
  const NutritionTargetSummary({
    required this.target,
    required this.averageIntake,
    required this.averagePercent,
    required this.achievedDays,
    this.withinLimitDays,
    required this.underTargetDays,
    required this.overTargetDays,
  });

  final double target;
  final double? averageIntake;
  final double? averagePercent;
  final int? achievedDays;

  /// Retained for backward compatibility; `0` when evaluated under unified
  /// minimum-target semantics and `null` when partial or empty.
  final int? withinLimitDays;
  final int? underTargetDays;
  final int? overTargetDays;

  int? get totalComparedDays =>
      (achievedDays == null ||
          underTargetDays == null ||
          overTargetDays == null)
      ? null
      : achievedDays! + (withinLimitDays ?? 0) + underTargetDays!;
}

/// Range aggregate over immutable saved meal-entry nutrient snapshots.
final class NutritionRangeAnalytics {
  NutritionRangeAnalytics._({
    required this.days,
    required this.totalCaloriesKcal,
    required this.totalProteinG,
    required this.totalCarbohydratesG,
    required this.totalFatG,
    required this.averageCaloriesKcal,
    required this.averageProteinG,
    required this.averageCarbohydratesG,
    required this.averageFatG,
    required this.entryCount,
    required this.mealCounts,
    required this.mealCalories,
    required this.goals,
    required this.isPartial,
  });

  factory NutritionRangeAnalytics.calculate({
    required Iterable<MealEntry> entries,
    required DateTime from,
    required DateTime through,
    required NutritionGoals? currentGoals,
    bool isPartial = false,
    DateTime? now,
  }) {
    final start = stepsCalendarDate(from);
    final requestedEnd = stepsCalendarDate(through);
    if (start.isAfter(requestedEnd)) {
      throw ArgumentError('Nutrition analytics date range is invalid.');
    }
    final localNow = now ?? DateTime.now();
    final today = stepsCalendarDate(localNow);
    final end = requestedEnd.isAfter(today) ? today : requestedEnd;
    final unique = <String, MealEntry>{};
    for (final entry in entries) {
      final date = entry.calendarDate;
      if (date.isBefore(start) || date.isAfter(end)) continue;
      unique.putIfAbsent(entry.id, () => entry);
    }

    final byDate = <DateTime, List<MealEntry>>{};
    for (final entry in unique.values) {
      byDate.putIfAbsent(entry.calendarDate, () => []).add(entry);
    }
    final orderedDates = byDate.keys.toList()..sort();
    final days = List<DailyNutritionSummary>.unmodifiable([
      for (final date in orderedDates)
        DailyNutritionSummary.calculate(date, byDate[date]!),
    ]);
    final totalCalories = days.fold<double>(
      0,
      (sum, day) => sum + day.caloriesKcal,
    );
    final totalProtein = days.fold<double>(0, (sum, day) => sum + day.proteinG);
    final totalCarbohydrates = days.fold<double>(
      0,
      (sum, day) => sum + day.carbohydratesG,
    );
    final totalFat = days.fold<double>(0, (sum, day) => sum + day.fatG);
    final count = days.length;
    final counts = {for (final type in MealType.values) type: 0};
    final caloriesByMeal = {for (final type in MealType.values) type: 0.0};
    for (final day in days) {
      for (final type in MealType.values) {
        counts[type] = counts[type]! + day.mealCounts[type]!;
        caloriesByMeal[type] = caloriesByMeal[type]! + day.mealCalories[type]!;
      }
    }
    final targets = <NutritionMetric, NutritionTargetSummary>{};
    if (currentGoals != null) {
      for (final (metric, target, valueForDay, average)
          in <
            (
              NutritionMetric,
              double?,
              double Function(DailyNutritionSummary),
              double?,
            )
          >[
            (
              NutritionMetric.calories,
              currentGoals.dailyCaloriesKcal,
              (day) => day.caloriesKcal,
              count == 0 ? null : totalCalories / count,
            ),
            (
              NutritionMetric.protein,
              currentGoals.dailyProteinG,
              (day) => day.proteinG,
              count == 0 ? null : totalProtein / count,
            ),
            (
              NutritionMetric.carbohydrates,
              currentGoals.dailyCarbohydratesG,
              (day) => day.carbohydratesG,
              count == 0 ? null : totalCarbohydrates / count,
            ),
            (
              NutritionMetric.fat,
              currentGoals.dailyFatG,
              (day) => day.fatG,
              count == 0 ? null : totalFat / count,
            ),
          ]) {
        if (target == null || !target.isFinite || target <= 0) continue;
        int? achieved;
        int? withinLimit;
        int? under;
        int? over;
        if (!isPartial && count > 0) {
          var achievedCount = 0;
          var withinLimitCount = 0;
          var underCount = 0;
          var overCount = 0;
          final goalMetric = metric.goalMetric;
          for (final day in days) {
            final value = valueForDay(day);
            switch (goalMetric.evaluate(actual: value, target: target)) {
              case DailyProgressGoalStatus.met:
              case DailyProgressGoalStatus.limitReached:
                achievedCount++;
              case DailyProgressGoalStatus.withinLimit:
                withinLimitCount++;
              case DailyProgressGoalStatus.exceeded:
              case DailyProgressGoalStatus.notAchieved:
              case DailyProgressGoalStatus.notMet:
                underCount++;
              case DailyProgressGoalStatus.unavailable:
                break;
            }
            if ((value - target) > kGoalComparisonEpsilon) {
              overCount++;
            }
          }
          achieved = achievedCount;
          withinLimit = withinLimitCount;
          under = underCount;
          over = overCount;
        }
        targets[metric] = NutritionTargetSummary(
          target: target,
          averageIntake: average,
          averagePercent: average == null ? null : average / target * 100,
          achievedDays: achieved,
          withinLimitDays: withinLimit,
          underTargetDays: under,
          overTargetDays: over,
        );
      }
    }
    return NutritionRangeAnalytics._(
      days: days,
      totalCaloriesKcal: totalCalories,
      totalProteinG: totalProtein,
      totalCarbohydratesG: totalCarbohydrates,
      totalFatG: totalFat,
      averageCaloriesKcal: count == 0 ? null : totalCalories / count,
      averageProteinG: count == 0 ? null : totalProtein / count,
      averageCarbohydratesG: count == 0 ? null : totalCarbohydrates / count,
      averageFatG: count == 0 ? null : totalFat / count,
      entryCount: days.fold(0, (sum, day) => sum + day.entryCount),
      mealCounts: Map.unmodifiable(counts),
      mealCalories: Map.unmodifiable(caloriesByMeal),
      goals: Map.unmodifiable(targets),
      isPartial: isPartial,
    );
  }

  final List<DailyNutritionSummary> days;
  final double totalCaloriesKcal;
  final double totalProteinG;
  final double totalCarbohydratesG;
  final double totalFatG;
  final double? averageCaloriesKcal;
  final double? averageProteinG;
  final double? averageCarbohydratesG;
  final double? averageFatG;
  final int entryCount;
  final Map<MealType, int> mealCounts;
  final Map<MealType, double> mealCalories;
  final Map<NutritionMetric, NutritionTargetSummary> goals;
  final bool isPartial;

  int get recordedDays => days.length;
}
