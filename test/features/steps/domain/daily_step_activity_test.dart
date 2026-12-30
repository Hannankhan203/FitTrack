import 'package:fittrack/features/steps/domain/daily_step_activity.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/step_formatters.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

void main() {
  group('DailyStepActivityEstimator', () {
    test(
      '56 detector steps across 30 seconds estimate ~30 seconds of walking',
      () {
        DailyStepActivity? activity;
        final start = DateTime(2026, 12, 28, 9, 0, 0);
        const totalSpanMs = 30000;
        const stepCount = 56;

        for (var i = 0; i < stepCount; i++) {
          final offsetMs = ((i * totalSpanMs) / (stepCount - 1)).round();
          final timestamp = start.add(Duration(milliseconds: offsetMs));
          activity = DailyStepActivityEstimator.applyAcceptedDelta(
            current: activity,
            ownerUserId: _ownerA,
            addedSteps: 1,
            sensorKind: StepSensorKind.stepDetector,
            eventTimestamp: timestamp,
            elapsedRealtimeMs: 10000 + offsetMs,
            updatedAt: timestamp,
          );
        }

        expect(activity, isNotNull);
        expect(activity!.totalTrackedSteps, 56);
        expect(activity.hourlySteps[9], 56);
        expect(activity.source, DailyStepActivitySource.sensorDetector);
        expect(activity.completeness, DailyStepActivityCompleteness.complete);
        expect(
          activity.estimatedWalkingDuration.inSeconds,
          inInclusiveRange(29, 32),
        );
        expect(
          formatEstimatedWalkingDuration(activity.estimatedWalkingDuration),
          '30s',
        );
      },
    );

    test(
      '238 counter steps across 2 minutes estimate 2 minutes of walking',
      () {
        final t0 = DateTime(2026, 12, 28, 10, 0, 0);
        final t1 = t0.add(const Duration(minutes: 2));

        final activity = DailyStepActivityEstimator.applyAcceptedDelta(
          current: null,
          ownerUserId: _ownerA,
          addedSteps: 238,
          sensorKind: StepSensorKind.stepCounter,
          eventTimestamp: t1,
          elapsedRealtimeMs: 130000,
          previousEventTimestamp: t0,
          previousElapsedRealtimeMs: 10000,
          previousSensorKind: StepSensorKind.stepCounter,
          updatedAt: t1,
        );

        expect(activity, isNotNull);
        expect(activity!.totalTrackedSteps, 238);
        expect(activity.hourlySteps[10], 238);
        expect(activity.source, DailyStepActivitySource.sensorCounter);
        expect(activity.completeness, DailyStepActivityCompleteness.complete);
        expect(activity.estimatedActiveDurationMs, 120000);
        expect(
          formatEstimatedWalkingDuration(activity.estimatedWalkingDuration),
          '2m',
        );
      },
    );

    test('excludes 20-minute inactive gap between two walking bouts', () {
      DailyStepActivity? activity;
      final bout1Start = DateTime(2026, 12, 28, 8, 0, 0);
      for (var i = 0; i < 30; i++) {
        final offsetMs = i * 500; // 14.5s active span
        final ts = bout1Start.add(Duration(milliseconds: offsetMs));
        activity = DailyStepActivityEstimator.applyAcceptedDelta(
          current: activity,
          ownerUserId: _ownerA,
          addedSteps: 1,
          sensorKind: StepSensorKind.stepDetector,
          eventTimestamp: ts,
          elapsedRealtimeMs: 1000 + offsetMs,
          updatedAt: ts,
        );
      }

      // 20-minute inactive gap before bout 2.
      final bout2Start = bout1Start.add(
        const Duration(minutes: 20, seconds: 15),
      );
      for (var i = 0; i < 30; i++) {
        final offsetMs = i * 500; // 14.5s active span
        final ts = bout2Start.add(Duration(milliseconds: offsetMs));
        activity = DailyStepActivityEstimator.applyAcceptedDelta(
          current: activity,
          ownerUserId: _ownerA,
          addedSteps: 1,
          sensorKind: StepSensorKind.stepDetector,
          eventTimestamp: ts,
          elapsedRealtimeMs: 1000 + (20 * 60 + 15) * 1000 + offsetMs,
          updatedAt: ts,
        );
      }

      expect(activity, isNotNull);
      expect(activity!.totalTrackedSteps, 60);
      expect(activity.hourlySteps[8], 60);
      // Two ~15.1s bouts (~30s total), never including the 20-minute gap.
      expect(
        activity.estimatedWalkingDuration.inSeconds,
        inInclusiveRange(29, 32),
      );
    });

    test('clamps long counter inactivity gaps using conservative cadence', () {
      final t0 = DateTime(2026, 12, 28, 11, 0, 0);
      final t1 = t0.add(const Duration(minutes: 30));

      final activity = DailyStepActivityEstimator.applyAcceptedDelta(
        current: null,
        ownerUserId: _ownerA,
        addedSteps: 100,
        sensorKind: StepSensorKind.stepCounter,
        eventTimestamp: t1,
        elapsedRealtimeMs: 1810000,
        previousEventTimestamp: t0,
        previousElapsedRealtimeMs: 10000,
        previousSensorKind: StepSensorKind.stepCounter,
        updatedAt: t1,
      );

      expect(activity, isNotNull);
      // 100 steps at 100 spm fallback = 60s, far below the 30m elapsed gap.
      expect(activity!.estimatedActiveDurationMs, 60000);
      expect(activity.completeness, DailyStepActivityCompleteness.approximate);
    });

    test('compacted detector bucket uses firstEventTimestamp span', () {
      final first = DateTime(2026, 12, 28, 14, 10, 0);
      final last = first.add(const Duration(seconds: 25));

      final activity = DailyStepActivityEstimator.applyAcceptedDelta(
        current: null,
        ownerUserId: _ownerA,
        addedSteps: 45,
        sensorKind: StepSensorKind.stepDetector,
        firstEventTimestamp: first,
        eventTimestamp: last,
        elapsedRealtimeMs: 50000,
        updatedAt: last,
      );

      expect(activity, isNotNull);
      expect(activity!.totalTrackedSteps, 45);
      expect(activity.hourlySteps[14], 45);
      expect(activity.estimatedActiveDurationMs, 25600);
      expect(activity.completeness, DailyStepActivityCompleteness.complete);
    });

    test('zero/negative deltas and none sensor leave activity unchanged', () {
      final t0 = DateTime(2026, 12, 28, 12, 0, 0);
      final initial = DailyStepActivityEstimator.applyAcceptedDelta(
        current: null,
        ownerUserId: _ownerA,
        addedSteps: 20,
        sensorKind: StepSensorKind.stepDetector,
        eventTimestamp: t0,
        elapsedRealtimeMs: 5000,
        updatedAt: t0,
      );

      final afterZero = DailyStepActivityEstimator.applyAcceptedDelta(
        current: initial,
        ownerUserId: _ownerA,
        addedSteps: 0,
        sensorKind: StepSensorKind.stepCounter,
        eventTimestamp: t0.add(const Duration(minutes: 1)),
        updatedAt: t0.add(const Duration(minutes: 1)),
      );
      final afterNone = DailyStepActivityEstimator.applyAcceptedDelta(
        current: initial,
        ownerUserId: _ownerA,
        addedSteps: 50,
        sensorKind: StepSensorKind.none,
        eventTimestamp: t0.add(const Duration(minutes: 2)),
        updatedAt: t0.add(const Duration(minutes: 2)),
      );

      expect(identical(afterZero, initial), isTrue);
      expect(identical(afterNone, initial), isTrue);
    });

    test('midnight rollover starts a fresh local calendar date activity', () {
      final lateNight = DateTime(2026, 12, 28, 23, 59, 0);
      final afterMidnight = DateTime(2026, 12, 29, 0, 1, 0);

      final day1 = DailyStepActivityEstimator.applyAcceptedDelta(
        current: null,
        ownerUserId: _ownerA,
        addedSteps: 40,
        sensorKind: StepSensorKind.stepCounter,
        eventTimestamp: lateNight,
        updatedAt: lateNight,
      );
      final day2 = DailyStepActivityEstimator.applyAcceptedDelta(
        current: day1,
        ownerUserId: _ownerA,
        addedSteps: 15,
        sensorKind: StepSensorKind.stepCounter,
        eventTimestamp: afterMidnight,
        updatedAt: afterMidnight,
      );

      expect(day1!.calendarDate, stepsCalendarDate(lateNight));
      expect(day1.hourlySteps[23], 40);
      expect(day2!.calendarDate, stepsCalendarDate(afterMidnight));
      expect(day2.hourlySteps[0], 15);
      expect(day2.hourlySteps[23], 0);
      expect(day2.totalTrackedSteps, 15);
    });
  });

  group('DailyStepActivity model', () {
    test('empty historical activity stays unavailable', () {
      final empty = DailyStepActivity.empty(
        ownerUserId: _ownerA,
        calendarDate: DateTime(2026, 12, 20),
        updatedAt: DateTime.utc(2026, 12, 20, 12),
      );
      expect(empty.hasHourlyBreakdown, isFalse);
      expect(empty.source, DailyStepActivitySource.unavailable);
      expect(empty.completeness, DailyStepActivityCompleteness.unavailable);
      expect(empty.peakHourlySteps, 0);
    });

    test(
      'JSON round-trips cleanly and rejects foreign owner or bad version',
      () {
        final t0 = DateTime.utc(2026, 12, 28, 15, 30);
        final hours = List<int>.filled(24, 0)..[15] = 320;
        final activity = DailyStepActivity(
          ownerUserId: _ownerA,
          calendarDate: DateTime(2026, 12, 28),
          hourlySteps: hours,
          estimatedActiveDurationMs: 185000,
          source: DailyStepActivitySource.mixed,
          completeness: DailyStepActivityCompleteness.approximate,
          lastEventTimestamp: t0,
          lastElapsedRealtimeMs: 99999,
          lastSensorKind: StepSensorKind.stepCounter,
          boutOpen: false,
          updatedAt: t0,
        );

        final json = activity.toJson();
        final decoded = DailyStepActivity.tryFromJson(
          json,
          expectedOwnerUserId: _ownerA,
        );
        expect(decoded, equals(activity));

        expect(
          DailyStepActivity.tryFromJson(json, expectedOwnerUserId: _ownerB),
          isNull,
        );
        expect(
          DailyStepActivity.tryFromJson({
            ...json,
            'schema_version': 99,
          }, expectedOwnerUserId: _ownerA),
          isNull,
        );
        expect(
          DailyStepActivity.tryFromJson({
            ...json,
            'hourly_steps': [1, 2, 3],
          }, expectedOwnerUserId: _ownerA),
          isNull,
        );
      },
    );
  });

  group('Activity formatters', () {
    test('formats estimated walking durations and hour labels accurately', () {
      expect(formatEstimatedWalkingDuration(null), '—');
      expect(formatEstimatedWalkingDuration(const Duration(seconds: -1)), '—');
      expect(formatEstimatedWalkingDuration(Duration.zero), '0 min');
      expect(
        formatEstimatedWalkingDuration(const Duration(seconds: 30)),
        '30s',
      );
      expect(formatEstimatedWalkingDuration(const Duration(minutes: 2)), '2m');
      expect(
        formatEstimatedWalkingDuration(const Duration(minutes: 2, seconds: 15)),
        '2m 15s',
      );
      expect(
        formatEstimatedWalkingDuration(const Duration(hours: 1, minutes: 12)),
        '1h 12m',
      );
      expect(formatLocalHourLabel(0), '12 AM');
      expect(formatLocalHourLabel(11), '11 AM');
      expect(formatLocalHourLabel(12), '12 PM');
      expect(formatLocalHourLabel(23), '11 PM');
    });
  });
}
