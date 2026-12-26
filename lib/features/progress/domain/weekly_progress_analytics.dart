import '../../home/domain/home_dashboard.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../../steps/domain/step_goal_progress.dart';
import 'goal_completion_analytics.dart';
import 'tracking_schedule.dart';

enum WeeklyConsistencyStatus {
  goalMet,
  recorded,
  belowTarget,
  notScheduled,
  missed,
  upcoming,
  notRecorded,
  partial,
  unavailable,
}

enum WeeklyConsistencyRowKind { training, nutrition, steps, hydration, weight }

/// Resolves the effective [TrackingSchedule] for a consistency row on a given
/// calendar date. Kept as a callback so `progress/domain` stays independent
/// of Settings persistence models.
typedef WeeklyConsistencyScheduleResolver = TrackingSchedule Function(
  WeeklyConsistencyRowKind kind,
  DateTime date,
);

final class WeeklyConsistencyCell {
  const WeeklyConsistencyCell({
    required this.date,
    required this.status,
    this.value,
    this.isBonus = false,
    this.isScheduled,
  });

  final DateTime date;
  final WeeklyConsistencyStatus status;
  final num? value;

  /// True when a logged day exceeds a flexible weekly frequency target or
  /// occurs on a planned rest day of an active fixed-weekday schedule.
  final bool isBonus;

  /// `true` for a scheduled weekday, `false` for a planned rest day under an
  /// active fixed-weekday schedule, or `null` when no fixed schedule applies.
  final bool? isScheduled;

  bool get isRecorded =>
      status == WeeklyConsistencyStatus.goalMet ||
      status == WeeklyConsistencyStatus.recorded ||
      status == WeeklyConsistencyStatus.belowTarget;

  bool get isMissed => status == WeeklyConsistencyStatus.missed;
  bool get isRestDay => status == WeeklyConsistencyStatus.notScheduled;
  bool get isUpcoming => status == WeeklyConsistencyStatus.upcoming;
}

final class WeeklyConsistencyRow {
  const WeeklyConsistencyRow({
    required this.kind,
    required this.label,
    required this.semanticTitle,
    required this.unitLabel,
    required this.available,
    required this.partial,
    required this.cells,
    this.targetValue,
    this.partialNotice,
    this.scheduleKind = TrackingScheduleKind.unconfigured,
    this.scheduleActive = false,
    this.expectedDays,
    this.scheduledLoggedDays = 0,
    this.elapsedScheduledDays = 0,
    this.missedDays = 0,
    this.upcomingScheduledDays = 0,
    this.bonusDays = 0,
    this.notScheduledDays = 0,
  });

  final WeeklyConsistencyRowKind kind;
  final String label;
  final String semanticTitle;
  final String unitLabel;
  final bool available;
  final bool partial;
  final List<WeeklyConsistencyCell> cells;
  final num? targetValue;
  final String? partialNotice;

  final TrackingScheduleKind scheduleKind;
  final bool scheduleActive;
  final int? expectedDays;
  final int scheduledLoggedDays;
  final int elapsedScheduledDays;
  final int missedDays;
  final int upcomingScheduledDays;
  final int bonusDays;
  final int notScheduledDays;

  bool get hasTarget => targetValue != null;
  int get recordedDays => cells.where((cell) => cell.isRecorded).length;
  int get goalMetDays => cells
      .where((cell) => cell.status == WeeklyConsistencyStatus.goalMet)
      .length;
  int get evaluableGoalDays => cells
      .where(
        (cell) =>
            cell.status == WeeklyConsistencyStatus.goalMet ||
            cell.status == WeeklyConsistencyStatus.belowTarget,
      )
      .length;
  bool get hasAnyRecorded => recordedDays > 0;
  bool get hasPartial =>
      partial ||
      cells.any((cell) => cell.status == WeeklyConsistencyStatus.partial);
  bool get hasUnavailable =>
      !available ||
      cells.any((cell) => cell.status == WeeklyConsistencyStatus.unavailable);
  bool get hasMissed =>
      cells.any((cell) => cell.status == WeeklyConsistencyStatus.missed);
  bool get hasUpcoming =>
      upcomingScheduledDays > 0 ||
      cells.any((cell) => cell.status == WeeklyConsistencyStatus.upcoming);
  bool get hasNotScheduled =>
      cells.any((cell) => cell.status == WeeklyConsistencyStatus.notScheduled);
  bool get hasBonus =>
      bonusDays > 0 || cells.any((cell) => cell.isBonus && cell.isRecorded);

