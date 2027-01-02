import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/muscle_group.dart';

/// Filter option for distinguishing built-in and custom exercises.
enum ExerciseSourceFilter { all, builtIn, custom }

/// Immutable filter specification shared by the Workouts Exercise Library and
/// the searchable exercise picker.
final class ExerciseFilterCriteria {
  const ExerciseFilterCriteria({
    this.query = '',
    this.source = ExerciseSourceFilter.all,
    this.categoryId,
    this.type,
    this.difficulty,
    this.equipment,
    this.muscleGroup,
  });

  final String query;
  final ExerciseSourceFilter source;
  final String? categoryId;
  final ExerciseType? type;
  final ExerciseDifficulty? difficulty;
  final Equipment? equipment;
  final MuscleGroup? muscleGroup;

  String get normalizedQuery => query.trim().toLowerCase();

  bool get hasQuery => normalizedQuery.isNotEmpty;

  /// Count of secondary attribute filters (type, difficulty, equipment, muscle).
  int get attributeFilterCount =>
      (type != null ? 1 : 0) +
      (difficulty != null ? 1 : 0) +
      (equipment != null ? 1 : 0) +
      (muscleGroup != null ? 1 : 0);

  /// Count of panel filters when source is grouped inside the filter panel.
  int get panelFilterCount =>
      (source != ExerciseSourceFilter.all ? 1 : 0) + attributeFilterCount;

  /// Whether any structured filter (excluding text search) is active.
  bool get hasNonQueryFilters =>
      categoryId != null || panelFilterCount > 0;

  /// Whether either a text query or any structured filter is active.
  bool get hasActiveFilters => hasQuery || hasNonQueryFilters;

  ExerciseFilterCriteria copyWith({
    String? query,
    ExerciseSourceFilter? source,
    String? categoryId,
    bool clearCategoryId = false,
    ExerciseType? type,
    bool clearType = false,
    ExerciseDifficulty? difficulty,
    bool clearDifficulty = false,
    Equipment? equipment,
    bool clearEquipment = false,
    MuscleGroup? muscleGroup,
    bool clearMuscleGroup = false,
  }) => ExerciseFilterCriteria(
    query: query ?? this.query,
    source: source ?? this.source,
    categoryId: clearCategoryId ? null : (categoryId ?? this.categoryId),
    type: clearType ? null : (type ?? this.type),
    difficulty: clearDifficulty ? null : (difficulty ?? this.difficulty),
    equipment: clearEquipment ? null : (equipment ?? this.equipment),
    muscleGroup: clearMuscleGroup ? null : (muscleGroup ?? this.muscleGroup),
  );

  ExerciseFilterCriteria cleared() => const ExerciseFilterCriteria();

  @override
  bool operator ==(Object other) =>
      other is ExerciseFilterCriteria &&
      other.query == query &&
      other.source == source &&
      other.categoryId == categoryId &&
      other.type == type &&
      other.difficulty == difficulty &&
      other.equipment == equipment &&
      other.muscleGroup == muscleGroup;

  @override
  int get hashCode => Object.hash(
    query,
    source,
    categoryId,
    type,
    difficulty,
    equipment,
    muscleGroup,
  );
}

