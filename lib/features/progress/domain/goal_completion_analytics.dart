import '../../weight/domain/weight_goal.dart';
import '../../weight/domain/weight_goal_baseline.dart';
import '../../weight/domain/weight_record.dart';

enum DailyProgressGoalMetric {
  calories('Calories', 'kcal', isAtOrBelowTarget: true),
  protein('Protein', 'g', isAtOrBelowTarget: false),
  carbohydrates('Carbohydrates', 'g', isAtOrBelowTarget: true),
  fat('Fat', 'g', isAtOrBelowTarget: true),
  hydration('Hydration', 'ml', isAtOrBelowTarget: false),
  steps('Steps', 'steps', isAtOrBelowTarget: false);

  const DailyProgressGoalMetric(
    this.label,
    this.unit, {
    required this.isAtOrBelowTarget,
  });

  final String label;
  final String unit;

  /// True for upper-bound goals (`calories`, `carbohydrates`, `fat`) where a
  /// successful day records positive intake at or below the target. False for
  /// minimum goals (`protein`, `hydration`, `steps`) where a successful day
  /// reaches or exceeds the target.
  final bool isAtOrBelowTarget;

  /// Shared daily goal-success rule used by both Home and Progress.
  /// Invalid, non-finite, or non-positive targets never count as met.
  bool isMet({required double actual, required double? target}) {
    if (target == null || !target.isFinite || target <= 0) return false;
    if (!actual.isFinite) return false;
    return isAtOrBelowTarget
        ? actual > 0 && actual <= target
        : actual >= target;
  }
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

/// Completion counts use persisted, eligible dates as their denominator while
/// exposing effective calendar-window coverage separately.
/// Partial input keeps known counts but suppresses claims that require a
/// complete history, including rates, logging coverage, and streaks.
final class DailyGoalCompletionAnalytics {
  const DailyGoalCompletionAnalytics({
    required this.target,
    required this.eligibleDays,
    required this.windowDays,
    required this.unrecordedDays,
    required this.completedDays,
    required this.completionRate,
    required this.loggingCoverage,
    required this.latest,
    required this.currentStreak,
    required this.bestStreak,
    required this.isPartial,
  });

  factory DailyGoalCompletionAnalytics.calculate({
    required DailyProgressGoalMetric metric,
    required double? target,
    required Iterable<DailyGoalObservation> observations,
    DateTime? from,
    required DateTime through,
    bool isPartial = false,
    DateTime? now,
  }) {
    if (target != null && (!target.isFinite || target <= 0)) {
      throw ArgumentError.value(target, 'target');
    }
    final start = from == null ? null : _calendarDate(from);
    final today = _calendarDate(now ?? DateTime.now());
    final requestedEnd = _calendarDate(through);
    if (start != null && start.isAfter(requestedEnd)) {
      throw ArgumentError('The goal completion range is invalid.');
    }
    final end = requestedEnd.isAfter(today) ? today : requestedEnd;
    final int? windowDays = start == null
        ? null
        : (end.isBefore(start) ? 0 : end.difference(start).inDays + 1);
    final byDate = <DateTime, DailyGoalObservation>{};
    for (final observation in observations) {
      if ((start != null && observation.date.isBefore(start)) ||
          observation.date.isAfter(end)) {
        continue;
      }
      byDate.putIfAbsent(observation.date, () => observation);
    }
    final days = byDate.values.toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final int? unrecordedDays = windowDays == null
        ? null
        : (windowDays > days.length ? windowDays - days.length : 0);
    final double? loggingCoverage =
        !isPartial && windowDays != null && windowDays > 0
        ? days.length / windowDays
        : null;
    final latest = days.isEmpty ? null : days.last;
    if (target == null) {
      return DailyGoalCompletionAnalytics(
        target: null,
        eligibleDays: days.length,
        windowDays: windowDays,
        unrecordedDays: unrecordedDays,
        completedDays: null,
        completionRate: null,
        loggingCoverage: loggingCoverage,
        latest: latest,
        currentStreak: null,
        bestStreak: null,
        isPartial: isPartial,
      );
    }

    final completed = days
        .where((day) => metric.isMet(actual: day.actual, target: target))
        .length;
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
        final isMet = metric.isMet(actual: day.actual, target: target);
        if (isMet && isConsecutive) {
          run++;
        } else if (isMet) {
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
        if (metric.isMet(actual: latest.actual, target: target)) {
          for (var index = days.length - 1; index >= 0; index--) {
            final day = days[index];
            if (!metric.isMet(actual: day.actual, target: target)) break;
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
      windowDays: windowDays,
      unrecordedDays: unrecordedDays,
      completedDays: completed,
      completionRate: rate,
      loggingCoverage: loggingCoverage,
      latest: latest,
      currentStreak: currentStreak,
      bestStreak: bestStreak,
      isPartial: isPartial,
    );
  }

  final double? target;
  final int eligibleDays;
  final int? windowDays;
  final int? unrecordedDays;
  final int? completedDays;
  final double? completionRate;
  final double? loggingCoverage;
  final DailyGoalObservation? latest;
  final int? currentStreak;
  final int? bestStreak;
  final bool isPartial;
}

enum WeightGoalDirection { gain, loss, undetermined }

/// Long-term goal progress is based on the resolved goal starting baseline
/// (snapshot -> actual measurement on or before goal date -> profile current
/// weight fallback) and a distinct comparison measurement.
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
    this.historyUnavailable = false,
    this.baselineSource,
    this.snapshotSource,
    this.baselineRecordDate,
    this.insufficientMeasurementHistory = false,
  });

