import 'daily_steps_values.dart';
import 'step_tracking_models.dart';

/// Pure-Dart daily step accumulation state machine.
///
/// Converts raw hardware step-sensor readings ([StepSensorKind.stepCounter] and
/// [StepSensorKind.stepDetector]) into accurate local calendar-day totals
/// without depending on Flutter widgets, platform channels, Supabase, or device
/// APIs.
///
/// ### Known midnight-rollover limitation (conservative strategy)
/// When a cumulative `TYPE_STEP_COUNTER` reading arrives on a later local
/// calendar date after an unobserved gap spanning midnight, the hardware sensor
/// does not report how many steps occurred before versus after 00:00. To avoid
/// attributing an unobserved interval to the wrong day, this accumulator
/// finalizes the previous day's already-observed total as-is, starts the new
/// day at `0`, and anchors the incoming reading as the new day's baseline.
///
/// ### Reboot handling
/// A device reboot or sensor-hub reset is detected when either the cumulative
/// counter decreases (`counter < lastCounterValue`) or monotonic boot time
/// decreases (`elapsedRealtimeMs < lastElapsedRealtimeMs`). Already-accumulated
/// steps for the current day are preserved and the new counter reading becomes
/// the fresh baseline (`addedSteps = 0`) so post-reboot steps accumulate cleanly
/// without negative values or duplicate counting.
class DailyStepAccumulator {
  DailyStepAccumulator({
    DailyStepAccumulatorState? initialState,
    this.maxSingleEventDelta = defaultMaxSingleEventDelta,
    this.maxBackwardsClockSkew = defaultMaxBackwardsClockSkew,
  }) : _state = initialState {
    if (maxSingleEventDelta < 1 || maxSingleEventDelta > maxStepCount) {
      throw ArgumentError.value(
        maxSingleEventDelta,
        'maxSingleEventDelta',
        'Must be between 1 and maxStepCount.',
      );
    }
    if (maxBackwardsClockSkew.isNegative) {
      throw ArgumentError.value(
        maxBackwardsClockSkew,
        'maxBackwardsClockSkew',
        'Must not be negative.',
      );
    }
  }

  /// Upper bound on a single counter-event delta to reject corrupted HAL jumps
  /// while permitting legitimate batched step counts.
  static const int defaultMaxSingleEventDelta = 50000;

  /// Small same-day wall-clock drift tolerance (e.g., NTP adjustments).
  /// Larger backwards wall-clock jumps are ignored without corrupting totals.
  static const Duration defaultMaxBackwardsClockSkew = Duration(minutes: 2);

  static const int _minValidYear = 1970;
  static const int _maxValidYear = 9999;

  final int maxSingleEventDelta;
  final Duration maxBackwardsClockSkew;

  DailyStepAccumulatorState? _state;

  DailyStepAccumulatorState? get state => _state;

  /// Restores a previously persisted accumulator state (for Prompt 2 checkpoint
  /// hydration).
  void restoreState(DailyStepAccumulatorState? state) {
    _state = state;
  }

  /// Clears in-memory state (for example, on account sign-out).
  void reset() {
    _state = null;
  }

  /// Re-anchors the accumulator to an explicit manual step count for
  /// [calendarDate].
  ///
  /// Clears the previous counter baseline (unless [currentCounterValue] is
  /// supplied) so the next `TYPE_STEP_COUNTER` reading anchors safely without
  /// overwriting or double-counting the manual value.
  StepAccumulationResult reanchorManualBaseline({
    required DateTime calendarDate,
    required int stepCount,
    int? currentCounterValue,
    int? currentElapsedRealtimeMs,
    DateTime? timestamp,
  }) {
    final normalizedDate = stepsCalendarDate(calendarDate);
    stepsNonNegativeCount(stepCount, 'step_count');
    if (currentCounterValue != null) {
      stepsNonNegativeCount(currentCounterValue, 'last_counter_value');
    }
    if (currentElapsedRealtimeMs != null && currentElapsedRealtimeMs < 0) {
      throw const DailyStepsValidationException('last_elapsed_realtime_ms');
    }

    final sensorKind = _state?.sensorKind ?? StepSensorKind.none;
    final nextState = DailyStepAccumulatorState(
      calendarDate: normalizedDate,
      accumulatedSteps: stepCount,
      sensorKind: sensorKind,
      lastCounterValue: currentCounterValue,
      lastElapsedRealtimeMs: currentElapsedRealtimeMs,
      lastEventTimestamp: timestamp?.toUtc(),
      isManualBaseline: true,
    );
    _state = nextState;
    return StepAccumulationResult(
      state: nextState,
      outcome: StepAccumulationOutcome.manualReanchored,
      addedSteps: 0,
    );
  }

