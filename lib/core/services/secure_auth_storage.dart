import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class SecureAuthValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

abstract interface class LegacyAuthValueStore {
  Future<String?> read(String key);
  Future<void> delete(String key);
}

class FlutterSecureAuthValueStore implements SecureAuthValueStore {
  FlutterSecureAuthValueStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class SharedPreferencesLegacyAuthValueStore implements LegacyAuthValueStore {
  SharedPreferencesLegacyAuthValueStore({
    Future<SharedPreferences> Function()? preferencesProvider,
  }) : _preferencesProvider =
           preferencesProvider ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _preferencesProvider;

  @override
  Future<String?> read(String key) async =>
      (await _preferencesProvider()).getString(key);

  @override
  Future<void> delete(String key) async {
    await (await _preferencesProvider()).remove(key);
  }
}

/// Supabase session and PKCE verifier storage backed by platform secure
/// storage. On first initialization, only the previous Supabase auth keys are
/// migrated from SharedPreferences; unrelated local preferences are untouched.
class SecureSupabaseAuthStorage extends LocalStorage
    implements GotrueAsyncStorage {
  SecureSupabaseAuthStorage({
    required this.sessionKey,
    SecureAuthValueStore? secureStore,
    LegacyAuthValueStore? legacyStore,
  }) : _secureStore = secureStore ?? FlutterSecureAuthValueStore(),
       _legacyStore = legacyStore ?? SharedPreferencesLegacyAuthValueStore();

  static const _namespace = 'fittrack.supabase.auth.';

  final String sessionKey;
  final SecureAuthValueStore _secureStore;
  final LegacyAuthValueStore _legacyStore;
  Future<void>? _initialization;

  String _secureKey(String key) => '$_namespace$key';

  Future<void> _initializeOnce() async {
    final running = _initialization;
    if (running != null) return running;
    final migration = _migrateLegacyValue(sessionKey);
    _initialization = migration;
    try {
      await migration;
    } catch (_) {
      if (identical(_initialization, migration)) _initialization = null;
      rethrow;
    }
  }

  Future<String?> _readAndMigrate(String key) async {
    final secureValue = await _secureStore.read(_secureKey(key));
    if (secureValue != null) {
      await _legacyStore.delete(key);
      return secureValue;
    }
    final legacyValue = await _legacyStore.read(key);
    if (legacyValue == null) return null;
    await _secureStore.write(_secureKey(key), legacyValue);
    await _legacyStore.delete(key);
    return legacyValue;
  }

  Future<void> _migrateLegacyValue(String key) async {
    await _readAndMigrate(key);
  }

  @override
  Future<void> initialize() => _initializeOnce();

  @override
  Future<bool> hasAccessToken() async {
    await _initializeOnce();
    return await _secureStore.read(_secureKey(sessionKey)) != null;
  }

  @override
  Future<String?> accessToken() async {
    await _initializeOnce();
    return _secureStore.read(_secureKey(sessionKey));
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    await _initializeOnce();
    await _secureStore.write(_secureKey(sessionKey), persistSessionString);
    await _legacyStore.delete(sessionKey);
  }

  @override
  Future<void> removePersistedSession() async {
    await _initializeOnce();
    await _secureStore.delete(_secureKey(sessionKey));
    await _legacyStore.delete(sessionKey);
  }

  @override
  Future<String?> getItem({required String key}) async => _readAndMigrate(key);

  @override
  Future<void> setItem({required String key, required String value}) async {
    await _secureStore.write(_secureKey(key), value);
    await _legacyStore.delete(key);
  }

  @override
  Future<void> removeItem({required String key}) async {
    await _secureStore.delete(_secureKey(key));
    await _legacyStore.delete(key);
  }
}

class SecureAuthStorageInitializationException implements Exception {
  const SecureAuthStorageInitializationException(this.diagnosticCode);

  final String diagnosticCode;
}
