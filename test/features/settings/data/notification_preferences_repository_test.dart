import 'package:fittrack/features/settings/data/notification_preferences_repository.dart';
import 'package:fittrack/features/settings/domain/notification_preference.dart';
import 'package:fittrack/features/settings/domain/notification_preferences_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'missing and invalid stored values safely default to disabled',
    () async {
      final store = _MemoryStore({
        'fittrack.notification_preference.workout': true,
        'fittrack.notification_preference.nutrition': 'invalid',
        'fittrack.notification_preference.hydration': 1,
      });
      final repository = LocalNotificationPreferencesRepository(store);

      expect(await repository.loadEnabled(), {NotificationPreference.workout});
    },
  );

  test(
    'each preference persists independently and restores after recreation',
    () async {
      final store = _MemoryStore();
      final repository = LocalNotificationPreferencesRepository(store);
      for (final preference in NotificationPreference.values) {
        await repository.save(preference, enabled: true);
      }
      await repository.save(NotificationPreference.hydration, enabled: false);

      final recreated = LocalNotificationPreferencesRepository(store);
      expect(
        await recreated.loadEnabled(),
        NotificationPreference.values.toSet()
          ..remove(NotificationPreference.hydration),
      );
    },
  );

  test('unreadable storage reports a sanitized load failure', () async {
    final repository = LocalNotificationPreferencesRepository(
      _MemoryStore()..readError = StateError('private storage detail'),
    );

    await expectLater(
      repository.loadEnabled(),
      throwsA(
        isA<NotificationPreferencesStorageException>().having(
          (error) => error.userMessage,
          'userMessage',
          contains('All reminders are shown as off'),
        ),
      ),
    );
  });

  test('failed writes are converted to sanitized save failures', () async {
    final repository = LocalNotificationPreferencesRepository(
      _MemoryStore()..writeError = StateError('private storage detail'),
    );

    await expectLater(
      repository.save(NotificationPreference.steps, enabled: true),
      throwsA(isA<NotificationPreferencesStorageException>()),
    );
  });
}

class _MemoryStore implements NotificationPreferencesStore {
  _MemoryStore([Map<String, Object?> initial = const {}])
    : values = Map.of(initial);

  final Map<String, Object?> values;
  Object? readError;
  Object? writeError;

  @override
  Future<Object?> read(String key) async {
    if (readError case final error?) throw error;
    return values[key];
  }

  @override
  Future<bool> writeBool(String key, bool value) async {
    if (writeError case final error?) throw error;
    values[key] = value;
    return true;
  }
}
