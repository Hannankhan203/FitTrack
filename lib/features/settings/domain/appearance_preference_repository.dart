import 'appearance_preference.dart';

abstract interface class AppearancePreferenceRepository {
  /// Null means that the user has not explicitly selected an appearance.
  Future<AppearancePreference?> load();

  Future<void> save(AppearancePreference preference);
}

class AppearancePreferenceStorageException implements Exception {
  const AppearancePreferenceStorageException(this.operation);

  final String operation;

  String get userMessage => operation == 'load'
      ? 'Your appearance preference could not be loaded. System appearance is being used.'
      : 'Your appearance changed, but the preference could not be saved.';
}
