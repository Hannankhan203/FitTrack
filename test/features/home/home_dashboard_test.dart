import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/nutrition/domain/daily_nutrition_summary.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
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
    expect(
      () => HomeDashboardWeeklyDay(
        date: DateTime(2024, 2, 26),
        estimatedStrengthDurationSeconds: -1,
      ),
      throwsArgumentError,
    );
    expect(
      () => HomeDashboardWeeklyDay(
        date: DateTime(2024, 2, 26),
        completedStrengthExercises: -1,
      ),
      throwsArgumentError,
    );
  });

  test(
    'weekly completed strength exercises sum separately from workouts and cardio',
    () {
      final summary = HomeDashboardWeeklySummary(
        from: DateTime(2024, 3, 4),
        through: DateTime(2024, 3, 6),
        days: [
          HomeDashboardWeeklyDay(
            date: DateTime(2024, 3, 4),
            completedStrengthWorkouts: 1,
            completedStrengthExercises: 5,
            cardioActivities: 1,
          ),
          HomeDashboardWeeklyDay(
            date: DateTime(2024, 3, 5),
            completedStrengthWorkouts: 1,
            completedStrengthExercises: 0,
            cardioActivities: 0,
          ),
          HomeDashboardWeeklyDay(
            date: DateTime(2024, 3, 6),
            completedStrengthWorkouts: 0,
            completedStrengthExercises: null,
            cardioActivities: 2,
          ),
        ],
      );

      expect(summary.completedStrengthWorkouts, 2);
      expect(summary.completedStrengthExercises, 5);
      expect(summary.cardioActivities, 3);

      final allUnavailable = HomeDashboardWeeklySummary(
        from: DateTime(2024, 3, 4),
        through: DateTime(2024, 3, 4),
        days: [
          HomeDashboardWeeklyDay(
            date: DateTime(2024, 3, 4),
            completedStrengthWorkouts: 1,
            completedStrengthExercises: null,
          ),
        ],
      );
      expect(allUnavailable.completedStrengthExercises, isNull);
    },
  );

  test(
    'isEmptyActivity treats unavailable or positive completed strength exercises as non-empty',
    () {
      HomeDashboardDailySummary makeSummary(
        HomeDashboardSection<int> completedExercises,
      ) => HomeDashboardDailySummary(
        date: DateTime(2024, 3, 1),
        workouts: HomeDashboardAvailable(
          HomeDashboardWorkoutSummary(
            completedStrengthSessions: const HomeDashboardAvailable(0),
            completedStrengthExercises: completedExercises,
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
            goals: const HomeDashboardAvailable(null),
          ),
        ),
        hydration: const HomeDashboardAvailable(
          HomeDashboardHydrationSummary(
            consumedMl: 0,
            goal: HomeDashboardAvailable(null),
          ),
        ),
        steps: const HomeDashboardAvailable(
          HomeDashboardStepsSummary(
            record: null,
            goal: HomeDashboardAvailable(null),
          ),
        ),
        weight: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        ),
        fitnessTargets: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        ),
      );

      expect(
        makeSummary(const HomeDashboardAvailable(0)).isEmptyActivity,
        isTrue,
      );
      expect(
        makeSummary(const HomeDashboardAvailable(2)).isEmptyActivity,
        isFalse,
      );
      expect(
        makeSummary(
          const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
        ).isEmptyActivity,
        isFalse,
      );
    },
  );

  test(
    'weekly estimated strength duration sums separately from recorded duration',
    () {
      final summary = HomeDashboardWeeklySummary(
        from: DateTime(2024, 3, 4),
        through: DateTime(2024, 3, 5),
        days: [
          HomeDashboardWeeklyDay(
            date: DateTime(2024, 3, 4),
            completedStrengthWorkouts: 4,
            cardioActivities: 1,
            strengthDurationSeconds: null,
            estimatedStrengthDurationSeconds: 840,
            cardioDurationSeconds: 600,
            workoutDurationSeconds: 600,
          ),
          HomeDashboardWeeklyDay(
            date: DateTime(2024, 3, 5),
            completedStrengthWorkouts: 1,
            estimatedStrengthDurationSeconds: 210,
          ),
        ],
      );

      expect(summary.strengthDurationSeconds, isNull);
      expect(summary.cardioDurationSeconds, 600);
      expect(summary.workoutDurationSeconds, 600);
      expect(summary.estimatedStrengthDurationSeconds, 1050);
    },
  );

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

  group('dailyGoalCompletion consistency with Progress analytics', () {
    const owner = '123e4567-e89b-42d3-a456-426614174099';
    final day = DateTime.utc(2026, 12, 10);
    final created = DateTime.utc(2026, 12, 1);

    HomeDashboardDailySummary buildSummary({
      required double calories,
      required double protein,
      required double carbs,
      required double fat,
      required int entryCount,
      required int hydrationMl,
      required DailyStepRecord? stepRecord,
      bool partialNutrition = false,
      bool includeNutritionGoals = true,
      NutritionGoals? nutritionGoals,
      HydrationGoal? hydrationGoal,
      StepGoal? stepGoal,
    }) => HomeDashboardDailySummary(
      date: day,
      workouts: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
      nutrition: HomeDashboardAvailable(
        HomeDashboardNutritionSummary(
          intake: DailyNutritionSummary(
            date: day,
            caloriesKcal: calories,
            proteinG: protein,
            carbohydratesG: carbs,
            fatG: fat,
            entryCount: entryCount,
            mealCounts: const {},
            mealCalories: const {},
          ),
          goals: HomeDashboardAvailable(
            !includeNutritionGoals
                ? null
                : (nutritionGoals ??
                      NutritionGoals(
                        userId: owner,
                        dailyCaloriesKcal: 2000,
                        dailyProteinG: 120,
                        dailyCarbohydratesG: 250,
                        dailyFatG: 70,
                        createdAt: created,
                        updatedAt: day,
                      )),
          ),
        ),
        partial: partialNutrition,
      ),
      hydration: HomeDashboardAvailable(
        HomeDashboardHydrationSummary(
          consumedMl: hydrationMl,
          goal: HomeDashboardAvailable(
            hydrationGoal ??
                HydrationGoal(
                  userId: owner,
                  targetMl: 2000,
                  createdAt: created,
                  updatedAt: day,
                ),
          ),
        ),
      ),
      steps: HomeDashboardAvailable(
        HomeDashboardStepsSummary(
          record: stepRecord,
          goal: HomeDashboardAvailable(
            stepGoal ??
                StepGoal(
                  userId: owner,
                  dailyTarget: 10000,
                  createdAt: created,
                  updatedAt: day,
                ),
          ),
        ),
      ),
      weight: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
      fitnessTargets: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      ),
    );

    DailyStepRecord steps(int count) => DailyStepRecord(
      id: '123e4567-e89b-42d3-a456-426614174100',
      ownerUserId: owner,
      calendarDate: day,
      stepCount: count,
      source: StepRecordingSource.manual,
      createdAt: created,
      updatedAt: day,
    );

    List<NutritionProgress> nutritionProgresses(
      HomeDashboardNutritionSummary summary,
    ) {
      final goals = switch (summary.goals) {
        HomeDashboardAvailable<NutritionGoals?>(:final value) => value,
        _ => null,
      };
      return [
        summary.calories,
        NutritionProgress(
          consumed: summary.intake.proteinG,
          target: goals?.dailyProteinG,
          metric: DailyProgressGoalMetric.protein,
        ),
        NutritionProgress(
          consumed: summary.intake.carbohydratesG,
          target: goals?.dailyCarbohydratesG,
          metric: DailyProgressGoalMetric.carbohydrates,
        ),
        NutritionProgress(
          consumed: summary.intake.fatG,
          target: goals?.dailyFatG,
          metric: DailyProgressGoalMetric.fat,
        ),
      ];
    }

    test('counts met goals uniformly when actual reaches or exceeds target while keeping below-target unachieved', () {
      // Calories (1800/2000) and fat (60/70) are below target, not met.
      final belowTarget = buildSummary(
        calories: 1800,
        protein: 120,
        carbs: 250,
        fat: 60,
        entryCount: 3,
        hydrationMl: 2200,
        stepRecord: steps(10000),
      );
      expect(belowTarget.dailyGoalCompletion.configuredGoals, 6);
      expect(belowTarget.dailyGoalCompletion.evaluableGoals, 6);
      expect(belowTarget.dailyGoalCompletion.achievedGoals, 4);
      expect(belowTarget.dailyGoalCompletion.awaitingDataGoals, 0);
      expect(
        belowTarget.nutrition
            is HomeDashboardAvailable<HomeDashboardNutritionSummary>,
        isTrue,
      );
      final caloriesProgress =
          (belowTarget.nutrition
                  as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
              .value
              .calories;
      expect(caloriesProgress.status, DailyProgressGoalStatus.notMet);
      expect(caloriesProgress.isComplete, isFalse);
      expect(caloriesProgress.isWithinLimit, isFalse);

      // Exact and above-target values count as achieved across all six metrics.
      final exactAndOver = buildSummary(
        calories: 2400,
        protein: 140,
        carbs: 260,
        fat: 70,
        entryCount: 3,
        hydrationMl: 2200,
        stepRecord: steps(10000),
      );
      expect(exactAndOver.dailyGoalCompletion.achievedGoals, 6);

      // Logged zero and strictly below-target values are not met across all six metrics.
      final zeroAndBelow = buildSummary(
        calories: 0,
        protein: 80,
        carbs: 249.99,
        fat: 0,
        entryCount: 1,
        hydrationMl: 1500,
        stepRecord: steps(9999),
      );
      expect(zeroAndBelow.dailyGoalCompletion.evaluableGoals, 6);
      expect(zeroAndBelow.dailyGoalCompletion.achievedGoals, 0);
    });

    test(
      'missing and partial records await data instead of counting as met',
      () {
        final missing = buildSummary(
          calories: 0,
          protein: 0,
          carbs: 0,
          fat: 0,
          entryCount: 0,
          hydrationMl: 0,
          stepRecord: null,
        );
        expect(missing.dailyGoalCompletion.configuredGoals, 6);
        expect(missing.dailyGoalCompletion.evaluableGoals, 0);
        expect(missing.dailyGoalCompletion.achievedGoals, 0);
        expect(missing.dailyGoalCompletion.awaitingDataGoals, 6);

        final partial = buildSummary(
          calories: 1800,
          protein: 130,
          carbs: 200,
          fat: 50,
          entryCount: 2,
          hydrationMl: 2000,
          stepRecord: steps(12000),
          partialNutrition: true,
        );
        expect(partial.dailyGoalCompletion.evaluableGoals, 2);
        expect(partial.dailyGoalCompletion.achievedGoals, 2);
        expect(partial.dailyGoalCompletion.awaitingDataGoals, 4);
      },
    );

    test('matches DailyGoalCompletionAnalytics.calculate on identical single-day inputs', () {
      const cases = [
        (
          calories: 611.0,
          protein: 7.1,
          carbs: 156.0,
          fat: 2.9,
          hydration: 1999,
          steps: 10000,
        ),
        (
          calories: 1900.0,
          protein: 120.0,
          carbs: 260.0,
          fat: 0.0,
          hydration: 1999,
          steps: 10000,
        ),
        (
          calories: 2000.0,
          protein: 119.5,
          carbs: 250.0,
          fat: 70.0,
          hydration: 2000,
          steps: 12000,
        ),
        (
          calories: 2100.0,
          protein: 140.0,
          carbs: 0.0,
          fat: 80.0,
          hydration: 2500,
          steps: 5000,
        ),
      ];

      for (final c in cases) {
        final summary = buildSummary(
          calories: c.calories,
          protein: c.protein,
          carbs: c.carbs,
          fat: c.fat,
          entryCount: 2,
          hydrationMl: c.hydration,
          stepRecord: steps(c.steps),
        );
        final progressCompleted =
            [
              (DailyProgressGoalMetric.calories, 2000.0, c.calories),
              (DailyProgressGoalMetric.protein, 120.0, c.protein),
              (DailyProgressGoalMetric.carbohydrates, 250.0, c.carbs),
              (DailyProgressGoalMetric.fat, 70.0, c.fat),
              (
                DailyProgressGoalMetric.hydration,
                2000.0,
                c.hydration.toDouble(),
              ),
              (DailyProgressGoalMetric.steps, 10000.0, c.steps.toDouble()),
            ].fold<int>(
              0,
              (sum, entry) =>
                  sum +
                  (DailyGoalCompletionAnalytics.calculate(
                        metric: entry.$1,
                        target: entry.$2,
                        observations: [
                          DailyGoalObservation(date: day, actual: entry.$3),
                        ],
                        from: day,
                        through: day,
                        now: day,
                      ).completedDays ??
                      0),
            );
        expect(summary.dailyGoalCompletion.achievedGoals, progressCompleted);
      }
    });

    test('preserves raw-value completion near rounding boundaries and agrees with NutritionProgress', () {
      final justBelow = buildSummary(
        calories: 1999.96,
        protein: 119.96,
        carbs: 249.96,
        fat: 69.96,
        entryCount: 1,
        hydrationMl: 1999,
        stepRecord: steps(9999),
      );
      final justBelowNutrition =
          (justBelow.nutrition
                  as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
              .value;
      expect(justBelow.dailyGoalCompletion.evaluableGoals, 6);
      expect(justBelow.dailyGoalCompletion.achievedGoals, 0);
      expect(justBelowNutrition.intake.caloriesKcal, 1999.96);
      expect(justBelowNutrition.intake.proteinG, 119.96);
      expect(justBelowNutrition.intake.carbohydratesG, 249.96);
      expect(justBelowNutrition.intake.fatG, 69.96);
      for (final progress in nutritionProgresses(justBelowNutrition)) {
        expect(progress.status, DailyProgressGoalStatus.notMet);
        expect(progress.isComplete, isFalse);
        expect(progress.isOverTarget, isFalse);
        expect(progress.remaining, greaterThan(0));
      }

      final withinEpsilon = buildSummary(
        calories: 2000 - (kGoalComparisonEpsilon / 2),
        protein: 120 - (kGoalComparisonEpsilon / 2),
        carbs: 250 - (kGoalComparisonEpsilon / 2),
        fat: 70 - (kGoalComparisonEpsilon / 2),
        entryCount: 1,
        hydrationMl: 2000,
        stepRecord: steps(10000),
      );
      final withinEpsilonNutrition =
          (withinEpsilon.nutrition
                  as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
              .value;
      expect(withinEpsilon.dailyGoalCompletion.achievedGoals, 6);
      for (final progress in nutritionProgresses(withinEpsilonNutrition)) {
        expect(progress.status, DailyProgressGoalStatus.met);
        expect(progress.isComplete, isTrue);
        expect(progress.isOverTarget, isFalse);
        expect(progress.remaining, 0);
      }

      final justAbove = buildSummary(
        calories: 2000.04,
        protein: 120.04,
        carbs: 250.04,
        fat: 70.04,
        entryCount: 1,
        hydrationMl: 2001,
        stepRecord: steps(10001),
      );
      final justAboveNutrition =
          (justAbove.nutrition
                  as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
              .value;
      expect(justAbove.dailyGoalCompletion.achievedGoals, 6);
      for (final progress in nutritionProgresses(justAboveNutrition)) {
        expect(progress.status, DailyProgressGoalStatus.met);
        expect(progress.isComplete, isTrue);
        expect(progress.isOverTarget, isTrue);
        expect(progress.remaining, 0);
      }

      final unsetTargets = buildSummary(
        calories: 1000,
        protein: 60,
        carbs: 120,
        fat: 30,
        entryCount: 1,
        hydrationMl: 1000,
        stepRecord: steps(5000),
        includeNutritionGoals: false,
      );
      final unsetNutrition =
          (unsetTargets.nutrition
                  as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
              .value;
      expect(unsetTargets.dailyGoalCompletion.configuredGoals, 2);
      for (final progress in nutritionProgresses(unsetNutrition)) {
        expect(progress.status, DailyProgressGoalStatus.unavailable);
        expect(progress.isComplete, isFalse);
        expect(progress.isOverTarget, isFalse);
      }

      final partialNutritionTargets = buildSummary(
        calories: 1000,
        protein: 60,
        carbs: 120,
        fat: 30,
        entryCount: 1,
        hydrationMl: 1000,
        stepRecord: steps(5000),
        nutritionGoals: NutritionGoals(
          userId: owner,
          dailyCaloriesKcal: null,
          dailyProteinG: 60,
          dailyCarbohydratesG: null,
          dailyFatG: null,
          createdAt: created,
          updatedAt: day,
        ),
      );
      final partialNutritionSummary =
          (partialNutritionTargets.nutrition
                  as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
              .value;
      final partialProgress = nutritionProgresses(partialNutritionSummary);
      expect(partialNutritionTargets.dailyGoalCompletion.configuredGoals, 3);
      expect(partialNutritionTargets.dailyGoalCompletion.achievedGoals, 1);
      expect(partialProgress[0].status, DailyProgressGoalStatus.unavailable);
      expect(partialProgress[1].status, DailyProgressGoalStatus.met);
      expect(partialProgress[2].status, DailyProgressGoalStatus.unavailable);
      expect(partialProgress[3].status, DailyProgressGoalStatus.unavailable);
    });
  });
}
