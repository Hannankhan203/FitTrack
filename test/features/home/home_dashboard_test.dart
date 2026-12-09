import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/nutrition/domain/daily_nutrition_summary.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';

void main() {
  test('weekly daily breakdown validates dates and preserves known zeroes', () {
    final summary = HomeDashboardWeeklySummary(
      from: DateTime(2024, 2, 26),
      through: DateTime(2024, 3, 3),
      partial: true,
      days: List.generate(
        7,
        (index) => HomeDashboardWeeklyDay(
          date: DateTime(2024, 2, 26 + index),
          completedStrengthWorkouts: index == 0 ? 0 : null,
          cardioActivities: index == 0 ? 0 : null,
          consumedCaloriesKcal: index == 0 ? 0 : null,
          hydrationMl: index == 0 ? 0 : null,
          steps: index == 0 ? 0 : null,
          weightMeasurements: index == 0 ? 0 : null,
        ),
      ),
    );

    expect(summary.from, DateTime.utc(2024, 2, 26));
    expect(summary.through, DateTime.utc(2024, 3, 3));
    expect(summary.steps, 0);
    expect(summary.averageStepsOnRecordedDays, 0);
    expect(summary.isPartial, isTrue);
    expect(
      () => HomeDashboardWeeklySummary(
        from: DateTime(2024, 2, 26),
        through: DateTime(2024, 3, 3),
        days: [HomeDashboardWeeklyDay(date: DateTime(2024, 2, 26), steps: -1)],
      ),
      throwsArgumentError,
    );
  });

  test(
    'weekly analytics aggregate only recorded values and explicit goals',
    () {
      final summary = HomeDashboardWeeklySummary(
        from: DateTime(2024, 3, 4),
        through: DateTime(2024, 3, 7),
        hydrationGoalMl: 1800,
        stepsGoal: 5000,
        days: [
          HomeDashboardWeeklyDay(
            date: DateTime(2024, 3, 4),
            completedStrengthWorkouts: 1,
            cardioActivities: 0,
            workoutDurationSeconds: 3600,
            consumedCaloriesKcal: 1600,
            proteinG: 90,
            carbohydratesG: 180,
            fatG: 50,
            nutritionEntries: 2,
            hydrationMl: 1900,
            steps: 0,
            weightMeasurements: 1,
            firstWeightKg: 70,
            latestWeightKg: 70,
            minimumWeightKg: 70,
            maximumWeightKg: 70,
          ),
          HomeDashboardWeeklyDay(
            date: DateTime(2024, 3, 5),
            completedStrengthWorkouts: 0,
            cardioActivities: 1,
            workoutDurationSeconds: 1800,
            consumedCaloriesKcal: null,
            nutritionEntries: 0,
            hydrationMl: null,
            steps: null,
          ),
          HomeDashboardWeeklyDay(
            date: DateTime(2024, 3, 6),
            completedStrengthWorkouts: 0,
            cardioActivities: 0,
            workoutDurationSeconds: 0,
            consumedCaloriesKcal: 2000,
            proteinG: 110,
            carbohydratesG: 210,
            fatG: 60,
            nutritionEntries: 1,
            hydrationMl: 1700,
            steps: 6000,
            weightMeasurements: 2,
            firstWeightKg: 69.8,
            latestWeightKg: 69.5,
            minimumWeightKg: 69.5,
            maximumWeightKg: 69.8,
          ),
          HomeDashboardWeeklyDay(
            date: DateTime(2024, 3, 7),
            completedStrengthWorkouts: 0,
            cardioActivities: 0,
            workoutDurationSeconds: 0,
            consumedCaloriesKcal: null,
            nutritionEntries: 0,
            hydrationMl: null,
            steps: 3000,
            weightMeasurements: 0,
          ),
        ],
      );
      expect(summary.completedStrengthWorkouts, 1);
      expect(summary.cardioActivities, 1);
      expect(summary.workoutDurationSeconds, 5400);
      expect(summary.activeDays, 2);
      expect(summary.nutritionRecordedDays, 2);
      expect(summary.consumedCaloriesKcal, 3600);
      expect(summary.averageCaloriesOnAvailableDays, 1800);
      expect(summary.proteinG, 200);
      expect(summary.hydrationMl, 3600);
      expect(summary.averageHydrationOnRecordedDays, 1800);
      expect(summary.hydrationGoalAchievedDays, 1);
      expect(summary.steps, 9000);
      expect(summary.averageStepsOnRecordedDays, 3000);
      expect(summary.bestSteps, 6000);
      expect(summary.bestStepsDay, DateTime.utc(2024, 3, 6));
      expect(summary.stepsGoalAchievedDays, 1);
      expect(summary.weightMeasurements, 3);
      expect(summary.firstWeightKg, 70);
      expect(summary.latestWeightKg, 69.5);
      expect(summary.netWeightChangeKg, closeTo(-0.5, 0.00001));
      expect(summary.minimumWeightKg, 69.5);
      expect(summary.maximumWeightKg, 70);
    },
  );

  test('local week range clips the current week to today across leap day', () {
    final bounds = homeDashboardWeekBounds(
      DateTime(2024, 2, 29, 23, 59),
      now: DateTime(2024, 3, 1, 1),
    );
    expect(bounds.from, DateTime.utc(2024, 2, 26));
    expect(bounds.through, DateTime.utc(2024, 3, 1));
  });

  test('future week selection is rejected', () {
    expect(
      () => homeDashboardWeekBounds(
        DateTime(2024, 3, 2),
        now: DateTime(2024, 3, 1),
      ),
      throwsArgumentError,
    );
  });

  test('Monday-first week handles a December-to-January boundary', () {
    final bounds = homeDashboardWeekBounds(
      DateTime(2025, 1, 1),
      now: DateTime(2025, 1, 3),
    );
    expect(bounds.from, DateTime.utc(2024, 12, 30));
    expect(bounds.through, DateTime.utc(2025, 1, 3));
  });

  test('known empty activity stays empty when goals are unavailable', () {
    const unavailableNutritionGoal = HomeDashboardUnavailable<NutritionGoals?>(
      HomeDashboardUnavailableReason.unavailable,
    );
    const unavailableHydrationGoal = HomeDashboardUnavailable<HydrationGoal?>(
      HomeDashboardUnavailableReason.unavailable,
    );
    const unavailableStepGoal = HomeDashboardUnavailable<StepGoal?>(
      HomeDashboardUnavailableReason.unavailable,
    );
    final summary = HomeDashboardDailySummary(
      date: DateTime(2024, 3, 1),
      workouts: HomeDashboardAvailable(
        HomeDashboardWorkoutSummary(
          completedStrengthSessions: const HomeDashboardAvailable(0),
          completedStrengthDurationSeconds: const HomeDashboardAvailable(0),
          recentStrengthWorkoutName: const HomeDashboardAvailable(null),
          cardio: const HomeDashboardAvailable(
            CardioAnalytics(
              activityCount: 0,
              durationSeconds: 0,
              distance: CardioMetricTotal(value: 0, recordedCount: 0),
              calories: CardioMetricTotal(value: 0, recordedCount: 0),
              byType: [],
            ),
          ),
        ),
      ),
      nutrition: HomeDashboardAvailable(
        HomeDashboardNutritionSummary(
          intake: DailyNutritionSummary.calculate(DateTime(2024, 3, 1), []),
          goals: unavailableNutritionGoal,
        ),
      ),
      hydration: HomeDashboardAvailable(
        HomeDashboardHydrationSummary(
          consumedMl: 0,
          goal: unavailableHydrationGoal,
        ),
      ),
      steps: HomeDashboardAvailable(
        HomeDashboardStepsSummary(record: null, goal: unavailableStepGoal),
      ),
      weight: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
      fitnessTargets: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
    );

    expect(summary.isPartial, isTrue);
    expect(summary.isEmptyActivity, isTrue);
  });

  test('daily summary normalizes local date components without shifting', () {
    final summary = HomeDashboardDailySummary(
      date: DateTime(2025, 1, 1, 23, 59),
      workouts: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
      nutrition: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
      hydration: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
      steps: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
      weight: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
      fitnessTargets: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
    );
    expect(summary.date, DateTime.utc(2025, 1, 1));
    expect(summary.isPartial, isTrue);
    expect(summary.isEmptyActivity, isFalse);
  });
}
