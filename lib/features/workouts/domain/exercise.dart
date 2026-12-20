import 'workout_load.dart';

export 'workout_load.dart' show WorkoutLoadBasis, WorkoutLoadType;

enum ExerciseDifficulty { beginner, intermediate, advanced }

enum ExerciseType { strength, cardio, bodyweight }

enum ExerciseSource { builtIn, custom }

enum Equipment {
  none,
  barbell,
  dumbbell,
  cableMachine,
  machine,
  bench,
  pullUpBar,
  kettlebell,
  resistanceBand,
  jumpRope,
  treadmill,
  stationaryBike,
  rower,
  medicineBall,
  weightPlate,
}

/// Immutable, validated exercise details. Catalog entries have no owner/times;
/// custom entries belong to the authenticated user and may have server times.
class Exercise {
  Exercise({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.description,
    required List<String> instructions,
    required List<String> primaryMuscles,
    List<String> secondaryMuscles = const [],
    List<Equipment> equipment = const [],
    required this.difficulty,
    required this.type,
    required this.source,
    this.ownerUserId,
    this.defaultLoadType,
    this.defaultLoadBasis,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : instructions = List.unmodifiable(instructions.map(_cleanText)),
       primaryMuscles = List.unmodifiable(primaryMuscles.map(_cleanText)),
       secondaryMuscles = List.unmodifiable(secondaryMuscles.map(_cleanText)),
       equipment = List.unmodifiable(equipment),
       createdAt = createdAt?.toUtc(),
       updatedAt = updatedAt?.toUtc() {
    _validate();
  }

  final String id;
  final String name;
  final String categoryId;
  final String description;
  final List<String> instructions;
  final List<String> primaryMuscles;
  final List<String> secondaryMuscles;
  final List<Equipment> equipment;
  final ExerciseDifficulty difficulty;
  final ExerciseType type;
  final ExerciseSource source;
  final String? ownerUserId;
  final WorkoutLoadType? defaultLoadType;
  final WorkoutLoadBasis? defaultLoadBasis;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  void _validate() {
    if (!_stableId.hasMatch(id) &&
        !(source == ExerciseSource.custom && _uuid.hasMatch(id))) {
      throw const ExerciseValidationException('id', 'Use a stable slug ID.');
    }
    if (!_stableId.hasMatch(categoryId)) {
      throw const ExerciseValidationException(
        'category_id',
        'Use a stable category ID.',
      );
    }
    if (name.trim().isEmpty || name.trim().length > 100) {
      throw const ExerciseValidationException(
        'name',
        'Name must contain 1 to 100 characters.',
      );
    }
    if (description.trim().isEmpty || description.trim().length > 600) {
      throw const ExerciseValidationException(
        'description',
        'Description must contain 1 to 600 characters.',
      );
    }
    final allowsOptionalMusclesAndInstructions = categoryId == 'cardio';
    if ((!allowsOptionalMusclesAndInstructions && instructions.length < 2) ||
        instructions.any((step) => step.isEmpty)) {
      throw const ExerciseValidationException(
        'instructions',
        'Provide at least two non-empty steps.',
      );
    }
    if ((!allowsOptionalMusclesAndInstructions && primaryMuscles.isEmpty) ||
        primaryMuscles.any((muscle) => muscle.isEmpty)) {
      throw const ExerciseValidationException(
        'primary_muscles',
        'Provide at least one primary muscle.',
      );
    }
    if (secondaryMuscles.any((muscle) => muscle.isEmpty)) {
      throw const ExerciseValidationException(
        'secondary_muscles',
        'Muscle names cannot be empty.',
      );
    }
    if (source == ExerciseSource.builtIn && ownerUserId != null) {
      throw const ExerciseValidationException(
        'owner_user_id',
        'Built-in exercises cannot have a user owner.',
      );
    }
    if (source == ExerciseSource.custom &&
        (ownerUserId == null || !_uuid.hasMatch(ownerUserId!))) {
      throw const ExerciseValidationException(
        'owner_user_id',
        'Custom exercises require an owner UUID.',
      );
    }
    _validateDefaultLoad(defaultLoadType, defaultLoadBasis);
    if (createdAt != null &&
        updatedAt != null &&
        updatedAt!.isBefore(createdAt!)) {
      throw const ExerciseValidationException(
        'updated_at',
        'Update time cannot precede creation time.',
      );
    }
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name.trim(),
    'category_id': categoryId,
    'description': description.trim(),
    'instructions': instructions,
    'primary_muscles': primaryMuscles,
    'secondary_muscles': secondaryMuscles,
    'equipment': equipment.map(_equipmentToStorage).toList(growable: false),
    'difficulty': difficulty.name,
    'exercise_type': type.name,
    'source': source.name,
    'owner_user_id': ownerUserId,
    'default_load_type': defaultLoadType?.storageValue,
    'default_load_basis': defaultLoadBasis?.storageValue,
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };

  factory Exercise.fromJson(Map<String, dynamic> json) {
    try {
      final owner = json['owner_user_id'] ?? json['user_id'];
      final rawSource = json['source'];
      final source = rawSource == null
          ? owner == null
                ? ExerciseSource.builtIn
                : ExerciseSource.custom
          : ExerciseSource.values.byName(rawSource as String);
      final rawLoadType = json['default_load_type'];
      final rawLoadBasis = json['default_load_basis'];
      final defaultLoadType = rawLoadType == null
          ? null
          : WorkoutLoadType.fromStorage(rawLoadType as String);
      final defaultLoadBasis = rawLoadBasis == null
          ? null
          : WorkoutLoadBasis.fromStorage(rawLoadBasis as String);
      return Exercise(
        id: json['id'] as String,
        name: json['name'] as String,
        categoryId: json['category_id'] as String,
        description: json['description'] as String,
        instructions: _stringList(json['instructions'], 'instructions'),
        primaryMuscles: _stringList(json['primary_muscles'], 'primary_muscles'),
        secondaryMuscles: _stringList(
          json['secondary_muscles'] ?? const <String>[],
          'secondary_muscles',
        ),
        equipment: _equipmentList(json['equipment']),
        difficulty: ExerciseDifficulty.values.byName(
          json['difficulty'] as String,
        ),
        type: ExerciseType.values.byName(json['exercise_type'] as String),
        source: source,
        ownerUserId: owner as String?,
        defaultLoadType: defaultLoadType,
        defaultLoadBasis: defaultLoadBasis,
        createdAt: _optionalDate(json['created_at']),
        updatedAt: _optionalDate(json['updated_at']),
      );
    } on ExerciseValidationException {
      rethrow;
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('Invalid exercise record.');
    }
  }
}

void _validateDefaultLoad(
  WorkoutLoadType? defaultLoadType,
  WorkoutLoadBasis? defaultLoadBasis,
) {
  if (defaultLoadBasis == WorkoutLoadBasis.legacyUnspecified) {
    throw const ExerciseValidationException(
      'default_load_basis',
      'Exercise defaults cannot use legacy_unspecified.',
    );
  }
  if (defaultLoadType == null) {
    if (defaultLoadBasis != null) {
      throw const ExerciseValidationException(
        'default_load_basis',
        'Default load basis requires a default load type.',
      );
    }
    return;
  }
  if (defaultLoadType == WorkoutLoadType.mass) {
    if (defaultLoadBasis != null &&
        defaultLoadBasis != WorkoutLoadBasis.total &&
        defaultLoadBasis != WorkoutLoadBasis.perHand) {
      throw const ExerciseValidationException(
        'default_load_basis',
        'Mass exercises allow only total or per_hand default load basis.',
      );
    }
    return;
  }
  if (defaultLoadBasis != null &&
      defaultLoadBasis != WorkoutLoadBasis.notApplicable) {
    throw const ExerciseValidationException(
      'default_load_basis',
      'Non-mass exercises allow only not_applicable default load basis.',
    );
  }
}

class ExerciseValidationException implements Exception {
  const ExerciseValidationException(this.field, this.message);

  final String field;
  final String message;

  @override
  String toString() => '$field: $message';
}

String _cleanText(String value) => value.trim();

List<String> _stringList(Object? value, String field) {
  if (value == null) return const <String>[];
  if (value is! List || value.any((item) => item is! String)) {
    throw FormatException('Invalid $field.');
  }
  return value.cast<String>();
}

List<Equipment> _equipmentList(Object? value) {
  if (value == null) return const <Equipment>[];
  if (value is! List || value.any((item) => item is! String)) {
    throw const FormatException('Invalid equipment list.');
  }
  return value.cast<String>().map(_equipmentFromStorage).toList();
}

String _equipmentToStorage(Equipment value) => value.name.replaceAllMapped(
  RegExp(r'[A-Z]'),
  (match) => '_${match[0]!.toLowerCase()}',
);

Equipment _equipmentFromStorage(String value) {
  final camel = value.replaceAllMapped(
    RegExp(r'_([a-z])'),
    (match) => match[1]!.toUpperCase(),
  );
  return Equipment.values.byName(camel);
}

DateTime? _optionalDate(Object? value) =>
    value == null ? null : DateTime.parse(value as String).toUtc();

final RegExp _stableId = RegExp(r'^[a-z0-9]+(?:_[a-z0-9]+)*$');
final RegExp _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);
