import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
final _audit = DateTime.utc(2026, 1, 1);

WeightRecord _weight(int id, DateTime date, double kg) => WeightRecord(
  id: '123e4567-e89b-42d3-a456-${id.toString().padLeft(12, '0')}',
  ownerUserId: _owner,
  weightKg: kg,
  measuredOn: date,
  createdAt: _audit,
  updatedAt: _audit,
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
      expect(summary.completedDays, 1);
      expect(summary.completionRate, .5);
      expect(summary.latest?.actual, 0);
      expect(summary.currentStreak, 0);
    });

    test('excludes future dates and deduplicates repeated daily records', () {
      final summary = DailyGoalCompletionAnalytics.calculate(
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
      expect(summary.completedDays, 1);
      expect(summary.latest?.actual, 10);
    });

    test('partial history retains counts but withholds rate and streaks', () {
      final summary = DailyGoalCompletionAnalytics.calculate(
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
      expect(summary.completedDays, 2);
      expect(summary.completionRate, isNull);
      expect(summary.currentStreak, isNull);
      expect(summary.bestStreak, isNull);
    });

    test('current and best streak count only consecutive recorded dates', () {
      final summary = DailyGoalCompletionAnalytics.calculate(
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
        target: null,
        observations: [DailyGoalObservation(date: today, actual: 0)],
        from: from,
        through: today,
        now: today,
      );
      expect(summary.eligibleDays, 1);
      expect(summary.completedDays, isNull);
      expect(summary.completionRate, isNull);
    });

    test('missing current date leaves current streak unestablished', () {
      final summary = DailyGoalCompletionAnalytics.calculate(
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
      },
    );
  });
}
