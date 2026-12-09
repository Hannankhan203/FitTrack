import 'package:flutter/widgets.dart';

import '../domain/hydration_repository.dart';

class HydrationRepositoryScope extends InheritedWidget {
  const HydrationRepositoryScope({
    required this.entries,
    required this.goals,
    required super.child,
    super.key,
  });

  final HydrationEntryRepository? entries;
  final HydrationGoalRepository? goals;

  static HydrationEntryRepository? entriesOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<HydrationRepositoryScope>()
      ?.entries;
  static HydrationGoalRepository? goalsOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<HydrationRepositoryScope>()
      ?.goals;

  @override
  bool updateShouldNotify(HydrationRepositoryScope oldWidget) =>
      entries != oldWidget.entries || goals != oldWidget.goals;
}
