import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_analytics.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
final _today = DateTime.now();
final _day1 = DateTime.utc(_today.year, _today.month, _today.day);
final _day2 = _day1.subtract(const Duration(days: 1));

void main() {
  test('aggregates saved snapshots by recorded local calendar day', () {
    final morning = _entry(
      id: '123e4567-e89b-42d3-a456-426614174010',
      date: _day2,
      meal: MealType.breakfast,
      kcal: 400,
      protein: 20,
      carbs: 50,
      fat: 10,
    );
    final later = _entry(
      id: '123e4567-e89b-42d3-a456-426614174011',
      date: _day2,
      meal: MealType.dinner,
      kcal: 600,
      protein: 40,
      carbs: 70,
      fat: 20,
    );
    final zero = _entry(
      id: '123e4567-e89b-42d3-a456-426614174012',
      date: _day1,
      meal: MealType.snacks,
      kcal: 0,
      protein: 0,
      carbs: 0,
      fat: 0,
    );
    final analytics = NutritionRangeAnalytics.calculate(
      entries: [morning, later, later, zero],
      from: _day2,
      through: _day1,
      currentGoals: null,
      now: _today,
    );

    expect(analytics.days.map((day) => day.date), [_day2, _day1]);
    expect(analytics.totalCaloriesKcal, 1000);
    expect(analytics.averageCaloriesKcal, 500);
    expect(analytics.averageProteinG, 30);
    expect(analytics.totalCarbohydratesG, 120);
    expect(analytics.totalFatG, 30);
    expect(analytics.recordedDays, 2);
    expect(analytics.entryCount, 3);
    expect(analytics.days.last.caloriesKcal, 0);
    expect(analytics.mealCounts[MealType.breakfast], 1);
    expect(analytics.mealCounts[MealType.lunch], 0);
    expect(analytics.mealCalories[MealType.dinner], 600);
  });

  test('averages use recorded days and leave empty dates absent', () {
    final analytics = NutritionRangeAnalytics.calculate(
      entries: [
        _entry(
          id: '123e4567-e89b-42d3-a456-426614174020',
          date: _day1,
          meal: MealType.lunch,
          kcal: 300,
          protein: 10,
          carbs: 20,
          fat: 5,
        ),
      ],
      from: _day1.subtract(const Duration(days: 7)),
      through: _day1,
      currentGoals: null,
      now: _today,
    );
    expect(analytics.averageCaloriesKcal, 300);
    expect(analytics.recordedDays, 1);
    expect(analytics.days, hasLength(1));

    final empty = NutritionRangeAnalytics.calculate(
      entries: const [],
      from: _day1,
      through: _day1,
      currentGoals: null,
      now: _today,
    );
    expect(empty.averageCaloriesKcal, isNull);
    expect(empty.averageProteinG, isNull);
    expect(empty.recordedDays, 0);
  });

  test('goal comparisons use current targets and unified daily goal rules', () {
    final goal = _goal(calories: 500, protein: 30);
    final analytics = NutritionRangeAnalytics.calculate(
      entries: [
        _entry(
          id: '123e4567-e89b-42d3-a456-426614174030',
          date: _day2,
          meal: MealType.lunch,
          kcal: 500,
          protein: 35,
          carbs: 20,
          fat: 5,
        ),
        _entry(
          id: '123e4567-e89b-42d3-a456-426614174031',
          date: _day1,
          meal: MealType.dinner,
          kcal: 700,
          protein: 25,
          carbs: 30,
          fat: 10,
        ),
      ],
      from: _day2,
      through: _day1,
      currentGoals: goal,
      now: _today,
    );

    final calories = analytics.goals[NutritionMetric.calories]!;
    expect(calories.target, 500);
    expect(calories.achievedDays, 2);
    expect(calories.withinLimitDays, 0);
    expect(calories.underTargetDays, 0);
    expect(calories.overTargetDays, 1);
    expect(calories.totalComparedDays, 2);
    expect(calories.averageIntake, 600);
    expect(calories.averagePercent, 120);
    final protein = analytics.goals[NutritionMetric.protein]!;
    expect(protein.achievedDays, 1);
    expect(protein.withinLimitDays, 0);
    expect(protein.underTargetDays, 1);
    expect(protein.overTargetDays, 1);
    expect(protein.totalComparedDays, 2);
    expect(analytics.goals.containsKey(NutritionMetric.fat), isFalse);
  });

  test('all nutrition metrics count >= target as achieved while preserving overTargetDays', () {
    final day3 = _day2.subtract(const Duration(days: 1));
    final analytics = NutritionRangeAnalytics.calculate(
      entries: [
        _entry(
          id: '123e4567-e89b-42d3-a456-426614174060',
          date: day3,
          meal: MealType.breakfast,
          kcal: 1800,
          protein: 100,
          carbs: 150,
          fat: 40,
        ),
        _entry(
          id: '123e4567-e89b-42d3-a456-426614174061',
          date: _day2,
          meal: MealType.lunch,
          kcal: 2000,
          protein: 120,
          carbs: 200,
          fat: 60,
        ),
        _entry(
          id: '123e4567-e89b-42d3-a456-426614174062',
          date: _day1,
          meal: MealType.dinner,
          kcal: 2400,
          protein: 145,
          carbs: 230,
          fat: 75,
        ),
      ],
      from: day3,
      through: _day1,
      currentGoals: _goal(calories: 2000, protein: 120, carbs: 200, fat: 60),
      now: _today,
    );

    for (final metric in NutritionMetric.values) {
      final summary = analytics.goals[metric]!;
      expect(summary.achievedDays, 2, reason: metric.name);
      expect(summary.withinLimitDays, 0, reason: metric.name);
      expect(summary.underTargetDays, 1, reason: metric.name);
      expect(summary.overTargetDays, 1, reason: metric.name);
      expect(summary.totalComparedDays, analytics.recordedDays);
    }

    final exceedingAll = NutritionRangeAnalytics.calculate(
      entries: [
        _entry(
          id: '123e4567-e89b-42d3-a456-426614174063',
          date: _day1,
          meal: MealType.dinner,
          kcal: 2500,
          protein: 160,
          carbs: 280,
          fat: 90,
        ),
      ],
      from: _day1,
      through: _day1,
      currentGoals: _goal(calories: 2000, protein: 120, carbs: 200, fat: 60),
      now: _today,
    );
    for (final metric in NutritionMetric.values) {
      final summary = exceedingAll.goals[metric]!;
      expect(summary.achievedDays, 1, reason: metric.name);
      expect(summary.underTargetDays, 0, reason: metric.name);
      expect(summary.overTargetDays, 1, reason: metric.name);
      expect(summary.totalComparedDays, 1, reason: metric.name);
    }
  });

  test('historical range evaluations follow unified actual >= target rule across boundary values', () {
    final base = _day1.subtract(const Duration(days: 10));
    final values = [0.0, 50.0, 99.99, 100.0, 100.01, 150.0];
    final analytics = NutritionRangeAnalytics.calculate(
      entries: [
        for (var i = 0; i < values.length; i++)
          _entry(
            id: '123e4567-e89b-42d3-a456-42661417410$i',
            date: base.add(Duration(days: i)),
            meal: MealType.lunch,
            kcal: values[i],
            protein: values[i],
            carbs: values[i],
            fat: values[i],
          ),
      ],
      from: base,
      through: _day1,
      currentGoals: _goal(calories: 100, protein: 100, carbs: 100, fat: 100),
      now: _today,
    );

    expect(analytics.recordedDays, 6);
    for (final metric in NutritionMetric.values) {
      final summary = analytics.goals[metric]!;
      expect(summary.achievedDays, 3, reason: metric.name); // 100, 100.01, 150
      expect(summary.withinLimitDays, 0, reason: metric.name);
      expect(summary.underTargetDays, 3, reason: metric.name); // 0, 50, 99.99
      expect(summary.overTargetDays, 2, reason: metric.name); // 100.01, 150
      expect(summary.totalComparedDays, 6, reason: metric.name);
    }
  });

  test('reconciles with DailyGoalCompletionAnalytics while preserving intake percentages', () {
    final goals = _goal(calories: 1900, protein: 180, carbs: 200, fat: 50);
    final weekStart = _day1.subtract(const Duration(days: 6));
    final analytics = NutritionRangeAnalytics.calculate(
      entries: [
        _entry(
          id: '123e4567-e89b-42d3-a456-426614174070',
          date: _day1,
          meal: MealType.lunch,
          kcal: 611,
          protein: 7.1,
          carbs: 156,
          fat: 2.9,
        ),
      ],
      from: weekStart,
      through: _day1,
      currentGoals: goals,
      now: _today,
    );

    expect(analytics.recordedDays, 1);

    final calories = analytics.goals[NutritionMetric.calories]!;
    expect(calories.averageIntake, 611);
    expect(calories.averagePercent, closeTo(611 / 1900 * 100, 1e-9));
    expect(calories.achievedDays, 0);
    expect(calories.withinLimitDays, 0);
    expect(calories.underTargetDays, 1);
    expect(calories.overTargetDays, 0);

    final protein = analytics.goals[NutritionMetric.protein]!;
    expect(protein.averageIntake, 7.1);
    expect(protein.averagePercent, closeTo(7.1 / 180 * 100, 1e-9));
    expect(protein.achievedDays, 0);
    expect(protein.withinLimitDays, 0);
    expect(protein.underTargetDays, 1);
    expect(protein.overTargetDays, 0);

    final carbs = analytics.goals[NutritionMetric.carbohydrates]!;
    expect(carbs.averageIntake, 156);
    expect(carbs.averagePercent, closeTo(78, 1e-9));
    expect(carbs.achievedDays, 0);
    expect(carbs.withinLimitDays, 0);
    expect(carbs.underTargetDays, 1);
    expect(carbs.overTargetDays, 0);

    final fat = analytics.goals[NutritionMetric.fat]!;
    expect(fat.averageIntake, 2.9);
    expect(fat.averagePercent, closeTo(2.9 / 50 * 100, 1e-9));
    expect(fat.achievedDays, 0);
    expect(fat.withinLimitDays, 0);
    expect(fat.underTargetDays, 1);
    expect(fat.overTargetDays, 0);

    for (final metric in NutritionMetric.values) {
      final completion = DailyGoalCompletionAnalytics.calculate(
        metric: metric.goalMetric,
        target: analytics.goals[metric]!.target,
        observations: [
          for (final day in analytics.days)
            DailyGoalObservation(
              date: day.date,
              actual: switch (metric) {
                NutritionMetric.calories => day.caloriesKcal,
                NutritionMetric.protein => day.proteinG,
                NutritionMetric.carbohydrates => day.carbohydratesG,
                NutritionMetric.fat => day.fatG,
              },
            ),
        ],
        from: weekStart,
        through: _day1,
        now: _today,
      );
      expect(analytics.goals[metric]!.achievedDays, completion.completedDays);
      expect(
        analytics.goals[metric]!.withinLimitDays,
        completion.withinLimitDays,
      );
      expect(
        analytics.goals[metric]!.overTargetDays,
        completion.overTargetDays,
      );
      expect(
        analytics.goals[metric]!.totalComparedDays,
        completion.eligibleDays,
      );
    }
  });

  test(
    'zero recorded intake does not count as met for any nutrition metric',
    () {
      final analytics = NutritionRangeAnalytics.calculate(
        entries: [
          _entry(
            id: '123e4567-e89b-42d3-a456-426614174080',
            date: _day2,
            meal: MealType.snacks,
            kcal: 0,
            protein: 0,
            carbs: 0,
            fat: 0,
          ),
          _entry(
            id: '123e4567-e89b-42d3-a456-426614174081',
            date: _day1,
            meal: MealType.breakfast,
            kcal: 100,
            protein: 20,
            carbs: 15,
            fat: 2,
          ),
        ],
        from: _day2,
        through: _day1,
        currentGoals: _goal(calories: 1900, protein: 180, carbs: 200, fat: 50),
        now: _today,
      );

      for (final metric in NutritionMetric.values) {
        final summary = analytics.goals[metric]!;
        expect(summary.achievedDays, 0, reason: metric.name);
        expect(summary.withinLimitDays, 0, reason: metric.name);
        expect(summary.underTargetDays, 2, reason: metric.name);
        expect(summary.overTargetDays, 0, reason: metric.name);
        expect(summary.totalComparedDays, 2, reason: metric.name);
      }
    },
  );

  test('partial history suppresses day-goal achievement counts', () {
    final analytics = NutritionRangeAnalytics.calculate(
      entries: [
        _entry(
          id: '123e4567-e89b-42d3-a456-426614174040',
          date: _day1,
          meal: MealType.breakfast,
          kcal: 800,
          protein: 40,
          carbs: 60,
          fat: 20,
        ),
      ],
      from: _day1,
      through: _day1,
      currentGoals: _goal(calories: 600),
      isPartial: true,
      now: _today,
    );
    final calorie = analytics.goals[NutritionMetric.calories]!;
    expect(analytics.isPartial, isTrue);
    expect(calorie.achievedDays, isNull);
    expect(calorie.withinLimitDays, isNull);
    expect(calorie.underTargetDays, isNull);
    expect(calorie.overTargetDays, isNull);
    expect(calorie.totalComparedDays, isNull);
  });

  test('future meal dates are excluded from all-history analysis', () {
    final tomorrow = _day1.add(const Duration(days: 1));
    final analytics = NutritionRangeAnalytics.calculate(
      entries: [
        _entry(
          id: '123e4567-e89b-42d3-a456-426614174050',
          date: _day1,
          meal: MealType.breakfast,
          kcal: 100,
          protein: 10,
          carbs: 10,
          fat: 2,
        ),
      ],
      from: DateTime.utc(1),
      through: tomorrow,
      currentGoals: null,
      now: _today,
    );
    expect(analytics.days, hasLength(1));
    expect(analytics.days.single.date, _day1);
  });
}

MealEntry _entry({
  required String id,
  required DateTime date,
  required MealType meal,
  required double kcal,
  required double protein,
  required double carbs,
  required double fat,
}) {
  final timestamp = DateTime.utc(date.year, date.month, date.day, 12);
  return MealEntry(
    id: id,
    ownerUserId: _owner,
    foodId: 'naan-plain',
    foodName: 'Historical snapshot name',
    mealType: meal,
    calendarDate: date,
    quantityGrams: 100,
    nutrition: FoodNutrition(
      caloriesKcal: kcal,
      proteinG: protein,
      carbohydratesG: carbs,
      fatG: fat,
    ),
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}

NutritionGoals _goal({
  double? calories,
  double? protein,
  double? carbs,
  double? fat,
}) {
  final timestamp = DateTime.now().toUtc();
  return NutritionGoals(
    userId: _owner,
    dailyCaloriesKcal: calories,
    dailyProteinG: protein,
    dailyCarbohydratesG: carbs,
    dailyFatG: fat,
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}
