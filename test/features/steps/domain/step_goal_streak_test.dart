import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_goal_history_entry.dart';
import 'package:fittrack/features/steps/domain/step_goal_streak.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174011';
final _baseTime = DateTime.utc(2026, 12, 1, 12);

DailyStepRecord _record(DateTime date, int steps, {int suffix = 100}) {
  final idSuffix = suffix.toString().padLeft(3, '0');
  return DailyStepRecord(
    id: '123e4567-e89b-42d3-a456-426614174$idSuffix',
    ownerUserId: _owner,
    calendarDate: date,
    stepCount: steps,
    source: StepRecordingSource.device,
    createdAt: _baseTime,
    updatedAt: _baseTime,
  );
}

StepGoalHistoryEntry _history(
  DateTime effectiveDate,
  int target, {
  int suffix = 500,
}) {
  final idSuffix = suffix.toString().padLeft(3, '0');
  return StepGoalHistoryEntry(
    id: '123e4567-e89b-42d3-a456-426614174$idSuffix',
    ownerUserId: _owner,
    effectiveDate: effectiveDate,
    dailyTarget: target,
    createdAt: _baseTime,
    updatedAt: _baseTime,
  );
}

StepGoal _goal(int target) => StepGoal(
  userId: _owner,
  dailyTarget: target,
  createdAt: _baseTime,
  updatedAt: _baseTime,
);

