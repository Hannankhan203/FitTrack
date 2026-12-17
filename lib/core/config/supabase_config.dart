enum SupabaseConfigurationFailure {
  assetUnavailable,
  malformedJson,
  invalidSchema,
}

/// Supabase client settings parsed from the local JSON asset.
class SupabaseConfig {
  static const authCallbackRedirectUri = 'com.example.fittrack://auth-callback';
  const SupabaseConfig({
    required this.url,
    required this.publishableKey,
    this.siteUrl = '',
    this.requireSiteUrl = false,
    this.authRedirectUri = '',
    this.configuredAuthRedirectUri,
    this.configurationFailure,
  });

  const SupabaseConfig.failedConfigurationAsset()
    : url = '',
      publishableKey = '',
      siteUrl = '',
      requireSiteUrl = true,
      authRedirectUri = '',
      configuredAuthRedirectUri = null,
      configurationFailure = SupabaseConfigurationFailure.assetUnavailable;

  const SupabaseConfig.malformedConfigurationJson()
    : url = '',
      publishableKey = '',
      siteUrl = '',
      requireSiteUrl = true,
      authRedirectUri = '',
      configuredAuthRedirectUri = null,
      configurationFailure = SupabaseConfigurationFailure.malformedJson;

  const SupabaseConfig.invalidConfigurationSchema()
    : url = '',
      publishableKey = '',
      siteUrl = '',
      requireSiteUrl = true,
      authRedirectUri = '',
      configuredAuthRedirectUri = null,
      configurationFailure = SupabaseConfigurationFailure.invalidSchema;

  final String url;
  final String publishableKey;

  /// Supabase Auth's configured site origin, retained and validated locally.
  /// The Flutter client SDK has no `siteUrl` initialization parameter.
  final String siteUrl;
  final bool requireSiteUrl;

  /// Optional application callback URI; set only after choosing a real app link.
  final String authRedirectUri;

  /// Redirect explicitly supplied through the JSON `REDIRECT_URL` field.
  /// Signup keeps the SDK default when this is absent, while recovery retains
  /// the existing application callback fallback in [authRedirectUri].
  final String? configuredAuthRedirectUri;

  /// Non-field failures while loading or decoding the local JSON asset.
  final SupabaseConfigurationFailure? configurationFailure;

  /// Uses one explicit app callback as the redirect destination, while also
  /// accepting Auth callbacks returned to the configured site origin.
  bool recognizesAuthCallback(Uri incoming) =>
      isAuthCallbackUri(incoming, authRedirectUri) ||
      isAuthCallbackUri(incoming, siteUrl);

  /// Returns safe field names explaining which values need attention.
  List<String> get validationIssues {
    final issues = <String>[];
    if (configurationFailure != null) {
      issues.add(switch (configurationFailure!) {
        SupabaseConfigurationFailure.assetUnavailable =>
          'The config/supabase.local.json asset could not be loaded.',
        SupabaseConfigurationFailure.malformedJson =>
          'config/supabase.local.json is not valid JSON.',
        SupabaseConfigurationFailure.invalidSchema => 'config/supabase.local.json has an unsupported JSON structure or field type.',
      });
      return List.unmodifiable(issues);
    }
    if (url.trim().isEmpty) {
      issues.add('SUPABASE_URL is missing.');
    } else if (_isPlaceholder(url) || !_isSupportedProjectUrl(url)) {
      issues.add(
        'SUPABASE_URL must be a real https project URL or a localhost http URL.',
      );
    }

    if (requireSiteUrl && siteUrl.trim().isEmpty) {
      issues.add('SITE_URL is missing.');
    } else if (siteUrl.trim().isNotEmpty) {
      if (_isPlaceholder(siteUrl) || !_isSupportedProjectUrl(siteUrl)) {
        issues.add(
          'SITE_URL must be an absolute https URL or a localhost http URL.',
        );
      }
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

  /// Matches a configured callback endpoint with Auth callback parameters.
  /// This keeps unrelated links out of Supabase's callback exchange.
  static bool isAuthCallbackUri(Uri incoming, String redirectUri) {
    final expected = Uri.tryParse(redirectUri.trim());
    final expectedPath = expected == null
        ? ''
        : expected.path.isEmpty &&
              (expected.scheme == 'http' || expected.scheme == 'https')
        ? '/'
        : expected.path;
    if (expected == null ||
        incoming.scheme.toLowerCase() != expected.scheme.toLowerCase() ||
        incoming.host.toLowerCase() != expected.host.toLowerCase() ||
        incoming.path != expectedPath ||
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