  factory WeightGoalTrackingAnalytics.calculate({
    required WeightGoal? goal,
    required Iterable<WeightRecord> records,
    double? profileWeightKg,
    double? fitnessTargetsWeightKg,
    bool isPartial = false,
    bool historyUnavailable = false,
    DateTime? now,
  }) {
    final resolution = resolveWeightGoalBaseline(
      goal: goal,
      records: records,
      profileWeightKg: profileWeightKg,
      fitnessTargetsWeightKg: fitnessTargetsWeightKg,
      isPartial: isPartial,
      now: now,
    );
    final latestRecorded = resolution.latestRecordedRecord?.weightKg;
    if (goal == null) {
      return WeightGoalTrackingAnalytics(
        targetKg: null,
        startingKg: null,
        latestKg: latestRecorded,
        latestRecordedKg: latestRecorded,
        direction: WeightGoalDirection.undetermined,
        amountAchievedKg: null,
        remainingKg: null,
        progressFraction: null,
        targetReached: false,
        baselineUnavailable: false,
        isPartial: isPartial,
        historyUnavailable: historyUnavailable,
        baselineSource: null,
        snapshotSource: null,
        baselineRecordDate: null,
        insufficientMeasurementHistory: false,
      );
    }

    if (historyUnavailable) {
      return WeightGoalTrackingAnalytics(
        targetKg: goal.targetWeightKg,
        startingKg: null,
        latestKg: null,
        latestRecordedKg: latestRecorded,
        direction: WeightGoalDirection.undetermined,
        amountAchievedKg: null,
        remainingKg: null,
        progressFraction: null,
        targetReached: false,
        baselineUnavailable: true,
        isPartial: isPartial,
        historyUnavailable: true,
        baselineSource: null,
        snapshotSource: null,
        baselineRecordDate: null,
        insufficientMeasurementHistory: false,
      );
    }

    final baselineUnknown = resolution.baselineUnavailable;
    final insufficient = resolution.insufficientMeasurementHistory;
    final start = resolution.startingWeightKg;
    final latest = resolution.latestComparisonRecord?.weightKg;
    final target = goal.targetWeightKg;
    final delta = start == null ? null : target - start;
    final direction = delta == null || delta.abs() < .005
        ? WeightGoalDirection.undetermined
        : delta > 0
        ? WeightGoalDirection.gain
        : WeightGoalDirection.loss;
    final reached =
        !baselineUnknown &&
        !insufficient &&
        latest != null &&
        ((latest - target).abs() < .005 ||
            (direction == WeightGoalDirection.gain && latest >= target) ||
            (direction == WeightGoalDirection.loss && latest <= target));
    final achieved =
        baselineUnknown ||
            insufficient ||
            start == null ||
            latest == null ||
            delta == null ||
            delta.abs() < .005
        ? null
        : (latest - start) * (delta > 0 ? 1 : -1);
    final remaining = baselineUnknown || insufficient || latest == null
        ? null
        : reached
        ? 0.0
        : (target - latest).abs();
    final fraction =
        baselineUnknown ||
            insufficient ||
            start == null ||
            latest == null ||
            delta == null ||
            delta.abs() < .005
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
      baselineSource: resolution.source,
      snapshotSource: resolution.snapshotSource,
      baselineRecordDate: resolution.baselineRecord?.measuredOn,
      insufficientMeasurementHistory: insufficient,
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
  final bool historyUnavailable;
  final WeightGoalBaselineSource? baselineSource;
  final WeightGoalStartingWeightSource? snapshotSource;
  final DateTime? baselineRecordDate;
  final bool insufficientMeasurementHistory;
}

DateTime _calendarDate(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);
