import '../../cardio/domain/cardio_activity.dart';
import '../../workouts/domain/workout_analytics.dart';

final class CardioTrendSeries {
  const CardioTrendSeries({
    required this.activities,
    required this.durationSeconds,
    required this.distanceKm,
    required this.isPartial,
    required this.activitiesWithDistance,
    this.caloriesKcal = const [],
    this.activitiesWithCalories = 0,
    this.distanceRecordedCounts = const {},
    this.caloriesRecordedCounts = const {},
  });

  final List<WorkoutMetricPoint> activities;
  final List<WorkoutMetricPoint> durationSeconds;
  final List<WorkoutMetricPoint> distanceKm;
  final List<WorkoutMetricPoint> caloriesKcal;
  final bool isPartial;
  final int activitiesWithDistance;
  final int activitiesWithCalories;
  final Map<DateTime, int> distanceRecordedCounts;
  final Map<DateTime, int> caloriesRecordedCounts;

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
    final calories = <WorkoutMetricPoint>[];
    final distanceCounts = <DateTime, int>{};
    final calorieCounts = <DateTime, int>{};
    var activitiesWithDistance = 0;
    var activitiesWithCalories = 0;
    for (final date in dates) {
      final rows = byDate[date]!;
      points.add(WorkoutMetricPoint(date, rows.length.toDouble()));
      durations.add(
        WorkoutMetricPoint(
          date,
          rows.fold<int>(0, (sum, row) => sum + row.durationSeconds).toDouble(),
        ),
      );
      final measuredDistance = rows
          .where((row) => row.distanceKm != null)
          .toList();
      activitiesWithDistance += measuredDistance.length;
      if (measuredDistance.isNotEmpty) {
        distanceCounts[date] = measuredDistance.length;
        distances.add(
          WorkoutMetricPoint(
            date,
            measuredDistance.fold<double>(
              0,
              (sum, row) => sum + row.distanceKm!,
            ),
          ),
        );
      }
      final measuredCalories = rows
          .where((row) => row.caloriesBurnedKcal != null)
          .toList();
      activitiesWithCalories += measuredCalories.length;
      if (measuredCalories.isNotEmpty) {
        calorieCounts[date] = measuredCalories.length;
        calories.add(
          WorkoutMetricPoint(
            date,
            measuredCalories
                .fold<int>(0, (sum, row) => sum + row.caloriesBurnedKcal!)
                .toDouble(),
          ),
        );
      }
    }
    return CardioTrendSeries(
      activities: List.unmodifiable(points),
      durationSeconds: List.unmodifiable(durations),
      distanceKm: List.unmodifiable(distances),
      caloriesKcal: List.unmodifiable(calories),
      isPartial: isPartial,
      activitiesWithDistance: activitiesWithDistance,
      activitiesWithCalories: activitiesWithCalories,
      distanceRecordedCounts: Map.unmodifiable(distanceCounts),
      caloriesRecordedCounts: Map.unmodifiable(calorieCounts),
    );
  }
}
