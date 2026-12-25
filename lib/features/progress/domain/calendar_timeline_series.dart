import 'dart:math' as math;

import 'goal_completion_analytics.dart';
import 'progress_analytics_range.dart';

/// Bucket resolution used for calendar-aligned Progress charts.
enum TimelineAggregation { daily, weekly }

/// How multiple observations inside a calendar bucket are combined.
enum TimelineBucketMode { sum, average, max, count }

/// Nice, duplicate-free Y-axis bounds and tick labels for Progress timeline
/// charts. Small decimal ranges retain precision so distinct ticks never
/// collapse onto identical labels.
final class CalendarTimelineAxis {
  const CalendarTimelineAxis._({
    required this.max,
    required this.step,
    required this.divisions,
    required this.ticks,
    required this.labels,
  });

  factory CalendarTimelineAxis.fromMaximum(
    double maximum, {
    bool integer = false,
  }) {
    final safeMax = !maximum.isFinite || maximum < 0 ? 0.0 : maximum;
    if (safeMax == 0) {
      if (integer) {
        return const CalendarTimelineAxis._(
          max: 4.0,
          step: 1.0,
          divisions: 4,
          ticks: [4.0, 3.0, 2.0, 1.0, 0.0],
          labels: ['4', '3', '2', '1', '0'],
        );
      }
      return const CalendarTimelineAxis._(
        max: 1.0,
        step: 0.25,
        divisions: 4,
        ticks: [1.0, 0.75, 0.5, 0.25, 0.0],
        labels: ['1', '0.75', '0.5', '0.25', '0'],
      );
    }

    const baseDivisions = 4;
    final multipliers = integer
        ? const <double>[1, 2, 5, 10]
        : const <double>[1, 2, 2.5, 5, 10];
    final desiredMax = safeMax * 1.08;
    final rawStep = desiredMax / baseDivisions;
    final exponent = (math.log(rawStep) / math.ln10).floor();
    final magnitude = math.pow(10, exponent).toDouble();
    final normalized = rawStep / magnitude;

    var chosenMultiplier = multipliers.last;
    for (final multiplier in multipliers) {
      if (normalized <= multiplier + 1e-12) {
        chosenMultiplier = multiplier;
        break;
      }
    }

    var step = chosenMultiplier * magnitude;
    if (integer && step < 1.0) {
      step = 1.0;
    } else if (integer) {
      step = step.ceilToDouble();
    }
    final divisions = 3 * step >= desiredMax ? 3 : baseDivisions;
    final top = step * divisions;
    final decimals = integer ? 0 : _tickDecimals(step);

    final ticks = List<double>.unmodifiable([
      for (var index = 0; index <= divisions; index++)
        index == divisions ? 0.0 : step * (divisions - index),
    ]);
    final labels = List<String>.unmodifiable([
      for (final tick in ticks) _formatTick(tick, decimals),
    ]);

    return CalendarTimelineAxis._(
      max: top,
      step: step,
      divisions: divisions,
      ticks: ticks,
      labels: labels,
    );
  }

  factory CalendarTimelineAxis.forSeries({
    required Iterable<double?> values,
    double? target,
    bool integer = false,
  }) {
    var maximum = target != null && target.isFinite && target > 0
        ? target
        : 0.0;
    for (final value in values) {
      if (value != null && value.isFinite && value > maximum) {
        maximum = value;
      }
    }
    return CalendarTimelineAxis.fromMaximum(maximum, integer: integer);
  }

  final double max;
  final double step;
  final int divisions;
  final List<double> ticks;
  final List<String> labels;
}

/// One contiguous calendar slot (day or week span).
///
/// A `null` [value] strictly indicates no recorded data for this slot.
/// An explicit recorded zero has `value == 0` and `recordedCount >= 1`.
final class CalendarTimelineBucket {
  CalendarTimelineBucket({
    required DateTime start,
    required DateTime end,
    required this.value,
    required this.recordedCount,
  }) : start = _calendarDate(start),
       end = _calendarDate(end);

  /// Inclusive start date (UTC carrier preserving local calendar components).
  final DateTime start;

  /// Inclusive end date (UTC carrier preserving local calendar components).
  final DateTime end;

  /// Aggregated numeric value, or `null` when no records exist in this slot.
  final double? value;

  /// Number of observations aggregated into this slot.
  final int recordedCount;

  bool get hasData => value != null && recordedCount > 0;

  bool get isExplicitZero => hasData && value == 0;

