import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/hydration/domain/hydration_analytics.dart';
import 'package:fittrack/features/hydration/domain/hydration_values.dart';
import 'package:fittrack/features/nutrition/domain/daily_nutrition_summary.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_analytics.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/progress/domain/weekly_progress_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Legacy goal compatibility contracts', () {
    test('legacy DailyProgressGoalStatus enum values remain stable and preserve helper contracts', () {
      expect(DailyProgressGoalStatus.notAchieved.isAchieved, isFalse);
      expect(DailyProgressGoalStatus.notAchieved.isWithinLimit, isFalse);
      expect(DailyProgressGoalStatus.notAchieved.isExceeded, isFalse);

      expect(DailyProgressGoalStatus.withinLimit.isAchieved, isFalse);
      expect(DailyProgressGoalStatus.withinLimit.isWithinLimit, isTrue);
      expect(DailyProgressGoalStatus.withinLimit.isExceeded, isFalse);

      expect(DailyProgressGoalStatus.limitReached.isAchieved, isTrue);
      expect(DailyProgressGoalStatus.limitReached.isWithinLimit, isTrue);
      expect(DailyProgressGoalStatus.limitReached.isExceeded, isFalse);

      expect(DailyProgressGoalStatus.exceeded.isAchieved, isFalse);
      expect(DailyProgressGoalStatus.exceeded.isWithinLimit, isFalse);
      expect(DailyProgressGoalStatus.exceeded.isExceeded, isTrue);

      expect(DailyProgressGoalStatus.notMet.isAchieved, isFalse);
      expect(DailyProgressGoalStatus.notMet.isWithinLimit, isFalse);
      expect(DailyProgressGoalStatus.notMet.isExceeded, isFalse);

      expect(DailyProgressGoalStatus.met.isAchieved, isTrue);
      expect(DailyProgressGoalStatus.met.isWithinLimit, isFalse);
      expect(DailyProgressGoalStatus.met.isExceeded, isFalse);

      expect(DailyProgressGoalStatus.unavailable.isAchieved, isFalse);
      expect(DailyProgressGoalStatus.unavailable.isWithinLimit, isFalse);
      expect(DailyProgressGoalStatus.unavailable.isExceeded, isFalse);
    });

    test('canonical DailyProgressGoalMetric.evaluate never emits legacy upper-limit statuses', () {
      for (final metric in DailyProgressGoalMetric.values) {
        expect(metric.isAtOrBelowTarget, isFalse, reason: metric.name);
        for (final actual in [0.0, 1.0, 99.99, 100.0, 100.01, 250.0]) {
          final status = metric.evaluate(actual: actual, target: 100.0);
          expect(
            status == DailyProgressGoalStatus.met ||
                status == DailyProgressGoalStatus.notMet,
            isTrue,
            reason: '${metric.name} actual=$actual got $status',
          );
          expect(status.isWithinLimit, isFalse, reason: metric.name);
          expect(status.isExceeded, isFalse, reason: metric.name);
        }
        expect(
          metric.evaluate(actual: 100, target: null),
          DailyProgressGoalStatus.unavailable,
        );
      }
    });

    test('NutritionProgress legacy getters stay false while canonical getters remain authoritative', () {
      for (final metric in const [
        DailyProgressGoalMetric.calories,
        DailyProgressGoalMetric.protein,
        DailyProgressGoalMetric.carbohydrates,
        DailyProgressGoalMetric.fat,
      ]) {
        final below = NutritionProgress(
          consumed: 80,
          target: 100,
          metric: metric,
        );
        final exact = NutritionProgress(
          consumed: 100,
          target: 100,
          metric: metric,
        );
        final above = NutritionProgress(
          consumed: 125,
          target: 100,
          metric: metric,
        );

        expect(below.status, DailyProgressGoalStatus.notMet);
        expect(below.isComplete, isFalse);
        expect(below.isOverTarget, isFalse);
        expect(below.isWithinLimit, isFalse);
        expect(below.isLimitReached, isFalse);

        expect(exact.status, DailyProgressGoalStatus.met);
        expect(exact.isComplete, isTrue);
        expect(exact.isOverTarget, isFalse);
        expect(exact.isWithinLimit, isFalse);
        expect(exact.isLimitReached, isFalse);

        expect(above.status, DailyProgressGoalStatus.met);
        expect(above.isComplete, isTrue);
        expect(above.isOverTarget, isTrue);
        expect(above.isWithinLimit, isFalse);
        expect(above.isLimitReached, isFalse);
      }
    });

    test('NutritionTargetSummary retains backward-compatible withinLimitDays in totalComparedDays', () {
      const summary = NutritionTargetSummary(
        target: 2000,
        averageIntake: 2050,
        averagePercent: 102.5,
        achievedDays: 2,
        withinLimitDays: 0,
        underTargetDays: 1,
        overTargetDays: 1,
      );
      expect(summary.withinLimitDays, 0);
      expect(summary.overTargetDays, 1);
      expect(summary.totalComparedDays, 3);

      const legacyOnly = NutritionTargetSummary(
        target: 2000,
        averageIntake: 1900,
        averagePercent: 95,
        achievedDays: 1,
        withinLimitDays: 1,
        underTargetDays: 1,
        overTargetDays: 0,
      );
      expect(legacyOnly.totalComparedDays, 3);
    });

    test('DailyGoalCompletionAnalytics keeps legacy counts at 0/null and overTargetDays independent', () {
      final today = DateTime.utc(2026, 12, 25);
      final analytics = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.protein,
        target: 120,
        observations: [
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 2)),
            actual: 90,
          ),
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 1)),
            actual: 120,
          ),
          DailyGoalObservation(date: today, actual: 150),
        ],
        from: today.subtract(const Duration(days: 6)),
        through: today,
        now: today,
      );
      expect(analytics.completedDays, 2);
      expect(analytics.overTargetDays, 1);
      expect(analytics.withinLimitDays, 0);
      expect(analytics.exceededDays, 0);

      final unset = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.protein,
        target: null,
        observations: [DailyGoalObservation(date: today, actual: 120)],
        from: today,
        through: today,
        now: today,
      );
      expect(unset.completedDays, isNull);
      expect(unset.overTargetDays, isNull);
      expect(unset.withinLimitDays, isNull);
      expect(unset.exceededDays, isNull);
    });

    test('HydrationGoalProgress and HydrationDailyAnalytics delegate completion to canonical evaluator', () {
      final below = HydrationGoalProgress.calculate(
        consumedMl: 1500,
        targetMl: 2000,
      );
      expect(below.isAchieved, isFalse);
      expect(below.remainingMl, 500);
      expect(below.exceededMl, 0);

      final exact = HydrationGoalProgress.calculate(
        consumedMl: 2000,
        targetMl: 2000,
      );
      expect(exact.isAchieved, isTrue);
      expect(exact.remainingMl, 0);
      expect(exact.exceededMl, 0);

      final above = HydrationGoalProgress.calculate(
        consumedMl: 2450,
        targetMl: 2000,
      );
      expect(above.isAchieved, isTrue);
      expect(above.remainingMl, 0);
      expect(above.exceededMl, 450);

      final unset = HydrationGoalProgress.calculate(
        consumedMl: 1200,
        targetMl: null,
      );
      expect(unset.isAchieved, isFalse);
      expect(unset.remainingMl, isNull);
      expect(unset.exceededMl, isNull);

      final date = DateTime.utc(2026, 12, 25);
      final dailyUnset = HydrationDailyAnalytics(
        date: date,
        totalMl: 1000,
        entryCount: 2,
        goalMl: null,
      );
      expect(dailyUnset.goalAchieved, isNull);

      // Defensively guards invalid non-positive goal against false true verdicts.
      final dailyInvalidGoal = HydrationDailyAnalytics(
        date: date,
        totalMl: 0,
        entryCount: 1,
        goalMl: 0,
      );
      expect(dailyInvalidGoal.goalAchieved, isFalse);

      final dailyMet = HydrationDailyAnalytics(
        date: date,
        totalMl: 2300,
        entryCount: 4,
        goalMl: 2000,
      );
      expect(dailyMet.goalAchieved, isTrue);
      expect(dailyMet.remainingMl, 0);
      expect(dailyMet.exceededMl, 300);
    });

    test('HomeDashboardWeeklySummary.hydrationGoalAchievedDays matches canonical evaluator and preserves Steps', () {
      final start = DateTime.utc(2026, 12, 21);
      final end = DateTime.utc(2026, 12, 25);
      final summary = HomeDashboardWeeklySummary(
        from: start,
        through: end,
        hydrationGoalMl: 2000,
        stepsGoal: 8000,
        days: [
          HomeDashboardWeeklyDay(date: start, hydrationMl: null, steps: null),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 1)),
            hydrationMl: 0,
            steps: 0,
          ),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 2)),
            hydrationMl: 1999,
            steps: 7999,
          ),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 3)),
            hydrationMl: 2000,
            steps: 8000,
          ),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 4)),
            hydrationMl: 2500,
            steps: 9500,
          ),
        ],
      );

      expect(summary.hydrationGoalAchievedDays, 2);
      expect(summary.stepsGoalAchievedDays, 2);

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 5,
      ).consistencyMatrix;
      final stepsRow = matrix.rows.firstWhere(
        (r) => r.kind == WeeklyConsistencyRowKind.steps,
      );
      expect(stepsRow.cells.map((c) => c.status).toList(), [
        WeeklyConsistencyStatus.notRecorded,
        WeeklyConsistencyStatus.belowTarget,
        WeeklyConsistencyStatus.belowTarget,
        WeeklyConsistencyStatus.goalMet,
        WeeklyConsistencyStatus.goalMet,
      ]);
    });
  });
}
