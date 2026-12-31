import 'cardio_activity.dart';

/// Aggregate values for the selected activity window. Recorded counts preserve
/// the distinction between a missing measurement and an explicitly saved 0.
final class CardioMetricTotal {
  const CardioMetricTotal({required this.value, required this.recordedCount});

  final num value;
  final int recordedCount;

  bool isCompleteFor(int activityCount) => recordedCount == activityCount;
  bool get hasRecordedValues => recordedCount > 0;
}

final class CardioActivityTypeAnalytics {
  const CardioActivityTypeAnalytics({
    required this.activityType,
    required this.activityCount,
    required this.durationSeconds,
    required this.distance,
    required this.calories,
  });

  final CardioActivityType activityType;
  final int activityCount;
  final int durationSeconds;
  final CardioMetricTotal distance;
  final CardioMetricTotal calories;

  Map<String, Object?> toJson() => {
    'activity_type_id': activityType.id,
    'activity_count': activityCount,
    'duration_seconds': durationSeconds,
    'distance_value': distance.value,
    'distance_recorded_count': distance.recordedCount,
    'calories_value': calories.value,
    'calories_recorded_count': calories.recordedCount,
  };
}

final class CardioAnalytics {
  const CardioAnalytics({
    required this.activityCount,
    required this.durationSeconds,
    required this.distance,
    required this.calories,
    required this.byType,
  });

  final int activityCount;
  final int durationSeconds;
  final CardioMetricTotal distance;
  final CardioMetricTotal calories;
  final List<CardioActivityTypeAnalytics> byType;

  Map<String, Object?> toJson() => {
    'activity_count': activityCount,
    'duration_seconds': durationSeconds,
    'distance_value': distance.value,
    'distance_recorded_count': distance.recordedCount,
    'calories_value': calories.value,
    'calories_recorded_count': calories.recordedCount,
    'by_type': [for (final item in byType) item.toJson()],
  };

  factory CardioAnalytics.fromJson(Map<String, dynamic> json) {
    int integer(Object? value) {
      final parsed = value is num ? value.toInt() : int.tryParse('$value');
      if (parsed == null || parsed < 0) {
        throw const CardioValidationException('analytics');
      }
      return parsed;
    }

    num number(Object? value) {
      final parsed = value is num ? value : num.tryParse('$value');
      if (parsed == null || !parsed.isFinite || parsed < 0) {
        throw const CardioValidationException('analytics');
      }
      return parsed;
    }

    CardioMetricTotal metric(Map<String, dynamic> row, String prefix) =>
        CardioMetricTotal(
          value: number(row['${prefix}_value']),
          recordedCount: integer(row['${prefix}_recorded_count']),
        );

    final count = integer(json['activity_count']);
    final typeRows = json['by_type'];
    if (typeRows is! List) throw const CardioValidationException('analytics');
    final byType =
        typeRows.map((raw) {
          if (raw is! Map) throw const CardioValidationException('analytics');
          final row = Map<String, dynamic>.from(raw);
          return CardioActivityTypeAnalytics(
            activityType: CardioActivityType.fromId(
              row['activity_type_id'] as String,
            ),
            activityCount: integer(row['activity_count']),
            durationSeconds: integer(row['duration_seconds']),
            distance: metric(row, 'distance'),
            calories: metric(row, 'calories'),
          );
        }).toList()..sort(
          (a, b) => a.activityType.index.compareTo(b.activityType.index),
        );

    final result = CardioAnalytics(
      activityCount: count,
      durationSeconds: integer(json['duration_seconds']),
      distance: metric(json, 'distance'),
      calories: metric(json, 'calories'),
      byType: List.unmodifiable(byType),
    );
    if (result.byType.fold<int>(0, (sum, row) => sum + row.activityCount) !=
            count ||
        result.distance.recordedCount > count ||
        result.calories.recordedCount > count ||
        result.byType.any(
          (row) =>
              row.distance.recordedCount > row.activityCount ||
              row.calories.recordedCount > row.activityCount,
        )) {
      throw const CardioValidationException('analytics');
    }
    return result;
  }
}
