import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../errors/supabase_setup_error.dart';
import 'secure_auth_storage.dart';

typedef SupabaseClientFactory = Future<SupabaseClient> Function(
  SupabaseConfig config,
);

sealed class SupabaseInitializationResult {
  const SupabaseInitializationResult();
}

class SupabaseInitializationSuccess extends SupabaseInitializationResult {
  const SupabaseInitializationSuccess(this.client);

  final SupabaseClient client;
}

class SupabaseInitializationUnavailable extends SupabaseInitializationResult {
  const SupabaseInitializationUnavailable(this.error);

  final SupabaseSetupError error;
}

/// Validates configuration and initializes Supabase behind an injectable seam.
class SupabaseInitializer {
  const SupabaseInitializer();

  Future<SupabaseInitializationResult> initialize(
    SupabaseConfig config, {
    SupabaseClientFactory? clientFactory,
  }) async {
    if (!config.isValid) {
      return SupabaseInitializationUnavailable(_configurationError(config));
    }

    try {
      final client = await (clientFactory ?? _initializeWithSupabase)(config);
      return SupabaseInitializationSuccess(client);
    } on Exception {
      return const SupabaseInitializationUnavailable(
        SupabaseSetupError(
          SupabaseSetupErrorKind.initializationFailed,
          'Supabase could not initialize. Check the project URL, publishable key, and network.',
        ),
      );
    }
  }

  SupabaseSetupError _configurationError(SupabaseConfig config) {
    final issues = config.validationIssues;
    final kind = switch (true) {
      _ when config.environmentLoadFailed =>
        SupabaseSetupErrorKind.invalidConfiguration,
      _ when config.url.trim().isEmpty => SupabaseSetupErrorKind.missingUrl,
      _ when issues.any((issue) => issue.startsWith('SUPABASE_URL')) =>
        SupabaseSetupErrorKind.invalidUrl,
      _ when config.publishableKey.trim().isEmpty =>
        SupabaseSetupErrorKind.missingPublishableKey,
      _
          when issues.any(
            (issue) => issue.startsWith('SUPABASE_PUBLISHABLE_KEY'),
          ) =>
        SupabaseSetupErrorKind.invalidPublishableKey,
      _
          when issues.any(
            (issue) => issue.startsWith('SUPABASE_AUTH_REDIRECT_URI'),
          ) =>
        SupabaseSetupErrorKind.invalidAuthRedirect,
      _ => SupabaseSetupErrorKind.invalidConfiguration,
    };
    return SupabaseSetupError(kind, issues.join(' '));
  }

  Future<SupabaseClient> _initializeWithSupabase(SupabaseConfig config) async {
    final sessionKey =
        'sb-${Uri.parse(config.url).host.split('.').first}-auth-token';
    final secureAuthStorage = SecureSupabaseAuthStorage(sessionKey: sessionKey);
    await Supabase.initialize(
      url: config.url,
      publishableKey: config.publishableKey,
      // Supabase SDK debug logs may include request or auth error details.
      // Keep diagnostics limited to FitTrack's sanitized setup errors.
      debug: false,
      authOptions: FlutterAuthClientOptions(
        localStorage: secureAuthStorage,
        pkceAsyncStorage: secureAuthStorage,
        detectSessionInUriPredicate: (uri) =>
            config.recognizesAuthCallback(uri),
      ),
    );
    return Supabase.instance.client;
  }
}