  bool get isSingleDay => start == end;

  bool isAtOrAbove(double? target) =>
      hasData &&
      !isExplicitZero &&
      target != null &&
      target.isFinite &&
      target > 0 &&
      (value! - target) >= -kGoalComparisonEpsilon;

  bool isAbove(double? target) =>
      hasData &&
      target != null &&
      target.isFinite &&
      target > 0 &&
      (value! - target) > kGoalComparisonEpsilon;
}

/// Calendar-aligned time series over a selected [ProgressAnalyticsRange].
///
/// Missing dates or weeks are retained explicitly with `value == null` rather
/// than compressed or converted to zero.
final class CalendarTimelineSeries {
  const CalendarTimelineSeries({
    required this.buckets,
    required this.aggregation,
    required this.start,
    required this.end,
    required this.weekSpan,
    required this.isPartial,
  });

  final List<CalendarTimelineBucket> buckets;
  final TimelineAggregation aggregation;
  final DateTime start;
  final DateTime end;

  /// Number of weeks per bucket when [aggregation] is weekly.
  final int weekSpan;
  final bool isPartial;

  int get recordedBucketCount => buckets.where((b) => b.hasData).length;

  int get missingBucketCount => buckets.where((b) => !b.hasData).length;

  bool get hasAnyData => recordedBucketCount > 0;

  bool get isSingleObservation => recordedBucketCount == 1;

  double? get maxValue {
    double? highest;
    for (final bucket in buckets) {
      final v = bucket.value;
      if (v == null || !v.isFinite) continue;
      if (highest == null || v > highest) highest = v;
    }
    return highest;
  }

  /// Resolves the canonical aggregation granularity for [range].
  /// - 7 days & 30 days: daily
  /// - 90 days & All history: weekly
  static TimelineAggregation defaultAggregationFor(
    ProgressAnalyticsRange range,
  ) => switch (range) {
    ProgressAnalyticsRange.sevenDays ||
    ProgressAnalyticsRange.thirtyDays => TimelineAggregation.daily,
    ProgressAnalyticsRange.ninetyDays ||
    ProgressAnalyticsRange.allHistory => TimelineAggregation.weekly,
  };

