import 'dart:async';

import 'package:flutter/foundation.dart';

import 'auth_callback.dart';
import 'auth_repository.dart';
import 'auth_session.dart';

/// Owns the application auth identity and one SDK event subscription.
class AuthSessionController extends ChangeNotifier {
  AuthSessionController(
    this._repository, {
    AuthCallbackNotice? initialCallbackNotice,
    AuthCallbackFlow? initialCallbackFlow,
    Uri? initialCallbackUri,
    this._onCleanCallbackUri,
  }) : _callbackNotice = initialCallbackNotice,
       _pendingCallbackFlow = initialCallbackFlow ?? AuthCallbackFlow.unknown,
       _pendingCleanupUri = initialCallbackUri;

  final AuthRepository? _repository;
  final bool Function(Uri uri)? _onCleanCallbackUri;
  AuthSession _session = const AuthSession(AuthSessionStatus.initializing);
  AuthSession get session => _session;
  AuthSessionStatus get status => _session.status;
  String? get userId => _session.userId;
  int get generation => _session.generation;
  bool get signOutInProgress => _signOutInProgress;
  AuthCallbackNotice? get callbackNotice => _callbackNotice;

  StreamSubscription<AuthSession>? _subscription;
  Future<void>? _startFuture;
  int _eventRevision = 0;
  bool _signOutInProgress = false;
  bool _disposed = false;
  AuthCallbackNotice? _callbackNotice;
  AuthCallbackFlow _pendingCallbackFlow;
  Uri? _pendingCleanupUri;

  Future<void> start() => _startFuture ??= _start();

  Future<void> _start() async {
    final repository = _repository;
    if (repository == null) {
      _cleanPendingCallbackUri();
      _apply(const AuthSession(AuthSessionStatus.unavailable));
      return;
    }
    _subscription = repository.authStateChanges.listen(
      _onSessionEvent,
      onError: _onSessionStreamError,
    );
    final revision = _eventRevision;
    try {
      final restored = await repository.restoreSession();
      if (revision == _eventRevision) {
        _apply(restored);
      }
      _applyPreExchangeNoticeIfNeeded();
    } catch (error) {
      if (revision == _eventRevision) {
        if (!reportCallbackError(error, flow: _pendingCallbackFlow)) {
          _apply(const AuthSession(AuthSessionStatus.unavailable));
        }
      }
    } finally {
      _cleanPendingCallbackUri();
    }
  }

  void _onSessionStreamError(Object error, StackTrace _) {
    _eventRevision++;
    final handled = reportCallbackError(error, flow: _pendingCallbackFlow);
    _cleanPendingCallbackUri();
    if (!handled) {
      final preserveIdentity =
          (_session.status == AuthSessionStatus.authenticated ||
              _session.status == AuthSessionStatus.unavailable) &&
          _session.userId != null;
      _apply(
        preserveIdentity
            ? AuthSession(
                AuthSessionStatus.unavailable,
                userId: _session.userId,
              )
            : const AuthSession(AuthSessionStatus.unavailable),
      );
    }
  }

  void _onSessionEvent(AuthSession incoming) {
    _eventRevision++;
    _apply(incoming);
    _applyPreExchangeNoticeIfNeeded();
    _cleanPendingCallbackUri();
  }

  void _applyPreExchangeNoticeIfNeeded() {
    final notice = _callbackNotice;
    if (notice == null || !notice.isRecoveryFailure) return;
    if (_session.status != AuthSessionStatus.authenticated &&
        _session.status != AuthSessionStatus.passwordRecovery &&
        _session.status != AuthSessionStatus.recoveryUnavailable) {
      _apply(const AuthSession(AuthSessionStatus.recoveryUnavailable));
    }
  }

  void _cleanPendingCallbackUri() {
    final uri = _pendingCleanupUri;
    if (uri == null) return;
    _pendingCleanupUri = null;
    _onCleanCallbackUri?.call(uri);
  }

  /// Classifies [error] and records a recoverable callback notice when it
  /// matches a known callback/PKCE/OTP error. Returns `false` for unrecognized
  /// or infrastructure errors so callers can handle fatal failures.
  bool reportCallbackError(
    Object error, {
    AuthCallbackFlow flow = AuthCallbackFlow.unknown,
  }) {
    final kind = AuthCallbackClassifier.classifyCallbackError(
      error,
      flow: flow,
    );
    if (kind == null) return false;
    reportCallbackNotice(AuthCallbackNotice.fromKind(kind));
    return true;
  }

  /// Records a sanitized recoverable callback notice without entering
  /// [AuthSessionStatus.unavailable] or destroying an existing authenticated
  /// session.
  void reportCallbackNotice(AuthCallbackNotice notice) {
    if (_disposed) return;
    final previousNotice = _callbackNotice;
    _callbackNotice = notice;
    _pendingCallbackFlow = AuthCallbackFlow.unknown;

    final isAuthenticated = _session.status == AuthSessionStatus.authenticated;
    if (isAuthenticated && !notice.isSuccess) {
      if (previousNotice != notice) notifyListeners();
      return;
    }

    if (notice.isRecoveryFailure &&
        _session.status != AuthSessionStatus.passwordRecovery) {
      final changed = _session.status != AuthSessionStatus.recoveryUnavailable;
      _apply(const AuthSession(AuthSessionStatus.recoveryUnavailable));
      if (!changed && previousNotice != notice) notifyListeners();
      return;
    }

    if (!notice.isSuccess &&
        _session.status == AuthSessionStatus.initializing) {
      _apply(const AuthSession(AuthSessionStatus.unauthenticated));
      return;
    }

    if (previousNotice != notice) notifyListeners();
  }

  void clearCallbackNotice() {
    if (_disposed || _callbackNotice == null) return;
    _callbackNotice = null;
    notifyListeners();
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
      _callbackNotice = null;
      _pendingCallbackFlow = AuthCallbackFlow.unknown;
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
    var noticeChanged = false;
    if (next.status == AuthSessionStatus.authenticated &&
        _pendingCallbackFlow == AuthCallbackFlow.signup &&
        (_callbackNotice == null || _callbackNotice!.isSuccess)) {
      _callbackNotice = AuthCallbackNotice.fromKind(
        AuthCallbackKind.emailVerificationSucceeded,
      );
      _pendingCallbackFlow = AuthCallbackFlow.unknown;
      noticeChanged = true;
    } else if (next.status == AuthSessionStatus.passwordRecovery) {
      if (_callbackNotice != null && _callbackNotice!.isRecoveryFailure) {
        _callbackNotice = null;
        noticeChanged = true;
      }
      _pendingCallbackFlow = AuthCallbackFlow.unknown;
    }
    final identityChanged = _session.userId != next.userId;
    final generation = identityChanged
        ? _session.generation + 1
        : _session.generation;
    final normalized = next.withGeneration(generation);
    if (_session.status == normalized.status &&
        _session.userId == normalized.userId) {
      if (noticeChanged) notifyListeners();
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
