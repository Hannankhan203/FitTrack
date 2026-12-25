import 'package:flutter/foundation.dart';

import '../../steps/domain/daily_steps_values.dart';

/// Schedule configuration shape without introducing arbitrary defaults.
enum TrackingScheduleKind { unconfigured, flexibleWeekly, fixedWeekdays }

/// Per-day status unifying tracking-schedule state with optional numeric goal
/// evaluation. Schedule adherence and numeric goal achievement remain distinct
/// concepts; use [TrackingScheduleEvaluation] for separate rollups.
enum TrackingScheduleDayStatus {
  /// A qualifying record exists and met the applicable numeric target.
  goalMet,

  /// A qualifying record exists and no numeric target applies.
  logged,

  /// A qualifying record exists and did not meet the applicable numeric target.
  belowTarget,

  /// The date is outside an active fixed-weekday schedule (planned rest day).
  notScheduled,

  /// A past scheduled day under an active fixed schedule has no record.
  missed,

  /// No record exists, and no active fixed schedule establishes the day as missed
  /// (includes unconfigured days, flexible schedules, today, and future days).
  notRecorded,

  /// The relevant data source is incomplete, so missing status is unconfirmed.
  partial,

  /// The relevant data source could not be read.
  unavailable;

  bool get isLogged =>
      this == TrackingScheduleDayStatus.goalMet ||
      this == TrackingScheduleDayStatus.logged ||
      this == TrackingScheduleDayStatus.belowTarget;

  bool get isNumericGoalAchieved => this == TrackingScheduleDayStatus.goalMet;

  bool get isNumericGoalEvaluated =>
      this == TrackingScheduleDayStatus.goalMet ||
      this == TrackingScheduleDayStatus.belowTarget;
}

/// Immutable user preference describing how often an activity is tracked.
///
/// Dates use date-only UTC carriers matching local calendar components via
/// [stepsCalendarDate]. Weekdays strictly follow ISO 8601 numbering
/// (`DateTime.monday == 1` through `DateTime.sunday == 7`).
@immutable
sealed class TrackingSchedule {
  const TrackingSchedule._({required this.effectiveFrom});

  /// Inclusive calendar date on which this schedule became active, or `null`
  /// when no activation boundary is known.
  final DateTime? effectiveFrom;

  TrackingScheduleKind get kind;

  /// Whether this schedule applies to [date].
  ///
  /// Returns `true` when [effectiveFrom] is `null` or [date] is on or after
  /// [effectiveFrom]. Historical dates preceding [effectiveFrom] return `false`.
  bool isActiveOn(DateTime date) {
    final start = effectiveFrom;
    if (start == null) return true;
    return !stepsCalendarDate(date).isBefore(start);
  }

  /// Returns this schedule when active on [date], otherwise an unconfigured
  /// schedule so preferences never apply retroactively to historical dates.
  TrackingSchedule effectiveOn(DateTime date) =>
      isActiveOn(date) ? this : const UnconfiguredTrackingSchedule();

  /// Resolves the single schedule applicable on [date] from effective-dated
  /// history.
  ///
  /// Prefers the entry with the latest [effectiveFrom] on or before [date];
  /// entries without an [effectiveFrom] act as a fallback only when no
  /// dated entry is active on [date]. Returns [UnconfiguredTrackingSchedule]
  /// when no entry applies.
  static TrackingSchedule resolveForDate(
    Iterable<TrackingSchedule> history,
    DateTime date,
  ) {
    final target = stepsCalendarDate(date);
    TrackingSchedule? latestDated;
    TrackingSchedule? undatedFallback;
    for (final entry in history) {
      final start = entry.effectiveFrom;
      if (start == null) {
        undatedFallback ??= entry;
        continue;
      }
      if (!start.isAfter(target)) {
        if (latestDated == null ||
            start.isAfter(latestDated.effectiveFrom!)) {
          latestDated = entry;
        }
      }
    }
    return latestDated ??
        undatedFallback ??
        const UnconfiguredTrackingSchedule();
  }

