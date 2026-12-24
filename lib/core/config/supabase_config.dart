import 'package:flutter/foundation.dart';

enum SupabaseConfigurationFailure {
  assetUnavailable,
  malformedJson,
  invalidSchema,
}

/// Supported auth callback modes parsed from `AUTH_CALLBACK_MODE`.
/// Only [pkce] is enabled in this build.
enum AuthCallbackMode {
  pkce,
}

/// Supabase client settings loaded from compile-time configuration defines.
class SupabaseConfig {
  /// Explicitly registered native custom callback scheme (development/interim).
  static const authCallbackScheme = 'com.example.fittrack';

  /// Explicitly registered native custom callback host.
  static const authCallbackHost = 'auth-callback';

  /// Canonical HTTPS callback path for deployed Web and future native links.
  static const authCallbackPath = '/auth/callback';

  /// Explicitly registered interim mobile callback URI.
  static const authCallbackRedirectUri =
      '$authCallbackScheme://$authCallbackHost';

  /// Allowlist of custom URL schemes permitted for native auth callbacks.
  static const allowedCustomCallbackSchemes = <String>{authCallbackScheme};

  /// Default value for `AUTH_CALLBACK_MODE`.
  static const defaultAuthCallbackMode = 'pkce';

  /// Deprecated legacy configuration key retained solely for clear diagnostics.
  static const legacyRedirectKey = 'REDIRECT_URL';

  const SupabaseConfig({
    required this.url,
    required this.publishableKey,
    this.siteUrl = '',
    this.requireSiteUrl = false,
    this.webAuthCallbackUrl = '',
    this.localWebCallbackUrl = '',
    this.mobileAppCallbackUrl = '',
    this.authCallbackMode = defaultAuthCallbackMode,
    this.isWeb = kIsWeb,
    this.isReleaseMode = kReleaseMode,
    this.hasLegacyRedirectField = false,
    this.configurationFailure,
  });

  const SupabaseConfig.failedConfigurationAsset()
    : url = '',
      publishableKey = '',
      siteUrl = '',
      requireSiteUrl = true,
      webAuthCallbackUrl = '',
      localWebCallbackUrl = '',
      mobileAppCallbackUrl = '',
      authCallbackMode = defaultAuthCallbackMode,
      isWeb = kIsWeb,
      isReleaseMode = kReleaseMode,
      hasLegacyRedirectField = false,
      configurationFailure = SupabaseConfigurationFailure.assetUnavailable;

  const SupabaseConfig.malformedConfigurationJson()
    : url = '',
      publishableKey = '',
      siteUrl = '',
      requireSiteUrl = true,
      webAuthCallbackUrl = '',
      localWebCallbackUrl = '',
      mobileAppCallbackUrl = '',
      authCallbackMode = defaultAuthCallbackMode,
      isWeb = kIsWeb,
      isReleaseMode = kReleaseMode,
      hasLegacyRedirectField = false,
      configurationFailure = SupabaseConfigurationFailure.malformedJson;

  const SupabaseConfig.invalidConfigurationSchema({
    this.hasLegacyRedirectField = false,
    this.isWeb = kIsWeb,
    this.isReleaseMode = kReleaseMode,
  }) : url = '',
       publishableKey = '',
       siteUrl = '',
       requireSiteUrl = true,
       webAuthCallbackUrl = '',
       localWebCallbackUrl = '',
       mobileAppCallbackUrl = '',
       authCallbackMode = defaultAuthCallbackMode,
       configurationFailure = SupabaseConfigurationFailure.invalidSchema;

  final String url;
  final String publishableKey;

  /// Canonical Supabase Auth site origin, retained and validated locally.
  /// The Flutter client SDK has no `siteUrl` initialization parameter.
  final String siteUrl;
  final bool requireSiteUrl;

  /// Deployed HTTPS callback URL (e.g. `https://<WEB_ORIGIN>/auth/callback`).
  final String webAuthCallbackUrl;

  /// Optional fixed local loopback callback URL for debug/dev Flutter Web.
  final String localWebCallbackUrl;

  /// Optional registered native custom-scheme callback URI for mobile.
  final String mobileAppCallbackUrl;

  /// Configured callback mode (`pkce` only in this build).
  final String authCallbackMode;

  /// Target platform override for deterministic unit tests (defaults to [kIsWeb]).
  final bool isWeb;

  /// Build mode override for deterministic unit tests (defaults to [kReleaseMode]).
  final bool isReleaseMode;

  /// True when the deprecated `REDIRECT_URL` field was present in JSON config.
  final bool hasLegacyRedirectField;

