import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/core/config/supabase_config.dart';
import 'package:fittrack/core/errors/supabase_setup_error.dart';
import 'package:fittrack/core/services/secure_auth_storage.dart';
import 'package:fittrack/core/services/supabase_initializer.dart';
import 'package:fittrack/features/auth/domain/auth_callback.dart';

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

  test(
    'predicate blocks mismatched local port, token_hash, and duplicates',
    () {
      const config = SupabaseConfig(
        url: 'https://fittrack-example.supabase.co',
        publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
        siteUrl: 'http://localhost:5100',
        localWebCallbackUrl: 'http://localhost:5100/auth/callback',
        isWeb: true,
        isReleaseMode: false,
      );
      final seen = <AuthCallbackInspection>[];
      final predicate = SupabaseInitializer.buildDetectSessionInUriPredicate(
        config,
        onInspection: seen.add,
      );

      final mismatched = Uri.parse(
        'http://localhost:5200/auth/callback?code=mismatch',
      );
      final tokenHash = Uri.parse(
        'http://localhost:5100/auth/callback?token_hash=secret&type=recovery',
      );
      final validFirst = Uri.parse(
        'http://localhost:5100/auth/callback?type=signup&code=valid-1',
      );
      final validSecond = Uri.parse(
        'http://localhost:5100/auth/callback?type=signup&code=valid-2',
      );

      expect(predicate(mismatched), isFalse);
      expect(predicate(tokenHash), isFalse);
      expect(predicate(validFirst), isTrue);
      expect(predicate(validFirst), isFalse);
      expect(predicate(validSecond), isTrue);
      expect(seen.first.notice?.kind, AuthCallbackKind.localDevPortMismatch);
    },
  );

  test(
    'initialize surfaces port mismatch notice and cleanup URI without exchange',
    () async {
      const config = SupabaseConfig(
        url: 'https://fittrack-example.supabase.co',
        publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
        siteUrl: 'http://localhost:5100',
        localWebCallbackUrl: 'http://localhost:5100/auth/callback',
        isWeb: true,
        isReleaseMode: false,
      );
      final client = SupabaseClient(config.url, config.publishableKey);
      addTearDown(client.dispose);
      final incoming = Uri.parse(
        'http://localhost:5200/auth/callback?code=must-clean',
      );

      final result = await initializer.initialize(
        config,
        clientFactory: (_) async => client,
        readInitialUri: () => incoming,
      );

      expect(result, isA<SupabaseInitializationSuccess>());
      final success = result as SupabaseInitializationSuccess;
      expect(
        success.initialCallbackNotice?.kind,
        AuthCallbackKind.localDevPortMismatch,
      );
      expect(success.initialCallbackUri, incoming);
    },
  );

  test('buildAuthClientOptions explicitly configures PKCE flow, secure storage, and callback predicate', () {
    const androidReleaseConfig = SupabaseConfig(
      url: 'https://fittrack-staging.supabase.co',
      publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
      requireSiteUrl: true,
      mobileAppCallbackUrl: SupabaseConfig.authCallbackRedirectUri,
      authCallbackMode: 'pkce',
      isWeb: false,
      isReleaseMode: true,
    );
    final storage = SecureSupabaseAuthStorage(
      sessionKey: 'sb-fittrack-auth-token',
    );

    final options = SupabaseInitializer.buildAuthClientOptions(
      androidReleaseConfig,
      localStorage: storage,
      pkceAsyncStorage: storage,
    );

    expect(options.authFlowType, AuthFlowType.pkce);
    expect(options.localStorage, same(storage));
    expect(options.pkceAsyncStorage, same(storage));
    final predicate = options.detectSessionInUriPredicate;
    expect(predicate, isNotNull);
    final validNativeCallback = Uri.parse(
      'com.example.fittrack://auth-callback?code=pkce-code-1',
    );
    expect(predicate!(validNativeCallback), isTrue);
    // Bounded duplicate suppression prevents re-exchanging the same callback.
    expect(predicate(validNativeCallback), isFalse);
    expect(
      predicate(
        Uri.parse(
          'com.example.fittrack://auth-callback?token_hash=secret&type=recovery',
        ),
      ),
      isFalse,
    );
  });
}
