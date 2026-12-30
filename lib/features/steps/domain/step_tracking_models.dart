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
    this.eventCount = 1,
    this.isCounterReset = false,
  });

  final StepSensorKind sensorKind;
  final double rawValue;
  final DateTime timestamp;
  final int elapsedRealtimeMs;
  final DateTime? receivedAt;
  final int? sensorEventTimestampNs;

  /// Number of discrete steps represented by this reading.
  ///
  /// Always `1` for `step_counter` and live `step_detector` events; may be
  /// greater than `1` for compacted durable native `step_detector` buckets.
  final int eventCount;

  /// Optional native hint indicating that a counter reset or boot-epoch change
  /// occurred at this counter reading.
  final bool isCounterReset;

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

    var eventCount = 1;
    if (payload.containsKey('eventCount') && payload['eventCount'] != null) {
      final parsedCount = _asPositiveInt(payload['eventCount']);
      if (parsedCount == null || parsedCount > maxStepCount) return null;
      if (sensorKind == StepSensorKind.stepCounter && parsedCount != 1) {
        return null;
      }
      eventCount = parsedCount;
    }

    var isCounterReset = false;
    if (payload.containsKey('isCounterReset') &&
        payload['isCounterReset'] != null) {
      final rawReset = payload['isCounterReset'];
      if (rawReset is! bool) return null;
      isCounterReset = rawReset;
    }

    return StepSensorReading(
      sensorKind: sensorKind,
      rawValue: raw,
      timestamp: timestamp,
      elapsedRealtimeMs: elapsedMs,
      receivedAt: receivedAt,
      sensorEventTimestampNs: sensorEventTimestampNs,
      eventCount: eventCount,
      isCounterReset: isCounterReset,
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
          other.sensorEventTimestampNs == sensorEventTimestampNs &&
          other.eventCount == eventCount &&
          other.isCounterReset == isCounterReset;

  @override
  int get hashCode => Object.hash(
    sensorKind,
    rawValue,
    timestamp,
    elapsedRealtimeMs,
    receivedAt,
    sensorEventTimestampNs,
    eventCount,
    isCounterReset,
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

/// Ownership state of the single native Android step sensor engine.
enum StepSensorOwnership {
  stopped('stopped'),
  foregroundActivity('foreground_activity'),
  backgroundService('background_service');

  const StepSensorOwnership(this.id);
  final String id;

  static StepSensorOwnership? tryFromId(Object? value) {
    if (value is! String) return null;
    for (final ownership in values) {
      if (ownership.id == value) return ownership;
    }
    return null;
  }

  static StepSensorOwnership fromId(Object? value) =>
      tryFromId(value) ?? StepSensorOwnership.stopped;
}

/// Authoritative startup/readiness phase reported by the native Android
/// foreground tracking service.
enum BackgroundServiceStartPhase {
  idle('idle'),
  dispatched('dispatched'),
  starting('starting'),
  ready('ready'),
  failed('failed'),
  stopped('stopped');

  const BackgroundServiceStartPhase(this.id);
  final String id;

  static BackgroundServiceStartPhase? tryFromId(Object? value) {
    if (value is! String) return null;
    for (final phase in values) {
      if (phase.id == value) return phase;
    }
    return null;
  }

  static BackgroundServiceStartPhase fromId(Object? value) =>
      tryFromId(value) ?? BackgroundServiceStartPhase.idle;
}

/// Status returned when requesting background tracking startup.
enum BackgroundTrackingStartStatus {
  started('started'),
  alreadyRunning('already_running'),
  invalidOwner('invalid_owner'),
  trackingDisabled('tracking_disabled'),
  permissionDenied('permission_denied'),
  permissionPermanentlyDenied('permission_permanently_denied'),
  unsupported('unsupported'),
  startNotAllowed('start_not_allowed'),
  securityException('security_exception'),
  registrationFailed('registration_failed'),
  error('error');

  const BackgroundTrackingStartStatus(this.id);
  final String id;

  bool get isActive =>
      this == BackgroundTrackingStartStatus.started ||
      this == BackgroundTrackingStartStatus.alreadyRunning;

  static BackgroundTrackingStartStatus fromId(Object? value) {
    if (value is! String) return BackgroundTrackingStartStatus.error;
    for (final status in values) {
      if (status.id == value) return status;
    }
    return BackgroundTrackingStartStatus.error;
  }
}

/// Status returned when stopping background tracking or clearing owner state.
enum BackgroundTrackingStopStatus {
  stopped('stopped'),
  notActive('not_active'),
  ownerMismatch('owner_mismatch'),
  invalidOwner('invalid_owner'),
  error('error');

  const BackgroundTrackingStopStatus(this.id);
  final String id;

  static BackgroundTrackingStopStatus fromId(Object? value) {
    if (value is! String) return BackgroundTrackingStopStatus.error;
    for (final status in values) {
      if (status.id == value) return status;
    }
    return BackgroundTrackingStopStatus.error;
  }
}

/// Status returned when draining buffered native readings.
enum BufferedReadingsDrainStatus {
  ok('ok'),
  invalidOwner('invalid_owner'),
  ownerMismatch('owner_mismatch'),
  corruptStorage('corrupt_storage'),
  storageUnavailable('storage_unavailable'),
  error('error');

  const BufferedReadingsDrainStatus(this.id);
  final String id;

  static BufferedReadingsDrainStatus fromId(Object? value) {
    if (value is! String) return BufferedReadingsDrainStatus.error;
    for (final status in values) {
      if (status.id == value) return status;
    }
    return BufferedReadingsDrainStatus.error;
  }
}

/// Status returned when acknowledging drained native readings.
enum BufferedReadingsAckStatus {
  ok('ok'),
  invalidOwner('invalid_owner'),
  ownerMismatch('owner_mismatch'),
  invalidSequence('invalid_sequence'),
  staleSequence('stale_sequence'),
  corruptStorage('corrupt_storage'),
  storageUnavailable('storage_unavailable'),
  error('error');

  const BufferedReadingsAckStatus(this.id);
  final String id;

  static BufferedReadingsAckStatus fromId(Object? value) {
    if (value is! String) return BufferedReadingsAckStatus.error;
    for (final status in values) {
      if (status.id == value) return status;
    }
    return BufferedReadingsAckStatus.error;
  }
}

/// Status returned when updating the background foreground-service notification.
enum BackgroundNotificationUpdateStatus {
  ok('ok'),
  notActive('not_active'),
  invalidOwner('invalid_owner'),
  ownerMismatch('owner_mismatch'),
  invalidArguments('invalid_arguments'),
  permissionDenied('permission_denied'),
  error('error');

  const BackgroundNotificationUpdateStatus(this.id);
  final String id;

  static BackgroundNotificationUpdateStatus fromId(Object? value) {
    if (value is! String) return BackgroundNotificationUpdateStatus.error;
    for (final status in values) {
      if (status.id == value) return status;
    }
    return BackgroundNotificationUpdateStatus.error;
  }
}

/// Bounded boot-restoration outcome values matching native `BootRestoreStatus`.
enum BootRestoreStatus {
  none('none'),
  started('started'),
  alreadyRunning('already_running'),
  skippedDisabled('skipped_disabled'),
  skippedNoOwner('skipped_no_owner'),
  skippedRolloverBlocked('skipped_rollover_blocked'),
  permissionDenied('permission_denied'),
  sensorUnavailable('sensor_unavailable'),
  startNotAllowed('start_not_allowed'),
  error('error');

  const BootRestoreStatus(this.id);
  final String id;

  static BootRestoreStatus? tryFromId(Object? value) {
    if (value is! String) return null;
    final normalized = value.trim().toLowerCase();
    for (final status in values) {
      if (status.id == normalized) return status;
    }
    return null;
  }
}

/// Status returned when synchronizing or clearing native boot-restore eligibility.
enum BootRestoreSyncStatus {
  ok('ok'),
  cleared('cleared'),
  notActive('not_active'),
  invalidOwner('invalid_owner'),
  ownerMismatch('owner_mismatch'),
  trackingDisabled('tracking_disabled'),
  invalidDate('invalid_date'),
  unsupportedSchema('unsupported_schema'),
  storageUnavailable('storage_unavailable'),
  writeFailed('write_failed'),
  unsupported('unsupported'),
  error('error');

  const BootRestoreSyncStatus(this.id);
  final String id;

  static BootRestoreSyncStatus fromId(Object? value) {
    if (value is! String) return BootRestoreSyncStatus.error;
    final normalized = value.trim().toLowerCase();
    for (final status in values) {
      if (status.id == normalized) return status;
    }
    return BootRestoreSyncStatus.error;
  }
}

/// Result of synchronizing or clearing owner-scoped native boot-restore state.
final class BootRestoreSyncResult {
  const BootRestoreSyncResult({
    required this.succeeded,
    required this.status,
    this.eligible = false,
  });

  const BootRestoreSyncResult.unsupported()
    : succeeded = false,
      status = BootRestoreSyncStatus.unsupported,
      eligible = false;

  final bool succeeded;
  final BootRestoreSyncStatus status;
  final bool eligible;

  static BootRestoreSyncResult fromSyncChannelMap(Object? payload) {
    if (payload is! Map<Object?, Object?>) {
      return const BootRestoreSyncResult(
        succeeded: false,
        status: BootRestoreSyncStatus.error,
      );
    }
    final status = BootRestoreSyncStatus.fromId(payload['status']);
    final ok =
        payload['synced'] == true &&
        (status == BootRestoreSyncStatus.ok ||
            status == BootRestoreSyncStatus.cleared ||
            status == BootRestoreSyncStatus.notActive);
    return BootRestoreSyncResult(
      succeeded: ok,
      status: status,
      eligible:
          payload['eligible'] == true && status == BootRestoreSyncStatus.ok,
    );
  }

  static BootRestoreSyncResult fromClearChannelMap(Object? payload) {
    if (payload is! Map<Object?, Object?>) {
      return const BootRestoreSyncResult(
        succeeded: false,
        status: BootRestoreSyncStatus.error,
      );
    }
    final status = BootRestoreSyncStatus.fromId(payload['status']);
    final ok =
        payload['cleared'] == true &&
        (status == BootRestoreSyncStatus.cleared ||
            status == BootRestoreSyncStatus.notActive);
    return BootRestoreSyncResult(
      succeeded: ok,
      status: status,
      eligible: false,
    );
  }
}

/// Structured result of requesting native background step tracking startup.
final class BackgroundTrackingStartResult {
  const BackgroundTrackingStartResult({
    required this.started,
    required this.status,
    required this.sensorOwnership,
    required this.activeSensor,
    required this.permissionState,
    this.servicePhase = BackgroundServiceStartPhase.idle,
    this.isReady = false,
    this.sessionEpoch,
    this.message,
  });

  const BackgroundTrackingStartResult.unsupported()
    : started = false,
      status = BackgroundTrackingStartStatus.unsupported,
      sensorOwnership = StepSensorOwnership.stopped,
      activeSensor = StepSensorKind.none,
      permissionState = StepPermissionState.unknown,
      servicePhase = BackgroundServiceStartPhase.idle,
      isReady = false,
      sessionEpoch = null,
      message = null;

  final bool started;
  final BackgroundTrackingStartStatus status;
  final StepSensorOwnership sensorOwnership;
  final StepSensorKind activeSensor;
  final StepPermissionState permissionState;
  final BackgroundServiceStartPhase servicePhase;
  final bool isReady;
  final int? sessionEpoch;
  final String? message;

  static BackgroundTrackingStartResult fromChannelMap(Object? payload) {
    if (payload is! Map<Object?, Object?>) {
      return const BackgroundTrackingStartResult(
        started: false,
        status: BackgroundTrackingStartStatus.error,
        sensorOwnership: StepSensorOwnership.stopped,
        activeSensor: StepSensorKind.none,
        permissionState: StepPermissionState.unknown,
      );
    }
    final status = BackgroundTrackingStartStatus.fromId(payload['status']);
    final started = payload['started'] == true && status.isActive;
    final phase = BackgroundServiceStartPhase.fromId(payload['servicePhase']);
    final isReady =
        started &&
        payload['isReady'] == true &&
        phase == BackgroundServiceStartPhase.ready;
    final sessionEpoch = _asPositiveInt(payload['sessionEpoch']);
    return BackgroundTrackingStartResult(
      started: started,
      status: status,
      sensorOwnership: StepSensorOwnership.fromId(payload['sensorOwnership']),
      activeSensor:
          StepSensorKind.tryFromId(payload['activeSensorType']) ??
          StepSensorKind.none,
      permissionState: StepPermissionState.fromId(payload['permissionStatus']),
      servicePhase: phase,
      isReady: isReady,
      sessionEpoch: sessionEpoch,
      message: _optionalNonBlankString(payload['message']),
    );
  }
}

/// Structured result of stopping background tracking or clearing owner state.
final class BackgroundTrackingStopResult {
  const BackgroundTrackingStopResult({
    required this.stopped,
    required this.status,
    required this.sensorOwnership,
    this.message,
  });

  const BackgroundTrackingStopResult.notActive()
    : stopped = true,
      status = BackgroundTrackingStopStatus.notActive,
      sensorOwnership = StepSensorOwnership.stopped,
      message = null;

  final bool stopped;
  final BackgroundTrackingStopStatus status;
  final StepSensorOwnership sensorOwnership;
  final String? message;

  static BackgroundTrackingStopResult fromChannelMap(Object? payload) {
    if (payload is! Map<Object?, Object?>) {
      return const BackgroundTrackingStopResult(
        stopped: false,
        status: BackgroundTrackingStopStatus.error,
        sensorOwnership: StepSensorOwnership.stopped,
      );
    }
    final status = BackgroundTrackingStopStatus.fromId(payload['status']);
    final allowedStopped =
        payload['stopped'] == true &&
        (status == BackgroundTrackingStopStatus.stopped ||
            status == BackgroundTrackingStopStatus.notActive);
    return BackgroundTrackingStopResult(
      stopped: allowedStopped,
      status: status,
      sensorOwnership: StepSensorOwnership.fromId(payload['sensorOwnership']),
      message: _optionalNonBlankString(payload['message']),
    );
  }
}

/// Runtime snapshot describing native background tracking and buffer state.
final class BackgroundTrackingState {
  const BackgroundTrackingState({
    required this.isServiceRunning,
    required this.isTrackingEnabled,
    required this.isListening,
    required this.activeOwnerUserId,
    required this.sensorOwnership,
    required this.activeSensor,
    required this.hasBufferedReadings,
    required this.bufferedReadingCount,
    required this.lastBufferedSequence,
    required this.lastAcknowledgedSequence,
    this.servicePhase = BackgroundServiceStartPhase.idle,
    this.isReady = false,
    this.lastStartFailureStatus,
    this.lastStartFailureMessage,
    this.restoredFromBoot = false,
    this.bootRestorePending = false,
    this.lastBootRestoreStatus,
    this.lastBootRestoreMessage,
    this.lastSpoolFailureStatus,
    this.lastSpoolFailureMessage,
    this.sessionEpoch,
  });

  const BackgroundTrackingState.inactive()
    : isServiceRunning = false,
      isTrackingEnabled = false,
      isListening = false,
      activeOwnerUserId = null,
      sensorOwnership = StepSensorOwnership.stopped,
      activeSensor = StepSensorKind.none,
      hasBufferedReadings = false,
      bufferedReadingCount = 0,
      lastBufferedSequence = 0,
      lastAcknowledgedSequence = 0,
      servicePhase = BackgroundServiceStartPhase.idle,
      isReady = false,
      lastStartFailureStatus = null,
      lastStartFailureMessage = null,
      restoredFromBoot = false,
      bootRestorePending = false,
      lastBootRestoreStatus = null,
      lastBootRestoreMessage = null,
      lastSpoolFailureStatus = null,
      lastSpoolFailureMessage = null,
      sessionEpoch = null;

  final bool isServiceRunning;
  final bool isTrackingEnabled;
  final bool isListening;
  final String? activeOwnerUserId;
  final StepSensorOwnership sensorOwnership;
  final StepSensorKind activeSensor;
  final bool hasBufferedReadings;
  final int bufferedReadingCount;
  final int lastBufferedSequence;
  final int lastAcknowledgedSequence;
  final BackgroundServiceStartPhase servicePhase;
  final bool isReady;
  final String? lastStartFailureStatus;
  final String? lastStartFailureMessage;
  final bool restoredFromBoot;
  final bool bootRestorePending;
  final BootRestoreStatus? lastBootRestoreStatus;
  final String? lastBootRestoreMessage;
  final String? lastSpoolFailureStatus;
  final String? lastSpoolFailureMessage;
  final int? sessionEpoch;

  bool isAuthoritativelyReadyForOwner(String ownerUserId) =>
      isReady &&
      isServiceRunning &&
      servicePhase == BackgroundServiceStartPhase.ready &&
      isTrackingEnabled &&
      activeOwnerUserId == ownerUserId &&
      sensorOwnership == StepSensorOwnership.backgroundService &&
      isListening;

  static BackgroundTrackingState? tryFromChannelMap(Object? payload) {
    if (payload is! Map<Object?, Object?>) return null;
    final ownership = StepSensorOwnership.tryFromId(payload['sensorOwnership']);
    final activeSensor = StepSensorKind.tryFromId(payload['activeSensorType']);
    final bufferedCount = _asNonNegativeInt(payload['bufferedReadingCount']);
    final lastBuffered = _asNonNegativeInt(payload['lastBufferedSequence']);
    final lastAcked = _asNonNegativeInt(payload['lastAcknowledgedSequence']);
    if (ownership == null ||
        activeSensor == null ||
        bufferedCount == null ||
        lastBuffered == null ||
        lastAcked == null ||
        payload['isServiceRunning'] is! bool ||
        payload['isTrackingEnabled'] is! bool ||
        payload['isListening'] is! bool ||
        payload['hasBufferedReadings'] is! bool) {
      return null;
    }

    final rawPhase = payload['servicePhase'];
    final BackgroundServiceStartPhase servicePhase;
    if (!payload.containsKey('servicePhase') || rawPhase == null) {
      servicePhase = BackgroundServiceStartPhase.idle;
    } else {
      final parsedPhase = BackgroundServiceStartPhase.tryFromId(rawPhase);
      if (parsedPhase == null) return null;
      servicePhase = parsedPhase;
    }

    final rawIsReady = payload['isReady'];
    final bool isReady;
    if (!payload.containsKey('isReady') || rawIsReady == null) {
      isReady = false;
    } else if (rawIsReady is bool) {
      isReady = rawIsReady;
    } else {
      return null;
    }

    final rawFailureStatus = payload['lastStartFailureStatus'];
    final String? lastStartFailureStatus;
    if (rawFailureStatus == null) {
      lastStartFailureStatus = null;
    } else if (rawFailureStatus is String) {
      lastStartFailureStatus = _optionalNonBlankString(rawFailureStatus);
    } else {
      return null;
    }

    final rawFailureMessage = payload['lastStartFailureMessage'];
    final String? lastStartFailureMessage;
    if (rawFailureMessage == null) {
      lastStartFailureMessage = null;
    } else if (rawFailureMessage is String) {
      lastStartFailureMessage = _optionalNonBlankString(rawFailureMessage);
    } else {
      return null;
    }

    final rawOwner = payload['activeOwnerUserId'];
    final String? ownerUserId;
    if (rawOwner == null) {
      ownerUserId = null;
    } else if (rawOwner is String) {
      ownerUserId = _optionalNonBlankString(rawOwner);
    } else {
      return null;
    }

    final rawRestoredFromBoot = payload['restoredFromBoot'];
    final bool restoredFromBoot;
    if (!payload.containsKey('restoredFromBoot') ||
        rawRestoredFromBoot == null) {
      restoredFromBoot = false;
    } else if (rawRestoredFromBoot is bool) {
      restoredFromBoot = rawRestoredFromBoot;
    } else {
      return null;
    }

    final rawBootRestorePending = payload['bootRestorePending'];
    final bool bootRestorePending;
    if (!payload.containsKey('bootRestorePending') ||
        rawBootRestorePending == null) {
      bootRestorePending = false;
    } else if (rawBootRestorePending is bool) {
      bootRestorePending = rawBootRestorePending;
    } else {
      return null;
    }

    final rawBootStatus = payload['lastBootRestoreStatus'];
    final BootRestoreStatus? lastBootRestoreStatus;
    if (!payload.containsKey('lastBootRestoreStatus') ||
        rawBootStatus == null) {
      lastBootRestoreStatus = null;
    } else if (rawBootStatus is String) {
      lastBootRestoreStatus = BootRestoreStatus.tryFromId(rawBootStatus);
    } else {
      return null;
    }

    final rawBootMessage = payload['lastBootRestoreMessage'];
    final String? lastBootRestoreMessage;
    if (!payload.containsKey('lastBootRestoreMessage') ||
        rawBootMessage == null) {
      lastBootRestoreMessage = null;
    } else if (rawBootMessage is String) {
      lastBootRestoreMessage = _boundedDiagnosticString(rawBootMessage);
    } else {
      return null;
    }

    final rawSpoolFailureStatus = payload['lastSpoolFailureStatus'];
    final String? lastSpoolFailureStatus;
    if (!payload.containsKey('lastSpoolFailureStatus') ||
        rawSpoolFailureStatus == null) {
      lastSpoolFailureStatus = null;
    } else if (rawSpoolFailureStatus is String) {
      lastSpoolFailureStatus = _optionalNonBlankString(rawSpoolFailureStatus);
    } else {
      return null;
    }

    final rawSpoolFailureMessage = payload['lastSpoolFailureMessage'];
    final String? lastSpoolFailureMessage;
    if (!payload.containsKey('lastSpoolFailureMessage') ||
        rawSpoolFailureMessage == null) {
      lastSpoolFailureMessage = null;
    } else if (rawSpoolFailureMessage is String) {
      lastSpoolFailureMessage = _boundedDiagnosticString(
        rawSpoolFailureMessage,
      );
    } else {
      return null;
    }

    final rawSessionEpoch = payload['sessionEpoch'];
    final int? sessionEpoch;
    if (!payload.containsKey('sessionEpoch') || rawSessionEpoch == null) {
      sessionEpoch = null;
    } else if (rawSessionEpoch is int && rawSessionEpoch >= 0) {
      sessionEpoch = rawSessionEpoch;
    } else {
      return null;
    }

    return BackgroundTrackingState(
      isServiceRunning: payload['isServiceRunning']! as bool,
      isTrackingEnabled: payload['isTrackingEnabled']! as bool,
      isListening: payload['isListening']! as bool,
      activeOwnerUserId: ownerUserId,
      sensorOwnership: ownership,
      activeSensor: activeSensor,
      hasBufferedReadings:
          (payload['hasBufferedReadings']! as bool) || bufferedCount > 0,
      bufferedReadingCount: bufferedCount,
      lastBufferedSequence: lastBuffered,
      lastAcknowledgedSequence: lastAcked,
      servicePhase: servicePhase,
      isReady: isReady,
      lastStartFailureStatus: lastStartFailureStatus,
      lastStartFailureMessage: lastStartFailureMessage,
      restoredFromBoot: restoredFromBoot,
      bootRestorePending: bootRestorePending,
      lastBootRestoreStatus: lastBootRestoreStatus,
      lastBootRestoreMessage: lastBootRestoreMessage,
      lastSpoolFailureStatus: lastSpoolFailureStatus,
      lastSpoolFailureMessage: lastSpoolFailureMessage,
      sessionEpoch: sessionEpoch,
    );
  }
}

/// Sequenced, owner-scoped sensor reading persisted natively while detached.
final class BufferedStepReading {
  const BufferedStepReading({
    required this.sequence,
    required this.ownerUserId,
    required this.reading,
    this.readingId,
    this.bootEpochMs,
    this.firstTimestamp,
  });

  final int sequence;
  final String ownerUserId;
  final StepSensorReading reading;
  final String? readingId;
  final int? bootEpochMs;
  final DateTime? firstTimestamp;

  static BufferedStepReading? tryFromChannelMap(Object? payload) {
    if (payload is! Map<Object?, Object?>) return null;
    final sequence = _asPositiveInt(payload['sequence']);
    final ownerUserId = _optionalNonBlankString(payload['ownerUserId']);
    final reading = StepSensorReading.tryFromChannelMap(payload);
    if (sequence == null || ownerUserId == null || reading == null) {
      return null;
    }

    String? readingId;
    if (payload.containsKey('readingId') && payload['readingId'] != null) {
      readingId = _optionalNonBlankString(payload['readingId']);
      if (readingId == null) return null;
    }

    int? bootEpochMs;
    if (payload.containsKey('bootEpochMs') && payload['bootEpochMs'] != null) {
      final rawEpoch = payload['bootEpochMs'];
      if (rawEpoch is! int) return null;
      bootEpochMs = rawEpoch;
    }

    DateTime? firstTimestamp;
    if (payload.containsKey('firstTimestampMs') &&
        payload['firstTimestampMs'] != null) {
      final rawFirst = payload['firstTimestampMs'];
      if (rawFirst is! int) return null;
      try {
        firstTimestamp = DateTime.fromMillisecondsSinceEpoch(rawFirst);
      } on ArgumentError {
        return null;
      }
    }

    return BufferedStepReading(
      sequence: sequence,
      ownerUserId: ownerUserId,
      reading: reading,
      readingId: readingId,
      bootEpochMs: bootEpochMs,
      firstTimestamp: firstTimestamp,
    );
  }
}

/// Result of draining buffered native readings for an authenticated owner.
final class BufferedReadingsDrainResult {
  const BufferedReadingsDrainResult({
    required this.status,
    required this.ownerUserId,
    required this.readings,
    required this.lastBufferedSequence,
    required this.lastAcknowledgedSequence,
    this.message,
  });

  const BufferedReadingsDrainResult.empty({
    this.status = BufferedReadingsDrainStatus.ok,
    this.ownerUserId,
    this.message,
  }) : readings = const <BufferedStepReading>[],
       lastBufferedSequence = 0,
       lastAcknowledgedSequence = 0;

  final BufferedReadingsDrainStatus status;
  final String? ownerUserId;
  final List<BufferedStepReading> readings;
  final int lastBufferedSequence;
  final int lastAcknowledgedSequence;
  final String? message;

  static BufferedReadingsDrainResult fromChannelMap({
    required String expectedOwnerUserId,
    required Object? payload,
  }) {
    final normalizedExpected = expectedOwnerUserId.trim().toLowerCase();
    if (normalizedExpected.isEmpty) {
      return const BufferedReadingsDrainResult.empty(
        status: BufferedReadingsDrainStatus.invalidOwner,
      );
    }
    if (payload is! Map<Object?, Object?>) {
      return BufferedReadingsDrainResult.empty(
        status: BufferedReadingsDrainStatus.error,
        ownerUserId: normalizedExpected,
      );
    }
    final status = BufferedReadingsDrainStatus.fromId(payload['status']);
    final returnedOwner = _optionalNonBlankString(payload['ownerUserId'])
        ?.toLowerCase();
    final rawMessage = payload['message'];
    final message = rawMessage is String
        ? _boundedDiagnosticString(rawMessage)
        : null;
    if (status != BufferedReadingsDrainStatus.ok) {
      return BufferedReadingsDrainResult.empty(
        status: status,
        ownerUserId: returnedOwner ?? normalizedExpected,
        message: message,
      );
    }
    if (returnedOwner == null || returnedOwner != normalizedExpected) {
      return BufferedReadingsDrainResult.empty(
        status: BufferedReadingsDrainStatus.ownerMismatch,
        ownerUserId: returnedOwner,
      );
    }

    final rawList = payload['readings'];
    final lastBuffered = _asNonNegativeInt(payload['lastBufferedSequence']);
    final lastAcked = _asNonNegativeInt(payload['lastAcknowledgedSequence']);
    if (rawList is! List<Object?> ||
        lastBuffered == null ||
        lastAcked == null) {
      return BufferedReadingsDrainResult.empty(
        status: BufferedReadingsDrainStatus.error,
        ownerUserId: normalizedExpected,
      );
    }

    final parsed = <BufferedStepReading>[];
    final seenReadingIds = <String>{};
    var previousSequence = 0;
    for (final item in rawList) {
      final entry = BufferedStepReading.tryFromChannelMap(item);
      if (entry == null) {
        return BufferedReadingsDrainResult.empty(
          status: BufferedReadingsDrainStatus.error,
          ownerUserId: normalizedExpected,
        );
      }
      if (entry.ownerUserId.toLowerCase() != normalizedExpected) {
        return BufferedReadingsDrainResult.empty(
          status: BufferedReadingsDrainStatus.ownerMismatch,
          ownerUserId: entry.ownerUserId,
        );
      }
      if (entry.sequence <= previousSequence) {
        return BufferedReadingsDrainResult.empty(
          status: BufferedReadingsDrainStatus.error,
          ownerUserId: normalizedExpected,
        );
      }
      final readingId = entry.readingId;
      if (readingId != null && !seenReadingIds.add(readingId)) {
        return BufferedReadingsDrainResult.empty(
          status: BufferedReadingsDrainStatus.error,
          ownerUserId: normalizedExpected,
        );
      }
      previousSequence = entry.sequence;
      parsed.add(entry);
    }

    return BufferedReadingsDrainResult(
      status: BufferedReadingsDrainStatus.ok,
      ownerUserId: normalizedExpected,
      readings: List<BufferedStepReading>.unmodifiable(parsed),
      lastBufferedSequence: lastBuffered,
      lastAcknowledgedSequence: lastAcked,
      message: message,
    );
  }
}

/// Result of acknowledging drained native readings up to a sequence watermark.
final class BufferedReadingsAckResult {
  const BufferedReadingsAckResult({
    required this.acknowledged,
    required this.status,
    required this.acknowledgedCount,
    required this.lastAcknowledgedSequence,
    this.message,
  });

  const BufferedReadingsAckResult.error({
    this.status = BufferedReadingsAckStatus.error,
    this.message,
  }) : acknowledged = false,
       acknowledgedCount = 0,
       lastAcknowledgedSequence = 0;

  final bool acknowledged;
  final BufferedReadingsAckStatus status;
  final int acknowledgedCount;
  final int lastAcknowledgedSequence;
  final String? message;

  static BufferedReadingsAckResult fromChannelMap(Object? payload) {
    if (payload is! Map<Object?, Object?>) {
      return const BufferedReadingsAckResult.error();
    }
    final status = BufferedReadingsAckStatus.fromId(payload['status']);
    final acknowledgedCount = _asNonNegativeInt(payload['acknowledgedCount']);
    final lastAcked = _asNonNegativeInt(payload['lastAcknowledgedSequence']);
    final rawMessage = payload['message'];
    final message = rawMessage is String
        ? _boundedDiagnosticString(rawMessage)
        : null;
    if (acknowledgedCount == null || lastAcked == null) {
      return BufferedReadingsAckResult.error(status: status, message: message);
    }
    return BufferedReadingsAckResult(
      acknowledged:
          payload['acknowledged'] == true &&
          status == BufferedReadingsAckStatus.ok,
      status: status,
      acknowledgedCount: acknowledgedCount,
      lastAcknowledgedSequence: lastAcked,
      message: message,
    );
  }
}

/// Result of updating the background foreground-service notification.
final class BackgroundNotificationUpdateResult {
  const BackgroundNotificationUpdateResult({
    required this.updated,
    required this.deduplicated,
    required this.notificationsEnabled,
    required this.status,
    this.message,
  });

  const BackgroundNotificationUpdateResult.notActive()
    : updated = false,
      deduplicated = false,
      notificationsEnabled = false,
      status = BackgroundNotificationUpdateStatus.notActive,
      message = null;

  final bool updated;
  final bool deduplicated;
  final bool notificationsEnabled;
  final BackgroundNotificationUpdateStatus status;
  final String? message;

  static BackgroundNotificationUpdateResult fromChannelMap(Object? payload) {
    if (payload is! Map<Object?, Object?>) {
      return const BackgroundNotificationUpdateResult(
        updated: false,
        deduplicated: false,
        notificationsEnabled: false,
        status: BackgroundNotificationUpdateStatus.error,
      );
    }
    return BackgroundNotificationUpdateResult(
      updated: payload['updated'] == true,
      deduplicated: payload['deduplicated'] == true,
      notificationsEnabled: payload['notificationsEnabled'] == true,
      status: BackgroundNotificationUpdateStatus.fromId(payload['status']),
      message: _optionalNonBlankString(payload['message']),
    );
  }
}

String? _optionalNonBlankString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

const int _maxBootDiagnosticMessageLength = 160;
final RegExp _uuidSubstringRegex = RegExp(
  r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
);
final RegExp _controlOrWhitespaceRegex = RegExp(r'[\x00-\x1F\x7F\s]+');

String? _boundedDiagnosticString(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  final redacted = trimmed.replaceAll(_uuidSubstringRegex, '[redacted]');
  final normalized = redacted.replaceAll(_controlOrWhitespaceRegex, ' ').trim();
  if (normalized.isEmpty) return null;
  if (normalized.length <= _maxBootDiagnosticMessageLength) return normalized;
  return normalized.substring(0, _maxBootDiagnosticMessageLength).trimRight();
}

int? _asNonNegativeInt(Object? value) {
  if (value is int && value >= 0) return value;
  return null;
}

int? _asPositiveInt(Object? value) {
  if (value is int && value > 0) return value;
  return null;
}

/// Outcome status returned when seeding the native detached notification
/// display projection.
enum DisplayProjectionSeedStatus {
  accepted('accepted'),
  invalidOwner('invalid_owner'),
  ownerMismatch('owner_mismatch'),
  staleSession('stale_session'),
  invalidStepBaseline('invalid_step_baseline'),
  invalidDate('invalid_date'),
  invalidMeasurement('invalid_measurement'),
  invalidCounterBaseline('invalid_counter_baseline'),
  invalidArguments('invalid_arguments'),
  unsupported('unsupported'),
  error('error');

  const DisplayProjectionSeedStatus(this.id);
  final String id;

  static DisplayProjectionSeedStatus fromId(Object? value) {
    if (value is! String) return DisplayProjectionSeedStatus.error;
    final normalized = value.trim().toLowerCase();
    for (final status in values) {
      if (status.id == normalized) return status;
    }
    return DisplayProjectionSeedStatus.error;
  }
}

/// Confirmed, owner-scoped, non-authoritative display projection baseline sent
/// from Dart to Android so the foreground service can refresh the persistent
/// notification while Flutter is detached.
final class DisplayProjectionSeedPayload {
  const DisplayProjectionSeedPayload({
    required this.ownerUserId,
    required this.sessionEpoch,
    required this.activeLocalDate,
    required this.baseAccumulatedSteps,
    required this.sensorMode,
    this.baseCounterValue,
    this.baseElapsedRealtimeMs,
    this.heightCm,
    this.weightKg,
    this.measurementUnit = 'metric',
    this.dailyGoal,
  });

  final String ownerUserId;
  final int sessionEpoch;
  final String activeLocalDate;
  final int baseAccumulatedSteps;
  final StepSensorKind sensorMode;
  final double? baseCounterValue;
  final int? baseElapsedRealtimeMs;
  final double? heightCm;
  final double? weightKg;
  final String measurementUnit;
  final int? dailyGoal;

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'ownerUserId': ownerUserId,
    'sessionEpoch': sessionEpoch,
    'activeLocalDate': activeLocalDate,
    'baseAccumulatedSteps': baseAccumulatedSteps,
    'sensorMode': sensorMode.id,
    'baseCounterValue': baseCounterValue,
    'baseElapsedRealtimeMs': baseElapsedRealtimeMs,
    'heightCm': heightCm,
    'weightKg': weightKg,
    'measurementUnit': measurementUnit,
    if (dailyGoal != null) 'dailyGoal': dailyGoal,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DisplayProjectionSeedPayload &&
          other.ownerUserId == ownerUserId &&
          other.sessionEpoch == sessionEpoch &&
          other.activeLocalDate == activeLocalDate &&
          other.baseAccumulatedSteps == baseAccumulatedSteps &&
          other.sensorMode == sensorMode &&
          other.baseCounterValue == baseCounterValue &&
          other.baseElapsedRealtimeMs == baseElapsedRealtimeMs &&
          other.heightCm == heightCm &&
          other.weightKg == weightKg &&
          other.measurementUnit == measurementUnit &&
          other.dailyGoal == dailyGoal;

  @override
  int get hashCode => Object.hash(
    ownerUserId,
    sessionEpoch,
    activeLocalDate,
    baseAccumulatedSteps,
    sensorMode,
    baseCounterValue,
    baseElapsedRealtimeMs,
    heightCm,
    weightKg,
    measurementUnit,
    dailyGoal,
  );
}

/// Structured result of attempting to seed the native detached notification
/// display projection.
final class DisplayProjectionSeedResult {
  const DisplayProjectionSeedResult({
    required this.seeded,
    required this.status,
    this.sessionEpoch,
    this.message,
  });

  const DisplayProjectionSeedResult.unsupported()
    : seeded = false,
      status = DisplayProjectionSeedStatus.unsupported,
      sessionEpoch = null,
      message = null;

  const DisplayProjectionSeedResult.error({
    this.status = DisplayProjectionSeedStatus.error,
    this.sessionEpoch,
    this.message,
  }) : seeded = false;

  final bool seeded;
  final DisplayProjectionSeedStatus status;
  final int? sessionEpoch;
  final String? message;

  static DisplayProjectionSeedResult fromChannelMap(Object? payload) {
    if (payload is! Map<Object?, Object?>) {
      return const DisplayProjectionSeedResult.error();
    }
    final status = DisplayProjectionSeedStatus.fromId(payload['status']);
    final seeded =
        payload['seeded'] == true &&
        status == DisplayProjectionSeedStatus.accepted;
    final rawEpoch = payload['sessionEpoch'];
    final sessionEpoch = (rawEpoch is int && rawEpoch > 0) ? rawEpoch : null;
    final rawMessage = payload['message'];
    final message = rawMessage is String
        ? _boundedDiagnosticString(rawMessage)
        : null;
    return DisplayProjectionSeedResult(
      seeded: seeded,
      status: status,
      sessionEpoch: sessionEpoch,
      message: message,
    );
  }
}
