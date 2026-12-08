import 'package:flutter/widgets.dart';

import '../domain/cardio_activity_repository.dart';

/// Makes the authenticated cardio repository available without coupling future
/// screens to Supabase. The value is null when startup has no Supabase client.
class CardioRepositoryScope extends InheritedWidget {
  const CardioRepositoryScope({
    required this.repository,
    required super.child,
    super.key,
  });

  final CardioActivityRepository? repository;

  static CardioActivityRepository? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<CardioRepositoryScope>()
      ?.repository;

  @override
  bool updateShouldNotify(CardioRepositoryScope oldWidget) =>
      repository != oldWidget.repository;
}