  /// Whether [date] is explicitly scheduled under an active fixed-weekday
  /// schedule.
  ///
  /// Returns `true` for a scheduled weekday, `false` for a planned rest day on
  /// an active fixed schedule, and `null` when no fixed schedule applies
  /// (unconfigured, flexible weekly target, or before [effectiveFrom]).
  bool? isDateScheduled(DateTime date);

  /// Count of expected tracking days within the inclusive calendar range
  /// `[from, through]`.
  ///
  /// - [UnconfiguredTrackingSchedule]: always `null` (no invented denominator).
  /// - [FixedWeekdaysTrackingSchedule]: exact count of scheduled active dates
  ///   in `[from, through]`, or `null` if no date in the range is active.
  /// - [FlexibleWeeklyTrackingSchedule]: returns `daysPerWeek` when active for
  ///   the entire window and the window spans at most 7 calendar days; returns
  ///   `null` when inactive, partially covered by [effectiveFrom], or longer
  ///   than a single week (avoiding arbitrary proration).
  int? expectedDaysInRange(DateTime from, DateTime through);
}

/// User has not selected a tracking frequency (or explicitly cleared one from
/// [effectiveFrom] onward).
@immutable
final class UnconfiguredTrackingSchedule extends TrackingSchedule {
  const UnconfiguredTrackingSchedule() : super._(effectiveFrom: null);

  UnconfiguredTrackingSchedule.fromDate(DateTime effectiveFrom)
    : super._(effectiveFrom: stepsCalendarDate(effectiveFrom));

  @override
  TrackingScheduleKind get kind => TrackingScheduleKind.unconfigured;

  @override
  bool? isDateScheduled(DateTime date) => null;

  @override
  int? expectedDaysInRange(DateTime from, DateTime through) {
    _validateRange(from, through);
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is UnconfiguredTrackingSchedule &&
          other.effectiveFrom == effectiveFrom);

  @override
  int get hashCode => Object.hash(UnconfiguredTrackingSchedule, effectiveFrom);

  @override
  String toString() => effectiveFrom == null
      ? 'UnconfiguredTrackingSchedule()'
      : 'UnconfiguredTrackingSchedule(effectiveFrom: ${formatStepsDate(effectiveFrom!)})';
}

/// Flexible weekly count target (1..7 days per week) without pinning specific
/// weekdays.
@immutable
final class FlexibleWeeklyTrackingSchedule extends TrackingSchedule {
  FlexibleWeeklyTrackingSchedule({
    required this.daysPerWeek,
    DateTime? effectiveFrom,
  }) : super._(
         effectiveFrom: effectiveFrom == null
             ? null
             : stepsCalendarDate(effectiveFrom),
       ) {
    if (daysPerWeek < 1 || daysPerWeek > 7) {
      throw ArgumentError.value(
        daysPerWeek,
        'daysPerWeek',
        'Must be between 1 and 7.',
      );
    }
  }

  /// Target number of logged days per week (1 through 7).
  final int daysPerWeek;

  @override
  TrackingScheduleKind get kind => TrackingScheduleKind.flexibleWeekly;

  @override
  bool? isDateScheduled(DateTime date) => null;

  @override
  int? expectedDaysInRange(DateTime from, DateTime through) {
    final start = stepsCalendarDate(from);
    final end = stepsCalendarDate(through);
    _validateRange(start, end);
    if (!isActiveOn(start)) return null;
    final dayCount = end.difference(start).inDays + 1;
    if (dayCount > 7) return null;
    return daysPerWeek;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FlexibleWeeklyTrackingSchedule &&
          other.daysPerWeek == daysPerWeek &&
          other.effectiveFrom == effectiveFrom);

  @override
  int get hashCode =>
      Object.hash(FlexibleWeeklyTrackingSchedule, daysPerWeek, effectiveFrom);