void main() {
  final today = DateTime(2026, 12, 28);
  final yesterday = DateTime(2026, 12, 27);
  final twoDaysAgo = DateTime(2026, 12, 26);

  test('uses dynamic 8,000-step goal and does not complete at 6,000', () {
    final history = [_history(DateTime(2026, 12, 1), 8000)];
    final below = StepGoalStreakCalculator.calculate(
      records: [_record(yesterday, 6500, suffix: 101)],
      goalHistory: history,
      currentGoal: _goal(8000),
      todayOverride: today,
      liveTodaySteps: 6000,
    );
    expect(below.todayGoal, 8000);
    expect(below.todayCompleted, isFalse);
    expect(below.todayRemainingSteps, 2000);
    expect(below.currentStreak, 0);
    expect(below.status, StepGoalStreakStatus.broken);

    final reached = StepGoalStreakCalculator.calculate(
      records: [_record(yesterday, 8000, suffix: 102)],
      goalHistory: history,
      currentGoal: _goal(8000),
      todayOverride: today,
      liveTodaySteps: 8000,
    );
    expect(reached.todayCompleted, isTrue);
    expect(reached.currentStreak, 2);
    expect(reached.longestStreak, 2);
    expect(reached.status, StepGoalStreakStatus.completedToday);
  });

  test('returns noGoal when no current goal or goal history exists', () {
    final result = StepGoalStreakCalculator.calculate(
      records: [_record(today, 9500, suffix: 103)],
      goalHistory: const [],
      currentGoal: null,
      todayOverride: today,
      liveTodaySteps: 9500,
    );
    expect(result.status, StepGoalStreakStatus.noGoal);
    expect(result.currentStreak, isNull);
    expect(result.longestStreak, isNull);
    expect(result.todayGoal, isNull);
    expect(result.hasApproximateGoalBoundary, isFalse);
  });

  test('preserves active streak from yesterday while today is in progress', () {
    final history = [_history(DateTime(2026, 12, 1), 7500)];
    final result = StepGoalStreakCalculator.calculate(
      records: [
        _record(twoDaysAgo, 7600, suffix: 104),
        _record(yesterday, 8200, suffix: 105),
      ],
      goalHistory: history,
      currentGoal: _goal(7500),
      todayOverride: today,
      liveTodaySteps: 2100,
    );
    expect(result.status, StepGoalStreakStatus.inProgressWithActiveStreak);
    expect(result.currentStreak, 2);
    expect(result.longestStreak, 2);
    expect(result.yesterdayCompleted, isTrue);
    expect(result.todayCompleted, isFalse);
  });

  test(
    'missing a day breaks current streak while preserving longest streak',
    () {
      final history = [_history(DateTime(2026, 12, 1), 5000)];
      final result = StepGoalStreakCalculator.calculate(
        records: [
          _record(DateTime(2026, 12, 20), 6000, suffix: 110),
          _record(DateTime(2026, 12, 21), 5500, suffix: 111),
          _record(DateTime(2026, 12, 22), 5100, suffix: 112),
          _record(DateTime(2026, 12, 23), 5200, suffix: 113),
          // Dec 24..27 missed or below target.
          _record(yesterday, 4900, suffix: 114),
        ],
        goalHistory: history,
        currentGoal: _goal(5000),
        todayOverride: today,
        liveTodaySteps: 1000,
      );
      expect(result.status, StepGoalStreakStatus.broken);
      expect(result.currentStreak, 0);
      expect(result.longestStreak, 4);
    },
  );

  test('evaluates past dates against effective goal in force on each date', () {
    final history = [
      _history(DateTime(2026, 12, 1), 7000, suffix: 501),
      _history(DateTime(2026, 12, 28), 10000, suffix: 502),
    ];
    final result = StepGoalStreakCalculator.calculate(
      records: [
        _record(twoDaysAgo, 7200, suffix: 120),
        _record(yesterday, 7500, suffix: 121),
      ],
      goalHistory: history,
      currentGoal: _goal(10000),
      todayOverride: today,
      liveTodaySteps:
          8500, // Below today's 10,000 goal, yet past 7,000 days stay valid.
    );
    expect(result.status, StepGoalStreakStatus.inProgressWithActiveStreak);
    expect(result.currentStreak, 2);
    expect(result.longestStreak, 2);
    expect(result.todayGoal, 10000);
    expect(result.todayCompleted, isFalse);
  });

  test('deduplicates repeated records for the same day', () {
    final history = [_history(DateTime(2026, 12, 1), 8000)];
    final result = StepGoalStreakCalculator.calculate(
      records: [
        _record(yesterday, 9000, suffix: 130),
        _record(yesterday, 9500, suffix: 131),
        _record(today, 8200, suffix: 132),
      ],
      goalHistory: history,
      currentGoal: _goal(8000),
      todayOverride: today,
      liveTodaySteps: 8400,
    );
    expect(result.completedDates.length, 2);
    expect(result.currentStreak, 2);
    expect(result.longestStreak, 2);
  });

  test('supports streaks longer than 30 days', () {
    final start = DateTime(2026, 11, 1);
    final end = start.add(const Duration(days: 44)); // 45 consecutive days
    final history = [_history(start, 9000)];
    final records = List<DailyStepRecord>.generate(
      45,
      (index) => _record(
        start.add(Duration(days: index)),
        9100 + index,
        suffix: 200 + index,
      ),
    );
    final result = StepGoalStreakCalculator.calculate(
      records: records,
      goalHistory: history,
      currentGoal: _goal(9000),
      todayOverride: end,
      liveTodaySteps: 9500,
    );
    expect(result.status, StepGoalStreakStatus.completedToday);
    expect(result.currentStreak, 45);
    expect(result.longestStreak, 45);
  });

  test('suppresses claiming a broken streak when history is unavailable or partial', () {
    final history = [_history(DateTime(2026, 12, 1), 8000)];
    final unavailable = StepGoalStreakCalculator.calculate(
      records: const [],
      goalHistory: history,
      currentGoal: _goal(8000),
      todayOverride: today,
      liveTodaySteps: 1000,
      historyUnavailable: true,
    );
    expect(unavailable.status, StepGoalStreakStatus.unavailable);
    expect(unavailable.currentStreak, isNull);
    expect(unavailable.isPartial, isTrue);

    final partial = StepGoalStreakCalculator.calculate(
      records: const [],
      goalHistory: history,
      currentGoal: _goal(8000),
      todayOverride: today,
      liveTodaySteps: 1000,
      isPartial: true,
    );
    expect(partial.status, StepGoalStreakStatus.unavailable);
    expect(partial.currentStreak, isNull);
    expect(partial.isPartial, isTrue);
  });

  test(
    'applies conservative backfill when current goal lacks history entries',
    () {
      final result = StepGoalStreakCalculator.calculate(
        records: [
          _record(twoDaysAgo, 20000, suffix: 140),
          _record(yesterday, 20000, suffix: 141),
        ],
        goalHistory: const [],
        currentGoal: _goal(8000),
        todayOverride: today,
        liveTodaySteps: 8500,
      );
      expect(result.hasApproximateGoalBoundary, isTrue);
      expect(result.todayCompleted, isTrue);
      // Past days must NOT be retroactively awarded without recorded history.
      expect(result.yesterdayCompleted, isFalse);
      expect(result.currentStreak, 1);
      expect(result.longestStreak, 1);
    },
  );
}
