import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/app/auth_startup.dart';
import 'package:fittrack/core/config/supabase_config.dart';
import 'package:fittrack/core/errors/supabase_setup_error.dart';
import 'package:fittrack/core/services/supabase_initializer.dart';
import 'package:fittrack/features/auth/data/supabase_auth_repository.dart';

const _definedUrl = String.fromEnvironment('SUPABASE_URL');
const _definedPublishableKey = String.fromEnvironment(
  'SUPABASE_PUBLISHABLE_KEY',
);

void main() {
  test(
    'loads the configured compile-time Supabase fields',
    () async {
      final config = SupabaseConfig.fromEnvironment();

      expect(config.url, isNotEmpty);
      expect(config.publishableKey, isNotEmpty);
      expect(config.toString(), isNot(contains(config.publishableKey)));

      var factoryCalled = false;
      SupabaseClient? testClient;
      final result = await const SupabaseInitializer().initialize(
        config,
        clientFactory: (passedConfig) async {
          factoryCalled = true;
          expect(identical(passedConfig, config), isTrue);
          testClient = SupabaseClient(
            passedConfig.url,
            passedConfig.publishableKey,
          );
          return testClient!;
        },
      );

      if (config.isValid) {
        expect(factoryCalled, isTrue);
        expect(authRepositoryForStartup(result), isA<SupabaseAuthRepository>());
        await testClient?.dispose();
      } else {
        expect(factoryCalled, isFalse);
        expect(result, isA<SupabaseInitializationUnavailable>());
        final unavailable = result as SupabaseInitializationUnavailable;
        expect(
          unavailable.error.kind,
          SupabaseSetupErrorKind.invalidPublishableKey,
        );
        expect(unavailable.error.message, contains('SUPABASE_PUBLISHABLE_KEY'));
      }
    },
    skip: _definedUrl.isEmpty || _definedPublishableKey.isEmpty
        ? 'Run with config/supabase.local.json compile-time defines.'
        : null,
  );
}
