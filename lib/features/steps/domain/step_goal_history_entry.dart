import 'daily_steps_values.dart';

/// Immutable effective-dated daily step target entry stored in
/// `public.daily_step_goal_history`.
///
/// At most one entry exists per `(ownerUserId, effectiveDate)`. Changing the
/// daily target on a new date preserves earlier entries so historical streaks
/// are evaluated against the target effective on each date.
final class StepGoalHistoryEntry {
  StepGoalHistoryEntry({
    required String id,
    required String ownerUserId,
    required DateTime effectiveDate,
    required this.dailyTarget,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : id = stepsUuid(id, 'id'),
       ownerUserId = stepsUuid(ownerUserId, 'owner_user_id'),
       effectiveDate = stepsCalendarDate(effectiveDate),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    validateStepGoal(dailyTarget);
    if (this.updatedAt.isBefore(this.createdAt)) {
      throw const DailyStepsValidationException('timestamps');
    }
  }

  final String id;
  final String ownerUserId;

  /// Date-only UTC carrier retaining the user's local effective calendar date.
  final DateTime effectiveDate;

  final int dailyTarget;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerUserId,
    'effective_date': formatStepsDate(effectiveDate),
    'daily_target': dailyTarget,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory StepGoalHistoryEntry.fromJson(Map<String, dynamic> json) =>
      StepGoalHistoryEntry(
        id: stepsRequiredString(json, 'id'),
        ownerUserId: stepsRequiredString(json, 'owner_user_id'),
        effectiveDate: parseStepsDate(json['effective_date']),
        dailyTarget: stepsRequiredInt(json, 'daily_target'),
        createdAt: stepsRequiredTimestamp(json, 'created_at'),
        updatedAt: stepsRequiredTimestamp(json, 'updated_at'),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepGoalHistoryEntry &&
          other.id == id &&
          other.ownerUserId == ownerUserId &&
          other.effectiveDate == effectiveDate &&
          other.dailyTarget == dailyTarget &&
          other.createdAt == createdAt &&
          other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    ownerUserId,
    effectiveDate,
    dailyTarget,
    createdAt,
    updatedAt,
  );
}

final class StepGoalHistoryDraft {
  StepGoalHistoryDraft({
    required DateTime effectiveDate,
    required this.dailyTarget,
  }) : effectiveDate = stepsCalendarDate(effectiveDate) {
    validateStepGoal(dailyTarget);
  }

  final DateTime effectiveDate;
  final int dailyTarget;

  Map<String, Object?> toDatabaseJson() => {
    'effective_date': formatStepsDate(effectiveDate),
    'daily_target': dailyTarget,
  };
}
