import 'dart:async';

import 'package:flutter/services.dart';

import 'supabase_config.dart';

/// Reads the root `.env` bundled as a Flutter asset on every supported target.
/// A single loader instance coalesces concurrent requests into one asset read.
class SupabaseEnvironmentLoader {
  SupabaseEnvironmentLoader({AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  static const assetPath = '.env';
  static const _allowedKeys = {
    'SUPABASE_URL',
    'SUPABASE_PUBLISHABLE_KEY',
    'SITE_URL',
    'REDIRECT_URL',
  };

  final AssetBundle _bundle;
  Future<SupabaseConfig>? _loadFuture;

  Future<SupabaseConfig> load() => _loadFuture ??= _loadOnce();

  Future<SupabaseConfig> _loadOnce() async {
    try {
      final values = parse(await _bundle.loadString(assetPath));
      final configuredRedirect = values['REDIRECT_URL']?.trim() ?? '';
      return SupabaseConfig(
        url: values['SUPABASE_URL'] ?? '',
        publishableKey: values['SUPABASE_PUBLISHABLE_KEY'] ?? '',
        siteUrl: values['SITE_URL'] ?? '',
        requireSiteUrl: true,
        authRedirectUri: configuredRedirect.isEmpty
            ? SupabaseConfig.authCallbackRedirectUri
            : configuredRedirect,
        configuredAuthRedirectUri: configuredRedirect.isEmpty
            ? null
            : configuredRedirect,
      );
    } on Object {
      // Do not surface the asset exception; it may contain local file details.
      return const SupabaseConfig(
        url: '',
        publishableKey: '',
        requireSiteUrl: true,
        environmentLoadFailed: true,
      );
    }
  }

  /// Parses the small, deliberately restricted dotenv subset used by FitTrack.
  /// Unknown keys are rejected so future server-only settings are never
  /// silently treated as safe client configuration.
  static Map<String, String> parse(String source) {
    final values = <String, String>{};
    final text = source.startsWith('\uFEFF') ? source.substring(1) : source;
    for (final sourceLine in text.split(RegExp(r'\r?\n'))) {
      var line = sourceLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('export ')) line = line.substring(7).trimLeft();
      final equalsIndex = line.indexOf('=');
      if (equalsIndex <= 0) throw const FormatException('Invalid dotenv line.');
      final key = line.substring(0, equalsIndex).trim();
      if (!RegExp(r'^[A-Z][A-Z0-9_]*$').hasMatch(key) ||
          !_allowedKeys.contains(key) ||
          values.containsKey(key)) {
        throw const FormatException('Unsupported dotenv key.');
      }
      final rawValue = line.substring(equalsIndex + 1).trim();
      values[key] = _parseValue(rawValue);
    }
    return Map.unmodifiable(values);
  }

  static String _parseValue(String rawValue) {
    if (rawValue.isEmpty) return '';
    final first = rawValue[0];
    if (first == '"' || first == "'") {
      if (rawValue.length < 2 || rawValue[rawValue.length - 1] != first) {
        throw const FormatException('Invalid dotenv quoting.');
      }
      return rawValue.substring(1, rawValue.length - 1);
    }
    final commentIndex = rawValue.indexOf(RegExp(r'\s#'));
    return (commentIndex < 0 ? rawValue : rawValue.substring(0, commentIndex))
        .trim();
  }
}
