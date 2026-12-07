import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/config/supabase_config.dart';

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
        publishableKey: 'sb_publishable_test',
        authRedirectUri: 'https://fittrack.example/auth/callback',
      );
      expect(good.validationIssues, isEmpty);
      const placeholder = SupabaseConfig(
        url: 'https://fittrack.supabase.co',
        publishableKey: 'sb_publishable_test',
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
      publishableKey: 'sb_publishable_example_key',
    );

    expect(config.isValid, isTrue);
    expect(config.validationIssues, isEmpty);
    expect(config.toString(), isNot(contains(config.publishableKey)));
  });

  test('accepts localhost HTTP for a local Supabase stack', () {
    const config = SupabaseConfig(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'sb_publishable_local_key',
    );

    expect(config.isValid, isTrue);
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
      publishableKey: 'sb_publishable_example_key',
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
}
