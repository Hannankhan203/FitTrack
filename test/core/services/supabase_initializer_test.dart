import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/core/config/supabase_config.dart';
import 'package:fittrack/core/errors/supabase_setup_error.dart';
import 'package:fittrack/core/services/supabase_initializer.dart';

void main() {
  const initializer = SupabaseInitializer();

  test(
    'missing configuration returns a typed safe result without initializing',
    () async {
      var factoryCalled = false;
      const config = SupabaseConfig(url: '', publishableKey: '');

      final result = await initializer.initialize(
        config,
        clientFactory: (_) async {
          factoryCalled = true;
          throw StateError('The client must not be initialized.');
        },
      );

      expect(factoryCalled, isFalse);
      expect(result, isA<SupabaseInitializationUnavailable>());
      final failure = result as SupabaseInitializationUnavailable;
      expect(failure.error.kind, SupabaseSetupErrorKind.missingConfiguration);
      expect(failure.error.message, contains('SUPABASE_URL'));
    },
  );

  test(
    'valid settings use the injected factory without a network connection',
    () async {
      const config = SupabaseConfig(
        url: 'https://fittrack-example.supabase.co',
        publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
      );
      final client = SupabaseClient(config.url, config.publishableKey);
      addTearDown(client.dispose);
      SupabaseConfig? receivedConfig;

      final result = await initializer.initialize(
        config,
        clientFactory: (value) async {
          receivedConfig = value;
          return client;
        },
      );

      expect(receivedConfig, same(config));
      expect(result, isA<SupabaseInitializationSuccess>());
      expect((result as SupabaseInitializationSuccess).client, same(client));
    },
  );

  test(
    'initialization errors are sanitized before returning to the app',
    () async {
      const config = SupabaseConfig(
        url: 'https://fittrack-example.supabase.co',
        publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
      );

      final result = await initializer.initialize(
        config,
        clientFactory: (_) async => throw Exception('sensitive SDK detail'),
      );

      expect(result, isA<SupabaseInitializationUnavailable>());
      final failure = result as SupabaseInitializationUnavailable;
      expect(failure.error.kind, SupabaseSetupErrorKind.initializationFailed);
      expect(failure.error.message, isNot(contains('sensitive SDK detail')));
      expect(failure.error.message, isNot(contains(config.publishableKey)));
    },
  );
}
