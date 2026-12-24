import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/app/auth_startup.dart';
import 'package:fittrack/core/config/supabase_config.dart';
import 'package:fittrack/core/config/supabase_environment_loader.dart';
import 'package:fittrack/core/errors/supabase_setup_error.dart';
import 'package:fittrack/core/services/supabase_initializer.dart';
import 'package:fittrack/features/auth/data/supabase_auth_repository.dart';
import 'package:fittrack/main.dart' as fittrack_startup;

const _testFields = <String, String>{
  'SUPABASE_URL': 'https://fittrack-test.supabase.co',
  'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
  'SITE_URL': 'https://fittrack-test.example',
  'WEB_AUTH_CALLBACK_URL': 'https://fittrack-test.example/auth/callback',
  'LOCAL_WEB_CALLBACK_URL': 'http://localhost:5000/auth/callback',
  'MOBILE_APP_CALLBACK_URL': 'com.example.fittrack://auth-callback',
  'AUTH_CALLBACK_MODE': 'pkce',
};

Map<String, String> _env([Map<String, String> overrides = const {}]) => {
  ..._testFields,
  ...overrides,
};

void main() {
  test('loads compile-time configuration once before initialization', () async {
    final loader = SupabaseEnvironmentLoader(
      environment: _env(),
      isWeb: false,
      isReleaseMode: false,
    );
    final firstLoad = loader.load();
    final secondLoad = loader.load();
    expect(identical(firstLoad, secondLoad), isTrue);

    final config = await firstLoad;
    expect(config.url, _testFields['SUPABASE_URL']);
    expect(config.publishableKey, _testFields['SUPABASE_PUBLISHABLE_KEY']);
    expect(config.siteUrl, _testFields['SITE_URL']);
    expect(config.webAuthCallbackUrl, _testFields['WEB_AUTH_CALLBACK_URL']);
    expect(config.localWebCallbackUrl, _testFields['LOCAL_WEB_CALLBACK_URL']);
    expect(config.mobileAppCallbackUrl, _testFields['MOBILE_APP_CALLBACK_URL']);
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

    final client = SupabaseClient(config.url, config.publishableKey);
    addTearDown(client.dispose);
    final initialized = await fittrack_startup.loadSupabaseForStartup(
      environmentLoader: SupabaseEnvironmentLoader(
        environment: _env(),
        isWeb: false,
        isReleaseMode: false,
      ),
      clientFactory: (received) async {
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

    expect(initialized.startup, isA<SupabaseInitializationSuccess>());
    expect(
      authRepositoryForStartup(initialized.startup),
      isA<SupabaseAuthRepository>(),
    );
  });

  test('default compile-time loader fails closed when defines are absent and never falls back to asset', () async {
    final config = await SupabaseEnvironmentLoader(
      isWeb: true,
      isReleaseMode: false,
    ).load();

    expect(config.isValid, isFalse);
    expect(config.validationIssues, contains('SUPABASE_URL is missing.'));
    expect(
      config.validationIssues,
      contains('SUPABASE_PUBLISHABLE_KEY is missing.'),
    );
    expect(config.validationIssues, contains('SITE_URL is missing.'));
    expect(config.resolvedSignupRedirectUri, isNull);
    expect(config.resolvedRecoveryRedirectUri, isNull);

    final result = await const SupabaseInitializer().initialize(config);
    expect(result, isA<SupabaseInitializationUnavailable>());
    expect(
      (result as SupabaseInitializationUnavailable).error.kind,
      SupabaseSetupErrorKind.missingUrl,
    );

    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, isNot(contains('config/supabase.local.json')));

    final loaderSource = File(
      'lib/core/config/supabase_environment_loader.dart',
    ).readAsStringSync();
    expect(loaderSource, isNot(contains('rootBundle')));
    expect(loaderSource, isNot(contains('AssetBundle')));
    expect(loaderSource, isNot(contains('config/supabase.local.json')));
    expect(loaderSource, contains('String.fromEnvironment'));
    expect(loaderSource, contains('bool.hasEnvironment'));
  });

  test(
    'legacy REDIRECT_URL field fails closed and cannot control resolution',
    () async {
      for (final legacyValue in const [
        'http://localhost:59999/auth/callback',
        '',
      ]) {
        final config = await SupabaseEnvironmentLoader(
          environment: {
            'SUPABASE_URL': _testFields['SUPABASE_URL']!,
            'SUPABASE_PUBLISHABLE_KEY':
                _testFields['SUPABASE_PUBLISHABLE_KEY']!,
            'SITE_URL': _testFields['SITE_URL']!,
            'REDIRECT_URL': legacyValue,
          },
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
      }
    },
  );

  test('missing fields name only the fields actually absent', () async {
    final config = await SupabaseEnvironmentLoader(
      environment: {'SUPABASE_URL': _testFields['SUPABASE_URL']!},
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

  test('handles absent optional callback values for Chrome dev and Android profiles', () async {
    final chromeDev = await SupabaseEnvironmentLoader(
      environment: {
        'SUPABASE_URL': _testFields['SUPABASE_URL']!,
        'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY']!,
        'SITE_URL': 'http://localhost:5000',
        'LOCAL_WEB_CALLBACK_URL': 'http://localhost:5000/auth/callback',
      },
      isWeb: true,
      isReleaseMode: false,
    ).load();

    expect(chromeDev.isValid, isTrue);
    expect(chromeDev.webAuthCallbackUrl, isEmpty);
    expect(chromeDev.mobileAppCallbackUrl, isEmpty);
    expect(chromeDev.authCallbackMode, 'pkce');
    expect(
      chromeDev.resolvedSignupRedirectUri,
      'http://localhost:5000/auth/callback',
    );
    expect(
      chromeDev.resolvedRecoveryRedirectUri,
      'http://localhost:5000/auth/callback',
    );

    final androidProfileWithoutOptionalWebCallbacks =
        await SupabaseEnvironmentLoader(
          environment: {
            'SUPABASE_URL': _testFields['SUPABASE_URL']!,
            'SUPABASE_PUBLISHABLE_KEY':
                _testFields['SUPABASE_PUBLISHABLE_KEY']!,
            'MOBILE_APP_CALLBACK_URL': 'com.example.fittrack://auth-callback',
            'AUTH_CALLBACK_MODE': 'pkce',
          },
          isWeb: false,
          isReleaseMode: true,
        ).load();

    expect(androidProfileWithoutOptionalWebCallbacks.siteUrl, isEmpty);
    expect(
      androidProfileWithoutOptionalWebCallbacks.localWebCallbackUrl,
      isEmpty,
    );
    expect(
      androidProfileWithoutOptionalWebCallbacks.webAuthCallbackUrl,
      isEmpty,
    );
    expect(
      androidProfileWithoutOptionalWebCallbacks.mobileAppCallbackUrl,
      'com.example.fittrack://auth-callback',
    );
    expect(androidProfileWithoutOptionalWebCallbacks.isValid, isTrue);
    expect(androidProfileWithoutOptionalWebCallbacks.validationIssues, isEmpty);
    expect(
      androidProfileWithoutOptionalWebCallbacks.resolvedSignupRedirectUri,
      'com.example.fittrack://auth-callback',
    );
    expect(
      androidProfileWithoutOptionalWebCallbacks.resolvedRecoveryRedirectUri,
      'com.example.fittrack://auth-callback',
    );
  });

  test('Android release environment fails closed on localhost SITE_URL, local web callback, invalid mode, or legacy REDIRECT_URL', () async {
    final localhostSite = await SupabaseEnvironmentLoader(
      environment: {
        'SUPABASE_URL': _testFields['SUPABASE_URL']!,
        'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY']!,
        'SITE_URL': 'http://localhost',
        'MOBILE_APP_CALLBACK_URL': 'com.example.fittrack://auth-callback',
        'AUTH_CALLBACK_MODE': 'pkce',
      },
      isWeb: false,
      isReleaseMode: true,
    ).load();
    expect(localhostSite.isValid, isFalse);
    expect(localhostSite.validationIssues, [
      'SITE_URL must be an absolute https URL.',
    ]);

    final withLocalWebCallback = await SupabaseEnvironmentLoader(
      environment: {
        'SUPABASE_URL': _testFields['SUPABASE_URL']!,
        'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY']!,
        'LOCAL_WEB_CALLBACK_URL': 'http://localhost:5000/auth/callback',
        'MOBILE_APP_CALLBACK_URL': 'com.example.fittrack://auth-callback',
        'AUTH_CALLBACK_MODE': 'pkce',
      },
      isWeb: false,
      isReleaseMode: true,
    ).load();
    expect(withLocalWebCallback.isValid, isFalse);
    expect(
      withLocalWebCallback.validationIssues,
      contains('LOCAL_WEB_CALLBACK_URL is not allowed in release builds.'),
    );
    expect(
      withLocalWebCallback.validationIssues,
      contains('SITE_URL is missing.'),
    );

    final nonPkceAndroidRelease = await SupabaseEnvironmentLoader(
      environment: {
        'SUPABASE_URL': _testFields['SUPABASE_URL']!,
        'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY']!,
        'MOBILE_APP_CALLBACK_URL': 'com.example.fittrack://auth-callback',
        'AUTH_CALLBACK_MODE': 'token_hash_recovery',
      },
      isWeb: false,
      isReleaseMode: true,
    ).load();
    expect(nonPkceAndroidRelease.isValid, isFalse);
    expect(nonPkceAndroidRelease.resolvedSignupRedirectUri, isNull);
    final initResult = await const SupabaseInitializer().initialize(
      nonPkceAndroidRelease,
    );
    expect(initResult, isA<SupabaseInitializationUnavailable>());
    expect(
      (initResult as SupabaseInitializationUnavailable).error.kind,
      SupabaseSetupErrorKind.invalidAuthRedirect,
    );

    final legacyRedirectAndroidRelease = await SupabaseEnvironmentLoader(
      environment: {
        'SUPABASE_URL': _testFields['SUPABASE_URL']!,
        'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY']!,
        'MOBILE_APP_CALLBACK_URL': 'com.example.fittrack://auth-callback',
        'REDIRECT_URL': 'com.example.fittrack://auth-callback',
      },
      isWeb: false,
      isReleaseMode: true,
    ).load();
    expect(legacyRedirectAndroidRelease.isValid, isFalse);
    expect(
      legacyRedirectAndroidRelease.configurationFailure,
      SupabaseConfigurationFailure.invalidSchema,
    );
  });

  test(
    'missing production web callback fails safely in release mode',
    () async {
      final config = await SupabaseEnvironmentLoader(
        environment: {
          'SUPABASE_URL': _testFields['SUPABASE_URL']!,
          'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY']!,
          'SITE_URL': _testFields['SITE_URL']!,
        },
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
    },
  );

  test('missing optional local dev callback on debug web requires a valid web callback', () async {
    final withProdWeb = await SupabaseEnvironmentLoader(
      environment: {
        'SUPABASE_URL': _testFields['SUPABASE_URL']!,
        'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY']!,
        'SITE_URL': _testFields['SITE_URL']!,
        'WEB_AUTH_CALLBACK_URL': _testFields['WEB_AUTH_CALLBACK_URL']!,
      },
      isWeb: true,
      isReleaseMode: false,
    ).load();

    expect(withProdWeb.isValid, isTrue);
    expect(
      withProdWeb.resolvedSignupRedirectUri,
      _testFields['WEB_AUTH_CALLBACK_URL'],
    );

    final withNeither = await SupabaseEnvironmentLoader(
      environment: {
        'SUPABASE_URL': _testFields['SUPABASE_URL']!,
        'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY']!,
        'SITE_URL': _testFields['SITE_URL']!,
      },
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

  test(
    'unsupported fields fail closed without exposing secret values',
    () async {
      const fakeSecret = 'sb_secret_fake_test_value_never_log';
      final unsupported = await SupabaseEnvironmentLoader(
        environment: _env({'SUPABASE_SECRET_KEY': fakeSecret}),
      ).load();

      expect(
        unsupported.configurationFailure,
        SupabaseConfigurationFailure.invalidSchema,
      );
      expect(unsupported.toString(), isNot(contains(fakeSecret)));
      expect(
        unsupported.validationIssues.join(' '),
        isNot(contains(fakeSecret)),
      );

      final result = await const SupabaseInitializer().initialize(unsupported);
      expect(result, isA<SupabaseInitializationUnavailable>());
      final error = (result as SupabaseInitializationUnavailable).error;
      expect(error.kind, SupabaseSetupErrorKind.invalidConfigurationSchema);
      expect(error.message, isNot(contains(fakeSecret)));
      expect(error.toString(), isNot(contains(fakeSecret)));
    },
  );

  test(
    'invalid URL and publishable key fail without exposing values',
    () async {
      final invalidUrl = await SupabaseEnvironmentLoader(
        environment: _env({'SUPABASE_URL': 'ftp://secret-host.example'}),
      ).load();
      expect(invalidUrl.validationIssues.join(' '), contains('SUPABASE_URL'));
      expect(
        invalidUrl.validationIssues.join(' '),
        isNot(contains('secret-host.example')),
      );

      const badKey = 'not-a-publishable-key-secret';
      final invalidKey = await SupabaseEnvironmentLoader(
        environment: _env({'SUPABASE_PUBLISHABLE_KEY': badKey}),
      ).load();
      expect(
        invalidKey.validationIssues.join(' '),
        contains('SUPABASE_PUBLISHABLE_KEY'),
      );
      expect(invalidKey.validationIssues.join(' '), isNot(contains(badKey)));

      final initResult = await const SupabaseInitializer().initialize(
        invalidKey,
      );
      expect(initResult, isA<SupabaseInitializationUnavailable>());
      expect(
        (initResult as SupabaseInitializationUnavailable).error.toString(),
        isNot(contains(badKey)),
      );
    },
  );

  test(
    'invalid Site URL and callback URIs are rejected with accurate key names',
    () async {
      final invalidSite = await SupabaseEnvironmentLoader(
        environment: _env({'SITE_URL': 'javascript://unsafe.example'}),
      ).load();
      expect(invalidSite.validationIssues.join(' '), contains('SITE_URL'));

      final invalidWeb = await SupabaseEnvironmentLoader(
        environment: _env({
          'WEB_AUTH_CALLBACK_URL': 'javascript://unsafe.example',
        }),
      ).load();
      expect(
        invalidWeb.validationIssues.join(' '),
        contains('WEB_AUTH_CALLBACK_URL'),
      );

      final invalidLocal = await SupabaseEnvironmentLoader(
        environment: _env({
          'LOCAL_WEB_CALLBACK_URL': 'http://remote.example/auth/callback',
        }),
        isWeb: true,
        isReleaseMode: false,
      ).load();
      expect(
        invalidLocal.validationIssues.join(' '),
        contains('LOCAL_WEB_CALLBACK_URL'),
      );

      final invalidMobile = await SupabaseEnvironmentLoader(
        environment: _env({'MOBILE_APP_CALLBACK_URL': 'evil://auth-callback'}),
        isWeb: false,
        isReleaseMode: false,
      ).load();
      expect(
        invalidMobile.validationIssues.join(' '),
        contains('MOBILE_APP_CALLBACK_URL'),
      );
    },
  );

  test(
    'debug web does not accept a stale loopback port from SITE_URL',
    () async {
      final config = await SupabaseEnvironmentLoader(
        environment: {
          'SUPABASE_URL': _testFields['SUPABASE_URL']!,
          'SUPABASE_PUBLISHABLE_KEY': _testFields['SUPABASE_PUBLISHABLE_KEY']!,
          'SITE_URL': 'http://localhost:5000',
          'LOCAL_WEB_CALLBACK_URL': 'http://localhost:5100/auth/callback',
        },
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
    },
  );

  test('tracked profile templates are redacted, separated, and gitignored for real profiles', () async {
    final chromeExample = Map<String, String>.from(
      jsonDecode(
        File('config/supabase.chrome.local.json.example').readAsStringSync(),
      ) as Map<String, dynamic>,
    );
    expect(chromeExample['SITE_URL'], 'http://localhost:5000');
    expect(
      chromeExample['LOCAL_WEB_CALLBACK_URL'],
      'http://localhost:5000/auth/callback',
    );
    expect(chromeExample['AUTH_CALLBACK_MODE'], 'pkce');
    expect(chromeExample.containsKey('REDIRECT_URL'), isFalse);

    final loadedChromePlaceholder = await SupabaseEnvironmentLoader(
      environment: chromeExample,
      isWeb: true,
      isReleaseMode: false,
    ).load();
    expect(loadedChromePlaceholder.isValid, isFalse);

    final androidExample = Map<String, String>.from(
      jsonDecode(
        File('config/supabase.android.release.json.example').readAsStringSync(),
      ) as Map<String, dynamic>,
    );
    expect(
      androidExample['MOBILE_APP_CALLBACK_URL'],
      'com.example.fittrack://auth-callback',
    );
    expect(androidExample['AUTH_CALLBACK_MODE'], 'pkce');
    expect(androidExample.containsKey('LOCAL_WEB_CALLBACK_URL'), isFalse);
    expect(androidExample.containsKey('WEB_AUTH_CALLBACK_URL'), isFalse);
    expect(androidExample.containsKey('REDIRECT_URL'), isFalse);
    expect(androidExample.containsKey('SITE_URL'), isFalse);

    final loadedAndroidPlaceholder = await SupabaseEnvironmentLoader(
      environment: androidExample,
      isWeb: false,
      isReleaseMode: true,
    ).load();
    expect(loadedAndroidPlaceholder.isValid, isFalse);

    final gitignore = File('.gitignore').readAsStringSync();
    expect(gitignore, contains('/config/supabase.chrome.local.json'));
    expect(gitignore, contains('/config/supabase.android.release.json'));
  });
}
