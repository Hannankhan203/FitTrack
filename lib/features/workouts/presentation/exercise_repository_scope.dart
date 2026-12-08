import 'package:flutter/widgets.dart';

import '../domain/exercise_repository.dart';

class ExerciseRepositoryScope extends InheritedWidget {
  const ExerciseRepositoryScope({
    required this.repository,
    required super.child,
    super.key,
  });

  final ExerciseRepository repository;

  static ExerciseRepository? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ExerciseRepositoryScope>()
      ?.repository;

  static ExerciseRepository of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'ExerciseRepositoryScope is missing.');
    return scope!;
  }

  @override
  bool updateShouldNotify(ExerciseRepositoryScope oldWidget) =>
      repository != oldWidget.repository;
}
