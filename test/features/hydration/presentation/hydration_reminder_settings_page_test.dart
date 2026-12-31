import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_reminder_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_reminder_settings.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_reminder_controller.dart';
import 'package:fittrack/features/hydration/presentation/hydration_reminder_scope.dart';
import 'package:fittrack/features/hydration/presentation/hydration_reminder_settings_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';
import 'package:fittrack/features/settings/domain/appearance_preference.dart';
import 'package:fittrack/features/settings/presentation/appearance_controller.dart';
import 'package:fittrack/features/settings/presentation/appearance_controller_scope.dart';
import 'package:fittrack/features/settings/presentation/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../support/fake_hydration_reminder_repository.dart';
import '../support/fake_hydration_repository.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174001';

Future<void> _setTimeViaPicker(
  WidgetTester tester, {
  required Key triggerKey,
  required int hour,
  required int minute,
}) async {
  await tester.ensureVisible(find.byKey(triggerKey));
  await tester.tap(find.byKey(triggerKey));
  await tester.pumpAndSettle();

  await tester.tap(find.byIcon(Icons.keyboard_outlined));
  await tester.pumpAndSettle();

  final fields = find.byType(TextFormField);
  expect(fields, findsNWidgets(2));
  await tester.enterText(fields.at(0), hour.toString().padLeft(2, '0'));
  await tester.enterText(fields.at(1), minute.toString().padLeft(2, '0'));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

void main() {
  Widget wrapPage({
    required HydrationReminderController controller,
    FakeHydrationRepository? hydration,
    ThemeData? theme,
    double textScale = 1.0,
    Widget? home,
  }) {
    final repo = hydration ?? FakeHydrationRepository();
    return FitTrackMotionScope(
      config: const FitTrackMotionConfig(reducedMotion: true),
      child: HydrationRepositoryScope(
        entries: repo.entryRepository,
        goals: repo.goalRepository,
        child: HydrationReminderScope(
          controller: controller,
          child: MaterialApp(
            theme: theme ?? AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                alwaysUse24HourFormat: true,
                disableAnimations: true,
                textScaler: TextScaler.linear(textScale),
              ),
              child: child!,
            ),
            home: home ?? const HydrationReminderSettingsPage(),
          ),
        ),
      ),
    );
  }

  group('HydrationReminderSettingsPage', () {
    testWidgets(
      'starts disabled by default, supports enable/disable without snooze buttons, and reports confirmation only after native save',
      (tester) async {
        final reminderRepo = FakeHydrationReminderRepository();
        final hydration = FakeHydrationRepository();
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydration.entryRepository,
          goalRepository: hydration.goalRepository,
          now: () => DateTime(2026, 12, 30, 10, 0),
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner);

        await tester.pumpWidget(
          wrapPage(controller: controller, hydration: hydration),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('hydration_reminder_enabled_switch')),
              )
              .value,
          isFalse,
        );
        expect(find.textContaining('Snooze 15m'), findsNothing);
        expect(find.textContaining('Snooze 30m'), findsNothing);
        expect(find.textContaining('Snooze 1h'), findsNothing);
        expect(
          find.byKey(const Key('hydration_reminder_explanation_card')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_diagnostic_section')),
          findsNothing,
        );
        expect(reminderRepo.requestPermissionCalls, 0);

        // Enabling marks unsaved changes; tapping Save reconciles natively.
        await tester.tap(
          find.byKey(const Key('hydration_reminder_enabled_switch')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('hydration_reminder_unsaved_indicator')),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('hydration_reminder_save')));
        await tester.pumpAndSettle();

        expect(reminderRepo.saveCalls, 1);
        expect(controller.settings.enabled, isTrue);
        expect(
          find.byKey(const Key('hydration_reminder_save_success')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('hydration_reminder_unsaved_indicator')),
          findsNothing,
        );

        // Toggling back off and saving cancels via disableAndCancel.
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_enabled_switch')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_reminder_enabled_switch')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('hydration_reminder_save')));
        await tester.pumpAndSettle();

        expect(reminderRepo.disableCalls, 1);
        expect(controller.settings.enabled, isFalse);
      },
    );

    testWidgets(
      'customizes overnight windows, rejects equal start/end times without silent adjustment, and never creates a hydration goal',
      (tester) async {
        final reminderRepo = FakeHydrationReminderRepository();
        final hydration = FakeHydrationRepository();
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydration.entryRepository,
          goalRepository: hydration.goalRepository,
          now: () => DateTime(2026, 12, 30, 10, 0),
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner);

        await tester.pumpWidget(
          wrapPage(controller: controller, hydration: hydration),
        );
        await tester.pumpAndSettle();

        // Missing daily goal displays 'Not set', never '0 ml'.
        expect(
          find.descendant(
            of: find.byKey(const Key('hydration_reminder_goal_summary')),
            matching: find.textContaining('Not set'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('0 ml'), findsNothing);

        // Equal start and end (08:00 and 08:00) shows validation error and blocks save.
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('hydration_reminder_end_time'),
          hour: 8,
          minute: 0,
        );
        expect(
          find.byKey(const Key('hydration_reminder_window_error')),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('hydration_reminder_save')));
        await tester.pumpAndSettle();
        expect(reminderRepo.saveCalls, 0);

        // Configure overnight window 22:00 -> 06:30 and select 30m interval.
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('hydration_reminder_start_time'),
          hour: 22,
          minute: 0,
        );
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('hydration_reminder_end_time'),
          hour: 6,
          minute: 30,
        );
        expect(
          find.byKey(const Key('hydration_reminder_window_error')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_overnight_badge')),
          findsOneWidget,
        );

        // All 4 production interval presets are available and selectable; 5m diagnostic is hidden.
        expect(HydrationReminderIntervalPreset.productionValues, hasLength(4));
        for (final preset in HydrationReminderIntervalPreset.productionValues) {
          expect(
            find.byKey(Key('hydration_reminder_interval_${preset.minutes}')),
            findsOneWidget,
          );
        }
        expect(
          find.byKey(const Key('hydration_reminder_interval_5')),
          findsNothing,
        );
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_interval_30')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_reminder_interval_30')),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_enabled_switch')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_reminder_enabled_switch')),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('hydration_reminder_save')));
        await tester.pumpAndSettle();

        expect(reminderRepo.saveCalls, 1);
        expect(controller.settings.startMinuteOfDay, 22 * 60);
        expect(controller.settings.endMinuteOfDay, 6 * 60 + 30);
        expect(controller.settings.intervalMinutes, 30);
        expect(controller.settings.crossesMidnight, isTrue);
        expect(hydration.goalCreateCalls, 0);
      },
    );

    testWidgets(
      'displays configured goal, prevents duplicate submissions while saving, and preserves saved settings on failure',
      (tester) async {
        final reminderRepo = FakeHydrationReminderRepository();
        final hydration = FakeHydrationRepository()
          ..goal = HydrationGoal(
            userId: _owner,
            targetMl: 2500,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          );
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydration.entryRepository,
          goalRepository: hydration.goalRepository,
          now: () => DateTime(2026, 12, 30, 10, 0),
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner);

        await tester.pumpWidget(
          wrapPage(controller: controller, hydration: hydration),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('hydration_reminder_goal_summary')),
            matching: find.textContaining('2,500 ml'),
          ),
          findsOneWidget,
        );

        // Hold save in flight and attempt duplicate tap.
        final saveGate =
            Completer<
              HydrationReminderResult<HydrationReminderSchedulingState>
            >();
        reminderRepo.saveGate = saveGate;

        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_interval_180')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_reminder_interval_180')),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_save')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('hydration_reminder_save')));
        await tester.pump();
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_save')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('hydration_reminder_save')));
        await tester.pump();

        expect(reminderRepo.saveCalls, 1);

        // Fail the in-flight save -> previous saved interval (60m) stays preserved and error displays.
        reminderRepo.saveGate = null;
        saveGate.complete(
          const HydrationReminderFailure<HydrationReminderSchedulingState>(
            HydrationReminderFailureKind.storageError,
          ),
        );
        await tester.pumpAndSettle();

        expect(controller.settings.intervalMinutes, 60);
        expect(
          find.byKey(const Key('hydration_reminder_save_error')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('hydration_reminder_save_success')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'renders all 10 permission and channel states accurately and prompts only on explicit tap',
      (tester) async {
        final states =
            <
              ({
                HydrationNotificationPermissionSnapshot permission,
                bool isSupported,
                String expectedTitle,
                bool expectAllowButton,
                bool expectSettingsButton,
              })
            >[
              (
                permission: const HydrationNotificationPermissionSnapshot(
                  status: HydrationNotificationPermissionStatus.granted,
                  notificationsEnabled: true,
                  channelEnabled: true,
                  runtimePermissionGranted: true,
                  canShowNotification: true,
                  hasRequestedPermission: true,
                  channelState: HydrationChannelState.enabled,
                ),
                isSupported: true,
                expectedTitle: 'Notifications allowed',
                expectAllowButton: false,
                expectSettingsButton: false,
              ),
              (
                permission: const HydrationNotificationPermissionSnapshot(
                  status: HydrationNotificationPermissionStatus.denied,
                  notificationsEnabled: true,
                  channelEnabled: true,
                  runtimePermissionGranted: false,
                  canShowNotification: false,
                  hasRequestedPermission: false,
                ),
                isSupported: true,
                expectedTitle: 'Permission not yet requested',
                expectAllowButton: true,
                expectSettingsButton: false,
              ),
              (
                permission: const HydrationNotificationPermissionSnapshot(
                  status: HydrationNotificationPermissionStatus.denied,
                  notificationsEnabled: true,
                  channelEnabled: true,
                  runtimePermissionGranted: false,
                  canShowNotification: false,
                  hasRequestedPermission: true,
                ),
                isSupported: true,
                expectedTitle: 'Notification permission denied',
                expectAllowButton: true,
                expectSettingsButton: true,
              ),
              (
                permission: const HydrationNotificationPermissionSnapshot(
                  status:
                      HydrationNotificationPermissionStatus.permanentlyDenied,
                  notificationsEnabled: true,
                  channelEnabled: true,
                  runtimePermissionGranted: false,
                  canShowNotification: false,
                  hasRequestedPermission: true,
                ),
                isSupported: true,
                expectedTitle: 'Permission blocked in system settings',
                expectAllowButton: false,
                expectSettingsButton: true,
              ),
              (
                permission: const HydrationNotificationPermissionSnapshot(
                  status: HydrationNotificationPermissionStatus.denied,
                  notificationsEnabled: false,
                  channelEnabled: true,
                  runtimePermissionGranted: true,
                  canShowNotification: false,
                ),
                isSupported: true,
                expectedTitle: 'App notifications are turned off',
                expectAllowButton: false,
                expectSettingsButton: true,
              ),
              (
                permission: const HydrationNotificationPermissionSnapshot(
                  status: HydrationNotificationPermissionStatus.denied,
                  notificationsEnabled: true,
                  channelEnabled: false,
                  runtimePermissionGranted: true,
                  canShowNotification: false,
                  channelState: HydrationChannelState.disabled,
                ),
                isSupported: true,
                expectedTitle: 'Hydration notification channel is blocked',
                expectAllowButton: false,
                expectSettingsButton: true,
              ),
              (
                permission: const HydrationNotificationPermissionSnapshot(
                  status: HydrationNotificationPermissionStatus.denied,
                  notificationsEnabled: true,
                  channelEnabled: false,
                  runtimePermissionGranted: true,
                  canShowNotification: false,
                  channelState: HydrationChannelState.missing,
                  errorCategory:
                      HydrationDiagnosticErrorCategory.channelMissing,
                ),
                isSupported: true,
                expectedTitle: 'Hydration notification channel is missing',
                expectAllowButton: false,
                expectSettingsButton: true,
              ),
              (
                permission: const HydrationNotificationPermissionSnapshot(
                  status: HydrationNotificationPermissionStatus.denied,
                  notificationsEnabled: true,
                  channelEnabled: false,
                  runtimePermissionGranted: true,
                  canShowNotification: false,
                  channelState: HydrationChannelState.error,
                  notificationManagerAvailable: true,
                  errorCategory:
                      HydrationDiagnosticErrorCategory.channelCheckFailed,
                ),
                isSupported: true,
                expectedTitle: 'Could not verify notification channel',
                expectAllowButton: false,
                expectSettingsButton: true,
              ),
              (
                permission: const HydrationNotificationPermissionSnapshot(
                  status: HydrationNotificationPermissionStatus.denied,
                  notificationsEnabled: false,
                  channelEnabled: false,
                  runtimePermissionGranted: true,
                  canShowNotification: false,
                  channelState: HydrationChannelState.error,
                  notificationManagerAvailable: false,
                  errorCategory: HydrationDiagnosticErrorCategory
                      .notificationManagerUnavailable,
                ),
                isSupported: true,
                expectedTitle: 'Notification service unavailable',
                expectAllowButton: false,
                expectSettingsButton: false,
              ),
              (
                permission:
                    const HydrationNotificationPermissionSnapshot.unavailable(),
                isSupported: false,
                expectedTitle: 'Unsupported on this platform',
                expectAllowButton: false,
                expectSettingsButton: false,
              ),
            ];

        for (final entry in states) {
          final reminderRepo = FakeHydrationReminderRepository(
            isSupported: entry.isSupported,
          )..permission = entry.permission;
          final controller = HydrationReminderController(
            reminderRepository: reminderRepo,
            now: () => DateTime(2026, 12, 30, 10, 0),
          );
          await controller.syncOwner(_owner, syncProgress: false);

          await tester.pumpWidget(wrapPage(controller: controller));
          await tester.pumpAndSettle();

          expect(find.text('Notifications'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(const Key('hydration_permission_status')),
              matching: find.text(entry.expectedTitle),
              matchRoot: true,
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('hydration_permission_description')),
            findsOneWidget,
          );
          expect(reminderRepo.requestPermissionCalls, 0);

          if (entry.expectAllowButton) {
            expect(
              find.byKey(const Key('hydration_permission_allow_button')),
              findsOneWidget,
            );
            await tester.ensureVisible(
              find.byKey(const Key('hydration_permission_allow_button')),
            );
            await tester.tap(
              find.byKey(const Key('hydration_permission_allow_button')),
            );
            await tester.pumpAndSettle();
            expect(reminderRepo.requestPermissionCalls, 1);
          } else {
            expect(
              find.byKey(const Key('hydration_permission_allow_button')),
              findsNothing,
            );
          }

          if (entry.expectSettingsButton) {
            expect(
              find.byKey(
                const Key('hydration_permission_open_settings_button'),
              ),
              findsOneWidget,
            );
            await tester.ensureVisible(
              find.byKey(
                const Key('hydration_permission_open_settings_button'),
              ),
            );
            await tester.tap(
              find.byKey(
                const Key('hydration_permission_open_settings_button'),
              ),
            );
            await tester.pumpAndSettle();
            expect(reminderRepo.openNotificationSettingsCalls, 1);
          } else {
            expect(
              find.byKey(
                const Key('hydration_permission_open_settings_button'),
              ),
              findsNothing,
            );
          }

          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );

    testWidgets(
      'supports narrow 320px layout with 2.0x text scaling in light/dark themes and opens from SettingsPage & HydrationPage',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final reminderRepo = FakeHydrationReminderRepository();
        final hydration = FakeHydrationRepository();
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydration.entryRepository,
          goalRepository: hydration.goalRepository,
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner);

        for (final theme in <ThemeData>[AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            wrapPage(
              controller: controller,
              hydration: hydration,
              theme: theme,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('hydration_reminder_config_card')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }

        // Verify entry from SettingsPage without altering SettingsPage dividers.
        final appearance = AppearanceController(
          FakeAppearancePreferenceRepository(
            stored: AppearancePreference.system,
          ),
        );
        addTearDown(appearance.dispose);
        await appearance.load();

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: AppearanceControllerScope(
              controller: appearance,
              child: HydrationRepositoryScope(
                entries: hydration.entryRepository,
                goals: hydration.goalRepository,
                child: HydrationReminderScope(
                  controller: controller,
                  child: MaterialApp(
                    theme: AppTheme.light,
                    home: SettingsPage(onEditProfile: () {}),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.widgetList<Divider>(find.byType(Divider)), hasLength(3));
        await tester.ensureVisible(
          find.byKey(const Key('settings_hydration_reminders')),
        );
        await tester.tap(find.byKey(const Key('settings_hydration_reminders')));
        await tester.pumpAndSettle();
        expect(find.byType(HydrationReminderSettingsPage), findsOneWidget);

        // Verify quick entry from HydrationPage AppBar.
        await tester.pumpWidget(
          wrapPage(
            controller: controller,
            hydration: hydration,
            home: HydrationPage(
              entryRepository: hydration.entryRepository,
              goalRepository: hydration.goalRepository,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('hydration_open_reminders')));
        await tester.pumpAndSettle();
        expect(find.byType(HydrationReminderSettingsPage), findsOneWidget);
      },
    );

    testWidgets(
      'refreshes full native state on open, resume, and manual refresh without displaying delivery diagnostics',
      (tester) async {
        final now = DateTime(2026, 12, 30, 10, 0);
        final receivedAt = DateTime(2026, 12, 30, 9, 30);
        final postedAt = DateTime(2026, 12, 30, 9, 31);
        final repo = FakeHydrationReminderRepository()
          ..preservedSettingsByOwner[_owner] = HydrationReminderSettings(
            enabled: true,
          )
          ..snapshotsByOwner[_owner] = HydrationDailySnapshot(
            dateKey: '2026-12-30',
            consumedMl: 1350,
            targetMl: 2750,
          )
          ..lastDeliveryOutcome = HydrationDeliveryOutcome.notificationPosted
          ..lastAlarmReceivedEpochMs = receivedAt.millisecondsSinceEpoch
          ..lastNotificationPostedEpochMs = postedAt.millisecondsSinceEpoch;
        repo.now = () => now;
        final controller = HydrationReminderController(
          reminderRepository: repo,
          now: () => now,
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner, syncProgress: false);

        await tester.pumpWidget(wrapPage(controller: controller));
        await tester.pumpAndSettle();

        // Opening the page refreshes full native scheduling state.
        expect(repo.getSchedulingStateCalls, 1);
        expect(
          find.byKey(const Key('hydration_reminder_explanation_card')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_delivery_diagnostics')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_schedule_status')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_delivery_history')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_delivery_empty')),
          findsNothing,
        );

        // Resuming the app refreshes full native scheduling state.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(repo.getSchedulingStateCalls, 2);

        // Tapping Refresh status triggers full scheduling state refresh.
        await tester.ensureVisible(
          find.byKey(const Key('hydration_permission_refresh_button')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_permission_refresh_button')),
        );
        await tester.pumpAndSettle();
        expect(repo.getSchedulingStateCalls, 3);
      },
    );

    testWidgets(
      'hides diagnostic testing and How reminders work sections while keeping revised copy and all four production intervals',
      (tester) async {
        final reminderRepo = FakeHydrationReminderRepository();
        final hydration = FakeHydrationRepository();
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydration.entryRepository,
          goalRepository: hydration.goalRepository,
          now: () => DateTime(2026, 12, 30, 10, 0),
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner);

        await tester.pumpWidget(
          wrapPage(controller: controller, hydration: hydration),
        );
        await tester.pumpAndSettle();

        // Revised plain-language header, permission, and scheduling copy.
        expect(find.text('Hydration reminders'), findsOneWidget);
        expect(find.text('Smart hydration reminders'), findsOneWidget);
        expect(
          find.text(
            'Set reminders to help you drink water throughout the day.',
          ),
          findsOneWidget,
        );
        expect(find.text('Notifications'), findsOneWidget);
        expect(
          find.text(
            'You\'re all set. Hydration reminders can appear on your phone.',
          ),
          findsOneWidget,
        );
        expect(find.text('Reminder schedule'), findsOneWidget);
        expect(
          find.text(
            'Choose when and how often you\'d like to be reminded to drink water.',
          ),
          findsOneWidget,
        );
        expect(find.text('Active time window'), findsOneWidget);
        expect(
          find.text('Set the hours when you want to receive reminders.'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Start time is when reminders can begin. End time is when they stop for the day, and overnight windows can continue past midnight.',
          ),
          findsOneWidget,
        );
        expect(find.text('Reminder interval'), findsOneWidget);

        // All four normal production intervals remain available.
        for (final label in const [
          'Every 30 minutes',
          'Every 1 hour',
          'Every 2 hours',
          'Every 3 hours',
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        for (final minutes in const [30, 60, 120, 180]) {
          expect(
            find.byKey(Key('hydration_reminder_interval_$minutes')),
            findsOneWidget,
          );
        }

        // Diagnostic testing UI is completely absent.
        expect(
          find.byKey(const Key('hydration_reminder_diagnostic_section')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_diagnostic_notice')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_interval_5')),
          findsNothing,
        );
        expect(find.text('Diagnostic testing (Temporary)'), findsNothing);
        expect(find.text('5 minutes (Diagnostic Only)'), findsNothing);

        // Entire How reminders work card and its sub-sections are absent.
        expect(find.text('How reminders work'), findsNothing);
        expect(
          find.byKey(const Key('hydration_reminder_explanation_card')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_schedule_status')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_delivery_diagnostics')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_delivery_history')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_delivery_empty')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'supports toggling daily-goal pause and resetting unsaved draft edits without saving',
      (tester) async {
        final reminderRepo = FakeHydrationReminderRepository();
        final hydration = FakeHydrationRepository()
          ..goal = HydrationGoal(
            userId: _owner,
            targetMl: 2500,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          );
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydration.entryRepository,
          goalRepository: hydration.goalRepository,
          now: () => DateTime(2026, 12, 30, 10, 0),
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner);

        await tester.pumpWidget(
          wrapPage(controller: controller, hydration: hydration),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('hydration_reminder_pause_goal_switch')),
              )
              .value,
          isTrue,
        );
        expect(find.byKey(const Key('hydration_reminder_reset')), findsNothing);

        // Modify both pause-on-goal and interval, then verify Reset restores saved values.
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_interval_120')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_reminder_interval_120')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_pause_goal_switch')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_reminder_pause_goal_switch')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('hydration_reminder_unsaved_indicator')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('hydration_reminder_pause_goal_switch')),
              )
              .value,
          isFalse,
        );

        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_reset')),
        );
        await tester.tap(find.byKey(const Key('hydration_reminder_reset')));
        await tester.pumpAndSettle();

        expect(reminderRepo.saveCalls, 0);
        expect(
          find.byKey(const Key('hydration_reminder_unsaved_indicator')),
          findsNothing,
        );
        expect(find.byKey(const Key('hydration_reminder_reset')), findsNothing);
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('hydration_reminder_pause_goal_switch')),
              )
              .value,
          isTrue,
        );
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const Key('hydration_reminder_interval_60')),
              )
              .selected,
          isTrue,
        );

        // Toggle pause-on-goal off and save to confirm persistence.
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_pause_goal_switch')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_reminder_pause_goal_switch')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('hydration_reminder_save')));
        await tester.pumpAndSettle();

        expect(reminderRepo.saveCalls, 1);
        expect(controller.settings.pauseWhenDailyGoalReached, isFalse);
        expect(controller.settings.intervalMinutes, 60);
      },
    );
  });
}