  /// Processes a single hardware sensor reading and returns the deterministic
  /// transition result.
  StepAccumulationResult processReading(StepSensorReading reading) {
    final invalidReason = _validateReading(reading);
    if (invalidReason != null) {
      return StepAccumulationResult(
        state: _state,
        outcome: StepAccumulationOutcome.ignoredInvalidReading,
        addedSteps: 0,
        rejectionReason: invalidReason,
      );
    }

    final localTimestamp = reading.timestamp.toLocal();
    final readingDate = stepsCalendarDate(localTimestamp);
    final readingTimestampUtc = reading.timestamp.toUtc();
    final current = _state;

    // Protect against backwards calendar-date or significant wall-clock jumps.
    if (current != null) {
      if (readingDate.isBefore(current.calendarDate)) {
        return StepAccumulationResult(
          state: current,
          outcome: StepAccumulationOutcome.ignoredBackwardsClock,
          addedSteps: 0,
          rejectionReason: 'backwards_calendar_date',
        );
      }
      final previousTimestamp = current.lastEventTimestamp;
      if (readingDate == current.calendarDate && previousTimestamp != null) {
        final backwardsDelta = previousTimestamp.difference(
          readingTimestampUtc,
        );
        if (backwardsDelta > maxBackwardsClockSkew) {
          return StepAccumulationResult(
            state: current,
            outcome: StepAccumulationOutcome.ignoredBackwardsClock,
            addedSteps: 0,
            rejectionReason: 'backwards_clock',
          );
        }
      }
    }

    return switch (reading.sensorKind) {
      StepSensorKind.stepCounter => _processCounterReading(
        reading: reading,
        counterValue: reading.rawValue.round(),
        readingDate: readingDate,
        readingTimestampUtc: readingTimestampUtc,
      ),
      StepSensorKind.stepDetector => _processDetectorReading(
        reading: reading,
        readingDate: readingDate,
        readingTimestampUtc: readingTimestampUtc,
      ),
      StepSensorKind.none => StepAccumulationResult(
        state: _state,
        outcome: StepAccumulationOutcome.ignoredInvalidReading,
        addedSteps: 0,
        rejectionReason: 'unsupported_sensor',
      ),
    };
  }

