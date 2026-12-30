import 'daily_step_record.dart';
import 'daily_steps_values.dart';
import 'step_goal.dart';
import 'step_goal_history_entry.dart';

/// User-facing streak state derived from authoritative daily step totals and
/// effective-dated daily step goals.
enum StepGoalStreakStatus {
  /// No current goal and no effective-dated goal history exist.
  noGoal,

  /// Required remote history could not be loaded; avoids claiming a broken streak.
  unavailable,

  /// Today's authoritative step total reached or exceeded today's effective goal.
  completedToday,

  /// Yesterday met its goal; today has not ended yet so the streak remains active.
  inProgressWithActiveStreak,

  /// Today is still in progress and there is no active streak carried from yesterday.
  inProgressNoStreak,

  /// A past eligible day with a known effective goal was missed.
  broken,
}

/// Immutable result of dynamic effective-dated step-goal streak evaluation.
final class StepGoalStreakResult {
  const StepGoalStreakResult({
    required this.status,
    required this.currentStreak,
    required this.longestStreak,
    required this.todaySteps,
    required this.todayGoal,
    required this.todayCompleted,
    required this.yesterdayCompleted,
    required this.isPartial,
    required this.hasApproximateGoalBoundary,
    this.effectiveGoalHistoryStart,
    this.completedDates = const <DateTime>{},
  });

  final StepGoalStreakStatus status;

  /// Consecutive completed days ending today (or yesterday while today is still
  /// in progress). `null` when unavailable or no goal is configured.
  final int? currentStreak;

  /// Longest consecutive completed-day run within available history. `null` when
  /// unavailable or no goal is configured.
  final int? longestStreak;

  final int? todaySteps;
  final int? todayGoal;
  final bool todayCompleted;
  final bool yesterdayCompleted;

  /// True when remote records or goal history could not be loaded completely.
  final bool isPartial;

  /// True when a current goal exists in `daily_step_goals` without explicit
  /// effective-dated history entries, so only today uses the current target
  /// rather than retroactively awarding unverified past days.
  final bool hasApproximateGoalBoundary;

  /// Earliest known `effective_date` from `daily_step_goal_history`, if any.
  final DateTime? effectiveGoalHistoryStart;

  /// Unmodifiable set of date-only UTC carriers that met their effective goal.
  final Set<DateTime> completedDates;

  double? get todayProgressFraction {
    final goal = todayGoal;
    final steps = todaySteps;
    if (goal == null || goal <= 0 || steps == null) return null;
    return (steps / goal).clamp(0.0, 1.0);
  }

  int? get todayRemainingSteps {
    final goal = todayGoal;
    final steps = todaySteps;
    if (goal == null || goal <= 0 || steps == null) return null;
    final remaining = goal - steps;
    return remaining > 0 ? remaining : 0;
  }
}

/// Pure-Dart dynamic step-goal streak calculator.
///
/// Key invariants:
/// - Never assumes or hardcodes a default step target.
/// - Evaluates every calendar date against the effective target in force on
///   that date (`effectiveDate <= date`).
/// - Never retroactively applies today's goal to dates prior to the earliest
///   recorded goal-history entry.
/// - Preserves yesterday's completed streak while today is still in progress.
/// - Supports history extending beyond 30 days.
abstract final class StepGoalStreakCalculator {
  /// Returns the daily step target effective on [date], or `null` if no goal
  /// was known to be active on that date.
  static int? resolveEffectiveGoal({
    required DateTime date,
    required List<StepGoalHistoryEntry> sortedHistoryAscending,
    StepGoal? currentGoal,
    required DateTime today,
  }) {
    final targetDate = stepsCalendarDate(date);
    final normalizedToday = stepsCalendarDate(today);

    if (sortedHistoryAscending.isEmpty) {
      // Conservative backfill rule: without history rows, only today may use
      // the live current goal. Earlier dates are never awarded retroactively.
      if (targetDate == normalizedToday) {
        return currentGoal?.dailyTarget;
      }
      return null;
    }

    int? resolved;
    for (final entry in sortedHistoryAscending) {
      if (!entry.effectiveDate.isAfter(targetDate)) {
        resolved = entry.dailyTarget;
      } else {
        break;
      }
    }
    if (resolved == null && targetDate == normalizedToday) {
      return currentGoal?.dailyTarget;
    }
    return resolved;
  }

  /// Calculates dynamic current/longest streaks across arbitrary history depth.
  static StepGoalStreakResult calculate({
    required Iterable<DailyStepRecord> records,
    required List<StepGoalHistoryEntry> goalHistory,
    StepGoal? currentGoal,
    DateTime? todayOverride,
    int? liveTodaySteps,
    Map<DateTime, int>? localPendingStepsByDate,
    bool isPartial = false,
    bool historyUnavailable = false,
  }) {
    final today = stepsCalendarDate(todayOverride ?? DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));

    final sortedHistory = _normalizeHistory(goalHistory);
    final hasApproximateBoundary = sortedHistory.isEmpty && currentGoal != null;
    final historyStart = sortedHistory.isEmpty
        ? null
        : sortedHistory.first.effectiveDate;
    final todayGoal = resolveEffectiveGoal(
      date: today,
      sortedHistoryAscending: sortedHistory,
      currentGoal: currentGoal,
      today: today,
    );

