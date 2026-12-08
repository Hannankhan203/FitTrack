import 'package:flutter/widgets.dart';

import '../domain/exercise_repository.dart';

class ExerciseRepositoryScope extends InheritedWidget {
  const ExerciseRepositoryScope({
    required this.repository,
    required super.child,
    super.key,
  });

  final ExerciseRepository repository;

  static ExerciseRepository of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<ExerciseRepositoryScope>();
    assert(scope != null, 'ExerciseRepositoryScope is missing.');
    return scope!.repository;
  }

  @override
  bool updateShouldNotify(ExerciseRepositoryScope oldWidget) =>
      repository != oldWidget.repository;
}
