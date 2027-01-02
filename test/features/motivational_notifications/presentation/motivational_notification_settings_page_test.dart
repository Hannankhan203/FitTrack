import 'dart:async';

import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_repository.dart';
import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_settings.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_controller.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_scope.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_settings_page.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_motivational_notification_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerB = '123e4567-e89b-42d3-a456-426614174002';

Future<void> _pumpPage(
  WidgetTester tester,
  MotivationalNotificationController controller, {
  bool withNavigatorHost = false,
}) async {
  final page = MotivationalNotificationScope(
    controller: controller,
    child: MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
      home: withNavigatorHost
          ? Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const Key('open_motivation_settings_host'),
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const MotivationalNotificationSettingsPage(),
                      ),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            )
          : const MotivationalNotificationSettingsPage(),
    ),
  );
  await tester.pumpWidget(page);
  await tester.pump();
}

Future<void> _pickTimeInInputMode(
  WidgetTester tester, {
  required Key buttonKey,
  required String hour,
  required String minute,
}) async {
  final button = find.byKey(buttonKey);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();

  final keyboardToggle = find.byIcon(Icons.keyboard_outlined);
  if (keyboardToggle.evaluate().isNotEmpty) {
    await tester.tap(keyboardToggle);
    await tester.pumpAndSettle();
  }

  final fields = find.byType(TextFormField);
  expect(fields, findsAtLeastNWidgets(2));
  await tester.enterText(fields.at(0), hour);
  await tester.enterText(fields.at(1), minute);
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

void main() {
  group('MotivationalNotificationSettingsPage', () {
    testWidgets(
      'renders defaults, static catalog preview, and never auto-requests permission',
      (tester) async {
        final repo = FakeMotivationalNotificationRepository();
        final controller = MotivationalNotificationController(repository: repo);
        addTearDown(controller.dispose);
        await controller.syncOwner(_ownerA);

        await _pumpPage(tester, controller);

        expect(find.text('Motivational Notifications'), findsWidgets);
        final toggle = tester.widget<SwitchListTile>(
          find.byKey(const Key('motivation_master_switch')),
        );
        expect(toggle.value, isFalse);
        expect(find.text('3 notifications per day'), findsOneWidget);
        expect(find.textContaining('Up to 8 notifications'), findsOneWidget);

        // Static catalog example preview (`consistency_01`).
        expect(
          find.byKey(const Key('motivation_preview_card')),
          findsOneWidget,
        );
        expect(find.text('Consistency'), findsOneWidget);
        expect(find.text('Small sessions still count'), findsOneWidget);
        expect(
          find.textContaining('Pick the shortest version'),
          findsOneWidget,
        );

        // Never auto-requests permission on page entry.
        expect(repo.requestPermissionCalls, 0);

        // Save disabled when clean.
        final saveButton = find.byKey(const Key('motivation_save_button'));
        await tester.ensureVisible(saveButton);
        expect(tester.widget<AppActionButton>(saveButton).onPressed, isNull);
      },
    );

    testWidgets(
      'supports custom window, dynamic frequency clamping, invalid window guard, and preserves draft count during intermediate edit',
      (tester) async {
        final repo = FakeMotivationalNotificationRepository()
          ..settingsByOwner[_ownerA] = const MotivationalNotificationSettings(
            enabled: true,
            startMinuteOfDay: 9 * 60,
            endMinuteOfDay: 20 * 60, // 660 min -> max 8
            notificationsPerDay: 6,
            minSpacingMinutes: 90,
          );
        final controller = MotivationalNotificationController(repository: repo);
        addTearDown(controller.dispose);
        await controller.syncOwner(_ownerA);

        await _pumpPage(tester, controller);
        expect(find.text('6 notifications per day'), findsOneWidget);

        // Shorten end time to 10:30 AM (90-min window -> max 2).
        await _pickTimeInInputMode(
          tester,
          buttonKey: const Key('motivation_end_time'),
          hour: '10',
          minute: '30',
        );
        expect(find.text('2 notifications per day'), findsOneWidget);
        expect(
          find.byKey(const Key('motivation_count_adjusted_note')),
          findsOneWidget,
        );
        expect(
          find.textContaining('maximum of 2 notifications'),
          findsOneWidget,
        );

        // Increment button must be disabled at dynamic capacity max.
        final increment = tester.widget<IconButton>(
          find.byKey(const Key('motivation_count_increment')),
        );
        expect(increment.onPressed, isNull);

        // Create an invalid window (start 12:00 >= end 10:30).
        await _pickTimeInInputMode(
          tester,
          buttonKey: const Key('motivation_start_time'),
          hour: '12',
          minute: '00',
        );
        expect(
          find.byKey(const Key('motivation_window_error')),
          findsOneWidget,
        );
        // Preserves valid draft count during intermediate invalid editing state.
        expect(find.text('2 notifications per day'), findsOneWidget);

        // Save must be disabled when window is invalid.
        final saveButton = find.byKey(const Key('motivation_save_button'));
        await tester.ensureVisible(saveButton);
        expect(tester.widget<AppActionButton>(saveButton).onPressed, isNull);
      },
    );

    testWidgets(
      'displays permission/channel states and routes explicit user actions',
      (tester) async {
        final repo = FakeMotivationalNotificationRepository()
          ..permissionSnapshot =
              const MotivationalNotificationPermissionSnapshot(
                status: MotivationalNotificationPermissionStatus.denied,
                notificationsEnabled: true,
                channelEnabled: true,
                channelState: MotivationalNotificationChannelState.enabled,
                runtimePermissionGranted: false,
                canShowNotification: false,
                hasRequestedPermission: false,
                notificationManagerAvailable: true,
              );
        final controller = MotivationalNotificationController(repository: repo);
        addTearDown(controller.dispose);
        await controller.syncOwner(_ownerA);

        await _pumpPage(tester, controller);
        expect(find.text('Permission not yet granted'), findsOneWidget);
        expect(
          find.byKey(const Key('motivation_allow_notifications_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('motivation_open_settings_button')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const Key('motivation_allow_notifications_button')),
        );
        await tester.pump();
        expect(repo.requestPermissionCalls, 1);

        // Transition to channel disabled.
        repo.permissionSnapshot =
            const MotivationalNotificationPermissionSnapshot(
              status: MotivationalNotificationPermissionStatus.denied,
              notificationsEnabled: true,
              channelEnabled: false,
              channelState: MotivationalNotificationChannelState.disabled,
              runtimePermissionGranted: true,
              canShowNotification: false,
              hasRequestedPermission: true,
              notificationManagerAvailable: true,
            );
        await controller.refreshPermission();
        await tester.pump();
        expect(find.text('Motivational channel disabled'), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('motivation_open_settings_button')),
        );
        await tester.pump();
        expect(repo.openSettingsCalls, 1);

        // Transition to app notifications disabled.
        repo.permissionSnapshot =
            const MotivationalNotificationPermissionSnapshot(
              status: MotivationalNotificationPermissionStatus.denied,
              notificationsEnabled: false,
              channelEnabled: true,
              channelState: MotivationalNotificationChannelState.enabled,
              runtimePermissionGranted: true,
              canShowNotification: false,
              hasRequestedPermission: true,
              notificationManagerAvailable: true,
            );
        await controller.refreshPermission();
        await tester.pump();
        expect(find.text('App notifications disabled'), findsOneWidget);

        // Transition to permanently denied / permission denied.
        repo.permissionSnapshot =
            const MotivationalNotificationPermissionSnapshot(
              status: MotivationalNotificationPermissionStatus.denied,
              notificationsEnabled: true,
              channelEnabled: true,
              channelState: MotivationalNotificationChannelState.enabled,
              runtimePermissionGranted: false,
              canShowNotification: false,
              hasRequestedPermission: true,
              notificationManagerAvailable: true,
            );
        await controller.refreshPermission();
        await tester.pump();
        expect(find.text('Permission denied'), findsOneWidget);

        // Transition to granted & channel enabled.
        repo.permissionSnapshot =
            const MotivationalNotificationPermissionSnapshot(
              status: MotivationalNotificationPermissionStatus.granted,
              notificationsEnabled: true,
              channelEnabled: true,
              channelState: MotivationalNotificationChannelState.enabled,
              runtimePermissionGranted: true,
              canShowNotification: true,
              hasRequestedPermission: true,
              notificationManagerAvailable: true,
            );
        await controller.refreshPermission();
        await tester.pump();
        expect(find.text('Notifications allowed'), findsOneWidget);
      },
    );

    testWidgets(
      'supports toggle, save, disable-preserving-schedule, discard, and back-navigation guard',
      (tester) async {
        final repo = FakeMotivationalNotificationRepository();
        final controller = MotivationalNotificationController(repository: repo);
        addTearDown(controller.dispose);
        await controller.syncOwner(_ownerA);

        await _pumpPage(tester, controller, withNavigatorHost: true);
        await tester.tap(
          find.byKey(const Key('open_motivation_settings_host')),
        );
        await tester.pumpAndSettle();

        // Enable toggle and increment count -> dirty state visible.
        final switchFinder = find.byKey(const Key('motivation_master_switch'));
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pump();
        await tester.tap(find.byKey(const Key('motivation_count_increment')));
        await tester.pump();

        expect(
          find.byKey(const Key('motivation_unsaved_indicator')),
          findsOneWidget,
        );

        // Attempting to pop prompts confirmation dialog.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Discard unsaved changes?'), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('motivation_discard_dialog_keep')),
        );
        await tester.pumpAndSettle();

        // Discard button resets draft cleanly.
        final discardBtn = find.byKey(const Key('motivation_discard_button'));
        await tester.ensureVisible(discardBtn);
        await tester.tap(discardBtn);
        await tester.pump();
        expect(find.text('3 notifications per day'), findsOneWidget);
        expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);

        // Enable, change count to 4, and save.
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pump();
        await tester.tap(find.byKey(const Key('motivation_count_increment')));
        await tester.pump();
        final saveBtn = find.byKey(const Key('motivation_save_button'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pump();
        await tester.pump();
        expect(
          find.byKey(const Key('motivation_save_success')),
          findsOneWidget,
        );
        expect(controller.settings.enabled, isTrue);
        expect(controller.settings.notificationsPerDay, 4);

        // Disable preserves saved count and hours.
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pump();
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pump();
        await tester.pump();
        expect(controller.settings.enabled, isFalse);
        expect(controller.settings.notificationsPerDay, 4);
      },
    );

    testWidgets('shows loading, unavailable, and save failure states cleanly', (
      tester,
    ) async {
      final loadCompleter =
          Completer<
            MotivationalNotificationResult<MotivationalNotificationState>
          >();
      final repo = FakeMotivationalNotificationRepository()
        ..onActivateOwner = (_) => loadCompleter.future;
      final controller = MotivationalNotificationController(repository: repo);
      addTearDown(controller.dispose);

      unawaited(controller.syncOwner(_ownerA));
      await _pumpPage(tester, controller);
      expect(find.byKey(const Key('motivation_loading_card')), findsOneWidget);

      loadCompleter.complete(
        MotivationalNotificationSuccess<MotivationalNotificationState>(
          repo.buildState(ownerUserId: _ownerA),
        ),
      );
      repo.activeOwnerUserId = _ownerA;
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('motivation_loading_card')), findsNothing);

      // Simulate save failure.
      repo.onSaveSettings = (_, _) async =>
          const MotivationalNotificationFailure<MotivationalNotificationState>(
            MotivationalNotificationFailureKind.storageError,
            message: 'Could not persist motivational settings.',
          );
      final switchFinder = find.byKey(const Key('motivation_master_switch'));
      await tester.ensureVisible(switchFinder);
      await tester.tap(switchFinder);
      await tester.pump();
      final saveBtn = find.byKey(const Key('motivation_save_button'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('motivation_error_banner')), findsOneWidget);
      expect(
        find.text('Could not persist motivational settings.'),
        findsOneWidget,
      );

      // Unsupported platform state.
      final unsupportedRepo = FakeMotivationalNotificationRepository(
        isSupported: false,
      );
      final unsupportedController = MotivationalNotificationController(
        repository: unsupportedRepo,
      );
      addTearDown(unsupportedController.dispose);
      await unsupportedController.syncOwner(_ownerA);
      await _pumpPage(tester, unsupportedController);
      expect(
        find.byKey(const Key('motivation_unavailable_banner')),
        findsOneWidget,
      );
    });

    testWidgets(
      'preserves dirty draft across background refresh, resets on owner switch, and refreshes status on resume',
      (tester) async {
        final repo = FakeMotivationalNotificationRepository()
          ..settingsByOwner[_ownerA] = const MotivationalNotificationSettings(
            enabled: false,
            startMinuteOfDay: 9 * 60,
            endMinuteOfDay: 20 * 60,
            notificationsPerDay: 3,
            minSpacingMinutes: 90,
          )
          ..settingsByOwner[_ownerB] = const MotivationalNotificationSettings(
            enabled: true,
            startMinuteOfDay: 8 * 60,
            endMinuteOfDay: 18 * 60,
            notificationsPerDay: 5,
            minSpacingMinutes: 90,
          );
        final controller = MotivationalNotificationController(repository: repo);
        addTearDown(controller.dispose);
        await controller.syncOwner(_ownerA);

        await _pumpPage(tester, controller);

        // Dirty the draft by toggling enabled and incrementing count to 4.
        final switchFinder = find.byKey(const Key('motivation_master_switch'));
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pump();
        await tester.tap(find.byKey(const Key('motivation_count_increment')));
        await tester.pump();
        expect(find.text('4 notifications per day'), findsOneWidget);
        expect(
          find.byKey(const Key('motivation_unsaved_indicator')),
          findsOneWidget,
        );

        // Simulate background state refresh on resume with different native settings.
        repo.settingsByOwner[_ownerA] = const MotivationalNotificationSettings(
          enabled: false,
          startMinuteOfDay: 10 * 60,
          endMinuteOfDay: 19 * 60,
          notificationsPerDay: 2,
          minSpacingMinutes: 90,
          scheduleRevision: 2,
        );
        final callsBeforeResume = repo.getStateCalls;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pump();

        expect(repo.getStateCalls, callsBeforeResume + 1);
        expect(repo.requestPermissionCalls, 0);
        // Dirty draft must remain untouched rather than being overwritten.
        expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);
        expect(find.text('4 notifications per day'), findsOneWidget);

        // Switching owner must discard owner A's draft and load owner B's state.
        await controller.syncOwner(_ownerB);
        await tester.pump();
        await tester.pump();
        expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);
        expect(find.text('5 notifications per day'), findsOneWidget);
        expect(
          find.byKey(const Key('motivation_unsaved_indicator')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'renders cleanly on a narrow 320px viewport with minimum tap targets',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = FakeMotivationalNotificationRepository();
        final controller = MotivationalNotificationController(repository: repo);
        addTearDown(controller.dispose);
        await controller.syncOwner(_ownerA);

        await _pumpPage(tester, controller);
        await tester.pump();

        expect(tester.takeException(), isNull);

        for (final key in const <Key>[
          Key('motivation_start_time'),
          Key('motivation_end_time'),
          Key('motivation_count_decrement'),
          Key('motivation_count_increment'),
          Key('motivation_save_button'),
        ]) {
          final finder = find.byKey(key);
          await tester.ensureVisible(finder);
          final size = tester.getSize(finder);
          expect(size.width, greaterThanOrEqualTo(48.0), reason: '$key width');
          expect(
            size.height,
            greaterThanOrEqualTo(48.0),
            reason: '$key height',
          );
        }
      },
    );
  });
}
