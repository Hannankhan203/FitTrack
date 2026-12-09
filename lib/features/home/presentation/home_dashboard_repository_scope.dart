import 'package:flutter/widgets.dart';

import '../domain/home_dashboard_repository.dart';

/// Exposes the shared Home aggregation service without coupling Home widgets
/// to Supabase or replacing the existing feature-specific repository scopes.
class HomeDashboardRepositoryScope extends InheritedWidget {
  const HomeDashboardRepositoryScope({
    required this.repository,
    required super.child,
    super.key,
  });

  final HomeDashboardRepository? repository;

  static HomeDashboardRepository? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<HomeDashboardRepositoryScope>()
      ?.repository;

  @override
  bool updateShouldNotify(HomeDashboardRepositoryScope oldWidget) =>
      repository != oldWidget.repository;
}
