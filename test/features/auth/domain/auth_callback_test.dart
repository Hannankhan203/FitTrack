import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/core/config/supabase_config.dart';
import 'package:fittrack/core/services/auth_callback_url_cleaner.dart';
import 'package:fittrack/features/auth/domain/auth_callback.dart';

void main() {
  const localWebConfig = SupabaseConfig(
    url: 'https://fittrack-example.supabase.co',
    publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
    siteUrl: 'http://localhost:5100',
    localWebCallbackUrl: 'http://localhost:5100/auth/callback',
    isWeb: true,
    isReleaseMode: false,
  );

  const productionWebConfig = SupabaseConfig(
    url: 'https://fittrack-example.supabase.co',
    publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
    siteUrl: 'https://fittrack-test.example',
    webAuthCallbackUrl: 'https://fittrack-test.example/auth/callback',
    isWeb: true,
    isReleaseMode: true,
  );

  group('AuthCallbackClassifier.inspectIncomingCallback', () {
    test('accepts configured local Web callback port for SDK exchange', () {
      final inspection = AuthCallbackClassifier.inspectIncomingCallback(
        Uri.parse('http://localhost:5100/auth/callback?code=pkce-code-1'),
        localWebConfig,
      );

      expect(inspection.recognized, isTrue);
      expect(inspection.shouldAllowSdkExchange, isTrue);
      expect(inspection.shouldCleanUrl, isTrue);
      expect(inspection.notice, isNull);
      expect(inspection.flow, AuthCallbackFlow.unknown);
      expect(inspection.fingerprint, isNotNull);
      expect(inspection.fingerprint, isNot(contains('pkce-code-1')));
    });

    test(
      'rejects mismatched local Web callback port safely without exposing URL',
      () {
        final inspection = AuthCallbackClassifier.inspectIncomingCallback(
          Uri.parse('http://localhost:5200/auth/callback?code=secret-code-2'),
          localWebConfig,
        );

        expect(inspection.recognized, isTrue);
        expect(inspection.shouldAllowSdkExchange, isFalse);
        expect(inspection.shouldCleanUrl, isTrue);
        expect(inspection.notice?.kind, AuthCallbackKind.localDevPortMismatch);
        expect(inspection.notice?.message, isNot(contains('5200')));
        expect(inspection.notice?.message, isNot(contains('5100')));
        expect(inspection.notice?.message, isNot(contains('secret-code-2')));
        expect(inspection.notice?.toString(), isNot(contains('secret-code-2')));
      },
    );

    test('classifies expired, invalid, and cross-device signup callbacks', () {
      final expired = AuthCallbackClassifier.inspectIncomingCallback(
        Uri.parse(
          'https://fittrack-test.example/auth/callback'
          '?type=signup&error=access_denied&error_code=otp_expired',
        ),
        productionWebConfig,
      );
      expect(expired.shouldAllowSdkExchange, isFalse);
      expect(expired.notice?.kind, AuthCallbackKind.emailVerificationExpired);

      final invalid = AuthCallbackClassifier.inspectIncomingCallback(
        Uri.parse(
          'https://fittrack-test.example/auth/callback'
          '?type=signup&error=access_denied&error_description=Link+already+used',
        ),
        productionWebConfig,
      );
      expect(invalid.shouldAllowSdkExchange, isFalse);
      expect(invalid.notice?.kind, AuthCallbackKind.emailVerificationInvalid);

      final crossDevice = AuthCallbackClassifier.inspectIncomingCallback(
        Uri.parse(
          'https://fittrack-test.example/auth/callback'
          '?type=signup&error_code=flow_state_not_found',
        ),
        productionWebConfig,
      );
      expect(crossDevice.shouldAllowSdkExchange, isFalse);
      expect(
        crossDevice.notice?.kind,
        AuthCallbackKind.emailVerificationCrossDevice,
      );
      expect(crossDevice.notice?.message, isNot(contains('has been verified')));
    });

    test('distinguishes recovery from ordinary or profile callbacks', () {
      final profile = AuthCallbackClassifier.inspectIncomingCallback(
        Uri.parse(
          'https://fittrack-test.example/auth/callback?type=profile&code=abc',
        ),
        productionWebConfig,
      );
      expect(profile.flow, AuthCallbackFlow.unknown);
      expect(profile.flow, isNot(AuthCallbackFlow.recovery));

      final recoveryExpired = AuthCallbackClassifier.inspectIncomingCallback(
        Uri.parse(
          'https://fittrack-test.example/auth/callback'
          '#type=recovery&error=access_denied&error_code=otp_expired',
        ),
        productionWebConfig,
      );
      expect(recoveryExpired.flow, AuthCallbackFlow.recovery);
      expect(recoveryExpired.shouldAllowSdkExchange, isFalse);
      expect(recoveryExpired.notice?.kind, AuthCallbackKind.recoveryExpired);
      expect(recoveryExpired.notice?.isRecoveryFailure, isTrue);
    });

    test('blocks token_hash links while AUTH_CALLBACK_MODE is pkce', () {
      final recoveryTokenHash = AuthCallbackClassifier.inspectIncomingCallback(
        Uri.parse(
          'https://fittrack-test.example/auth/callback'
          '?token_hash=raw-secret-hash&type=recovery',
        ),
        productionWebConfig,
      );

      expect(recoveryTokenHash.recognized, isTrue);
      expect(recoveryTokenHash.shouldAllowSdkExchange, isFalse);
      expect(recoveryTokenHash.shouldCleanUrl, isTrue);
      expect(recoveryTokenHash.notice?.kind, AuthCallbackKind.recoveryInvalid);
      expect(
        recoveryTokenHash.notice?.message,
        isNot(contains('raw-secret-hash')),
      );
    });

    test('ignores unrelated URIs and Flutter hash routes', () {
      expect(
        AuthCallbackClassifier.inspectIncomingCallback(
          Uri.parse('https://fittrack-test.example/#/login?tab=1'),
          productionWebConfig,
        ).recognized,
        isFalse,
      );
      expect(
        AuthCallbackClassifier.inspectIncomingCallback(
          Uri.parse('https://unrelated.example/auth/callback?code=abc'),
          productionWebConfig,
        ).recognized,
        isFalse,
      );
    });
  });

  group('AuthCallbackClassifier.classifyCallbackError', () {
    test(
      'maps recognized PKCE/OTP AuthExceptions without leaking messages',
      () {
        expect(
          AuthCallbackClassifier.classifyCallbackError(
            const AuthApiException(
              'PKCE code verifier not found',
              code: 'flow_state_not_found',
            ),
            flow: AuthCallbackFlow.signup,
          ),
          AuthCallbackKind.emailVerificationCrossDevice,
        );
        expect(
          AuthCallbackClassifier.classifyCallbackError(
            const AuthApiException(
              'PKCE code verifier missing',
              code: 'flow_state_not_found',
            ),
            flow: AuthCallbackFlow.recovery,
          ),
          AuthCallbackKind.recoveryCrossDevice,
        );
        expect(
          AuthCallbackClassifier.classifyCallbackError(
            const AuthApiException(
              'missing verifier',
              code: 'flow_state_not_found',
            ),
          ),
          AuthCallbackKind.callbackCrossDevice,
        );
        expect(
          AuthCallbackClassifier.classifyCallbackError(
            const AuthApiException('Token expired', code: 'otp_expired'),
            flow: AuthCallbackFlow.recovery,
          ),
          AuthCallbackKind.recoveryExpired,
        );
        expect(
          AuthCallbackClassifier.classifyCallbackError(
            const AuthApiException('bad grant', code: 'invalid_grant'),
            flow: AuthCallbackFlow.signup,
          ),
          AuthCallbackKind.emailVerificationInvalid,
        );
      },
    );

    test('returns null for non-callback or infrastructure errors', () {
      expect(
        AuthCallbackClassifier.classifyCallbackError(
          StateError('storage corruption'),
        ),
        isNull,
      );
      expect(
        AuthCallbackClassifier.classifyCallbackError(
          const AuthApiException(
            'rate limited',
            code: 'over_request_rate_limit',
          ),
        ),
        isNull,
      );
    });
  });

  group('AuthCallbackDeduplicator', () {
    test('suppresses duplicate callbacks without blocking new codes', () {
      final dedupe = AuthCallbackDeduplicator();
      final first = AuthCallbackClassifier.fingerprintFor(
        Uri.parse('https://fittrack-test.example/auth/callback?code=code-1'),
      );
      final second = AuthCallbackClassifier.fingerprintFor(
        Uri.parse('https://fittrack-test.example/auth/callback?code=code-2'),
      );

      expect(dedupe.markProcessed(first), isTrue);
      expect(dedupe.markProcessed(first), isFalse);
      expect(dedupe.markProcessed(second), isTrue);
    });
  });

  group('scrubAuthCallbackUri and AuthCallbackUrlCleaner', () {
    test('strips sensitive query params while preserving unrelated ones', () {
      final scrubbed = scrubAuthCallbackUri(
        Uri.parse(
          'https://fittrack-test.example/auth/callback'
          '?code=secret-code&type=signup&tab=workouts&utm_source=email',
        ),
      );

      expect(scrubbed, isNotNull);
      expect(
        scrubbed.toString(),
        'https://fittrack-test.example/auth/callback?tab=workouts&utm_source=email',
      );
    });

    test(
      'strips sensitive fragment params and preserves Flutter hash routes',
      () {
        final implicit = scrubAuthCallbackUri(
          Uri.parse(
            'https://fittrack-test.example/auth/callback'
            '#access_token=tok&refresh_token=ref&type=recovery',
          ),
        );
        expect(
          implicit.toString(),
          'https://fittrack-test.example/auth/callback',
        );

        final hashRoute = scrubAuthCallbackUri(
          Uri.parse('https://fittrack-test.example/#/settings?tab=security'),
        );
        expect(hashRoute, isNull);

        final mixedHashRoute = scrubAuthCallbackUri(
          Uri.parse(
            'https://fittrack-test.example/auth/callback?code=abc#/login',
          ),
        );
        expect(
          mixedHashRoute.toString(),
          'https://fittrack-test.example/auth/callback#/login',
        );
      },
    );

    test('cleans once per callback URI but still cleans new callbacks', () {
      final replaced = <Uri>[];
      final cleaner = AuthCallbackUrlCleaner(replaceUrl: replaced.add);
      final first = Uri.parse(
        'https://fittrack-test.example/auth/callback?code=first',
      );
      final second = Uri.parse(
        'https://fittrack-test.example/auth/callback?code=second',
      );

      expect(cleaner.cleanIfNeeded(first), isTrue);
      expect(cleaner.cleanIfNeeded(first), isFalse);
      expect(cleaner.cleanIfNeeded(second), isTrue);
      expect(replaced, hasLength(2));
      expect(
        replaced.every((uri) => !uri.queryParameters.containsKey('code')),
        isTrue,
      );
    });
  });
}