    if (historyUnavailable) {
      return StepGoalStreakResult(
        status: StepGoalStreakStatus.unavailable,
        currentStreak: null,
        longestStreak: null,
        todaySteps: liveTodaySteps,
        todayGoal: todayGoal,
        todayCompleted:
            todayGoal != null &&
            liveTodaySteps != null &&
            liveTodaySteps >= todayGoal,
        yesterdayCompleted: false,
        isPartial: true,
        hasApproximateGoalBoundary: hasApproximateBoundary,
        effectiveGoalHistoryStart: historyStart,
      );
    }

    if (sortedHistory.isEmpty && currentGoal == null) {
      return StepGoalStreakResult(
        status: StepGoalStreakStatus.noGoal,
        currentStreak: null,
        longestStreak: null,
        todaySteps: liveTodaySteps,
        todayGoal: null,
        todayCompleted: false,
        yesterdayCompleted: false,
        isPartial: isPartial,
        hasApproximateGoalBoundary: false,
      );
    }

    // Merge remote records with optional local unsynced totals and live today.
    final stepsByDate = <DateTime, int>{};
    for (final record in records) {
      final date = stepsCalendarDate(record.calendarDate);
      if (date.isAfter(today)) continue;
      stepsByDate[date] = record.stepCount;
    }
    if (localPendingStepsByDate != null) {
      for (final entry in localPendingStepsByDate.entries) {
        final date = stepsCalendarDate(entry.key);
        if (date.isAfter(today)) continue;
        final value = entry.value;
        if (value < 0) continue;
        stepsByDate[date] = value;
      }
    }
    if (liveTodaySteps != null && liveTodaySteps >= 0) {
      stepsByDate[today] = liveTodaySteps;
    }

    final completedDates = <DateTime>{};
    final dates = stepsByDate.keys.toList()..sort();
    for (final date in dates) {
      final steps = stepsByDate[date]!;
      final effectiveGoal = resolveEffectiveGoal(
        date: date,
        sortedHistoryAscending: sortedHistory,
        currentGoal: currentGoal,
        today: today,
      );
      if (effectiveGoal != null && steps >= effectiveGoal) {
        completedDates.add(date);
      }
    }

    final effectiveTodaySteps = stepsByDate[today];
    final todayCompleted = completedDates.contains(today);
    final yesterdayCompleted = completedDates.contains(yesterday);
    final yesterdayGoal = resolveEffectiveGoal(
      date: yesterday,
      sortedHistoryAscending: sortedHistory,
      currentGoal: currentGoal,
      today: today,
    );

    final longest = _longestConsecutiveRun(completedDates);
    int? current;
    if (todayCompleted) {
      current = _trailingRun(completedDates, anchor: today);
    } else if (yesterdayCompleted) {
      current = _trailingRun(completedDates, anchor: yesterday);
    } else if (isPartial) {
      current = null;
    } else {
      current = 0;
    }

    final StepGoalStreakStatus status;
    if (todayCompleted) {
      status = StepGoalStreakStatus.completedToday;
    } else if (yesterdayCompleted) {
      status = StepGoalStreakStatus.inProgressWithActiveStreak;
    } else if (isPartial) {
      status = StepGoalStreakStatus.unavailable;
    } else if (yesterdayGoal != null && !yesterdayCompleted) {
      status = StepGoalStreakStatus.broken;
    } else {
      status = StepGoalStreakStatus.inProgressNoStreak;
    }

    return StepGoalStreakResult(
      status: status,
      currentStreak: current,
      longestStreak: isPartial && longest == 0 ? null : longest,
      todaySteps: effectiveTodaySteps,
      todayGoal: todayGoal,
      todayCompleted: todayCompleted,
      yesterdayCompleted: yesterdayCompleted,
      isPartial: isPartial,
      hasApproximateGoalBoundary: hasApproximateBoundary,
      effectiveGoalHistoryStart: historyStart,
      completedDates: Set<DateTime>.unmodifiable(completedDates),
    );
  }

  static List<StepGoalHistoryEntry> _normalizeHistory(
    List<StepGoalHistoryEntry> input,
  ) {
    if (input.isEmpty) return const <StepGoalHistoryEntry>[];
    final byDate = <DateTime, StepGoalHistoryEntry>{};
    for (final entry in input) {
      final date = stepsCalendarDate(entry.effectiveDate);
      final existing = byDate[date];
      if (existing == null || !entry.updatedAt.isBefore(existing.updatedAt)) {
        byDate[date] = entry;
      }
    }
    final sorted = byDate.values.toList()
      ..sort((a, b) => a.effectiveDate.compareTo(b.effectiveDate));
    return sorted;
  }

  static int _longestConsecutiveRun(Set<DateTime> completedDates) {
    if (completedDates.isEmpty) return 0;
    final sorted = completedDates.toList()..sort();
    var best = 1;
    var run = 1;
    for (var i = 1; i < sorted.length; i++) {
      final diffDays = sorted[i].difference(sorted[i - 1]).inDays;
      if (diffDays == 1) {
        run++;
        if (run > best) best = run;
      } else if (diffDays > 1) {
        run = 1;
      }
    }
    return best;
  }

  static int _trailingRun(
    Set<DateTime> completedDates, {
    required DateTime anchor,
  }) {
    var run = 0;
    var cursor = anchor;
    while (completedDates.contains(cursor)) {
      run++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return run;
  }
}
