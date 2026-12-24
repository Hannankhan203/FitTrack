/// Normalized values submitted by the registration form.
class RegistrationRequest {
  const RegistrationRequest({
    required this.fullName,
    required this.email,
    required this.password,
    this.emailRedirectTo,
  });

  final String fullName;
  final String email;
  final String password;
  final String? emailRedirectTo;

  @override
  String toString() => 'RegistrationRequest(<redacted>)';
}

/// Registration outcomes relevant to presentation without exposing SDK types.
enum RegistrationStatus { emailConfirmationRequired, accountCreatedAndSignedIn }

sealed class RegistrationResult {
  const RegistrationResult();
}

class RegistrationSuccess extends RegistrationResult {
  const RegistrationSuccess(this.status);

  final RegistrationStatus status;
}

class RegistrationFailed extends RegistrationResult {
  const RegistrationFailed(this.failure);

  final RegistrationFailure failure;
}

enum RegistrationFailureKind {
  connectionUnavailable,
  rateLimited,
  weakPassword,
  registrationRejected,
  signupRedirectUnavailable,
  unexpected,
}

/// Sanitized registration error safe to display in the form.
class RegistrationFailure {
  const RegistrationFailure(this.kind);

  final RegistrationFailureKind kind;

  String get userMessage => switch (kind) {
    RegistrationFailureKind.connectionUnavailable => 'We could not reach the registration service. Check your connection and try again.',
    RegistrationFailureKind.rateLimited =>
      'Too many attempts were made. Please wait a little and try again.',
    RegistrationFailureKind.weakPassword =>
      'Choose a stronger password and try again.',
    RegistrationFailureKind.registrationRejected => 'We could not create an account with those details. Review them or try again later.',
    RegistrationFailureKind.signupRedirectUnavailable => 'Account verification is not configured yet. Please contact support or try again later.',
    RegistrationFailureKind.unexpected =>
      'Something went wrong while creating your account. Please try again.',
  };
}