  String get summaryLabel {
    if (!available) return 'Unavailable';
    if (cells.isEmpty) return 'Not recorded';

    final goalSuffix = hasTarget && evaluableGoalDays > 0
        ? ' · $goalMetDays hit'
        : '';

    if (scheduleActive && scheduleKind == TrackingScheduleKind.flexibleWeekly) {
      final expected = expectedDays ?? 0;
      if (expected > 0) {
        final bonusSuffix = bonusDays > 0 ? ' · $bonusDays bonus' : '';
        return '$recordedDays/$expected planned$bonusSuffix$goalSuffix';
      }
    }

    if (scheduleActive && scheduleKind == TrackingScheduleKind.fixedWeekdays) {
      final parts = <String>[];
      if (elapsedScheduledDays > 0) {
        parts.add('$scheduledLoggedDays/$elapsedScheduledDays scheduled');
        if (upcomingScheduledDays > 0) {
          parts.add('$upcomingScheduledDays upcoming');
        }
      } else if (upcomingScheduledDays > 0) {
        parts.add('$upcomingScheduledDays upcoming');
      } else if (recordedDays > 0) {
        parts.add('$recordedDays logged');
      } else {
        parts.add('0 scheduled');
      }
      if (bonusDays > 0) parts.add('$bonusDays bonus');
      if (hasTarget && evaluableGoalDays > 0) {
        parts.add('$goalMetDays hit');
      }
      return parts.join(' · ');
    }

    return '$recordedDays/${cells.length} logged$goalSuffix';
  }
}

final class WeeklyConsistencyMatrix {
  const WeeklyConsistencyMatrix({
    required this.from,
    required this.through,
    required this.dates,
    required this.rows,
  });

  final DateTime from;
  final DateTime through;
  final List<DateTime> dates;
  final List<WeeklyConsistencyRow> rows;

  bool get hasGoalMetCells => rows.any(
    (row) =>
        row.cells.any((cell) => cell.status == WeeklyConsistencyStatus.goalMet),
  );
  bool get hasBelowTargetCells => rows.any(
    (row) => row.cells.any(
      (cell) => cell.status == WeeklyConsistencyStatus.belowTarget,
    ),
  );
  bool get hasPartialCells => rows.any((row) => row.hasPartial);
  bool get hasUnavailableCells => rows.any((row) => row.hasUnavailable);
  bool get hasMissedCells => rows.any((row) => row.hasMissed);
  bool get hasUpcomingCells => rows.any((row) => row.hasUpcoming);
  bool get hasNotScheduledCells => rows.any((row) => row.hasNotScheduled);
  bool get hasBonusCells => rows.any((row) => row.hasBonus);
  bool get hasFixedScheduleRows => rows.any(
    (row) =>
        row.scheduleActive &&
        row.scheduleKind == TrackingScheduleKind.fixedWeekdays,
  );
  bool get hasConfiguredSchedule => rows.any((row) => row.scheduleActive);
  bool get hasTargetRows => rows.any((row) => row.hasTarget);
}

enum WeeklyProgressMetricKind {
  strengthWorkouts,
  cardioSessions,
  strengthDuration,
  cardioDuration,
  cardioDistance,
  calories,
  protein,
  carbohydrates,
  fat,
  hydration,
  steps,
  weightMeasurements,
}

final class WeeklyProgressMetric {
  const WeeklyProgressMetric({
    required this.currentTotal,
    required this.currentRecordedDays,
    required this.previousTotal,
    required this.previousRecordedDays,
    required this.delta,
    required this.percentChange,
    required this.available,
    required this.partial,
  });

  final num? currentTotal;
  final int currentRecordedDays;
  final num? previousTotal;
  final int previousRecordedDays;
  final num? delta;
  final double? percentChange;
  final bool available;
  final bool partial;
}

