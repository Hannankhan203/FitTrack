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
  'REDIRECT_URL': 'com.example.fittrack://auth-callback',
};

String _jsonConfiguration([Map<String, Object?> overrides = const {}]) =>
    jsonEncode({..._testFields, ...overrides});

void main() {
  test(
    'loads the existing four-field JSON schema once before initialization',
    () async {
      final bundle = _MemoryJsonBundle(_jsonConfiguration());
      final loader = SupabaseEnvironmentLoader(bundle: bundle);
      final firstLoad = loader.load();
      final secondLoad = loader.load();
      expect(identical(firstLoad, secondLoad), isTrue);

      final config = await firstLoad;
      expect(bundle.loadCount, 1);
      expect(config.url, _testFields['SUPABASE_URL']);
      expect(config.publishableKey, _testFields['SUPABASE_PUBLISHABLE_KEY']);
      expect(config.siteUrl, _testFields['SITE_URL']);
      expect(config.configuredAuthRedirectUri, _testFields['REDIRECT_URL']);
      expect(config.authRedirectUri, _testFields['REDIRECT_URL']);
      expect(config.configurationFailure, isNull);
      expect(config.isValid, isTrue);

      final startupBundle = _MemoryJsonBundle(_jsonConfiguration());
      final client = SupabaseClient(config.url, config.publishableKey);
      addTearDown(client.dispose);
      final initialized = await fittrack_startup.loadSupabaseForStartup(
        environmentLoader: SupabaseEnvironmentLoader(bundle: startupBundle),
        clientFactory: (received) async {
          expect(startupBundle.loadCount, 1);
          expect(received.url, config.url);
          expect(received.publishableKey, config.publishableKey);
          expect(received.siteUrl, config.siteUrl);
          expect(
            received.configuredAuthRedirectUri,
            config.configuredAuthRedirectUri,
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
    expect(config.validationIssues.join(' '), isNot(contains('REDIRECT_URL')));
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

  test('invalid Site URL and redirect URI are rejected', () async {
    final invalidSite = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        _jsonConfiguration({'SITE_URL': 'javascript://unsafe.example'}),
      ),
    ).load();
    expect(invalidSite.validationIssues.join(' '), contains('SITE_URL'));

    final invalidRedirect = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(
        _jsonConfiguration({'REDIRECT_URL': 'javascript://unsafe.example'}),
      ),
    ).load();
    expect(
      invalidRedirect.validationIssues.join(' '),
      contains('SUPABASE_AUTH_REDIRECT_URI'),
    );
  });

  test(
    'site and redirect URLs are both accepted as configured callbacks',
    () async {
      final config = await SupabaseEnvironmentLoader(
        bundle: _MemoryJsonBundle(_jsonConfiguration()),
      ).load();
      expect(
        config.recognizesAuthCallback(
          Uri.parse('https://fittrack-test.example/?code=auth-code'),
        ),
        isTrue,
      );
      expect(
        config.recognizesAuthCallback(
          Uri.parse('com.example.fittrack://auth-callback?code=auth-code'),
        ),
        isTrue,
      );
      expect(
        config.recognizesAuthCallback(
          Uri.parse('https://unrelated.example/?code=auth-code'),
        ),
        isFalse,
      );
    },
  );

  test('an unset redirect keeps the established fallback behavior', () async {
    final fields = Map<String, Object?>.of(_testFields)..remove('REDIRECT_URL');
    final config = await SupabaseEnvironmentLoader(
      bundle: _MemoryJsonBundle(jsonEncode(fields)),
    ).load();

    expect(config.isValid, isTrue);
    expect(config.authRedirectUri, 'com.example.fittrack://auth-callback');
    expect(config.configuredAuthRedirectUri, isNull);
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
