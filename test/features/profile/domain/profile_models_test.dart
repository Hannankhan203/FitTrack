import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';

const _userId = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  group('PersonalProfile', () {
    test('serializes and deserializes optional personal details', () {
      final profile = PersonalProfile(
        userId: _userId,
        fullName: 'Alex Morgan',
        dateOfBirth: DateTime.utc(1992, 4, 12),
        gender: 'Non-binary',
        heightCm: 172.5,
        preferredMeasurementUnit: MeasurementSystem.metric,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 2),
      );

      final restored = PersonalProfile.fromJson(profile.toJson());

      expect(restored.userId, _userId);
      expect(restored.fullName, 'Alex Morgan');
      expect(restored.dateOfBirth, DateTime.utc(1992, 4, 12));
      expect(restored.gender, 'Non-binary');
      expect(restored.heightCm, 172.5);
      expect(restored.preferredMeasurementUnit, MeasurementSystem.metric);
      expect(profile.toJson()['date_of_birth'], '1992-04-12');
    });

    test('does not invent values for optional personal details', () {
      final profile = PersonalProfile(
        userId: _userId,
        fullName: 'Alex Morgan',
        preferredMeasurementUnit: MeasurementSystem.imperial,
      );

      expect(profile.dateOfBirth, isNull);
      expect(profile.gender, isNull);
      expect(profile.heightCm, isNull);
    });

    test('rejects invalid identity, name, date, gender, and height', () {
      expect(
        () => PersonalProfile(
          userId: 'not-a-uuid',
          fullName: 'Alex',
          preferredMeasurementUnit: MeasurementSystem.metric,
        ),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(
        () => PersonalProfile(
          userId: _userId,
          fullName: '  ',
          preferredMeasurementUnit: MeasurementSystem.metric,
        ),
        throwsA(isA<ProfileValidationException>()),
      );
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      expect(
        () => PersonalProfile(
          userId: _userId,
          fullName: 'Alex',
          dateOfBirth: tomorrow,
          preferredMeasurementUnit: MeasurementSystem.metric,
        ),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(
        () => PersonalProfile(
          userId: _userId,
          fullName: 'Alex',
          gender: '  ',
          preferredMeasurementUnit: MeasurementSystem.metric,
        ),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(
        () => PersonalProfile(
          userId: _userId,
          fullName: 'Alex',
          heightCm: double.infinity,
          preferredMeasurementUnit: MeasurementSystem.metric,
        ),
        throwsA(isA<ProfileValidationException>()),
      );
    });

    test('rejects unknown units and malformed serialized dates', () {
      final base = _personalJson();
      expect(
        () => PersonalProfile.fromJson({
          ...base,
          'preferred_measurement_unit': 'yards',
        }),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(
        () =>
            PersonalProfile.fromJson({...base, 'date_of_birth': '1990-02-30'}),
        throwsA(isA<ProfileValidationException>()),
      );
    });
  });

  group('FitnessProfile', () {
    test('serializes and deserializes fitness enums and measurements', () {
      final profile = FitnessProfile(
        userId: _userId,
        currentWeightKg: 78.25,
        preferredWeightUnit: WeightUnit.lb,
        activityLevel: ActivityLevel.moderatelyActive,
        experienceLevel: FitnessExperience.intermediate,
        goalCategory: FitnessGoalCategory.gainMuscle,
      );

      final restored = FitnessProfile.fromJson(profile.toJson());

      expect(restored.currentWeightKg, 78.25);
      expect(restored.preferredWeightUnit, WeightUnit.lb);
      expect(restored.activityLevel, ActivityLevel.moderatelyActive);
      expect(restored.experienceLevel, FitnessExperience.intermediate);
      expect(restored.goalCategory, FitnessGoalCategory.gainMuscle);
      expect(profile.toJson()['goal_category'], 'gain_muscle');
    });

    test('keeps unprovided fitness details nullable and validates weight', () {
      final partial = FitnessProfile(
        userId: _userId,
        preferredWeightUnit: WeightUnit.kg,
      );
      expect(partial.currentWeightKg, isNull);
      expect(partial.activityLevel, isNull);
      expect(partial.experienceLevel, isNull);
      expect(partial.goalCategory, isNull);
      expect(
        () => FitnessProfile(
          userId: _userId,
          currentWeightKg: 0,
          preferredWeightUnit: WeightUnit.kg,
        ),
        throwsA(isA<ProfileValidationException>()),
      );
    });
  });

  group('FitnessTargets', () {
    test('serializes and deserializes current, target, and daily values', () {
      final targets = FitnessTargets(
        userId: _userId,
        currentWeightKg: 80,
        targetWeightKg: 75.5,
        dailyCalorieTarget: 2200,
        dailyProteinTargetGrams: 140,
        dailyCarbohydrateTargetGrams: 250,
        dailyFatTargetGrams: 70,
      );

      final restored = FitnessTargets.fromJson(targets.toJson());

      expect(restored.currentWeightKg, 80);
      expect(restored.targetWeightKg, 75.5);
      expect(restored.dailyCalorieTarget, 2200);
      expect(restored.dailyProteinTargetGrams, 140);
      expect(restored.dailyCarbohydrateTargetGrams, 250);
      expect(restored.dailyFatTargetGrams, 70);
    });

    test('allows unconfigured targets and rejects invalid numeric values', () {
      final empty = FitnessTargets(userId: _userId);
      expect(empty.dailyCalorieTarget, isNull);
      expect(empty.dailyProteinTargetGrams, isNull);
      expect(
        () => FitnessTargets(userId: _userId, targetWeightKg: double.nan),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(
        () => FitnessTargets(userId: _userId, dailyCalorieTarget: 0),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(
        () => FitnessTargets(userId: _userId, dailyFatTargetGrams: -1),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(
        () => FitnessTargets.fromJson({
          ..._targetsJson(),
          'daily_calorie_target': 2.5,
        }),
        throwsA(isA<ProfileValidationException>()),
      );
    });
  });
}

ProfileJson _personalJson() => {
  'user_id': _userId,
  'full_name': 'Alex Morgan',
  'date_of_birth': null,
  'gender': null,
  'height_cm': null,
  'preferred_measurement_unit': 'metric',
  'created_at': null,
  'updated_at': null,
};

ProfileJson _targetsJson() => {
  'user_id': _userId,
  'current_weight_kg': null,
  'target_weight_kg': null,
  'daily_calorie_target': null,
  'daily_protein_target_grams': null,
  'daily_carbohydrate_target_grams': null,
  'daily_fat_target_grams': null,
  'created_at': null,
  'updated_at': null,
};