  @override
  String toString() {
    final datePart = effectiveFrom == null
        ? ''
        : ', effectiveFrom: ${formatStepsDate(effectiveFrom!)}';
    return 'FlexibleWeeklyTrackingSchedule(daysPerWeek: $daysPerWeek$datePart)';
  }
}

/// Fixed weekday schedule using ISO 8601 weekday numbers (Monday = 1 ..
/// Sunday = 7).
@immutable
final class FixedWeekdaysTrackingSchedule extends TrackingSchedule {
  FixedWeekdaysTrackingSchedule({
    required Set<int> weekdays,
    DateTime? effectiveFrom,
  }) : weekdays = _validateAndFreezeWeekdays(weekdays),
       super._(
         effectiveFrom: effectiveFrom == null
             ? null
             : stepsCalendarDate(effectiveFrom),
       );

  /// Immutable set of ISO 8601 weekday numbers (1 = Monday .. 7 = Sunday).
  final Set<int> weekdays;

  List<int> get sortedWeekdays =>
      List<int>.unmodifiable(weekdays.toList()..sort());

  @override
  TrackingScheduleKind get kind => TrackingScheduleKind.fixedWeekdays;

  @override
  bool? isDateScheduled(DateTime date) {
    final day = stepsCalendarDate(date);
    if (!isActiveOn(day)) return null;
    return weekdays.contains(day.weekday);
  }

  @override
  int? expectedDaysInRange(DateTime from, DateTime through) {
    final start = stepsCalendarDate(from);
    final end = stepsCalendarDate(through);
    _validateRange(start, end);
    var hasActiveDate = false;
    var scheduledCount = 0;
    for (var day = start; !day.isAfter(end); day = _nextCalendarDay(day)) {
      final scheduled = isDateScheduled(day);
      if (scheduled != null) {
        hasActiveDate = true;
        if (scheduled) scheduledCount++;
      }
    }
    return hasActiveDate ? scheduledCount : null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FixedWeekdaysTrackingSchedule &&
          other.effectiveFrom == effectiveFrom &&
          setEquals(other.weekdays, weekdays));

  @override
  int get hashCode => Object.hash(
    FixedWeekdaysTrackingSchedule,
    effectiveFrom,
    Object.hashAll(sortedWeekdays),
  );

  @override
  String toString() {
    final datePart = effectiveFrom == null
        ? ''
        : ', effectiveFrom: ${formatStepsDate(effectiveFrom!)}';
    return 'FixedWeekdaysTrackingSchedule(weekdays: $sortedWeekdays$datePart)';
  }
}

/// Evaluation snapshot for one calendar date.
@immutable
final class TrackingScheduleDayResult {
  TrackingScheduleDayResult({
    required DateTime date,
    required this.status,
    required this.isScheduled,
    required this.isLogged,
    required this.isBonus,
  }) : date = stepsCalendarDate(date);

  final DateTime date;
  final TrackingScheduleDayStatus status;

  /// `true` for a scheduled weekday on an active fixed schedule, `false` for a
  /// rest day on an active fixed schedule, and `null` otherwise.
  final bool? isScheduled;

  final bool isLogged;

  /// `true` for a logged day on a fixed-schedule rest day, or a flexible-count
  /// logged day strictly beyond the configured weekly target.
  final bool isBonus;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrackingScheduleDayResult &&
          other.date == date &&
          other.status == status &&
          other.isScheduled == isScheduled &&
          other.isLogged == isLogged &&
          other.isBonus == isBonus);

  @override
  int get hashCode => Object.hash(date, status, isScheduled, isLogged, isBonus);

  @override
  String toString() =>
      'TrackingScheduleDayResult(date: ${formatStepsDate(date)}, '
      'status: $status, isScheduled: $isScheduled, '
      'isLogged: $isLogged, isBonus: $isBonus)';
}

