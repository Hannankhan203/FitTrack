import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _row({
  required int count,
  required int duration,
  required int distanceCount,
  required num distance,
  required int caloriesCount,
  required num calories,
  required List<Object?> byType,
}) => {
  'activity_count': count,
  'duration_seconds': duration,
  'distance_recorded_count': distanceCount,
  'distance_value': distance,
  'calories_recorded_count': caloriesCount,
  'calories_value': calories,
  'by_type': byType,
};

Map<String, Object?> _type({
  required String id,
  required int count,
  required int duration,
  required int distanceCount,
  required num distance,
  required int caloriesCount,
  required num calories,
}) => {
  'activity_type_id': id,
  'activity_count': count,
  'duration_seconds': duration,
  'distance_recorded_count': distanceCount,
  'distance_value': distance,
  'calories_recorded_count': caloriesCount,
  'calories_value': calories,
};

void main() {
  test(
    'decodes exact aggregates, recorded zeroes, partial data, and breakdown',
    () {
      final summary = CardioAnalytics.fromJson(
        _row(
          count: 2,
          duration: 1800,
          distanceCount: 1,
          distance: 0,
          caloriesCount: 2,
          calories: 90,
          byType: [
            _type(
              id: 'running',
              count: 2,
              duration: 1800,
              distanceCount: 1,
              distance: 0,
              caloriesCount: 2,
              calories: 90,
            ),
          ],
        ),
      );
      expect(summary.activityCount, 2);
      expect(summary.durationSeconds, 1800);
      expect(summary.distance.value, 0);
      expect(summary.distance.recordedCount, 1);
      expect(summary.distance.isCompleteFor(2), isFalse);
      expect(summary.calories.value, 90);
      expect(summary.calories.isCompleteFor(2), isTrue);
      expect(summary.byType.single.activityType, CardioActivityType.running);
    },
  );

  test('empty aggregate retains empty metrics and no type entries', () {
    final summary = CardioAnalytics.fromJson(
      _row(
        count: 0,
        duration: 0,
        distanceCount: 0,
        distance: 0,
        caloriesCount: 0,
        calories: 0,
        byType: const [],
      ),
    );
    expect(summary.activityCount, 0);
    expect(summary.distance.hasRecordedValues, isFalse);
    expect(summary.byType, isEmpty);
  });

  test(
    'rejects inconsistent counts, unsupported types, and non-finite totals',
    () {
      expect(
        () => CardioAnalytics.fromJson(
          _row(
            count: 1,
            duration: 10,
            distanceCount: 0,
            distance: double.nan,
            caloriesCount: 0,
            calories: 0,
            byType: [
              _type(
                id: 'running',
                count: 1,
                duration: 10,
                distanceCount: 0,
                distance: 0,
                caloriesCount: 0,
                calories: 0,
              ),
            ],
          ),
        ),
        throwsA(isA<CardioValidationException>()),
      );
      expect(
        () => CardioAnalytics.fromJson(
          _row(
            count: 1,
            duration: 10,
            distanceCount: 0,
            distance: 0,
            caloriesCount: 0,
            calories: 0,
            byType: const [],
          ),
        ),
        throwsA(isA<CardioValidationException>()),
      );
      expect(
        () => CardioAnalytics.fromJson(
          _row(
            count: 1,
            duration: 10,
            distanceCount: 0,
            distance: 0,
            caloriesCount: 0,
            calories: 0,
            byType: [
              _type(
                id: 'invented',
                count: 1,
                duration: 10,
                distanceCount: 0,
                distance: 0,
                caloriesCount: 0,
                calories: 0,
              ),
            ],
          ),
        ),
        throwsA(isA<CardioValidationException>()),
      );
    },
  );
}
