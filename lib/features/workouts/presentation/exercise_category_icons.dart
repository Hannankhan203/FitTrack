import 'package:flutter/material.dart';

import '../domain/exercise_category.dart';

/// Resolves stable category icon names to Material icons used by FitTrack UI.
IconData exerciseCategoryIcon(ExerciseCategory category) =>
    switch (category.iconName) {
      'fitness_center' => Icons.fitness_center_outlined,
      'accessibility_new' => Icons.accessibility_new,
      'sports_gymnastics' => Icons.sports_gymnastics,
      'sports_martial_arts' => Icons.sports_martial_arts,
      'sports_handball' => Icons.sports_handball,
      'front_hand' => Icons.front_hand_outlined,
      'directions_walk' => Icons.directions_walk,
      'accessibility' => Icons.accessibility,
      'directions_run' => Icons.directions_run,
      'self_improvement' => Icons.self_improvement,
      'directions_bike' => Icons.directions_bike,
      'electric_bolt' => Icons.electric_bolt,
      _ => Icons.fitness_center_outlined,
    };