/// Pure evaluation result for a calendar range. Keeps tracking-schedule
/// adherence strictly separate from numeric goal achievement.
@immutable
final class TrackingScheduleEvaluation {
  TrackingScheduleEvaluation({
    required DateTime from,
    required DateTime through,
    required this.kind,
    required this.available,
    required this.partial,
    required this.loggedDays,
    required this.scheduledLoggedDays,
    required this.expectedDays,
    required this.bonusDays,
    required this.missedDays,
    required this.upcomingScheduledDays,
    required this.notScheduledDays,
    required this.numericGoalMetDays,
    required this.numericGoalEvaluableDays,
    required List<TrackingScheduleDayResult> days,
  }) : from = stepsCalendarDate(from),
       through = stepsCalendarDate(through),
       days = List<TrackingScheduleDayResult>.unmodifiable(days);

  final DateTime from;
  final DateTime through;
  final TrackingScheduleKind kind;
  final bool available;
  final bool partial;

  /// Total qualifying logged days within `[from, through]`.
  final int loggedDays;

  /// Logged days that fell on scheduled weekdays (fixed schedule only; mirrors
  /// [loggedDays] for flexible schedules and is `0` when unconfigured).
  final int scheduledLoggedDays;

  /// Expected tracking days for the evaluated window, or `null` when
  /// unconfigured, inactive, or ambiguous.
  final int? expectedDays;

  /// Extra logged days beyond the weekly target (flexible) or on rest days
  /// (fixed). Always `0` when unconfigured.
  final int bonusDays;

  /// Past scheduled days (`< today`) with no record when source data is
  /// available and complete. Always `0` for unconfigured, flexible, future,
  /// and today.
  final int missedDays;

  /// Scheduled days on or after `today` with no record yet.
  final int upcomingScheduledDays;

  /// Rest days outside an active fixed-weekday schedule.
  final int notScheduledDays;

  /// Count of logged days whose applicable numeric goal was met (orthogonal to
  /// schedule adherence).
  final int numericGoalMetDays;

  /// Count of logged days for which a numeric goal applied (orthogonal to
  /// schedule adherence).
  final int numericGoalEvaluableDays;

  final List<TrackingScheduleDayResult> days;

  bool get hasBonus => bonusDays > 0;

  bool get isScheduleMet {
    if (!available) return false;
    final target = expectedDays;
    if (target == null) return false;
    return switch (kind) {
      TrackingScheduleKind.unconfigured => false,
      TrackingScheduleKind.flexibleWeekly => loggedDays >= target,
      TrackingScheduleKind.fixedWeekdays => scheduledLoggedDays >= target,
    };
  }

