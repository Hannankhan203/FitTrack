import 'dart:async';

import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/registration.dart';

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    this.initialStatus = AuthSessionStatus.unauthenticated,
    this.initialUserId,
    this.loginResult = const AuthOperationSuccess(),
    this.logoutResult = const AuthOperationSuccess(),
    this.accountProfile = const AuthAccountProfile(
      email: 'alex@example.com',
      fullName: 'Alex Morgan',
    ),
    this.recoveryResult = const AuthOperationSuccess(),
    this.passwordResult = const AuthOperationSuccess(),
    this.profileUpdateResult = const AuthOperationSuccess(),
    this.changePasswordResult = const AuthOperationSuccess(),
  });
  final AuthSessionStatus initialStatus;
  final String? initialUserId;
  String? currentUserId;
  AuthOperationResult loginResult, logoutResult;
  AuthAccountProfile accountProfile;
  final AuthOperationResult recoveryResult, passwordResult, profileUpdateResult;
  final AuthOperationResult changePasswordResult;
  final changes = StreamController<AuthSession>.broadcast();
  int loginCalls = 0, logoutCalls = 0, registrationCalls = 0;
  int recoveryCalls = 0, passwordUpdateCalls = 0, profileUpdateCalls = 0;
  int changePasswordCalls = 0;
  Completer<AuthOperationResult>? changePasswordCompleter;
  String? recoveryEmail, recoveryRedirect, updatedPassword, updatedName;
  RegistrationRequest? lastRegistration;
  @override
  Stream<AuthSession> get authStateChanges => changes.stream;
  @override
  Future<AuthSession> restoreSession() async {
    currentUserId ??=
        initialUserId ??
        (initialStatus == AuthSessionStatus.authenticated ||
                initialStatus == AuthSessionStatus.passwordRecovery
            ? 'test-user'
            : null);
    return AuthSession(initialStatus, userId: currentUserId);
  }

  void emitSession(AuthSessionStatus status, {String? userId}) {
    currentUserId = userId;
    changes.add(AuthSession(status, userId: userId));
  }

  @override
  Future<AuthOperationResult> signInWithPassword(
    String email,
    String password,
  ) async {
    loginCalls++;
    if (loginResult is AuthOperationSuccess) {
      final userId = currentUserId ?? initialUserId ?? 'test-user';
      emitSession(AuthSessionStatus.authenticated, userId: userId);
      return AuthOperationSuccess(
        session: AuthSession(AuthSessionStatus.authenticated, userId: userId),
      );
    }
    return loginResult;
  }

  @override
  Future<AuthOperationResult> signOut() async {
    logoutCalls++;
    if (logoutResult is AuthOperationSuccess) {
      emitSession(AuthSessionStatus.unauthenticated);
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
  Future<AuthOperationResult> changeSignedInPassword({
    required String expectedUserId,
    required String currentPassword,
    required String newPassword,
  }) async {
    changePasswordCalls++;
    return changePasswordCompleter?.future ?? changePasswordResult;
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
