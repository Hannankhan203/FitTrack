import 'dart:async';

import 'package:flutter/foundation.dart';

import 'auth_repository.dart';
import 'auth_session.dart';

/// Owns one auth-state subscription for the lifetime of the application.
class AuthSessionController extends ChangeNotifier {
  AuthSessionController(this._repository);
  final AuthRepository? _repository;
  AuthSessionStatus _status = AuthSessionStatus.initializing;
  AuthSessionStatus get status => _status;
  StreamSubscription<AuthSessionStatus>? _subscription;
  Future<void>? _startFuture;
  int _revision = 0;
  bool _disposed = false;

  Future<void> start() => _startFuture ??= _start();

  Future<void> _start() async {
    final repository = _repository;
    if (repository == null) {
      _setStatus(AuthSessionStatus.unavailable);
      return;
    }
    _subscription = repository.authStateChanges.listen(
      (status) => _setStatus(status),
      onError: (Object _, StackTrace _) =>
          _setStatus(AuthSessionStatus.unavailable),
    );
    final revision = _revision;
    try {
      final restored = await repository.restoreSession();
      if (revision == _revision) _setStatus(restored);
    } catch (_) {
      if (revision == _revision) _setStatus(AuthSessionStatus.unavailable);
    }
  }

  Future<AuthOperationResult> signIn(String email, String password) async {
    final repository = _repository;
    if (repository == null) {
      _setStatus(AuthSessionStatus.unavailable);
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.connectionUnavailable),
      );
    }
    final result = await repository.signInWithPassword(email.trim(), password);
    if (result is AuthOperationSuccess) {
      _setStatus(AuthSessionStatus.authenticated);
    }
    return result;
  }

  Future<AuthOperationResult> signOut() async {
    final repository = _repository;
    if (repository == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.connectionUnavailable),
      );
    }
    final result = await repository.signOut();
    if (result is AuthOperationSuccess) {
      _setStatus(AuthSessionStatus.unauthenticated);
    }
    return result;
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
    return repository.sendPasswordRecovery(email.trim(), redirectTo.trim());
  }

  Future<AuthOperationResult> updatePassword(String password) async {
    if (_status != AuthSessionStatus.passwordRecovery) {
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
    final result = await repository.updatePassword(password);
    if (result is AuthOperationSuccess) {
      _setStatus(AuthSessionStatus.authenticated);
    } else if (result case AuthOperationFailed(
      failure: AuthFailure(kind: AuthFailureKind.recoverySessionUnavailable),
    )) {
      _setStatus(AuthSessionStatus.recoveryUnavailable);
    }
    return result;
  }

  void returnToLogin() {
    if (_status == AuthSessionStatus.recoveryUnavailable) {
      _setStatus(AuthSessionStatus.unauthenticated);
    }
  }

  Future<AuthAccountResult> getAccountProfile() async {
    if (_status != AuthSessionStatus.authenticated || _repository == null) {
      return const AuthAccountFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
    return _repository.getAccountProfile();
  }

  Future<AuthOperationResult> updateDisplayName(String fullName) async {
    if (_status != AuthSessionStatus.authenticated || _repository == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
    return _repository.updateDisplayName(fullName.trim());
  }

  void _setStatus(AuthSessionStatus status) {
    _revision++;
    if (_status == status || _disposed) return;
    _status = status;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
