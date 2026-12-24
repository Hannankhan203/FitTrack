import 'dart:async';

import 'package:flutter/foundation.dart';

import 'supabase_config.dart';

/// Loads FitTrack's Supabase configuration from Dart compile-time defines
/// supplied via `--dart-define-from-file` (or `--dart-define`).
///
/// A single loader instance coalesces concurrent reads into one evaluation.
class SupabaseEnvironmentLoader {
  SupabaseEnvironmentLoader({
    this._environment,
    this._isWeb = kIsWeb,
    this._isReleaseMode = kReleaseMode,
  });

  static const _compileTimeUrl = String.fromEnvironment('SUPABASE_URL');
  static const _compileTimePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );
  static const _compileTimeSiteUrl = String.fromEnvironment('SITE_URL');
  static const _compileTimeWebAuthCallbackUrl = String.fromEnvironment(
    'WEB_AUTH_CALLBACK_URL',
  );
  static const _compileTimeLocalWebCallbackUrl = String.fromEnvironment(
    'LOCAL_WEB_CALLBACK_URL',
  );
  static const _compileTimeMobileAppCallbackUrl = String.fromEnvironment(
    'MOBILE_APP_CALLBACK_URL',
  );
  static const _compileTimeAuthCallbackMode = String.fromEnvironment(
    'AUTH_CALLBACK_MODE',
  );
  static const _hasCompileTimeLegacyRedirect = bool.hasEnvironment(
    SupabaseConfig.legacyRedirectKey,
  );

  static const allowedFields = <String>{
    'SUPABASE_URL',
    'SUPABASE_PUBLISHABLE_KEY',
    'SITE_URL',
    'WEB_AUTH_CALLBACK_URL',
    'LOCAL_WEB_CALLBACK_URL',
    'MOBILE_APP_CALLBACK_URL',
    'AUTH_CALLBACK_MODE',
  };

  final Map<String, String>? _environment;
  final bool _isWeb;
  final bool _isReleaseMode;
  Future<SupabaseConfig>? _loadFuture;

  Future<SupabaseConfig> load() => _loadFuture ??= _loadOnce();

  Future<SupabaseConfig> _loadOnce() async {
    final override = _environment;
    if (override != null) {
      return _fromMap(override);
    }

    if (_hasCompileTimeLegacyRedirect) {
      return SupabaseConfig.invalidConfigurationSchema(
        hasLegacyRedirectField: true,
        isWeb: _isWeb,
        isReleaseMode: _isReleaseMode,
      );
    }

    final rawMode = _compileTimeAuthCallbackMode.trim();
    return SupabaseConfig(
      url: _compileTimeUrl,
      publishableKey: _compileTimePublishableKey,
      siteUrl: _compileTimeSiteUrl,
      requireSiteUrl: true,
      webAuthCallbackUrl: _compileTimeWebAuthCallbackUrl,
      localWebCallbackUrl: _compileTimeLocalWebCallbackUrl,
      mobileAppCallbackUrl: _compileTimeMobileAppCallbackUrl,
      authCallbackMode: rawMode.isEmpty
          ? SupabaseConfig.defaultAuthCallbackMode
          : rawMode,
      isWeb: _isWeb,
      isReleaseMode: _isReleaseMode,
    );
  }

  SupabaseConfig _fromMap(Map<String, String> values) {
    final fields = values.keys.toSet();
    if (fields.contains(SupabaseConfig.legacyRedirectKey)) {
      return SupabaseConfig.invalidConfigurationSchema(
        hasLegacyRedirectField: true,
        isWeb: _isWeb,
        isReleaseMode: _isReleaseMode,
      );
    }
    if (fields.any((field) => !allowedFields.contains(field))) {
      return SupabaseConfig.invalidConfigurationSchema(
        isWeb: _isWeb,
        isReleaseMode: _isReleaseMode,
      );
    }

    final rawMode = values['AUTH_CALLBACK_MODE'] ?? '';
    return SupabaseConfig(
      url: values['SUPABASE_URL'] ?? '',
      publishableKey: values['SUPABASE_PUBLISHABLE_KEY'] ?? '',
      siteUrl: values['SITE_URL'] ?? '',
      requireSiteUrl: true,
      webAuthCallbackUrl: values['WEB_AUTH_CALLBACK_URL'] ?? '',
      localWebCallbackUrl: values['LOCAL_WEB_CALLBACK_URL'] ?? '',
      mobileAppCallbackUrl: values['MOBILE_APP_CALLBACK_URL'] ?? '',
      authCallbackMode: rawMode.trim().isEmpty
          ? SupabaseConfig.defaultAuthCallbackMode
          : rawMode.trim(),
      isWeb: _isWeb,
      isReleaseMode: _isReleaseMode,
    );
  }
}
