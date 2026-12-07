/// App-owned authentication state, independent of Supabase SDK types.
enum AuthSessionStatus {
  initializing,
  authenticated,
  unauthenticated,
  unavailable,
}

enum AuthFailureKind {
  invalidCredentials,
  connectionUnavailable,
  rateLimited,
  unexpected,
}

class AuthFailure {
  const AuthFailure(this.kind);
  final AuthFailureKind kind;
  String get userMessage => switch (kind) {
    AuthFailureKind.invalidCredentials =>
      'Email or password is incorrect. Check your details and try again.',
    AuthFailureKind.connectionUnavailable => 'We could not reach the authentication service. Check your connection and try again.',
    AuthFailureKind.rateLimited =>
      'Too many attempts were made. Please wait a little and try again.',
    AuthFailureKind.unexpected => 'Something went wrong. Please try again.',
  };
}

sealed class AuthOperationResult {
  const AuthOperationResult();
}

class AuthOperationSuccess extends AuthOperationResult {
  const AuthOperationSuccess();
}

class AuthOperationFailed extends AuthOperationResult {
  const AuthOperationFailed(this.failure);
  final AuthFailure failure;
}