/// Applies structured filters and a case-insensitive text query to an exercise
/// collection, returning an unmodifiable list of matching exercises.
///
/// Accepts either an [ExerciseFilterCriteria] instance via [criteria] or
/// individual filter arguments for backward compatibility.
List<Exercise> filterExercises({
  required List<Exercise> exercises,
  String? categoryId,
  String query = '',
  ExerciseFilterCriteria? criteria,
  ExerciseSourceFilter source = ExerciseSourceFilter.all,
  ExerciseType? type,
  ExerciseDifficulty? difficulty,
  Equipment? equipment,
  MuscleGroup? muscleGroup,
  Map<String, String> categoryNamesById = const {},
  bool excludeCardio = false,
}) {
  final effectiveQuery = criteria?.query ?? query;
  final effectiveSource = criteria?.source ?? source;
  final effectiveCategoryId = criteria != null
      ? criteria.categoryId
      : categoryId;
  final effectiveType = criteria != null ? criteria.type : type;
  final effectiveDifficulty = criteria != null
      ? criteria.difficulty
      : difficulty;
  final effectiveEquipment = criteria != null ? criteria.equipment : equipment;
  final effectiveMuscleGroup = criteria != null
      ? criteria.muscleGroup
      : muscleGroup;

  final normalizedQuery = effectiveQuery.trim().toLowerCase();

  return List.unmodifiable(
    exercises.where((exercise) {
      if (excludeCardio && exercise.type == ExerciseType.cardio) {
        return false;
      }
      final sourceMatches = switch (effectiveSource) {
        ExerciseSourceFilter.all => true,
        ExerciseSourceFilter.builtIn =>
          exercise.source == ExerciseSource.builtIn,
        ExerciseSourceFilter.custom =>
          exercise.source == ExerciseSource.custom,
      };
      if (!sourceMatches) return false;
      if (effectiveCategoryId != null &&
          exercise.categoryId != effectiveCategoryId) {
        return false;
      }
      if (effectiveType != null && exercise.type != effectiveType) {
        return false;
      }
      if (effectiveDifficulty != null &&
          exercise.difficulty != effectiveDifficulty) {
        return false;
      }
      if (effectiveEquipment != null &&
          !exercise.equipment.contains(effectiveEquipment)) {
        return false;
      }
      if (effectiveMuscleGroup != null &&
          !exercise.primaryMuscleGroups.contains(effectiveMuscleGroup) &&
          !exercise.secondaryMuscleGroups.contains(effectiveMuscleGroup)) {
        return false;
      }
      if (normalizedQuery.isEmpty) return true;

      final categoryName = categoryNamesById[exercise.categoryId] ?? '';
      return exercise.name.toLowerCase().contains(normalizedQuery) ||
          exercise.description.toLowerCase().contains(normalizedQuery) ||
          (categoryName.isNotEmpty &&
              categoryName.toLowerCase().contains(normalizedQuery)) ||
          exercise.primaryMuscles.any(
            (muscle) => muscle.toLowerCase().contains(normalizedQuery),
          ) ||
          exercise.secondaryMuscles.any(
            (muscle) => muscle.toLowerCase().contains(normalizedQuery),
          ) ||
          exercise.primaryMuscleGroups.any(
            (group) =>
                group.displayName.toLowerCase().contains(normalizedQuery),
          ) ||
          exercise.secondaryMuscleGroups.any(
            (group) =>
                group.displayName.toLowerCase().contains(normalizedQuery),
          ) ||
          exercise.equipment.any(
            (item) => exerciseEquipmentLabel(
              item,
            ).toLowerCase().contains(normalizedQuery),
          ) ||
          exerciseDifficultyLabel(
            exercise.difficulty,
          ).toLowerCase().contains(normalizedQuery) ||
          exerciseTypeLabel(
            exercise.type,
          ).toLowerCase().contains(normalizedQuery);
    }),
  );
}

/// Returns the categories represented in [exercises], preserving catalog order.
List<ExerciseCategory> availableExerciseCategories(
  List<Exercise> exercises,
  List<ExerciseCategory> categories,
) {
  final presentIds = <String>{
    for (final exercise in exercises) exercise.categoryId,
  };
  return categories
      .where((category) => presentIds.contains(category.id))
      .toList(growable: false);
}

/// Returns the available [ExerciseType] options for filtering.
List<ExerciseType> availableExerciseTypes({bool excludeCardio = false}) => [
  for (final type in ExerciseType.values)
    if (!excludeCardio || type != ExerciseType.cardio) type,
];

/// Returns equipment options present in [exercises] in canonical enum order.
List<Equipment> availableExerciseEquipment(List<Exercise> exercises) {
  final present = <Equipment>{
    for (final exercise in exercises) ...exercise.equipment,
  };
  return Equipment.values.where(present.contains).toList(growable: false);
}

/// Returns canonical [MuscleGroup] options present across primary or secondary
/// muscles of [exercises], sorted alphabetically by display label.
List<MuscleGroup> availableExerciseMuscleGroups(List<Exercise> exercises) {
  final present = <MuscleGroup>{
    for (final exercise in exercises) ...[
      ...exercise.primaryMuscleGroups,
      ...exercise.secondaryMuscleGroups,
    ],
  };
  final sorted = present.toList()
    ..sort((a, b) => a.displayName.compareTo(b.displayName));
  return List.unmodifiable(sorted);
}

String exerciseEquipmentLabel(Equipment equipment) {
  if (equipment == Equipment.none) return 'Bodyweight';
  final words = equipment.name.replaceAllMapped(
    RegExp(r'([a-z])([A-Z])'),
    (match) => '${match[1]} ${match[2]}',
  );
  return words
      .split(' ')
      .map(
        (word) => word.isEmpty
            ? word
            : '${word[0].toUpperCase()}${word.substring(1)}',
      )
      .join(' ');
}

String exerciseDifficultyLabel(ExerciseDifficulty difficulty) =>
    switch (difficulty) {
      ExerciseDifficulty.beginner => 'Beginner',
      ExerciseDifficulty.intermediate => 'Intermediate',
      ExerciseDifficulty.advanced => 'Advanced',
    };

String exerciseTypeLabel(ExerciseType type) => switch (type) {
  ExerciseType.strength => 'Strength',
  ExerciseType.bodyweight => 'Bodyweight',
  ExerciseType.cardio => 'Cardio',
};

String exerciseSourceFilterLabel(ExerciseSourceFilter source) =>
    switch (source) {
      ExerciseSourceFilter.all => 'All',
      ExerciseSourceFilter.builtIn => 'Built-in',
      ExerciseSourceFilter.custom => 'Custom',
    };
