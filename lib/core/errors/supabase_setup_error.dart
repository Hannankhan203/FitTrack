/// Safe categories for failures while preparing the Supabase client.
enum SupabaseSetupErrorKind {
  missingUrl,
  invalidUrl,
  missingPublishableKey,
  invalidPublishableKey,
  invalidAuthRedirect,
  invalidConfiguration,
  initializationFailed,
}

/// A user-safe error that never includes a URL, key, or SDK exception text.
class SupabaseSetupError implements Exception {
  const SupabaseSetupError(this.kind, this.message);

  final SupabaseSetupErrorKind kind;
  final String message;

  @override
  String toString() => 'Supabase setup ${kind.name}: $message';
}

/// Authentication error categories for future auth repository operations.
enum AuthenticationFailureKind {
  invalidCredentials,
  emailNotConfirmed,
  rateLimited,
  network,
  unexpected,
}

/// Sanitized authentication failure representation for presentation layers.
class AuthenticationFailure implements Exception {
  const AuthenticationFailure(this.kind, this.message);

  final AuthenticationFailureKind kind;
  final String message;

  @override
  String toString() => message;
}
