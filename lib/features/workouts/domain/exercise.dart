import 'exercise_media.dart';
import 'muscle_group.dart';
import 'workout_load.dart';

export 'exercise_media.dart'
    show
        CustomExerciseVideoAttachment,
        CustomVideoInvalid,
        CustomVideoValid,
        CustomVideoValidationErrorCode,
        CustomVideoValidationResult,
        ExerciseDemonstrationVideo,
        ExerciseIllustrationAsset,
        ExerciseMovementPattern,
        IllustrationEquipmentVisual,
        MediaLicenseInfo;
export 'muscle_group.dart'
    show
        AnatomicalView,
        MuscleGroup,
        MuscleInvolvement,
        MuscleRegion,
        MuscleResolutionResult,
        MuscleRole,
        MuscleTaxonomy;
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
  static const int maxNameLength = 100;
  static const int maxDescriptionLength = 600;
  static const int minStrengthInstructions = 2;
  static const int maxInstructions = 20;
  static const int maxInstructionLength = 500;
  static const int maxPrimaryMuscles = 10;
  static const int maxSecondaryMuscles = 10;
  static const int maxMuscleLabelLength = 60;
  static const int maxSafetyTips = 10;
  static const int maxCommonMistakes = 10;
  static const int maxGuidanceItemLength = 300;
  static const int minDefaultRestSeconds = 15;
  static const int maxDefaultRestSeconds = 600;

  Exercise({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.description,
    required List<String> instructions,
    required List<String> primaryMuscles,
    List<String> secondaryMuscles = const [],
    List<MuscleGroup>? primaryMuscleGroups,
    List<MuscleGroup>? secondaryMuscleGroups,
    List<Equipment> equipment = const [],
    required this.difficulty,
    required this.type,
    required this.source,
    this.ownerUserId,
    this.defaultLoadType,
    this.defaultLoadBasis,
    this.defaultRestSeconds,
    List<String> safetyTips = const [],
    List<String> commonMistakes = const [],
    this.localVideoAttachment,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : instructions = List.unmodifiable(instructions.map(_cleanText)),
       primaryMuscles = List.unmodifiable(primaryMuscles.map(_cleanText)),
       secondaryMuscles = List.unmodifiable(secondaryMuscles.map(_cleanText)),
       primaryMuscleGroups = List.unmodifiable(
         primaryMuscleGroups != null
             ? _dedupeMuscleGroups(primaryMuscleGroups)
             : MuscleTaxonomy.resolveLabels(primaryMuscles),
       ),
       secondaryMuscleGroups = List.unmodifiable(
         secondaryMuscleGroups != null
             ? _dedupeMuscleGroups(secondaryMuscleGroups)
             : _resolveSecondaryMuscleGroups(
                 secondaryMuscles: secondaryMuscles,
                 primaryMuscleGroups: primaryMuscleGroups != null
                     ? _dedupeMuscleGroups(primaryMuscleGroups)
                     : MuscleTaxonomy.resolveLabels(primaryMuscles),
               ),
       ),
       equipment = List.unmodifiable(equipment),
       safetyTips = List.unmodifiable(safetyTips.map(_cleanText)),
       commonMistakes = List.unmodifiable(commonMistakes.map(_cleanText)),
       createdAt = createdAt?.toUtc(),
       updatedAt = updatedAt?.toUtc() {
    _validate(
      hasExplicitSecondaryGroups: secondaryMuscleGroups != null,
    );
  }

  final String id;
  final String name;
  final String categoryId;
  final String description;
  final List<String> instructions;
  final List<String> primaryMuscles;
  final List<String> secondaryMuscles;
  final List<MuscleGroup> primaryMuscleGroups;
  final List<MuscleGroup> secondaryMuscleGroups;
  final List<Equipment> equipment;
  final ExerciseDifficulty difficulty;
  final ExerciseType type;
  final ExerciseSource source;
  final String? ownerUserId;
  final WorkoutLoadType? defaultLoadType;
  final WorkoutLoadBasis? defaultLoadBasis;
  final int? defaultRestSeconds;
  final List<String> safetyTips;
  final List<String> commonMistakes;
  final CustomExerciseVideoAttachment? localVideoAttachment;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Canonical cardio classification aligned across category and type.
  bool get isCardio => type == ExerciseType.cardio;

  /// Typed list of primary followed by secondary canonical muscle involvements.
  List<MuscleInvolvement> get muscleInvolvements => List.unmodifiable([
    for (final muscle in primaryMuscleGroups)
      MuscleInvolvement(muscle: muscle, role: MuscleRole.primary),
    for (final muscle in secondaryMuscleGroups)
      MuscleInvolvement(muscle: muscle, role: MuscleRole.secondary),
  ]);

  void _validate({required bool hasExplicitSecondaryGroups}) {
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
    if ((categoryId == 'cardio') != (type == ExerciseType.cardio)) {
      throw const ExerciseValidationException(
        'exercise_type',
        'Cardio category exercises must use the cardio type, and cardio type exercises must use the cardio category.',
      );
    }
    if (name.trim().isEmpty || name.trim().length > maxNameLength) {
      throw const ExerciseValidationException(
        'name',
        'Name must contain 1 to 100 characters.',
      );
    }
    if (description.trim().isEmpty ||
        description.trim().length > maxDescriptionLength) {
      throw const ExerciseValidationException(
        'description',
        'Description must contain 1 to 600 characters.',
      );
    }
    final allowsOptionalMusclesAndInstructions =
        categoryId == 'cardio' && type == ExerciseType.cardio;
    if ((!allowsOptionalMusclesAndInstructions &&
            instructions.length < minStrengthInstructions) ||
        instructions.any((step) => step.isEmpty)) {
      throw const ExerciseValidationException(
        'instructions',
        'Provide at least two non-empty steps.',
      );
    }
    if (instructions.length > maxInstructions) {
      throw const ExerciseValidationException(
        'instructions',
        'Provide at most 20 instruction steps.',
      );
    }
    if (instructions.any((step) => step.length > maxInstructionLength)) {
      throw const ExerciseValidationException(
        'instructions',
        'Each instruction step must be 500 characters or fewer.',
      );
    }
    if ((!allowsOptionalMusclesAndInstructions && primaryMuscles.isEmpty) ||
        primaryMuscles.any((muscle) => muscle.isEmpty)) {
      throw const ExerciseValidationException(
        'primary_muscles',
        'Provide at least one primary muscle.',
      );
    }
    if (primaryMuscles.length > maxPrimaryMuscles) {
      throw const ExerciseValidationException(
        'primary_muscles',
        'Provide at most 10 primary muscles.',
      );
    }
    if (primaryMuscles.any((muscle) => muscle.length > maxMuscleLabelLength)) {
      throw const ExerciseValidationException(
        'primary_muscles',
        'Each primary muscle name must be 60 characters or fewer.',
      );
    }
    if (secondaryMuscles.length > maxSecondaryMuscles) {
      throw const ExerciseValidationException(
        'secondary_muscles',
        'Provide at most 10 secondary muscles.',
      );
    }
    if (secondaryMuscles.any((muscle) => muscle.isEmpty)) {
      throw const ExerciseValidationException(
        'secondary_muscles',
        'Muscle names cannot be empty.',
      );
    }
    if (secondaryMuscles.any(
      (muscle) => muscle.length > maxMuscleLabelLength,
    )) {
      throw const ExerciseValidationException(
        'secondary_muscles',
        'Each secondary muscle name must be 60 characters or fewer.',
      );
    }
    if (primaryMuscleGroups.length > maxPrimaryMuscles) {
      throw const ExerciseValidationException(
        'primary_muscle_groups',
        'Provide at most 10 primary muscle groups.',
      );
    }
    if (secondaryMuscleGroups.length > maxSecondaryMuscles) {
      throw const ExerciseValidationException(
        'secondary_muscle_groups',
        'Provide at most 10 secondary muscle groups.',
      );
    }
    if (hasExplicitSecondaryGroups) {
      final primarySet = primaryMuscleGroups.toSet();
      if (secondaryMuscleGroups.any(primarySet.contains)) {
        throw const ExerciseValidationException(
          'secondary_muscle_groups',
          'A muscle group cannot be listed as both primary and secondary.',
        );
      }
    }
    if (safetyTips.length > maxSafetyTips) {
      throw const ExerciseValidationException(
        'safety_tips',
        'Provide at most 10 safety tips.',
      );
    }
    if (safetyTips.any((tip) => tip.isEmpty)) {
      throw const ExerciseValidationException(
        'safety_tips',
        'Safety tips cannot be empty.',
      );
    }
    if (safetyTips.any((tip) => tip.length > maxGuidanceItemLength)) {
      throw const ExerciseValidationException(
        'safety_tips',
        'Each safety tip must be 300 characters or fewer.',
      );
    }
    if (commonMistakes.length > maxCommonMistakes) {
      throw const ExerciseValidationException(
        'common_mistakes',
        'Provide at most 10 common mistakes.',
      );
    }
    if (commonMistakes.any((mistake) => mistake.isEmpty)) {
      throw const ExerciseValidationException(
        'common_mistakes',
        'Common mistakes cannot be empty.',
      );
    }
    if (commonMistakes.any(
      (mistake) => mistake.length > maxGuidanceItemLength,
    )) {
      throw const ExerciseValidationException(
        'common_mistakes',
        'Each common mistake must be 300 characters or fewer.',
      );
    }
    if (type == ExerciseType.cardio && defaultRestSeconds != null) {
      throw const ExerciseValidationException(
        'default_rest_seconds',
        'Cardio exercises cannot define a strength default rest duration.',
      );
    }
    if (defaultRestSeconds != null &&
        (defaultRestSeconds! < minDefaultRestSeconds ||
            defaultRestSeconds! > maxDefaultRestSeconds)) {
      throw const ExerciseValidationException(
        'default_rest_seconds',
        'Default rest duration must be between 15 and 600 seconds.',
      );
    }
    if (type == ExerciseType.cardio &&
        (defaultLoadType != null || defaultLoadBasis != null)) {
      throw const ExerciseValidationException(
        'default_load_type',
        'Cardio exercises cannot define strength load defaults.',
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
    if (localVideoAttachment != null) {
      if (source == ExerciseSource.builtIn) {
        throw const ExerciseValidationException(
          'local_video_attachment',
          'Built-in exercises cannot define custom local video attachments.',
        );
      }
      final attachmentOwner = localVideoAttachment!.ownerUserIdFromPath;
      if (attachmentOwner == null ||
          ownerUserId == null ||
          attachmentOwner != ownerUserId!.toLowerCase()) {
        throw const ExerciseValidationException(
          'local_video_attachment',
          'Custom video attachment owner must match the exercise owner.',
        );
      }
    }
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
    'primary_muscle_groups': primaryMuscleGroups
        .map((group) => group.id)
        .toList(growable: false),
    'secondary_muscle_groups': secondaryMuscleGroups
        .map((group) => group.id)
        .toList(growable: false),
    'equipment': equipment.map(_equipmentToStorage).toList(growable: false),
    'difficulty': difficulty.name,
    'exercise_type': type.name,
    'source': source.name,
    'owner_user_id': ownerUserId,
    'default_load_type': defaultLoadType?.storageValue,
    'default_load_basis': defaultLoadBasis?.storageValue,
    'default_rest_seconds': defaultRestSeconds,
    'safety_tips': safetyTips,
    'common_mistakes': commonMistakes,
    if (localVideoAttachment != null)
      'local_video_attachment': localVideoAttachment!.toJson(),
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
      final int? defaultRestSeconds = switch (json['default_rest_seconds']) {
        null => null,
        final int value => value,
        _ => throw const FormatException('Invalid default_rest_seconds.'),
      };
      final rawLocalVideo = json['local_video_attachment'];
      final CustomExerciseVideoAttachment? localVideoAttachment =
          switch (rawLocalVideo) {
            null => null,
            final Map value => CustomExerciseVideoAttachment.fromJson(
              Map<String, dynamic>.from(value),
            ),
            _ => throw const FormatException('Invalid local_video_attachment.'),
          };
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
        primaryMuscleGroups: _optionalMuscleGroupList(
          json['primary_muscle_groups'],
          'primary_muscle_groups',
        ),
        secondaryMuscleGroups: _optionalMuscleGroupList(
          json['secondary_muscle_groups'],
          'secondary_muscle_groups',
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
        defaultRestSeconds: defaultRestSeconds,
        safetyTips: _stringList(
          json['safety_tips'] ?? const <String>[],
          'safety_tips',
        ),
        commonMistakes: _stringList(
          json['common_mistakes'] ?? const <String>[],
          'common_mistakes',
        ),
        localVideoAttachment: localVideoAttachment,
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

List<MuscleGroup> _dedupeMuscleGroups(Iterable<MuscleGroup> groups) {
  final result = <MuscleGroup>[];
  final seen = <MuscleGroup>{};
  for (final group in groups) {
    if (seen.add(group)) {
      result.add(group);
    }
  }
  return result;
}

List<MuscleGroup> _resolveSecondaryMuscleGroups({
  required List<String> secondaryMuscles,
  required List<MuscleGroup> primaryMuscleGroups,
}) {
  final primarySet = primaryMuscleGroups.toSet();
  return MuscleTaxonomy.resolveLabels(
    secondaryMuscles,
  ).where((group) => !primarySet.contains(group)).toList(growable: false);
}

List<MuscleGroup>? _optionalMuscleGroupList(Object? value, String field) {
  if (value == null) return null;
  if (value is! List || value.any((item) => item is! String)) {
    throw FormatException('Invalid $field.');
  }
  return value.cast<String>().map(MuscleGroup.fromId).toList(growable: false);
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
