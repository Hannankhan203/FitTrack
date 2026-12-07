import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../errors/supabase_setup_error.dart';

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
      final hasMissingValue =
          config.url.trim().isEmpty || config.publishableKey.trim().isEmpty;
      return SupabaseInitializationUnavailable(
        SupabaseSetupError(
          hasMissingValue
              ? SupabaseSetupErrorKind.missingConfiguration
              : SupabaseSetupErrorKind.invalidConfiguration,
          config.validationIssues.join(' '),
        ),
      );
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

  Future<SupabaseClient> _initializeWithSupabase(SupabaseConfig config) async {
    await Supabase.initialize(
      url: config.url,
      publishableKey: config.publishableKey,
    );
    return Supabase.instance.client;
  }
}
