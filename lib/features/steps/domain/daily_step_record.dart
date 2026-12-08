import 'daily_steps_values.dart';

/// Future collection mechanisms are represented in the schema/model only;
/// this phase records no device or health data automatically.
enum StepRecordingSource {
  manual('manual'),
  device('device'),
  healthIntegration('health_integration');

  const StepRecordingSource(this.id);
  final String id;

  static StepRecordingSource fromId(String id) => values.firstWhere(
    (source) => source.id == id,
    orElse: () => throw const DailyStepsValidationException('source'),
  );
}

/// Persisted daily aggregate. Calendar dates are UTC-midnight carriers for a
/// date-only value; never convert this field to local time for display.
final class DailyStepRecord {
  DailyStepRecord({
    required String id,
    required String ownerUserId,
    required DateTime calendarDate,
    required this.stepCount,
    required this.source,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : id = stepsUuid(id, 'id'),
       ownerUserId = stepsUuid(ownerUserId, 'owner_user_id'),
       calendarDate = stepsCalendarDate(calendarDate),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    stepsNonNegativeCount(stepCount, 'step_count');
    if (this.updatedAt.isBefore(this.createdAt)) {
      throw const DailyStepsValidationException('timestamps');
    }
  }

  final String id;
  final String ownerUserId;
  final DateTime calendarDate;
  final int stepCount;
  final StepRecordingSource source;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerUserId,
    'record_date': formatStepsDate(calendarDate),
    'step_count': stepCount,
    'recording_source': source.id,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory DailyStepRecord.fromJson(Map<String, dynamic> json) =>
      DailyStepRecord(
        id: stepsRequiredString(json, 'id'),
        ownerUserId: stepsRequiredString(json, 'owner_user_id'),
        calendarDate: parseStepsDate(json['record_date']),
        stepCount: stepsRequiredInt(json, 'step_count'),
        source: StepRecordingSource.fromId(
          stepsRequiredString(json, 'recording_source'),
        ),
        createdAt: stepsRequiredTimestamp(json, 'created_at'),
        updatedAt: stepsRequiredTimestamp(json, 'updated_at'),
      );
}

/// Validated create/update input. Owner and persistence identity come from the
/// repository/session, not from a presentation caller.
final class DailyStepRecordDraft {
  DailyStepRecordDraft({
    required DateTime calendarDate,
    required this.stepCount,
    this.source = StepRecordingSource.manual,
  }) : calendarDate = validateStepsEntryDate(calendarDate) {
    stepsNonNegativeCount(stepCount, 'step_count');
  }

  final DateTime calendarDate;
  final int stepCount;
  final StepRecordingSource source;

  Map<String, Object?> toDatabaseJson() => {
    'record_date': formatStepsDate(calendarDate),
    'step_count': stepCount,
    'recording_source': source.id,
  };
}
