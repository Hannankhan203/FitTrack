import 'package:flutter/widgets.dart';

import '../domain/auth_repository.dart';
import '../domain/auth_session_controller.dart';

/// Makes the initialized auth boundary available to descendants by injection.
class AuthRepositoryScope extends InheritedWidget {
  const AuthRepositoryScope({
    required this.repository,
    required this.sessionController,
    this.recoveryRedirectUri,
    this.signupRedirectUri,
    this.unavailableMessage,
    required super.child,
    super.key,
  });

  final AuthRepository? repository;
  final AuthSessionController sessionController;
  final String? recoveryRedirectUri;
  final String? signupRedirectUri;
  final String? unavailableMessage;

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
  static String? maybeRecoveryRedirectUriOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AuthRepositoryScope>()
      ?.recoveryRedirectUri;
  static String? maybeSignupRedirectUriOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AuthRepositoryScope>()
      ?.signupRedirectUri;
  static String? maybeUnavailableMessageOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AuthRepositoryScope>()
      ?.unavailableMessage;

  @override
  bool updateShouldNotify(AuthRepositoryScope oldWidget) =>
      !identical(repository, oldWidget.repository) ||
      !identical(sessionController, oldWidget.sessionController) ||
      recoveryRedirectUri != oldWidget.recoveryRedirectUri ||
      signupRedirectUri != oldWidget.signupRedirectUri ||
      unavailableMessage != oldWidget.unavailableMessage;
}
