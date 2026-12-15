import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/app/auth_startup.dart';
import 'package:fittrack/core/config/supabase_environment_loader.dart';
import 'package:fittrack/core/services/supabase_initializer.dart';
import 'package:fittrack/features/auth/data/supabase_auth_repository.dart';
import 'package:fittrack/main.dart' as fittrack_startup;

const _testEnv = '''
SUPABASE_URL="https://fittrack-test.supabase.co"
SUPABASE_PUBLISHABLE_KEY="sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb"
SITE_URL="https://fittrack-test.example"
REDIRECT_URL="com.example.fittrack://auth-callback"
''';

void main() {
  test(
    'loads all four variables once before Supabase initialization',
    () async {
      final bundle = _MemoryEnvBundle(_testEnv);
      final loader = SupabaseEnvironmentLoader(bundle: bundle);
      final firstLoad = loader.load();
      final secondLoad = loader.load();
      expect(identical(firstLoad, secondLoad), isTrue);

      final config = await firstLoad;
      expect(bundle.loadCount, 1);
      expect(config.url, 'https://fittrack-test.supabase.co');
      expect(
        config.publishableKey,
        'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
      );
      expect(config.siteUrl, 'https://fittrack-test.example');
      expect(
        config.configuredAuthRedirectUri,
        'com.example.fittrack://auth-callback',
      );
      expect(config.authRedirectUri, 'com.example.fittrack://auth-callback');
      expect(config.isValid, isTrue);

      final startupBundle = _MemoryEnvBundle(_testEnv);
      final client = SupabaseClient(config.url, config.publishableKey);
      addTearDown(client.dispose);
      final initialized = await fittrack_startup.loadSupabaseForStartup(
        environmentLoader: SupabaseEnvironmentLoader(bundle: startupBundle),
        clientFactory: (received) async {
          expect(startupBundle.loadCount, 1);
          expect(received.url, 'https://fittrack-test.supabase.co');
          expect(received.siteUrl, config.siteUrl);
          expect(
            received.configuredAuthRedirectUri,
            config.configuredAuthRedirectUri,
          );
          return client;
        },
      );

      expect(startupBundle.loadCount, 1);
      final startup = initialized.startup;
      expect(initialized.config.siteUrl, config.siteUrl);
      expect(startup, isA<SupabaseInitializationSuccess>());
      expect(authRepositoryForStartup(startup), isA<SupabaseAuthRepository>());
    },
  );

  test(
    'site and redirect URLs are both accepted as configured callbacks',
    () async {
      final config = await SupabaseEnvironmentLoader(
        bundle: _MemoryEnvBundle(_testEnv),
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

  test(
    'missing and malformed environment configuration fails closed',
    () async {
      final missing = await SupabaseEnvironmentLoader(
        bundle: _MemoryEnvBundle(
          'SUPABASE_URL=https://fittrack-test.supabase.co',
        ),
      ).load();
      expect(missing.isValid, isFalse);
      expect(
        missing.validationIssues.join(' '),
        contains('SUPABASE_PUBLISHABLE_KEY'),
      );
      expect(missing.validationIssues.join(' '), contains('SITE_URL'));

      final malformed = await SupabaseEnvironmentLoader(
        bundle: _MemoryEnvBundle('UNSAFE_SERVER_KEY=do-not-bundle'),
      ).load();
      expect(malformed.isValid, isFalse);
      expect(malformed.environmentLoadFailed, isTrue);
      expect(malformed.toString(), isNot(contains('do-not-bundle')));

      var initialized = false;
      final result = await const SupabaseInitializer().initialize(
        malformed,
        clientFactory: (_) async {
          initialized = true;
          throw StateError('must not initialize');
        },
      );
      expect(initialized, isFalse);
      expect(result, isA<SupabaseInitializationUnavailable>());
      expect(
        (result as SupabaseInitializationUnavailable).error.message,
        isNot(contains('do-not-bundle')),
      );
    },
  );

  test('invalid redirect does not become a configured callback', () async {
    final config = await SupabaseEnvironmentLoader(
      bundle: _MemoryEnvBundle(
        _testEnv.replaceFirst(
          'com.example.fittrack://auth-callback',
          'javascript://unsafe.example/callback',
        ),
      ),
    ).load();
    expect(config.isValid, isFalse);
    expect(
      config.validationIssues.join(' '),
      contains('SUPABASE_AUTH_REDIRECT_URI'),
    );
  });

  test(
    'an unset REDIRECT_URL preserves the registered callback fallback',
    () async {
      final config = await SupabaseEnvironmentLoader(
        bundle: _MemoryEnvBundle('''
SUPABASE_URL=https://fittrack-test.supabase.co
SUPABASE_PUBLISHABLE_KEY=sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb
SITE_URL=https://fittrack-test.example
'''),
      ).load();

      expect(config.isValid, isTrue);
      expect(config.authRedirectUri, 'com.example.fittrack://auth-callback');
      expect(config.configuredAuthRedirectUri, isNull);
    },
  );
}

class _MemoryEnvBundle extends CachingAssetBundle {
  _MemoryEnvBundle(this.source);
  final String source;
  int loadCount = 0;

  @override
  Future<ByteData> load(String key) async {
    expect(key, SupabaseEnvironmentLoader.assetPath);
    loadCount++;
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(source)));
  }
}
