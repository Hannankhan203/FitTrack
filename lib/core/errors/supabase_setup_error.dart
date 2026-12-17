/// Safe categories for failures while preparing the Supabase client.
enum SupabaseSetupErrorKind {
  configurationAssetUnavailable,
  malformedConfigurationJson,
  invalidConfigurationSchema,
  missingUrl,
  invalidUrl,
  missingPublishableKey,
  invalidPublishableKey,
  missingSiteUrl,
  invalidSiteUrl,
  invalidAuthRedirect,
  browserStorageInitializationFailed,
  secureStorageInitializationFailed,
  invalidConfiguration,
  initializationFailed,
}

/// A user-safe error that never includes a URL, key, or SDK exception text.
class SupabaseSetupError implements Exception {
  const SupabaseSetupError(this.kind, this.message, {this.diagnosticCode});

  final SupabaseSetupErrorKind kind;
  final String message;

  /// A runtime type/category only. Never set this to exception text or values.
  final String? diagnosticCode;

  @override
  String toString() =>
      'Supabase setup ${kind.name}'
      '${diagnosticCode == null ? '' : ' [${_safeDiagnosticCode(diagnosticCode!)}]'}: '
      '$message';
}

String _safeDiagnosticCode(String value) =>
    RegExp(r'^[A-Za-z][A-Za-z0-9_]*$').hasMatch(value) ? value : 'unclassified';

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
