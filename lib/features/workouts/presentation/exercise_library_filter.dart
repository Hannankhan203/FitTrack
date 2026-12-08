import '../domain/exercise.dart';

/// Applies a category and case-insensitive text query to a cached exercise set.
List<Exercise> filterExercises({
  required List<Exercise> exercises,
  required String? categoryId,
  required String query,
}) {
  final normalizedQuery = query.trim().toLowerCase();
  return List.unmodifiable(
    exercises.where((exercise) {
      if (categoryId != null && exercise.categoryId != categoryId) {
        return false;
      }
      if (normalizedQuery.isEmpty) return true;
      final searchable = <String>[
        exercise.name,
        exercise.description,
        ...exercise.primaryMuscles,
        ...exercise.secondaryMuscles,
        ...exercise.equipment.map(exerciseEquipmentLabel),
      ].join(' ').toLowerCase();
      return searchable.contains(normalizedQuery);
    }),
  );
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
