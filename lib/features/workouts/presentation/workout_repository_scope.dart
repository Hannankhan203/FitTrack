import 'package:flutter/widgets.dart';

import '../domain/workout_repositories.dart';

class WorkoutRepositoryScope extends InheritedWidget {
  const WorkoutRepositoryScope({
    required this.repositories,
    required super.child,
    super.key,
  });
  final WorkoutRepositories? repositories;

  static WorkoutRepositories? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<WorkoutRepositoryScope>()
      ?.repositories;

  static WorkoutRepositories of(BuildContext context) {
    final value = maybeOf(context);
    assert(value != null, 'Workout repositories have not been configured.');
    return value!;
  }

  @override
  bool updateShouldNotify(WorkoutRepositoryScope oldWidget) =>
      repositories != oldWidget.repositories;
}
