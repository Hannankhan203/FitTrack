import 'weight_values.dart';

final class WeightGoal {
  WeightGoal({
    required String id,
    required String ownerUserId,
    required double targetWeightKg,
    required DateTime goalCreatedOn,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : id = weightUuid(id, 'id'),
       ownerUserId = weightUuid(ownerUserId, 'owner_user_id'),
       targetWeightKg = validateWeightKg(targetWeightKg, 'target_weight_kg'),
       goalCreatedOn = validateWeightGoalDate(goalCreatedOn),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    validateWeightTimestamps(this.createdAt, this.updatedAt);
  }

  final String id;
  final String ownerUserId;
  final double targetWeightKg;
  final DateTime goalCreatedOn;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerUserId,
    'target_weight_kg': targetWeightKg,
    'goal_created_on': formatWeightDate(goalCreatedOn),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory WeightGoal.fromJson(Map<String, dynamic> json) => WeightGoal(
    id: weightRequiredString(json, 'id'),
    ownerUserId: weightRequiredString(json, 'owner_user_id'),
    targetWeightKg: weightRequiredNumber(json, 'target_weight_kg'),
    goalCreatedOn: parseWeightDate(json['goal_created_on']),
    createdAt: weightRequiredTimestamp(json, 'created_at'),
    updatedAt: weightRequiredTimestamp(json, 'updated_at'),
  );
}

final class WeightGoalDraft {
  WeightGoalDraft({
    required double targetWeightKg,
    required DateTime goalCreatedOn,
  }) : targetWeightKg = validateWeightKg(targetWeightKg, 'target_weight_kg'),
       goalCreatedOn = validateWeightGoalDate(goalCreatedOn);

  final double targetWeightKg;
  final DateTime goalCreatedOn;

  Map<String, Object?> toDatabaseJson() => {
    'target_weight_kg': targetWeightKg,
    'goal_created_on': formatWeightDate(goalCreatedOn),
  };
}
