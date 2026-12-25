import '../../weight/domain/weight_goal.dart';
import '../../weight/domain/weight_goal_baseline.dart';
import '../../weight/domain/weight_record.dart';

/// Shared tolerance preventing IEEE 754 rounding drift (such as sums of
/// decimal meal snapshots) from misclassifying an exact target match.
const double kGoalComparisonEpsilon = 1e-6;

/// History windows supported by Goal Completion (30 days maximum; 90-day and
/// open-ended All History windows are intentionally excluded from this feature).
enum GoalCompletionRange {
  sevenDays,
  thirtyDays;

  /// Maximum calendar window supported by Goal Completion.
  static const int maxDays = 30;
}

extension GoalCompletionRangeValues on GoalCompletionRange {
  String get label => switch (this) {
    GoalCompletionRange.sevenDays => '7 days',
    GoalCompletionRange.thirtyDays => '30 days',
  };

  int get dayCount => switch (this) {
    GoalCompletionRange.sevenDays => 7,
    GoalCompletionRange.thirtyDays => 30,
  };

  /// Inclusive date-only bounds represented as UTC calendar carriers matching
  /// local calendar components (7 or 30 calendar dates inclusive of today).
  ({DateTime from, DateTime through}) calendarBounds({DateTime? now}) {
    final local = now ?? DateTime.now();
    final today = DateTime.utc(local.year, local.month, local.day);
    return (from: today.subtract(Duration(days: dayCount - 1)), through: today);
  }
}

/// Explicit daily goal evaluation status shared across Progress, Nutrition, and
/// Home. Distinguishes achieving a goal ([met]) from below-target ([notMet]) and
/// unavailable targets ([unavailable]). Legacy upper-limit enum values
/// ([notAchieved], [withinLimit], [limitReached], [exceeded]) are retained
/// for backward compatibility and are not emitted under unified minimum-target
/// evaluation.
enum DailyProgressGoalStatus {
  /// Target is null, non-finite, or non-positive, or actual is invalid.
  unavailable,

  /// Legacy upper-limit status for zero recorded intake (`actual == 0`).
  notAchieved,

  /// Legacy upper-limit status for positive intake strictly below target.
  withinLimit,

  /// Legacy upper-limit status for an exact limit match within tolerance.
  limitReached,

  /// Legacy upper-limit status for intake strictly above target.
  exceeded,

  /// Metric below target (`actual < target`), including zero with a positive target.
  notMet,

  /// Metric at or above target (`actual >= target`, within tolerance).
  met;

  /// Whether the configured daily goal target itself was achieved.
  ///
  /// Under unified minimum-target semantics, [met] (`actual >= target`) is
  /// returned for all metrics. [limitReached] remains included for backward
  /// compatibility with downstream callers.
  bool get isAchieved =>
      this == DailyProgressGoalStatus.met ||
      this == DailyProgressGoalStatus.limitReached;

  /// Retained for backward compatibility with legacy upper-limit checks; always
  /// false for statuses produced by [DailyProgressGoalMetric.evaluate].
  bool get isWithinLimit =>
      this == DailyProgressGoalStatus.withinLimit ||
      this == DailyProgressGoalStatus.limitReached;

  /// Retained for backward compatibility with legacy upper-limit checks; always
  /// false for statuses produced by [DailyProgressGoalMetric.evaluate].
  bool get isExceeded => this == DailyProgressGoalStatus.exceeded;
}

enum DailyProgressGoalMetric {
  calories('Calories', 'kcal', isAtOrBelowTarget: false),
  protein('Protein', 'g', isAtOrBelowTarget: false),
  carbohydrates('Carbohydrates', 'g', isAtOrBelowTarget: false),
  fat('Fat', 'g', isAtOrBelowTarget: false),
  hydration('Hydration', 'ml', isAtOrBelowTarget: false),
  steps('Steps', 'steps', isAtOrBelowTarget: false);

  const DailyProgressGoalMetric(
    this.label,
    this.unit, {
    required this.isAtOrBelowTarget,
  });

  final String label;
  final String unit;

  /// Legacy polarity flag retained for backward compatibility. All daily
  /// nutrition, hydration, and steps metrics evaluate as minimum targets
  /// (`isAtOrBelowTarget == false`) where reaching or exceeding the target is
  /// [DailyProgressGoalStatus.met] and intake below target (including zero with
  /// a positive target) is [DailyProgressGoalStatus.notMet].
  final bool isAtOrBelowTarget;

  /// Shared daily goal evaluation rule used by Progress, Nutrition, and Home.
  /// Invalid, non-finite, or non-positive targets evaluate to
  /// [DailyProgressGoalStatus.unavailable].
  DailyProgressGoalStatus evaluate({
    required double actual,
    required double? target,
  }) {
    if (target == null || !target.isFinite || target <= 0) {
      return DailyProgressGoalStatus.unavailable;
    }
    if (!actual.isFinite || actual < 0) {
      return DailyProgressGoalStatus.unavailable;
    }
    if (actual == 0) {
      return DailyProgressGoalStatus.notMet;
    }
    final delta = actual - target;
    if (isAtOrBelowTarget) {
      if (delta.abs() <= kGoalComparisonEpsilon) {
        return DailyProgressGoalStatus.limitReached;
      }
      return delta > 0
          ? DailyProgressGoalStatus.exceeded
          : DailyProgressGoalStatus.withinLimit;
    }
    return delta >= -kGoalComparisonEpsilon
        ? DailyProgressGoalStatus.met
        : DailyProgressGoalStatus.notMet;
  }

  /// True when the configured target was reached or exceeded
  /// ([DailyProgressGoalStatus.met]). Zero intake or intake strictly below
  /// target returns `false`.
  bool isMet({required double actual, required double? target}) =>
      evaluate(actual: actual, target: target).isAchieved;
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
    this.withinLimitDays,
    this.exceededDays,
    this.overTargetDays,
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
        withinLimitDays: null,
        exceededDays: null,
        overTargetDays: null,
        completionRate: null,
        loggingCoverage: loggingCoverage,
        latest: latest,
        currentStreak: null,
        bestStreak: null,
        isPartial: isPartial,
      );
    }

    var completed = 0;
    var withinLimit = 0;
    var exceeded = 0;
    var overTarget = 0;
    for (final day in days) {
      switch (metric.evaluate(actual: day.actual, target: target)) {
        case DailyProgressGoalStatus.met:
        case DailyProgressGoalStatus.limitReached:
          completed++;
        case DailyProgressGoalStatus.withinLimit:
          withinLimit++;
        case DailyProgressGoalStatus.exceeded:
          exceeded++;
        case DailyProgressGoalStatus.notAchieved:
        case DailyProgressGoalStatus.notMet:
        case DailyProgressGoalStatus.unavailable:
          break;
      }
      if ((day.actual - target) > kGoalComparisonEpsilon) {
        overTarget++;
      }
    }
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
      withinLimitDays: withinLimit,
      exceededDays: exceeded,
      overTargetDays: overTarget,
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

  /// Legacy upper-limit day count retained for backward compatibility; `0` when
  /// evaluated with a valid target, `null` when [target] is unavailable.
  final int? withinLimitDays;

  /// Legacy upper-limit day count retained for backward compatibility; `0` when
  /// evaluated with a valid target, `null` when [target] is unavailable. Use
  /// [overTargetDays] for strictly above-target counts.
  final int? exceededDays;
  final int? overTargetDays;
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
