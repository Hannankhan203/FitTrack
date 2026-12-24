import 'dart:async';

import 'package:flutter/foundation.dart';

import 'auth_repository.dart';
import 'auth_session.dart';

/// Owns the application auth identity and one SDK event subscription.
class AuthSessionController extends ChangeNotifier {
  AuthSessionController(this._repository);
  final AuthRepository? _repository;
  AuthSession _session = const AuthSession(AuthSessionStatus.initializing);
  AuthSession get session => _session;
  AuthSessionStatus get status => _session.status;
  String? get userId => _session.userId;
  int get generation => _session.generation;
  bool get signOutInProgress => _signOutInProgress;

  StreamSubscription<AuthSession>? _subscription;
  Future<void>? _startFuture;
  int _eventRevision = 0;
  bool _signOutInProgress = false;
  bool _disposed = false;

  Future<void> start() => _startFuture ??= _start();

  Future<void> _start() async {
    final repository = _repository;
    if (repository == null) {
      _apply(const AuthSession(AuthSessionStatus.unavailable));
      return;
    }
    _subscription = repository.authStateChanges.listen(
      _onSessionEvent,
      onError: (Object _, StackTrace _) =>
          _onSessionEvent(const AuthSession(AuthSessionStatus.unavailable)),
    );
    final revision = _eventRevision;
    try {
      final restored = await repository.restoreSession();
      if (revision == _eventRevision) _apply(restored);
    } catch (_) {
      if (revision == _eventRevision) {
        _apply(const AuthSession(AuthSessionStatus.unavailable));
      }
    }
  }

  void _onSessionEvent(AuthSession incoming) {
    _eventRevision++;
    _apply(incoming);
  }

  Future<AuthOperationResult> signIn(String email, String password) async {
    final repository = _repository;
    if (repository == null) {
      _apply(const AuthSession(AuthSessionStatus.unavailable));
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.connectionUnavailable),
      );
    }
    final revision = _eventRevision;
    final AuthOperationResult result;
    try {
      result = await repository.signInWithPassword(email.trim(), password);
    } on Object {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
    if (result is AuthOperationSuccess) {
      if (revision == _eventRevision) {
        _apply(
          result.session ??
              AuthSession(AuthSessionStatus.authenticated, userId: userId),
        );
      } else if (result.session == null ||
          result.session!.status != status ||
          result.session!.userId != userId) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
    }
    return result;
  }

  Future<AuthOperationResult> signOut() async {
    if (_signOutInProgress) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.connectionUnavailable),
      );
    }
    final repository = _repository;
    if (repository == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.connectionUnavailable),
      );
    }
    _signOutInProgress = true;
    if (!_disposed) notifyListeners();
    final revision = _eventRevision;
    try {
      final result = await repository.signOut();
      if (revision == _eventRevision && result is AuthOperationSuccess) {
        _apply(const AuthSession(AuthSessionStatus.unauthenticated));
      }
      return result;
    } on Object {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    } finally {
      _signOutInProgress = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<AuthOperationResult> sendPasswordRecovery(
    String email,
    String? redirectTo,
  ) async {
    final repository = _repository;
    if (repository == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.connectionUnavailable),
      );
    }
    if (redirectTo == null || redirectTo.trim().isEmpty) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.recoveryRedirectUnavailable),
      );
    }
    try {
      return await repository.sendPasswordRecovery(
        email.trim(),
        redirectTo.trim(),
      );
    } on Object {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
  }

  Future<AuthOperationResult> updatePassword(String password) async {
    if (status != AuthSessionStatus.passwordRecovery) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.recoverySessionUnavailable),
      );
    }
    final repository = _repository;
    if (repository == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.recoverySessionUnavailable),
      );
    }
    final startingUserId = userId;
    final startingGeneration = generation;
    final revision = _eventRevision;
    final AuthOperationResult result;
    try {
      result = await repository.updatePassword(password);
    } on Object {
      if (startingUserId != userId || startingGeneration != generation) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
    if (startingUserId != userId || startingGeneration != generation) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountChanged),
      );
    }
    if (result is AuthOperationSuccess && revision == _eventRevision) {
      _apply(
        result.session ??
            AuthSession(AuthSessionStatus.authenticated, userId: userId),
      );
    } else if (result
        case AuthOperationFailed(
          failure: AuthFailure(
            kind: AuthFailureKind.recoverySessionUnavailable,
          ),
        )
        when revision == _eventRevision) {
      _apply(const AuthSession(AuthSessionStatus.recoveryUnavailable));
    }
    return result;
  }

  /// Reauthenticates and changes a password without exposing credentials in
  /// controller state. The repository verifies [expectedUserId] at each step.
  Future<AuthOperationResult> changeSignedInPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final repository = _repository;
    final startingUserId = userId;
    final startingGeneration = generation;
    if (status != AuthSessionStatus.authenticated ||
        repository == null ||
        startingUserId == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
    if (currentPassword == newPassword) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.passwordUnchanged),
      );
    }
    final AuthOperationResult result;
    try {
      result = await repository.changeSignedInPassword(
        expectedUserId: startingUserId,
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
    } on Object {
      if (startingUserId != userId || startingGeneration != generation) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
    if (startingUserId != userId || startingGeneration != generation) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountChanged),
      );
    }
    return result;
  }

  Future<AuthOperationResult> cancelPasswordRecovery() async {
    if (status != AuthSessionStatus.passwordRecovery) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.recoverySessionUnavailable),
      );
    }
    return signOut();
  }

  void returnToLogin() {
    if (status == AuthSessionStatus.recoveryUnavailable) {
      _apply(const AuthSession(AuthSessionStatus.unauthenticated));
    }
  }

  Future<AuthAccountResult> getAccountProfile() async {
    if (status != AuthSessionStatus.authenticated || _repository == null) {
      return const AuthAccountFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
    try {
      return await _repository.getAccountProfile();
    } on Object {
      return const AuthAccountFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
  }

  Future<AuthOperationResult> updateDisplayName(String fullName) async {
    final repository = _repository;
    final startingUserId = userId;
    final startingGeneration = generation;
    if (status != AuthSessionStatus.authenticated || repository == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
    final AuthOperationResult result;
    try {
      result = await repository.updateDisplayName(fullName.trim());
    } on Object {
      if (status != AuthSessionStatus.authenticated ||
          startingUserId != userId ||
          startingGeneration != generation) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
    if (status != AuthSessionStatus.authenticated ||
        startingUserId != userId ||
        startingGeneration != generation) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountChanged),
      );
    }
    return result;
  }

  void _apply(AuthSession next) {
    if (_disposed) return;
    final identityChanged = _session.userId != next.userId;
    final generation = identityChanged
        ? _session.generation + 1
        : _session.generation;
    final normalized = next.withGeneration(generation);
    if (_session.status == normalized.status &&
        _session.userId == normalized.userId) {
      return;
    }
    _session = normalized;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
