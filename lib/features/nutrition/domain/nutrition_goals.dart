import 'package:flutter/foundation.dart';

import '../../profile/domain/profile_values.dart';

/// User-configured targets. Blank targets remain null; none are inferred.
@immutable
final class NutritionGoals {
  NutritionGoals({
    required String userId,
    required this.dailyCaloriesKcal,
    required this.dailyProteinG,
    required this.dailyCarbohydratesG,
    required this.dailyFatG,
    required this.createdAt,
    required this.updatedAt,
  }) : userId = profileUuid(userId) {
    if (dailyCaloriesKcal == null &&
        dailyProteinG == null &&
        dailyCarbohydratesG == null &&
        dailyFatG == null) {
      throw ArgumentError('At least one nutrition target is required.');
    }
    _validateTarget(dailyCaloriesKcal, max: 100000, name: 'calories');
    _validateTarget(dailyProteinG, max: 10000, name: 'protein');
    _validateTarget(dailyCarbohydratesG, max: 10000, name: 'carbohydrates');
    _validateTarget(dailyFatG, max: 10000, name: 'fat');
    if (updatedAt.isBefore(createdAt)) {
      throw ArgumentError('Nutrition goal timestamps are invalid.');
    }
  }

  final String userId;
  final double? dailyCaloriesKcal;
  final double? dailyProteinG;
  final double? dailyCarbohydratesG;
  final double? dailyFatG;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'user_id': userId,
    'daily_calories_kcal': dailyCaloriesKcal,
    'daily_protein_g': dailyProteinG,
    'daily_carbohydrates_g': dailyCarbohydratesG,
    'daily_fat_g': dailyFatG,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  factory NutritionGoals.fromJson(Map<String, dynamic> json) => NutritionGoals(
    userId: profileRequiredString(json, 'user_id'),
    dailyCaloriesKcal: _optionalNum(json, 'daily_calories_kcal'),
    dailyProteinG: _optionalNum(json, 'daily_protein_g'),
    dailyCarbohydratesG: _optionalNum(json, 'daily_carbohydrates_g'),
    dailyFatG: _optionalNum(json, 'daily_fat_g'),
    createdAt: _requiredDate(json, 'created_at'),
    updatedAt: _requiredDate(json, 'updated_at'),
  );
}

/// Editable values with one shared validation boundary.
@immutable
final class NutritionGoalsDraft {
  NutritionGoalsDraft({
    this.dailyCaloriesKcal,
    this.dailyProteinG,
    this.dailyCarbohydratesG,
    this.dailyFatG,
  }) {
    if (dailyCaloriesKcal == null &&
        dailyProteinG == null &&
        dailyCarbohydratesG == null &&
        dailyFatG == null) {
      throw ArgumentError('Set at least one nutrition goal.');
    }
    _validateTarget(dailyCaloriesKcal, max: 100000, name: 'calories');
    _validateTarget(dailyProteinG, max: 10000, name: 'protein');
    _validateTarget(dailyCarbohydratesG, max: 10000, name: 'carbohydrates');
    _validateTarget(dailyFatG, max: 10000, name: 'fat');
  }

  final double? dailyCaloriesKcal;
  final double? dailyProteinG;
  final double? dailyCarbohydratesG;
  final double? dailyFatG;

  Map<String, Object?> toJson() => {
    'daily_calories_kcal': dailyCaloriesKcal,
    'daily_protein_g': dailyProteinG,
    'daily_carbohydrates_g': dailyCarbohydratesG,
    'daily_fat_g': dailyFatG,
  };
}

void _validateTarget(
  double? value, {
  required double max,
  required String name,
}) {
  if (value != null && (!value.isFinite || value <= 0 || value > max)) {
    throw ArgumentError('The $name target must be positive and at most $max.');
  }
}

double? _optionalNum(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! num || !value.toDouble().isFinite) {
    throw FormatException('Invalid $key.');
  }
  return value.toDouble();
}

DateTime _requiredDate(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) throw FormatException('Invalid $key.');
  return DateTime.parse(value).toUtc();
}
