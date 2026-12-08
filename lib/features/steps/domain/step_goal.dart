import 'daily_steps_values.dart';

/// Per-user daily step target. There is exactly one row for each user.
final class StepGoal {
  StepGoal({
    required String userId,
    required this.dailyTarget,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : userId = stepsUuid(userId, 'user_id'),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    validateStepGoal(dailyTarget);
    if (this.updatedAt.isBefore(this.createdAt)) {
      throw const DailyStepsValidationException('timestamps');
    }
  }

  final String userId;
  final int dailyTarget;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'user_id': userId,
    'daily_target': dailyTarget,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory StepGoal.fromJson(Map<String, dynamic> json) => StepGoal(
    userId: stepsRequiredString(json, 'user_id'),
    dailyTarget: stepsRequiredInt(json, 'daily_target'),
    createdAt: stepsRequiredTimestamp(json, 'created_at'),
    updatedAt: stepsRequiredTimestamp(json, 'updated_at'),
  );
}

final class StepGoalDraft {
  StepGoalDraft({required this.dailyTarget}) {
    validateStepGoal(dailyTarget);
  }

  final int dailyTarget;
}
