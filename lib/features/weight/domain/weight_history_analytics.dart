import 'weight_goal.dart';
import 'weight_record.dart';
import 'weight_repository.dart';

const int weightHistoryPageSize = 30;
const int weightHistoryMaxPages = 100;

enum WeightHistoryRange { sevenDays, thirtyDays, ninetyDays, allHistory }

extension WeightHistoryRangeValues on WeightHistoryRange {
  String get label => switch (this) {
    WeightHistoryRange.sevenDays => '7 days',
    WeightHistoryRange.thirtyDays => '30 days',
    WeightHistoryRange.ninetyDays => '90 days',
    WeightHistoryRange.allHistory => 'All history',
  };

  (DateTime from, DateTime through) bounds({DateTime? now}) {
    final value = now ?? DateTime.now();
    final today = DateTime.utc(value.year, value.month, value.day);
    final days = switch (this) {
      WeightHistoryRange.sevenDays => 7,
      WeightHistoryRange.thirtyDays => 30,
      WeightHistoryRange.ninetyDays => 90,
      WeightHistoryRange.allHistory => 0,
    };
    return (
      days == 0 ? DateTime.utc(1) : today.subtract(Duration(days: days - 1)),
      today,
    );
  }
}

final class WeightHistoryAnalytics {
  const WeightHistoryAnalytics({
    required this.recordsChronological,
    required this.startingWeightKg,
    required this.latestWeightKg,
    required this.changeKg,
    required this.changePercent,
    required this.highestWeightKg,
    required this.lowestWeightKg,
    required this.averageWeightKg,
    required this.measurementCount,
    required this.isPartial,
  });

  final List<WeightRecord> recordsChronological;
  final double? startingWeightKg;
  final double? latestWeightKg;
  final double? changeKg;
  final double? changePercent;
  final double? highestWeightKg;
  final double? lowestWeightKg;
  final double? averageWeightKg;
  final int measurementCount;
  final bool isPartial;

  factory WeightHistoryAnalytics.calculate(
    Iterable<WeightRecord> input, {
    bool isPartial = false,
  }) {
    final byId = <String, WeightRecord>{};
    for (final record in input) {
      if (record.weightKg.isFinite && record.weightKg > 0) {
        byId[record.id] = record;
      }
    }
    final chronological = byId.values.toList()
      ..sort((a, b) {
        final date = a.measuredOn.compareTo(b.measuredOn);
        return date != 0 ? date : a.id.compareTo(b.id);
      });
    if (chronological.isEmpty) {
      return WeightHistoryAnalytics(
        recordsChronological: const [],
        startingWeightKg: null,
        latestWeightKg: null,
        changeKg: null,
        changePercent: null,
        highestWeightKg: null,
        lowestWeightKg: null,
        averageWeightKg: null,
        measurementCount: 0,
        isPartial: isPartial,
      );
    }
    final values = chronological.map((r) => r.weightKg).toList();
    final first = values.first;
    final latest = values.last;
    final hasPeriodComparison = values.length >= 2;
    final change = hasPeriodComparison ? latest - first : null;
    return WeightHistoryAnalytics(
      recordsChronological: List.unmodifiable(chronological),
      startingWeightKg: first,
      latestWeightKg: latest,
      changeKg: change,
      changePercent: hasPeriodComparison && first > 0
          ? change! / first * 100
          : null,
      highestWeightKg: values.reduce((a, b) => a > b ? a : b),
      lowestWeightKg: values.reduce((a, b) => a < b ? a : b),
      averageWeightKg: values.reduce((a, b) => a + b) / values.length,
      measurementCount: values.length,
      isPartial: isPartial,
    );
  }
}

final class WeightGoalProgress {
  const WeightGoalProgress({
    required this.latestWeightKg,
    required this.targetWeightKg,
    required this.differenceKg,
    required this.fraction,
    required this.isComplete,
    this.startingWeightKg,
  });

  final double latestWeightKg;
  final double targetWeightKg;
  final double differenceKg;
  final double? fraction;
  final bool isComplete;
  final double? startingWeightKg;

