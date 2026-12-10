import 'package:shared_preferences/shared_preferences.dart';

import '../domain/notification_preference.dart';
import '../domain/notification_preferences_repository.dart';

abstract interface class NotificationPreferencesStore {
  Future<Object?> read(String key);

  Future<bool> writeBool(String key, bool value);
}

class SharedPreferencesNotificationPreferencesStore
    implements NotificationPreferencesStore {
  SharedPreferencesNotificationPreferencesStore({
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
}

class LocalNotificationPreferencesRepository
    implements NotificationPreferencesRepository {
  const LocalNotificationPreferencesRepository(this._store);

  static const _keyPrefix = 'fittrack.notification_preference.';

  final NotificationPreferencesStore _store;

  @override
  Future<Set<NotificationPreference>> loadEnabled() async {
    try {
      final enabled = <NotificationPreference>{};
      for (final preference in NotificationPreference.values) {
        final value = await _store.read(_storageKey(preference));
        if (value == true) enabled.add(preference);
      }
      return enabled;
    } catch (_) {
      throw const NotificationPreferencesStorageException('load');
    }
  }

  @override
  Future<void> save(
    NotificationPreference preference, {
    required bool enabled,
  }) async {
    try {
      final saved = await _store.writeBool(_storageKey(preference), enabled);
      if (!saved) {
        throw const NotificationPreferencesStorageException('save');
      }
    } on NotificationPreferencesStorageException {
      rethrow;
    } catch (_) {
      throw const NotificationPreferencesStorageException('save');
    }
  }

  String _storageKey(NotificationPreference preference) =>
      '$_keyPrefix${preference.storageKey}';
}