/// Weekly projection over Home's existing bounded, owner-checked source read.
/// Current-week summaries are already clipped to today by homeDashboardWeekBounds.
final class WeeklyProgressAnalytics {
  const WeeklyProgressAnalytics({
    required this.current,
    required this.previous,
    required this.comparisonDayCount,
    this.today,
    this.scheduleResolver,
  });

  final HomeDashboardWeeklySummary current;
  final HomeDashboardWeeklySummary? previous;
  final int comparisonDayCount;

  /// Reference calendar date used to distinguish past scheduled days (eligible
  /// for `missed`) from today and future scheduled days (`upcoming`). Defaults
  /// to `current.through` when omitted so calculations remain deterministic.
  final DateTime? today;

  /// Optional effective-dated schedule lookup for each consistency row and
  /// calendar date. When omitted, all categories remain unconfigured.
  final WeeklyConsistencyScheduleResolver? scheduleResolver;

  WeeklyProgressMetric metric(WeeklyProgressMetricKind kind) {
    final currentValues = _values(current, kind);
    final previousSummary = previous;
    final previousValues = previousSummary == null
        ? const <num?>[]
        : _values(previousSummary, kind).$1.take(comparisonDayCount).toList();
    final currentTotal = _sum(currentValues.$1);
    final previousTotal = previousSummary == null ? null : _sum(previousValues);
    final currentComplete = currentValues.$2 && !currentValues.$3;
    final previousComplete =
        previousSummary != null &&
        _sourceAvailable(previousSummary, kind) &&
        !_sourcePartial(previousSummary, kind);
    num? delta;
    if (currentComplete &&
        previousComplete &&
        currentTotal != null &&
        previousTotal != null &&
        _hasComparableCoverage(currentValues.$1, previousValues, kind)) {
      delta = currentTotal - previousTotal;
    }
    double? percentChange;
    if (delta != null && previousTotal != null && previousTotal != 0) {
      percentChange = delta / previousTotal * 100;
    }
    return WeeklyProgressMetric(
      currentTotal: currentTotal,
      currentRecordedDays: _recordedDays(current, kind),
      previousTotal: previousTotal,
      previousRecordedDays: previousSummary == null
          ? 0
          : _recordedDays(previousSummary, kind, limit: comparisonDayCount),
      delta: delta,
      percentChange: percentChange,
      available: _sourceAvailable(current, kind),
      partial: _sourcePartial(current, kind),
    );
  }

  /// Weekday consistency matrix across Training, Nutrition, Steps, Hydration,
  /// and Weight. Missing/null days stay distinct from recorded zeros and are
  /// never counted as goal hits. When [scheduleResolver] is supplied, each
  /// category reflects its effective-dated tracking schedule independently of
  /// numeric goal evaluation.
  WeeklyConsistencyMatrix get consistencyMatrix {
    final summary = current;
    final dates = [for (final day in summary.days) day.date];
    final referenceToday = stepsCalendarDate(today ?? summary.through);
    final rawRows = [
      _trainingConsistencyRow(summary),
      _nutritionConsistencyRow(summary),
      _stepsConsistencyRow(summary),
      _hydrationConsistencyRow(summary),
      _weightConsistencyRow(summary),
    ];
    final resolver = scheduleResolver;
    final rows = resolver == null
        ? rawRows
        : [
            for (final row in rawRows)
              _applyScheduleToRow(
                row,
                summary: summary,
                referenceToday: referenceToday,
                resolver: resolver,
              ),
          ];
    return WeeklyConsistencyMatrix(
      from: summary.from,
      through: summary.through,
      dates: List.unmodifiable(dates),
      rows: List.unmodifiable(rows),
    );
  }

