import 'package:flutter/widgets.dart';

import '../domain/auth_repository.dart';

/// Makes the initialized auth boundary available to descendants by injection.
class AuthRepositoryScope extends InheritedWidget {
  const AuthRepositoryScope({
    required this.repository,
    required super.child,
    super.key,
  });

  final AuthRepository? repository;

  static AuthRepository? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AuthRepositoryScope>()
      ?.repository;

  @override
  bool updateShouldNotify(AuthRepositoryScope oldWidget) =>
      !identical(repository, oldWidget.repository);
}
