import 'daily_steps_values.dart';
import 'step_tracking_models.dart';

/// Owner-scoped local checkpoint preserving both [DailyStepAccumulatorState]
/// and Supabase synchronization metadata across app restarts.
///
/// Checkpoints are strictly bound to one authenticated [ownerUserId] and one
/// local [calendarDate] (stored as a UTC date-only carrier via
/// [stepsCalendarDate]).
final class DailyStepCheckpoint {
  DailyStepCheckpoint({
    required String ownerUserId,
    required DateTime calendarDate,
    required this.accumulatedSteps,
    required this.sensorKind,
    this.lastCounterValue,
    DateTime? lastEventTimestamp,
    this.lastElapsedRealtimeMs,
    required DateTime updatedAt,
    this.lastSyncedSteps,
    String? lastSyncedRecordId,
    DateTime? lastSyncedUpdatedAt,
    required this.pendingSync,
    this.isManualBaseline = false,
    DateTime? manualBaselineUpdatedAt,
    this.lastAppliedSpoolSequence,
  }) : ownerUserId = stepsUuid(ownerUserId, 'owner_user_id'),
       calendarDate = stepsCalendarDate(calendarDate),
       lastEventTimestamp = lastEventTimestamp?.toUtc(),
       updatedAt = updatedAt.toUtc(),
       lastSyncedRecordId = lastSyncedRecordId == null
           ? null
           : stepsUuid(lastSyncedRecordId, 'last_synced_record_id'),
       lastSyncedUpdatedAt = lastSyncedUpdatedAt?.toUtc(),
       manualBaselineUpdatedAt = manualBaselineUpdatedAt?.toUtc() {
    stepsNonNegativeCount(accumulatedSteps, 'step_count');
    if (lastCounterValue != null) {
      stepsNonNegativeCount(lastCounterValue!, 'last_counter_value');
    }
    if (lastElapsedRealtimeMs != null && lastElapsedRealtimeMs! < 0) {
      throw const DailyStepsValidationException('last_elapsed_realtime_ms');
    }
    if (lastSyncedSteps != null) {
      stepsNonNegativeCount(lastSyncedSteps!, 'last_synced_steps');
    }
    if ((this.lastSyncedRecordId != null) !=
        (this.lastSyncedUpdatedAt != null)) {
      throw const DailyStepsValidationException('last_synced_updated_at');
    }
    if ((this.lastSyncedRecordId != null || this.lastSyncedUpdatedAt != null) &&
        lastSyncedSteps == null) {
      throw const DailyStepsValidationException('last_synced_steps');
    }
    if (lastAppliedSpoolSequence != null && lastAppliedSpoolSequence! < 1) {
      throw const DailyStepsValidationException('last_applied_spool_sequence');
    }
  }

  /// Persisted JSON schema version for forward-safe deserialization.
  static const int currentSchemaVersion = 1;

  final String ownerUserId;

  /// Date-only UTC carrier retaining local calendar components.
  final DateTime calendarDate;
  final int accumulatedSteps;
  final StepSensorKind sensorKind;
  final int? lastCounterValue;
  final DateTime? lastEventTimestamp;
  final int? lastElapsedRealtimeMs;
  final DateTime updatedAt;
  final int? lastSyncedSteps;
  final String? lastSyncedRecordId;
  final DateTime? lastSyncedUpdatedAt;
  final bool pendingSync;
  final bool isManualBaseline;
  final DateTime? manualBaselineUpdatedAt;

  /// Highest native durable spool sequence durably applied into this owner's
  /// local checkpoint/queue state, preventing duplicate counting of incremental
  /// `step_detector` buckets if the process dies before native acknowledgement.
  final int? lastAppliedSpoolSequence;

  /// Creates a checkpoint from an active [DailyStepAccumulatorState] and
  /// optional synchronization metadata.
  factory DailyStepCheckpoint.fromAccumulatorState({
    required String ownerUserId,
    required DailyStepAccumulatorState accumulatorState,
    required DateTime updatedAt,
    int? lastSyncedSteps,
    String? lastSyncedRecordId,
    DateTime? lastSyncedUpdatedAt,
    required bool pendingSync,
    DateTime? manualBaselineUpdatedAt,
    int? lastAppliedSpoolSequence,
  }) => DailyStepCheckpoint(
    ownerUserId: ownerUserId,
    calendarDate: accumulatorState.calendarDate,
    accumulatedSteps: accumulatorState.accumulatedSteps,
    sensorKind: accumulatorState.sensorKind,
    lastCounterValue: accumulatorState.lastCounterValue,
    lastEventTimestamp: accumulatorState.lastEventTimestamp,
    lastElapsedRealtimeMs: accumulatorState.lastElapsedRealtimeMs,
    updatedAt: updatedAt,
    lastSyncedSteps: lastSyncedSteps,
    lastSyncedRecordId: lastSyncedRecordId,
    lastSyncedUpdatedAt: lastSyncedUpdatedAt,
    pendingSync: pendingSync,
    isManualBaseline: accumulatorState.isManualBaseline,
    manualBaselineUpdatedAt: manualBaselineUpdatedAt,
    lastAppliedSpoolSequence: lastAppliedSpoolSequence,
  );