  /// Non-field failures while loading compile-time Supabase configuration.
  final SupabaseConfigurationFailure? configurationFailure;

  /// Resolved signup redirect URI for the active platform and build mode.
  /// Returns `null` when required configuration is missing or invalid.
  String? get resolvedSignupRedirectUri => resolveAuthRedirectUri();

  /// Resolved password recovery redirect URI for the active platform and build mode.
  /// Returns `null` when required configuration is missing or invalid.
  String? get resolvedRecoveryRedirectUri => resolveAuthRedirectUri();

  /// Centralized platform- and environment-aware redirect URI resolution.
  /// Never returns a custom mobile scheme on Web, and never returns loopback
  /// HTTP in release builds.
  String? resolveAuthRedirectUri() {
    if (configurationFailure != null || hasLegacyRedirectField) return null;
    if (!_isValidAuthCallbackMode(authCallbackMode)) return null;

    final webCallback = webAuthCallbackUrl.trim();
    final localWeb = localWebCallbackUrl.trim();
    final mobileCallback = mobileAppCallbackUrl.trim();

    if (isWeb) {
      if (isReleaseMode) {
        return _validatedProductionWebCallbackOrNull(webCallback);
      }
      if (localWeb.isNotEmpty) {
        return isValidLocalWebCallbackUri(localWeb) ? localWeb : null;
      }
      return _validatedProductionWebCallbackOrNull(webCallback);
    }

    // Native mobile (Android/iOS):
    if (isReleaseMode) {
      final httpsCallback = _validatedProductionWebCallbackOrNull(webCallback);
      if (httpsCallback != null) return httpsCallback;
      if (mobileCallback.isNotEmpty) {
        return isValidMobileAppCallbackUri(mobileCallback)
            ? mobileCallback
            : null;
      }
      return null;
    }

    if (mobileCallback.isNotEmpty) {
      return isValidMobileAppCallbackUri(mobileCallback)
          ? mobileCallback
          : null;
    }
    final httpsCallback = _validatedProductionWebCallbackOrNull(webCallback);
    if (httpsCallback != null) return httpsCallback;
    return authCallbackRedirectUri;
  }

  /// Callback URIs actively accepted by [recognizesAuthCallback].
  List<String> get acceptedCallbackUris {
    final uris = <String>[];
    final resolved = resolveAuthRedirectUri();
    if (resolved != null) uris.add(resolved);

    final webCallback = webAuthCallbackUrl.trim();
    if (webCallback.isNotEmpty &&
        _validatedProductionWebCallbackOrNull(webCallback) != null &&
        !uris.contains(webCallback)) {
      uris.add(webCallback);
    }

    final site = siteUrl.trim();
    if (site.isNotEmpty &&
        !_isPlaceholder(site) &&
        _isSupportedProjectUrl(site, allowLoopbackHttp: !isReleaseMode)) {
      final includeSite = _shouldAcceptSiteOriginCallback(site);
      if (includeSite && !uris.contains(site)) {
        uris.add(site);
      }
    }
    return List.unmodifiable(uris);
  }

  bool _shouldAcceptSiteOriginCallback(String site) {
    final siteUri = Uri.tryParse(site);
    if (siteUri == null) return false;
    final localWeb = localWebCallbackUrl.trim();
    if (isWeb && !isReleaseMode && localWeb.isNotEmpty) {
      final localUri = Uri.tryParse(localWeb);
      if (localUri != null &&
          _isLoopbackHost(siteUri.host) &&
          _isLoopbackHost(localUri.host) &&
          _effectivePort(siteUri) != _effectivePort(localUri)) {
        // Avoid accepting a stale loopback dev port from SITE_URL.
        return false;
      }
    }
    return true;
  }

  /// Recognizes Auth callbacks returned to any active configured callback URI.
  bool recognizesAuthCallback(Uri incoming) => acceptedCallbackUris.any(
    (redirectUri) => isAuthCallbackUri(
      incoming,
      redirectUri,
      allowLoopbackHttp: !isReleaseMode,
      allowCustomScheme: !isWeb,
    ),
  );

