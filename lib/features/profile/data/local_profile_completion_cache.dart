import 'package:shared_preferences/shared_preferences.dart';

import '../domain/profile_values.dart';

/// Injectable key-value store backing [LocalProfileCompletionCache].
abstract interface class ProfileCompletionKeyValueStore {
  Future<Object?> read(String key);

  Future<bool> writeBool(String key, bool value);

  Future<bool> remove(String key);
}

/// Default `shared_preferences` adapter matching FitTrack's existing local
/// preference storage conventions.
class SharedPreferencesProfileCompletionKeyValueStore
    implements ProfileCompletionKeyValueStore {
  SharedPreferencesProfileCompletionKeyValueStore({
    Future<SharedPreferences> Function()? preferencesProvider,
  }) : _preferencesProvider =
           preferencesProvider ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _preferencesProvider;

  @override
  Future<Object?> read(String key) async =>
      (await _preferencesProvider()).get(key);

  @override
  Future<bool> writeBool(String key, bool value) async =>
      (await _preferencesProvider()).setBool(key, value);

  @override
  Future<bool> remove(String key) async =>
      (await _preferencesProvider()).remove(key);
}

/// Owner-scoped cache for whether an account has completed both required
/// profile rows (`personal_profiles` and `fitness_profiles`).
///
/// Only an exact boolean `true` for the validated canonical lowercase UUID of
/// the authenticated account permits offline entry past `ProfileCompletionGate`.
/// Clearing one account removes only that key and never calls
/// `SharedPreferences.clear()`.
class LocalProfileCompletionCache {
  LocalProfileCompletionCache({ProfileCompletionKeyValueStore? store})
    : _store = store ?? SharedPreferencesProfileCompletionKeyValueStore();

  static const String keyPrefix = 'fittrack.profile.completed.v1.';

  final ProfileCompletionKeyValueStore _store;

  static String storageKeyForOwner(String ownerUserId) =>
      '$keyPrefix${profileUuid(ownerUserId)}';

  Future<bool> readCompleted(String ownerUserId) async {
    final String key;
    try {
      key = storageKeyForOwner(ownerUserId);
    } on ProfileValidationException {
      return false;
    }

    try {
      final raw = await _store.read(key);
      return raw == true;
    } on Object {
      return false;
    }
  }

  Future<void> writeCompleted(
    String ownerUserId, {
    required bool completed,
  }) async {
    final String key;
    try {
      key = storageKeyForOwner(ownerUserId);
    } on ProfileValidationException {
      return;
    }

    try {
      await _store.writeBool(key, completed);
    } on Object {
      // Cache persistence is best-effort and must not block online profile checks.
    }
  }

  Future<void> clear(String ownerUserId) async {
    final String key;
    try {
      key = storageKeyForOwner(ownerUserId);
    } on ProfileValidationException {
      return;
    }

    try {
      await _store.remove(key);
    } on Object {
      // Ignore storage cleanup failures; keys remain strictly owner-scoped.
    }
  }
}