  /// Converts this checkpoint back into a pure-Dart [DailyStepAccumulatorState]
  /// so Prompt 1's accumulator can resume cleanly without duplicating steps.
  DailyStepAccumulatorState toAccumulatorState() => DailyStepAccumulatorState(
    calendarDate: calendarDate,
    accumulatedSteps: accumulatedSteps,
    sensorKind: sensorKind,
    lastCounterValue: lastCounterValue,
    lastElapsedRealtimeMs: lastElapsedRealtimeMs,
    lastEventTimestamp: lastEventTimestamp,
    isManualBaseline: isManualBaseline,
  );

  DailyStepCheckpoint copyWith({
    DateTime? calendarDate,
    int? accumulatedSteps,
    StepSensorKind? sensorKind,
    int? lastCounterValue,
    bool clearLastCounterValue = false,
    DateTime? lastEventTimestamp,
    bool clearLastEventTimestamp = false,
    int? lastElapsedRealtimeMs,
    bool clearLastElapsedRealtimeMs = false,
    DateTime? updatedAt,
    int? lastSyncedSteps,
    bool clearLastSyncedSteps = false,
    String? lastSyncedRecordId,
    bool clearLastSyncedRecordId = false,
    DateTime? lastSyncedUpdatedAt,
    bool clearLastSyncedUpdatedAt = false,
    bool? pendingSync,
    bool? isManualBaseline,
    DateTime? manualBaselineUpdatedAt,
    bool clearManualBaselineUpdatedAt = false,
    int? lastAppliedSpoolSequence,
    bool clearLastAppliedSpoolSequence = false,
  }) {
    return DailyStepCheckpoint(
      ownerUserId: ownerUserId,
      calendarDate: calendarDate ?? this.calendarDate,
      accumulatedSteps: accumulatedSteps ?? this.accumulatedSteps,
      sensorKind: sensorKind ?? this.sensorKind,
      lastCounterValue: clearLastCounterValue
          ? null
          : (lastCounterValue ?? this.lastCounterValue),
      lastEventTimestamp: clearLastEventTimestamp
          ? null
          : (lastEventTimestamp ?? this.lastEventTimestamp),
      lastElapsedRealtimeMs: clearLastElapsedRealtimeMs
          ? null
          : (lastElapsedRealtimeMs ?? this.lastElapsedRealtimeMs),
      updatedAt: updatedAt ?? this.updatedAt,
      lastSyncedSteps: clearLastSyncedSteps
          ? null
          : (lastSyncedSteps ?? this.lastSyncedSteps),
      lastSyncedRecordId: clearLastSyncedRecordId
          ? null
          : (lastSyncedRecordId ?? this.lastSyncedRecordId),
      lastSyncedUpdatedAt: clearLastSyncedUpdatedAt
          ? null
          : (lastSyncedUpdatedAt ?? this.lastSyncedUpdatedAt),
      pendingSync: pendingSync ?? this.pendingSync,
      isManualBaseline: isManualBaseline ?? this.isManualBaseline,
      manualBaselineUpdatedAt: clearManualBaselineUpdatedAt
          ? null
          : (manualBaselineUpdatedAt ?? this.manualBaselineUpdatedAt),
      lastAppliedSpoolSequence: clearLastAppliedSpoolSequence
          ? null
          : (lastAppliedSpoolSequence ?? this.lastAppliedSpoolSequence),
    );
  }

  Map<String, Object?> toJson() => {
    'schema_version': currentSchemaVersion,
    'owner_user_id': ownerUserId,
    'calendar_date': formatStepsDate(calendarDate),
    'accumulated_steps': accumulatedSteps,
    'sensor_kind': sensorKind.id,
    'last_counter_value': lastCounterValue,
    'last_event_timestamp': lastEventTimestamp?.toIso8601String(),
    'last_elapsed_realtime_ms': lastElapsedRealtimeMs,
    'updated_at': updatedAt.toIso8601String(),
    'last_synced_steps': lastSyncedSteps,
    'last_synced_record_id': lastSyncedRecordId,
    'last_synced_updated_at': lastSyncedUpdatedAt?.toIso8601String(),
    'pending_sync': pendingSync,
    'is_manual_baseline': isManualBaseline,
    'manual_baseline_updated_at': manualBaselineUpdatedAt?.toIso8601String(),
    if (lastAppliedSpoolSequence != null)
      'last_applied_spool_sequence': lastAppliedSpoolSequence,
  };

