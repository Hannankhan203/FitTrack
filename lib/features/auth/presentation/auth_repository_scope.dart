import 'package:flutter/widgets.dart';

import '../domain/auth_repository.dart';
import '../domain/auth_session_controller.dart';

/// Makes the initialized auth boundary available to descendants by injection.
class AuthRepositoryScope extends InheritedWidget {
  const AuthRepositoryScope({
    required this.repository,
    required this.sessionController,
    this.recoveryRedirectUri,
    required super.child,
    super.key,
  });

  final AuthRepository? repository;
  final AuthSessionController sessionController;
  final String? recoveryRedirectUri;

  static AuthRepository? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AuthRepositoryScope>()
      ?.repository;
  static AuthSessionController controllerOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AuthRepositoryScope>()!
      .sessionController;
  static AuthSessionController? maybeControllerOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AuthRepositoryScope>()
          ?.sessionController;

  @override
  bool updateShouldNotify(AuthRepositoryScope oldWidget) =>
      !identical(repository, oldWidget.repository) ||
      !identical(sessionController, oldWidget.sessionController) ||
      recoveryRedirectUri != oldWidget.recoveryRedirectUri;
}
