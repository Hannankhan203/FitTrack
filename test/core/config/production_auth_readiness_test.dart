import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/config/supabase_config.dart';

void main() {
  test(
    'Android manifest preserves hardened custom-scheme auth callback baseline',
    () {
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();

      expect(manifest, contains('android:allowBackup="false"'));
      expect(manifest, contains('android:exported="true"'));
      expect(manifest, contains('android:launchMode="singleTop"'));
      expect(manifest, isNot(contains('android:usesCleartextTraffic="true"')));
      expect(manifest, isNot(contains('autoVerify="true"')));

      expect(manifest, contains('android.intent.action.VIEW'));
      expect(manifest, contains('android.intent.category.DEFAULT'));
      expect(manifest, contains('android.intent.category.BROWSABLE'));
      expect(
        manifest,
        contains('android:scheme="${SupabaseConfig.authCallbackScheme}"'),
      );
      expect(
        manifest,
        contains('android:host="${SupabaseConfig.authCallbackHost}"'),
      );
    },
  );

  test(
    'Android Gradle release build fails closed without debug signing fallback',
    () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();

      expect(gradle, contains('hasReleaseSigning && releaseKeystoreExists'));
      expect(gradle, contains('throw GradleException('));
      expect(gradle, contains('Refusing to fall back to debug signing.'));
    },
  );

  test('iOS URL scheme stays aligned with Dart config without unapproved entitlements', () {
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

    expect(
      infoPlist,
      contains('<string>${SupabaseConfig.authCallbackScheme}</string>'),
    );

    final entitlementsFiles = Directory('ios/Runner')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.entitlements'))
        .toList();
    expect(entitlementsFiles, isEmpty);
  });

  test('no fabricated well-known domain verification files or local auth overrides exist', () {
    expect(File('web/.well-known/assetlinks.json').existsSync(), isFalse);
    expect(
      File('web/.well-known/apple-app-site-association').existsSync(),
      isFalse,
    );

    final supabaseToml = File('supabase/config.toml').readAsStringSync();
    expect(supabaseToml.toLowerCase(), isNot(contains('localhost')));
    expect(supabaseToml.toLowerCase(), isNot(contains('site_url')));
    expect(
      supabaseToml.toLowerCase(),
      isNot(contains('additional_redirect_urls')),
    );
  });

  test('release auth config rejects loopback, arbitrary schemes, and non-PKCE modes', () {
    const validKey = 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb';

    const releaseWithLocalWeb = SupabaseConfig(
      url: 'https://fittrack-example.supabase.co',
      publishableKey: validKey,
      siteUrl: 'https://fittrack-test.example',
      requireSiteUrl: true,
      webAuthCallbackUrl: 'https://fittrack-test.example/auth/callback',
      localWebCallbackUrl: 'http://localhost:3000/auth/callback',
      isWeb: true,
      isReleaseMode: true,
    );
    expect(releaseWithLocalWeb.isValid, isFalse);
    expect(
      releaseWithLocalWeb.validationIssues,
      contains('LOCAL_WEB_CALLBACK_URL is not allowed in release builds.'),
    );

    const releaseWebWithMobileOnly = SupabaseConfig(
      url: 'https://fittrack-example.supabase.co',
      publishableKey: validKey,
      siteUrl: 'https://fittrack-test.example',
      requireSiteUrl: true,
      mobileAppCallbackUrl: SupabaseConfig.authCallbackRedirectUri,
      isWeb: true,
      isReleaseMode: true,
    );
    expect(releaseWebWithMobileOnly.isValid, isFalse);
    expect(releaseWebWithMobileOnly.resolveAuthRedirectUri(), isNull);

    expect(
      SupabaseConfig.isValidMobileAppCallbackUri('otherapp://auth-callback'),
      isFalse,
    );

    const nonPkceConfig = SupabaseConfig(
      url: 'https://fittrack-example.supabase.co',
      publishableKey: validKey,
      siteUrl: 'https://fittrack-test.example',
      requireSiteUrl: true,
      webAuthCallbackUrl: 'https://fittrack-test.example/auth/callback',
      authCallbackMode: 'token_hash_recovery',
      isWeb: true,
      isReleaseMode: true,
    );
    expect(nonPkceConfig.isValid, isFalse);
    expect(nonPkceConfig.resolveAuthRedirectUri(), isNull);
    expect(nonPkceConfig.toString(), 'SupabaseConfig(<redacted>)');
  });
}
