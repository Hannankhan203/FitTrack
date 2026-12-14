/// Compile-time Supabase connection settings.
///
/// Values are supplied with `--dart-define-from-file`; no credential is
/// stored in the application source.
class SupabaseConfig {
  static const authCallbackRedirectUri = 'com.example.fittrack://auth-callback';
  const SupabaseConfig({
    required this.url,
    required this.publishableKey,
    this.authRedirectUri = '',
    this.configuredAuthRedirectUri,
  });

  factory SupabaseConfig.fromEnvironment() {
    const configuredRedirect = String.fromEnvironment(
      'SUPABASE_AUTH_REDIRECT_URI',
    );
    return SupabaseConfig(
      url: const String.fromEnvironment('SUPABASE_URL'),
      publishableKey: const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
      authRedirectUri: configuredRedirect.trim().isEmpty
          ? authCallbackRedirectUri
          : configuredRedirect,
      configuredAuthRedirectUri: configuredRedirect.trim().isEmpty
          ? null
          : configuredRedirect,
    );
  }

  final String url;
  final String publishableKey;

  /// Optional application callback URI; set only after choosing a real app link.
  final String authRedirectUri;

  /// Redirect explicitly supplied through SUPABASE_AUTH_REDIRECT_URI.
  /// Signup keeps the SDK default when this is absent, while recovery retains
  /// the existing application callback fallback in [authRedirectUri].
  final String? configuredAuthRedirectUri;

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

  /// Returns a safe configured redirect URI, or null to retain SDK defaults.
  static String? validAuthRedirectUriOrNull(String? value) {
    final redirect = value?.trim() ?? '';
    if (redirect.isEmpty ||
        _isPlaceholder(redirect) ||
        !isSupportedAuthRedirectUri(redirect)) {
      return null;
    }
    return redirect;
  }

  /// Matches only this app's configured callback endpoint with Auth callback
  /// parameters. This keeps unrelated app links out of Supabase's exchange.
  static bool isAuthCallbackUri(Uri incoming, String redirectUri) {
    final expected = Uri.tryParse(redirectUri.trim());
    if (expected == null ||
        incoming.scheme.toLowerCase() != expected.scheme.toLowerCase() ||
        incoming.host.toLowerCase() != expected.host.toLowerCase() ||
        incoming.path != expected.path ||
        incoming.port != expected.port ||
        incoming.userInfo.isNotEmpty) {
      return false;
    }
    final fragmentParameters = <String, String>{};
    if (incoming.fragment.isNotEmpty) {
      try {
        fragmentParameters.addAll(Uri.splitQueryString(incoming.fragment));
      } on FormatException {
        return false;
      }
    }
    const authParameters = {
      'access_token',
      'refresh_token',
      'code',
      'error',
      'error_code',
      'error_description',
    };
    return authParameters.any(
      (key) =>
          incoming.queryParameters.containsKey(key) ||
          fragmentParameters.containsKey(key),
    );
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
