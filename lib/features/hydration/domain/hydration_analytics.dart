import '../../progress/domain/goal_completion_analytics.dart';
import 'hydration_entry.dart';
import 'hydration_values.dart';

/// Persisted intake totals for one date. A null goal means no achievement state.
final class HydrationDailyAnalytics {
  const HydrationDailyAnalytics({
    required this.date,
    required this.totalMl,
    required this.entryCount,
    required this.goalMl,
  });

  final DateTime date;
  final int totalMl;
  final int entryCount;
  final int? goalMl;

  bool? get goalAchieved => goalMl == null
      ? null
      : DailyProgressGoalMetric.hydration.isMet(
          actual: totalMl.toDouble(),
          target: goalMl!.toDouble(),
        );
  int? get remainingMl =>
      goalMl == null ? null : (goalMl! - totalMl).clamp(0, goalMl!);
  int? get exceededMl =>
      goalMl == null ? null : (totalMl - goalMl!).clamp(0, totalMl);
  double? get percentage => goalMl == null ? null : totalMl / goalMl! * 100;
  double? get visualProgress =>
      percentage == null ? null : (percentage! / 100).clamp(0.0, 1.0);
}

/// Period average is over days with persisted consumption; unrecorded dates
/// are excluded rather than interpreted as zero intake.
final class HydrationPeriodAnalytics {
  const HydrationPeriodAnalytics({
    required this.totalMl,
    required this.recordedDays,
    required this.averageMlPerRecordedDay,
    required this.goalAchievedDays,
    required this.bestDay,
    required this.days,
  });

  final int totalMl;
  final int recordedDays;
  final double? averageMlPerRecordedDay;
  final int? goalAchievedDays;
  final HydrationDailyAnalytics? bestDay;
  final List<HydrationDailyAnalytics> days;

  factory HydrationPeriodAnalytics.calculate({
    required Iterable<HydrationEntry> entries,
    required DateTime from,
    required DateTime through,
    int? dailyGoalMl,
  }) {
    final start = hydrationCalendarDate(from);
    final end = hydrationCalendarDate(through);
    if (start.isAfter(end)) throw ArgumentError('from must not follow through');
    if (dailyGoalMl != null &&
        (dailyGoalMl < 1 || dailyGoalMl > maxHydrationGoalMl)) {
      throw ArgumentError.value(dailyGoalMl, 'dailyGoalMl');
    }
    final grouped = <DateTime, Map<String, HydrationEntry>>{};
    final seenIds = <String>{};
    for (final entry in entries) {
      final date = entry.consumedDate;
      if (date.isBefore(start) || date.isAfter(end)) continue;
      if (!seenIds.add(entry.id)) continue;
      grouped.putIfAbsent(date, () => {})[entry.id] = entry;
    }
    final days = grouped.entries.map((group) {
      final values = group.value.values;
      return HydrationDailyAnalytics(
        date: group.key,
        totalMl: values.fold<int>(
          0,
          (sum, item) => addHydrationTotal(sum, item.amountMl),
        ),
        entryCount: values.length,
        goalMl: dailyGoalMl,
      );
    }).toList()..sort((a, b) => a.date.compareTo(b.date));
    final total = days.fold<int>(
      0,
      (sum, day) => addHydrationTotal(sum, day.totalMl),
    );
    HydrationDailyAnalytics? best;
    for (final day in days) {
      if (best == null || day.totalMl > best.totalMl) best = day;
    }
    return HydrationPeriodAnalytics(
      totalMl: total,
      recordedDays: days.length,
      averageMlPerRecordedDay: days.isEmpty ? null : total / days.length,
      goalAchievedDays: dailyGoalMl == null
          ? null
          : days.where((d) => d.goalAchieved!).length,
      bestDay: best,
      days: List.unmodifiable(days),
    );
  }
}
