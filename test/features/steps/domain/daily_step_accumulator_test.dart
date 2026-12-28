import 'package:fittrack/features/steps/domain/daily_step_accumulator.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:flutter_test/flutter_test.dart';

StepSensorReading _counterReading({
  required double rawValue,
  required DateTime timestamp,
  required int elapsedRealtimeMs,
  DateTime? receivedAt,
  int? sensorEventTimestampNs,
}) => StepSensorReading(
  sensorKind: StepSensorKind.stepCounter,
  rawValue: rawValue,
  timestamp: timestamp,
  elapsedRealtimeMs: elapsedRealtimeMs,
  receivedAt: receivedAt,
  sensorEventTimestampNs: sensorEventTimestampNs,
);

StepSensorReading _detectorReading({
  double rawValue = 1.0,
  required DateTime timestamp,
  required int elapsedRealtimeMs,
}) => StepSensorReading(
  sensorKind: StepSensorKind.stepDetector,
  rawValue: rawValue,
  timestamp: timestamp,
  elapsedRealtimeMs: elapsedRealtimeMs,
);

void main() {
  group('DailyStepAccumulator — TYPE_STEP_COUNTER', () {
    test(
      'first counter reading establishes baseline with zero added steps',
      () {
        final accumulator = DailyStepAccumulator();
        final result = accumulator.processReading(
          _counterReading(
            rawValue: 14520,
            timestamp: DateTime(2026, 12, 28, 9, 0),
            elapsedRealtimeMs: 600000,
          ),
        );

        expect(result.outcome, StepAccumulationOutcome.baselineAnchored);
        expect(result.addedSteps, 0);
        expect(result.finalizedPreviousDay, isNull);
        expect(result.rejectionReason, isNull);
        expect(result.state?.accumulatedSteps, 0);
        expect(result.state?.lastCounterValue, 14520);
        expect(result.state?.calendarDate, DateTime.utc(2026, 12, 28));
        expect(result.state?.sensorKind, StepSensorKind.stepCounter);
      },
    );

    test('normal counter increments accumulate exact positive deltas', () {
      final accumulator = DailyStepAccumulator();
      final start = DateTime(2026, 12, 28, 9, 0);

      accumulator.processReading(
        _counterReading(
          rawValue: 1000,
          timestamp: start,
          elapsedRealtimeMs: 10000,
        ),
      );
      final r1 = accumulator.processReading(
        _counterReading(
          rawValue: 1025,
          timestamp: start.add(const Duration(seconds: 15)),
          elapsedRealtimeMs: 25000,
        ),
      );
      final r2 = accumulator.processReading(
        _counterReading(
          rawValue: 1100,
          timestamp: start.add(const Duration(minutes: 1)),
          elapsedRealtimeMs: 70000,
        ),
      );

      expect(r1.outcome, StepAccumulationOutcome.incremented);
      expect(r1.addedSteps, 25);
      expect(r1.state?.accumulatedSteps, 25);

      expect(r2.outcome, StepAccumulationOutcome.incremented);
      expect(r2.addedSteps, 75);
      expect(r2.state?.accumulatedSteps, 100);
      expect(r2.state?.lastCounterValue, 1100);
    });

    test('repeated identical counter readings add zero steps', () {
      final accumulator = DailyStepAccumulator();
      final start = DateTime(2026, 12, 28, 10, 0);

      accumulator.processReading(
        _counterReading(
          rawValue: 500,
          timestamp: start,
          elapsedRealtimeMs: 1000,
        ),
      );
      accumulator.processReading(
        _counterReading(
          rawValue: 540,
          timestamp: start.add(const Duration(seconds: 20)),
          elapsedRealtimeMs: 21000,
        ),
      );
      final repeated = accumulator.processReading(
        _counterReading(
          rawValue: 540,
          timestamp: start.add(const Duration(seconds: 40)),
          elapsedRealtimeMs: 41000,
        ),
      );

      expect(repeated.outcome, StepAccumulationOutcome.unchanged);
      expect(repeated.addedSteps, 0);
      expect(repeated.state?.accumulatedSteps, 40);
      expect(repeated.state?.lastCounterValue, 540);
    });

    test('counter reset preserves accumulated steps and re-anchors safely', () {
      final accumulator = DailyStepAccumulator();
      final start = DateTime(2026, 12, 28, 11, 0);

      accumulator.processReading(
        _counterReading(
          rawValue: 8000,
          timestamp: start,
          elapsedRealtimeMs: 500000,
        ),
      );
      accumulator.processReading(
        _counterReading(
          rawValue: 8300,
          timestamp: start.add(const Duration(minutes: 5)),
          elapsedRealtimeMs: 800000,
        ),
      );

      // Device rebooted: counter dropped below previous value.
      final reset = accumulator.processReading(
        _counterReading(
          rawValue: 40,
          timestamp: start.add(const Duration(minutes: 15)),
          elapsedRealtimeMs: 90000,
        ),
      );

      expect(reset.outcome, StepAccumulationOutcome.resetRecovered);
      expect(reset.addedSteps, 0);
      expect(reset.state?.accumulatedSteps, 300);
      expect(reset.state?.lastCounterValue, 40);

      // Subsequent steps after reboot accumulate cleanly on top of preserved 300.
      final afterReset = accumulator.processReading(
        _counterReading(
          rawValue: 95,
          timestamp: start.add(const Duration(minutes: 16)),
          elapsedRealtimeMs: 150000,
        ),
      );

      expect(afterReset.outcome, StepAccumulationOutcome.incremented);
      expect(afterReset.addedSteps, 55);
      expect(afterReset.state?.accumulatedSteps, 355);
    });

    test('elapsed-time reset is handled safely even if counter is higher', () {
      final accumulator = DailyStepAccumulator();
      final start = DateTime(2026, 12, 28, 12, 0);

      accumulator.processReading(
        _counterReading(
          rawValue: 200,
          timestamp: start,
          elapsedRealtimeMs: 900000,
        ),
      );
      accumulator.processReading(
        _counterReading(
          rawValue: 260,
          timestamp: start.add(const Duration(minutes: 2)),
          elapsedRealtimeMs: 1020000,
        ),
      );

      // Boot elapsed time decreased (reboot occurred), even though counter > 260.
      final reboot = accumulator.processReading(
        _counterReading(
          rawValue: 400,
          timestamp: start.add(const Duration(minutes: 30)),
          elapsedRealtimeMs: 120000,
        ),
      );

      expect(reboot.outcome, StepAccumulationOutcome.resetRecovered);
      expect(reboot.addedSteps, 0);
      expect(reboot.state?.accumulatedSteps, 60);
      expect(reboot.state?.lastCounterValue, 400);
      expect(reboot.state?.lastElapsedRealtimeMs, 120000);

      final next = accumulator.processReading(
        _counterReading(
          rawValue: 415,
          timestamp: start.add(const Duration(minutes: 31)),
          elapsedRealtimeMs: 180000,
        ),
      );
      expect(next.outcome, StepAccumulationOutcome.incremented);
      expect(next.addedSteps, 15);
      expect(next.state?.accumulatedSteps, 75);
    });
  });

  group('DailyStepAccumulator — TYPE_STEP_DETECTOR', () {
    test('each valid detector event adds exactly one step', () {
      final accumulator = DailyStepAccumulator();
      final start = DateTime(2026, 12, 28, 14, 0);

      final r1 = accumulator.processReading(
        _detectorReading(timestamp: start, elapsedRealtimeMs: 1000),
      );
      final r2 = accumulator.processReading(
        _detectorReading(
          timestamp: start.add(const Duration(milliseconds: 600)),
          elapsedRealtimeMs: 1600,
        ),
      );
      final r3 = accumulator.processReading(
        _detectorReading(
          timestamp: start.add(const Duration(milliseconds: 1200)),
          elapsedRealtimeMs: 2200,
        ),
      );

      expect(r1.outcome, StepAccumulationOutcome.incremented);
      expect(r1.addedSteps, 1);
      expect(r1.state?.accumulatedSteps, 1);
      expect(r2.state?.accumulatedSteps, 2);
      expect(r3.state?.accumulatedSteps, 3);
      expect(r3.state?.sensorKind, StepSensorKind.stepDetector);
    });
  });

  group('DailyStepAccumulator — Dates, Timestamps & Clock Safety', () {
    test('midnight rollover finalizes yesterday and starts new day conservatively without leaking counter steps', () {
      final accumulator = DailyStepAccumulator();
      accumulator.processReading(
        _counterReading(
          rawValue: 2000,
          timestamp: DateTime(2026, 12, 28, 23, 50),
          elapsedRealtimeMs: 500000,
        ),
      );
      accumulator.processReading(
        _counterReading(
          rawValue: 2150,
          timestamp: DateTime(2026, 12, 28, 23, 55),
          elapsedRealtimeMs: 800000,
        ),
      );

      // Next reading arrives after midnight with 80 unobserved steps in between.
      final rollover = accumulator.processReading(
        _counterReading(
          rawValue: 2230,
          timestamp: DateTime(2026, 12, 29, 0, 5),
          elapsedRealtimeMs: 1400000,
        ),
      );

      expect(rollover.outcome, StepAccumulationOutcome.rolledOverToNewDay);
      expect(rollover.addedSteps, 0);
      expect(
        rollover.finalizedPreviousDay,
        DailyStepFinalizedDay(
          calendarDate: DateTime(2026, 12, 28),
          stepCount: 150,
        ),
      );
      expect(rollover.state?.calendarDate, DateTime.utc(2026, 12, 29));
      expect(rollover.state?.accumulatedSteps, 0);
      expect(rollover.state?.lastCounterValue, 2230);

      // Subsequent steps on the new day count cleanly from 0.
      final morning = accumulator.processReading(
        _counterReading(
          rawValue: 2275,
          timestamp: DateTime(2026, 12, 29, 0, 10),
          elapsedRealtimeMs: 1700000,
        ),
      );
      expect(morning.outcome, StepAccumulationOutcome.incremented);
      expect(morning.addedSteps, 45);
      expect(morning.state?.accumulatedSteps, 45);
    });

    test('detector midnight rollover finalizes yesterday and counts live step on new day', () {
      final accumulator = DailyStepAccumulator();
      accumulator.processReading(
        _detectorReading(
          timestamp: DateTime(2026, 12, 28, 23, 59, 58),
          elapsedRealtimeMs: 10000,
        ),
      );
      accumulator.processReading(
        _detectorReading(
          timestamp: DateTime(2026, 12, 28, 23, 59, 59),
          elapsedRealtimeMs: 11000,
        ),
      );

      final rollover = accumulator.processReading(
        _detectorReading(
          timestamp: DateTime(2026, 12, 29, 0, 0, 1),
          elapsedRealtimeMs: 13000,
        ),
      );

      expect(rollover.outcome, StepAccumulationOutcome.rolledOverToNewDay);
      expect(rollover.addedSteps, 1);
      expect(
        rollover.finalizedPreviousDay,
        DailyStepFinalizedDay(
          calendarDate: DateTime(2026, 12, 28),
          stepCount: 2,
        ),
      );
      expect(rollover.state?.calendarDate, DateTime.utc(2026, 12, 29));
      expect(rollover.state?.accumulatedSteps, 1);
    });

    test('event timestamps are handled consistently across UTC/local and minor NTP skew', () {
      final accumulator = DailyStepAccumulator();
      final localBase = DateTime(2026, 12, 28, 15, 0, 0);
      final utcSecond = localBase.add(const Duration(seconds: 30)).toUtc();

      accumulator.processReading(
        _counterReading(
          rawValue: 100,
          timestamp: localBase,
          receivedAt: localBase.add(const Duration(milliseconds: 50)),
          elapsedRealtimeMs: 50000,
          sensorEventTimestampNs: 50000000000,
        ),
      );
      final r1 = accumulator.processReading(
        _counterReading(
          rawValue: 120,
          timestamp: utcSecond,
          receivedAt: utcSecond.add(const Duration(milliseconds: 40)),
          elapsedRealtimeMs: 80000,
          sensorEventTimestampNs: 80000000000,
        ),
      );
      expect(r1.outcome, StepAccumulationOutcome.incremented);
      expect(r1.addedSteps, 20);
      expect(r1.state?.calendarDate, DateTime.utc(2026, 12, 28));

      // Small 30-second backwards NTP adjustment within tolerance preserves delta
      // while keeping lastEventTimestamp monotonic.
      final minorSkew = accumulator.processReading(
        _counterReading(
          rawValue: 130,
          timestamp: utcSecond.subtract(const Duration(seconds: 30)),
          elapsedRealtimeMs: 90000,
        ),
      );
      expect(minorSkew.outcome, StepAccumulationOutcome.incremented);
      expect(minorSkew.addedSteps, 10);
      expect(minorSkew.state?.accumulatedSteps, 30);
      expect(minorSkew.state?.lastEventTimestamp, utcSecond);
    });

    test('backwards clock changes do not corrupt accumulated totals', () {
      final accumulator = DailyStepAccumulator();
      final base = DateTime(2026, 12, 28, 16, 0);

      accumulator.processReading(
        _counterReading(
          rawValue: 300,
          timestamp: base,
          elapsedRealtimeMs: 10000,
        ),
      );
      accumulator.processReading(
        _counterReading(
          rawValue: 350,
          timestamp: base.add(const Duration(minutes: 5)),
          elapsedRealtimeMs: 310000,
        ),
      );

      // Same-day backwards jump exceeding skew tolerance (1 hour earlier).
      final sameDayBackwards = accumulator.processReading(
        _counterReading(
          rawValue: 360,
          timestamp: base.subtract(const Duration(hours: 1)),
          elapsedRealtimeMs: 320000,
        ),
      );
      expect(
        sameDayBackwards.outcome,
        StepAccumulationOutcome.ignoredBackwardsClock,
      );
      expect(sameDayBackwards.addedSteps, 0);
      expect(sameDayBackwards.state?.accumulatedSteps, 50);
      expect(sameDayBackwards.state?.lastCounterValue, 350);

      // Earlier calendar-date jump (yesterday).
      final previousDayBackwards = accumulator.processReading(
        _counterReading(
          rawValue: 370,
          timestamp: DateTime(2026, 12, 27, 23, 0),
          elapsedRealtimeMs: 330000,
        ),
      );
      expect(
        previousDayBackwards.outcome,
        StepAccumulationOutcome.ignoredBackwardsClock,
      );
      expect(previousDayBackwards.addedSteps, 0);
      expect(
        previousDayBackwards.state?.calendarDate,
        DateTime.utc(2026, 12, 28),
      );
      expect(previousDayBackwards.state?.accumulatedSteps, 50);
    });
  });

  group('DailyStepAccumulator — Manual Baseline Re-anchoring', () {
    test(
      're-anchors cleanly to explicit manual value (upward or downward)',
      () {
        final accumulator = DailyStepAccumulator();
        final day = DateTime(2026, 12, 28, 10, 0);

        accumulator.processReading(
          _counterReading(
            rawValue: 1000,
            timestamp: day,
            elapsedRealtimeMs: 10000,
          ),
        );
        accumulator.processReading(
          _counterReading(
            rawValue: 1500,
            timestamp: day.add(const Duration(minutes: 10)),
            elapsedRealtimeMs: 610000,
          ),
        );
        expect(accumulator.state?.accumulatedSteps, 500);

        // User explicitly corrects today's steps downward to 350.
        final reanchored = accumulator.reanchorManualBaseline(
          calendarDate: day,
          stepCount: 350,
        );
        expect(reanchored.outcome, StepAccumulationOutcome.manualReanchored);
        expect(reanchored.addedSteps, 0);
        expect(reanchored.state?.accumulatedSteps, 350);
        expect(reanchored.state?.isManualBaseline, isTrue);
        expect(reanchored.state?.lastCounterValue, isNull);

        // Next counter sample anchors cleanly without wiping or double-counting 350.
        final firstAfterManual = accumulator.processReading(
          _counterReading(
            rawValue: 1520,
            timestamp: day.add(const Duration(minutes: 12)),
            elapsedRealtimeMs: 730000,
          ),
        );
        expect(
          firstAfterManual.outcome,
          StepAccumulationOutcome.baselineAnchored,
        );
        expect(firstAfterManual.addedSteps, 0);
        expect(firstAfterManual.state?.accumulatedSteps, 350);

        // Further walking increments directly on top of the manual value.
        final afterWalking = accumulator.processReading(
          _counterReading(
            rawValue: 1545,
            timestamp: day.add(const Duration(minutes: 13)),
            elapsedRealtimeMs: 790000,
          ),
        );
        expect(afterWalking.outcome, StepAccumulationOutcome.incremented);
        expect(afterWalking.addedSteps, 25);
        expect(afterWalking.state?.accumulatedSteps, 375);
      },
    );

    test('rejects invalid negative or overflow manual baselines', () {
      final accumulator = DailyStepAccumulator();
      expect(
        () => accumulator.reanchorManualBaseline(
          calendarDate: DateTime(2026, 12, 28),
          stepCount: -1,
        ),
        throwsA(isA<DailyStepsValidationException>()),
      );
      expect(
        () => accumulator.reanchorManualBaseline(
          calendarDate: DateTime(2026, 12, 28),
          stepCount: maxStepCount + 1,
        ),
        throwsA(isA<DailyStepsValidationException>()),
      );
    });
  });

  group(
    'DailyStepAccumulator — Validation, Overflow & Unsupported Sensors',
    () {
      test(
        'rejects negative, NaN, infinite, fractional, and malformed readings',
        () {
          final accumulator = DailyStepAccumulator();
          final ts = DateTime(2026, 12, 28, 13, 0);

          // Establish valid state first to verify invalid readings never mutate it.
          accumulator.processReading(
            _counterReading(
              rawValue: 100,
              timestamp: ts,
              elapsedRealtimeMs: 10000,
            ),
          );
          accumulator.processReading(
            _counterReading(
              rawValue: 110,
              timestamp: ts.add(const Duration(seconds: 10)),
              elapsedRealtimeMs: 20000,
            ),
          );
          final beforeState = accumulator.state;

          final invalidReadings = <StepSensorReading>[
            _counterReading(
              rawValue: -1,
              timestamp: ts,
              elapsedRealtimeMs: 30000,
            ),
            _counterReading(
              rawValue: double.nan,
              timestamp: ts,
              elapsedRealtimeMs: 30000,
            ),
            _counterReading(
              rawValue: double.infinity,
              timestamp: ts,
              elapsedRealtimeMs: 30000,
            ),
            _counterReading(
              rawValue: double.negativeInfinity,
              timestamp: ts,
              elapsedRealtimeMs: 30000,
            ),
            _counterReading(
              rawValue: 115.5,
              timestamp: ts,
              elapsedRealtimeMs: 30000,
            ),
            _counterReading(
              rawValue: maxStepCount.toDouble() + 10,
              timestamp: ts,
              elapsedRealtimeMs: 30000,
            ),
            _counterReading(
              rawValue: 115,
              timestamp: ts,
              elapsedRealtimeMs: -5,
            ),
            _counterReading(
              rawValue: 115,
              timestamp: DateTime(1969, 12, 31),
              elapsedRealtimeMs: 30000,
            ),
            _detectorReading(
              rawValue: 0.0,
              timestamp: ts,
              elapsedRealtimeMs: 30000,
            ),
            _detectorReading(
              rawValue: 2.0,
              timestamp: ts,
              elapsedRealtimeMs: 30000,
            ),
            _detectorReading(
              rawValue: double.nan,
              timestamp: ts,
              elapsedRealtimeMs: 30000,
            ),
          ];

          for (final invalid in invalidReadings) {
            final result = accumulator.processReading(invalid);
            expect(
              result.outcome,
              StepAccumulationOutcome.ignoredInvalidReading,
            );
            expect(result.addedSteps, 0);
            expect(result.rejectionReason, isNotNull);
            expect(accumulator.state, beforeState);
          }
        },
      );

      test('rejects implausible single-event jumps and overflow without mutating state', () {
        final accumulator = DailyStepAccumulator(maxSingleEventDelta: 5000);
        final ts = DateTime(2026, 12, 28, 17, 0);

        accumulator.processReading(
          _counterReading(
            rawValue: 1000,
            timestamp: ts,
            elapsedRealtimeMs: 10000,
          ),
        );
        final jump = accumulator.processReading(
          _counterReading(
            rawValue: 10000,
            timestamp: ts.add(const Duration(seconds: 5)),
            elapsedRealtimeMs: 15000,
          ),
        );
        expect(jump.outcome, StepAccumulationOutcome.ignoredInvalidReading);
        expect(jump.rejectionReason, 'implausible_jump');
        expect(jump.addedSteps, 0);
        expect(accumulator.state?.accumulatedSteps, 0);
        expect(accumulator.state?.lastCounterValue, 1000);

        // Valid reading afterward still works cleanly.
        final valid = accumulator.processReading(
          _counterReading(
            rawValue: 1020,
            timestamp: ts.add(const Duration(seconds: 10)),
            elapsedRealtimeMs: 20000,
          ),
        );
        expect(valid.outcome, StepAccumulationOutcome.incremented);
        expect(valid.addedSteps, 20);

        // Integer overflow guard near maxStepCount.
        accumulator.reanchorManualBaseline(
          calendarDate: ts,
          stepCount: maxStepCount - 5,
          currentCounterValue: 2000,
          currentElapsedRealtimeMs: 25000,
          timestamp: ts.add(const Duration(seconds: 15)),
        );
        final overflow = accumulator.processReading(
          _counterReading(
            rawValue: 2010,
            timestamp: ts.add(const Duration(seconds: 20)),
            elapsedRealtimeMs: 30000,
          ),
        );
        expect(overflow.outcome, StepAccumulationOutcome.ignoredInvalidReading);
        expect(overflow.rejectionReason, 'overflow');
        expect(accumulator.state?.accumulatedSteps, maxStepCount - 5);
      });

      test('unsupported sensors are represented and rejected cleanly', () {
        const unsupported = StepSensorCapabilities.unsupported();
        expect(unsupported.isSupported, isFalse);
        expect(unsupported.availability, StepSensorAvailability.unsupported);
        expect(unsupported.preferredSensor, StepSensorKind.none);

        final accumulator = DailyStepAccumulator();
        final result = accumulator.processReading(
          StepSensorReading(
            sensorKind: StepSensorKind.none,
            rawValue: 1,
            timestamp: DateTime(2026, 12, 28, 9, 0),
            elapsedRealtimeMs: 1000,
          ),
        );
        expect(result.outcome, StepAccumulationOutcome.ignoredInvalidReading);
        expect(result.rejectionReason, 'unsupported_sensor');
        expect(result.state, isNull);
      });
    },
  );
}
