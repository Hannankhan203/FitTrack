import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/core/config/supabase_config.dart';
import 'package:fittrack/core/errors/supabase_setup_error.dart';
import 'package:fittrack/core/services/secure_auth_storage.dart';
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
      expect(failure.error.kind, SupabaseSetupErrorKind.missingUrl);
      expect(failure.error.message, contains('SUPABASE_URL'));
      expect(failure.error.toString(), contains('missingUrl'));
    },
  );

  test(
    'invalid publishable key reports its sanitized validation reason',
    () async {
      const invalidKey = 'sb_publishable_REPLACE_WITH_A_REAL_KEY';
      const config = SupabaseConfig(
        url: 'https://fittrack-example.supabase.co',
        publishableKey: invalidKey,
      );

      final result = await initializer.initialize(config);

      expect(result, isA<SupabaseInitializationUnavailable>());
      final failure = result as SupabaseInitializationUnavailable;
      expect(failure.error.kind, SupabaseSetupErrorKind.invalidPublishableKey);
      expect(failure.error.message, contains('SUPABASE_PUBLISHABLE_KEY'));
      expect(failure.error.toString(), contains('invalidPublishableKey'));
      expect(failure.error.toString(), isNot(contains(invalidKey)));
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
        clientFactory: (_) async => throw StateError('sensitive SDK detail'),
      );

      expect(result, isA<SupabaseInitializationUnavailable>());
      final failure = result as SupabaseInitializationUnavailable;
      expect(failure.error.kind, SupabaseSetupErrorKind.initializationFailed);
      expect(failure.error.message, isNot(contains('sensitive SDK detail')));
      expect(failure.error.message, isNot(contains(config.publishableKey)));
      expect(failure.error.toString(), contains('initializationFailed'));
      expect(failure.error.toString(), isNot(contains('sensitive SDK detail')));
      expect(failure.error.diagnosticCode, 'StateError');
    },
  );

  test(
    'invalid SITE_URL has a distinct sanitized configuration category',
    () async {
      const config = SupabaseConfig(
        url: 'https://fittrack-example.supabase.co',
        publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
        siteUrl: 'javascript://unsafe.example',
        requireSiteUrl: true,
      );
      var factoryCalled = false;

      final result = await initializer.initialize(
        config,
        clientFactory: (_) async {
          factoryCalled = true;
          throw StateError('must not initialize');
        },
      );

      expect(factoryCalled, isFalse);
      expect(result, isA<SupabaseInitializationUnavailable>());
      final error = (result as SupabaseInitializationUnavailable).error;
      expect(error.kind, SupabaseSetupErrorKind.invalidSiteUrl);
      expect(error.message, contains('SITE_URL'));
      expect(error.message, isNot(contains('unsafe.example')));
    },
  );

  test('auth storage failures have a safe distinct category', () async {
    const config = SupabaseConfig(
      url: 'https://fittrack-example.supabase.co',
      publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
    );

    final result = await initializer.initialize(
      config,
      clientFactory: (_) async =>
          throw const SecureAuthStorageInitializationException('StateError'),
    );

    expect(result, isA<SupabaseInitializationUnavailable>());
    final error = (result as SupabaseInitializationUnavailable).error;
    expect(
      error.kind,
      SupabaseSetupErrorKind.secureStorageInitializationFailed,
    );
    expect(error.diagnosticCode, 'StateError');
    expect(error.message, isNot(contains('credential')));
  });
}
