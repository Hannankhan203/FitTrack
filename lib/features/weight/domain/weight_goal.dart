import 'weight_values.dart';

/// Persisted provenance for a weight goal's starting weight snapshot.
enum WeightGoalStartingWeightSource {
  weightRecord('weight_record'),
  profileCurrentWeight('profile_current_weight'),
  fitnessTargetsCurrentWeight('fitness_targets_current_weight');

  const WeightGoalStartingWeightSource(this.databaseValue);

  final String databaseValue;

  static WeightGoalStartingWeightSource? parseOptional(
    Map<String, dynamic> json,
    String key,
  ) {
    final value = json[key];
    if (value == null) return null;
    if (value is! String) throw WeightValidationException(key);
    for (final candidate in WeightGoalStartingWeightSource.values) {
      if (candidate.databaseValue == value) return candidate;
    }
    throw WeightValidationException(key);
  }
}

final class WeightGoal {
  WeightGoal({
    required String id,
    required String ownerUserId,
    required double targetWeightKg,
    required DateTime goalCreatedOn,
    required DateTime createdAt,
    required DateTime updatedAt,
    double? startingWeightKg,
    WeightGoalStartingWeightSource? startingWeightSource,
  }) : id = weightUuid(id, 'id'),
       ownerUserId = weightUuid(ownerUserId, 'owner_user_id'),
       targetWeightKg = validateWeightKg(targetWeightKg, 'target_weight_kg'),
       goalCreatedOn = validateWeightGoalDate(goalCreatedOn),
       startingWeightKg = _validateStartingWeightPair(
         startingWeightKg,
         startingWeightSource,
       ),
       startingWeightSource = startingWeightSource,
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    validateWeightTimestamps(this.createdAt, this.updatedAt);
  }

  final String id;
  final String ownerUserId;
  final double targetWeightKg;
  final DateTime goalCreatedOn;
  final double? startingWeightKg;
  final WeightGoalStartingWeightSource? startingWeightSource;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerUserId,
    'target_weight_kg': targetWeightKg,
    'goal_created_on': formatWeightDate(goalCreatedOn),
    'starting_weight_kg': startingWeightKg,
    'starting_weight_source': startingWeightSource?.databaseValue,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory WeightGoal.fromJson(Map<String, dynamic> json) => WeightGoal(
    id: weightRequiredString(json, 'id'),
    ownerUserId: weightRequiredString(json, 'owner_user_id'),
    targetWeightKg: weightRequiredNumber(json, 'target_weight_kg'),
    goalCreatedOn: parseWeightDate(json['goal_created_on']),
    startingWeightKg: weightOptionalNumber(json, 'starting_weight_kg'),
    startingWeightSource: WeightGoalStartingWeightSource.parseOptional(
      json,
      'starting_weight_source',
    ),
    createdAt: weightRequiredTimestamp(json, 'created_at'),
    updatedAt: weightRequiredTimestamp(json, 'updated_at'),
  );
}

final class WeightGoalDraft {
  WeightGoalDraft({
    required double targetWeightKg,
    required DateTime goalCreatedOn,
    double? startingWeightKg,
    WeightGoalStartingWeightSource? startingWeightSource,
  }) : targetWeightKg = validateWeightKg(targetWeightKg, 'target_weight_kg'),
       goalCreatedOn = validateWeightGoalDate(goalCreatedOn),
       startingWeightKg = _validateStartingWeightPair(
         startingWeightKg,
         startingWeightSource,
       ),
       startingWeightSource = startingWeightSource;

  final double targetWeightKg;
  final DateTime goalCreatedOn;
  final double? startingWeightKg;
  final WeightGoalStartingWeightSource? startingWeightSource;

  Map<String, Object?> toDatabaseJson() => {
    'target_weight_kg': targetWeightKg,
    'goal_created_on': formatWeightDate(goalCreatedOn),
    if (startingWeightKg != null && startingWeightSource != null) ...{
      'starting_weight_kg': startingWeightKg,
      'starting_weight_source': startingWeightSource!.databaseValue,
    },
  };
}

double? _validateStartingWeightPair(
  double? startingWeightKg,
  WeightGoalStartingWeightSource? startingWeightSource,
) {
  if (startingWeightKg == null && startingWeightSource == null) return null;
  if (startingWeightKg == null) {
    throw const WeightValidationException('starting_weight_kg');
  }
  if (startingWeightSource == null) {
    throw const WeightValidationException('starting_weight_source');
  }
  return validateWeightKg(startingWeightKg, 'starting_weight_kg');
}
