import '../../weight/domain/weight_goal.dart';
import '../../weight/domain/weight_record.dart';

enum DailyProgressGoalMetric {
  calories('Calories', 'kcal'),
  protein('Protein', 'g'),
  carbohydrates('Carbohydrates', 'g'),
  fat('Fat', 'g'),
  hydration('Hydration', 'ml'),
  steps('Steps', 'steps');

  const DailyProgressGoalMetric(this.label, this.unit);
  final String label;
  final String unit;
}

/// One persisted daily aggregate. A row exists only when that feature recorded
/// data for the date; absence is never interpreted as a zero.
final class DailyGoalObservation {
  DailyGoalObservation({required DateTime date, required this.actual})
    : date = _calendarDate(date) {
    if (!actual.isFinite || actual < 0) {
      throw ArgumentError.value(actual, 'actual');
    }
  }

  final DateTime date;
  final double actual;
}

/// Completion counts use persisted, eligible dates as their denominator.
/// Partial input keeps known counts but suppresses claims that require a
/// complete history, including rates and streaks.
final class DailyGoalCompletionAnalytics {
  const DailyGoalCompletionAnalytics({
    required this.target,
    required this.eligibleDays,
    required this.completedDays,
    required this.completionRate,
    required this.latest,
    required this.currentStreak,
    required this.bestStreak,
    required this.isPartial,
  });

  factory DailyGoalCompletionAnalytics.calculate({
    required double? target,
    required Iterable<DailyGoalObservation> observations,
    required DateTime from,
    required DateTime through,
    bool isPartial = false,
    DateTime? now,
  }) {
    if (target != null && (!target.isFinite || target <= 0)) {
      throw ArgumentError.value(target, 'target');
    }
    final start = _calendarDate(from);
    final today = _calendarDate(now ?? DateTime.now());
    final requestedEnd = _calendarDate(through);
    if (start.isAfter(requestedEnd)) {
      throw ArgumentError('The goal completion range is invalid.');
    }
    final end = requestedEnd.isAfter(today) ? today : requestedEnd;
    final byDate = <DateTime, DailyGoalObservation>{};
    for (final observation in observations) {
      if (observation.date.isBefore(start) || observation.date.isAfter(end)) {
        continue;
      }
      byDate.putIfAbsent(observation.date, () => observation);
    }
    final days = byDate.values.toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final latest = days.isEmpty ? null : days.last;
    if (target == null) {
      return DailyGoalCompletionAnalytics(
        target: null,
        eligibleDays: days.length,
        completedDays: null,
        completionRate: null,
        latest: latest,
        currentStreak: null,
        bestStreak: null,
        isPartial: isPartial,
      );
    }

    final completed = days.where((day) => day.actual >= target).length;
    final rate = !isPartial && days.isNotEmpty ? completed / days.length : null;
    int? bestStreak;
    int? currentStreak;
    if (!isPartial && days.isNotEmpty) {
      var run = 0;
      var best = 0;
      DateTime? previousDate;
      for (final day in days) {
        final isConsecutive =
            previousDate == null ||
            day.date.difference(previousDate).inDays == 1;
        if (day.actual >= target && isConsecutive) {
          run++;
        } else if (day.actual >= target) {
          run = 1;
        } else {
          run = 0;
        }
        if (run > best) best = run;
        previousDate = day.date;
      }
      bestStreak = best;
      if (latest!.date == today) {
        var trailing = 0;
        if (latest.actual >= target) {
          for (var index = days.length - 1; index >= 0; index--) {
            final day = days[index];
            if (day.actual < target) break;
            if (index < days.length - 1 &&
                days[index + 1].date.difference(day.date).inDays != 1) {
              break;
            }
            trailing++;
          }
        }
        currentStreak = trailing;
      }
    }
    return DailyGoalCompletionAnalytics(
      target: target,
      eligibleDays: days.length,
      completedDays: completed,
      completionRate: rate,
      latest: latest,
      currentStreak: currentStreak,
      bestStreak: bestStreak,
      isPartial: isPartial,
    );
  }

  final double? target;
  final int eligibleDays;
  final int? completedDays;
  final double? completionRate;
  final DailyGoalObservation? latest;
  final int? currentStreak;
  final int? bestStreak;
  final bool isPartial;
}

enum WeightGoalDirection { gain, loss, undetermined }

