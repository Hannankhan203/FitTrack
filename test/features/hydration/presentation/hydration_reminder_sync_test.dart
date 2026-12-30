import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_reminder_settings.dart';
import 'package:fittrack/features/hydration/domain/hydration_values.dart';
import 'package:fittrack/features/hydration/presentation/hydration_goal_form_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_reminder_controller.dart';
import 'package:fittrack/features/hydration/presentation/hydration_reminder_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_notification_preferences_repository.dart';
import '../support/fake_hydration_repository.dart';
import 'hydration_reminder_controller_test.dart';

void main() {
  Future<void> pumpFrames(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
  }

  group('HydrationReminderScope UI mutation sync', () {
    late FakeHydrationRepository hydrationRepo;
    late FakeHydrationReminderRepository reminderRepo;
    late HydrationReminderController reminderController;

    setUp(() {
      hydrationRepo = FakeHydrationRepository();
      reminderRepo = FakeHydrationReminderRepository()
        ..preservedSettingsByOwner[hydrationUiOwner] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 60,
          pauseWhenDailyGoalReached: true,
        );
      reminderController = HydrationReminderController(
        reminderRepository: reminderRepo,
        entryRepository: hydrationRepo.entryRepository,
        goalRepository: hydrationRepo.goalRepository,
      );
    });

    tearDown(() {
      reminderController.dispose();
    });

    Widget wrapHydrationPage({DateTime? initialDate}) => FitTrackMotionScope(
      config: const FitTrackMotionConfig(reducedMotion: true),
      child: HydrationReminderScope(
        controller: reminderController,
        child: MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: HydrationPage(
            entryRepository: hydrationRepo.entryRepository,
            goalRepository: hydrationRepo.goalRepository,
            initialDate: initialDate,
          ),
        ),
      ),
    );

    Finder entryMenuButton(String entryId) => find.descendant(
      of: find.descendant(
        of: find.byKey(Key('hydration_entry_$entryId')),
        matching: find.byType(PopupMenuButton<String>),
      ),
      matching: find.byType(IconButton),
    );

    Future<void> dismissActiveSnackBar(WidgetTester tester) async {
      // AppTheme.light uses SnackBarBehavior.floating, which can overlap the
      // bottom-most entry menu button in the default 800x600 test viewport.
      ScaffoldMessenger.of(
        tester.element(find.byType(HydrationPage)),
      ).hideCurrentSnackBar();
      await pumpFrames(tester);
    }

    testWidgets(
      'HydrationPage intake create, edit, and delete sync progress and goal pause/resume',
      (tester) async {
        final now = DateTime.now();
        reminderRepo.now = () => now;
        hydrationRepo.goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 700,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        );
        await reminderController.syncOwner(hydrationUiOwner);
        expect(reminderController.isDailyGoalPaused, isFalse);

        await tester.pumpWidget(wrapHydrationPage());
        await pumpFrames(tester);
        expect(find.byKey(const Key('hydration_loading')), findsNothing);

        // 1) Log 750 ml -> reaches 700 ml goal and pauses today's reminders.
        final preset750 = find.byKey(const Key('hydration_preset_750'));
        await tester.ensureVisible(preset750);
        await tester.tap(preset750);
        final addButton = find.byKey(const Key('hydration_add_entry'));
        await tester.ensureVisible(addButton);
        await tester.tap(addButton);
        await pumpFrames(tester);
        await reminderController.waitForPendingOperations();
        await tester.pump();

        expect(reminderController.hydrationSnapshot?.consumedMl, 750);
        expect(reminderController.hydrationSnapshot?.targetMl, 700);
        expect(reminderController.isDailyGoalPaused, isTrue);

        // 2) Edit entry down to 400 ml -> drops below goal and resumes reminders.
        await dismissActiveSnackBar(tester);
        final createdEntry = hydrationRepo.records.single;
        final manageEntry = entryMenuButton(createdEntry.id);
        expect(manageEntry, findsOneWidget);
        await tester.ensureVisible(manageEntry);
        await pumpFrames(tester);
        await tester.tap(manageEntry);
        await pumpFrames(tester);
        await tester.tap(find.text('Edit amount'));
        await pumpFrames(tester);
        await tester.enterText(
          find.byKey(const Key('hydration_dialog_amount')),
          '400',
        );
        await tester.tap(find.byKey(const Key('hydration_dialog_save')));
        await pumpFrames(tester);
        await reminderController.waitForPendingOperations();
        await tester.pump();

        expect(reminderController.hydrationSnapshot?.consumedMl, 400);
        expect(reminderController.isDailyGoalPaused, isFalse);

        // 3) Delete entry -> syncs 0 ml explicitly.
        await dismissActiveSnackBar(tester);
        final updatedEntry = hydrationRepo.records.single;
        final manageUpdated = entryMenuButton(updatedEntry.id);
        expect(manageUpdated, findsOneWidget);
        await tester.ensureVisible(manageUpdated);
        await pumpFrames(tester);
        await tester.tap(manageUpdated);
        await pumpFrames(tester);
        await tester.tap(find.text('Delete').last);
        await pumpFrames(tester);
        await tester.tap(find.text('Delete').last);
        await pumpFrames(tester);
        await reminderController.waitForPendingOperations();
        await tester.pump();

        expect(reminderController.hydrationSnapshot?.consumedMl, 0);
        expect(reminderController.hydrationSnapshot?.dateKey, isNotNull);
        expect(reminderController.isDailyGoalPaused, isFalse);
      },
    );

    testWidgets(
      'HydrationPage goal update syncs goal-reached pause immediately',
      (tester) async {
        final now = DateTime.now();
        reminderRepo.now = () => now;
        hydrationRepo.records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174011',
            userId: hydrationUiOwner,
            amountMl: 600,
            consumedDate: now,
            consumedAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
        await reminderController.syncOwner(hydrationUiOwner);
        expect(reminderController.hydrationSnapshot?.targetMl, isNull);
        expect(reminderController.isDailyGoalPaused, isFalse);

        await tester.pumpWidget(wrapHydrationPage());
        await tester.pumpAndSettle();

        final manageGoal = find.byKey(const Key('hydration_manage_goal'));
        await tester.ensureVisible(manageGoal);
        await tester.tap(manageGoal);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('hydration_dialog_amount')),
          '500',
        );
        await tester.tap(find.byKey(const Key('hydration_dialog_save')));
        await tester.pumpAndSettle();
        await reminderController.waitForPendingOperations();

        expect(reminderController.hydrationSnapshot?.consumedMl, 600);
        expect(reminderController.hydrationSnapshot?.targetMl, 500);
        expect(reminderController.isDailyGoalPaused, isTrue);
      },
    );

    testWidgets(
      'HydrationGoalFormPage save syncs updated target to HydrationReminderController',
      (tester) async {
        final now = DateTime.now();
        reminderRepo.now = () => now;
        hydrationRepo.records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174011',
            userId: hydrationUiOwner,
            amountMl: 1200,
            consumedDate: now,
            consumedAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
        await reminderController.syncOwner(hydrationUiOwner);
        expect(reminderController.isDailyGoalPaused, isFalse);

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: HydrationReminderScope(
              controller: reminderController,
              child: MaterialApp(
                theme: AppTheme.light,
                home: HydrationGoalFormPage(
                  repository: hydrationRepo.goalRepository,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('hydration_goal_field')),
          '1000',
        );
        await tester.tap(find.byKey(const Key('save_hydration_goal')));
        await tester.pumpAndSettle();
        await reminderController.waitForPendingOperations();

        expect(reminderController.hydrationSnapshot?.targetMl, 1000);
        expect(reminderController.hydrationSnapshot?.consumedMl, 1200);
        expect(reminderController.isDailyGoalPaused, isTrue);
      },
    );

    testWidgets(
      'logging water on a historical date does not overwrite today snapshot total',
      (tester) async {
        final now = DateTime.now();
        final yesterday = now.subtract(const Duration(days: 1));
        reminderRepo.now = () => now;
        hydrationRepo.records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174011',
            userId: hydrationUiOwner,
            amountMl: 300,
            consumedDate: now,
            consumedAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
        await reminderController.syncOwner(hydrationUiOwner);
        final priorSyncCount = reminderRepo.syncSnapshotCalls;

        await tester.pumpWidget(wrapHydrationPage(initialDate: yesterday));
        await tester.pumpAndSettle();

        final preset500 = find.byKey(const Key('hydration_preset_500'));
        await tester.ensureVisible(preset500);
        await tester.tap(preset500);
        final addButton = find.byKey(const Key('hydration_add_entry'));
        await tester.ensureVisible(addButton);
        await tester.tap(addButton);
        await tester.pumpAndSettle();
        await reminderController.waitForPendingOperations();

        expect(reminderRepo.syncSnapshotCalls, priorSyncCount);
        expect(reminderController.hydrationSnapshot?.consumedMl, 300);
        expect(
          reminderController.hydrationSnapshot?.dateKey,
          formatHydrationDate(hydrationCalendarDate(now)),
        );
      },
    );

    testWidgets(
      'HydrationPage intake logging with unconfigured goal synchronizes targetMl: null',
      (tester) async {
        final now = DateTime.now();
        reminderRepo.now = () => now;
        await reminderController.syncOwner(hydrationUiOwner);
        expect(reminderController.hydrationSnapshot?.targetMl, isNull);

        await tester.pumpWidget(wrapHydrationPage());
        await tester.pumpAndSettle();

        final preset750 = find.byKey(const Key('hydration_preset_750'));
        await tester.ensureVisible(preset750);
        await tester.tap(preset750);
        final addButton = find.byKey(const Key('hydration_add_entry'));
        await tester.ensureVisible(addButton);
        await tester.tap(addButton);
        await tester.pumpAndSettle();
        await reminderController.waitForPendingOperations();

        expect(reminderController.hydrationSnapshot?.consumedMl, 750);
        expect(reminderController.hydrationSnapshot?.targetMl, isNull);
        expect(reminderRepo.syncedSnapshots.last.targetMl, isNull);
        expect(reminderController.isDailyGoalPaused, isFalse);
      },
    );
  });

  group('FitTrackApp hydration reminder lifecycle integration', () {
    testWidgets(
      'binds auth session, refreshes on AppLifecycleState.resumed without prompting, and handles day rollover + account isolation',
      (tester) async {
        var fakeClock = DateTime(2026, 12, 30, 14, 0);
        const ownerB = '123e4567-e89b-42d3-a456-426614174088';

        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: hydrationUiOwner,
        );
        final hydrationRepo = FakeHydrationRepository()
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 1000,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          );
        hydrationRepo.records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174011',
            userId: hydrationUiOwner,
            amountMl: 1200,
            consumedDate: fakeClock,
            consumedAt: fakeClock,
            createdAt: fakeClock,
            updatedAt: fakeClock,
          ),
        );

        final reminderRepo = FakeHydrationReminderRepository();
        reminderRepo.now = () => fakeClock;
        reminderRepo.preservedSettingsByOwner[hydrationUiOwner] =
            HydrationReminderSettings(enabled: true, intervalMinutes: 60);
        reminderRepo.preservedSettingsByOwner[ownerB] =
            HydrationReminderSettings(enabled: true, intervalMinutes: 180);

        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydrationRepo.entryRepository,
          goalRepository: hydrationRepo.goalRepository,
          now: () => fakeClock,
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          FitTrackApp(
            authRepository: authRepo,
            hydrationEntryRepository: hydrationRepo.entryRepository,
            hydrationGoalRepository: hydrationRepo.goalRepository,
            hydrationReminderRepository: reminderRepo,
            hydrationReminderController: controller,
            appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
            notificationPreferencesRepository:
                FakeNotificationPreferencesRepository(),
          ),
        );
        await tester.pumpAndSettle();
        await controller.waitForPendingOperations();

        expect(controller.activeOwnerUserId, hydrationUiOwner);
        expect(controller.isDailyGoalPaused, isTrue);
        expect(controller.hydrationSnapshot?.dateKey, '2026-12-30');
        expect(reminderRepo.requestPermissionCalls, 0);

        // Simulate local midnight rollover and app resume.
        fakeClock = DateTime(2026, 12, 31, 8, 5);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        await controller.waitForPendingOperations();

        expect(controller.syncedDateKey, '2026-12-31');
        expect(controller.hydrationSnapshot?.dateKey, '2026-12-31');
        expect(controller.hydrationSnapshot?.consumedMl, 0);
        expect(controller.isDailyGoalPaused, isFalse);
        expect(reminderRepo.requestPermissionCalls, 0);

        // Account switch isolates transient state and restores ownerB settings.
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: ownerB);
        await tester.pumpAndSettle();
        await controller.waitForPendingOperations();

        expect(controller.activeOwnerUserId, ownerB);
        expect(controller.settings.intervalMinutes, 180);

        // Sign out clears active owner without prompting permission.
        authRepo.emitSession(AuthSessionStatus.unauthenticated);
        // LoginPage runs a repeating AmbientMotionHost ticker unless reduced
        // motion is enabled, so settle with bounded frames instead of
        // pumpAndSettle().
        await pumpFrames(tester);
        await controller.waitForPendingOperations();

        expect(controller.activeOwnerUserId, isNull);
        expect(reminderRepo.clearActiveOwnerCalls, greaterThanOrEqualTo(1));
        expect(reminderRepo.requestPermissionCalls, 0);
      },
    );
  });
}
