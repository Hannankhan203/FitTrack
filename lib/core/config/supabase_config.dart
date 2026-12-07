/// Compile-time Supabase connection settings.
///
/// Values are supplied with `--dart-define-from-file`; no credential is
/// stored in the application source.
class SupabaseConfig {
  const SupabaseConfig({
    required this.url,
    required this.publishableKey,
    this.authRedirectUri = '',
  });

  factory SupabaseConfig.fromEnvironment() => const SupabaseConfig(
    url: String.fromEnvironment('SUPABASE_URL'),
    publishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    authRedirectUri: String.fromEnvironment('SUPABASE_AUTH_REDIRECT_URI'),
  );

  final String url;
  final String publishableKey;

  /// Optional application callback URI; set only after choosing a real app link.
  final String authRedirectUri;

  /// Returns safe field names explaining which values need attention.
  List<String> get validationIssues {
    final issues = <String>[];
    if (url.trim().isEmpty) {
      issues.add('SUPABASE_URL is missing.');
    } else if (_isPlaceholder(url) || !_isSupportedProjectUrl(url)) {
      issues.add(
        'SUPABASE_URL must be a real https project URL or a localhost http URL.',
      );
    }

    if (publishableKey.trim().isEmpty) {
      issues.add('SUPABASE_PUBLISHABLE_KEY is missing.');
    } else if (publishableKey != publishableKey.trim()) {
      issues.add('SUPABASE_PUBLISHABLE_KEY contains surrounding whitespace.');
    } else if (_isPlaceholder(publishableKey)) {
      issues.add(
        'SUPABASE_PUBLISHABLE_KEY still contains the example placeholder.',
      );
    } else if (!publishableKey.startsWith('sb_publishable_')) {
      issues.add(
        'SUPABASE_PUBLISHABLE_KEY must use the sb_publishable_ key format.',
      );
    }
    if (authRedirectUri.trim().isNotEmpty) {
      final redirect = Uri.tryParse(authRedirectUri.trim());
      if (redirect == null ||
          !redirect.hasScheme ||
          _isPlaceholder(authRedirectUri)) {
        issues.add(
          'SUPABASE_AUTH_REDIRECT_URI must be a configured absolute redirect URI.',
        );
      }
    }
    return List.unmodifiable(issues);
  }

  bool get isValid => validationIssues.isEmpty;

  static bool _isSupportedProjectUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return false;
    }
    if (uri.scheme == 'https') return true;
    return uri.scheme == 'http' &&
        (uri.host == 'localhost' ||
            uri.host == '127.0.0.1' ||
            uri.host == '::1');
  }

  static bool _isPlaceholder(String value) {
    final normalized = value.toLowerCase();
    return normalized.contains('replace_with') ||
        normalized.contains('your_') ||
        normalized.contains('placeholder');
  }

  @override
  String toString() => 'SupabaseConfig(<redacted>)';
}
