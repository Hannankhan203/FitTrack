import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/nutrition/domain/daily_nutrition_summary.dart';
import 'package:fittrack/features/progress/domain/calendar_timeline_series.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/domain/weekly_progress_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Unified daily goal semantics cross-surface parity', () {
    const metrics = [
      DailyProgressGoalMetric.calories,
      DailyProgressGoalMetric.protein,
      DailyProgressGoalMetric.carbohydrates,
      DailyProgressGoalMetric.fat,
      DailyProgressGoalMetric.hydration,
    ];

    test(
      'all five metrics evaluate raw values identically across boundaries',
      () {
        const target = 2000.0;
        for (final metric in metrics) {
          expect(
            metric.evaluate(actual: 0, target: target),
            DailyProgressGoalStatus.notMet,
          );
          expect(
            metric.evaluate(actual: 1999.99, target: target),
            DailyProgressGoalStatus.notMet,
          );
          expect(
            metric.evaluate(
              actual: target - kGoalComparisonEpsilon * 0.5,
              target: target,
            ),
            DailyProgressGoalStatus.met,
          );
          expect(
            metric.evaluate(actual: target, target: target),
            DailyProgressGoalStatus.met,
          );
          expect(
            metric.evaluate(
              actual: target + kGoalComparisonEpsilon * 0.5,
              target: target,
            ),
            DailyProgressGoalStatus.met,
          );
          expect(
            metric.evaluate(actual: 2000.01, target: target),
            DailyProgressGoalStatus.met,
          );
          expect(
            metric.evaluate(actual: 100, target: null),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: 100, target: 0),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: 100, target: -1),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: -1, target: target),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: 0, target: kGoalComparisonEpsilon * 0.5),
            DailyProgressGoalStatus.notMet,
          );
          expect(
            metric.evaluate(actual: 100, target: double.nan),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: double.infinity, target: target),
            DailyProgressGoalStatus.unavailable,
          );
        }
      },
    );

    test('NutritionProgress matches DailyProgressGoalMetric and keeps over-target independent', () {
      for (final metric in metrics.where(
        (m) => m != DailyProgressGoalMetric.hydration,
      )) {
        final below = NutritionProgress(
          consumed: 1999.6,
          target: 2000,
          metric: metric,
        );
        expect(below.status, DailyProgressGoalStatus.notMet);
        expect(below.isComplete, isFalse);
        expect(below.isOverTarget, isFalse);
        expect(below.remaining, closeTo(0.4, 1e-9));

        final epsilonExact = NutritionProgress(
          consumed: 2000 - kGoalComparisonEpsilon * 0.5,
          target: 2000,
          metric: metric,
        );
        expect(epsilonExact.status, DailyProgressGoalStatus.met);
        expect(epsilonExact.isComplete, isTrue);
        expect(epsilonExact.isOverTarget, isFalse);
        expect(epsilonExact.remaining, 0.0);

        final above = NutritionProgress(
          consumed: 2000.4,
          target: 2000,
          metric: metric,
        );
        expect(above.status, DailyProgressGoalStatus.met);
        expect(above.isComplete, isTrue);
        expect(above.isOverTarget, isTrue);
        expect(above.remaining, 0.0);
      }
    });

    test('CalendarTimelineBucket honors kGoalComparisonEpsilon and separates missing vs zero', () {
      final start = DateTime.utc(2026, 12, 20);
      final end = DateTime.utc(2026, 12, 26);
      final series = CalendarTimelineSeries.build(
        observations: [
          (date: start, value: 0.0),
          (
            date: start.add(const Duration(days: 1)),
            value: 2000 - kGoalComparisonEpsilon * 0.5,
          ),
          (
            date: start.add(const Duration(days: 2)),
            value: 2000 + kGoalComparisonEpsilon * 0.5,
          ),
          (date: start.add(const Duration(days: 3)), value: 2000.2),
        ],
        range: ProgressAnalyticsRange.sevenDays,
        endDate: end,
        mode: TimelineBucketMode.average,
      );

      final zero = series.buckets[0];
      expect(zero.hasData, isTrue);
      expect(zero.isExplicitZero, isTrue);
      expect(zero.isAtOrAbove(2000), isFalse);
      expect(zero.isAbove(2000), isFalse);
      expect(zero.isAtOrAbove(kGoalComparisonEpsilon * 0.5), isFalse);
      expect(zero.isAtOrAbove(0), isFalse);

      final epsilonBelow = series.buckets[1];
      expect(epsilonBelow.isAtOrAbove(2000), isTrue);
      expect(epsilonBelow.isAbove(2000), isFalse);

      final epsilonAbove = series.buckets[2];
      expect(epsilonAbove.isAtOrAbove(2000), isTrue);
      expect(epsilonAbove.isAbove(2000), isFalse);

      final strictlyAbove = series.buckets[3];
      expect(strictlyAbove.isAtOrAbove(2000), isTrue);
      expect(strictlyAbove.isAbove(2000), isTrue);
      expect(strictlyAbove.isAtOrAbove(0), isFalse);
      expect(strictlyAbove.isAtOrAbove(-10), isFalse);
      expect(strictlyAbove.isAbove(0), isFalse);
      expect(strictlyAbove.isAbove(-10), isFalse);

      final missing = series.buckets[4];
      expect(missing.hasData, isFalse);
      expect(missing.isExplicitZero, isFalse);
      expect(missing.isAtOrAbove(2000), isFalse);
      expect(missing.isAbove(2000), isFalse);
    });

    test('WeeklyConsistencyMatrix hydration treats null and zero as notRecorded and preserves Steps behavior', () {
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
            hydrationMl: 2400,
            steps: 9000,
          ),
        ],
      );

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 5,
      ).consistencyMatrix;

      final hydrationRow = matrix.rows.firstWhere(
        (r) => r.kind == WeeklyConsistencyRowKind.hydration,
      );
      expect(hydrationRow.cells.map((c) => c.status).toList(), [
        WeeklyConsistencyStatus.notRecorded,
        WeeklyConsistencyStatus.notRecorded,
        WeeklyConsistencyStatus.belowTarget,
        WeeklyConsistencyStatus.goalMet,
        WeeklyConsistencyStatus.goalMet,
      ]);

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

    test('DailyGoalCompletionAnalytics keeps overTargetDays separate from completedDays', () {
      final today = DateTime.utc(2026, 12, 25);
      final analytics = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.calories,
        target: 2000,
        observations: [
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 3)),
            actual: 0,
          ),
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 2)),
            actual: 1999.9,
          ),
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 1)),
            actual: 2000,
          ),
          DailyGoalObservation(date: today, actual: 2000.4),
        ],
        from: today.subtract(const Duration(days: 6)),
        through: today,
        now: today,
      );

      expect(analytics.eligibleDays, 4);
      expect(analytics.unrecordedDays, 3);
      expect(analytics.completedDays, 2);
      expect(analytics.overTargetDays, 1);
      expect(analytics.exceededDays, 0);
      expect(analytics.withinLimitDays, 0);
    });
  });
}
