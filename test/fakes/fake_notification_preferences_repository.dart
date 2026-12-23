import 'dart:async';

import 'package:fittrack/features/settings/domain/notification_preference.dart';
import 'package:fittrack/features/settings/domain/notification_preferences_repository.dart';

class FakeNotificationPreferencesRepository
    implements NotificationPreferencesRepository {
  FakeNotificationPreferencesRepository({
    Set<NotificationPreference> enabled = const {},
    this.loadError,
    this.saveError,
  }) : enabled = Set.of(enabled);

  Set<NotificationPreference> enabled;
  Object? loadError;
  Object? saveError;
  final List<(NotificationPreference, bool)> saves = [];
  Completer<Set<NotificationPreference>>? loadCompleter;
  int loadCalls = 0;

  @override
  Future<Set<NotificationPreference>> loadEnabled() async {
    loadCalls++;
    if (loadError case final error?) throw error;
    final completer = loadCompleter;
    return completer == null ? Set.of(enabled) : completer.future;
  }

  @override
  Future<void> save(
    NotificationPreference preference, {
    required bool enabled,
  }) async {
    saves.add((preference, enabled));
    if (saveError case final error?) throw error;
    if (enabled) {
      this.enabled.add(preference);
    } else {
      this.enabled.remove(preference);
    }
  }
}
