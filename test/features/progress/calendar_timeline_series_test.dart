import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/progress/domain/calendar_timeline_series.dart';
import 'package:fittrack/features/progress/domain/cardio_trend_series.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/domain/weekly_progress_analytics.dart';
import 'package:fittrack/features/workouts/domain/workout_analytics.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
const _sessionA = '123e4567-e89b-42d3-a456-426614174010';
const _sessionB = '123e4567-e89b-42d3-a456-426614174011';
const _rowA = '123e4567-e89b-42d3-a456-426614174020';
const _rowB = '123e4567-e89b-42d3-a456-426614174021';
const _setA = '123e4567-e89b-42d3-a456-426614174030';
const _setB = '123e4567-e89b-42d3-a456-426614174031';
const _cardioA = '123e4567-e89b-42d3-a456-426614174040';

void main() {
  group('CalendarTimelineSeries', () {
    test(
      '7-day and 30-day ranges use daily buckets preserving missing gaps',
      () {
        final today = DateTime(2026, 6, 10);
        final series7 = CalendarTimelineSeries.build(
          observations: [
            (date: DateTime(2026, 6, 4), value: 1000),
            (date: DateTime(2026, 6, 8), value: 0),
            (date: DateTime(2026, 6, 10), value: 500),
          ],
          range: ProgressAnalyticsRange.sevenDays,
          now: today,
          mode: TimelineBucketMode.average,
        );

        expect(series7.aggregation, TimelineAggregation.daily);
        expect(series7.buckets, hasLength(7));
        expect(series7.recordedBucketCount, 3);
        expect(series7.missingBucketCount, 4);
        expect(series7.buckets.first.value, 1000);
        expect(series7.buckets[1].value, isNull);
        expect(series7.buckets[1].hasData, isFalse);
        expect(series7.buckets[1].isExplicitZero, isFalse);
        expect(series7.buckets[4].value, 0);
        expect(series7.buckets[4].hasData, isTrue);
        expect(series7.buckets[4].isExplicitZero, isTrue);
        expect(series7.buckets.last.value, 500);

        final series30 = CalendarTimelineSeries.build(
          observations: [
            (date: DateTime(2026, 5, 12), value: 300),
            (date: DateTime(2026, 6, 10), value: 700),
          ],
          range: ProgressAnalyticsRange.thirtyDays,
          now: today,
          mode: TimelineBucketMode.sum,
        );
        expect(series30.aggregation, TimelineAggregation.daily);
        expect(series30.buckets, hasLength(30));
        expect(series30.recordedBucketCount, 2);
        expect(series30.missingBucketCount, 28);
      },
    );

    test('90-day range aggregates into Monday-aligned weekly buckets', () {
      final today = DateTime(2026, 6, 14);
      final series = CalendarTimelineSeries.build(
        observations: [
          (date: DateTime(2026, 6, 9), value: 2000),
          (date: DateTime(2026, 6, 11), value: 4000),
          (date: DateTime(2026, 5, 1), value: 5000),
        ],
        range: ProgressAnalyticsRange.ninetyDays,
        now: today,
        mode: TimelineBucketMode.average,
      );

      expect(series.aggregation, TimelineAggregation.weekly);
      expect(series.weekSpan, 1);
      expect(series.buckets.length, greaterThanOrEqualTo(13));
      expect(series.recordedBucketCount, 2);
      expect(series.buckets.last.value, 3000);
      expect(series.buckets.last.recordedCount, 2);
      expect(
        series.buckets.where((b) => !b.hasData).length,
        series.missingBucketCount,
      );
    });

    test('all-history widens weekSpan instead of silently truncating to 30 entries', () {
      final today = DateTime(2026, 12, 20);
      final observations = List.generate(
        80,
        (i) => (
          date: DateTime(2024, 1, 1).add(Duration(days: i * 12)),
          value: (i + 1) * 100.0,
        ),
      );
      final series = CalendarTimelineSeries.build(
        observations: observations,
        range: ProgressAnalyticsRange.allHistory,
        now: today,
        mode: TimelineBucketMode.sum,
        maxWeeklyBuckets: 52,
      );

      expect(series.aggregation, TimelineAggregation.weekly);
      expect(series.weekSpan, greaterThan(1));
      expect(series.buckets.length, lessThanOrEqualTo(52));
      expect(series.start, DateTime.utc(2024, 1, 1));
      expect(series.end, DateTime.utc(2026, 12, 20));
      expect(series.hasAnyData, isTrue);
    });

    test('sum mode combines multiple observations in the same bucket', () {
      final today = DateTime(2026, 6, 10);
      final series = CalendarTimelineSeries.build(
        observations: [
          (date: DateTime(2026, 6, 10), value: 1200),
          (date: DateTime(2026, 6, 10), value: 800),
        ],
        range: ProgressAnalyticsRange.sevenDays,
        now: today,
        mode: TimelineBucketMode.sum,
      );
      expect(series.buckets.last.value, 2000);
      expect(series.buckets.last.recordedCount, 2);
      expect(series.isSingleObservation, isTrue);
    });

    test('CalendarTimelineAxis generates unique ticks across integer and decimal scales', () {
      final intAxis = CalendarTimelineAxis.fromMaximum(0, integer: true);
      expect(intAxis.labels.toSet(), hasLength(intAxis.labels.length));
      expect(intAxis.max, 4);

      final smallAxis = CalendarTimelineAxis.fromMaximum(0.25);
      expect(smallAxis.labels.toSet(), hasLength(smallAxis.labels.length));
      expect(smallAxis.max, greaterThanOrEqualTo(0.25));
    });
  });

  group('CardioTrendSeries sparse data', () {
    test('hasAnyData is false for 0 sessions and true for 1 session', () {
      final empty = CardioTrendSeries.calculate(const []);
      expect(empty.hasAnyData, isFalse);
      expect(empty.activities, isEmpty);

      final single = CardioTrendSeries.calculate([
        CardioActivity(
          id: _cardioA,
          ownerUserId: _owner,
          activityType: CardioActivityType.running,
          activityAt: DateTime.utc(2026, 6, 10, 8, 30),
          durationSeconds: 1800,
          distanceKm: 5.0,
          caloriesBurnedKcal: 350,
          createdAt: DateTime.utc(2026, 6, 10, 9),
          updatedAt: DateTime.utc(2026, 6, 10, 9),
        ),
      ]);
      expect(single.hasAnyData, isTrue);
      expect(single.activities, hasLength(1));
      expect(single.durationSeconds, hasLength(1));
      expect(single.distanceKm, hasLength(1));
      expect(single.activitiesWithDistance, 1);
    });
  });

  group('WorkoutAnalyticsSummary non-zero-filled series', () {
    test('sessionFrequency and weightedVolume omit rest days while preserving legacy series', () {
      final day1 = DateTime.utc(2026, 6, 8, 10);
      final day3 = DateTime.utc(2026, 6, 10, 10);
      final session1 = WorkoutSession(
        id: _sessionA,
        ownerId: _owner,
        name: 'Push',
        startedAt: day1,
        completedAt: day1.add(const Duration(minutes: 45)),
        status: WorkoutSessionStatus.completed,
      );
      final session2 = WorkoutSession(
        id: _sessionB,
        ownerId: _owner,
        name: 'Pull',
        startedAt: day3,
        completedAt: day3.add(const Duration(minutes: 40)),
        status: WorkoutSessionStatus.completed,
      );
      final records = [
        WorkoutAnalyticsRecord(
          session: session1,
          exercise: WorkoutSessionExercise(
            id: _rowA,
            sessionId: _sessionA,
            exercise: WorkoutExerciseReference(
              exerciseId: 'bench_press',
              isCustom: false,
            ),
            order: 1,
          ),
          set: WorkoutSet(
            id: _setA,
            ownerId: _owner,
            sessionExerciseId: _rowA,
            setNumber: 1,
            repetitions: 10,
            weightKg: 60,
            isCompleted: true,
            createdAt: day1,
            updatedAt: day1,
          ),
          categoryId: 'chest',
        ),
        WorkoutAnalyticsRecord(
          session: session2,
          exercise: WorkoutSessionExercise(
            id: _rowB,
            sessionId: _sessionB,
            exercise: WorkoutExerciseReference(
              exerciseId: 'barbell_row',
              isCustom: false,
            ),
            order: 1,
          ),
          set: WorkoutSet(
            id: _setB,
            ownerId: _owner,
            sessionExerciseId: _rowB,
            setNumber: 1,
            repetitions: 8,
            weightKg: 50,
            isCompleted: true,
            createdAt: day3,
            updatedAt: day3,
          ),
          categoryId: 'back',
        ),
      ];

      final summary = const WorkoutAnalyticsCalculator().calculate(
        records,
        periodStart: DateTime.utc(2026, 6, 4),
        periodEndExclusive: DateTime.utc(2026, 6, 11),
        allHistory: false,
      );
      expect(summary.sessionFrequency, hasLength(2));
      expect(summary.weightedVolume, hasLength(2));
      expect(summary.sessionFrequency.every((p) => p.value == 1), isTrue);
      expect(summary.weightedVolume.first.value, 600);
      expect(summary.weightedVolume.last.value, 400);
      // Legacy zero-filled frequency stays intact for backwards compatibility.
      expect(summary.frequency.length, greaterThan(2));
    });
  });

  group('WeeklyProgressAnalytics.consistencyMatrix', () {
    test('distinguishes goalMet, belowTarget, recorded, notRecorded, partial, and unavailable', () {
      final start = DateTime.utc(2026, 6, 8);
      final summary = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        stepsGoal: 8000,
        hydrationGoalMl: 2000,
        weightAvailable: false,
        hydrationPartial: true,
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            completedStrengthWorkouts: 1,
            nutritionEntries: 3,
            consumedCaloriesKcal: 2100,
            steps: 9000,
            hydrationMl: 2500,
          ),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 1)),
            completedStrengthWorkouts: 0,
            cardioActivities: 0,
            nutritionEntries: 0,
            steps: 4000,
            hydrationMl: null,
          ),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 2)),
            steps: null,
            hydrationMl: 1500,
          ),
          for (var i = 3; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 7,
      ).consistencyMatrix;

      expect(matrix.rows, hasLength(5));
      final training = matrix.rows.firstWhere(
        (r) => r.kind == WeeklyConsistencyRowKind.training,
      );
      final steps = matrix.rows.firstWhere(
        (r) => r.kind == WeeklyConsistencyRowKind.steps,
      );
      final hydration = matrix.rows.firstWhere(
        (r) => r.kind == WeeklyConsistencyRowKind.hydration,
      );
      final weight = matrix.rows.firstWhere(
        (r) => r.kind == WeeklyConsistencyRowKind.weight,
      );

      expect(training.cells[0].status, WeeklyConsistencyStatus.recorded);
      expect(training.cells[1].status, WeeklyConsistencyStatus.notRecorded);
      expect(training.summaryLabel, '1/7 logged');

      expect(steps.cells[0].status, WeeklyConsistencyStatus.goalMet);
      expect(steps.cells[1].status, WeeklyConsistencyStatus.belowTarget);
      expect(steps.cells[2].status, WeeklyConsistencyStatus.notRecorded);
      expect(steps.summaryLabel, '2/7 logged · 1 hit');

      expect(hydration.cells[0].status, WeeklyConsistencyStatus.goalMet);
      expect(hydration.cells[1].status, WeeklyConsistencyStatus.partial);
      expect(hydration.cells[2].status, WeeklyConsistencyStatus.belowTarget);
      expect(hydration.summaryLabel, '2/7 logged · 1 hit');

      expect(weight.available, isFalse);
      expect(
        weight.cells.every(
          (c) => c.status == WeeklyConsistencyStatus.unavailable,
        ),
        isTrue,
      );
      expect(weight.summaryLabel, 'Unavailable');
    });

    test('keeps consistent 5-day elapsed denominators and separates logging from goal hits', () {
      final start = DateTime.utc(2026, 12, 21);
      final end = start.add(const Duration(days: 4));
      final summary = HomeDashboardWeeklySummary(
        from: start,
        through: end,
        stepsGoal: 8000,
        hydrationGoalMl: 2000,
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            completedStrengthWorkouts: 1,
            nutritionEntries: 2,
            consumedCaloriesKcal: 1850,
            steps: 4500, // below target
            hydrationMl: 2200, // goal met
            weightMeasurements: 1,
            firstWeightKg: 72.0,
            latestWeightKg: 72.0,
            minimumWeightKg: 72.0,
            maximumWeightKg: 72.0,
          ),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 1)),
            weightMeasurements: 1,
            firstWeightKg: 71.8,
            latestWeightKg: 71.8,
            minimumWeightKg: 71.8,
            maximumWeightKg: 71.8,
          ),
          for (var i = 2; i < 5; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 5,
      ).consistencyMatrix;

      expect(matrix.rows, hasLength(5));
      for (final row in matrix.rows) {
        expect(row.cells, hasLength(5));
      }

      final byKind = {for (final row in matrix.rows) row.kind: row};
      expect(
        byKind[WeeklyConsistencyRowKind.training]!.summaryLabel,
        '1/5 logged',
      );
      expect(
        byKind[WeeklyConsistencyRowKind.nutrition]!.summaryLabel,
        '1/5 logged',
      );
      expect(
        byKind[WeeklyConsistencyRowKind.steps]!.summaryLabel,
        '1/5 logged · 0 hit',
      );
      expect(
        byKind[WeeklyConsistencyRowKind.steps]!.cells
            .skip(1)
            .every((c) => c.status == WeeklyConsistencyStatus.notRecorded),
        isTrue,
      );
      expect(
        byKind[WeeklyConsistencyRowKind.hydration]!.summaryLabel,
        '1/5 logged · 1 hit',
      );
      expect(
        byKind[WeeklyConsistencyRowKind.hydration]!.summaryLabel,
        isNot('1/1 hit'),
      );
      expect(
        byKind[WeeklyConsistencyRowKind.weight]!.summaryLabel,
        '2/5 logged',
      );
    });

    test(
      'reports mixed goal-met and below-target counts over elapsed days',
      () {
        final start = DateTime.utc(2026, 12, 21);
        final end = start.add(const Duration(days: 4));
        final summary = HomeDashboardWeeklySummary(
          from: start,
          through: end,
          stepsGoal: 8000,
          hydrationGoalMl: 2000,
          days: [
            HomeDashboardWeeklyDay(date: start, steps: 9500, hydrationMl: 2000),
            HomeDashboardWeeklyDay(
              date: start.add(const Duration(days: 1)),
              steps: 8000,
              hydrationMl: 1500,
            ),
            HomeDashboardWeeklyDay(
              date: start.add(const Duration(days: 2)),
              steps: 5200,
              hydrationMl: 2400,
            ),
            HomeDashboardWeeklyDay(date: start.add(const Duration(days: 3))),
            HomeDashboardWeeklyDay(date: start.add(const Duration(days: 4))),
          ],
        );

        final matrix = WeeklyProgressAnalytics(
          current: summary,
          previous: null,
          comparisonDayCount: 5,
        ).consistencyMatrix;

        final steps = matrix.rows.firstWhere(
          (r) => r.kind == WeeklyConsistencyRowKind.steps,
        );
        final hydration = matrix.rows.firstWhere(
          (r) => r.kind == WeeklyConsistencyRowKind.hydration,
        );

        expect(steps.recordedDays, 3);
        expect(steps.goalMetDays, 2);
        expect(steps.evaluableGoalDays, 3);
        expect(steps.summaryLabel, '3/5 logged · 2 hit');
        expect(
          steps.cells
              .skip(3)
              .every((c) => c.status == WeeklyConsistencyStatus.notRecorded),
          isTrue,
        );

        expect(hydration.recordedDays, 3);
        expect(hydration.goalMetDays, 2);
        expect(hydration.evaluableGoalDays, 3);
        expect(hydration.summaryLabel, '3/5 logged · 2 hit');
      },
    );

    test('never emits 0/0 when zero days are logged or cell list is empty', () {
      final start = DateTime.utc(2026, 12, 21);
      final end = start.add(const Duration(days: 4));
      final summary = HomeDashboardWeeklySummary(
        from: start,
        through: end,
        stepsGoal: 8000,
        hydrationGoalMl: 2000,
        days: [
          for (var i = 0; i < 5; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 5,
      ).consistencyMatrix;

      for (final row in matrix.rows) {
        expect(row.summaryLabel, '0/5 logged');
        expect(row.summaryLabel, isNot(contains('0/0')));
      }

      const emptyRow = WeeklyConsistencyRow(
        kind: WeeklyConsistencyRowKind.hydration,
        label: 'Hydration',
        semanticTitle: 'Daily hydration',
        unitLabel: 'ml',
        available: true,
        partial: false,
        targetValue: 2000,
        cells: [],
      );
      expect(emptyRow.summaryLabel, 'Not recorded');
      expect(emptyRow.summaryLabel, isNot(contains('0/0')));
    });

    test('preserves unavailable and partial states in summaryLabel', () {
      final start = DateTime.utc(2026, 12, 21);
      final end = start.add(const Duration(days: 4));
      final summary = HomeDashboardWeeklySummary(
        from: start,
        through: end,
        hydrationGoalMl: 2000,
        hydrationPartial: true,
        stepsAvailable: false,
        stepsGoal: 8000,
        days: [
          HomeDashboardWeeklyDay(date: start, hydrationMl: 2100),
          for (var i = 1; i < 5; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 5,
      ).consistencyMatrix;

      final hydration = matrix.rows.firstWhere(
        (r) => r.kind == WeeklyConsistencyRowKind.hydration,
      );
      final steps = matrix.rows.firstWhere(
        (r) => r.kind == WeeklyConsistencyRowKind.steps,
      );

      expect(hydration.partial, isTrue);
      expect(hydration.partialNotice, isNotNull);
      expect(hydration.summaryLabel, '1/5 logged · 1 hit');
      expect(
        hydration.cells
            .skip(1)
            .every((c) => c.status == WeeklyConsistencyStatus.partial),
        isTrue,
      );

      expect(steps.available, isFalse);
      expect(steps.summaryLabel, 'Unavailable');
    });
  });

  group('Workout frequency aggregation defaults and boundaries', () {
    test('defaultAggregationFor maps 7d and 30d to daily, 90d and allHistory to weekly', () {
      expect(
        CalendarTimelineSeries.defaultAggregationFor(
          ProgressAnalyticsRange.sevenDays,
        ),
        TimelineAggregation.daily,
      );
      expect(
        CalendarTimelineSeries.defaultAggregationFor(
          ProgressAnalyticsRange.thirtyDays,
        ),
        TimelineAggregation.daily,
      );
      expect(
        CalendarTimelineSeries.defaultAggregationFor(
          ProgressAnalyticsRange.ninetyDays,
        ),
        TimelineAggregation.weekly,
      );
      expect(
        CalendarTimelineSeries.defaultAggregationFor(
          ProgressAnalyticsRange.allHistory,
        ),
        TimelineAggregation.weekly,
      );
    });

    test(
      '30d stays daily while 90d and allHistory clamp partial boundary weeks',
      () {
        final now = DateTime(2026, 6, 25);
        final thirtyDay = CalendarTimelineSeries.build(
          observations: [
            (date: DateTime(2026, 5, 27), value: 1),
            (date: DateTime(2026, 6, 25), value: 2),
          ],
          range: ProgressAnalyticsRange.thirtyDays,
          mode: TimelineBucketMode.sum,
          now: now,
        );
        expect(thirtyDay.aggregation, TimelineAggregation.daily);
        expect(thirtyDay.buckets, hasLength(30));
        expect(thirtyDay.recordedBucketCount, 2);
        expect(thirtyDay.missingBucketCount, 28);

        final ninetyDay = CalendarTimelineSeries.build(
          observations: [
            (date: DateTime(2026, 3, 28), value: 1),
            (date: DateTime(2026, 6, 25), value: 3),
          ],
          range: ProgressAnalyticsRange.ninetyDays,
          mode: TimelineBucketMode.sum,
          now: now,
        );
        expect(ninetyDay.aggregation, TimelineAggregation.weekly);
        expect(ninetyDay.buckets.first.start, DateTime.utc(2026, 3, 28));
        expect(ninetyDay.buckets.last.end, DateTime.utc(2026, 6, 25));
        expect(ninetyDay.buckets.first.value, 1);
        expect(ninetyDay.buckets.last.value, 3);

        final allHistory = CalendarTimelineSeries.build(
          observations: [
            (date: DateTime(2026, 1, 8), value: 2),
            (date: DateTime(2026, 6, 25), value: 1),
          ],
          range: ProgressAnalyticsRange.allHistory,
          mode: TimelineBucketMode.sum,
          now: now,
        );
        expect(allHistory.aggregation, TimelineAggregation.weekly);
        expect(allHistory.buckets.first.start, DateTime.utc(2026, 1, 8));
        expect(allHistory.buckets.last.end, DateTime.utc(2026, 6, 25));
      },
    );
  });
}