  /// Strictly deserializes a checkpoint map, throwing
  /// [DailyStepsValidationException] on malformed, outdated, or invalid data.
  factory DailyStepCheckpoint.fromJson(Map<String, dynamic> json) {
    final version = json['schema_version'];
    if (version is! int || version != currentSchemaVersion) {
      throw const DailyStepsValidationException('schema_version');
    }
    final sensorKind = StepSensorKind.tryFromId(json['sensor_kind']);
    if (sensorKind == null) {
      throw const DailyStepsValidationException('sensor_kind');
    }
    final pendingSync = json['pending_sync'];
    if (pendingSync is! bool) {
      throw const DailyStepsValidationException('pending_sync');
    }
    final isManualBaseline = json['is_manual_baseline'];
    if (isManualBaseline is! bool) {
      throw const DailyStepsValidationException('is_manual_baseline');
    }

    return DailyStepCheckpoint(
      ownerUserId: stepsRequiredString(json, 'owner_user_id'),
      calendarDate: parseStepsDate(json['calendar_date']),
      accumulatedSteps: stepsRequiredInt(json, 'accumulated_steps'),
      sensorKind: sensorKind,
      lastCounterValue: _optionalInt(json, 'last_counter_value'),
      lastEventTimestamp: _optionalTimestamp(json, 'last_event_timestamp'),
      lastElapsedRealtimeMs: _optionalInt(json, 'last_elapsed_realtime_ms'),
      updatedAt: stepsRequiredTimestamp(json, 'updated_at'),
      lastSyncedSteps: _optionalInt(json, 'last_synced_steps'),
      lastSyncedRecordId: _optionalString(json, 'last_synced_record_id'),
      lastSyncedUpdatedAt: _optionalTimestamp(json, 'last_synced_updated_at'),
      pendingSync: pendingSync,
      isManualBaseline: isManualBaseline,
      manualBaselineUpdatedAt: _optionalTimestamp(
        json,
        'manual_baseline_updated_at',
      ),
      lastAppliedSpoolSequence: _optionalInt(
        json,
        'last_applied_spool_sequence',
      ),
    );
  }

  /// Safely decodes a persisted checkpoint and verifies that it belongs to
  /// [expectedOwnerUserId]. Returns `null` if the payload is malformed,
  /// outdated, partially written, or belongs to a different account.
  static DailyStepCheckpoint? tryFromJson(
    Object? raw, {
    required String expectedOwnerUserId,
  }) {
    if (raw is! Map<Object?, Object?>) return null;
    final normalizedExpected = expectedOwnerUserId.trim().toLowerCase();
    final map = <String, dynamic>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) return null;
      map[key] = entry.value;
    }
    try {
      final checkpoint = DailyStepCheckpoint.fromJson(map);
      if (checkpoint.ownerUserId.toLowerCase() != normalizedExpected) {
        return null;
      }
      return checkpoint;
    } on DailyStepsValidationException {
      return null;
    }
  }

  static int? _optionalInt(Map<String, dynamic> json, String field) {
    final value = json[field];
    if (value == null) return null;
    if (value is! int) throw DailyStepsValidationException(field);
    return value;
  }

  static String? _optionalString(Map<String, dynamic> json, String field) {
    final value = json[field];
    if (value == null) return null;
    if (value is! String || value.trim().isEmpty) {
      throw DailyStepsValidationException(field);
    }
    return value;
  }

  static DateTime? _optionalTimestamp(Map<String, dynamic> json, String field) {
    final value = json[field];
    if (value == null) return null;
    if (value is! String) throw DailyStepsValidationException(field);
    try {
      return DateTime.parse(value).toUtc();
    } on FormatException {
      throw DailyStepsValidationException(field);
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DailyStepCheckpoint &&
          other.ownerUserId == ownerUserId &&
          other.calendarDate == calendarDate &&
          other.accumulatedSteps == accumulatedSteps &&
          other.sensorKind == sensorKind &&
          other.lastCounterValue == lastCounterValue &&
          other.lastEventTimestamp == lastEventTimestamp &&
          other.lastElapsedRealtimeMs == lastElapsedRealtimeMs &&
          other.updatedAt == updatedAt &&
          other.lastSyncedSteps == lastSyncedSteps &&
          other.lastSyncedRecordId == lastSyncedRecordId &&
          other.lastSyncedUpdatedAt == lastSyncedUpdatedAt &&
          other.pendingSync == pendingSync &&
          other.isManualBaseline == isManualBaseline &&
          other.manualBaselineUpdatedAt == manualBaselineUpdatedAt &&
          other.lastAppliedSpoolSequence == lastAppliedSpoolSequence;

  @override
  int get hashCode => Object.hash(
    ownerUserId,
    calendarDate,
    accumulatedSteps,
    sensorKind,
    lastCounterValue,
    lastEventTimestamp,
    lastElapsedRealtimeMs,
    updatedAt,
    lastSyncedSteps,
    lastSyncedRecordId,
    lastSyncedUpdatedAt,
    pendingSync,
    isManualBaseline,
    manualBaselineUpdatedAt,
    lastAppliedSpoolSequence,
  );
}
