typedef ProfileJson = Map<String, Object?>;

enum MeasurementSystem { metric, imperial }

enum WeightUnit { kg, lb }

enum ActivityLevel {
  sedentary,
  lightlyActive,
  moderatelyActive,
  veryActive,
  extraActive,
}

enum FitnessExperience { beginner, intermediate, advanced }

enum FitnessGoalCategory {
  loseWeight,
  gainMuscle,
  maintainWeight,
  improveGeneralFitness,
}

class ProfileValidationException implements Exception {
  const ProfileValidationException(this.field, this.message);

  final String field;
  final String message;

  @override
  String toString() => '$field: $message';
}

String profileEnumToJson(Enum value) => switch (value) {
  MeasurementSystem.metric => 'metric',
  MeasurementSystem.imperial => 'imperial',
  WeightUnit.kg => 'kg',
  WeightUnit.lb => 'lb',
  ActivityLevel.sedentary => 'sedentary',
  ActivityLevel.lightlyActive => 'lightly_active',
  ActivityLevel.moderatelyActive => 'moderately_active',
  ActivityLevel.veryActive => 'very_active',
  ActivityLevel.extraActive => 'extra_active',
  FitnessExperience.beginner => 'beginner',
  FitnessExperience.intermediate => 'intermediate',
  FitnessExperience.advanced => 'advanced',
  FitnessGoalCategory.loseWeight => 'lose_weight',
  FitnessGoalCategory.gainMuscle => 'gain_muscle',
  FitnessGoalCategory.maintainWeight => 'maintain_weight',
  FitnessGoalCategory.improveGeneralFitness => 'improve_general_fitness',
  _ => throw const ProfileValidationException(
    'enum',
    'has an unsupported value.',
  ),
};

T profileEnumFromJson<T extends Enum>(
  Object? value,
  List<T> values,
  String field,
) {
  for (final candidate in values) {
    if (profileEnumToJson(candidate) == value) return candidate;
  }
  throw ProfileValidationException(field, 'has an unsupported value.');
}

String profileRequiredString(ProfileJson json, String key) {
  final value = json[key];
  if (value is! String) {
    throw ProfileValidationException(key, 'must be a string.');
  }
  return value;
}

String? profileOptionalString(ProfileJson json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) {
    throw ProfileValidationException(key, 'must be a string or null.');
  }
  return value;
}

double? profileOptionalDouble(ProfileJson json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! num) {
    throw ProfileValidationException(key, 'must be numeric or null.');
  }
  return value.toDouble();
}

int? profileOptionalInt(ProfileJson json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! int) {
    throw ProfileValidationException(key, 'must be an integer or null.');
  }
  return value;
}

DateTime? profileOptionalDate(ProfileJson json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) {
    throw ProfileValidationException(key, 'must be a date string or null.');
  }
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (match == null) {
    throw ProfileValidationException(key, 'must use YYYY-MM-DD format.');
  }
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final parsed = DateTime.utc(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    throw ProfileValidationException(key, 'is not a valid calendar date.');
  }
  return parsed;
}

DateTime? profileOptionalTimestamp(ProfileJson json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) {
    throw ProfileValidationException(
      key,
      'must be a timestamp string or null.',
    );
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null) {
    throw ProfileValidationException(key, 'must be a valid timestamp.');
  }
  return parsed.toUtc();
}

String profileUuid(String value) {
  final normalized = value.trim().toLowerCase();
  if (!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
      .hasMatch(normalized)) {
    throw const ProfileValidationException('user_id', 'must be a UUID.');
  }
  return normalized;
}

String profileText(String value, String field, {required int maxLength}) {
  final normalized = value.trim();
  if (normalized.isEmpty || normalized.length > maxLength) {
    throw ProfileValidationException(
      field,
      'must contain between 1 and $maxLength characters.',
    );
  }
  return normalized;
}

double? profilePositiveNumber(
  double? value,
  String field, {
  double maximum = 9999999.99,
}) {
  if (value != null && (!value.isFinite || value <= 0 || value > maximum)) {
    throw ProfileValidationException(
      field,
      'must be finite, above zero, and within the supported storage range.',
    );
  }
  return value;
}

int? profilePositiveInteger(int? value, String field) {
  if (value != null && (value <= 0 || value > 2147483647)) {
    throw ProfileValidationException(
      field,
      'must be above zero and within the supported integer range.',
    );
  }
  return value;
}

int? profileNonNegativeInteger(int? value, String field) {
  if (value != null && (value < 0 || value > 2147483647)) {
    throw ProfileValidationException(
      field,
      'must be non-negative and within the supported integer range.',
    );
  }
  return value;
}

DateTime? profileDateOnly(DateTime? value) =>
    value == null ? null : DateTime.utc(value.year, value.month, value.day);

String? profileDateToJson(DateTime? value) => value == null
    ? null
    : '${value.year.toString().padLeft(4, '0')}-'
          '${value.month.toString().padLeft(2, '0')}-'
          '${value.day.toString().padLeft(2, '0')}';

DateTime? profileUtc(DateTime? value) => value?.toUtc();

void validateProfileTimestamps(DateTime? createdAt, DateTime? updatedAt) {
  if (createdAt != null && updatedAt != null && updatedAt.isBefore(createdAt)) {
    throw const ProfileValidationException(
      'updated_at',
      'cannot be earlier than created_at.',
    );
  }
}
