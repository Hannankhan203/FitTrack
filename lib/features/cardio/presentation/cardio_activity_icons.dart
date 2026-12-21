import 'package:flutter/material.dart';

import '../domain/cardio_activity.dart';

/// Maps each persisted [CardioActivityType] to a consistent Material icon.
IconData cardioActivityTypeIcon(CardioActivityType type) => switch (type) {
  CardioActivityType.running => Icons.directions_run_outlined,
  CardioActivityType.treadmill => Icons.directions_run,
  CardioActivityType.walking => Icons.directions_walk,
  CardioActivityType.outdoorCycling => Icons.directions_bike,
  CardioActivityType.stationaryCycling => Icons.pedal_bike,
  CardioActivityType.swimming => Icons.pool,
  CardioActivityType.elliptical => Icons.fitness_center_outlined,
  CardioActivityType.rowing => Icons.rowing,
  CardioActivityType.hiking => Icons.hiking,
  CardioActivityType.stairClimbing => Icons.stairs,
  CardioActivityType.jumpRope => Icons.sports_gymnastics_outlined,
  CardioActivityType.other => Icons.favorite_outline,
};
