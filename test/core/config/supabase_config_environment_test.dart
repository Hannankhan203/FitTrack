import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/app/auth_startup.dart';
import 'package:fittrack/core/config/supabase_config.dart';
import 'package:fittrack/core/config/supabase_environment_loader.dart';
import 'package:fittrack/core/errors/supabase_setup_error.dart';
import 'package:fittrack/core/services/supabase_initializer.dart';
import 'package:fittrack/features/auth/data/supabase_auth_repository.dart';
import 'package:fittrack/main.dart' as fittrack_startup;

const _testFields = <String, Object?>{
  'SUPABASE_URL': 'https://fittrack-test.supabase.co',
  'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
  'SITE_URL': 'https://fittrack-test.example',
  'WEB_AUTH_CALLBACK_URL': 'https://fittrack-test.example/auth/callback',
  'LOCAL_WEB_CALLBACK_URL': 'http://localhost:5000/auth/callback',
  'MOBILE_APP_CALLBACK_URL': 'com.example.fittrack://auth-callback',
  'AUTH_CALLBACK_MODE': 'pkce',
};

String _jsonConfiguration([Map<String, Object?> overrides = const {}]) =>
    jsonEncode({..._testFields, ...overrides});

void main() {
  test(
    'loads the new JSON schema once before initialization',
    () async {
      final bundle = _MemoryJsonBundle(_jsonConfiguration());
      final loader = SupabaseEnvironmentLoader(
        bundle: bundle,
        isWeb: false,
        isReleaseMode: false,
      );
      final firstLoad = loader.load();
      final secondLoad = loader.load();
      expect(identical(firstLoad, secondLoad), isTrue);

      final config = await firstLoad;
      expect(bundle.loadCount, 1);
      expect(config.url, _testFields['SUPABASE_URL']);
      expect(config.publishableKey, _testFields['SUPABASE_PUBLISHABLE_KEY']);
      expect(config.siteUrl, _testFields['SITE_URL']);
      expect(config.webAuthCallbackUrl, _testFields['WEB_AUTH_CALLBACK_URL']);
      expect(config.localWebCallbackUrl, _testFields['LOCAL_WEB_CALLBACK_URL']);
      expect(
        config.mobileAppCallbackUrl,
        _testFields['MOBILE_APP_CALLBACK_URL'],
      );
      expect(config.authCallbackMode, 'pkce');
      expect(
        config.resolvedSignupRedirectUri,
        _testFields['MOBILE_APP_CALLBACK_URL'],
      );
      expect(
        config.resolvedRecoveryRedirectUri,
        _testFields['MOBILE_APP_CALLBACK_URL'],
      );
      expect(config.configurationFailure, isNull);
      expect(config.isValid, isTrue);

      final startupBundle = _MemoryJsonBundle(_jsonConfiguration());
      final client = SupabaseClient(config.url, config.publishableKey);
      addTearDown(client.dispose);
      final initialized = await fittrack_startup.loadSupabaseForStartup(
        environmentLoader: SupabaseEnvironmentLoader(
          bundle: startupBundle,
          isWeb: false,
          isReleaseMode: false,
        ),
        clientFactory: (received) async {
          expect(startupBundle.loadCount, 1);
          expect(received.url, config.url);
          expect(received.publishableKey, config.publishableKey);
          expect(received.siteUrl, config.siteUrl);
          expect(
            received.resolvedSignupRedirectUri,
            config.resolvedSignupRedirectUri,
          );
          return client;
        },
      );

      expect(startupBundle.loadCount, 1);
      expect(initialized.startup, isA<SupabaseInitializationSuccess>());
      expect(
        authRepositoryForStartup(initialized.startup),
        isA<SupabaseAuthRepository>(),
      );
    },
  );

  test('legacy REDIRECT_URL field fails closed and cannot control resolution', () async {
    final config = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        jsonEncode({
          'SUPABASE_URL': _testFields['SUPABASE_URL'],
          'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY'],
          'SITE_URL': _testFields['SITE_URL'],
          'REDIRECT_URL': 'http://localhost:59999/auth/callback',
        }),
      ),
      isWeb: true,
      isReleaseMode: false,
    ).load();

    expect(
      config.configurationFailure,
      SupabaseConfigurationFailure.invalidSchema,
    );
    expect(config.hasLegacyRedirectField, isTrue);
    expect(config.validationIssues.single, contains('REDIRECT_URL'));
    expect(config.validationIssues.single, isNot(contains('59999')));
    expect(config.resolvedSignupRedirectUri, isNull);
    expect(config.resolvedRecoveryRedirectUri, isNull);
  });

  test('missing JSON asset reports a distinct sanitized failure', () async {
    final config = await SupabaseEnvironmentLoader(
      bundle: _UnavailableJsonBundle(),
    ).load();

    expect(
      config.configurationFailure,
      SupabaseConfigurationFailure.assetUnavailable,
    );
    final result = await const SupabaseInitializer().initialize(config);
    expect(result, isA<SupabaseInitializationUnavailable>());
    final error = (result as SupabaseInitializationUnavailable).error;
    expect(error.kind, SupabaseSetupErrorKind.configurationAssetUnavailable);
    expect(error.message, contains(SupabaseEnvironmentLoader.assetPath));
    expect(error.message, isNot(contains('private path')));
  });

  test('malformed JSON has a distinct sanitized failure', () async {
    final config = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle('{ "SUPABASE_URL": '),
    ).load();

    expect(
      config.configurationFailure,
      SupabaseConfigurationFailure.malformedJson,
    );
    expect(config.validationIssues, hasLength(1));
    final result = await const SupabaseInitializer().initialize(config);
    expect(
      (result as SupabaseInitializationUnavailable).error.kind,
      SupabaseSetupErrorKind.malformedConfigurationJson,
    );
    expect(
      config.validationIssues.join(' '),
      isNot(contains('SUPABASE_PUBLISHABLE_KEY is missing')),
    );
  });

  test('missing fields name only the fields actually absent', () async {
    final config = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        jsonEncode({'SUPABASE_URL': _testFields['SUPABASE_URL']}),
      ),
      isWeb: false,
      isReleaseMode: false,
    ).load();

    expect(config.configurationFailure, isNull);
    expect(
      config.validationIssues,
      contains('SUPABASE_PUBLISHABLE_KEY is missing.'),
    );
    expect(config.validationIssues, contains('SITE_URL is missing.'));
    expect(
      config.validationIssues,
      isNot(contains('SUPABASE_URL is missing.')),
    );
  });

  test('missing production web callback fails safely in release mode', () async {
    final config = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        jsonEncode({
          'SUPABASE_URL': _testFields['SUPABASE_URL'],
          'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY'],
          'SITE_URL': _testFields['SITE_URL'],
        }),
      ),
      isWeb: true,
      isReleaseMode: true,
    ).load();

    expect(config.isValid, isFalse);
    expect(
      config.validationIssues,
      contains('WEB_AUTH_CALLBACK_URL is missing.'),
    );
    expect(config.resolvedSignupRedirectUri, isNull);
    expect(config.resolvedRecoveryRedirectUri, isNull);
    final result = await const SupabaseInitializer().initialize(config);
    expect(
      (result as SupabaseInitializationUnavailable).error.kind,
      SupabaseSetupErrorKind.invalidAuthRedirect,
    );
  });

  test('missing optional local dev callback on debug web requires a valid web callback', () async {
    final withProdWeb = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        jsonEncode({
          'SUPABASE_URL': _testFields['SUPABASE_URL'],
          'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY'],
          'SITE_URL': _testFields['SITE_URL'],
          'WEB_AUTH_CALLBACK_URL': _testFields['WEB_AUTH_CALLBACK_URL'],
        }),
      ),
      isWeb: true,
      isReleaseMode: false,
    ).load();

    expect(withProdWeb.isValid, isTrue);
    expect(
      withProdWeb.resolvedSignupRedirectUri,
      _testFields['WEB_AUTH_CALLBACK_URL'],
    );

    final withNeither = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        jsonEncode({
          'SUPABASE_URL': _testFields['SUPABASE_URL'],
          'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY'],
          'SITE_URL': _testFields['SITE_URL'],
        }),
      ),
      isWeb: true,
      isReleaseMode: false,
    ).load();

    expect(withNeither.isValid, isFalse);
    expect(
      withNeither.validationIssues,
      contains('LOCAL_WEB_CALLBACK_URL or WEB_AUTH_CALLBACK_URL is missing.'),
    );
    expect(withNeither.resolvedSignupRedirectUri, isNull);
  });

  test('unsupported fields and non-string field types fail closed', () async {
    final unsupported = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        jsonEncode({..._testFields, 'SUPABASE_SECRET_KEY': 'fake-test-value'}),
      ),
    ).load();
    expect(
      unsupported.configurationFailure,
      SupabaseConfigurationFailure.invalidSchema,
    );
    expect(unsupported.toString(), isNot(contains('fake-test-value')));

    final wrongType = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(_jsonConfiguration({'SITE_URL': 42})),
    ).load();
    expect(
      wrongType.configurationFailure,
      SupabaseConfigurationFailure.invalidSchema,
    );
  });

  test('invalid URL and publishable key fail their own validations', () async {
    final invalidUrl = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        _jsonConfiguration({'SUPABASE_URL': 'ftp://invalid.example'}),
      ),
    ).load();
    expect(invalidUrl.validationIssues.join(' '), contains('SUPABASE_URL'));

    final invalidKey = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        _jsonConfiguration({
          'SUPABASE_PUBLISHABLE_KEY': 'not-a-publishable-key',
        }),
      ),
    ).load();
    expect(
      invalidKey.validationIssues.join(' '),
      contains('SUPABASE_PUBLISHABLE_KEY'),
    );
  });

  test('invalid Site URL and callback URIs are rejected with accurate key names', () async {
    final invalidSite = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        _jsonConfiguration({'SITE_URL': 'javascript://unsafe.example'}),
      ),
    ).load();
    expect(invalidSite.validationIssues.join(' '), contains('SITE_URL'));

    final invalidWeb = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        _jsonConfiguration({'WEB_AUTH_CALLBACK_URL': 'javascript://unsafe.example'}),
      ),
    ).load();
    expect(
      invalidWeb.validationIssues.join(' '),
      contains('WEB_AUTH_CALLBACK_URL'),
    );

    final invalidLocal = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        _jsonConfiguration({'LOCAL_WEB_CALLBACK_URL': 'http://remote.example/auth/callback'}),
      ),
      isWeb: true,
      isReleaseMode: false,
    ).load();
    expect(
      invalidLocal.validationIssues.join(' '),
      contains('LOCAL_WEB_CALLBACK_URL'),
    );

    final invalidMobile = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        _jsonConfiguration({'MOBILE_APP_CALLBACK_URL': 'evil://auth-callback'}),
      ),
      isWeb: false,
      isReleaseMode: false,
    ).load();
    expect(
      invalidMobile.validationIssues.join(' '),
      contains('MOBILE_APP_CALLBACK_URL'),
    );
  });

  test('debug web does not accept a stale loopback port from SITE_URL', () async {
    final config = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        jsonEncode({
          'SUPABASE_URL': _testFields['SUPABASE_URL'],
          'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY'],
          'SITE_URL': 'http://localhost:5000',
          'LOCAL_WEB_CALLBACK_URL': 'http://localhost:5100/auth/callback',
        }),
      ),
      isWeb: true,
      isReleaseMode: false,
    ).load();

    expect(config.isValid, isTrue);
    expect(
      config.recognizesAuthCallback(
        Uri.parse('http://localhost:5100/auth/callback?code=ok'),
      ),
      isTrue,
    );
    expect(
      config.recognizesAuthCallback(
        Uri.parse('http://localhost:5000/?code=stale-port'),
      ),
      isFalse,
    );
  });
}

class _MemoryJsonBundle extends CachingAssetBundle {
  _MemoryJsonBundle(this.source);

  final String source;
  int loadCount = 0;

  @override
  Future<ByteData> load(String key) async {
    expect(key, SupabaseEnvironmentLoader.assetPath);
    loadCount++;
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(source)));
  }
}

class _UnavailableJsonBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) =>
      Future<ByteData>.error(StateError('private path detail'));
}
