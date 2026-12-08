import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174099';
var _nextId = 0;

DailyStepRecord _record(String day, int count) => DailyStepRecord(
  id: '123e4567-e89b-42d3-a456-426614174${(_nextId++).toString().padLeft(3, '0')}',
  ownerUserId: _owner,
  calendarDate: DateTime.parse(day),
  stepCount: count,
  source: StepRecordingSource.manual,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

void main() {
  test('uses only inclusive range records and treats saved zero as a day', () {
    final summary = DailyStepsAnalytics.calculate(
      records: [
        _record('2026-11-30', 9000),
        _record('2026-12-01', 0),
        _record('2026-12-03', 8000),
        _record('2026-12-04', 6000),
      ],
      from: DateTime(2026, 12, 1),
      through: DateTime(2026, 12, 3),
      dailyGoal: 7000,
    );

    expect(summary.totalSteps, 8000);
    expect(summary.recordedDays, 2);
    expect(summary.averageStepsPerRecordedDay, 4000);
    expect(summary.highestRecord?.stepCount, 8000);
    expect(summary.highestRecord?.calendarDate, DateTime.utc(2026, 12, 3));
    expect(summary.goalAchievedDays, 1);
  });

  test('empty history and absent goal remain explicit nullable states', () {
    final summary = DailyStepsAnalytics.calculate(
      records: const [],
      from: DateTime.utc(2026, 1, 1),
      through: DateTime.utc(2026, 1, 7),
    );
    expect(summary.totalSteps, 0);
    expect(summary.recordedDays, 0);
    expect(summary.averageStepsPerRecordedDay, isNull);
    expect(summary.highestRecord, isNull);
    expect(summary.goalAchievedDays, isNull);
  });

  test('goal with empty history reports zero goal-achieved recorded days', () {
    final summary = DailyStepsAnalytics.calculate(
      records: const [],
      from: DateTime.utc(2026, 1, 1),
      through: DateTime.utc(2026, 1, 7),
      dailyGoal: 100,
    );
    expect(summary.goalAchievedDays, 0);
  });

  test('merges bounded pages without treating missing dates as zeroes', () {
    final first = DailyStepsAnalytics.calculate(
      records: [_record('2026-12-03', 0)],
      from: DateTime.utc(2026, 12, 1),
      through: DateTime.utc(2026, 12, 5),
      dailyGoal: 500,
    );
    final second = DailyStepsAnalytics.calculate(
      records: [_record('2026-12-01', 1000)],
      from: DateTime.utc(2026, 12, 1),
      through: DateTime.utc(2026, 12, 5),
      dailyGoal: 500,
    );
    final merged = first.merge(second);
    expect(merged.totalSteps, 1000);
    expect(merged.recordedDays, 2);
    expect(merged.averageStepsPerRecordedDay, 500);
    expect(merged.highestRecord?.calendarDate, DateTime.utc(2026, 12, 1));
    expect(merged.goalAchievedDays, 1);
  });

  test('rejects invalid ranges and goals', () {
    expect(
      () => DailyStepsAnalytics.calculate(
        records: const [],
        from: DateTime.utc(2026, 2, 1),
        through: DateTime.utc(2026, 1, 1),
      ),
      throwsArgumentError,
    );
    expect(
      () => DailyStepsAnalytics.calculate(
        records: const [],
        from: DateTime.utc(2026, 1, 1),
        through: DateTime.utc(2026, 1, 1),
        dailyGoal: 0,
      ),
      throwsArgumentError,
    );
  });
}
