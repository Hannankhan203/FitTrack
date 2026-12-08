import 'package:flutter/widgets.dart';

import '../domain/daily_steps_repository.dart';

/// Optional repository scope: null when Supabase initialization is unavailable.
class DailyStepsRepositoryScope extends InheritedWidget {
  const DailyStepsRepositoryScope({
    required this.repository,
    required super.child,
    super.key,
  });

  final DailyStepsRepository? repository;

  static DailyStepsRepository? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DailyStepsRepositoryScope>()
      ?.repository;

  @override
  bool updateShouldNotify(DailyStepsRepositoryScope oldWidget) =>
      repository != oldWidget.repository;
}
