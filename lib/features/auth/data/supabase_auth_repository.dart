import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../domain/auth_repository.dart';
import '../domain/auth_session.dart';
import '../domain/registration.dart';

typedef SupabaseSignUp = Future<AuthResponse> Function({
  required String email,
  required String password,
  Map<String, dynamic>? data,
});
typedef SupabasePasswordSignIn = Future<AuthResponse> Function({
  required String email,
  required String password,
});
typedef SupabaseSignOut = Future<void> Function();
typedef SupabaseRecoveryRequest = Future<void> Function(
  String email, {
  required String redirectTo,
});
typedef SupabasePasswordUpdate = Future<void> Function(String password);
typedef SupabaseReadUser = User? Function();
typedef SupabaseMetadataUpdate = Future<void> Function(
  Map<String, dynamic> data,
);

/// Supabase implementation of the app-owned authentication repository.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(SupabaseClient client)
    : _signUp = _createSdkSignUp(client),
      _signIn = _createSdkSignIn(client),
      _signOut = _createSdkSignOut(client),
      _restore = _createSdkRestore(client),
      _recoveryRequest = _createSdkRecoveryRequest(client),
      _passwordUpdate = _createSdkPasswordUpdate(client),
      _readUser = _createSdkReadUser(client),
      _metadataUpdate = _createSdkMetadataUpdate(client) {
    _authChanges = client.auth.onAuthStateChange.map(_mapAuthState);
  }

  /// Injectable SDK boundary for deterministic repository tests.
  SupabaseAuthRepository.withSignUp(SupabaseSignUp signUp)
    : _signUp = signUp,
      _signIn = _unavailableSignIn,
      _signOut = _unavailableSignOut,
      _recoveryRequest = _unavailableRecovery,
      _passwordUpdate = _unavailablePasswordUpdate,
      _readUser = _noCurrentUser,
      _metadataUpdate = _unavailableMetadataUpdate,
      _restore = _unavailableRestore,
      _authChanges = const Stream.empty();

  SupabaseAuthRepository.withOperations({
    required this._signUp,
    required this._signIn,
    required this._signOut,
    required Future<AuthSessionStatus> Function() restore,
    required Stream<AuthSessionStatus> authChanges,
    SupabaseRecoveryRequest? recoveryRequest,
    SupabasePasswordUpdate? passwordUpdate,
    SupabaseReadUser? readUser,
    SupabaseMetadataUpdate? metadataUpdate,
  }) : _restore = (() async => AuthSession(await restore())),
       _recoveryRequest = recoveryRequest ?? _unavailableRecovery,
       _passwordUpdate = passwordUpdate ?? _unavailablePasswordUpdate,
       _readUser = readUser ?? _noCurrentUser,
       _metadataUpdate = metadataUpdate ?? _unavailableMetadataUpdate {
    _authChanges = authChanges.map(_rememberRecoveryStatus);
  }

  final SupabaseSignUp _signUp;
  final SupabasePasswordSignIn _signIn;
  final SupabaseSignOut _signOut;
  final SupabaseRecoveryRequest _recoveryRequest;
  final SupabasePasswordUpdate _passwordUpdate;
  final SupabaseReadUser _readUser;
  final SupabaseMetadataUpdate _metadataUpdate;
  final Future<AuthSession> Function() _restore;
  late final Stream<AuthSession> _authChanges;
  bool _hasRecoverySession = false;

  static Future<AuthResponse> _unavailableSignIn({
    required String email,
    required String password,
  }) => throw StateError('No sign-in client was injected.');
  static Future<void> _unavailableSignOut() =>
      throw StateError('No sign-out client was injected.');
  static Future<void> _unavailableRecovery(
    String email, {
    required String redirectTo,
  }) => throw StateError('No recovery client was injected.');
  static Future<void> _unavailablePasswordUpdate(String password) =>
      throw StateError('No update client was injected.');
  static User? _noCurrentUser() => null;
  static Future<void> _unavailableMetadataUpdate(Map<String, dynamic> data) =>
      throw StateError('No profile client was injected.');
  static Future<AuthSession> _unavailableRestore() async =>
      const AuthSession(AuthSessionStatus.unavailable);
  @override
  Future<AuthSession> restoreSession() => _restore();
  @override
  Stream<AuthSession> get authStateChanges => _authChanges;

  AuthSession _mapAuthState(AuthState state) {
    final userId = state.session?.user.id;
    if (state.event == AuthChangeEvent.passwordRecovery) {
      _hasRecoverySession = state.session != null;
      return AuthSession(
        _hasRecoverySession
            ? AuthSessionStatus.passwordRecovery
            : AuthSessionStatus.recoveryUnavailable,
        userId: userId,
      );
    }
    if (state.event == AuthChangeEvent.signedOut) {
      final wasRecoverySession = _hasRecoverySession;
      _hasRecoverySession = false;
      if (wasRecoverySession) {
        return const AuthSession(AuthSessionStatus.recoveryUnavailable);
      }
    }
    if (state.event == AuthChangeEvent.signedIn ||
        state.event == AuthChangeEvent.initialSession) {
      _hasRecoverySession = false;
    }
    if (state.session == null) {
      return const AuthSession(AuthSessionStatus.unauthenticated);
    }
    return AuthSession(
      _hasRecoverySession
          ? AuthSessionStatus.passwordRecovery
          : AuthSessionStatus.authenticated,
      userId: userId,
    );
  }

  AuthSession _rememberRecoveryStatus(AuthSessionStatus status) {
    _hasRecoverySession = status == AuthSessionStatus.passwordRecovery;
    return AuthSession(status, userId: _readUser()?.id);
  }

  @override
  Future<AuthOperationResult> sendPasswordRecovery(
    String email,
    String redirectTo,
  ) async {
    if (!SupabaseConfig.isSupportedAuthRedirectUri(redirectTo)) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.recoveryRedirectUnavailable),
      );
    }
    try {
      await _recoveryRequest(email.trim(), redirectTo: redirectTo.trim());
      return const AuthOperationSuccess();
    } on AuthException catch (error) {
      return AuthOperationFailed(_mapOperationalError(error));
    } on Exception {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
  }

  @override
  Future<AuthOperationResult> updatePassword(String password) async {
    if (!_hasRecoverySession || _readUser() == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.recoverySessionUnavailable),
      );
    }
    try {
      await _passwordUpdate(password);
      _hasRecoverySession = false;
      return AuthOperationSuccess(
        session: AuthSession(
          AuthSessionStatus.authenticated,
          userId: _readUser()?.id,
        ),
      );
    } on AuthException catch (error) {
      return AuthOperationFailed(_mapOperationalError(error));
    } on Exception {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
  }

  @override
  Future<AuthAccountResult> getAccountProfile() async {
    try {
      final user = _readUser();
      if (user == null) {
        return const AuthAccountFailed(
          AuthFailure(AuthFailureKind.accountUnavailable),
        );
      }
      final rawName = user.userMetadata?['full_name'];
      final fullName = rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : null;
      return AuthAccountLoaded(
        AuthAccountProfile(email: user.email, fullName: fullName),
      );
    } on AuthException catch (error) {
      return AuthAccountFailed(_mapAccountError(error));
    } on Exception {
      return const AuthAccountFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
  }

  @override
  Future<AuthOperationResult> updateDisplayName(String fullName) async {
    if (_readUser() == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
    try {
      await _metadataUpdate({'full_name': fullName.trim()});
      return const AuthOperationSuccess();
    } on AuthException catch (error) {
      return AuthOperationFailed(_mapAccountError(error));
    } on Exception {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
  }

  AuthFailure _mapOperationalError(AuthException error) {
    if (error is AuthRetryableFetchException ||
        error.code == 'request_timeout') {
      return const AuthFailure(AuthFailureKind.connectionUnavailable);
    }
    if (error is AuthWeakPasswordException || error.code == 'weak_password') {
      return const AuthFailure(AuthFailureKind.weakPassword);
    }
    if (error.code == 'over_email_send_rate_limit' ||
        error.code == 'over_request_rate_limit') {
      return const AuthFailure(AuthFailureKind.rateLimited);
    }
    if (error is AuthSessionMissingException) {
      return const AuthFailure(AuthFailureKind.recoverySessionUnavailable);
    }
    return const AuthFailure(AuthFailureKind.unexpected);
  }

  AuthFailure _mapAccountError(AuthException error) {
    final failure = _mapOperationalError(error);
    return failure.kind == AuthFailureKind.recoverySessionUnavailable
        ? const AuthFailure(AuthFailureKind.accountUnavailable)
        : failure;
  }

  @override
  Future<AuthOperationResult> signInWithPassword(
    String email,
    String password,
  ) async {
    try {
      final response = await _signIn(email: email.trim(), password: password);
      if (response.session == null) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.unexpected),
        );
      }
      return AuthOperationSuccess(
        session: AuthSession(
          AuthSessionStatus.authenticated,
          userId: response.session!.user.id,
        ),
      );
    } on AuthException catch (error) {
      return AuthOperationFailed(_mapLoginError(error));
    } on Exception {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
  }

  @override
  Future<AuthOperationResult> signOut() async {
    try {
      await _signOut();
      return const AuthOperationSuccess(
        session: AuthSession(AuthSessionStatus.unauthenticated),
      );
    } on AuthException catch (error) {
      return AuthOperationFailed(_mapLoginError(error));
    } on Exception {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
  }

  AuthFailure _mapLoginError(AuthException error) {
    if (error is AuthRetryableFetchException ||
        error.code == 'request_timeout') {
      return const AuthFailure(AuthFailureKind.connectionUnavailable);
    }
    if (error.code == 'over_request_rate_limit' ||
        error.code == 'over_email_send_rate_limit') {
      return const AuthFailure(AuthFailureKind.rateLimited);
    }
    if (error.code == 'invalid_credentials' ||
        error.code == 'user_not_found' ||
        error.code == 'email_not_confirmed') {
      return const AuthFailure(AuthFailureKind.invalidCredentials);
    }
    return const AuthFailure(AuthFailureKind.unexpected);
  }

  static SupabaseSignUp _createSdkSignUp(SupabaseClient client) =>
      ({
        required String email,
        required String password,
        Map<String, dynamic>? data,
      }) => client.auth.signUp(email: email, password: password, data: data);

  static SupabasePasswordSignIn _createSdkSignIn(SupabaseClient client) =>
      ({required email, required password}) =>
          client.auth.signInWithPassword(email: email, password: password);

  static SupabaseRecoveryRequest _createSdkRecoveryRequest(
    SupabaseClient client,
  ) =>
      (String email, {required String redirectTo}) =>
          client.auth.resetPasswordForEmail(email, redirectTo: redirectTo);

  static SupabasePasswordUpdate _createSdkPasswordUpdate(
    SupabaseClient client,
  ) => (password) async {
    await client.auth.updateUser(UserAttributes(password: password));
  };

  static SupabaseReadUser _createSdkReadUser(SupabaseClient client) =>
      () => client.auth.currentUser;

  static SupabaseMetadataUpdate _createSdkMetadataUpdate(
    SupabaseClient client,
  ) => (data) async {
    await client.auth.updateUser(UserAttributes(data: data));
  };

  static SupabaseSignOut _createSdkSignOut(SupabaseClient client) => () async {
    await client.auth.signOut();
  };

  static Future<AuthSession> Function() _createSdkRestore(
    SupabaseClient client,
  ) => () async {
    final session = client.auth.currentSession;
    return session == null
        ? const AuthSession(AuthSessionStatus.unauthenticated)
        : AuthSession(AuthSessionStatus.authenticated, userId: session.user.id);
  };

  @override
  Future<RegistrationResult> register(RegistrationRequest request) async {
    try {
      final response = await _signUp(
        email: request.email.trim(),
        password: request.password,
        data: {'full_name': request.fullName.trim()},
      );

      return RegistrationSuccess(
        response.session == null
            ? RegistrationStatus.emailConfirmationRequired
            : RegistrationStatus.accountCreatedAndSignedIn,
      );
    } on AuthException catch (error) {
      return RegistrationFailed(_mapAuthException(error));
    } on Exception {
      return const RegistrationFailed(
        RegistrationFailure(RegistrationFailureKind.unexpected),
      );
    }
  }

  RegistrationFailure _mapAuthException(AuthException error) {
    if (error is AuthRetryableFetchException ||
        error.code == 'request_timeout') {
      return const RegistrationFailure(
        RegistrationFailureKind.connectionUnavailable,
      );
    }
    if (error is AuthWeakPasswordException || error.code == 'weak_password') {
      return const RegistrationFailure(RegistrationFailureKind.weakPassword);
    }
    if (error.code == 'over_email_send_rate_limit' ||
        error.code == 'over_request_rate_limit') {
      return const RegistrationFailure(RegistrationFailureKind.rateLimited);
    }
    if (error.code == 'email_exists' ||
        error.code == 'user_already_exists' ||
        error.code == 'signup_disabled') {
      // Keep the response generic; never reveal whether an address is registered.
      return const RegistrationFailure(
        RegistrationFailureKind.registrationRejected,
      );
    }
    return const RegistrationFailure(RegistrationFailureKind.unexpected);
  }
}
