import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_goal_baseline.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
final _audit = DateTime.utc(2026, 1, 1);

WeightRecord _weight(int id, DateTime date, double kg, {DateTime? createdAt}) =>
    WeightRecord(
      id: '123e4567-e89b-42d3-a456-${id.toString().padLeft(12, '0')}',
      ownerUserId: _owner,
      weightKg: kg,
      measuredOn: date,
      createdAt: createdAt ?? _audit,
      updatedAt: createdAt ?? _audit,
    );

WeightGoal _goal(double target, DateTime createdOn) => WeightGoal(
  id: '123e4567-e89b-42d3-a456-426614174001',
  ownerUserId: _owner,
  targetWeightKg: target,
  goalCreatedOn: createdOn,
  createdAt: _audit,
  updatedAt: _audit,
);

void main() {
  group('daily goal completion analytics', () {
    final today = DateTime.utc(2026, 12, 10);
    final from = DateTime.utc(2026, 12, 1);

    test('uses recorded days as denominator and preserves a recorded zero', () {
      final summary = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.protein,
        target: 100,
        observations: [
          DailyGoalObservation(date: today, actual: 0),
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 1)),
            actual: 120,
          ),
          // Missing dates are absent and do not count as failures.
        ],
        from: from,
        through: today,
        now: today,
      );
      expect(summary.eligibleDays, 2);
      expect(summary.windowDays, 10);
      expect(summary.unrecordedDays, 8);
      expect(summary.completedDays, 1);
      expect(summary.completionRate, .5);
      expect(summary.loggingCoverage, .2);
      expect(summary.latest?.actual, 0);
      expect(summary.currentStreak, 0);
    });

    test('excludes future dates and deduplicates repeated daily records', () {
      final summary = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.protein,
        target: 10,
        observations: [
          DailyGoalObservation(date: today, actual: 10),
          DailyGoalObservation(date: today, actual: 2),
          DailyGoalObservation(
            date: today.add(const Duration(days: 1)),
            actual: 100,
          ),
        ],
        from: from,
        through: today.add(const Duration(days: 1)),
        now: today,
      );
      expect(summary.eligibleDays, 1);
      expect(summary.windowDays, 10);
      expect(summary.unrecordedDays, 9);
      expect(summary.completedDays, 1);
      expect(summary.loggingCoverage, .1);
      expect(summary.latest?.actual, 10);
    });

    test('partial history retains counts but withholds rate and streaks', () {
      final summary = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.protein,
        target: 100,
        observations: [
          DailyGoalObservation(date: today, actual: 120),
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 1)),
            actual: 100,
          ),
        ],
        from: from,
        through: today,
        now: today,
        isPartial: true,
      );
      expect(summary.eligibleDays, 2);
      expect(summary.windowDays, 10);
      expect(summary.unrecordedDays, 8);
      expect(summary.completedDays, 2);
      expect(summary.completionRate, isNull);
      expect(summary.loggingCoverage, isNull);
      expect(summary.currentStreak, isNull);
      expect(summary.bestStreak, isNull);
    });

    test('current and best streak count only consecutive recorded dates', () {
      final summary = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.protein,
        target: 100,
        observations: [
          DailyGoalObservation(date: today, actual: 120),
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 1)),
            actual: 110,
          ),
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 2)),
            actual: 0,
          ),
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 4)),
            actual: 120,
          ),
        ],
        from: from,
        through: today,
        now: today,
      );
      expect(summary.currentStreak, 2);
      expect(summary.bestStreak, 2);
    });

    test('an unconfigured goal is neither complete nor failed', () {
      final summary = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.calories,
        target: null,
        observations: [DailyGoalObservation(date: today, actual: 0)],
        from: from,
        through: today,
        now: today,
      );
      expect(summary.eligibleDays, 1);
      expect(summary.windowDays, 10);
      expect(summary.unrecordedDays, 9);
      expect(summary.loggingCoverage, .1);
      expect(summary.completedDays, isNull);
      expect(summary.completionRate, isNull);
    });

    test('missing current date leaves current streak unestablished', () {
      final summary = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.steps,
        target: 100,
        observations: [
          DailyGoalObservation(
            date: today.subtract(const Duration(days: 1)),
            actual: 100,
          ),
        ],
        from: from,
        through: today,
        now: today,
      );
      expect(summary.currentStreak, isNull);
      expect(summary.bestStreak, 1);
    });

    test(
      'all five nutrition metrics share actual >= target completion while preserving unavailable and precision rules',
      () {
        const nutritionMetrics = [
          DailyProgressGoalMetric.calories,
          DailyProgressGoalMetric.protein,
          DailyProgressGoalMetric.carbohydrates,
          DailyProgressGoalMetric.fat,
          DailyProgressGoalMetric.hydration,
        ];
        const expectedTable = <(double, DailyProgressGoalStatus, bool)>[
          (0, DailyProgressGoalStatus.notMet, false),
          (50, DailyProgressGoalStatus.notMet, false),
          (99.99, DailyProgressGoalStatus.notMet, false),
          (100, DailyProgressGoalStatus.met, true),
          (100.01, DailyProgressGoalStatus.met, true),
          (150, DailyProgressGoalStatus.met, true),
        ];

        for (final metric in nutritionMetrics) {
          expect(metric.isAtOrBelowTarget, isFalse, reason: metric.name);
          for (final (actual, expectedStatus, expectedMet) in expectedTable) {
            expect(
              metric.evaluate(actual: actual, target: 100),
              expectedStatus,
              reason: '${metric.name} actual=$actual vs 100',
            );
            expect(
              metric.isMet(actual: actual, target: 100),
              expectedMet,
              reason: '${metric.name} isMet actual=$actual vs 100',
            );
          }

          // Missing/invalid targets and invalid actuals stay unavailable, distinct from zero.
          expect(
            metric.evaluate(actual: 0, target: null),
            DailyProgressGoalStatus.unavailable,
            reason: '${metric.name} zero with null target',
          );
          expect(
            metric.evaluate(actual: 80, target: null),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: 80, target: 0),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: 80, target: -10),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: 80, target: double.nan),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: 80, target: double.infinity),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: -1, target: 100),
            DailyProgressGoalStatus.unavailable,
          );
          expect(
            metric.evaluate(actual: double.nan, target: 100),
            DailyProgressGoalStatus.unavailable,
          );
          expect(metric.isMet(actual: 80, target: null), isFalse);
          expect(metric.isMet(actual: 80, target: 0), isFalse);

          // Zero actual with any positive target (even tiny) is never met.
          expect(
            metric.evaluate(actual: 0, target: 1e-7),
            DailyProgressGoalStatus.notMet,
            reason: '${metric.name} zero vs tiny positive target',
          );

          // IEEE 754 drift still resolves exact sums cleanly without false negatives.
          expect(
            metric.evaluate(actual: 0.1 + 0.2, target: 0.3),
            DailyProgressGoalStatus.met,
            reason: metric.name,
          );
          expect(
            metric.evaluate(actual: 159.999999999, target: 160),
            DailyProgressGoalStatus.met,
            reason: metric.name,
          );

          final summary = DailyGoalCompletionAnalytics.calculate(
            metric: metric,
            target: 100,
            observations: [
              DailyGoalObservation(date: today, actual: 100),
              DailyGoalObservation(
                date: today.subtract(const Duration(days: 1)),
                actual: 90,
              ),
              DailyGoalObservation(
                date: today.subtract(const Duration(days: 2)),
                actual: 120,
              ),
              DailyGoalObservation(
                date: today.subtract(const Duration(days: 3)),
                actual: 0,
              ),
            ],
            from: from,
            through: today,
            now: today,
          );
          expect(summary.eligibleDays, 4, reason: metric.name);
          expect(summary.completedDays, 2, reason: metric.name);
          expect(summary.withinLimitDays, 0, reason: metric.name);
          expect(summary.exceededDays, 0, reason: metric.name);
          expect(summary.overTargetDays, 1, reason: metric.name);
          expect(summary.completionRate, .5, reason: metric.name);
          expect(summary.currentStreak, 1, reason: metric.name);
          expect(summary.bestStreak, 1, reason: metric.name);
        }
      },
    );

    test('steps retains minimum-target semantics unchanged', () {
      const metric = DailyProgressGoalMetric.steps;
      expect(metric.isAtOrBelowTarget, isFalse);
      expect(metric.evaluate(actual: 0, target: 10000), DailyProgressGoalStatus.notMet);
      expect(metric.evaluate(actual: 9999, target: 10000), DailyProgressGoalStatus.notMet);
      expect(metric.evaluate(actual: 10000, target: 10000), DailyProgressGoalStatus.met);
      expect(metric.evaluate(actual: 12500, target: 10000), DailyProgressGoalStatus.met);
      expect(metric.evaluate(actual: 5000, target: null), DailyProgressGoalStatus.unavailable);
      expect(metric.isMet(actual: 9999, target: 10000), isFalse);
      expect(metric.isMet(actual: 10000, target: 10000), isTrue);
      expect(metric.isMet(actual: 12500, target: 10000), isTrue);
    });

    test('single 611 / 1900 kcal day in 30-day window is not met', () {
      final thirtyDayFrom = today.subtract(const Duration(days: 29));
      final summary = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.calories,
        target: 1900,
        observations: [DailyGoalObservation(date: today, actual: 611)],
        from: thirtyDayFrom,
        through: today,
        now: today,
      );
      expect(summary.windowDays, 30);
      expect(summary.eligibleDays, 1);
      expect(summary.unrecordedDays, 29);
      expect(summary.completedDays, 0);
      expect(summary.withinLimitDays, 0);
      expect(summary.exceededDays, 0);
      expect(summary.overTargetDays, 0);
      expect(summary.completionRate, 0);
      expect(summary.loggingCoverage, closeTo(1 / 30, 1e-9));
      expect(summary.currentStreak, 0);
      expect(summary.bestStreak, 0);
    });

    test('separates recorded-day adherence from calendar-window logging coverage', () {
      final thirtyDayFrom = today.subtract(const Duration(days: 29));
      final observations = [
        for (var offset = 0; offset < 18; offset++)
          DailyGoalObservation(
            date: today.subtract(Duration(days: offset)),
            actual: offset < 12 ? 2000 : 2300,
          ),
      ];
      final summary = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.calories,
        target: 2000,
        observations: observations,
        from: thirtyDayFrom,
        through: today,
        now: today,
      );
      expect(summary.eligibleDays, 18);
      expect(summary.windowDays, 30);
      expect(summary.unrecordedDays, 12);
      expect(summary.completedDays, 18);
      expect(summary.withinLimitDays, 0);
      expect(summary.exceededDays, 0);
      expect(summary.overTargetDays, 6);
      expect(summary.completionRate, 1.0);
      expect(summary.loggingCoverage, closeTo(18 / 30, 1e-9));
    });

    test('handles unrecorded window, future-clipped window, and invalid targets', () {
      final empty = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.hydration,
        target: 2000,
        observations: const [],
        from: from,
        through: today,
        now: today,
      );
      expect(empty.eligibleDays, 0);
      expect(empty.windowDays, 10);
      expect(empty.unrecordedDays, 10);
      expect(empty.completedDays, 0);
      expect(empty.completionRate, isNull);
      expect(empty.loggingCoverage, 0);

      final futureOnly = DailyGoalCompletionAnalytics.calculate(
        metric: DailyProgressGoalMetric.steps,
        target: 8000,
        observations: [
          DailyGoalObservation(
            date: today.add(const Duration(days: 2)),
            actual: 10000,
          ),
        ],
        from: today.add(const Duration(days: 1)),
        through: today.add(const Duration(days: 5)),
        now: today,
      );
      expect(futureOnly.eligibleDays, 0);
      expect(futureOnly.windowDays, 0);
      expect(futureOnly.unrecordedDays, 0);
      expect(futureOnly.loggingCoverage, isNull);
      expect(futureOnly.completionRate, isNull);

      for (final badTarget in const [0.0, -50.0, double.nan, double.infinity]) {
        expect(
          () => DailyGoalCompletionAnalytics.calculate(
            metric: DailyProgressGoalMetric.calories,
            target: badTarget,
            observations: const [],
            from: from,
            through: today,
            now: today,
          ),
          throwsArgumentError,
        );
      }
    });

    test(
      'open all-history bounds omit fixed calendar denominator while preserving adherence and streaks',
      () {
        final summary = DailyGoalCompletionAnalytics.calculate(
          metric: DailyProgressGoalMetric.calories,
          target: 2000,
          observations: [
            DailyGoalObservation(date: DateTime.utc(2024, 1, 15), actual: 2000),
            DailyGoalObservation(
              date: today.subtract(const Duration(days: 1)),
              actual: 2150,
            ),
            DailyGoalObservation(date: today, actual: 2000),
            DailyGoalObservation(
              date: today.add(const Duration(days: 2)),
              actual: 1700,
            ),
          ],
          from: null,
          through: today.add(const Duration(days: 3)),
          now: today,
        );
        expect(summary.windowDays, isNull);
        expect(summary.unrecordedDays, isNull);
        expect(summary.loggingCoverage, isNull);
        expect(summary.eligibleDays, 3);
        expect(summary.completedDays, 3);
        expect(summary.withinLimitDays, 0);
        expect(summary.exceededDays, 0);
        expect(summary.overTargetDays, 1);
        expect(summary.completionRate, 1.0);
        expect(summary.latest?.date, today);
        expect(summary.latest?.actual, 2000);
        expect(summary.currentStreak, 2);
        expect(summary.bestStreak, 2);

        final empty = DailyGoalCompletionAnalytics.calculate(
          metric: DailyProgressGoalMetric.hydration,
          target: 2000,
          observations: const [],
          from: null,
          through: today,
          now: today,
        );
        expect(empty.windowDays, isNull);
        expect(empty.unrecordedDays, isNull);
        expect(empty.loggingCoverage, isNull);
        expect(empty.eligibleDays, 0);
        expect(empty.completedDays, 0);
        expect(empty.completionRate, isNull);
        expect(empty.currentStreak, isNull);
        expect(empty.bestStreak, isNull);
      },
    );
  });

  group('long-term weight goal tracking', () {
    final today = DateTime.utc(2026, 12, 10);
    final goalDate = today.subtract(const Duration(days: 3));

    test('uses first measurement on or after goal date for a loss goal', () {
      final summary = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(70, goalDate),
        records: [
          _weight(1, today.subtract(const Duration(days: 5)), 85),
          _weight(2, goalDate, 80),
          _weight(3, today, 75),
        ],
        now: today,
      );
      expect(summary.startingKg, 80);
      expect(summary.latestKg, 75);
      expect(summary.direction, WeightGoalDirection.loss);
      expect(summary.amountAchievedKg, 5);
      expect(summary.remainingKg, 5);
      expect(summary.progressFraction, .5);
      expect(summary.targetReached, isFalse);
    });

    test('preserves gain semantics and target crossing completion', () {
      final summary = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(90, goalDate),
        records: [_weight(1, goalDate, 80), _weight(2, today, 91)],
        now: today,
      );
      expect(summary.direction, WeightGoalDirection.gain);
      expect(summary.targetReached, isTrue);
      expect(summary.remainingKg, 0);
      expect(summary.progressFraction, 1);
    });

    test('does not invent direction or baseline when records are absent', () {
      final summary = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(70, goalDate),
        records: const [],
        now: today,
      );
      expect(summary.direction, WeightGoalDirection.undetermined);
      expect(summary.startingKg, isNull);
      expect(summary.latestKg, isNull);
      expect(summary.targetReached, isFalse);
    });

    test(
      'reports latest weight without treating an unset goal as a failure',
      () {
        final summary = WeightGoalTrackingAnalytics.calculate(
          goal: null,
          records: [_weight(1, today, 80)],
          now: today,
        );
        expect(summary.targetKg, isNull);
        expect(summary.latestRecordedKg, 80);
        expect(summary.targetReached, isFalse);
        expect(summary.progressFraction, isNull);
      },
    );

    test(
      'partial history with an unseen baseline does not invent progress',
      () {
        final summary = WeightGoalTrackingAnalytics.calculate(
          goal: _goal(70, today.subtract(const Duration(days: 30))),
          records: [_weight(1, today.subtract(const Duration(days: 1)), 75)],
          isPartial: true,
          now: today,
        );
        expect(summary.baselineUnavailable, isTrue);
        expect(summary.startingKg, isNull);
        expect(summary.progressFraction, isNull);
        expect(summary.remainingKg, isNull);
        expect(summary.targetReached, isFalse);
      },
    );

    test('partial history with unseen baseline does not mark latest target hit as verified', () {
      final summary = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(70, today.subtract(const Duration(days: 30))),
        records: [_weight(1, today, 70)],
        isPartial: true,
        now: today,
      );
      expect(summary.baselineUnavailable, isTrue);
      expect(summary.startingKg, isNull);
      expect(summary.latestKg, 70);
      expect(summary.latestRecordedKg, 70);
      expect(summary.amountAchievedKg, isNull);
      expect(summary.remainingKg, isNull);
      expect(summary.progressFraction, isNull);
      expect(summary.targetReached, isFalse);
    });

    test('tracks positive, negative, and zero movement for loss and gain', () {
      final lossAway = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(70, goalDate),
        records: [_weight(1, goalDate, 80), _weight(2, today, 82)],
        now: today,
      );
      expect(lossAway.direction, WeightGoalDirection.loss);
      expect(lossAway.amountAchievedKg, -2);
      expect(lossAway.remainingKg, 12);
      expect(lossAway.progressFraction, 0);
      expect(lossAway.targetReached, isFalse);

      final gainAway = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(80, goalDate),
        records: [_weight(1, goalDate, 70), _weight(2, today, 68)],
        now: today,
      );
      expect(gainAway.direction, WeightGoalDirection.gain);
      expect(gainAway.amountAchievedKg, -2);
      expect(gainAway.remainingKg, 12);
      expect(gainAway.progressFraction, 0);
      expect(gainAway.targetReached, isFalse);

      final noChange = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(70, goalDate),
        records: [_weight(1, goalDate, 80), _weight(2, today, 80)],
        now: today,
      );
      expect(noChange.direction, WeightGoalDirection.loss);
      expect(noChange.amountAchievedKg, 0);
      expect(noChange.remainingKg, 10);
      expect(noChange.progressFraction, 0);
      expect(noChange.targetReached, isFalse);
    });

    test('same-day measurements tie-break by createdAt before id', () {
      final earlierAudit = DateTime.utc(2026, 12, 7, 8);
      final laterAudit = DateTime.utc(2026, 12, 7, 20);
      final byCreatedAt = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(70, goalDate),
        records: [
          _weight(1, goalDate, 75, createdAt: laterAudit),
          _weight(20, goalDate, 80, createdAt: earlierAudit),
        ],
        now: today,
      );
      expect(byCreatedAt.startingKg, 80);
      expect(byCreatedAt.latestKg, 75);
      expect(byCreatedAt.latestRecordedKg, 75);
      expect(byCreatedAt.amountAchievedKg, 5);
      expect(byCreatedAt.remainingKg, 5);
      expect(byCreatedAt.progressFraction, .5);

      final sameCreatedAt = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(70, goalDate),
        records: [
          _weight(20, goalDate, 75, createdAt: earlierAudit),
          _weight(1, goalDate, 80, createdAt: earlierAudit),
        ],
        now: today,
      );
      expect(sameCreatedAt.startingKg, 80);
      expect(sameCreatedAt.latestKg, 75);
    });

    test('resolves baseline 96.7 -> 90.0 -> 80.0 with exact remaining and ~40.1% fraction', () {
      final summary = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(80, goalDate),
        records: [_weight(1, today, 90)],
        profileWeightKg: 96.7,
        now: today,
      );
      expect(summary.baselineUnavailable, isFalse);
      expect(summary.insufficientMeasurementHistory, isFalse);
      expect(
        summary.baselineSource,
        WeightGoalBaselineSource.profileCurrentWeight,
      );
      expect(
        summary.snapshotSource,
        WeightGoalStartingWeightSource.profileCurrentWeight,
      );
      expect(summary.startingKg, 96.7);
      expect(summary.latestKg, 90.0);
      expect(summary.latestRecordedKg, 90.0);
      expect(summary.direction, WeightGoalDirection.loss);
      expect(summary.amountAchievedKg, closeTo(6.7, 1e-9));
      expect(summary.remainingKg, closeTo(10.0, 1e-9));
      expect(summary.progressFraction, closeTo(6.7 / 16.7, 1e-9));
      expect(summary.targetReached, isFalse);
    });

    test('prioritizes persisted snapshot > weight_record <= goalDate > profile > fitness targets', () {
      final snapshotGoal = WeightGoal(
        id: '123e4567-e89b-42d3-a456-426614174001',
        ownerUserId: _owner,
        targetWeightKg: 80,
        goalCreatedOn: goalDate,
        startingWeightKg: 100,
        startingWeightSource: WeightGoalStartingWeightSource.weightRecord,
        createdAt: _audit,
        updatedAt: _audit,
      );
      final fromSnapshot = WeightGoalTrackingAnalytics.calculate(
        goal: snapshotGoal,
        records: [_weight(1, goalDate, 98), _weight(2, today, 90)],
        profileWeightKg: 96.7,
        fitnessTargetsWeightKg: 95.0,
        now: today,
      );
      expect(
        fromSnapshot.baselineSource,
        WeightGoalBaselineSource.goalSnapshot,
      );
      expect(fromSnapshot.startingKg, 100);
      expect(fromSnapshot.amountAchievedKg, 10);
      expect(fromSnapshot.progressFraction, 0.5);

      // Without snapshot, pre-goal weight_record <= goalDate overrides profile & targets.
      final fromPreGoalRecord = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(80, goalDate),
        records: [
          _weight(1, goalDate.subtract(const Duration(days: 2)), 98),
          _weight(2, today, 90),
        ],
        profileWeightKg: 96.7,
        fitnessTargetsWeightKg: 95.0,
        now: today,
      );
      expect(
        fromPreGoalRecord.baselineSource,
        WeightGoalBaselineSource.weightRecord,
      );
      expect(fromPreGoalRecord.startingKg, 98);
      expect(fromPreGoalRecord.amountAchievedKg, 8);
      expect(fromPreGoalRecord.progressFraction, closeTo(8 / 18, 1e-9));

      // Post-goal-only record must NOT replace profile weight as baseline.
      final fromProfile = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(80, goalDate),
        records: [_weight(1, today, 90)],
        profileWeightKg: 96.7,
        fitnessTargetsWeightKg: 95.0,
        now: today,
      );
      expect(
        fromProfile.baselineSource,
        WeightGoalBaselineSource.profileCurrentWeight,
      );
      expect(fromProfile.startingKg, 96.7);

      // Fitness targets fallback when profile weight is absent.
      final fromTargets = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(80, goalDate),
        records: [_weight(1, today, 90)],
        fitnessTargetsWeightKg: 95.0,
        now: today,
      );
      expect(
        fromTargets.baselineSource,
        WeightGoalBaselineSource.fitnessTargetsCurrentWeight,
      );
      expect(fromTargets.startingKg, 95.0);
      expect(fromTargets.amountAchievedKg, 5.0);
      expect(fromTargets.progressFraction, closeTo(5.0 / 15.0, 1e-9));
    });

    test(
      'never self-compares a single record and flags missing baseline cleanly',
      () {
        // Single record on goalDate with no snapshot/profile -> baseline exists
        // on that record, but history is insufficient (never self-compares).
        final singleOnGoal = WeightGoalTrackingAnalytics.calculate(
          goal: _goal(80, goalDate),
          records: [_weight(1, goalDate, 90)],
          profileWeightKg: 96.7,
          now: today,
        );
        expect(singleOnGoal.baselineUnavailable, isFalse);
        expect(singleOnGoal.insufficientMeasurementHistory, isTrue);
        expect(singleOnGoal.startingKg, 90);
        expect(singleOnGoal.amountAchievedKg, isNull);
        expect(singleOnGoal.remainingKg, isNull);
        expect(singleOnGoal.progressFraction, isNull);
        expect(singleOnGoal.targetReached, isFalse);

        // Single post-goal record with NO profile weight or snapshot -> baselineUnavailable.
        final singlePostGoalNoBaseline = WeightGoalTrackingAnalytics.calculate(
          goal: _goal(80, goalDate),
          records: [_weight(1, today, 90)],
          now: today,
        );
        expect(singlePostGoalNoBaseline.baselineUnavailable, isTrue);
        expect(singlePostGoalNoBaseline.startingKg, isNull);
        expect(singlePostGoalNoBaseline.amountAchievedKg, isNull);
        expect(singlePostGoalNoBaseline.remainingKg, isNull);
        expect(singlePostGoalNoBaseline.progressFraction, isNull);
        expect(singlePostGoalNoBaseline.targetReached, isFalse);

        // Snapshot or profile weight with ZERO logged measurements -> waiting for record.
        final profileNoRecords = WeightGoalTrackingAnalytics.calculate(
          goal: _goal(80, goalDate),
          records: const [],
          profileWeightKg: 96.7,
          now: today,
        );
        expect(profileNoRecords.baselineUnavailable, isFalse);
        expect(profileNoRecords.insufficientMeasurementHistory, isTrue);
        expect(profileNoRecords.startingKg, 96.7);
        expect(profileNoRecords.latestKg, isNull);
        expect(profileNoRecords.remainingKg, isNull);
        expect(profileNoRecords.progressFraction, isNull);

        // Zero measurements and no baseline at all -> baselineUnavailable.
        final emptyNoBaseline = WeightGoalTrackingAnalytics.calculate(
          goal: _goal(80, goalDate),
          records: const [],
          now: today,
        );
        expect(emptyNoBaseline.baselineUnavailable, isTrue);
        expect(emptyNoBaseline.startingKg, isNull);
        expect(emptyNoBaseline.progressFraction, isNull);
      },
    );

    test('evaluates equal start/latest, loss/gain target reached, and exceeded completion', () {
      // Verified equal: profile/snapshot start == latest recorded measurement.
      final equalVerified = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(80, goalDate),
        records: [_weight(1, today, 96.7)],
        profileWeightKg: 96.7,
        now: today,
      );
      expect(equalVerified.insufficientMeasurementHistory, isFalse);
      expect(equalVerified.amountAchievedKg, 0);
      expect(equalVerified.remainingKg, closeTo(16.7, 1e-9));
      expect(equalVerified.progressFraction, 0);
      expect(equalVerified.targetReached, isFalse);

      final lossReached = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(70, goalDate),
        records: [_weight(1, goalDate, 80), _weight(2, today, 69)],
        now: today,
      );
      expect(lossReached.direction, WeightGoalDirection.loss);
      expect(lossReached.targetReached, isTrue);
      expect(lossReached.remainingKg, 0);
      expect(lossReached.progressFraction, 1.0);

      final gainToward = WeightGoalTrackingAnalytics.calculate(
        goal: _goal(80, goalDate),
        records: [_weight(1, today, 75)],
        profileWeightKg: 70,
        now: today,
      );
      expect(gainToward.direction, WeightGoalDirection.gain);
      expect(gainToward.amountAchievedKg, 5);
      expect(gainToward.remainingKg, 5);
      expect(gainToward.progressFraction, 0.5);
      expect(gainToward.targetReached, isFalse);
    });

    test(
      'historyUnavailable suppresses baseline fallback and comparison metrics while preserving latestRecordedKg',
      () {
        final summary = WeightGoalTrackingAnalytics.calculate(
          goal: _goal(70, goalDate),
          records: [_weight(1, today, 75)],
          profileWeightKg: 82,
          fitnessTargetsWeightKg: 83,
          historyUnavailable: true,
          now: today,
        );
        expect(summary.historyUnavailable, isTrue);
        expect(summary.baselineUnavailable, isTrue);
        expect(summary.insufficientMeasurementHistory, isFalse);
        expect(summary.targetKg, 70);
        expect(summary.startingKg, isNull);
        expect(summary.latestKg, isNull);
        expect(summary.latestRecordedKg, 75);
        expect(summary.direction, WeightGoalDirection.undetermined);
        expect(summary.amountAchievedKg, isNull);
        expect(summary.remainingKg, isNull);
        expect(summary.progressFraction, isNull);
        expect(summary.targetReached, isFalse);
        expect(summary.baselineSource, isNull);
        expect(summary.snapshotSource, isNull);
        expect(summary.baselineRecordDate, isNull);
      },
    );
  });

  group('GoalCompletionRange', () {
    test('exposes only 7-day and 30-day ranges with 30-day maximum', () {
      expect(GoalCompletionRange.values, [
        GoalCompletionRange.sevenDays,
        GoalCompletionRange.thirtyDays,
      ]);
      expect(GoalCompletionRange.maxDays, 30);
      expect(GoalCompletionRange.sevenDays.label, '7 days');
      expect(GoalCompletionRange.sevenDays.dayCount, 7);
      expect(GoalCompletionRange.thirtyDays.label, '30 days');
      expect(GoalCompletionRange.thirtyDays.dayCount, 30);
    });

    test('calendarBounds produces exact inclusive 7-day and 30-day UTC-carrier windows', () {
      final now = DateTime(2026, 3, 1, 23, 59);
      final sevenDay = GoalCompletionRange.sevenDays.calendarBounds(now: now);
      expect(sevenDay.from, DateTime.utc(2026, 2, 23));
      expect(sevenDay.through, DateTime.utc(2026, 3, 1));
      expect(sevenDay.through.difference(sevenDay.from).inDays + 1, 7);

      final thirtyDay = GoalCompletionRange.thirtyDays.calendarBounds(now: now);
      expect(thirtyDay.from, DateTime.utc(2026, 1, 31));
      expect(thirtyDay.through, DateTime.utc(2026, 3, 1));
      expect(thirtyDay.through.difference(thirtyDay.from).inDays + 1, 30);
    });
  });
}
