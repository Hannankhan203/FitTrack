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
