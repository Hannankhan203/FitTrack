import '../../home/domain/home_dashboard.dart';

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
  });

  final HomeDashboardWeeklySummary current;
  final HomeDashboardWeeklySummary? previous;
  final int comparisonDayCount;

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