  /// Returns true when [incoming] targets a different loopback port than the
  /// configured [expectedLocalRedirectUri] while carrying auth parameters.
  /// Intended for safe mismatch diagnostics without attempting code exchange.
  static bool isLocalDevPortMismatch(
    Uri incoming,
    String expectedLocalRedirectUri, {
    bool isReleaseMode = kReleaseMode,
  }) {
    if (isReleaseMode || incoming.userInfo.isNotEmpty) return false;
    final expected = Uri.tryParse(expectedLocalRedirectUri.trim());
    if (expected == null ||
        expected.scheme.toLowerCase() != 'http' ||
        incoming.scheme.toLowerCase() != 'http' ||
        !_isLoopbackHost(expected.host) ||
        !_isLoopbackHost(incoming.host) ||
        incoming.host.toLowerCase() != expected.host.toLowerCase() ||
        _effectivePort(incoming) == _effectivePort(expected) ||
        _normalizePath(incoming) != _normalizePath(expected)) {
      return false;
    }
    return _hasRecognizedAuthParameters(incoming);
  }

  /// Returns safe field names explaining which values need attention.
  List<String> get validationIssues {
    final issues = <String>[];
    if (configurationFailure != null) {
      issues.add(switch (configurationFailure!) {
        SupabaseConfigurationFailure.assetUnavailable =>
          'Supabase configuration could not be loaded.',
        SupabaseConfigurationFailure.malformedJson =>
          'Supabase configuration is not valid JSON.',
        SupabaseConfigurationFailure.invalidSchema =>
          hasLegacyRedirectField
              ? 'Supabase configuration contains the deprecated REDIRECT_URL field. Replace it with WEB_AUTH_CALLBACK_URL, LOCAL_WEB_CALLBACK_URL, and/or MOBILE_APP_CALLBACK_URL.'
              : 'Supabase configuration has an unsupported structure or field type.',
      });
      return List.unmodifiable(issues);
    }

    final allowLoopbackHttp = !isReleaseMode;

    if (url.trim().isEmpty) {
      issues.add('SUPABASE_URL is missing.');
    } else if (_isPlaceholder(url) ||
        !_isSupportedProjectUrl(url, allowLoopbackHttp: allowLoopbackHttp)) {
      issues.add(
        allowLoopbackHttp
            ? 'SUPABASE_URL must be a real https project URL or a localhost http URL.'
            : 'SUPABASE_URL must be a real https project URL.',
      );
    }

    final trimmedSiteUrl = siteUrl.trim();
    final trimmedWebCallback = webAuthCallbackUrl.trim();
    final trimmedLocalWeb = localWebCallbackUrl.trim();
    final trimmedMobileCallback = mobileAppCallbackUrl.trim();
    final allowOmittedNativeReleaseSiteUrl =
        !isWeb &&
        isReleaseMode &&
        trimmedWebCallback.isEmpty &&
        trimmedLocalWeb.isEmpty &&
        trimmedMobileCallback.isNotEmpty &&
        isValidMobileAppCallbackUri(trimmedMobileCallback);

    final siteUrlValid =
        trimmedSiteUrl.isNotEmpty &&
        !_isPlaceholder(trimmedSiteUrl) &&
        _isSupportedProjectUrl(
          trimmedSiteUrl,
          allowLoopbackHttp: allowLoopbackHttp,
        );
    if (requireSiteUrl &&
        trimmedSiteUrl.isEmpty &&
        !allowOmittedNativeReleaseSiteUrl) {
      issues.add('SITE_URL is missing.');
    } else if (trimmedSiteUrl.isNotEmpty && !siteUrlValid) {
      issues.add(
        allowLoopbackHttp
            ? 'SITE_URL must be an absolute https URL or a localhost http URL.'
            : 'SITE_URL must be an absolute https URL.',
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

    if (trimmedWebCallback.isNotEmpty) {
      if (_isPlaceholder(trimmedWebCallback) ||
          !isValidProductionWebCallbackUri(trimmedWebCallback)) {
        issues.add(
          'WEB_AUTH_CALLBACK_URL must be an absolute https callback URL without localhost, userinfo, query, or fragment.',
        );
      } else if (siteUrlValid) {
        final siteUri = Uri.parse(trimmedSiteUrl);
        if (siteUri.scheme.toLowerCase() == 'https' &&
            !_sameOrigin(Uri.parse(trimmedWebCallback), siteUri)) {
          issues.add(
            'WEB_AUTH_CALLBACK_URL must match the SITE_URL origin.',
          );
        }
      }
    }

    if (trimmedLocalWeb.isNotEmpty) {
      if (isReleaseMode) {
        issues.add(
          'LOCAL_WEB_CALLBACK_URL is not allowed in release builds.',
        );
      } else if (_isPlaceholder(trimmedLocalWeb) ||
          !isValidLocalWebCallbackUri(trimmedLocalWeb)) {
        issues.add(
          'LOCAL_WEB_CALLBACK_URL must be an absolute http loopback callback URL without userinfo, query, or fragment.',
        );
      }
    }

    if (trimmedMobileCallback.isNotEmpty) {
      if (_isPlaceholder(trimmedMobileCallback) ||
          !isValidMobileAppCallbackUri(trimmedMobileCallback)) {
        issues.add(
          'MOBILE_APP_CALLBACK_URL must use the registered $authCallbackRedirectUri scheme and host.',
        );
      }
    }

    if (!_isValidAuthCallbackMode(authCallbackMode)) {
      issues.add(
        authCallbackMode.trim().toLowerCase() == 'token_hash_recovery'
            ? 'AUTH_CALLBACK_MODE must be pkce; token_hash_recovery is not enabled in this build.'
            : 'AUTH_CALLBACK_MODE must be pkce.',
      );
    }

    if (requireSiteUrl && isWeb) {
      if (isReleaseMode && trimmedWebCallback.isEmpty) {
        issues.add('WEB_AUTH_CALLBACK_URL is missing.');
      } else if (!isReleaseMode &&
          trimmedLocalWeb.isEmpty &&
          trimmedWebCallback.isEmpty) {
        issues.add(
          'LOCAL_WEB_CALLBACK_URL or WEB_AUTH_CALLBACK_URL is missing.',
        );
      }
    } else if (requireSiteUrl &&
        !isWeb &&
        isReleaseMode &&
        trimmedWebCallback.isEmpty &&
        trimmedMobileCallback.isEmpty) {
      issues.add(
        'WEB_AUTH_CALLBACK_URL or MOBILE_APP_CALLBACK_URL is missing.',
      );
    }

    return List.unmodifiable(issues);
  }

  bool get isValid => validationIssues.isEmpty;

  String? _validatedProductionWebCallbackOrNull(String candidate) {
    if (candidate.isEmpty ||
        _isPlaceholder(candidate) ||
        !isValidProductionWebCallbackUri(candidate)) {
      return null;
    }
    final trimmedSite = siteUrl.trim();
    if (trimmedSite.isNotEmpty && !_isPlaceholder(trimmedSite)) {
      final siteUri = Uri.tryParse(trimmedSite);
      if (siteUri != null &&
          siteUri.scheme.toLowerCase() == 'https' &&
          !_sameOrigin(Uri.parse(candidate), siteUri)) {
        return null;
      }
    }
    return candidate;
  }

  /// Validates a deployed HTTPS Web callback URL (rejects loopback and HTTP).
  static bool isValidProductionWebCallbackUri(String value) {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        _isPlaceholder(trimmed)) {
      return false;
    }
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    return scheme == 'https' && host.isNotEmpty && !_isLoopbackHost(host);
  }

  /// Validates a local loopback HTTP callback URL for debug/dev Web only.
  static bool isValidLocalWebCallbackUri(String value) {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        _isPlaceholder(trimmed)) {
      return false;
    }
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    return scheme == 'http' && _isLoopbackHost(host);
  }

