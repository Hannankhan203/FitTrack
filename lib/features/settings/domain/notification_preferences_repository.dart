import 'notification_preference.dart';

abstract interface class NotificationPreferencesRepository {
  /// Returns only explicitly enabled preferences. Missing or invalid stored
  /// values are treated as disabled by the local implementation.
  Future<Set<NotificationPreference>> loadEnabled();

  Future<void> save(NotificationPreference preference, {required bool enabled});
}

class NotificationPreferencesStorageException implements Exception {
  const NotificationPreferencesStorageException(this.operation);

  final String operation;

  String get userMessage => operation == 'load'
      ? 'Notification preferences could not be loaded. All reminders are shown as off.'
      : 'Your notification preference could not be saved. The previous setting was restored.';
}