  /// Builds a calendar-aligned timeline series without silently truncating
  /// longer ranges. When [aggregation] is weekly and total weeks exceed
  /// [maxWeeklyBuckets], consecutive weeks are grouped into equal [weekSpan]
  /// buckets so the full span from earliest to latest remains visible.
  static CalendarTimelineSeries build({
    required Iterable<({DateTime date, double value})> observations,
    required ProgressAnalyticsRange range,
    TimelineAggregation? aggregation,
    TimelineBucketMode mode = TimelineBucketMode.sum,
    DateTime? now,
    DateTime? earliestDate,
    DateTime? endDate,
    int maxWeeklyBuckets = 52,
    bool isPartial = false,
  }) {
    final effectiveAggregation = aggregation ?? defaultAggregationFor(range);
    final localNow = now ?? DateTime.now();
    final today = _calendarDate(endDate ?? localNow);

    final valid = <({DateTime date, double value})>[];
    for (final item in observations) {
      if (!item.value.isFinite) continue;
      valid.add((date: _calendarDate(item.date), value: item.value));
    }

    final DateTime rawStart;
    final DateTime rawEnd;
    if (range == ProgressAnalyticsRange.allHistory) {
      if (valid.isEmpty) {
        final fallback = _calendarDate(earliestDate ?? today);
        return CalendarTimelineSeries(
          buckets: const [],
          aggregation: effectiveAggregation,
          start: fallback,
          end: today,
          weekSpan: 1,
          isPartial: isPartial,
        );
      }
      final minObs = valid
          .map((e) => e.date)
          .reduce((a, b) => a.isBefore(b) ? a : b);
      final maxObs = valid
          .map((e) => e.date)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      rawStart =
          earliestDate != null && _calendarDate(earliestDate).isBefore(minObs)
          ? _calendarDate(earliestDate)
          : minObs;
      rawEnd = maxObs.isAfter(today) ? maxObs : today;
    } else {
      final bounds = range.calendarBounds(now: today);
      rawStart = bounds.from;
      rawEnd = bounds.through;
    }

    final filtered = valid
        .where((e) => !e.date.isBefore(rawStart) && !e.date.isAfter(rawEnd))
        .toList();

    if (effectiveAggregation == TimelineAggregation.daily) {
      final grouped = <DateTime, List<double>>{};
      for (final item in filtered) {
        grouped.putIfAbsent(item.date, () => []).add(item.value);
      }
      final totalDays = rawEnd.difference(rawStart).inDays + 1;
      final buckets = <CalendarTimelineBucket>[];
      for (var offset = 0; offset < totalDays; offset++) {
        final day = DateTime.utc(
          rawStart.year,
          rawStart.month,
          rawStart.day + offset,
        );
        final vals = grouped[day];
        buckets.add(
          CalendarTimelineBucket(
            start: day,
            end: day,
            value: vals == null ? null : _combine(vals, mode),
            recordedCount: vals?.length ?? 0,
          ),
        );
      }
      return CalendarTimelineSeries(
        buckets: List.unmodifiable(buckets),
        aggregation: TimelineAggregation.daily,
        start: rawStart,
        end: rawEnd,
        weekSpan: 1,
        isPartial: isPartial,
      );
    }

    // Weekly (Monday-aligned) aggregation.
    final startMonday = _mondayOf(rawStart);
    final endMonday = _mondayOf(rawEnd);
    final totalWeeks = (endMonday.difference(startMonday).inDays ~/ 7) + 1;
    final safeMax = math.max(4, maxWeeklyBuckets);
    final weekSpan = totalWeeks <= safeMax ? 1 : (totalWeeks / safeMax).ceil();

    final grouped = <int, List<double>>{};
    for (final item in filtered) {
      final weekOffset =
          _mondayOf(item.date).difference(startMonday).inDays ~/ 7;
      if (weekOffset < 0) continue;
      final bucketIndex = weekOffset ~/ weekSpan;
      grouped.putIfAbsent(bucketIndex, () => []).add(item.value);
    }

    final bucketCount = ((totalWeeks - 1) ~/ weekSpan) + 1;
    final buckets = <CalendarTimelineBucket>[];
    for (var index = 0; index < bucketCount; index++) {
      final bStart = DateTime.utc(
        startMonday.year,
        startMonday.month,
        startMonday.day + index * weekSpan * 7,
      );
      final rawBEnd = DateTime.utc(
        bStart.year,
        bStart.month,
        bStart.day + weekSpan * 7 - 1,
      );
      final clampedStart = bStart.isBefore(rawStart) ? rawStart : bStart;
      final clampedEnd = rawBEnd.isAfter(rawEnd) ? rawEnd : rawBEnd;
      final vals = grouped[index];
      buckets.add(
        CalendarTimelineBucket(
          start: clampedStart,
          end: clampedEnd,
          value: vals == null ? null : _combine(vals, mode),
          recordedCount: vals?.length ?? 0,
        ),
      );
    }

    return CalendarTimelineSeries(
      buckets: List.unmodifiable(buckets),
      aggregation: TimelineAggregation.weekly,
      start: rawStart,
      end: rawEnd,
      weekSpan: weekSpan,
      isPartial: isPartial,
    );
  }
}

double _combine(List<double> values, TimelineBucketMode mode) => switch (mode) {
  TimelineBucketMode.sum => values.fold<double>(0, (a, b) => a + b),
  TimelineBucketMode.average =>
    values.fold<double>(0, (a, b) => a + b) / values.length,
  TimelineBucketMode.max => values.reduce((a, b) => a > b ? a : b),
  TimelineBucketMode.count => values.length.toDouble(),
};

DateTime _calendarDate(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

DateTime _mondayOf(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day - (date.weekday - 1));

int _tickDecimals(double step) {
  if (step >= 1 && (step - step.roundToDouble()).abs() < 1e-9) return 0;
  for (var decimals = 1; decimals <= 4; decimals++) {
    final factor = math.pow(10, decimals);
    if ((step * factor - (step * factor).roundToDouble()).abs() < 1e-6) {
      return decimals;
    }
  }
  return 2;
}

String _formatTick(double value, int decimals) {
  final rounded = value.abs() < 1e-9 ? 0.0 : value;
  if (decimals == 0) {
    final intVal = rounded.round();
    if (intVal.abs() >= 1000) {
      final digits = intVal.abs().toString();
      final buffer = StringBuffer();
      if (intVal < 0) buffer.write('-');
      for (var i = 0; i < digits.length; i++) {
        if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
        buffer.write(digits[i]);
      }
      return buffer.toString();
    }
    return intVal.toString();
  }
  final text = rounded.toStringAsFixed(decimals);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}
