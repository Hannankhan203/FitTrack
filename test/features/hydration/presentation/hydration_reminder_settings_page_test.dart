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
          findsOneWidget,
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

        // All 4 interval presets are available and selectable.
        for (final preset in HydrationReminderIntervalPreset.values) {
          expect(
            find.byKey(Key('hydration_reminder_interval_${preset.minutes}')),
            findsOneWidget,
          );
        }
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

          expect(
            find.descendant(
              of: find.byKey(const Key('hydration_permission_status')),
              matching: find.text(entry.expectedTitle),
              matchRoot: true,
            ),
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
      'derives scheduling status from persisted native state across all 6 priority levels',
      (tester) async {
        final now = DateTime(2026, 12, 30, 10, 0);
        final persistedTrigger = DateTime(2026, 12, 30, 11, 15);
        final recomputedTrigger = DateTime(2026, 12, 30, 14, 45);

        Future<String> renderStatus({
          required bool enabled,
          bool goalReached = false,
          HydrationNotificationPermissionSnapshot? permission,
          bool? hasPendingAlarm = true,
          int? persistedEpochMs,
          int? candidateEpochMs,
          HydrationScheduleSyncStatus? scheduleStatus,
          HydrationDiagnosticErrorCategory? errorCategory,
          HydrationDeliveryOutcome? scheduleOutcome,
          HydrationDiagnosticErrorCategory? scheduleErrorCategory,
        }) async {
          final repo = FakeHydrationReminderRepository()
            ..preservedSettingsByOwner[_owner] = HydrationReminderSettings(
              enabled: enabled,
              pauseWhenDailyGoalReached: true,
            )
            ..hasPendingAlarmOverride = hasPendingAlarm
            ..useNextPlannedTriggerOverride = true
            ..nextPlannedTriggerEpochMsOverride = persistedEpochMs
            ..useNextTriggerOverride = true
            ..nextTriggerEpochMsOverride = candidateEpochMs
            ..scheduleStatusOverride = scheduleStatus
            ..lastErrorCategory = errorCategory
            ..lastScheduleOutcome = scheduleOutcome
            ..lastScheduleErrorCategory = scheduleErrorCategory;
          repo.now = () => now;
          if (permission != null) {
            repo.permission = permission;
          }
          if (goalReached) {
            repo.snapshotsByOwner[_owner] = HydrationDailySnapshot(
              dateKey: '2026-12-30',
              consumedMl: 2500,
              targetMl: 2500,
            );
          }
          final controller = HydrationReminderController(
            reminderRepository: repo,
            now: () => now,
          );
          await controller.syncOwner(_owner, syncProgress: false);
          await tester.pumpWidget(wrapPage(controller: controller));
          await tester.pumpAndSettle();

          final textWidget = tester.widget<Text>(
            find.descendant(
              of: find.byKey(const Key('hydration_reminder_schedule_status')),
              matching: find.byType(Text),
            ),
          );
          final text = textWidget.data ?? '';
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
          return text;
        }

        // 1. Disabled wins over missing alarm/permission.
        expect(
          await renderStatus(
            enabled: false,
            hasPendingAlarm: false,
            scheduleStatus: HydrationScheduleSyncStatus.scheduleFailed,
          ),
          contains('turned off'),
        );

        // 2. Goal reached wins over missing alarm/permission.
        expect(
          await renderStatus(
            enabled: true,
            goalReached: true,
            hasPendingAlarm: false,
            permission: const HydrationNotificationPermissionSnapshot(
              status: HydrationNotificationPermissionStatus.denied,
              notificationsEnabled: true,
              channelEnabled: true,
              runtimePermissionGranted: false,
              canShowNotification: false,
              hasRequestedPermission: true,
            ),
          ),
          contains('daily goal is met'),
        );

        // 3. Permission denied wins over missing alarm.
        expect(
          await renderStatus(
            enabled: true,
            hasPendingAlarm: false,
            permission: const HydrationNotificationPermissionSnapshot(
              status: HydrationNotificationPermissionStatus.denied,
              notificationsEnabled: true,
              channelEnabled: true,
              runtimePermissionGranted: false,
              canShowNotification: false,
              hasRequestedPermission: true,
            ),
          ),
          contains('notification permission is required'),
        );

        // 4a. App notifications disabled.
        expect(
          await renderStatus(
            enabled: true,
            hasPendingAlarm: false,
            permission: const HydrationNotificationPermissionSnapshot(
              status: HydrationNotificationPermissionStatus.denied,
              notificationsEnabled: false,
              channelEnabled: true,
              runtimePermissionGranted: true,
              canShowNotification: false,
            ),
          ),
          contains('FitTrack notifications are turned off'),
        );

        // 4b. Channel blocked vs channel missing vs channel/manager error.
        const blockedChannelPermission =
            HydrationNotificationPermissionSnapshot(
              status: HydrationNotificationPermissionStatus.denied,
              notificationsEnabled: true,
              channelEnabled: false,
              runtimePermissionGranted: true,
              canShowNotification: false,
              channelState: HydrationChannelState.disabled,
            );
        const missingChannelPermission =
            HydrationNotificationPermissionSnapshot(
              status: HydrationNotificationPermissionStatus.denied,
              notificationsEnabled: true,
              channelEnabled: false,
              runtimePermissionGranted: true,
              canShowNotification: false,
              channelState: HydrationChannelState.missing,
              errorCategory: HydrationDiagnosticErrorCategory.channelMissing,
            );
        const managerUnavailablePermission =
            HydrationNotificationPermissionSnapshot(
              status: HydrationNotificationPermissionStatus.denied,
              notificationsEnabled: false,
              channelEnabled: false,
              runtimePermissionGranted: true,
              canShowNotification: false,
              channelState: HydrationChannelState.error,
              notificationManagerAvailable: false,
              errorCategory: HydrationDiagnosticErrorCategory
                  .notificationManagerUnavailable,
            );
        expect(
          await renderStatus(
            enabled: true,
            permission: blockedChannelPermission,
          ),
          contains('channel is turned off'),
        );
        expect(
          await renderStatus(
            enabled: true,
            permission: missingChannelPermission,
          ),
          contains('channel is missing'),
        );
        expect(
          await renderStatus(
            enabled: true,
            permission: managerUnavailablePermission,
          ),
          contains('notification services are unavailable'),
        );

        // 5a. Missing pending alarm must never show Active even when recomputed candidate exists.
        final missingAlarmStatus = await renderStatus(
          enabled: true,
          hasPendingAlarm: false,
          persistedEpochMs: persistedTrigger.millisecondsSinceEpoch,
          candidateEpochMs: recomputedTrigger.millisecondsSinceEpoch,
          scheduleStatus: HydrationScheduleSyncStatus.scheduled,
        );
        expect(missingAlarmStatus, contains('Scheduling problem'));
        expect(missingAlarmStatus, isNot(contains('Active')));

        // 5b. Missing persisted trigger must never show Active from recomputed candidate.
        final missingPersistedStatus = await renderStatus(
          enabled: true,
          hasPendingAlarm: true,
          persistedEpochMs: null,
          candidateEpochMs: recomputedTrigger.millisecondsSinceEpoch,
          scheduleStatus: HydrationScheduleSyncStatus.scheduled,
        );
        expect(missingPersistedStatus, contains('Scheduling problem'));
        expect(missingPersistedStatus, isNot(contains('Active')));
        expect(missingPersistedStatus, isNot(contains('14:45')));

        // 5c. schedule_failed must never show Active.
        final failedStatus = await renderStatus(
          enabled: true,
          hasPendingAlarm: true,
          persistedEpochMs: persistedTrigger.millisecondsSinceEpoch,
          candidateEpochMs: recomputedTrigger.millisecondsSinceEpoch,
          scheduleStatus: HydrationScheduleSyncStatus.scheduleFailed,
        );
        expect(failedStatus, contains('Scheduling problem'));
        expect(failedStatus, isNot(contains('Active')));

        // 5d. nextAlarmScheduleFailed outcome blocks Active status.
        final failedScheduleOutcomeStatus = await renderStatus(
          enabled: true,
          hasPendingAlarm: true,
          persistedEpochMs: persistedTrigger.millisecondsSinceEpoch,
          candidateEpochMs: recomputedTrigger.millisecondsSinceEpoch,
          scheduleStatus: HydrationScheduleSyncStatus.scheduled,
          scheduleOutcome: HydrationDeliveryOutcome.nextAlarmScheduleFailed,
          scheduleErrorCategory:
              HydrationDiagnosticErrorCategory.alarmManagerUnavailable,
        );
        expect(failedScheduleOutcomeStatus, contains('Scheduling problem'));
        expect(failedScheduleOutcomeStatus, isNot(contains('Active')));

        // 6. Active uses persisted nextPlannedTriggerEpochMs, NOT recomputed candidate.
        final activeStatus = await renderStatus(
          enabled: true,
          hasPendingAlarm: true,
          persistedEpochMs: persistedTrigger.millisecondsSinceEpoch,
          candidateEpochMs: recomputedTrigger.millisecondsSinceEpoch,
          scheduleStatus: HydrationScheduleSyncStatus.scheduled,
        );
        expect(activeStatus, contains('Active'));
        expect(activeStatus, contains('11:15'));
        expect(activeStatus, isNot(contains('14:45')));
      },
    );

    testWidgets(
      'displays privacy-safe delivery diagnostics and refreshes full native state on open, manual refresh, and resume',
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

        final diagnosticsFinder = find.byKey(
          const Key('hydration_reminder_delivery_diagnostics'),
        );
        expect(diagnosticsFinder, findsOneWidget);
        final diagText = tester
            .widget<Text>(
              find
                  .descendant(
                    of: diagnosticsFinder,
                    matching: find.byType(Text),
                  )
                  .last,
            )
            .data!;
        expect(diagText, contains('9:31 AM'));
        expect(diagText, contains('9:30 AM'));
        // Privacy: never expose internal IDs, owner UUID, intake, or target.
        expect(diagText, isNot(contains('notification_posted')));
        expect(diagText, isNot(contains(_owner)));
        expect(diagText, isNot(contains('1350')));
        expect(diagText, isNot(contains('1,350')));
        expect(diagText, isNot(contains('2750')));
        expect(diagText, isNot(contains('2,750')));

        // Simulate native alarm missing while app is backgrounded, then resume.
        repo
          ..hasPendingAlarmOverride = false
          ..scheduleStatusOverride = HydrationScheduleSyncStatus.scheduleFailed
          ..lastDeliveryOutcome =
              HydrationDeliveryOutcome.nextAlarmScheduleFailed
          ..lastErrorCategory = HydrationDiagnosticErrorCategory.alarmMissing;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(repo.getSchedulingStateCalls, 2);
        expect(
          find.descendant(
            of: find.byKey(const Key('hydration_reminder_schedule_status')),
            matching: find.textContaining('Scheduling problem'),
          ),
          findsOneWidget,
        );
        final failedDiagText = tester
            .widget<Text>(
              find
                  .descendant(
                    of: diagnosticsFinder,
                    matching: find.byType(Text),
                  )
                  .last,
            )
            .data!;
        expect(failedDiagText, isNot(contains('alarm_missing')));
        expect(failedDiagText, isNot(contains('next_alarm_schedule_failed')));
        expect(failedDiagText, contains('pending reminder alarm'));

        // Tapping Refresh status triggers full scheduling state refresh and recovers.
        repo
          ..hasPendingAlarmOverride = true
          ..scheduleStatusOverride = HydrationScheduleSyncStatus.scheduled
          ..lastDeliveryOutcome = HydrationDeliveryOutcome.alarmScheduled
          ..lastErrorCategory = null;
        await tester.ensureVisible(
          find.byKey(const Key('hydration_permission_refresh_button')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_permission_refresh_button')),
        );
        await tester.pumpAndSettle();

        expect(repo.getSchedulingStateCalls, 3);
        expect(
          find.descendant(
            of: find.byKey(const Key('hydration_reminder_schedule_status')),
            matching: find.textContaining('Active'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'displays empty diagnostics state, separated schedule failure from last delivery, and bounded chronological event history without overflow or leaks',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime(2026, 12, 30, 12, 0);
        final repo = FakeHydrationReminderRepository()..now = () => now;
        final controller = HydrationReminderController(
          reminderRepository: repo,
          now: () => now,
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner, syncProgress: false);

        // 1. Empty state when signed in and no diagnostics/history exist.
        await tester.pumpWidget(
          wrapPage(controller: controller, textScale: 2.0),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('hydration_reminder_delivery_empty')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('hydration_reminder_delivery_diagnostics')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('hydration_reminder_delivery_history')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        // 2. Populate separated delivery success + next-alarm schedule failure + >20 unsorted events.
        final baseTime = DateTime(2026, 12, 30, 8, 0);
        final generatedHistory = <HydrationDeliveryEvent>[
          for (var i = 22; i >= 0; i--)
            HydrationDeliveryEvent(
              eventEpochMs: baseTime
                  .add(Duration(minutes: i * 10))
                  .millisecondsSinceEpoch,
              plannedSlotEpochMs: baseTime
                  .add(Duration(minutes: i * 10))
                  .millisecondsSinceEpoch,
              outcome: switch (i % 5) {
                0 => HydrationDeliveryOutcome.alarmScheduled,
                1 => HydrationDeliveryOutcome.alarmReceived,
                2 => HydrationDeliveryOutcome.notificationPosted,
                3 => HydrationDeliveryOutcome.suppressedOutsideActiveWindow,
                _ => HydrationDeliveryOutcome.nextAlarmScheduleFailed,
              },
              errorCategory: i % 5 == 4
                  ? HydrationDiagnosticErrorCategory.alarmManagerUnavailable
                  : null,
            ),
        ];

        repo
          ..preservedSettingsByOwner[_owner] = HydrationReminderSettings(
            enabled: true,
          )
          ..snapshotsByOwner[_owner] = HydrationDailySnapshot(
            dateKey: '2026-12-30',
            consumedMl: 950,
            targetMl: 2500,
          )
          ..lastDeliveryOutcome = HydrationDeliveryOutcome.notificationPosted
          ..lastNotificationPostedEpochMs = DateTime(
            2026,
            12,
            30,
            11,
            20,
          ).millisecondsSinceEpoch
          ..lastScheduleOutcome =
              HydrationDeliveryOutcome.nextAlarmScheduleFailed
          ..lastScheduleErrorCategory =
              HydrationDiagnosticErrorCategory.alarmManagerUnavailable
          ..lastScheduleUpdatedEpochMs = DateTime(
            2026,
            12,
            30,
            11,
            21,
          ).millisecondsSinceEpoch
          ..deliveryEventHistory = generatedHistory;

        await controller.refreshSchedulingState();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('hydration_reminder_delivery_empty')),
          findsNothing,
        );
        final diagFinder = find.byKey(
          const Key('hydration_reminder_delivery_diagnostics'),
        );
        expect(diagFinder, findsOneWidget);
        final diagText = tester
            .widget<Text>(
              find.descendant(of: diagFinder, matching: find.byType(Text)).last,
            )
            .data!;
        expect(diagText, contains('11:20 AM'));
        expect(diagText, contains('system alarm services were unavailable'));
        expect(diagText, isNot(contains('notification_posted')));
        expect(diagText, isNot(contains('alarm_manager_unavailable')));
        expect(diagText, isNot(contains(_owner)));
        expect(diagText, isNot(contains('950')));
        expect(diagText, isNot(contains('2,500')));

        final historyFinder = find.byKey(
          const Key('hydration_reminder_delivery_history'),
        );
        expect(historyFinder, findsOneWidget);
        // Bounded to latest 20 entries in chronological ascending order (indices 3..22 -> 8:30 AM .. 11:40 AM).
        expect(
          find.byKey(const Key('hydration_delivery_event_0')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('hydration_delivery_event_19')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('hydration_delivery_event_20')),
          findsNothing,
        );
        final firstEventText = tester
            .widget<Text>(find.byKey(const Key('hydration_delivery_event_0')))
            .data!;
        final lastEventText = tester
            .widget<Text>(find.byKey(const Key('hydration_delivery_event_19')))
            .data!;
        expect(firstEventText, contains('8:30 AM'));
        expect(firstEventText, contains('outside active window'));
        expect(lastEventText, contains('11:40 AM'));
        expect(lastEventText, isNot(contains(_owner)));
        expect(lastEventText, isNot(contains('alarm_scheduled')));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'separates temporary 5-minute diagnostic option from normal intervals, documents Android deferral, and restores normal intervals cleanly',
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

        final diagSection = find.byKey(
          const Key('hydration_reminder_diagnostic_section'),
        );
        expect(diagSection, findsOneWidget);
        expect(
          find.descendant(
            of: diagSection,
            matching: find.text('5 minutes (Diagnostic Only)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: diagSection,
            matching: find.byKey(const Key('hydration_reminder_interval_5')),
          ),
          findsOneWidget,
        );
        // Normal production presets stay outside the separated diagnostic box.
        for (final preset in HydrationReminderIntervalPreset.productionValues) {
          expect(
            find.byKey(Key('hydration_reminder_interval_${preset.minutes}')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: diagSection,
              matching: find.byKey(
                Key('hydration_reminder_interval_${preset.minutes}'),
              ),
            ),
            findsNothing,
          );
        }
        final noticeFinder = find.descendant(
          of: diagSection,
          matching: find.byKey(const Key('hydration_reminder_diagnostic_notice')),
        );
        expect(noticeFinder, findsOneWidget);
        final noticeText = tester.widget<Text>(noticeFinder).data!;
        expect(noticeText, contains('inexact alarms'));
        expect(noticeText, contains('Doze'));
        expect(noticeText, contains('battery restrictions'));

        // Activate 5-minute diagnostic mode and save.
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_enabled_switch')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_reminder_enabled_switch')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_interval_5')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_reminder_interval_5')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('hydration_reminder_save')));
        await tester.pumpAndSettle();

        expect(controller.settings.enabled, isTrue);
        expect(controller.settings.intervalMinutes, 5);
        expect(
          controller.settings.intervalPreset,
          HydrationReminderIntervalPreset.every5MinutesDiagnostic,
        );

        // Return to normal 60-minute interval and save.
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_interval_60')),
        );
        await tester.tap(
          find.byKey(const Key('hydration_reminder_interval_60')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('hydration_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('hydration_reminder_save')));
        await tester.pumpAndSettle();

        expect(controller.settings.enabled, isTrue);
        expect(controller.settings.intervalMinutes, 60);
        expect(
          controller.settings.intervalPreset,
          HydrationReminderIntervalPreset.every60Minutes,
        );
      },
    );
  });
}
