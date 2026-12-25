import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/domain/daily_nutrition_summary.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  test('summary counts each dated snapshot once with decimal precision and groups meals', () {
    final today = _today();
    final repeated = _entry(
      id: '123e4567-e89b-42d3-a456-426614174010',
      date: today,
      type: MealType.breakfast,
      calories: 100.25,
      protein: 5.75,
    );
    final entries = [
      repeated,
      repeated,
      _entry(
        id: '123e4567-e89b-42d3-a456-426614174011',
        date: today,
        type: MealType.breakfast,
        calories: 100.25,
        protein: 5.75,
      ),
      _entry(
        id: '123e4567-e89b-42d3-a456-426614174012',
        date: today,
        type: MealType.dinner,
        calories: 350.5,
        protein: 20.25,
      ),
      _entry(
        id: '123e4567-e89b-42d3-a456-426614174013',
        date: today.subtract(const Duration(days: 1)),
        type: MealType.snacks,
        calories: 999,
        protein: 90,
      ),
    ];
    final summary = DailyNutritionSummary.calculate(today, entries);
    expect(summary.caloriesKcal, 551);
    expect(summary.proteinG, 31.75);
    expect(summary.entryCount, 3);
    expect(summary.mealCounts[MealType.breakfast], 2);
    expect(summary.mealCalories[MealType.breakfast], 200.5);
    expect(summary.mealCounts[MealType.lunch], 0);
  });

  test('empty summary is zero and optional micros are not substituted', () {
    final summary = DailyNutritionSummary.calculate(_today(), const []);
    expect(summary.caloriesKcal, 0);
    expect(summary.entryCount, 0);
    expect(summary.mealCalories.values.every((value) => value == 0), isTrue);
  });

  test('goals allow independent nullable targets and round-trip', () {
    final draft = NutritionGoalsDraft(dailyProteinG: 120.25);
    expect(draft.dailyProteinG, 120.25);
    expect(draft.dailyCaloriesKcal, isNull);
    final now = DateTime.now().toUtc();
    final goals = NutritionGoals(
      userId: _owner,
      dailyCaloriesKcal: 2100,
      dailyProteinG: 120.25,
      dailyCarbohydratesG: null,
      dailyFatG: null,
      createdAt: now,
      updatedAt: now,
    );
    expect(NutritionGoals.fromJson(goals.toJson()).dailyProteinG, 120.25);
  });

  test(
    'goals reject no targets, non-finite values, zero, negatives, and bounds',
    () {
      expect(() => NutritionGoalsDraft(), throwsArgumentError);
      expect(
        () => NutritionGoalsDraft(dailyProteinG: double.nan),
        throwsArgumentError,
      );
      expect(
        () => NutritionGoalsDraft(dailyFatG: double.infinity),
        throwsArgumentError,
      );
      expect(
        () => NutritionGoalsDraft(dailyCaloriesKcal: 0),
        throwsArgumentError,
      );
      expect(() => NutritionGoalsDraft(dailyProteinG: -1), throwsArgumentError);
      expect(
        () => NutritionGoalsDraft(dailyCaloriesKcal: 100001),
        throwsArgumentError,
      );
      expect(
        () => NutritionGoalsDraft(dailyFatG: 10000.01),
        throwsArgumentError,
      );
    },
  );

  test(
    'progress handles missing, complete, over-target, and bounded visuals',
    () {
      final unset = NutritionProgress(consumed: 25, target: null);
      expect(unset.percentage, isNull);
      expect(unset.remaining, isNull);
      final equal = NutritionProgress(consumed: 100, target: 100);
      expect(equal.remaining, 0);
      expect(equal.percentage, 100);
      expect(equal.isComplete, isTrue);
      final over = NutritionProgress(consumed: 250, target: 100);
      expect(over.remaining, 0);
      expect(over.percentage, 250);
      expect(over.visualProgress, 1);
      expect(NutritionProgress(consumed: 0, target: 100).visualProgress, 0);
      expect(
        () => NutritionProgress(consumed: double.infinity, target: 5),
        throwsArgumentError,
      );
    },
  );

  test(
    'progress delegates upper-limit and minimum semantics to DailyProgressGoalMetric',
    () {
      // Calories (target 1,900 kcal): 0, 611, 1500, 1900, 2100.
      final zero = NutritionProgress(
        consumed: 0,
        target: 1900,
        metric: DailyProgressGoalMetric.calories,
      );
      expect(zero.status, DailyProgressGoalStatus.notAchieved);
      expect(zero.isComplete, isFalse);
      expect(zero.isWithinLimit, isFalse);
      expect(zero.isOverTarget, isFalse);
      expect(zero.remaining, 1900);

      for (final actual in const [611.0, 1500.0]) {
        final within = NutritionProgress(
          consumed: actual,
          target: 1900,
          metric: DailyProgressGoalMetric.calories,
        );
        expect(within.status, DailyProgressGoalStatus.withinLimit);
        expect(within.isComplete, isFalse);
        expect(within.isWithinLimit, isTrue);
        expect(within.isOverTarget, isFalse);
        expect(within.remaining, 1900 - actual);
      }

      final reached = NutritionProgress(
        consumed: 1900,
        target: 1900,
        metric: DailyProgressGoalMetric.calories,
      );
      expect(reached.status, DailyProgressGoalStatus.limitReached);
      expect(reached.isComplete, isTrue);
      expect(reached.isWithinLimit, isTrue);
      expect(reached.isLimitReached, isTrue);
      expect(reached.isOverTarget, isFalse);
      expect(reached.remaining, 0);

      final exceeded = NutritionProgress(
        consumed: 2100,
        target: 1900,
        metric: DailyProgressGoalMetric.calories,
      );
      expect(exceeded.status, DailyProgressGoalStatus.exceeded);
      expect(exceeded.isComplete, isFalse);
      expect(exceeded.isWithinLimit, isFalse);
      expect(exceeded.isOverTarget, isTrue);
      expect(exceeded.remaining, 0);

      // Protein (target 160 g): 0, 7.1, 159, 160, 180.
      for (final actual in const [0.0, 7.1, 159.0]) {
        final below = NutritionProgress(
          consumed: actual,
          target: 160,
          metric: DailyProgressGoalMetric.protein,
        );
        expect(below.status, DailyProgressGoalStatus.notMet);
        expect(below.isComplete, isFalse);
        expect(below.remaining, closeTo(160 - actual, 1e-9));
      }
      for (final actual in const [160.0, 180.0]) {
        final met = NutritionProgress(
          consumed: actual,
          target: 160,
          metric: DailyProgressGoalMetric.protein,
        );
        expect(met.status, DailyProgressGoalStatus.met);
        expect(met.isComplete, isTrue);
        expect(met.remaining, 0);
      }

      // Carbohydrates and fat share upper-limit semantics with calories.
      for (final metric in const [
        DailyProgressGoalMetric.carbohydrates,
        DailyProgressGoalMetric.fat,
      ]) {
        expect(
          NutritionProgress(consumed: 0, target: 100, metric: metric).status,
          DailyProgressGoalStatus.notAchieved,
        );
        expect(
          NutritionProgress(consumed: 50, target: 100, metric: metric).status,
          DailyProgressGoalStatus.withinLimit,
        );
        expect(
          NutritionProgress(consumed: 100, target: 100, metric: metric).status,
          DailyProgressGoalStatus.limitReached,
        );
        expect(
          NutritionProgress(consumed: 120, target: 100, metric: metric).status,
          DailyProgressGoalStatus.exceeded,
        );
      }

      // Floating-point sum drift matches target cleanly.
      final fp = NutritionProgress(
        consumed: 0.1 + 0.2,
        target: 0.3,
        metric: DailyProgressGoalMetric.calories,
      );
      expect(fp.status, DailyProgressGoalStatus.limitReached);
      expect(fp.isComplete, isTrue);
      expect(fp.isOverTarget, isFalse);
      expect(fp.remaining, 0);
    },
  );
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

MealEntry _entry({
  required String id,
  required DateTime date,
  required MealType type,
  required double calories,
  required double protein,
}) {
  final now = DateTime.now().toUtc();
  return MealEntry(
    id: id,
    ownerUserId: _owner,
    foodId: 'naan-plain',
    foodName: 'Saved Naan name',
    mealType: type,
    calendarDate: date,
    quantityGrams: 75,
    nutrition: FoodNutrition(
      caloriesKcal: calories,
      proteinG: protein,
      carbohydratesG: 10.125,
      fatG: 3.875,
    ),
    createdAt: now,
    updatedAt: now,
  );
}
