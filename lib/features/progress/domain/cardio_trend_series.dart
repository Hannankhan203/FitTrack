import '../../cardio/domain/cardio_activity.dart';
import '../../workouts/domain/workout_analytics.dart';

final class CardioTrendSeries {
  const CardioTrendSeries({
    required this.activities,
    required this.durationSeconds,
    required this.distanceKm,
    required this.isPartial,
    required this.activitiesWithDistance,
  });

  final List<WorkoutMetricPoint> activities;
  final List<WorkoutMetricPoint> durationSeconds;
  final List<WorkoutMetricPoint> distanceKm;
  final bool isPartial;
  final int activitiesWithDistance;

  bool get hasAnyData => activities.isNotEmpty;

  factory CardioTrendSeries.calculate(
    Iterable<CardioActivity> input, {
    bool isPartial = false,
  }) {
    final unique = <String, CardioActivity>{};
    for (final row in input) {
      unique.putIfAbsent(row.id, () => row);
    }
    final byDate = <DateTime, List<CardioActivity>>{};
    for (final row in unique.values) {
      final local = row.activityAt.toLocal();
      final date = DateTime.utc(local.year, local.month, local.day);
      byDate.putIfAbsent(date, () => []).add(row);
    }
    final dates = byDate.keys.toList()..sort();
    final points = <WorkoutMetricPoint>[];
    final durations = <WorkoutMetricPoint>[];
    final distances = <WorkoutMetricPoint>[];
    var activitiesWithDistance = 0;
    for (final date in dates) {
      final rows = byDate[date]!;
      points.add(WorkoutMetricPoint(date, rows.length.toDouble()));
      durations.add(
        WorkoutMetricPoint(
          date,
          rows.fold<int>(0, (sum, row) => sum + row.durationSeconds).toDouble(),
        ),
      );
      final measured = rows.where((row) => row.distanceKm != null).toList();
      activitiesWithDistance += measured.length;
      if (measured.isNotEmpty) {
        distances.add(
          WorkoutMetricPoint(
            date,
            measured.fold<double>(0, (sum, row) => sum + row.distanceKm!),
          ),
        );
      }
    }
    return CardioTrendSeries(
      activities: List.unmodifiable(points),
      durationSeconds: List.unmodifiable(durations),
      distanceKm: List.unmodifiable(distances),
      isPartial: isPartial,
      activitiesWithDistance: activitiesWithDistance,
    );
  }
}
