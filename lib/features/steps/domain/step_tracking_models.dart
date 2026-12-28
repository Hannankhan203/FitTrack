import 'daily_steps_values.dart';

/// Hardware step sensor category reported by the platform layer.
enum StepSensorKind {
  stepCounter('step_counter'),
  stepDetector('step_detector'),
  none('none');

  const StepSensorKind(this.id);
  final String id;

  static StepSensorKind? tryFromId(Object? value) {
    if (value is! String) return null;
    for (final kind in values) {
      if (kind.id == value) return kind;
    }
    return null;
  }
}

/// High-level hardware availability status for automatic step detection.
enum StepSensorAvailability {
  supported('supported'),
  unsupported('unsupported'),
  unknown('unknown');

  const StepSensorAvailability(this.id);
  final String id;
}

/// Runtime permission state for automatic step tracking.
enum StepPermissionState {
  granted('granted'),
  denied('denied'),
  permanentlyDenied('permanently_denied'),
  notRequired('not_required'),
  unknown('unknown');

  const StepPermissionState(this.id);
  final String id;

  bool get isAllowed =>
      this == StepPermissionState.granted ||
      this == StepPermissionState.notRequired;

  static StepPermissionState fromId(Object? value) {
    if (value is! String) return StepPermissionState.unknown;
    for (final state in values) {
      if (state.id == value) return state;
    }
    return StepPermissionState.unknown;
  }
}

/// Lifecycle state of foreground automatic step tracking.
enum StepTrackingStatus {
  idle('idle'),
  listening('listening'),
  permissionRequired('permission_required'),
  permissionPermanentlyDenied('permission_permanently_denied'),
  unsupported('unsupported'),
  error('error');

  const StepTrackingStatus(this.id);
  final String id;

  static StepTrackingStatus fromStartStatusId(Object? value) {
    return switch (value) {
      'listening' => StepTrackingStatus.listening,
      'permission_denied' => StepTrackingStatus.permissionRequired,
      'permission_permanently_denied' =>
        StepTrackingStatus.permissionPermanentlyDenied,
      'unsupported' => StepTrackingStatus.unsupported,
      'idle' => StepTrackingStatus.idle,
      _ => StepTrackingStatus.error,
    };
  }
}

/// Hardware step-sensor capability snapshot returned by the platform bridge.
final class StepSensorCapabilities {
  const StepSensorCapabilities({
    required this.isSupported,
    required this.hasStepCounter,
    required this.hasStepDetector,
    required this.preferredSensor,
  });

  const StepSensorCapabilities.unsupported()
    : isSupported = false,
      hasStepCounter = false,
      hasStepDetector = false,
      preferredSensor = StepSensorKind.none;

  final bool isSupported;
  final bool hasStepCounter;
  final bool hasStepDetector;
  final StepSensorKind preferredSensor;

  StepSensorAvailability get availability => isSupported
      ? StepSensorAvailability.supported
      : StepSensorAvailability.unsupported;

