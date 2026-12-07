import 'package:supabase_flutter/supabase_flutter.dart';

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

/// Supabase implementation of the app-owned authentication repository.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(SupabaseClient client)
    : _signUp = _createSdkSignUp(client),
      _signIn = _createSdkSignIn(client),
      _signOut = _createSdkSignOut(client),
      _restore = _createSdkRestore(client),
      _authChanges = client.auth.onAuthStateChange.map(
        (state) => state.session == null
            ? AuthSessionStatus.unauthenticated
            : AuthSessionStatus.authenticated,
      );

  /// Injectable SDK boundary for deterministic repository tests.
  SupabaseAuthRepository.withSignUp(SupabaseSignUp signUp)
    : _signUp = signUp,
      _signIn = _unavailableSignIn,
      _signOut = _unavailableSignOut,
      _restore = _unavailableRestore,
      _authChanges = const Stream.empty();

  SupabaseAuthRepository.withOperations({
    required this._signUp,
    required this._signIn,
    required this._signOut,
    required this._restore,
    required this._authChanges,
  });

  final SupabaseSignUp _signUp;
  final SupabasePasswordSignIn _signIn;
  final SupabaseSignOut _signOut;
  final Future<AuthSessionStatus> Function() _restore;
  final Stream<AuthSessionStatus> _authChanges;

  static Future<AuthResponse> _unavailableSignIn({
    required String email,
    required String password,
  }) => throw StateError('No sign-in client was injected.');
  static Future<void> _unavailableSignOut() =>
      throw StateError('No sign-out client was injected.');
  static Future<AuthSessionStatus> _unavailableRestore() async =>
      AuthSessionStatus.unavailable;
  @override
  Future<AuthSessionStatus> restoreSession() => _restore();
  @override
  Stream<AuthSessionStatus> get authStateChanges => _authChanges;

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
      return const AuthOperationSuccess();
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
      return const AuthOperationSuccess();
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

  static SupabaseSignOut _createSdkSignOut(SupabaseClient client) => () async {
    await client.auth.signOut();
  };

  static Future<AuthSessionStatus> Function() _createSdkRestore(
    SupabaseClient client,
  ) =>
      () async => client.auth.currentSession != null
      ? AuthSessionStatus.authenticated
      : AuthSessionStatus.unauthenticated;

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
