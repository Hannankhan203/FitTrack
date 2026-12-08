import 'daily_step_record.dart';
import 'daily_steps_values.dart';

/// Daily-record statistics for a selected, inclusive calendar-date range.
/// Missing dates do not contribute to the recorded-day average.
final class DailyStepsAnalytics {
  const DailyStepsAnalytics({
    required this.totalSteps,
    required this.recordedDays,
    required this.averageStepsPerRecordedDay,
    required this.highestRecord,
    required this.goalAchievedDays,
  });

  final int totalSteps;
  final int recordedDays;
  final double? averageStepsPerRecordedDay;
  final DailyStepRecord? highestRecord;

  /// Null means no saved goal was available; zero means a goal exists and no
  /// recorded day in this range achieved it.
  final int? goalAchievedDays;

  factory DailyStepsAnalytics.calculate({
    required Iterable<DailyStepRecord> records,
    required DateTime from,
    required DateTime through,
    int? dailyGoal,
  }) {
    final start = stepsCalendarDate(from);
    final end = stepsCalendarDate(through);
    if (start.isAfter(end)) {
      throw ArgumentError.value(from, 'from', 'Must not follow through.');
    }
    if (dailyGoal != null && dailyGoal < 1) {
      throw ArgumentError.value(dailyGoal, 'dailyGoal', 'Must be positive.');
    }

    var total = 0;
    var count = 0;
    var achieved = 0;
    DailyStepRecord? highest;
    for (final record in records) {
      final date = stepsCalendarDate(record.calendarDate);
      if (date.isBefore(start) || date.isAfter(end)) continue;
      total += record.stepCount;
      count++;
      if (highest == null || record.stepCount > highest.stepCount) {
        highest = record;
      }
      if (dailyGoal != null && record.stepCount >= dailyGoal) achieved++;
    }

    return DailyStepsAnalytics(
      totalSteps: total,
      recordedDays: count,
      averageStepsPerRecordedDay: count == 0 ? null : total / count,
      highestRecord: highest,
      goalAchievedDays: dailyGoal == null ? null : achieved,
    );
  }

  /// Merges bounded pages without retaining all historical records in memory.
  DailyStepsAnalytics merge(DailyStepsAnalytics other) {
    if ((goalAchievedDays == null) != (other.goalAchievedDays == null)) {
      throw ArgumentError('Cannot merge summaries with different goal state.');
    }
    final total = totalSteps + other.totalSteps;
    final count = recordedDays + other.recordedDays;
    final first = highestRecord;
    final second = other.highestRecord;
    final highest = switch ((first, second)) {
      (null, null) => null,
      (final value?, null) => value,
      (null, final value?) => value,
      (final a?, final b?) => b.stepCount > a.stepCount ? b : a,
    };
    return DailyStepsAnalytics(
      totalSteps: total,
      recordedDays: count,
      averageStepsPerRecordedDay: count == 0 ? null : total / count,
      highestRecord: highest,
      goalAchievedDays: goalAchievedDays == null
          ? null
          : goalAchievedDays! + other.goalAchievedDays!,
    );
  }
}