  factory StepSensorCapabilities.fromChannelMap(Map<Object?, Object?> map) {
    final hasCounter = map['hasStepCounter'] == true;
    final hasDetector = map['hasStepDetector'] == true;
    final parsedPreferred = StepSensorKind.tryFromId(
      map['preferredSensorType'],
    );
    final preferred =
        parsedPreferred ??
        (hasCounter
            ? StepSensorKind.stepCounter
            : hasDetector
            ? StepSensorKind.stepDetector
            : StepSensorKind.none);
    final supported =
        (map['isSupported'] == true || hasCounter || hasDetector) &&
        preferred != StepSensorKind.none;
    return StepSensorCapabilities(
      isSupported: supported,
      hasStepCounter: hasCounter,
      hasStepDetector: hasDetector,
      preferredSensor: supported ? preferred : StepSensorKind.none,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepSensorCapabilities &&
          other.isSupported == isSupported &&
          other.hasStepCounter == hasStepCounter &&
          other.hasStepDetector == hasStepDetector &&
          other.preferredSensor == preferredSensor;

  @override
  int get hashCode => Object.hash(
    isSupported,
    hasStepCounter,
    hasStepDetector,
    preferredSensor,
  );
}

/// Structured response from starting native step sensor listening.
final class StepSensorStartResult {
  const StepSensorStartResult({
    required this.started,
    required this.status,
    required this.activeSensor,
    required this.permissionState,
  });

  const StepSensorStartResult.unsupported()
    : started = false,
      status = StepTrackingStatus.unsupported,
      activeSensor = StepSensorKind.none,
      permissionState = StepPermissionState.unknown;

  final bool started;
  final StepTrackingStatus status;
  final StepSensorKind activeSensor;
  final StepPermissionState permissionState;

  factory StepSensorStartResult.fromChannelMap(Map<Object?, Object?> map) {
    final started = map['started'] == true;
    final status = StepTrackingStatus.fromStartStatusId(map['status']);
    final sensor =
        StepSensorKind.tryFromId(map['sensorType']) ?? StepSensorKind.none;
    final permission = StepPermissionState.fromId(map['permissionStatus']);
    return StepSensorStartResult(
      started: started && status == StepTrackingStatus.listening,
      status: status,
      activeSensor: sensor,
      permissionState: permission,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepSensorStartResult &&
          other.started == started &&
          other.status == status &&
          other.activeSensor == activeSensor &&
          other.permissionState == permissionState;

  @override
  int get hashCode =>
      Object.hash(started, status, activeSensor, permissionState);
}

/// Structured hardware step sensor sample delivered across the sensor boundary.
///
/// Distinct timing fields are preserved:
/// - [timestamp]: reconciled wall-clock event timestamp.
/// - [receivedAt]: optional wall-clock time when the native callback ran.
/// - [elapsedRealtimeMs]: monotonic milliseconds since device boot.
/// - [sensorEventTimestampNs]: optional raw HAL sensor-event nanoseconds.
final class StepSensorReading {
  const StepSensorReading({
    required this.sensorKind,
    required this.rawValue,
    required this.timestamp,
    required this.elapsedRealtimeMs,
    this.receivedAt,
    this.sensorEventTimestampNs,
  });

  final StepSensorKind sensorKind;
  final double rawValue;
  final DateTime timestamp;
  final int elapsedRealtimeMs;
  final DateTime? receivedAt;
  final int? sensorEventTimestampNs;

  /// Decodes a platform-channel event payload into a [StepSensorReading],
  /// returning `null` if required fields are missing or structurally malformed.
  static StepSensorReading? tryFromChannelMap(Object? payload) {
    if (payload is! Map<Object?, Object?>) return null;
    final sensorKind = StepSensorKind.tryFromId(payload['sensorType']);
    if (sensorKind == null) return null;

    final raw = _asDouble(payload['rawValue']);
    final timestampMs = _asInt(payload['timestampMs']);
    final elapsedMs = _asInt(payload['elapsedRealtimeMs']);
    if (raw == null || timestampMs == null || elapsedMs == null) return null;

    final DateTime timestamp;
    try {
      timestamp = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    } on ArgumentError {
      return null;
    }

    DateTime? receivedAt;
    if (payload.containsKey('receivedAtMs') &&
        payload['receivedAtMs'] != null) {
      final receivedMs = _asInt(payload['receivedAtMs']);
      if (receivedMs == null) return null;
      try {
        receivedAt = DateTime.fromMillisecondsSinceEpoch(receivedMs);
      } on ArgumentError {
        return null;
      }
    }

    int? sensorEventTimestampNs;
    if (payload.containsKey('sensorEventTimestampNs') &&
        payload['sensorEventTimestampNs'] != null) {
      sensorEventTimestampNs = _asInt(payload['sensorEventTimestampNs']);
      if (sensorEventTimestampNs == null) return null;
    }

    return StepSensorReading(
      sensorKind: sensorKind,
      rawValue: raw,
      timestamp: timestamp,
      elapsedRealtimeMs: elapsedMs,
      receivedAt: receivedAt,
      sensorEventTimestampNs: sensorEventTimestampNs,
    );
  }

  static double? _asDouble(Object? value) {
    if (value is double) return value;
    if (value is int) return value.toDouble();
    return null;
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepSensorReading &&
          other.sensorKind == sensorKind &&
          other.rawValue == rawValue &&
          other.timestamp == timestamp &&
          other.elapsedRealtimeMs == elapsedRealtimeMs &&
          other.receivedAt == receivedAt &&
          other.sensorEventTimestampNs == sensorEventTimestampNs;

  @override
  int get hashCode => Object.hash(
    sensorKind,
    rawValue,
    timestamp,
    elapsedRealtimeMs,
    receivedAt,
    sensorEventTimestampNs,
  );
}

/// Classification of how a sensor reading or baseline update was processed.
enum StepAccumulationOutcome {
  baselineAnchored,
  incremented,
  unchanged,
  resetRecovered,
  rolledOverToNewDay,
  manualReanchored,
  ignoredBackwardsClock,
  ignoredInvalidReading,
}

/// Completed calendar-day snapshot emitted when the accumulator rolls over
/// across midnight to a new local calendar date.
final class DailyStepFinalizedDay {
  DailyStepFinalizedDay({
    required DateTime calendarDate,
    required this.stepCount,
  }) : calendarDate = stepsCalendarDate(calendarDate) {
    stepsNonNegativeCount(stepCount, 'step_count');
  }

  /// Date-only UTC carrier matching [DailyStepRecord.calendarDate].
  final DateTime calendarDate;
  final int stepCount;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DailyStepFinalizedDay &&
          other.calendarDate == calendarDate &&
          other.stepCount == stepCount;

  @override
  int get hashCode => Object.hash(calendarDate, stepCount);
}

/// Immutable state snapshot of the pure-Dart daily step accumulator.
final class DailyStepAccumulatorState {
  DailyStepAccumulatorState({
    required DateTime calendarDate,
    required this.accumulatedSteps,
    required this.sensorKind,
    this.lastCounterValue,
    this.lastElapsedRealtimeMs,
    this.lastEventTimestamp,
    this.isManualBaseline = false,
  }) : calendarDate = stepsCalendarDate(calendarDate) {
    stepsNonNegativeCount(accumulatedSteps, 'step_count');
    if (lastCounterValue != null) {
      stepsNonNegativeCount(lastCounterValue!, 'last_counter_value');
    }
    if (lastElapsedRealtimeMs != null && lastElapsedRealtimeMs! < 0) {
      throw const DailyStepsValidationException('last_elapsed_realtime_ms');
    }
  }

  /// Date-only UTC carrier retaining the local calendar components.
  final DateTime calendarDate;
  final int accumulatedSteps;
  final StepSensorKind sensorKind;
  final int? lastCounterValue;
  final int? lastElapsedRealtimeMs;
  final DateTime? lastEventTimestamp;
  final bool isManualBaseline;

  bool get hasCounterBaseline => lastCounterValue != null;

  DailyStepAccumulatorState copyWith({
    DateTime? calendarDate,
    int? accumulatedSteps,
    StepSensorKind? sensorKind,
    int? lastCounterValue,
    bool clearLastCounterValue = false,
    int? lastElapsedRealtimeMs,
    bool clearLastElapsedRealtimeMs = false,
    DateTime? lastEventTimestamp,
    bool clearLastEventTimestamp = false,
    bool? isManualBaseline,
  }) {
    return DailyStepAccumulatorState(
      calendarDate: calendarDate ?? this.calendarDate,
      accumulatedSteps: accumulatedSteps ?? this.accumulatedSteps,
      sensorKind: sensorKind ?? this.sensorKind,
      lastCounterValue: clearLastCounterValue
          ? null
          : (lastCounterValue ?? this.lastCounterValue),
      lastElapsedRealtimeMs: clearLastElapsedRealtimeMs
          ? null
          : (lastElapsedRealtimeMs ?? this.lastElapsedRealtimeMs),
      lastEventTimestamp: clearLastEventTimestamp
          ? null
          : (lastEventTimestamp ?? this.lastEventTimestamp),
      isManualBaseline: isManualBaseline ?? this.isManualBaseline,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DailyStepAccumulatorState &&
          other.calendarDate == calendarDate &&
          other.accumulatedSteps == accumulatedSteps &&
          other.sensorKind == sensorKind &&
          other.lastCounterValue == lastCounterValue &&
          other.lastElapsedRealtimeMs == lastElapsedRealtimeMs &&
          other.lastEventTimestamp == lastEventTimestamp &&
          other.isManualBaseline == isManualBaseline;

  @override
  int get hashCode => Object.hash(
    calendarDate,
    accumulatedSteps,
    sensorKind,
    lastCounterValue,
    lastElapsedRealtimeMs,
    lastEventTimestamp,
    isManualBaseline,
  );
}

/// Deterministic output returned by [DailyStepAccumulator] operations.
final class StepAccumulationResult {
  const StepAccumulationResult({
    required this.state,
    required this.outcome,
    required this.addedSteps,
    this.finalizedPreviousDay,
    this.rejectionReason,
  });

  final DailyStepAccumulatorState? state;
  final StepAccumulationOutcome outcome;
  final int addedSteps;
  final DailyStepFinalizedDay? finalizedPreviousDay;
  final String? rejectionReason;
}
