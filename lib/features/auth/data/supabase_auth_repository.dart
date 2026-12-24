import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../domain/auth_repository.dart';
import '../domain/auth_session.dart';
import '../domain/registration.dart';

typedef SupabaseSignUp = Future<AuthResponse> Function({
  required String email,
  required String password,
  Map<String, dynamic>? data,
  String? emailRedirectTo,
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
typedef SupabaseGuardedPasswordUpdate = Future<void> Function(
  String password,
  String expectedUserId,
);
typedef SupabaseSignedInPasswordUpdate = Future<void> Function({
  required String currentPassword,
  required String newPassword,
  required String expectedUserId,
});
typedef SupabaseReadUser = User? Function();
typedef SupabaseMetadataUpdate = Future<void> Function(
  Map<String, dynamic> data,
);

/// Supabase implementation of the app-owned authentication repository.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(
    SupabaseClient client, {
    bool isWeb = kIsWeb,
    bool isReleaseMode = kReleaseMode,
  }) : _signUp = _createSdkSignUp(client),
       _signIn = _createSdkSignIn(client),
       _signOut = _createSdkSignOut(client),
       _restore = _createSdkRestore(client),
       _recoveryRequest = _createSdkRecoveryRequest(client),
       _guardedPasswordUpdate = _createSdkGuardedPasswordUpdate(client),
       _signedInPasswordUpdate = _createSdkSignedInPasswordUpdate(client),
       _readUser = _createSdkReadUser(client),
       _metadataUpdate = _createSdkMetadataUpdate(client),
       _isWeb = isWeb,
       _isReleaseMode = isReleaseMode {
    _observedUserId = _readUser()?.id;
    _authChanges = client.auth.onAuthStateChange.map(_mapAuthState);
  }

  /// Injectable SDK boundary for deterministic repository tests.
  SupabaseAuthRepository.withSignUp(
    SupabaseSignUp signUp, {
    bool isWeb = kIsWeb,
    bool isReleaseMode = kReleaseMode,
  }) : _signUp = signUp,
       _signIn = _unavailableSignIn,
       _signOut = _unavailableSignOut,
       _recoveryRequest = _unavailableRecovery,
       _guardedPasswordUpdate = _unavailableGuardedPasswordUpdate,
       _signedInPasswordUpdate = _unavailableSignedInPasswordUpdate,
       _readUser = _noCurrentUser,
       _metadataUpdate = _unavailableMetadataUpdate,
       _restore = _unavailableRestore,
       _authChanges = const Stream.empty(),
       _isWeb = isWeb,
       _isReleaseMode = isReleaseMode;

  SupabaseAuthRepository.withOperations({
    required this._signUp,
    required this._signIn,
    required this._signOut,
    required Future<AuthSessionStatus> Function() restore,
    required Stream<AuthSessionStatus> authChanges,
    SupabaseRecoveryRequest? recoveryRequest,
    SupabasePasswordUpdate? passwordUpdate,
    SupabaseGuardedPasswordUpdate? guardedPasswordUpdate,
    SupabaseSignedInPasswordUpdate? signedInPasswordUpdate,
    SupabaseReadUser? readUser,
    SupabaseMetadataUpdate? metadataUpdate,
    bool isWeb = kIsWeb,
    bool isReleaseMode = kReleaseMode,
  }) : _restore = (() async => AuthSession(await restore())),
       _recoveryRequest = recoveryRequest ?? _unavailableRecovery,
       _guardedPasswordUpdate =
           guardedPasswordUpdate ??
           ((password, _) =>
               (passwordUpdate ?? _unavailablePasswordUpdate)(password)),
       _signedInPasswordUpdate =
           signedInPasswordUpdate ?? _unavailableSignedInPasswordUpdate,
       _readUser = readUser ?? _noCurrentUser,
       _metadataUpdate = metadataUpdate ?? _unavailableMetadataUpdate,
       _isWeb = isWeb,
       _isReleaseMode = isReleaseMode {
    _observedUserId = _readUser()?.id;
    _authChanges = authChanges.map(_rememberRecoveryStatus);
  }

  final SupabaseSignUp _signUp;
  final SupabasePasswordSignIn _signIn;
  final SupabaseSignOut _signOut;
  final SupabaseRecoveryRequest _recoveryRequest;
  final SupabaseGuardedPasswordUpdate _guardedPasswordUpdate;
  final SupabaseSignedInPasswordUpdate _signedInPasswordUpdate;
  final SupabaseReadUser _readUser;
  final SupabaseMetadataUpdate _metadataUpdate;
  final Future<AuthSession> Function() _restore;
  final bool _isWeb;
  final bool _isReleaseMode;
  late final Stream<AuthSession> _authChanges;
  bool _hasRecoverySession = false;
  String? _observedUserId;
  int _identityRevision = 0;

  void _observeIdentity(String? nextUserId) {
    if (_observedUserId == nextUserId) return;
    _observedUserId = nextUserId;
    _identityRevision++;
  }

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
  static Future<void> _unavailableGuardedPasswordUpdate(
    String password,
    String expectedUserId,
  ) => throw StateError('No update client was injected.');
  static Future<void> _unavailableSignedInPasswordUpdate({
    required String currentPassword,
    required String newPassword,
    required String expectedUserId,
  }) => throw StateError('No signed-in password update client was injected.');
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
    _observeIdentity(userId);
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
      _hasRecoverySession = false;
      return const AuthSession(AuthSessionStatus.unauthenticated);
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
    final userId = _readUser()?.id;
    _observeIdentity(userId);
    return AuthSession(status, userId: userId);
  }

  @override
  Future<AuthOperationResult> sendPasswordRecovery(
    String email,
    String redirectTo,
  ) async {
    if (!SupabaseConfig.isSupportedAuthRedirectUri(
      redirectTo,
      allowLoopbackHttp: !_isReleaseMode,
      allowCustomScheme: !_isWeb,
    )) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.recoveryRedirectUnavailable),
      );
    }
    try {
      await _recoveryRequest(email.trim(), redirectTo: redirectTo.trim());
      return const AuthOperationSuccess();
    } on AuthException catch (error) {
      return AuthOperationFailed(_mapOperationalError(error));
    } on Object {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
  }

  @override
  Future<AuthOperationResult> updatePassword(String password) async {
    final user = _readUser();
    if (!_hasRecoverySession || user == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.recoverySessionUnavailable),
      );
    }
    final identityRevision = _identityRevision;
    try {
      await _guardedPasswordUpdate(password, user.id);
      if (_identityRevision != identityRevision || _readUser()?.id != user.id) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
      _hasRecoverySession = false;
      return AuthOperationSuccess(
        session: AuthSession(
          AuthSessionStatus.authenticated,
          userId: _readUser()?.id,
        ),
      );
    } on AuthException catch (error) {
      if (_identityRevision != identityRevision || _readUser()?.id != user.id) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
      return AuthOperationFailed(_mapOperationalError(error));
    } on _AuthIdentityChangedException {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountChanged),
      );
    } on Object {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
  }

  @override
  Future<AuthOperationResult> changeSignedInPassword({
    required String expectedUserId,
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _readUser();
    if (user == null || user.id != expectedUserId || user.email == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountChanged),
      );
    }
    if (currentPassword.isEmpty || newPassword.isEmpty) {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
    if (currentPassword == newPassword) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.passwordUnchanged),
      );
    }
    final identityRevision = _identityRevision;
    try {
      final reauthenticated = await _signIn(
        email: user.email!,
        password: currentPassword,
      );
      if (reauthenticated.session == null) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.invalidCurrentPassword),
        );
      }
      if (identityRevision != _identityRevision ||
          reauthenticated.session!.user.id != expectedUserId ||
          _readUser()?.id != expectedUserId) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
      await _signedInPasswordUpdate(
        currentPassword: currentPassword,
        newPassword: newPassword,
        expectedUserId: expectedUserId,
      );
      if (identityRevision != _identityRevision ||
          _readUser()?.id != expectedUserId) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
      return AuthOperationSuccess(
        session: AuthSession(
          AuthSessionStatus.authenticated,
          userId: expectedUserId,
        ),
      );
    } on AuthException catch (error) {
      if (identityRevision != _identityRevision ||
          _readUser()?.id != expectedUserId) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
      return AuthOperationFailed(_mapPasswordChangeError(error));
    } on _AuthIdentityChangedException {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountChanged),
      );
    } on Object {
      return const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
    }
  }

  AuthFailure _mapPasswordChangeError(AuthException error) {
    if (error.code == 'invalid_credentials' ||
        error.code == 'invalid_grant' ||
        error.code == 'bad_password') {
      return const AuthFailure(AuthFailureKind.invalidCurrentPassword);
    }
    if (error.code == 'reauthentication_needed' ||
        error.code == 'reauthentication_not_valid' ||
        error is AuthSessionMissingException) {
      return const AuthFailure(AuthFailureKind.accountChanged);
    }
    return _mapOperationalError(error);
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
    } on Object {
      return const AuthAccountFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
  }

  @override
  Future<AuthOperationResult> updateDisplayName(String fullName) async {
    final user = _readUser();
    if (user == null) {
      return const AuthOperationFailed(
        AuthFailure(AuthFailureKind.accountUnavailable),
      );
    }
    final identityRevision = _identityRevision;
    try {
      await _metadataUpdate({'full_name': fullName.trim()});
      if (_identityRevision != identityRevision || _readUser()?.id != user.id) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
      return const AuthOperationSuccess();
    } on AuthException catch (error) {
      if (_identityRevision != identityRevision || _readUser()?.id != user.id) {
        return const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountChanged),
        );
      }
      return AuthOperationFailed(_mapAccountError(error));
    } on Object {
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
    } on Object {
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
    } on Object {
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
    if (error.code == 'email_not_confirmed') {
      return const AuthFailure(AuthFailureKind.emailNotConfirmed);
    }
    if (error.code == 'invalid_credentials' || error.code == 'user_not_found') {
      return const AuthFailure(AuthFailureKind.invalidCredentials);
    }
    return const AuthFailure(AuthFailureKind.unexpected);
  }

  static SupabaseSignUp _createSdkSignUp(SupabaseClient client) =>
      ({
        required String email,
        required String password,
        Map<String, dynamic>? data,
        String? emailRedirectTo,
      }) => client.auth.signUp(
        email: email,
        password: password,
        data: data,
        emailRedirectTo: emailRedirectTo,
      );

  static SupabasePasswordSignIn _createSdkSignIn(SupabaseClient client) =>
      ({required email, required password}) =>
          client.auth.signInWithPassword(email: email, password: password);

  static SupabaseRecoveryRequest _createSdkRecoveryRequest(
    SupabaseClient client,
  ) =>
      (String email, {required String redirectTo}) =>
          client.auth.resetPasswordForEmail(email, redirectTo: redirectTo);

  static SupabaseGuardedPasswordUpdate _createSdkGuardedPasswordUpdate(
    SupabaseClient client,
  ) => (password, expectedUserId) async {
    if (client.auth.currentUser?.id != expectedUserId) {
      throw _AuthIdentityChangedException();
    }
    await client.auth.updateUser(UserAttributes(password: password));
    if (client.auth.currentUser?.id != expectedUserId) {
      throw _AuthIdentityChangedException();
    }
  };

  static SupabaseSignedInPasswordUpdate _createSdkSignedInPasswordUpdate(
    SupabaseClient client,
  ) =>
      ({
        required currentPassword,
        required newPassword,
        required expectedUserId,
      }) async {
        if (client.auth.currentUser?.id != expectedUserId) {
          throw _AuthIdentityChangedException();
        }
        await client.auth.updateUser(
          UserAttributes(
            password: newPassword,
            currentPassword: currentPassword,
          ),
        );
        if (client.auth.currentUser?.id != expectedUserId) {
          throw _AuthIdentityChangedException();
        }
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
    final redirectTo = SupabaseConfig.validAuthRedirectUriOrNull(
      request.emailRedirectTo,
      allowLoopbackHttp: !_isReleaseMode,
      allowCustomScheme: !_isWeb,
    );
    if (redirectTo == null) {
      return const RegistrationFailed(
        RegistrationFailure(RegistrationFailureKind.signupRedirectUnavailable),
      );
    }
    try {
      final response = await _signUp(
        email: request.email.trim(),
        password: request.password,
        data: {'full_name': request.fullName.trim()},
        emailRedirectTo: redirectTo,
      );

      return RegistrationSuccess(
        response.session == null
            ? RegistrationStatus.emailConfirmationRequired
            : RegistrationStatus.accountCreatedAndSignedIn,
      );
    } on AuthException catch (error) {
      return RegistrationFailed(_mapAuthException(error));
    } on Object {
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

class _AuthIdentityChangedException implements Exception {}
