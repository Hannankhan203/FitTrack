import 'package:flutter/widgets.dart';

import '../domain/profile_data_repositories.dart';

/// Exposes repositories backed by the same initialized client as auth.
class ProfileRepositoryScope extends InheritedWidget {
  const ProfileRepositoryScope({
    required this.repositories,
    required super.child,
    super.key,
  });

  final ProfileDataRepositories? repositories;

  static ProfileDataRepositories? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ProfileRepositoryScope>()
      ?.repositories;

  @override
  bool updateShouldNotify(ProfileRepositoryScope oldWidget) =>
      !identical(repositories, oldWidget.repositories);
}
