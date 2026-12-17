import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import 'supabase_config.dart';

/// Loads FitTrack's canonical, Git-ignored JSON configuration asset.
/// A single loader instance coalesces concurrent reads into one asset read.
class SupabaseEnvironmentLoader {
  SupabaseEnvironmentLoader({AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  static const assetPath = 'config/supabase.local.json';
  static const _requiredStringFields = {
    'SUPABASE_URL',
    'SUPABASE_PUBLISHABLE_KEY',
    'SITE_URL',
  };
  static const _allowedStringFields = {
    ..._requiredStringFields,
    'REDIRECT_URL',
  };

  final AssetBundle _bundle;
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
    if (!_allowedStringFields.containsAll(fields) ||
        !_requiredStringFields.every(fields.contains) ||
        decoded.values.any((value) => value is! String)) {
      // Missing keys are handled separately below so the validation message
      // names only the fields that are actually absent.
      if (fields.any((field) => !_allowedStringFields.contains(field)) ||
          decoded.values.any((value) => value is! String)) {
        return const SupabaseConfig.invalidConfigurationSchema();
      }
    }

    final url = decoded['SUPABASE_URL'] as String? ?? '';
    final publishableKey = decoded['SUPABASE_PUBLISHABLE_KEY'] as String? ?? '';
    final siteUrl = decoded['SITE_URL'] as String? ?? '';
    final configuredRedirect = decoded['REDIRECT_URL'] as String? ?? '';
    final redirect = configuredRedirect.trim();

    return SupabaseConfig(
      url: url,
      publishableKey: publishableKey,
      siteUrl: siteUrl,
      requireSiteUrl: true,
      authRedirectUri: redirect.isEmpty
          ? SupabaseConfig.authCallbackRedirectUri
          : configuredRedirect,
      configuredAuthRedirectUri: redirect.isEmpty ? null : configuredRedirect,
    );
  }
}
