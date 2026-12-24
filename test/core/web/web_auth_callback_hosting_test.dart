import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/config/supabase_config.dart';
import 'package:fittrack/features/auth/domain/auth_callback.dart';

void main() {
  final fallbackFile = File('web/auth-callback-fallback.html');
  final indexFile = File('web/index.html');

  test('static callback fallback exists without shadowing /auth/callback', () {
    expect(fallbackFile.existsSync(), isTrue);
    expect(File('web/auth/callback/index.html').existsSync(), isFalse);
  });

  test('no conflicting hosting provider configs are checked in unapproved', () {
    const providerConfigs = [
      'firebase.json',
      '.firebaserc',
      'vercel.json',
      'netlify.toml',
      'wrangler.toml',
      'web/_redirects',
    ];
    for (final path in providerConfigs) {
      expect(File(path).existsSync(), isFalse, reason: 'Unexpected $path');
    }
  });

  test(
    'static fallback is self-contained, cautious, responsive, and secret-free',
    () {
      final html = fallbackFile.readAsStringSync();
      final lower = html.toLowerCase();

      // Security boundaries: no scripts, no token parsing, no Supabase creds.
      expect(lower, isNot(contains('<script')));
      expect(lower, isNot(contains('window.location')));
      expect(lower, isNot(contains('supabase')));
      expect(lower, isNot(contains('sb_publishable_')));
      expect(lower, isNot(contains('verifyotp')));
      expect(lower, isNot(contains('token_hash')));
      expect(html, contains('name="referrer" content="no-referrer"'));
      expect(html, contains('name="robots" content="noindex,nofollow"'));
      expect(html, contains('http-equiv="Content-Security-Policy"'));
      expect(html, contains("default-src 'none'"));

      // Responsive, accessible cross-device guidance without false claims.
      expect(html, contains('name="viewport"'));
      expect(html, contains('prefers-color-scheme: dark'));
      expect(html, contains('@media (max-width: 360px)'));
      expect(html, contains('<main'));
      expect(html, contains('href="/"'));
      expect(
        html,
        contains('cannot confirm whether your email address has been verified'),
      );
      expect(html, contains('different device or browser'));
      expect(lower, isNot(contains('email has been verified')));
      expect(lower, isNot(contains('verification succeeded')));
      expect(lower, isNot(contains('you are now signed in')));
    },
  );

  test(
    'web/index.html preserves Flutter bootstrap and adds noscript fallback',
    () {
      final html = indexFile.readAsStringSync();

      expect(html, contains(r'<base href="$FLUTTER_BASE_HREF">'));
      expect(
        html,
        contains('<script src="flutter_bootstrap.js" async></script>'),
      );
      expect(html, contains('<noscript>'));
      expect(html, contains('href="/auth-callback-fallback.html"'));
      expect(html, contains('href="/"'));
    },
  );

  test('Prompt 03/04 callback path, PKCE mode, and hash route cleanup remain intact', () {
    expect(SupabaseConfig.authCallbackPath, '/auth/callback');
    expect(SupabaseConfig.defaultAuthCallbackMode, 'pkce');

    const config = SupabaseConfig(
      url: 'https://fittrack-example.supabase.co',
      publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
      siteUrl: 'https://fittrack-test.example',
      webAuthCallbackUrl: 'https://fittrack-test.example/auth/callback',
      isWeb: true,
      isReleaseMode: true,
    );

    final directRefresh = AuthCallbackClassifier.inspectIncomingCallback(
      Uri.parse('https://fittrack-test.example/auth/callback'),
      config,
    );
    expect(directRefresh.recognized, isFalse);
    expect(directRefresh.shouldAllowSdkExchange, isFalse);

    final hashRoute = scrubAuthCallbackUri(
      Uri.parse('https://fittrack-test.example/#/settings?tab=security'),
    );
    expect(hashRoute, isNull);

    final crossDevice = AuthCallbackNotice.fromKind(
      AuthCallbackKind.emailVerificationCrossDevice,
    );
    expect(crossDevice.isSuccess, isFalse);
    expect(crossDevice.message, isNot(contains('has been verified')));

    final tokenHash = AuthCallbackClassifier.inspectIncomingCallback(
      Uri.parse(
        'https://fittrack-test.example/auth/callback?token_hash=secret&type=recovery',
      ),
      config,
    );
    expect(tokenHash.shouldAllowSdkExchange, isFalse);
    expect(tokenHash.notice?.kind, AuthCallbackKind.recoveryInvalid);
  });
}
