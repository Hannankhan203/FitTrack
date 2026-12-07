import 'profile_values.dart';

class PersonalProfile {
  PersonalProfile({
    required String userId,
    required String fullName,
    required this.preferredMeasurementUnit,
    DateTime? dateOfBirth,
    String? gender,
    double? heightCm,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : userId = profileUuid(userId),
       fullName = profileText(fullName, 'full_name', maxLength: 100),
       dateOfBirth = profileDateOnly(dateOfBirth),
       gender = gender == null
           ? null
           : profileText(gender, 'gender', maxLength: 80),
       heightCm = profilePositiveNumber(
         heightCm,
         'height_cm',
         maximum: 99999.99,
       ),
       createdAt = profileUtc(createdAt),
       updatedAt = profileUtc(updatedAt) {
    final birthDate = this.dateOfBirth;
    final today = DateTime.now();
    if (birthDate != null &&
        birthDate.isAfter(DateTime.utc(today.year, today.month, today.day))) {
      throw const ProfileValidationException(
        'date_of_birth',
        'cannot be in the future.',
      );
    }
    validateProfileTimestamps(this.createdAt, this.updatedAt);
  }

  final String userId;
  final String fullName;
  final DateTime? dateOfBirth;
  final String? gender;
  final double? heightCm;
  final MeasurementSystem preferredMeasurementUnit;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  ProfileJson toJson() => {
    'user_id': userId,
    'full_name': fullName,
    'date_of_birth': profileDateToJson(dateOfBirth),
    'gender': gender,
    'height_cm': heightCm,
    'preferred_measurement_unit': profileEnumToJson(preferredMeasurementUnit),
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };

  factory PersonalProfile.fromJson(ProfileJson json) {
    final dateOfBirth = profileOptionalDate(json, 'date_of_birth');
    final gender = profileOptionalString(json, 'gender');
    final heightCm = profileOptionalDouble(json, 'height_cm');
    final createdAt = profileOptionalTimestamp(json, 'created_at');
    final updatedAt = profileOptionalTimestamp(json, 'updated_at');
    final unit = profileEnumFromJson(
      json['preferred_measurement_unit'],
      MeasurementSystem.values,
      'preferred_measurement_unit',
    );
    return PersonalProfile(
      userId: profileRequiredString(json, 'user_id'),
      fullName: profileRequiredString(json, 'full_name'),
      dateOfBirth: dateOfBirth,
      gender: gender,
      heightCm: heightCm,
      preferredMeasurementUnit: unit,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}
