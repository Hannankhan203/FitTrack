import 'dart:async';

import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/registration.dart';

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    this.initialStatus = AuthSessionStatus.unauthenticated,
    this.loginResult = const AuthOperationSuccess(),
    this.logoutResult = const AuthOperationSuccess(),
  });
  final AuthSessionStatus initialStatus;
  AuthOperationResult loginResult, logoutResult;
  final changes = StreamController<AuthSessionStatus>.broadcast();
  int loginCalls = 0, logoutCalls = 0, registrationCalls = 0;
  RegistrationRequest? lastRegistration;
  @override
  Stream<AuthSessionStatus> get authStateChanges => changes.stream;
  @override
  Future<AuthSessionStatus> restoreSession() async => initialStatus;
  @override
  Future<AuthOperationResult> signInWithPassword(
    String email,
    String password,
  ) async {
    loginCalls++;
    if (loginResult is AuthOperationSuccess) {
      changes.add(AuthSessionStatus.authenticated);
    }
    return loginResult;
  }

  @override
  Future<AuthOperationResult> signOut() async {
    logoutCalls++;
    if (logoutResult is AuthOperationSuccess) {
      changes.add(AuthSessionStatus.unauthenticated);
    }
    return logoutResult;
  }

  @override
  Future<RegistrationResult> register(RegistrationRequest request) async {
    registrationCalls++;
    lastRegistration = request;
    return const RegistrationSuccess(
      RegistrationStatus.emailConfirmationRequired,
    );
  }
}
