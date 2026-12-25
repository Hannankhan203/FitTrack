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

  test('progress handles missing, zero, complete, over-target, and bounded visuals', () {
    final unset = NutritionProgress(consumed: 25, target: null);
    expect(unset.percentage, isNull);
    expect(unset.remaining, isNull);
    expect(unset.isComplete, isFalse);
    expect(unset.isOverTarget, isFalse);
    final zero = NutritionProgress(consumed: 0, target: 100);
    expect(zero.isComplete, isFalse);
    expect(zero.remaining, 100);
    expect(zero.visualProgress, 0);
    final below = NutritionProgress(consumed: 99.99, target: 100);
    expect(below.isComplete, isFalse);
    expect(below.isOverTarget, isFalse);
    final equal = NutritionProgress(consumed: 100, target: 100);
    expect(equal.remaining, 0);
    expect(equal.percentage, 100);
    expect(equal.isComplete, isTrue);
    expect(equal.isOverTarget, isFalse);
    final over = NutritionProgress(consumed: 250, target: 100);
    expect(over.remaining, 0);
    expect(over.percentage, 250);
    expect(over.visualProgress, 1);
    expect(over.isComplete, isTrue);
    expect(over.isOverTarget, isTrue);
    expect(
      () => NutritionProgress(consumed: double.infinity, target: 5),
      throwsArgumentError,
    );
  });

  test('progress delegates unified actual >= target semantics across all five nutrition metrics', () {
    const nutritionMetrics = [
      DailyProgressGoalMetric.calories,
      DailyProgressGoalMetric.protein,
      DailyProgressGoalMetric.carbohydrates,
      DailyProgressGoalMetric.fat,
      DailyProgressGoalMetric.hydration,
    ];
    const cases = [
      (
        actual: 0.0,
        status: DailyProgressGoalStatus.notMet,
        complete: false,
        over: false,
        remaining: 100.0,
      ),
      (
        actual: 50.0,
        status: DailyProgressGoalStatus.notMet,
        complete: false,
        over: false,
        remaining: 50.0,
      ),
      (
        actual: 99.99,
        status: DailyProgressGoalStatus.notMet,
        complete: false,
        over: false,
        remaining: 0.01,
      ),
      (
        actual: 100.0,
        status: DailyProgressGoalStatus.met,
        complete: true,
        over: false,
        remaining: 0.0,
      ),
      (
        actual: 100.01,
        status: DailyProgressGoalStatus.met,
        complete: true,
        over: true,
        remaining: 0.0,
      ),
      (
        actual: 150.0,
        status: DailyProgressGoalStatus.met,
        complete: true,
        over: true,
        remaining: 0.0,
      ),
    ];

    for (final metric in nutritionMetrics) {
      final unset = NutritionProgress(
        consumed: 100,
        target: null,
        metric: metric,
      );
      expect(unset.status, DailyProgressGoalStatus.unavailable);
      expect(unset.isComplete, isFalse);
      expect(unset.isOverTarget, isFalse);

      for (final c in cases) {
        final progress = NutritionProgress(
          consumed: c.actual,
          target: 100,
          metric: metric,
        );
        expect(progress.status, c.status, reason: '${metric.name} ${c.actual}');
        expect(
          progress.isComplete,
          c.complete,
          reason: '${metric.name} ${c.actual}',
        );
        expect(
          progress.isOverTarget,
          c.over,
          reason: '${metric.name} ${c.actual}',
        );
        expect(
          progress.isWithinLimit,
          isFalse,
          reason: '${metric.name} ${c.actual}',
        );
        expect(
          progress.isLimitReached,
          isFalse,
          reason: '${metric.name} ${c.actual}',
        );
        expect(
          progress.remaining,
          closeTo(c.remaining, 1e-9),
          reason: '${metric.name} ${c.actual}',
        );
      }

      // Floating-point sum drift matches target cleanly without over-target flag.
      final fp = NutritionProgress(
        consumed: 0.1 + 0.2,
        target: 0.3,
        metric: metric,
      );
      expect(fp.status, DailyProgressGoalStatus.met, reason: metric.name);
      expect(fp.isComplete, isTrue, reason: metric.name);
      expect(fp.isOverTarget, isFalse, reason: metric.name);
      expect(fp.remaining, 0, reason: metric.name);
    }
  });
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
