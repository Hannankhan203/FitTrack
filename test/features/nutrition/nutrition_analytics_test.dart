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

  test('goal comparisons use only current configured targets', () {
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
    expect(calories.achievedDays, 1);
    expect(calories.underTargetDays, 0);
    expect(calories.overTargetDays, 1);
    expect(calories.totalComparedDays, 2);
    expect(calories.averageIntake, 600);
    expect(calories.averagePercent, 120);
    final protein = analytics.goals[NutritionMetric.protein]!;
    expect(protein.achievedDays, 0);
    expect(protein.underTargetDays, 1);
    expect(protein.overTargetDays, 1);
    expect(protein.totalComparedDays, 2);
    expect(analytics.goals.containsKey(NutritionMetric.fat), isFalse);
  });

  test('over-target days never count as on-target days across metrics', () {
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
      currentGoals: _goal(
        calories: 2000,
        protein: 120,
        carbs: 200,
        fat: 60,
      ),
      now: _today,
    );

    for (final metric in NutritionMetric.values) {
      final summary = analytics.goals[metric]!;
      expect(summary.achievedDays, 1);
      expect(summary.underTargetDays, 1);
      expect(summary.overTargetDays, 1);
      expect(summary.totalComparedDays, analytics.recordedDays);
    }

    final onlyOver = NutritionRangeAnalytics.calculate(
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
      currentGoals: _goal(calories: 2000, protein: 120),
      now: _today,
    );
    expect(onlyOver.goals[NutritionMetric.calories]!.achievedDays, 0);
    expect(onlyOver.goals[NutritionMetric.calories]!.underTargetDays, 0);
    expect(onlyOver.goals[NutritionMetric.calories]!.overTargetDays, 1);
    expect(onlyOver.goals[NutritionMetric.protein]!.achievedDays, 0);
    expect(onlyOver.goals[NutritionMetric.protein]!.overTargetDays, 1);
  });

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