  static WeeklyConsistencyRow _applyScheduleToRow(
    WeeklyConsistencyRow row, {
    required HomeDashboardWeeklySummary summary,
    required DateTime referenceToday,
    required WeeklyConsistencyScheduleResolver resolver,
  }) {
    if (!row.available) return row;

    final weekStart = stepsCalendarDate(summary.from);
    final weekEnd = DateTime.utc(
      weekStart.year,
      weekStart.month,
      weekStart.day + 6,
    );
    final cellDates = [
      for (final cell in row.cells) stepsCalendarDate(cell.date),
    ];

    // Resolve schedules per date so mid-week effective dates never leak
    // retroactively onto earlier days in the same week.
    final startSchedule = resolver(row.kind, weekStart);
    final hasAnyFixedDay = <DateTime>[
      ...cellDates,
      for (
        var d = stepsCalendarDate(summary.through).add(const Duration(days: 1));
        !d.isAfter(weekEnd);
        d = d.add(const Duration(days: 1))
      )
        d,
    ].any((date) => resolver(row.kind, date) is FixedWeekdaysTrackingSchedule);

    if (hasAnyFixedDay) {
      final updatedCells = <WeeklyConsistencyCell>[];
      var scheduledLogged = 0;
      var missed = 0;
      var upcomingInCells = 0;
      var bonus = 0;
      var notScheduled = 0;

      for (final cell in row.cells) {
        final day = stepsCalendarDate(cell.date);
        final schedule = resolver(row.kind, day);
        final isScheduled = schedule.isDateScheduled(day);
        if (isScheduled == null) {
          // Date precedes effectiveFrom or falls under a non-fixed schedule.
          updatedCells.add(cell);
          continue;
        }
        if (isScheduled) {
          if (cell.isRecorded) {
            scheduledLogged++;
            updatedCells.add(
              WeeklyConsistencyCell(
                date: cell.date,
                status: cell.status,
                value: cell.value,
                isScheduled: true,
              ),
            );
          } else if (cell.status == WeeklyConsistencyStatus.partial ||
              cell.status == WeeklyConsistencyStatus.unavailable) {
            // Incomplete or failed sources must never create missed days.
            updatedCells.add(
              WeeklyConsistencyCell(
                date: cell.date,
                status: cell.status,
                value: cell.value,
                isScheduled: true,
              ),
            );
          } else if (day.isBefore(referenceToday)) {
            missed++;
            updatedCells.add(
              WeeklyConsistencyCell(
                date: cell.date,
                status: WeeklyConsistencyStatus.missed,
                value: cell.value,
                isScheduled: true,
              ),
            );
          } else {
            // Today (unlogged) and future scheduled days stay upcoming.
            upcomingInCells++;
            updatedCells.add(
              WeeklyConsistencyCell(
                date: cell.date,
                status: WeeklyConsistencyStatus.upcoming,
                value: cell.value,
                isScheduled: true,
              ),
            );
          }
        } else {
          // Planned rest day.
          if (cell.isRecorded) {
            bonus++;
            updatedCells.add(
              WeeklyConsistencyCell(
                date: cell.date,
                status: cell.status,
                value: cell.value,
                isBonus: true,
                isScheduled: false,
              ),
            );
          } else if (cell.status == WeeklyConsistencyStatus.unavailable) {
            updatedCells.add(
              WeeklyConsistencyCell(
                date: cell.date,
                status: cell.status,
                value: cell.value,
                isScheduled: false,
              ),
            );
          } else {
            notScheduled++;
            updatedCells.add(
              WeeklyConsistencyCell(
                date: cell.date,
                status: WeeklyConsistencyStatus.notScheduled,
                value: cell.value,
                isScheduled: false,
              ),
            );
          }
        }
      }

      // Count remaining scheduled weekdays later in the same calendar week
      // beyond `summary.through` (e.g. clipped current week).
      var upcomingBeyondSummary = 0;
      final lastCellDate = cellDates.isEmpty
          ? weekStart.subtract(const Duration(days: 1))
          : cellDates.last;
      for (
        var d = lastCellDate.add(const Duration(days: 1));
        !d.isAfter(weekEnd);
        d = d.add(const Duration(days: 1))
      ) {
        final schedule = resolver(row.kind, d);
        if (schedule.isDateScheduled(d) == true) {
          upcomingBeyondSummary++;
        }
      }

      final elapsedScheduled = scheduledLogged + missed;
      final totalUpcoming = upcomingInCells + upcomingBeyondSummary;
      final expectedTotal = elapsedScheduled + totalUpcoming;

      return WeeklyConsistencyRow(
        kind: row.kind,
        label: row.label,
        semanticTitle: row.semanticTitle,
        unitLabel: row.unitLabel,
        available: row.available,
        partial: row.partial,
        cells: List.unmodifiable(updatedCells),
        targetValue: row.targetValue,
        partialNotice: row.partialNotice,
        scheduleKind: TrackingScheduleKind.fixedWeekdays,
        scheduleActive: true,
        expectedDays: expectedTotal > 0 ? expectedTotal : null,
        scheduledLoggedDays: scheduledLogged,
        elapsedScheduledDays: elapsedScheduled,
        missedDays: missed,
        upcomingScheduledDays: totalUpcoming,
        bonusDays: bonus,
        notScheduledDays: notScheduled,
      );
    }

    // Flexible weekly target applies only when active across the whole week
    // (avoiding arbitrary mid-week proration).
    final expected = startSchedule.expectedDaysInRange(weekStart, weekEnd);
    if (startSchedule is FlexibleWeeklyTrackingSchedule && expected != null) {
      var seenRecorded = 0;
      var bonus = 0;
      final updatedCells = <WeeklyConsistencyCell>[];
      for (final cell in row.cells) {
        if (cell.isRecorded) {
          seenRecorded++;
          final isBonus = seenRecorded > expected;
          if (isBonus) bonus++;
          updatedCells.add(
            WeeklyConsistencyCell(
              date: cell.date,
              status: cell.status,
              value: cell.value,
              isBonus: isBonus,
            ),
          );
        } else {
          updatedCells.add(cell);
        }
      }
      return WeeklyConsistencyRow(
        kind: row.kind,
        label: row.label,
        semanticTitle: row.semanticTitle,
        unitLabel: row.unitLabel,
        available: row.available,
        partial: row.partial,
        cells: List.unmodifiable(updatedCells),
        targetValue: row.targetValue,
        partialNotice: row.partialNotice,
        scheduleKind: TrackingScheduleKind.flexibleWeekly,
        scheduleActive: true,
        expectedDays: expected,
        bonusDays: bonus,
      );
    }

    return row;
  }