  StepAccumulationResult _processCounterReading({
    required StepSensorReading reading,
    required int counterValue,
    required DateTime readingDate,
    required DateTime readingTimestampUtc,
  }) {
    final current = _state;

    // 1. First reading ever: establish baseline with 0 added steps.
    if (current == null) {
      final nextState = DailyStepAccumulatorState(
        calendarDate: readingDate,
        accumulatedSteps: 0,
        sensorKind: StepSensorKind.stepCounter,
        lastCounterValue: counterValue,
        lastElapsedRealtimeMs: reading.elapsedRealtimeMs,
        lastEventTimestamp: readingTimestampUtc,
      );
      _state = nextState;
      return StepAccumulationResult(
        state: nextState,
        outcome: StepAccumulationOutcome.baselineAnchored,
        addedSteps: 0,
      );
    }

    // 2. Midnight / calendar-date rollover: finalize prior day and re-anchor
    // conservatively at 0 steps for the new day.
    if (readingDate.isAfter(current.calendarDate)) {
      final finalized = DailyStepFinalizedDay(
        calendarDate: current.calendarDate,
        stepCount: current.accumulatedSteps,
      );
      final nextState = DailyStepAccumulatorState(
        calendarDate: readingDate,
        accumulatedSteps: 0,
        sensorKind: StepSensorKind.stepCounter,
        lastCounterValue: counterValue,
        lastElapsedRealtimeMs: reading.elapsedRealtimeMs,
        lastEventTimestamp: readingTimestampUtc,
      );
      _state = nextState;
      return StepAccumulationResult(
        state: nextState,
        outcome: StepAccumulationOutcome.rolledOverToNewDay,
        addedSteps: 0,
        finalizedPreviousDay: finalized,
      );
    }

    final effectiveTimestamp = _monotonicTimestamp(
      current.lastEventTimestamp,
      readingTimestampUtc,
    );

    // 3. Same day without an active counter baseline (e.g., after manual
    // re-anchoring or switching from detector): anchor baseline without
    // modifying accumulatedSteps.
    final previousCounter = current.lastCounterValue;
    if (previousCounter == null) {
      final nextState = current.copyWith(
        sensorKind: StepSensorKind.stepCounter,
        lastCounterValue: counterValue,
        lastElapsedRealtimeMs: reading.elapsedRealtimeMs,
        lastEventTimestamp: effectiveTimestamp,
      );
      _state = nextState;
      return StepAccumulationResult(
        state: nextState,
        outcome: StepAccumulationOutcome.baselineAnchored,
        addedSteps: 0,
      );
    }

    // 4. Device reboot or sensor-hub reset: counter decreased or monotonic
    // boot-relative elapsed time moved backwards. Preserve accumulatedSteps
    // and re-anchor safely.
    final elapsedReset =
        current.lastElapsedRealtimeMs != null &&
        reading.elapsedRealtimeMs < current.lastElapsedRealtimeMs!;
    final counterReset = counterValue < previousCounter;
    if (elapsedReset || counterReset) {
      final nextState = current.copyWith(
        sensorKind: StepSensorKind.stepCounter,
        lastCounterValue: counterValue,
        lastElapsedRealtimeMs: reading.elapsedRealtimeMs,
        lastEventTimestamp: effectiveTimestamp,
      );
      _state = nextState;
      return StepAccumulationResult(
        state: nextState,
        outcome: StepAccumulationOutcome.resetRecovered,
        addedSteps: 0,
      );
    }

    // 5. Repeated identical counter reading: add zero.
    final delta = counterValue - previousCounter;
    if (delta == 0) {
      final nextState = current.copyWith(
        sensorKind: StepSensorKind.stepCounter,
        lastElapsedRealtimeMs: reading.elapsedRealtimeMs,
        lastEventTimestamp: effectiveTimestamp,
      );
      _state = nextState;
      return StepAccumulationResult(
        state: nextState,
        outcome: StepAccumulationOutcome.unchanged,
        addedSteps: 0,
      );
    }

    // 6. Guard against implausible single-event jumps and integer overflow.
    if (delta > maxSingleEventDelta) {
      return StepAccumulationResult(
        state: current,
        outcome: StepAccumulationOutcome.ignoredInvalidReading,
        addedSteps: 0,
        rejectionReason: 'implausible_jump',
      );
    }
    if (current.accumulatedSteps > maxStepCount - delta) {
      return StepAccumulationResult(
        state: current,
        outcome: StepAccumulationOutcome.ignoredInvalidReading,
        addedSteps: 0,
        rejectionReason: 'overflow',
      );
    }

    // 7. Normal positive counter progression.
    final nextState = current.copyWith(
      accumulatedSteps: current.accumulatedSteps + delta,
      sensorKind: StepSensorKind.stepCounter,
      lastCounterValue: counterValue,
      lastElapsedRealtimeMs: reading.elapsedRealtimeMs,
      lastEventTimestamp: effectiveTimestamp,
    );
    _state = nextState;
    return StepAccumulationResult(
      state: nextState,
      outcome: StepAccumulationOutcome.incremented,
      addedSteps: delta,
    );
  }

