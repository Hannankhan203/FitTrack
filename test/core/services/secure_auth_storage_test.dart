import 'dart:io';

import 'package:fittrack/core/services/secure_auth_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('migrates the existing Supabase session into secure storage', () async {
    final secure = _SecureStore();
    final preferences = _LegacyStore()
      ..values['sb-project-auth-token'] = 'session-secret';
    final storage = SecureSupabaseAuthStorage(
      sessionKey: 'sb-project-auth-token',
      secureStore: secure,
      legacyStore: preferences,
    );

    await storage.initialize();

    expect(
      secure.values['fittrack.supabase.auth.sb-project-auth-token'],
      'session-secret',
    );
    expect(preferences.values, isEmpty);
    expect(await storage.hasAccessToken(), isTrue);
    expect(await storage.accessToken(), 'session-secret');
  });

  test('failed migration preserves legacy session and can retry', () async {
    final secure = _SecureStore()..failNextWrite = true;
    final preferences = _LegacyStore()
      ..values['sb-project-auth-token'] = 'session-secret';
    final storage = SecureSupabaseAuthStorage(
      sessionKey: 'sb-project-auth-token',
      secureStore: secure,
      legacyStore: preferences,
    );

    await expectLater(storage.initialize(), throwsStateError);
    expect(preferences.values['sb-project-auth-token'], 'session-secret');
    expect(secure.values, isEmpty);

    await storage.initialize();
    expect(
      secure.values['fittrack.supabase.auth.sb-project-auth-token'],
      'session-secret',
    );
    expect(preferences.values, isEmpty);
  });

  test(
    'new session and PKCE values never remain in SharedPreferences',
    () async {
      final secure = _SecureStore();
      final preferences = _LegacyStore();
      final storage = SecureSupabaseAuthStorage(
        sessionKey: 'sb-project-auth-token',
        secureStore: secure,
        legacyStore: preferences,
      );

      await storage.initialize();
      await storage.persistSession('new-session-secret');
      await storage.setItem(
        key: 'supabase.auth.token-code-verifier',
        value: 'pkce-secret',
      );

      expect(secure.values.values, contains('new-session-secret'));
      expect(secure.values.values, contains('pkce-secret'));
      expect(preferences.values, isEmpty);
    },
  );

  test(
    'migrates a pending PKCE verifier and removes it on completion',
    () async {
      final secure = _SecureStore();
      final preferences = _LegacyStore()
        ..values['supabase.auth.token-code-verifier'] = 'old-verifier';
      final storage = SecureSupabaseAuthStorage(
        sessionKey: 'sb-project-auth-token',
        secureStore: secure,
        legacyStore: preferences,
      );

      expect(
        await storage.getItem(key: 'supabase.auth.token-code-verifier'),
        'old-verifier',
      );
      expect(preferences.values, isEmpty);
      expect(
        secure
            .values['fittrack.supabase.auth.supabase.auth.token-code-verifier'],
        'old-verifier',
      );
      await storage.removeItem(key: 'supabase.auth.token-code-verifier');
      expect(secure.values, isEmpty);
    },
  );

  test(
    'sign-out removes only auth credentials, not unrelated preferences',
    () async {
      final secure = _SecureStore()
        ..values['fittrack.supabase.auth.sb-project-auth-token'] = 'session';
      final preferences = _LegacyStore()
        ..values['fittrack.appearance'] = 'dark'
        ..values['fittrack.notification_preference.workout'] = 'true';
      final storage = SecureSupabaseAuthStorage(
        sessionKey: 'sb-project-auth-token',
        secureStore: secure,
        legacyStore: preferences,
      );

      await storage.removePersistedSession();

      expect(secure.values, isEmpty);
      expect(preferences.values, {
        'fittrack.appearance': 'dark',
        'fittrack.notification_preference.workout': 'true',
      });
    },
  );

  test('Android backup excludes the encrypted-storage key material risk', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
  });
}

class _SecureStore implements SecureAuthValueStore {
  final Map<String, String> values = {};
  bool failNextWrite = false;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('secure write failed');
    }
    values[key] = value;
  }
}

class _LegacyStore implements LegacyAuthValueStore {
  final Map<String, String> values = {};

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<String?> read(String key) async => values[key];
}