  static WeeklyConsistencyRow _trainingConsistencyRow(
    HomeDashboardWeeklySummary summary,
  ) {
    final strengthOk = summary.workoutsAvailable;
    final cardioOk = summary.cardioAvailable;
    if (!strengthOk && !cardioOk) {
      return WeeklyConsistencyRow(
        kind: WeeklyConsistencyRowKind.training,
        label: 'Training',
        semanticTitle: 'Daily activity sessions',
        unitLabel: 'sessions',
        available: false,
        partial: false,
        cells: [
          for (final day in summary.days)
            WeeklyConsistencyCell(
              date: day.date,
              status: WeeklyConsistencyStatus.unavailable,
            ),
        ],
      );
    }

    var hadMixedDay = false;
    final cells = <WeeklyConsistencyCell>[];
    for (final day in summary.days) {
      if (strengthOk && !cardioOk) {
        final s = day.completedStrengthWorkouts;
        cells.add(
          s == null
              ? WeeklyConsistencyCell(
                  date: day.date,
                  status: summary.workoutsPartial
                      ? WeeklyConsistencyStatus.partial
                      : WeeklyConsistencyStatus.notRecorded,
                )
              : s > 0
              ? WeeklyConsistencyCell(
                  date: day.date,
                  status: WeeklyConsistencyStatus.recorded,
                  value: s,
                )
              : WeeklyConsistencyCell(
                  date: day.date,
                  status: WeeklyConsistencyStatus.notRecorded,
                  value: 0,
                ),
        );
      } else if (!strengthOk && cardioOk) {
        final c = day.cardioActivities;
        cells.add(
          c == null
              ? WeeklyConsistencyCell(
                  date: day.date,
                  status: summary.cardioPartial
                      ? WeeklyConsistencyStatus.partial
                      : WeeklyConsistencyStatus.notRecorded,
                )
              : c > 0
              ? WeeklyConsistencyCell(
                  date: day.date,
                  status: WeeklyConsistencyStatus.recorded,
                  value: c,
                )
              : WeeklyConsistencyCell(
                  date: day.date,
                  status: WeeklyConsistencyStatus.notRecorded,
                  value: 0,
                ),
        );
      } else {
        final s = day.completedStrengthWorkouts;
        final c = day.cardioActivities;
        if (s == null && c == null) {
          cells.add(
            WeeklyConsistencyCell(
              date: day.date,
              status: (summary.workoutsPartial || summary.cardioPartial)
                  ? WeeklyConsistencyStatus.partial
                  : WeeklyConsistencyStatus.notRecorded,
            ),
          );
        } else {
          if (s == null || c == null) hadMixedDay = true;
          final total = (s ?? 0) + (c ?? 0);
          if (total > 0) {
            cells.add(
              WeeklyConsistencyCell(
                date: day.date,
                status: WeeklyConsistencyStatus.recorded,
                value: total,
              ),
            );
          } else if (summary.workoutsPartial ||
              summary.cardioPartial ||
              s == null ||
              c == null) {
            cells.add(
              WeeklyConsistencyCell(
                date: day.date,
                status: WeeklyConsistencyStatus.partial,
              ),
            );
          } else {
            cells.add(
              WeeklyConsistencyCell(
                date: day.date,
                status: WeeklyConsistencyStatus.notRecorded,
                value: 0,
              ),
            );
          }
        }
      }
    }

    final String? notice;
    final String unitLabel;
    if (strengthOk && !cardioOk) {
      unitLabel = 'strength';
      notice = 'Showing strength only; cardio data is unavailable.';
    } else if (!strengthOk && cardioOk) {
      unitLabel = 'cardio';
      notice = 'Showing cardio only; strength data is unavailable.';
    } else {
      unitLabel = 'sessions';
      if (summary.workoutsPartial && summary.cardioPartial) {
        notice = 'Strength and cardio data are partial for this week.';
      } else if (summary.workoutsPartial) {
        notice = 'Strength data is partial for this week.';
      } else if (summary.cardioPartial) {
        notice = 'Cardio data is partial for this week.';
      } else if (hadMixedDay) {
        notice = 'Some days are missing one workout source.';
      } else {
        notice = null;
      }
    }

    return WeeklyConsistencyRow(
      kind: WeeklyConsistencyRowKind.training,
      label: 'Training',
      semanticTitle: 'Daily activity sessions',
      unitLabel: unitLabel,
      available: true,
      partial: summary.workoutsPartial || summary.cardioPartial || hadMixedDay,
      partialNotice: notice,
      cells: List.unmodifiable(cells),
    );
  }

