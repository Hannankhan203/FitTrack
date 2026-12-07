import 'dart:async';

import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/registration.dart';

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    this.initialStatus = AuthSessionStatus.unauthenticated,
    this.loginResult = const AuthOperationSuccess(),
    this.logoutResult = const AuthOperationSuccess(),
    this.accountProfile = const AuthAccountProfile(
      email: 'alex@example.com',
      fullName: 'Alex Morgan',
    ),
    this.recoveryResult = const AuthOperationSuccess(),
    this.passwordResult = const AuthOperationSuccess(),
    this.profileUpdateResult = const AuthOperationSuccess(),
  });
  final AuthSessionStatus initialStatus;
  AuthOperationResult loginResult, logoutResult;
  AuthAccountProfile accountProfile;
  final AuthOperationResult recoveryResult, passwordResult, profileUpdateResult;
  final changes = StreamController<AuthSessionStatus>.broadcast();
  int loginCalls = 0, logoutCalls = 0, registrationCalls = 0;
  int recoveryCalls = 0, passwordUpdateCalls = 0, profileUpdateCalls = 0;
  String? recoveryEmail, recoveryRedirect, updatedPassword, updatedName;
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

  @override
  Future<AuthOperationResult> sendPasswordRecovery(
    String email,
    String redirectTo,
  ) async {
    recoveryCalls++;
    recoveryEmail = email;
    recoveryRedirect = redirectTo;
    return recoveryResult;
  }

  @override
  Future<AuthOperationResult> updatePassword(String password) async {
    passwordUpdateCalls++;
    updatedPassword = password;
    return passwordResult;
  }

  @override
  Future<AuthAccountResult> getAccountProfile() async =>
      AuthAccountLoaded(accountProfile);
  @override
  Future<AuthOperationResult> updateDisplayName(String fullName) async {
    profileUpdateCalls++;
    updatedName = fullName;
    if (profileUpdateResult is AuthOperationSuccess) {
      accountProfile = AuthAccountProfile(
        email: accountProfile.email,
        fullName: fullName,
      );
    }
    return profileUpdateResult;
  }
}
