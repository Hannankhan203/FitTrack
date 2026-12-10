import 'package:shared_preferences/shared_preferences.dart';

import '../domain/appearance_preference.dart';
import '../domain/appearance_preference_repository.dart';

abstract interface class AppearancePreferenceStore {
  Future<String?> readString(String key);

  Future<bool> writeString(String key, String value);
}

class SharedPreferencesAppearanceStore implements AppearancePreferenceStore {
  SharedPreferencesAppearanceStore({
    Future<SharedPreferences> Function()? preferencesProvider,
  }) : _preferencesProvider =
           preferencesProvider ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _preferencesProvider;

  @override
  Future<String?> readString(String key) async =>
      (await _preferencesProvider()).getString(key);

  @override
  Future<bool> writeString(String key, String value) async =>
      (await _preferencesProvider()).setString(key, value);
}

class LocalAppearancePreferenceRepository
    implements AppearancePreferenceRepository {
  const LocalAppearancePreferenceRepository(this._store);

  static const preferenceKey = 'fittrack.appearance';

  final AppearancePreferenceStore _store;

  @override
  Future<AppearancePreference?> load() async {
    try {
      final value = await _store.readString(preferenceKey);
      return AppearancePreference.fromStorageValue(value);
    } catch (_) {
      throw const AppearancePreferenceStorageException('load');
    }
  }

  @override
  Future<void> save(AppearancePreference preference) async {
    try {
      final saved = await _store.writeString(
        preferenceKey,
        preference.storageValue,
      );
      if (!saved) throw const AppearancePreferenceStorageException('save');
    } on AppearancePreferenceStorageException {
      rethrow;
    } catch (_) {
      throw const AppearancePreferenceStorageException('save');
    }
  }
}