  static WeeklyConsistencyRow _nutritionConsistencyRow(
    HomeDashboardWeeklySummary summary,
  ) {
    final available = summary.nutritionAvailable;
    final partial = summary.nutritionPartial;
    final cells = <WeeklyConsistencyCell>[
      for (final day in summary.days)
        if (!available)
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.unavailable,
          )
        else if ((day.nutritionEntries ?? 0) > 0 ||
            (day.consumedCaloriesKcal != null && day.consumedCaloriesKcal! > 0))
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.recorded,
            value: day.consumedCaloriesKcal?.round(),
          )
        else if (partial)
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.partial,
          )
        else
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.notRecorded,
          ),
    ];
    return WeeklyConsistencyRow(
      kind: WeeklyConsistencyRowKind.nutrition,
      label: 'Nutrition',
      semanticTitle: 'Daily calories',
      unitLabel: 'kcal',
      available: available,
      partial: available && partial,
      partialNotice: available && partial
          ? 'Nutrition data is partial for this week.'
          : null,
      cells: List.unmodifiable(cells),
    );
  }

  static WeeklyConsistencyRow _stepsConsistencyRow(
    HomeDashboardWeeklySummary summary,
  ) {
    final available = summary.stepsAvailable;
    final partial = summary.stepsPartial;
    final target = summary.stepsGoalAvailable ? summary.stepsGoal : null;
    final cells = <WeeklyConsistencyCell>[
      for (final day in summary.days)
        if (!available)
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.unavailable,
          )
        else if (day.steps == null)
          WeeklyConsistencyCell(
            date: day.date,
            status: partial
                ? WeeklyConsistencyStatus.partial
                : WeeklyConsistencyStatus.notRecorded,
          )
        else if (target != null)
          WeeklyConsistencyCell(
            date: day.date,
            status:
                StepGoalProgress.calculate(
                  recordedSteps: day.steps,
                  goal: target,
                ).goalReached
                ? WeeklyConsistencyStatus.goalMet
                : WeeklyConsistencyStatus.belowTarget,
            value: day.steps,
          )
        else
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.recorded,
            value: day.steps,
          ),
    ];
    return WeeklyConsistencyRow(
      kind: WeeklyConsistencyRowKind.steps,
      label: 'Steps',
      semanticTitle: 'Daily steps',
      unitLabel: 'steps',
      available: available,
      partial: available && partial,
      targetValue: target,
      partialNotice: available && partial
          ? 'Steps data is partial for this week.'
          : null,
      cells: List.unmodifiable(cells),
    );
  }

  static WeeklyConsistencyRow _hydrationConsistencyRow(
    HomeDashboardWeeklySummary summary,
  ) {
    final available = summary.hydrationAvailable;
    final partial = summary.hydrationPartial;
    final target =
        summary.hydrationGoalAvailable &&
            summary.hydrationGoalMl != null &&
            summary.hydrationGoalMl! > 0
        ? summary.hydrationGoalMl
        : null;
    final cells = <WeeklyConsistencyCell>[
      for (final day in summary.days)
        if (!available)
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.unavailable,
          )
        else if (day.hydrationMl == null || day.hydrationMl! <= 0)
          WeeklyConsistencyCell(
            date: day.date,
            status: partial
                ? WeeklyConsistencyStatus.partial
                : WeeklyConsistencyStatus.notRecorded,
          )
        else if (target != null)
          WeeklyConsistencyCell(
            date: day.date,
            status:
                DailyProgressGoalMetric.hydration
                    .evaluate(
                      actual: day.hydrationMl!.toDouble(),
                      target: target.toDouble(),
                    )
                    .isAchieved
                ? WeeklyConsistencyStatus.goalMet
                : WeeklyConsistencyStatus.belowTarget,
            value: day.hydrationMl,
          )
        else
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.recorded,
            value: day.hydrationMl,
          ),
    ];
    return WeeklyConsistencyRow(
      kind: WeeklyConsistencyRowKind.hydration,
      label: 'Hydration',
      semanticTitle: 'Daily hydration',
      unitLabel: 'ml',
      available: available,
      partial: available && partial,
      targetValue: target,
      partialNotice: available && partial
          ? 'Hydration data is partial for this week.'
          : null,
      cells: List.unmodifiable(cells),
    );
  }

  static WeeklyConsistencyRow _weightConsistencyRow(
    HomeDashboardWeeklySummary summary,
  ) {
    final available = summary.weightAvailable;
    final partial = summary.weightPartial;
    final cells = <WeeklyConsistencyCell>[
      for (final day in summary.days)
        if (!available)
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.unavailable,
          )
        else if (day.latestWeightKg != null)
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.recorded,
            value: day.latestWeightKg,
          )
        else if (partial)
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.partial,
          )
        else
          WeeklyConsistencyCell(
            date: day.date,
            status: WeeklyConsistencyStatus.notRecorded,
          ),
    ];
    return WeeklyConsistencyRow(
      kind: WeeklyConsistencyRowKind.weight,
      label: 'Weight',
      semanticTitle: 'Daily recorded weight',
      unitLabel: 'kg',
      available: available,
      partial: available && partial,
      partialNotice: available && partial
          ? 'Weight data is partial for this week.'
          : null,
      cells: List.unmodifiable(cells),
    );
  }

  static ({DateTime from, DateTime through}) bounds(
    DateTime selectedDate, {
    DateTime? now,
  }) {
    final local = selectedDate.toLocal();
    final todayValue = now ?? DateTime.now();
    final today = DateTime.utc(
      todayValue.year,
      todayValue.month,
      todayValue.day,
    );
    final selected = DateTime.utc(local.year, local.month, local.day);
    if (selected.isAfter(today)) {
      throw ArgumentError('A progress week cannot be in the future.');
    }
    final monday = selected.subtract(Duration(days: selected.weekday - 1));
    final sunday = monday.add(const Duration(days: 6));
    return (from: monday, through: sunday.isAfter(today) ? today : sunday);
  }

  static num? _sum(List<num?> values) {
    final known = values.whereType<num>().toList();
    if (known.isEmpty) return null;
    return known.fold<num>(0, (total, value) => total + value);
  }

  static (List<num?>, bool, bool) _values(
    HomeDashboardWeeklySummary summary,
    WeeklyProgressMetricKind kind,
  ) {
    final values = summary.days
        .map<num?>(
          (day) => switch (kind) {
            WeeklyProgressMetricKind.strengthWorkouts =>
              day.completedStrengthWorkouts,
            WeeklyProgressMetricKind.cardioSessions => day.cardioActivities,
            WeeklyProgressMetricKind.strengthDuration =>
              day.strengthDurationSeconds,
            WeeklyProgressMetricKind.cardioDuration =>
              day.cardioDurationSeconds,
            WeeklyProgressMetricKind.cardioDistance => day.cardioDistanceKm,
            WeeklyProgressMetricKind.calories => day.consumedCaloriesKcal,
            WeeklyProgressMetricKind.protein => day.proteinG,
            WeeklyProgressMetricKind.carbohydrates => day.carbohydratesG,
            WeeklyProgressMetricKind.fat => day.fatG,
            WeeklyProgressMetricKind.hydration => day.hydrationMl,
            WeeklyProgressMetricKind.steps => day.steps,
            WeeklyProgressMetricKind.weightMeasurements =>
              day.weightMeasurements,
          },
        )
        .toList();
    return (
      values,
      _sourceAvailable(summary, kind),
      _sourcePartial(summary, kind),
    );
  }

  static bool _sourceAvailable(
    HomeDashboardWeeklySummary summary,
    WeeklyProgressMetricKind kind,
  ) => switch (kind) {
    WeeklyProgressMetricKind.strengthWorkouts ||
    WeeklyProgressMetricKind.strengthDuration => summary.workoutsAvailable,
    WeeklyProgressMetricKind.cardioSessions ||
    WeeklyProgressMetricKind.cardioDuration ||
    WeeklyProgressMetricKind.cardioDistance => summary.cardioAvailable,
    WeeklyProgressMetricKind.calories ||
    WeeklyProgressMetricKind.protein ||
    WeeklyProgressMetricKind.carbohydrates ||
    WeeklyProgressMetricKind.fat => summary.nutritionAvailable,
    WeeklyProgressMetricKind.hydration => summary.hydrationAvailable,
    WeeklyProgressMetricKind.steps => summary.stepsAvailable,
    WeeklyProgressMetricKind.weightMeasurements => summary.weightAvailable,
  };

  static bool _sourcePartial(
    HomeDashboardWeeklySummary summary,
    WeeklyProgressMetricKind kind,
  ) => switch (kind) {
    WeeklyProgressMetricKind.strengthWorkouts ||
    WeeklyProgressMetricKind.strengthDuration => summary.workoutsPartial,
    WeeklyProgressMetricKind.cardioSessions ||
    WeeklyProgressMetricKind.cardioDuration ||
    WeeklyProgressMetricKind.cardioDistance => summary.cardioPartial,
    WeeklyProgressMetricKind.calories ||
    WeeklyProgressMetricKind.protein ||
    WeeklyProgressMetricKind.carbohydrates ||
    WeeklyProgressMetricKind.fat => summary.nutritionPartial,
    WeeklyProgressMetricKind.hydration => summary.hydrationPartial,
    WeeklyProgressMetricKind.steps => summary.stepsPartial,
    WeeklyProgressMetricKind.weightMeasurements => summary.weightPartial,
  };

  static int _recordedDays(
    HomeDashboardWeeklySummary summary,
    WeeklyProgressMetricKind kind, {
    int? limit,
  }) => _values(
    summary,
    kind,
  ).$1.take(limit ?? summary.days.length).whereType<num>().length;

  static bool _hasComparableCoverage(
    List<num?> current,
    List<num?> previous,
    WeeklyProgressMetricKind kind,
  ) {
    if (switch (kind) {
      WeeklyProgressMetricKind.strengthWorkouts ||
      WeeklyProgressMetricKind.cardioSessions ||
      WeeklyProgressMetricKind.strengthDuration ||
      WeeklyProgressMetricKind.cardioDuration => true,
      _ => false,
    }) {
      return true;
    }
    if (current.length != previous.length) return false;
    var hasComparableObservation = false;
    for (var index = 0; index < current.length; index++) {
      if ((current[index] == null) != (previous[index] == null)) return false;
      if (current[index] != null) hasComparableObservation = true;
    }
    return hasComparableObservation;
  }
}
