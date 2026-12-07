import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/auth_repository.dart';
import '../domain/registration.dart';

typedef SupabaseSignUp = Future<AuthResponse> Function({
  required String email,
  required String password,
  Map<String, dynamic>? data,
});

/// Supabase implementation of the app-owned authentication repository.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(SupabaseClient client)
    : _signUp = _createSdkSignUp(client);

  /// Injectable SDK boundary for deterministic repository tests.
  SupabaseAuthRepository.withSignUp(SupabaseSignUp signUp) : _signUp = signUp;

  final SupabaseSignUp _signUp;

  static SupabaseSignUp _createSdkSignUp(SupabaseClient client) =>
      ({
        required String email,
        required String password,
        Map<String, dynamic>? data,
      }) => client.auth.signUp(email: email, password: password, data: data);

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
