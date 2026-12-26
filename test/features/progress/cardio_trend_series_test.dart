import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/progress/domain/cardio_trend_series.dart';

const _owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
final _created = DateTime.utc(2025, 1, 1);

void main() {
  test('groups persisted cardio values by actual chronological local date', () {
    final later = _activity(
      'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaab',
      DateTime(2025, 1, 5, 9),
      distance: 2.5,
    );
    final earlier = _activity(
      'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaac',
      DateTime(2025, 1, 2, 10),
      distance: null,
    );
    final duplicate = _activity(
      'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaac',
      DateTime(2025, 1, 2, 10),
      distance: 10,
    );
    final trends = CardioTrendSeries.calculate([later, earlier, duplicate]);

    expect(trends.activities.map((point) => point.date).toList(), [
      DateTime.utc(2025, 1, 2),
      DateTime.utc(2025, 1, 5),
    ]);
    expect(trends.activities.map((point) => point.value), [1, 1]);
    expect(trends.durationSeconds.map((point) => point.value), [600, 600]);
    expect(trends.distanceKm.single.value, 2.5);
    expect(trends.activitiesWithDistance, 1);
    expect(trends.distanceRecordedCounts, {DateTime.utc(2025, 1, 5): 1});
    expect(trends.caloriesKcal, isEmpty);
    expect(trends.activitiesWithCalories, 0);
    expect(trends.caloriesRecordedCounts, isEmpty);
  });

  test('aggregates multiple sessions per day and distinguishes explicit zero from missing', () {
    final day = DateTime(2025, 3, 10, 9);
    final trends = CardioTrendSeries.calculate([
      _activity(
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaad1',
        day,
        distance: 0,
        calories: 0,
        durationSeconds: 300,
      ),
      _activity(
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaad2',
        day.add(const Duration(hours: 6)),
        distance: null,
        calories: 180,
        durationSeconds: 900,
      ),
    ]);

    final key = DateTime.utc(2025, 3, 10);
    expect(trends.activities.single.value, 2);
    expect(trends.durationSeconds.single.value, 1200);
    expect(trends.distanceKm.single.value, 0);
    expect(trends.activitiesWithDistance, 1);
    expect(trends.distanceRecordedCounts, {key: 1});
    expect(trends.caloriesKcal.single.value, 180);
    expect(trends.activitiesWithCalories, 2);
    expect(trends.caloriesRecordedCounts, {key: 2});
  });

  test('retains known chart points and marks page-limited history partial', () {
    final trends = CardioTrendSeries.calculate([
      _activity('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaab', DateTime(2025, 2, 1)),
    ], isPartial: true);
    expect(trends.activities, hasLength(1));
    expect(trends.isPartial, isTrue);
    expect(trends.distanceKm, isEmpty);
    expect(trends.caloriesKcal, isEmpty);
  });
}

CardioActivity _activity(
  String id,
  DateTime local, {
  double? distance,
  int? calories,
  int durationSeconds = 600,
}) => CardioActivity(
  id: id,
  ownerUserId: _owner,
  activityType: CardioActivityType.running,
  activityAt: local.toUtc(),
  durationSeconds: durationSeconds,
  distanceKm: distance,
  caloriesBurnedKcal: calories,
  createdAt: _created,
  updatedAt: _created,
);
