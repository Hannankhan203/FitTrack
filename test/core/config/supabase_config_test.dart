import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/config/supabase_config.dart';

const _validPublishableKey = 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb';

void main() {
  test('reports missing configuration without exposing values', () {
    const config = SupabaseConfig(url: '', publishableKey: '');

    expect(config.isValid, isFalse);
    expect(config.validationIssues.join(' '), contains('SUPABASE_URL'));
    expect(
      config.validationIssues.join(' '),
      contains('SUPABASE_PUBLISHABLE_KEY'),
    );
    const configured = SupabaseConfig(
      url: 'https://fittrack-example.supabase.co',
      publishableKey: 'sb_publishable_do_not_log',
    );
    expect(configured.toString(), isNot(contains(configured.publishableKey)));
  });

  test(
    'accepts a configured absolute auth redirect URI but rejects placeholders',
    () {
      const good = SupabaseConfig(
        url: 'https://fittrack.supabase.co',
        publishableKey: _validPublishableKey,
        authRedirectUri: 'https://fittrack.example/auth/callback',
      );
      expect(good.validationIssues, isEmpty);
      const placeholder = SupabaseConfig(
        url: 'https://fittrack.supabase.co',
        publishableKey: _validPublishableKey,
        authRedirectUri: 'myapp://YOUR_CALLBACK',
      );
      expect(
        placeholder.validationIssues,
        contains(
          'SUPABASE_AUTH_REDIRECT_URI must be a configured absolute redirect URI.',
        ),
      );
    },
  );

  test('accepts a hosted project URL and publishable key', () {
    const config = SupabaseConfig(
      url: 'https://fittrack-example.supabase.co',
      publishableKey: _validPublishableKey,
    );

    expect(config.isValid, isTrue);
    expect(config.validationIssues, isEmpty);
    expect(config.toString(), isNot(contains(config.publishableKey)));
  });

  test('requires the project root URL rather than a REST endpoint path', () {
    for (final url in [
      'https://fittrack-example.supabase.co/rest/v1/',
      'https://fittrack-example.supabase.co/?apikey=example',
    ]) {
      final config = SupabaseConfig(
        url: url,
        publishableKey: _validPublishableKey,
      );
      expect(config.isValid, isFalse, reason: url);
      expect(config.validationIssues.single, contains('SUPABASE_URL'));
    }
  });

  test('accepts localhost HTTP for a local Supabase stack', () {
    const config = SupabaseConfig(
      url: 'http://127.0.0.1:54321',
      publishableKey: _validPublishableKey,
    );

    expect(config.isValid, isTrue);
  });

  test('validates SITE_URL when it is required by the environment loader', () {
    const config = SupabaseConfig(
      url: 'https://fittrack-example.supabase.co',
      publishableKey: _validPublishableKey,
      siteUrl: 'http://not-local.example',
      requireSiteUrl: true,
    );

    expect(config.isValid, isFalse);
    expect(
      config.validationIssues.single,
      contains('SITE_URL must be an absolute'),
    );
  });

  test('recognizes only auth callback parameters on the configured URI', () {
    const redirect = SupabaseConfig.authCallbackRedirectUri;
    expect(
      SupabaseConfig.isAuthCallbackUri(
        Uri.parse('$redirect?code=one-time-code'),
        redirect,
      ),
      isTrue,
    );
    expect(
      SupabaseConfig.isAuthCallbackUri(
        Uri.parse('com.example.fittrack://auth-callback#access_token=value'),
        redirect,
      ),
      isTrue,
    );
    expect(
      SupabaseConfig.isAuthCallbackUri(
        Uri.parse('com.example.fittrack://other-path?code=not-auth'),
        redirect,
      ),
      isFalse,
    );
    expect(
      SupabaseConfig.isAuthCallbackUri(
        Uri.parse('com.example.fittrack://auth-callback?screen=home'),
        redirect,
      ),
      isFalse,
    );
  });

  test('rejects insecure remote URLs and example placeholders', () {
    const config = SupabaseConfig(
      url: 'http://project.supabase.co',
      publishableKey: 'sb_publishable_REPLACE_WITH_YOUR_KEY',
    );

    expect(config.isValid, isFalse);
    expect(config.validationIssues, hasLength(2));
  });

  test('rejects the example project URL before SDK initialization', () {
    const config = SupabaseConfig(
      url: 'https://YOUR_PROJECT_REF.supabase.co',
      publishableKey: _validPublishableKey,
    );

    expect(config.isValid, isFalse);
    expect(config.validationIssues.single, contains('SUPABASE_URL'));
  });

  test('rejects a key that is not a publishable client key', () {
    const config = SupabaseConfig(
      url: 'https://fittrack-example.supabase.co',
      publishableKey: 'sb_secret_do_not_use_in_client',
    );

    expect(config.isValid, isFalse);
    expect(config.validationIssues.single, contains('sb_publishable_'));
  });

  test('rejects malformed publishable keys with the expected prefix', () {
    const config = SupabaseConfig(
      url: 'https://fittrack-example.supabase.co',
      publishableKey: 'sb_publishable_@@@',
    );

    expect(config.isValid, isFalse);
    expect(config.validationIssues.single, contains('sb_publishable_'));
  });

  test('rejects unsafe, malformed, and non-local HTTP callback URIs', () {
    for (final redirect in [
      '/auth/callback',
      'javascript://callback.example/reset',
      'http://callback.example/reset',
      'https://user:secret@callback.example/reset',
    ]) {
      final config = SupabaseConfig(
        url: 'https://fittrack-example.supabase.co',
        publishableKey: _validPublishableKey,
        authRedirectUri: redirect,
      );
      expect(config.isValid, isFalse, reason: redirect);
      expect(
        config.validationIssues.single,
        contains('SUPABASE_AUTH_REDIRECT_URI'),
      );
    }
  });
}