  static WeightGoalProgress? calculate({
    required WeightGoal? goal,
    required WeightHistoryAnalytics analytics,
    required double? latestWeightKg,
    double? baselineWeightKg,
    bool insufficientMeasurements = false,
  }) {
    if (goal == null || latestWeightKg == null || !latestWeightKg.isFinite) {
      return null;
    }
    final target = goal.targetWeightKg;
    final difference = latestWeightKg - target;
    final double? start;
    if (baselineWeightKg != null &&
        baselineWeightKg.isFinite &&
        baselineWeightKg > 0) {
      start = baselineWeightKg;
    } else if (goal.startingWeightKg != null &&
        !insufficientMeasurements &&
        analytics.measurementCount >= 1) {
      start = goal.startingWeightKg;
    } else if (analytics.measurementCount >= 2) {
      start = analytics.startingWeightKg;
    } else {
      start = null;
    }
    if (insufficientMeasurements || start == null) {
      return WeightGoalProgress(
        latestWeightKg: latestWeightKg,
        startingWeightKg: start,
        targetWeightKg: target,
        differenceKg: difference,
        fraction: null,
        isComplete: false,
      );
    }
    final span = target - start;
    final complete =
        difference.abs() < 0.005 ||
        (span > 0 && latestWeightKg > target) ||
        (span < 0 && latestWeightKg < target);
    final fraction = complete
        ? 1.0
        : span.abs() < 0.005
        ? null
        : ((latestWeightKg - start) / span).clamp(0.0, 1.0).toDouble();
    return WeightGoalProgress(
      latestWeightKg: latestWeightKg,
      startingWeightKg: start,
      targetWeightKg: target,
      differenceKg: difference,
      fraction: fraction,
      isComplete: complete,
    );
  }
}

/// Reads history using bounded exclusive cursor pages, stopping after a
/// reasonable safety limit. The result is oldest-first for charting.
Future<WeightResult<WeightHistoryAnalytics>> loadWeightHistoryAnalytics({
  required WeightRecordRepository repository,
  required WeightHistoryRange range,
  int pageSize = weightHistoryPageSize,
  int maxPages = weightHistoryMaxPages,
  DateTime? now,
}) async {
  final (from, through) = range.bounds(now: now);
  final records = <String, WeightRecord>{};
  DateTime? beforeDate;
  String? beforeId;
  var hasMore = false;

  for (var pageNumber = 0; pageNumber < maxPages; pageNumber++) {
    WeightResult<List<WeightRecord>> result;
    try {
      result = await repository.listHistory(
        from: from,
        through: through,
        beforeDate: beforeDate,
        beforeId: beforeId,
        limit: pageSize,
      );
    } on Object {
      if (records.isEmpty) {
        return const WeightFailure(WeightFailureKind.unavailable);
      }
      hasMore = true;
      break;
    }
    if (result case WeightFailure<List<WeightRecord>>(:final kind)) {
      if (records.isEmpty) return WeightFailure(kind);
      hasMore = true;
      break;
    }
    final page = (result as WeightSuccess<List<WeightRecord>>).value;
    if (page.length > pageSize) {
      if (records.isEmpty) {
        return const WeightFailure(WeightFailureKind.invalidData);
      }
      hasMore = true;
      break;
    }
    if (page.isEmpty) {
      hasMore = false;
      break;
    }
    var ordered = true;
    for (var index = 1; index < page.length; index++) {
      final previous = page[index - 1];
      final current = page[index];
      if (!(current.measuredOn.isBefore(previous.measuredOn) ||
          (current.measuredOn == previous.measuredOn &&
              current.id.compareTo(previous.id) < 0))) {
        ordered = false;
        break;
      }
    }
    final cursorAdvanced =
        beforeDate == null ||
        page.first.measuredOn.isBefore(beforeDate) ||
        (page.first.measuredOn == beforeDate &&
            page.first.id.compareTo(beforeId!) < 0);
    if (!ordered || !cursorAdvanced) {
      if (records.isEmpty) {
        return const WeightFailure(WeightFailureKind.invalidData);
      }
      hasMore = true;
      break;
    }
    var inBounds = true;
    for (final record in page) {
      if (record.measuredOn.isBefore(from) ||
          record.measuredOn.isAfter(through)) {
        inBounds = false;
        break;
      }
    }
    if (!inBounds) {
      if (records.isEmpty) {
        return const WeightFailure(WeightFailureKind.invalidData);
      }
      hasMore = true;
      break;
    }
    for (final record in page) {
      records.putIfAbsent(record.id, () => record);
    }
    final last = page.last;
    beforeDate = last.measuredOn;
    beforeId = last.id;
    hasMore = page.length == pageSize;
    if (!hasMore) break;
  }

  return WeightSuccess(
    WeightHistoryAnalytics.calculate(records.values, isPartial: hasMore),
  );
}