/// Long-term goal progress is based on the first saved measurement on or
/// after the configured goal date and the latest saved measurement.
final class WeightGoalTrackingAnalytics {
  const WeightGoalTrackingAnalytics({
    required this.targetKg,
    required this.startingKg,
    required this.latestKg,
    required this.latestRecordedKg,
    required this.direction,
    required this.amountAchievedKg,
    required this.remainingKg,
    required this.progressFraction,
    required this.targetReached,
    required this.baselineUnavailable,
    required this.isPartial,
  });

  factory WeightGoalTrackingAnalytics.calculate({
    required WeightGoal? goal,
    required Iterable<WeightRecord> records,
    bool isPartial = false,
    DateTime? now,
  }) {
    final today = _calendarDate(now ?? DateTime.now());
    if (goal == null) {
      final latest =
          records.where((record) => !record.measuredOn.isAfter(today)).toList()
            ..sort(_compareWeightChronological);
      return WeightGoalTrackingAnalytics(
        targetKg: null,
        startingKg: null,
        latestKg: latest.isEmpty ? null : latest.last.weightKg,
        latestRecordedKg: latest.isEmpty ? null : latest.last.weightKg,
        direction: WeightGoalDirection.undetermined,
        amountAchievedKg: null,
        remainingKg: null,
        progressFraction: null,
        targetReached: false,
        baselineUnavailable: false,
        isPartial: isPartial,
      );
    }
    final unique = <String, WeightRecord>{};
    for (final record in records) {
      if (!record.measuredOn.isAfter(today)) {
        unique.putIfAbsent(record.id, () => record);
      }
    }
    final all = unique.values.toList()..sort(_compareWeightChronological);
    final goalDate = _calendarDate(goal.goalCreatedOn);
    final baselineUnknown =
        isPartial && (all.isEmpty || all.first.measuredOn.isAfter(goalDate));
    final goalRecords = all
        .where((record) => !record.measuredOn.isBefore(goalDate))
        .toList();
    final start = baselineUnknown || goalRecords.isEmpty
        ? null
        : goalRecords.first.weightKg;
    final latest = goalRecords.isEmpty ? null : goalRecords.last.weightKg;
    final latestRecorded = all.isEmpty ? null : all.last.weightKg;
    final target = goal.targetWeightKg;
    final delta = start == null ? null : target - start;
    final direction = delta == null || delta.abs() < .005
        ? WeightGoalDirection.undetermined
        : delta > 0
        ? WeightGoalDirection.gain
        : WeightGoalDirection.loss;
    final reached =
        !baselineUnknown &&
        latest != null &&
        ((latest - target).abs() < .005 ||
            (direction == WeightGoalDirection.gain && latest >= target) ||
            (direction == WeightGoalDirection.loss && latest <= target));
    final achieved = start == null || latest == null || delta == null
        ? null
        : (latest - start) * (delta > 0 ? 1 : -1);
    final remaining = baselineUnknown || latest == null
        ? null
        : reached
        ? 0.0
        : (target - latest).abs();
    final fraction =
        start == null || latest == null || delta == null || delta.abs() < .005
        ? null
        : reached
        ? 1.0
        : ((latest - start) / delta).clamp(0.0, 1.0).toDouble();
    return WeightGoalTrackingAnalytics(
      targetKg: target,
      startingKg: start,
      latestKg: latest,
      latestRecordedKg: latestRecorded,
      direction: direction,
      amountAchievedKg: achieved,
      remainingKg: remaining,
      progressFraction: fraction,
      targetReached: reached,
      baselineUnavailable: baselineUnknown,
      isPartial: isPartial,
    );
  }

  final double? targetKg;
  final double? startingKg;
  final double? latestKg;
  final double? latestRecordedKg;
  final WeightGoalDirection direction;
  final double? amountAchievedKg;
  final double? remainingKg;
  final double? progressFraction;
  final bool targetReached;
  final bool baselineUnavailable;
  final bool isPartial;
}

int _compareWeightChronological(WeightRecord a, WeightRecord b) {
  final date = a.measuredOn.compareTo(b.measuredOn);
  if (date != 0) return date;
  final created = a.createdAt.compareTo(b.createdAt);
  return created != 0 ? created : a.id.compareTo(b.id);
}

DateTime _calendarDate(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);
