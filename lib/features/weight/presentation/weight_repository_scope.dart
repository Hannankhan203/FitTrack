import 'package:flutter/widgets.dart';

import '../domain/weight_repository.dart';

/// Exposes owner-scoped weight contracts without coupling widgets to Supabase.
class WeightRepositoryScope extends InheritedWidget {
  const WeightRepositoryScope({
    required this.repositories,
    required super.child,
    super.key,
  });

  final WeightRepositories? repositories;

  static WeightRepositories? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<WeightRepositoryScope>()
      ?.repositories;

  @override
  bool updateShouldNotify(WeightRepositoryScope oldWidget) =>
      !identical(repositories, oldWidget.repositories);
}
