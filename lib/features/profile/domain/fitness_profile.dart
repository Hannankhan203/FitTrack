import 'profile_values.dart';

class FitnessProfile {
  FitnessProfile({
    required String userId,
    required this.preferredWeightUnit,
    double? currentWeightKg,
    this.activityLevel,
    this.experienceLevel,
    this.goalCategory,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : userId = profileUuid(userId),
       currentWeightKg = profilePositiveNumber(
         currentWeightKg,
         'current_weight_kg',
       ),
       createdAt = profileUtc(createdAt),
       updatedAt = profileUtc(updatedAt) {
    validateProfileTimestamps(this.createdAt, this.updatedAt);
  }

  final String userId;
  final double? currentWeightKg;
  final WeightUnit preferredWeightUnit;
  final ActivityLevel? activityLevel;
  final FitnessExperience? experienceLevel;
  final FitnessGoalCategory? goalCategory;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  ProfileJson toJson() => {
    'user_id': userId,
    'current_weight_kg': currentWeightKg,
    'preferred_weight_unit': profileEnumToJson(preferredWeightUnit),
    'activity_level': activityLevel == null
        ? null
        : profileEnumToJson(activityLevel!),
    'experience_level': experienceLevel == null
        ? null
        : profileEnumToJson(experienceLevel!),
    'goal_category': goalCategory == null
        ? null
        : profileEnumToJson(goalCategory!),
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };

  factory FitnessProfile.fromJson(ProfileJson json) => FitnessProfile(
    userId: profileRequiredString(json, 'user_id'),
    currentWeightKg: profileOptionalDouble(json, 'current_weight_kg'),
    preferredWeightUnit: profileEnumFromJson(
      json['preferred_weight_unit'],
      WeightUnit.values,
      'preferred_weight_unit',
    ),
    activityLevel: json['activity_level'] == null
        ? null
        : profileEnumFromJson(
            json['activity_level'],
            ActivityLevel.values,
            'activity_level',
          ),
    experienceLevel: json['experience_level'] == null
        ? null
        : profileEnumFromJson(
            json['experience_level'],
            FitnessExperience.values,
            'experience_level',
          ),
    goalCategory: json['goal_category'] == null
        ? null
        : profileEnumFromJson(
            json['goal_category'],
            FitnessGoalCategory.values,
            'goal_category',
          ),
    createdAt: profileOptionalTimestamp(json, 'created_at'),
    updatedAt: profileOptionalTimestamp(json, 'updated_at'),
  );
}
