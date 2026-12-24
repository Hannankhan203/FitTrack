import 'dart:async';

import 'package:fittrack/features/settings/domain/notification_preference.dart';
import 'package:fittrack/features/settings/presentation/notification_preferences_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_notification_preferences_repository.dart';

void main() {
  test('starts disabled and restores explicitly enabled preferences', () async {
    final repository = FakeNotificationPreferencesRepository(
      enabled: {NotificationPreference.weight},
    );
    final controller = NotificationPreferencesController(repository);
    addTearDown(controller.dispose);

    expect(controller.isEnabled(NotificationPreference.weight), isFalse);
    await controller.load();
    expect(controller.isEnabled(NotificationPreference.weight), isTrue);
    expect(controller.isEnabled(NotificationPreference.workout), isFalse);
  });

  test(
    'load failure safely defaults off and exposes a sanitized reason',
    () async {
      final controller = NotificationPreferencesController(
        FakeNotificationPreferencesRepository(
          loadError: StateError('secret storage detail'),
        ),
      );
      addTearDown(controller.dispose);

      await controller.load();
      expect(controller.enabled, isEmpty);
      expect(controller.message, contains('All reminders are shown as off'));
      expect(controller.message, isNot(contains('secret')));
    },
  );

  test(
    'failed preference save rolls back the value and reports failure',
    () async {
      final controller = NotificationPreferencesController(
        FakeNotificationPreferencesRepository(
          saveError: StateError('secret storage detail'),
        ),
      );
      addTearDown(controller.dispose);
      await controller.load();

      expect(
        await controller.setEnabled(
          NotificationPreference.nutrition,
          enabled: true,
        ),
        isFalse,
      );
      expect(controller.isEnabled(NotificationPreference.nutrition), isFalse);
      expect(controller.message, contains('could not be saved'));
      expect(controller.message, isNot(contains('secret')));
    },
  );

  test('ignores changes until restored values have loaded', () async {
    final controller = NotificationPreferencesController(
      FakeNotificationPreferencesRepository(),
    );
    addTearDown(controller.dispose);

    expect(
      await controller.setEnabled(NotificationPreference.steps, enabled: true),
      isFalse,
    );
  });

  test(
    'coalesces concurrent load calls into a single repository read',
    () async {
      final read = Completer<Set<NotificationPreference>>();
      final repository = FakeNotificationPreferencesRepository()
        ..loadCompleter = read;
      final controller = NotificationPreferencesController(repository);
      addTearDown(controller.dispose);

      final first = controller.load();
      final second = controller.load();
      expect(repository.loadCalls, 1);

      read.complete({NotificationPreference.workout});
      await Future.wait([first, second]);

      expect(controller.initialized, isTrue);
      expect(controller.isEnabled(NotificationPreference.workout), isTrue);
      await controller.load();
      expect(repository.loadCalls, 1);
    },
  );
}
