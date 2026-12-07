import 'profile_values.dart';

class FitnessTargets {
  FitnessTargets({
    required String userId,
    double? currentWeightKg,
    double? targetWeightKg,
    int? dailyCalorieTarget,
    int? dailyProteinTargetGrams,
    int? dailyCarbohydrateTargetGrams,
    int? dailyFatTargetGrams,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : userId = profileUuid(userId),
       currentWeightKg = profilePositiveNumber(
         currentWeightKg,
         'current_weight_kg',
       ),
       targetWeightKg = profilePositiveNumber(
         targetWeightKg,
         'target_weight_kg',
       ),
       dailyCalorieTarget = profilePositiveInteger(
         dailyCalorieTarget,
         'daily_calorie_target',
       ),
       dailyProteinTargetGrams = profileNonNegativeInteger(
         dailyProteinTargetGrams,
         'daily_protein_target_grams',
       ),
       dailyCarbohydrateTargetGrams = profileNonNegativeInteger(
         dailyCarbohydrateTargetGrams,
         'daily_carbohydrate_target_grams',
       ),
       dailyFatTargetGrams = profileNonNegativeInteger(
         dailyFatTargetGrams,
         'daily_fat_target_grams',
       ),
       createdAt = profileUtc(createdAt),
       updatedAt = profileUtc(updatedAt) {
    validateProfileTimestamps(this.createdAt, this.updatedAt);
  }

  final String userId;
  final double? currentWeightKg;
  final double? targetWeightKg;
  final int? dailyCalorieTarget;
  final int? dailyProteinTargetGrams;
  final int? dailyCarbohydrateTargetGrams;
  final int? dailyFatTargetGrams;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  ProfileJson toJson() => {
    'user_id': userId,
    'current_weight_kg': currentWeightKg,
    'target_weight_kg': targetWeightKg,
    'daily_calorie_target': dailyCalorieTarget,
    'daily_protein_target_grams': dailyProteinTargetGrams,
    'daily_carbohydrate_target_grams': dailyCarbohydrateTargetGrams,
    'daily_fat_target_grams': dailyFatTargetGrams,
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };

  factory FitnessTargets.fromJson(ProfileJson json) => FitnessTargets(
    userId: profileRequiredString(json, 'user_id'),
    currentWeightKg: profileOptionalDouble(json, 'current_weight_kg'),
    targetWeightKg: profileOptionalDouble(json, 'target_weight_kg'),
    dailyCalorieTarget: profileOptionalInt(json, 'daily_calorie_target'),
    dailyProteinTargetGrams: profileOptionalInt(
      json,
      'daily_protein_target_grams',
    ),
    dailyCarbohydrateTargetGrams: profileOptionalInt(
      json,
      'daily_carbohydrate_target_grams',
    ),
    dailyFatTargetGrams: profileOptionalInt(json, 'daily_fat_target_grams'),
    createdAt: profileOptionalTimestamp(json, 'created_at'),
    updatedAt: profileOptionalTimestamp(json, 'updated_at'),
  );
}
