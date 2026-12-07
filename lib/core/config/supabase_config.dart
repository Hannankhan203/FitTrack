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
    } else if (!_isPublishableKey(publishableKey)) {
      issues.add(
        'SUPABASE_PUBLISHABLE_KEY must use the valid sb_publishable_ key format.',
      );
    }
    if (authRedirectUri.trim().isNotEmpty) {
      if (!isSupportedAuthRedirectUri(authRedirectUri) ||
          _isPlaceholder(authRedirectUri)) {
        issues.add(
          'SUPABASE_AUTH_REDIRECT_URI must be a configured absolute redirect URI.',
        );
      }
    }
    return List.unmodifiable(issues);
  }

  bool get isValid => validationIssues.isEmpty;

  /// Accepts secure web URLs, localhost development URLs, or app-link URIs
  /// with an authority. It rejects opaque/system schemes and embedded userinfo.
  static bool isSupportedAuthRedirectUri(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || !uri.hasScheme || uri.userInfo.isNotEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https') return uri.host.isNotEmpty;
    if (scheme == 'http') {
      return uri.host == 'localhost' ||
          uri.host == '127.0.0.1' ||
          uri.host == '::1';
    }
    const reservedSchemes = {
      'javascript',
      'data',
      'file',
      'ftp',
      'mailto',
      'tel',
    };
    return uri.host.isNotEmpty && !reservedSchemes.contains(scheme);
  }

  static bool _isPublishableKey(String value) =>
      RegExp(r'^sb_publishable_[A-Za-z0-9_-]{22}_[A-Za-z0-9_-]{8}$')
          .hasMatch(value);

  static bool _isSupportedProjectUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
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
