import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/presentation/workout_load_formatting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatWorkoutDurationValue', () {
    test('formats meaningful minutes and seconds without truncation', () {
      expect(formatWorkoutDurationValue(210), '3m 30s');
      expect(formatWorkoutDurationValue(5400), '1h 30m');
      expect(formatWorkoutDurationValue(600), '10m');
      expect(formatWorkoutDurationValue(60), '1m');
      expect(formatWorkoutDurationValue(45), '45s');
      expect(formatWorkoutDurationValue(0), '0s');
      expect(formatWorkoutDurationValue(3600), '1h');
      expect(formatWorkoutDurationValue(3665), '1h 1m 5s');
      expect(formatWorkoutDurationValue(221), '3m 41s');
      expect(formatWorkoutDurationValue(336), '5m 36s');
    });
  });

  group('formatWorkoutSessionDuration', () {
    test('preserves provenance labels alongside exact formatted values', () {
      final at = DateTime.utc(2026, 12, 25, 10);
      const owner = '123e4567-e89b-42d3-a456-426614174099';
      final estimated = WorkoutSession(
        id: '123e4567-e89b-42d3-a456-426614174001',
        ownerId: owner,
        name: 'Chest Press',
        startedAt: at,
        completedAt: at,
        recordedDurationSeconds: 210,
        durationSource: WorkoutDurationSource.estimated,
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      );
      final measured = WorkoutSession(
        id: '123e4567-e89b-42d3-a456-426614174002',
        ownerId: owner,
        name: 'Timed Workout',
        startedAt: at,
        completedAt: at.add(const Duration(seconds: 5400)),
        recordedDurationSeconds: 5400,
        durationSource: WorkoutDurationSource.activeTimer,
        status: WorkoutSessionStatus.completed,
      );
      final unrecorded = WorkoutSession(
        id: '123e4567-e89b-42d3-a456-426614174003',
        ownerId: owner,
        name: 'No Duration',
        startedAt: at,
        completedAt: at,
        status: WorkoutSessionStatus.completed,
      );

      expect(formatWorkoutSessionDuration(estimated), 'Estimated 3m 30s');
      expect(formatWorkoutSessionDuration(measured), 'Active timer 1h 30m');
      expect(formatWorkoutSessionDuration(unrecorded), 'Duration not recorded');
      expect(estimated.hasMeasuredOrUserDuration, isFalse);
      expect(estimated.isEstimatedDuration, isTrue);
      expect(measured.hasMeasuredOrUserDuration, isTrue);
      expect(measured.isEstimatedDuration, isFalse);
    });
  });
}