  /// Human-readable schedule adherence summary with no invented denominator
  /// when unconfigured.
  String get scheduleSummaryLabel {
    if (!available) return 'Unavailable';
    final target = expectedDays;
    if (target == null) return '$loggedDays logged';
    return switch (kind) {
      TrackingScheduleKind.unconfigured => '$loggedDays logged',
      TrackingScheduleKind.flexibleWeekly => '$loggedDays/$target planned',
      TrackingScheduleKind.fixedWeekdays =>
        '$scheduledLoggedDays/$target scheduled',
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrackingScheduleEvaluation &&
          other.from == from &&
          other.through == through &&
          other.kind == kind &&
          other.available == available &&
          other.partial == partial &&
          other.loggedDays == loggedDays &&
          other.scheduledLoggedDays == scheduledLoggedDays &&
          other.expectedDays == expectedDays &&
          other.bonusDays == bonusDays &&
          other.missedDays == missedDays &&
          other.upcomingScheduledDays == upcomingScheduledDays &&
          other.notScheduledDays == notScheduledDays &&
          other.numericGoalMetDays == numericGoalMetDays &&
          other.numericGoalEvaluableDays == numericGoalEvaluableDays &&
          listEquals(other.days, days));

  @override
  int get hashCode => Object.hash(
    from,
    through,
    kind,
    available,
    partial,
    loggedDays,
    scheduledLoggedDays,
    expectedDays,
    bonusDays,
    missedDays,
    upcomingScheduledDays,
    notScheduledDays,
    numericGoalMetDays,
    numericGoalEvaluableDays,
    Object.hashAll(days),
  );
}

/// Deterministic, side-effect-free evaluator for [TrackingSchedule].
abstract final class TrackingScheduleEvaluator {
  /// Evaluates a single calendar date against [schedule] using explicit [today].
  ///
  /// - Future scheduled days and `today` are never marked [TrackingScheduleDayStatus.missed].
  /// - Unconfigured days and flexible weekly-count days are never marked
  ///   [TrackingScheduleDayStatus.missed].
  /// - Fixed-schedule rest days are marked [TrackingScheduleDayStatus.notScheduled]
  ///   when unlogged.
  /// - Partial sources never mark missing days as missed.
  static TrackingScheduleDayStatus evaluateDay({
    required TrackingSchedule schedule,
    required DateTime date,
    required DateTime today,
    required bool hasRecord,
    bool? numericGoalMet,
    bool sourceAvailable = true,
    bool sourcePartial = false,
  }) {
    if (!sourceAvailable) return TrackingScheduleDayStatus.unavailable;
    if (hasRecord) {
      if (numericGoalMet == true) return TrackingScheduleDayStatus.goalMet;
      if (numericGoalMet == false) return TrackingScheduleDayStatus.belowTarget;
      return TrackingScheduleDayStatus.logged;
    }

    final day = stepsCalendarDate(date);
    final referenceToday = stepsCalendarDate(today);
    final scheduled = schedule.isDateScheduled(day);
    if (scheduled == false) {
      return TrackingScheduleDayStatus.notScheduled;
    }
    if (sourcePartial) return TrackingScheduleDayStatus.partial;
    if (scheduled == true && day.isBefore(referenceToday)) {
      return TrackingScheduleDayStatus.missed;
    }
    return TrackingScheduleDayStatus.notRecorded;
  }

