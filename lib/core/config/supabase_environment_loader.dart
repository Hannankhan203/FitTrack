import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'supabase_config.dart';

/// Loads FitTrack's canonical, Git-ignored JSON configuration asset.
/// A single loader instance coalesces concurrent reads into one asset read.
class SupabaseEnvironmentLoader {
  SupabaseEnvironmentLoader({
    AssetBundle? bundle,
    bool isWeb = kIsWeb,
    bool isReleaseMode = kReleaseMode,
  }) : _bundle = bundle ?? rootBundle,
       _isWeb = isWeb,
       _isReleaseMode = isReleaseMode;

  static const assetPath = 'config/supabase.local.json';
  static const _requiredStringFields = {
    'SUPABASE_URL',
    'SUPABASE_PUBLISHABLE_KEY',
    'SITE_URL',
  };
  static const _allowedStringFields = {
    ..._requiredStringFields,
    'WEB_AUTH_CALLBACK_URL',
    'LOCAL_WEB_CALLBACK_URL',
    'MOBILE_APP_CALLBACK_URL',
    'AUTH_CALLBACK_MODE',
  };

  final AssetBundle _bundle;
  final bool _isWeb;
  final bool _isReleaseMode;
  Future<SupabaseConfig>? _loadFuture;

  Future<SupabaseConfig> load() => _loadFuture ??= _loadOnce();

  Future<SupabaseConfig> _loadOnce() async {
    late final String source;
    try {
      source = await _bundle.loadString(assetPath);
    } on Object {
      // Asset exceptions can include local paths; return only a safe category.
      return const SupabaseConfig.failedConfigurationAsset();
    }

    late final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const SupabaseConfig.malformedConfigurationJson();
    } on Object {
      return const SupabaseConfig.malformedConfigurationJson();
    }

    if (decoded is! Map<String, dynamic>) {
      return const SupabaseConfig.invalidConfigurationSchema();
    }

    final fields = decoded.keys.toSet();
    if (fields.contains(SupabaseConfig.legacyRedirectKey)) {
      return const SupabaseConfig.invalidConfigurationSchema(
        hasLegacyRedirectField: true,
      );
    }
    if (fields.any((field) => !_allowedStringFields.contains(field)) ||
        decoded.values.any((value) => value is! String)) {
      return const SupabaseConfig.invalidConfigurationSchema();
    }

    final url = decoded['SUPABASE_URL'] as String? ?? '';
    final publishableKey = decoded['SUPABASE_PUBLISHABLE_KEY'] as String? ?? '';
    final siteUrl = decoded['SITE_URL'] as String? ?? '';
    final webAuthCallbackUrl =
        decoded['WEB_AUTH_CALLBACK_URL'] as String? ?? '';
    final localWebCallbackUrl =
        decoded['LOCAL_WEB_CALLBACK_URL'] as String? ?? '';
    final mobileAppCallbackUrl =
        decoded['MOBILE_APP_CALLBACK_URL'] as String? ?? '';
    final rawMode = decoded['AUTH_CALLBACK_MODE'] as String? ?? '';
    final authCallbackMode = rawMode.trim().isEmpty
        ? SupabaseConfig.defaultAuthCallbackMode
        : rawMode.trim();

    return SupabaseConfig(
      url: url,
      publishableKey: publishableKey,
      siteUrl: siteUrl,
      requireSiteUrl: true,
      webAuthCallbackUrl: webAuthCallbackUrl,
      localWebCallbackUrl: localWebCallbackUrl,
      mobileAppCallbackUrl: mobileAppCallbackUrl,
      authCallbackMode: authCallbackMode,
      isWeb: _isWeb,
      isReleaseMode: _isReleaseMode,
    );
  }
}