  StepAccumulationResult _processDetectorReading({
    required StepSensorReading reading,
    required DateTime readingDate,
    required DateTime readingTimestampUtc,
  }) {
    final current = _state;
    final stepCount = reading.eventCount;

    // 1. First reading ever: detector fires per live step (1) or compacted
    // durable native bucket (eventCount >= 1).
    if (current == null) {
      final nextState = DailyStepAccumulatorState(
        calendarDate: readingDate,
        accumulatedSteps: stepCount,
        sensorKind: StepSensorKind.stepDetector,
        lastElapsedRealtimeMs: reading.elapsedRealtimeMs,
        lastEventTimestamp: readingTimestampUtc,
      );
      _state = nextState;
      return StepAccumulationResult(
        state: nextState,
        outcome: StepAccumulationOutcome.incremented,
        addedSteps: stepCount,
      );
    }

    // 2. Midnight rollover: finalize previous day and count this detector
    // reading on the new calendar date.
    if (readingDate.isAfter(current.calendarDate)) {
      final finalized = DailyStepFinalizedDay(
        calendarDate: current.calendarDate,
        stepCount: current.accumulatedSteps,
      );
      final nextState = DailyStepAccumulatorState(
        calendarDate: readingDate,
        accumulatedSteps: stepCount,
        sensorKind: StepSensorKind.stepDetector,
        lastElapsedRealtimeMs: reading.elapsedRealtimeMs,
        lastEventTimestamp: readingTimestampUtc,
      );
      _state = nextState;
      return StepAccumulationResult(
        state: nextState,
        outcome: StepAccumulationOutcome.rolledOverToNewDay,
        addedSteps: stepCount,
        finalizedPreviousDay: finalized,
      );
    }

    if (current.accumulatedSteps > maxStepCount - stepCount) {
      return StepAccumulationResult(
        state: current,
        outcome: StepAccumulationOutcome.ignoredInvalidReading,
        addedSteps: 0,
        rejectionReason: 'overflow',
      );
    }

    final effectiveTimestamp = _monotonicTimestamp(
      current.lastEventTimestamp,
      readingTimestampUtc,
    );

    final nextState = current.copyWith(
      accumulatedSteps: current.accumulatedSteps + stepCount,
      sensorKind: StepSensorKind.stepDetector,
      clearLastCounterValue: true,
      lastElapsedRealtimeMs: reading.elapsedRealtimeMs,
      lastEventTimestamp: effectiveTimestamp,
    );
    _state = nextState;
    return StepAccumulationResult(
      state: nextState,
      outcome: StepAccumulationOutcome.incremented,
      addedSteps: stepCount,
    );
  }

  String? _validateReading(StepSensorReading reading) {
    if (reading.sensorKind == StepSensorKind.none) {
      return 'unsupported_sensor';
    }
    if (!reading.rawValue.isFinite) {
      return 'non_finite_value';
    }
    if (reading.rawValue < 0) {
      return 'negative_value';
    }
    if (reading.rawValue > maxStepCount) {
      return 'overflow';
    }
    if (reading.eventCount < 1 || reading.eventCount > maxStepCount) {
      return 'invalid_event_count';
    }
    if (reading.elapsedRealtimeMs < 0) {
      return 'invalid_elapsed_time';
    }
    final localTimestamp = reading.timestamp.toLocal();
    if (localTimestamp.year < _minValidYear ||
        localTimestamp.year > _maxValidYear) {
      return 'invalid_timestamp';
    }
    final receivedAt = reading.receivedAt;
    if (receivedAt != null) {
      final localReceived = receivedAt.toLocal();
      if (localReceived.year < _minValidYear ||
          localReceived.year > _maxValidYear) {
        return 'invalid_timestamp';
      }
    }
    if (reading.sensorKind == StepSensorKind.stepCounter) {
      if (reading.eventCount != 1) {
        return 'invalid_event_count';
      }
      if ((reading.rawValue - reading.rawValue.roundToDouble()).abs() > 1e-6) {
        return 'non_integer_counter';
      }
    } else if (reading.sensorKind == StepSensorKind.stepDetector) {
      if ((reading.rawValue - 1.0).abs() > 1e-6) {
        return 'invalid_detector_value';
      }
    }
    return null;
  }

  DateTime _monotonicTimestamp(DateTime? previous, DateTime incoming) {
    if (previous == null) return incoming;
    return incoming.isBefore(previous) ? previous : incoming;
  }
}