  /// Evaluates an inclusive calendar range `[from, through]` against [schedule]
  /// using explicit [today].
  ///
  /// Dates outside `[from, through]` in [loggedDates], [goalMetDates], or
  /// [belowTargetDates] are ignored. All inputs are normalized via
  /// [stepsCalendarDate].
  static TrackingScheduleEvaluation evaluateRange({
    required TrackingSchedule schedule,
    required DateTime from,
    required DateTime through,
    required DateTime today,
    required Set<DateTime> loggedDates,
    Set<DateTime> goalMetDates = const {},
    Set<DateTime> belowTargetDates = const {},
    bool sourceAvailable = true,
    bool sourcePartial = false,
  }) {
    final start = stepsCalendarDate(from);
    final end = stepsCalendarDate(through);
    final referenceToday = stepsCalendarDate(today);
    _validateRange(start, end);

    final normalizedLogged = {
      for (final d in loggedDates)
        if (!stepsCalendarDate(d).isBefore(start) &&
            !stepsCalendarDate(d).isAfter(end))
          stepsCalendarDate(d),
    };
    final normalizedMet = {
      for (final d in goalMetDates)
        if (!stepsCalendarDate(d).isBefore(start) &&
            !stepsCalendarDate(d).isAfter(end))
          stepsCalendarDate(d),
    };
    final normalizedBelow = {
      for (final d in belowTargetDates)
        if (!stepsCalendarDate(d).isBefore(start) &&
            !stepsCalendarDate(d).isAfter(end))
          stepsCalendarDate(d),
    };

    final expected = schedule.expectedDaysInRange(start, end);
    final effectiveKind = expected == null
        ? TrackingScheduleKind.unconfigured
        : schedule.kind;

    var loggedCount = 0;
    var scheduledLoggedCount = 0;
    var bonusCount = 0;
    var missedCount = 0;
    var upcomingScheduledCount = 0;
    var notScheduledCount = 0;
    var goalMetCount = 0;
    var goalEvaluableCount = 0;
    var flexibleLoggedSeen = 0;
    final dayResults = <TrackingScheduleDayResult>[];

    for (var day = start; !day.isAfter(end); day = _nextCalendarDay(day)) {
      final hasRecord = sourceAvailable && normalizedLogged.contains(day);
      final bool? numericGoalMet;
      if (!hasRecord) {
        numericGoalMet = null;
      } else if (normalizedMet.contains(day)) {
        numericGoalMet = true;
      } else if (normalizedBelow.contains(day)) {
        numericGoalMet = false;
      } else {
        numericGoalMet = null;
      }

      final status = evaluateDay(
        schedule: schedule,
        date: day,
        today: referenceToday,
        hasRecord: hasRecord,
        numericGoalMet: numericGoalMet,
        sourceAvailable: sourceAvailable,
        sourcePartial: sourcePartial,
      );
      final scheduled = schedule.isDateScheduled(day);
      var isBonus = false;

      if (sourceAvailable) {
        if (hasRecord) {
          loggedCount++;
          if (status.isNumericGoalEvaluated) {
            goalEvaluableCount++;
            if (status.isNumericGoalAchieved) goalMetCount++;
          }
          if (effectiveKind == TrackingScheduleKind.flexibleWeekly &&
              expected != null) {
            flexibleLoggedSeen++;
            if (flexibleLoggedSeen > expected) {
              isBonus = true;
              bonusCount++;
            }
          } else if (effectiveKind == TrackingScheduleKind.fixedWeekdays) {
            if (scheduled == true) {
              scheduledLoggedCount++;
            } else if (scheduled == false) {
              isBonus = true;
              bonusCount++;
            }
          }
        } else {
          if (scheduled == false) {
            notScheduledCount++;
          } else if (status == TrackingScheduleDayStatus.missed) {
            missedCount++;
          } else if (scheduled == true && !day.isBefore(referenceToday)) {
            upcomingScheduledCount++;
          }
        }
      } else if (scheduled == false) {
        notScheduledCount++;
      }

      dayResults.add(
        TrackingScheduleDayResult(
          date: day,
          status: status,
          isScheduled: scheduled,
          isLogged: hasRecord,
          isBonus: isBonus,
        ),
      );
    }

    return TrackingScheduleEvaluation(
      from: start,
      through: end,
      kind: effectiveKind,
      available: sourceAvailable,
      partial: sourceAvailable && sourcePartial,
      loggedDays: loggedCount,
      scheduledLoggedDays: effectiveKind == TrackingScheduleKind.flexibleWeekly
          ? loggedCount
          : scheduledLoggedCount,
      expectedDays: expected,
      bonusDays: bonusCount,
      missedDays: missedCount,
      upcomingScheduledDays: upcomingScheduledCount,
      notScheduledDays: notScheduledCount,
      numericGoalMetDays: goalMetCount,
      numericGoalEvaluableDays: goalEvaluableCount,
      days: dayResults,
    );
  }
}

Set<int> _validateAndFreezeWeekdays(Set<int> weekdays) {
  if (weekdays.isEmpty) {
    throw ArgumentError.value(
      weekdays,
      'weekdays',
      'Fixed weekday schedules must contain at least one ISO weekday (1..7).',
    );
  }
  final copy = <int>{};
  for (final day in weekdays) {
    if (day < DateTime.monday || day > DateTime.sunday) {
      throw ArgumentError.value(
        day,
        'weekdays',
        'Weekdays must use ISO numbering (1 = Monday through 7 = Sunday).',
      );
    }
    copy.add(day);
  }
  return Set<int>.unmodifiable(copy);
}

void _validateRange(DateTime from, DateTime through) {
  final start = stepsCalendarDate(from);
  final end = stepsCalendarDate(through);
  if (start.isAfter(end)) {
    throw ArgumentError('Schedule range start cannot be after end.');
  }
}

DateTime _nextCalendarDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day + 1);