  /// Validates FitTrack's explicitly registered custom-scheme callback URI.
  static bool isValidMobileAppCallbackUri(String value) {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.hasPort ||
        _isPlaceholder(trimmed)) {
      return false;
    }
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    return allowedCustomCallbackSchemes.contains(scheme) &&
        host == authCallbackHost &&
        (_normalizePath(uri).isEmpty || _normalizePath(uri) == '/');
  }

  /// Accepts HTTPS non-loopback URLs, loopback HTTP (only when
  /// [allowLoopbackHttp] is true), or FitTrack's registered custom callback
  /// scheme (only when [allowCustomScheme] is true).
  /// Rejects reserved schemes, arbitrary custom schemes, userinfo, and
  /// embedded query/fragment strings.
  static bool isSupportedAuthRedirectUri(
    String value, {
    bool allowLoopbackHttp = !kReleaseMode,
    bool allowCustomScheme = true,
  }) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || _isPlaceholder(trimmed)) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return false;
    }
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    const reservedSchemes = {
      'javascript',
      'data',
      'file',
      'ftp',
      'mailto',
      'tel',
    };
    if (reservedSchemes.contains(scheme)) return false;
    if (scheme == 'https') {
      if (host.isEmpty) return false;
      if (!allowLoopbackHttp && _isLoopbackHost(host)) return false;
      return true;
    }
    if (scheme == 'http') {
      return allowLoopbackHttp && _isLoopbackHost(host);
    }
    if (!allowCustomScheme) return false;
    return isValidMobileAppCallbackUri(trimmed);
  }

  /// Returns the trimmed redirect URI when valid for the active platform and
  /// build mode, or `null` otherwise. Callers must fail closed on `null`.
  static String? validAuthRedirectUriOrNull(
    String? value, {
    bool allowLoopbackHttp = !kReleaseMode,
    bool allowCustomScheme = !kIsWeb,
  }) {
    final redirect = value?.trim() ?? '';
    if (!isSupportedAuthRedirectUri(
      redirect,
      allowLoopbackHttp: allowLoopbackHttp,
      allowCustomScheme: allowCustomScheme,
    )) {
      return null;
    }
    return redirect;
  }

  /// Matches a configured callback endpoint with recognized Auth callback
  /// parameters. Rejects unrelated origins, paths, ports, userinfo, and
  /// Flutter hash-routed fragments (`/#/route?...`).
  static bool isAuthCallbackUri(
    Uri incoming,
    String redirectUri, {
    bool allowLoopbackHttp = !kReleaseMode,
    bool allowCustomScheme = true,
  }) {
    if (!isSupportedAuthRedirectUri(
      redirectUri,
      allowLoopbackHttp: allowLoopbackHttp,
      allowCustomScheme: allowCustomScheme,
    )) {
      return false;
    }
    final expected = Uri.tryParse(redirectUri.trim());
    if (expected == null || incoming.userInfo.isNotEmpty) return false;
    if (incoming.scheme.toLowerCase() != expected.scheme.toLowerCase() ||
        incoming.host.toLowerCase() != expected.host.toLowerCase() ||
        _effectivePort(incoming) != _effectivePort(expected) ||
        _normalizePath(incoming) != _normalizePath(expected)) {
      return false;
    }
    return _hasRecognizedAuthParameters(incoming);
  }

  static bool _hasRecognizedAuthParameters(Uri incoming) {
    final params = <String, String>{...incoming.queryParameters};
    if (incoming.fragment.isNotEmpty) {
      // Never interpret Flutter hash routes (e.g. `/#/auth-callback?code=...`)
      // as implicit-flow authentication fragments.
      if (!incoming.fragment.startsWith('/')) {
        try {
          params.addAll(Uri.splitQueryString(incoming.fragment));
        } on FormatException {
          return false;
        }
      }
    }

    const primaryAuthParameters = {
      'code',
      'access_token',
      'refresh_token',
      'error',
      'error_code',
      'error_description',
    };
    if (primaryAuthParameters.any((key) {
      final value = params[key];
      return value != null && value.trim().isNotEmpty;
    })) {
      return true;
    }

    final tokenHash = params['token_hash'];
    final type = params['type'];
    return tokenHash != null &&
        tokenHash.trim().isNotEmpty &&
        type != null &&
        type.trim().isNotEmpty;
  }

  static bool _sameOrigin(Uri first, Uri second) =>
      first.scheme.toLowerCase() == second.scheme.toLowerCase() &&
      first.host.toLowerCase() == second.host.toLowerCase() &&
      _effectivePort(first) == _effectivePort(second);

  static int _effectivePort(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (uri.hasPort) return uri.port;
    if (scheme == 'https') return 443;
    if (scheme == 'http') return 80;
    return 0;
  }

  static String _normalizePath(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    final path = uri.path;
    if (scheme == 'http' || scheme == 'https') {
      if (path.isEmpty) return '/';
      if (path.length > 1 && path.endsWith('/')) {
        return path.substring(0, path.length - 1);
      }
      return path;
    }
    if (path.length > 1 && path.endsWith('/')) {
      return path.substring(0, path.length - 1);
    }
    return path;
  }

  static bool _isLoopbackHost(String host) {
    final normalized = host.toLowerCase();
    return normalized == 'localhost' ||
        normalized == '127.0.0.1' ||
        normalized == '::1' ||
        normalized == '[::1]';
  }

  static bool _isValidAuthCallbackMode(String mode) {
    final normalized = mode.trim().toLowerCase();
    return normalized.isEmpty || normalized == defaultAuthCallbackMode;
  }

  static bool _isPublishableKey(String value) => RegExp(
    r'^sb_publishable_[A-Za-z0-9_-]{22}_[A-Za-z0-9_-]{8}$',
  ).hasMatch(value);

  static bool _isSupportedProjectUrl(
    String value, {
    required bool allowLoopbackHttp,
  }) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      return false;
    }
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    if (scheme == 'https') {
      return allowLoopbackHttp || !_isLoopbackHost(host);
    }
    return scheme == 'http' && allowLoopbackHttp && _isLoopbackHost(host);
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
