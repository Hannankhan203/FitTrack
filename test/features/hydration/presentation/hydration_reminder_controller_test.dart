import 'dart:async';

import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/hydration/data/method_channel_hydration_reminder_service.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_reminder_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_reminder_settings.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_values.dart';
import 'package:fittrack/features/hydration/presentation/hydration_reminder_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../support/fake_hydration_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerB = '123e4567-e89b-42d3-a456-426614174002';

class FakeHydrationReminderRepository implements HydrationReminderRepository {
  FakeHydrationReminderRepository({this.isSupported = true});

  @override
  final bool isSupported;

  String? activeOwnerUserId;
  final Map<String, HydrationReminderSettings> preservedSettingsByOwner =
      <String, HydrationReminderSettings>{};
  final Map<String, HydrationDailySnapshot> snapshotsByOwner =
      <String, HydrationDailySnapshot>{};

  HydrationNotificationPermissionSnapshot permission =
      const HydrationNotificationPermissionSnapshot(
        status: HydrationNotificationPermissionStatus.granted,
        notificationsEnabled: true,
        channelEnabled: true,
        runtimePermissionGranted: true,
        canShowNotification: true,
      );

  int checkPermissionCalls = 0;
  int requestPermissionCalls = 0;
  int activateOwnerCalls = 0;
  int getSchedulingStateCalls = 0;
  int clearActiveOwnerCalls = 0;
  int saveCalls = 0;
  int disableCalls = 0;
  int syncSnapshotCalls = 0;

  bool? hasPendingAlarmOverride;
  int? nextPlannedTriggerEpochMsOverride;
  bool useNextPlannedTriggerOverride = false;
  HydrationScheduleSyncStatus? scheduleStatusOverride;
  int? lastAttemptedSlotEpochMs;
  HydrationDeliveryOutcome? lastDeliveryOutcome;
  int? lastAlarmReceivedEpochMs;
  int? lastAlarmPlannedEpochMs;
  int? lastNotificationPostedEpochMs;
  HydrationDiagnosticErrorCategory? lastErrorCategory;
  int? lastDeliveryAttemptEpochMs;
  HydrationDeliveryOutcome? lastScheduleOutcome;
  HydrationDiagnosticErrorCategory? lastScheduleErrorCategory;
  int? lastScheduleUpdatedEpochMs;
  List<HydrationDeliveryEvent> deliveryEventHistory =
      const <HydrationDeliveryEvent>[];

  final List<String> activatedOwners = <String>[];
  final List<HydrationDailySnapshot> syncedSnapshots =
      <HydrationDailySnapshot>[];

  Completer<HydrationReminderResult<HydrationReminderSchedulingState>>?
  activateGate;
  Completer<HydrationReminderResult<HydrationReminderSchedulingState>>?
  getSchedulingStateGate;
  Completer<HydrationReminderResult<HydrationReminderSchedulingState>>?
  syncGate;
  HydrationReminderFailureKind? saveFailure;
  HydrationReminderFailureKind? activateFailure;
  HydrationReminderFailureKind? getSchedulingStateFailure;
  HydrationReminderFailureKind? syncSnapshotFailure;

  DateTime Function() now = () => DateTime(2026, 12, 30, 10, 0);

  HydrationReminderSchedulingState buildState({
    required String? owner,
    HydrationScheduleSyncStatus? scheduleStatusOverride,
    bool? hasPendingAlarmOverride,
    HydrationDiagnosticErrorCategory? lastErrorCategoryOverride,
  }) {
    if (!isSupported) {
      return const HydrationReminderSchedulingState.unavailable();
    }
    final settings = owner == null
        ? null
        : (preservedSettingsByOwner[owner] ??
              const HydrationReminderSettings.defaults());
    final snapshot = owner == null ? null : snapshotsByOwner[owner];
    final todayKey = formatHydrationDate(hydrationCalendarDate(now()));
    final goalPaused =
        settings != null &&
        settings.enabled &&
        settings.pauseWhenDailyGoalReached &&
        snapshot != null &&
        snapshot.isGoalReachedForDate(todayKey);
    final enabled = settings?.enabled ?? false;
    final scheduled = owner != null && enabled && !goalPaused;
    final plannedTrigger = useNextPlannedTriggerOverride
        ? nextPlannedTriggerEpochMsOverride
        : (scheduled ? 1700003600000 : null);

    return HydrationReminderSchedulingState(
      isSchemaSupported: true,
      hasActiveOwner: owner != null,
      activeOwnerUserId: owner,
      settings: settings,
      hydrationSnapshot: snapshot,
      snoozeUntilEpochMs: null,
      lastFiredSlotEpochMs: null,
      nextPlannedTriggerEpochMs: plannedTrigger,
      permission: permission,
      scheduleStatus:
          scheduleStatusOverride ??
          this.scheduleStatusOverride ??
          (scheduled
              ? HydrationScheduleSyncStatus.scheduled
              : HydrationScheduleSyncStatus.cancelled),
      planStatus: scheduled
          ? HydrationPlanStatus.scheduledRegular
          : HydrationPlanStatus.suppressed,
      planReason: owner == null
          ? HydrationPlanReason.noActiveOwner
          : !enabled
          ? HydrationPlanReason.remindersDisabled
          : goalPaused
          ? HydrationPlanReason.nextDayAfterGoalReached
          : HydrationPlanReason.regularSlotInWindow,
      shouldScheduleAlarm: scheduled,
      nextTriggerEpochMs: scheduled ? 1700003600000 : null,
      nextTriggerKind: scheduled ? HydrationTriggerKind.regular : null,
      isInsideActiveWindow: true,
      isDailyGoalPaused: goalPaused,
      hasPendingAlarm:
          hasPendingAlarmOverride ?? this.hasPendingAlarmOverride ?? scheduled,
      lastAttemptedSlotEpochMs: lastAttemptedSlotEpochMs,
      lastDeliveryOutcome: lastDeliveryOutcome,
      lastAlarmReceivedEpochMs: lastAlarmReceivedEpochMs,
      lastAlarmPlannedEpochMs: lastAlarmPlannedEpochMs,
      lastNotificationPostedEpochMs: lastNotificationPostedEpochMs,
      lastErrorCategory: lastErrorCategoryOverride ?? lastErrorCategory,
      lastDeliveryAttemptEpochMs: lastDeliveryAttemptEpochMs,
      lastScheduleOutcome: lastScheduleOutcome,
      lastScheduleErrorCategory: lastScheduleErrorCategory,
      lastScheduleUpdatedEpochMs: lastScheduleUpdatedEpochMs,
      deliveryEventHistory: deliveryEventHistory,
    );
  }

  @override
  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  checkPermission() async {
    checkPermissionCalls++;
    if (!isSupported) {
      return const HydrationReminderFailure<
        HydrationNotificationPermissionSnapshot
      >(HydrationReminderFailureKind.unsupportedPlatform);
    }
    return HydrationReminderSuccess<HydrationNotificationPermissionSnapshot>(
      permission,
    );
  }

  @override
  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  requestPermission() async {
    requestPermissionCalls++;
    if (!isSupported) {
      return const HydrationReminderFailure<
        HydrationNotificationPermissionSnapshot
      >(HydrationReminderFailureKind.unsupportedPlatform);
    }
    return HydrationReminderSuccess<HydrationNotificationPermissionSnapshot>(
      permission,
    );
  }

  @override
  Future<HydrationReminderResult<bool>> openNotificationSettings() async {
    if (!isSupported) {
      return const HydrationReminderFailure<bool>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    return const HydrationReminderSuccess<bool>(true);
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  activateOwner(String ownerUserId) async {
    activateOwnerCalls++;
    activatedOwners.add(ownerUserId);
    if (activateGate != null) {
      return activateGate!.future;
    }
    if (!isSupported) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    if (activateFailure case final kind?) {
      return HydrationReminderFailure<HydrationReminderSchedulingState>(kind);
    }
    final normalized = normalizeHydrationReminderOwner(ownerUserId);
    if (normalized == null) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.invalidOwner,
      );
    }
    if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
      snapshotsByOwner.remove(activeOwnerUserId);
    }
    activeOwnerUserId = normalized;
    preservedSettingsByOwner.putIfAbsent(
      normalized,
      () => const HydrationReminderSettings.defaults(),
    );
    return HydrationReminderSuccess<HydrationReminderSchedulingState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  getSchedulingState() async {
    getSchedulingStateCalls++;
    if (getSchedulingStateGate != null) {
      return getSchedulingStateGate!.future;
    }
    if (!isSupported) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    if (getSchedulingStateFailure case final kind?) {
      return HydrationReminderFailure<HydrationReminderSchedulingState>(kind);
    }
    return HydrationReminderSuccess<HydrationReminderSchedulingState>(
      buildState(owner: activeOwnerUserId),
    );
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  saveAndActivateSettings({
    required String ownerUserId,
    required HydrationReminderSettings settings,
    HydrationDailySnapshot? snapshot,
  }) async {
    saveCalls++;
    if (!isSupported) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalized = normalizeHydrationReminderOwner(ownerUserId);
    if (normalized == null) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.invalidOwner,
      );
    }
    if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.ownerMismatch,
      );
    }
    activeOwnerUserId = normalized;
    preservedSettingsByOwner[normalized] = settings;
    if (snapshot != null) {
      snapshotsByOwner[normalized] = snapshot;
    }
    if (saveFailure == HydrationReminderFailureKind.schedulingFailed) {
      return HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.schedulingFailed,
        schedulingState: buildState(
          owner: normalized,
          scheduleStatusOverride: HydrationScheduleSyncStatus.scheduleFailed,
          hasPendingAlarmOverride: false,
          lastErrorCategoryOverride:
              HydrationDiagnosticErrorCategory.alarmScheduleFailed,
        ),
      );
    }
    if (saveFailure case final kind?) {
      return HydrationReminderFailure<HydrationReminderSchedulingState>(kind);
    }
    return HydrationReminderSuccess<HydrationReminderSchedulingState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  disableAndCancel({String? ownerUserId}) async {
    disableCalls++;
    if (!isSupported) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    final owner = ownerUserId ?? activeOwnerUserId;
    if (owner == null) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.invalidOwner,
      );
    }
    final current =
        preservedSettingsByOwner[owner] ??
        const HydrationReminderSettings.defaults();
    preservedSettingsByOwner[owner] = current.copyWith(enabled: false);
    return HydrationReminderSuccess<HydrationReminderSchedulingState>(
      buildState(owner: owner),
    );
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  syncHydrationSnapshot({
    required String ownerUserId,
    required HydrationDailySnapshot snapshot,
  }) async {
    syncSnapshotCalls++;
    syncedSnapshots.add(snapshot);
    if (syncGate != null) {
      return syncGate!.future;
    }
    if (!isSupported) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    if (syncSnapshotFailure case final kind?) {
      return HydrationReminderFailure<HydrationReminderSchedulingState>(kind);
    }
    if (activeOwnerUserId != null && activeOwnerUserId != ownerUserId) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.ownerMismatch,
      );
    }
    snapshotsByOwner[ownerUserId] = snapshot;
    return HydrationReminderSuccess<HydrationReminderSchedulingState>(
      buildState(owner: ownerUserId),
    );
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  clearActiveOwner() async {
    clearActiveOwnerCalls++;
    if (!isSupported) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    if (activeOwnerUserId != null) {
      snapshotsByOwner.remove(activeOwnerUserId);
    }
    activeOwnerUserId = null;
    return HydrationReminderSuccess<HydrationReminderSchedulingState>(
      buildState(owner: null),
    );
  }

  @override
  Future<String?> consumePendingDestination() async => null;

  @override
  void setDestinationHandler(void Function(String destination)? handler) {}
}

void main() {
  group('HydrationReminderController', () {
    test('initial load activates owner, restores preserved settings, and never auto-prompts permission', () async {
      final reminderRepo = FakeHydrationReminderRepository()
        ..preservedSettingsByOwner[_ownerA] = HydrationReminderSettings(
          enabled: true,
          startMinuteOfDay: 540,
          endMinuteOfDay: 1200,
          intervalMinutes: 120,
        );
      final hydrationRepo = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: _ownerA,
          targetMl: 2500,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        );
      final now = DateTime(2026, 12, 30, 11, 0);
      hydrationRepo.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174011',
          userId: _ownerA,
          amountMl: 500,
          consumedDate: now,
          consumedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      reminderRepo.now = () => now;

      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        entryRepository: hydrationRepo.entryRepository,
        goalRepository: hydrationRepo.goalRepository,
        now: () => now,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA);

      expect(controller.status, HydrationReminderControllerStatus.ready);
      expect(controller.activeOwnerUserId, _ownerA);
      expect(controller.settings.enabled, isTrue);
      expect(controller.settings.intervalMinutes, 120);
      expect(controller.hydrationSnapshot?.consumedMl, 500);
      expect(controller.hydrationSnapshot?.targetMl, 2500);
      expect(controller.hydrationSnapshot?.dateKey, '2026-12-30');
      expect(reminderRepo.requestPermissionCalls, 0);
    });

    test('intake read failure records null unknownIntake instead of fabricating 0 ml', () async {
      final reminderRepo = FakeHydrationReminderRepository();
      final hydrationRepo = FakeHydrationRepository()
        ..readEntriesFailure = HydrationFailureKind.unavailable
        ..goal = HydrationGoal(
          userId: _ownerA,
          targetMl: 2200,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        );

      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        entryRepository: hydrationRepo.entryRepository,
        goalRepository: hydrationRepo.goalRepository,
        now: () => DateTime(2026, 12, 30, 9, 0),
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA);

      expect(controller.status, HydrationReminderControllerStatus.ready);
      expect(controller.hydrationSnapshot, isNotNull);
      expect(controller.hydrationSnapshot!.consumedMl, isNull);
      expect(controller.hydrationSnapshot!.dateKey, isNull);
      expect(controller.hydrationSnapshot!.targetMl, 2200);
      expect(controller.isDailyGoalPaused, isFalse);
      expect(reminderRepo.syncedSnapshots.single.consumedMl, isNull);
      expect(reminderRepo.syncedSnapshots.single.dateKey, isNull);
      expect(reminderRepo.syncedSnapshots.single.targetMl, 2200);

      // Contrast: explicit empty records (0 ml) keeps consumedMl = 0 and dateKey.
      hydrationRepo.readEntriesFailure = null;
      await controller.syncHydrationProgress();
      expect(controller.hydrationSnapshot!.consumedMl, 0);
      expect(controller.hydrationSnapshot!.dateKey, '2026-12-30');
    });

    test('unconfigured goal syncs targetMl: null, never substitutes 0 ml, and does not pause reminders', () async {
      final now = DateTime(2026, 12, 30, 12, 0);
      final reminderRepo = FakeHydrationReminderRepository();
      reminderRepo.now = () => now;
      reminderRepo.preservedSettingsByOwner[_ownerA] =
          HydrationReminderSettings(
            enabled: true,
            intervalMinutes: 60,
            pauseWhenDailyGoalReached: true,
          );
      final hydrationRepo = FakeHydrationRepository(); // goal is null
      hydrationRepo.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174011',
          userId: _ownerA,
          amountMl: 4000,
          consumedDate: now,
          consumedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );

      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        entryRepository: hydrationRepo.entryRepository,
        goalRepository: hydrationRepo.goalRepository,
        now: () => now,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA);

      expect(controller.status, HydrationReminderControllerStatus.ready);
      expect(reminderRepo.syncedSnapshots.single.consumedMl, 4000);
      expect(reminderRepo.syncedSnapshots.single.targetMl, isNull);
      expect(controller.hydrationSnapshot?.consumedMl, 4000);
      expect(controller.hydrationSnapshot?.targetMl, isNull);
      expect(controller.isDailyGoalPaused, isFalse);

      // Transient intake read failure on the same day preserves the cached
      // snapshot instead of overwriting it with unknown intake.
      hydrationRepo.readEntriesFailure = HydrationFailureKind.unavailable;
      final syncCallsBeforeTransient = reminderRepo.syncSnapshotCalls;
      await controller.syncHydrationProgress();
      expect(reminderRepo.syncSnapshotCalls, syncCallsBeforeTransient);
      expect(controller.hydrationSnapshot?.consumedMl, 4000);
      expect(controller.hydrationSnapshot?.dateKey, '2026-12-30');
      expect(controller.hydrationSnapshot?.targetMl, isNull);
      expect(controller.isDailyGoalPaused, isFalse);

      // Clearing a previously configured goal does not leak stale targetMl.
      hydrationRepo.readEntriesFailure = null;
      hydrationRepo.goal = HydrationGoal(
        userId: _ownerA,
        targetMl: 2000,
        createdAt: hydrationUiNow,
        updatedAt: hydrationUiNow,
      );
      await controller.syncHydrationProgress();
      expect(controller.hydrationSnapshot?.targetMl, 2000);
      expect(controller.isDailyGoalPaused, isTrue);

      hydrationRepo.goal = null;
      await controller.syncHydrationProgress();
      expect(controller.hydrationSnapshot?.targetMl, isNull);
      expect(controller.isDailyGoalPaused, isFalse);

      hydrationRepo.readGoalFailure = HydrationFailureKind.unavailable;
      await controller.syncHydrationProgress();
      expect(controller.hydrationSnapshot?.targetMl, isNull);
      expect(controller.isDailyGoalPaused, isFalse);
    });

    test('account switch clears transient state and restores each owner dormant preferences', () async {
      final reminderRepo = FakeHydrationReminderRepository()
        ..preservedSettingsByOwner[_ownerA] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 30,
        )
        ..preservedSettingsByOwner[_ownerB] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 180,
        );
      final hydrationRepo = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: _ownerA,
          targetMl: 2000,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        );
      final now = DateTime(2026, 12, 30, 11, 0);
      reminderRepo.now = () => now;
      hydrationRepo.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174011',
          userId: _ownerA,
          amountMl: 2000,
          consumedDate: now,
          consumedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );

      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        entryRepository: hydrationRepo.entryRepository,
        goalRepository: hydrationRepo.goalRepository,
        now: () => now,
      );
      addTearDown(controller.dispose);

      reminderRepo
        ..lastDeliveryAttemptEpochMs = 1700000100000
        ..lastDeliveryOutcome = HydrationDeliveryOutcome.notificationPosted
        ..lastScheduleOutcome = HydrationDeliveryOutcome.alarmScheduled
        ..lastScheduleUpdatedEpochMs = 1700000200000
        ..deliveryEventHistory = const <HydrationDeliveryEvent>[
          HydrationDeliveryEvent(
            eventEpochMs: 1700000100000,
            plannedSlotEpochMs: 1700000100000,
            outcome: HydrationDeliveryOutcome.notificationPosted,
          ),
        ];
      await controller.syncOwner(_ownerA);
      expect(controller.settings.intervalMinutes, 30);
      expect(controller.isDailyGoalPaused, isTrue);
      expect(
        controller.lastDeliveryOutcome,
        HydrationDeliveryOutcome.notificationPosted,
      );
      expect(controller.deliveryEventHistory, hasLength(1));

      // Switch to ownerB -> clears ownerA transient intake, pause, diagnostics, and delivery history immediately.
      reminderRepo
        ..lastDeliveryAttemptEpochMs = null
        ..lastDeliveryOutcome = null
        ..lastScheduleOutcome = null
        ..lastScheduleUpdatedEpochMs = null
        ..deliveryEventHistory = const <HydrationDeliveryEvent>[];
      await controller.syncOwner(_ownerB, syncProgress: false);
      expect(controller.activeOwnerUserId, _ownerB);
      expect(controller.settings.intervalMinutes, 180);
      expect(controller.isDailyGoalPaused, isFalse);
      expect(controller.hydrationSnapshot, isNull);
      expect(controller.lastDeliveryAttemptEpochMs, isNull);
      expect(controller.lastDeliveryOutcome, isNull);
      expect(controller.lastScheduleOutcome, isNull);
      expect(controller.lastScheduleUpdatedEpochMs, isNull);
      expect(controller.deliveryEventHistory, isEmpty);

      // Sign out -> clears transient state and invokes clearActiveOwner while preserving owner settings.
      await controller.syncOwner(null);
      expect(controller.activeOwnerUserId, isNull);
      expect(controller.settings, const HydrationReminderSettings.defaults());
      expect(controller.hydrationSnapshot, isNull);
      expect(controller.deliveryEventHistory, isEmpty);
      expect(reminderRepo.clearActiveOwnerCalls, 1);

      // Signing back into ownerA restores ownerA's 30-minute preference.
      await controller.syncOwner(_ownerA);
      expect(controller.settings.intervalMinutes, 30);
    });

    test('auth initialization waits for session restoration before calling clearActiveOwner', () async {
      final authRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: _ownerA,
      );
      final authController = AuthSessionController(authRepo);
      final reminderRepo = FakeHydrationReminderRepository();
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        now: () => DateTime(2026, 12, 30, 10, 0),
      );
      addTearDown(() {
        controller.dispose();
        authController.dispose();
      });

      controller.bindAuthController(authController);
      // AuthSessionStatus.initializing must not wipe native store prematurely.
      expect(reminderRepo.clearActiveOwnerCalls, 0);

      await authController.start();
      await controller.waitForPendingOperations();

      expect(reminderRepo.clearActiveOwnerCalls, 0);
      expect(reminderRepo.activatedOwners, const <String>[_ownerA]);
      expect(controller.activeOwnerUserId, _ownerA);
    });

    test('discards stale async activation responses after account switch or sign-out', () async {
      final gateA =
          Completer<
            HydrationReminderResult<HydrationReminderSchedulingState>
          >();
      final reminderRepo = FakeHydrationReminderRepository()
        ..preservedSettingsByOwner[_ownerA] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 30,
        )
        ..preservedSettingsByOwner[_ownerB] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 180,
        )
        ..activateGate = gateA;

      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        now: () => DateTime(2026, 12, 30, 10, 0),
      );
      addTearDown(controller.dispose);

      final firstSync = controller.syncOwner(_ownerA, syncProgress: false);
      // Switch to ownerB before ownerA completes.
      reminderRepo.activateGate = null;
      final secondSync = controller.syncOwner(_ownerB, syncProgress: false);

      gateA.complete(
        HydrationReminderSuccess<HydrationReminderSchedulingState>(
          reminderRepo.buildState(owner: _ownerA),
        ),
      );
      await Future.wait(<Future<void>>[firstSync, secondSync]);

      expect(controller.activeOwnerUserId, _ownerB);
      expect(controller.settings.intervalMinutes, 180);
    });

    test(
      'surfaces scheduling_failed error while retaining saved settings',
      () async {
        final reminderRepo = FakeHydrationReminderRepository();
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          now: () => DateTime(2026, 12, 30, 10, 0),
        );
        addTearDown(controller.dispose);

        await controller.syncOwner(_ownerA, syncProgress: false);

        reminderRepo
          ..saveFailure = HydrationReminderFailureKind.schedulingFailed
          ..lastScheduleOutcome =
              HydrationDeliveryOutcome.nextAlarmScheduleFailed
          ..lastScheduleErrorCategory =
              HydrationDiagnosticErrorCategory.alarmScheduleFailed
          ..lastScheduleUpdatedEpochMs = 1700003600000
          ..deliveryEventHistory = const <HydrationDeliveryEvent>[
            HydrationDeliveryEvent(
              eventEpochMs: 1700003600000,
              plannedSlotEpochMs: 1700003600000,
              outcome: HydrationDeliveryOutcome.nextAlarmScheduleFailed,
              errorCategory:
                  HydrationDiagnosticErrorCategory.alarmScheduleFailed,
            ),
          ];
        final next = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 120,
        );
        final result = await controller.saveSettings(next);

        expect(
          result,
          isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
              .having(
                (f) => f.kind,
                'kind',
                HydrationReminderFailureKind.schedulingFailed,
              ),
        );
        expect(controller.status, HydrationReminderControllerStatus.error);
        expect(controller.settings.intervalMinutes, 120);
        expect(controller.errorMessage, isNotNull);
        expect(
          controller.scheduleStatus,
          HydrationScheduleSyncStatus.scheduleFailed,
        );
        expect(
          controller.lastScheduleOutcome,
          HydrationDeliveryOutcome.nextAlarmScheduleFailed,
        );
        expect(
          controller.lastScheduleErrorCategory,
          HydrationDiagnosticErrorCategory.alarmScheduleFailed,
        );
        expect(controller.lastScheduleUpdatedEpochMs, 1700003600000);
        expect(controller.deliveryEventHistory, hasLength(1));

        reminderRepo
          ..saveFailure = null
          ..lastScheduleOutcome = null
          ..lastScheduleErrorCategory = null;
        final disabled = await controller.disableReminders();
        expect(
          disabled,
          isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>(),
        );
        expect(controller.status, HydrationReminderControllerStatus.ready);
        expect(controller.settings.enabled, isFalse);
      },
    );

    test('coalesces concurrent syncOwner and handleAppResumed calls and handles unavailable platform', () async {
      final reminderRepo = FakeHydrationReminderRepository();
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        now: () => DateTime(2026, 12, 30, 10, 0),
      );
      addTearDown(controller.dispose);

      await Future.wait(<Future<void>>[
        controller.syncOwner(_ownerA, syncProgress: false),
        controller.syncOwner(_ownerA, syncProgress: false),
      ]);
      expect(reminderRepo.activateOwnerCalls, 1);

      await Future.wait(<Future<void>>[
        controller.handleAppResumed(),
        controller.handleAppResumed(),
      ]);
      expect(reminderRepo.syncSnapshotCalls, 1);

      final unsupportedController = HydrationReminderController(
        reminderRepository: const UnavailableHydrationReminderRepository(),
      );
      addTearDown(unsupportedController.dispose);

      await unsupportedController.syncOwner(_ownerA);
      expect(
        unsupportedController.status,
        HydrationReminderControllerStatus.unavailable,
      );
    });

    test('disposing controller while async activation or sync is pending does not throw or notify', () async {
      final activateGate =
          Completer<
            HydrationReminderResult<HydrationReminderSchedulingState>
          >();
      final reminderRepo = FakeHydrationReminderRepository()
        ..activateGate = activateGate;
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        now: () => DateTime(2026, 12, 30, 10, 0),
      );
      var notificationsAfterDispose = 0;
      var disposed = false;
      controller.addListener(() {
        if (disposed) notificationsAfterDispose++;
      });

      final pendingSync = controller.syncOwner(_ownerA, syncProgress: false);
      disposed = true;
      controller.dispose();

      activateGate.complete(
        HydrationReminderSuccess<HydrationReminderSchedulingState>(
          reminderRepo.buildState(owner: _ownerA),
        ),
      );
      await pendingSync;
      expect(notificationsAfterDispose, 0);
    });

    test('midnight rollover with failed intake read clears yesterday pause and records null unknown intake', () async {
      var fakeNow = DateTime(2026, 12, 30, 16, 0);
      final reminderRepo = FakeHydrationReminderRepository();
      reminderRepo.now = () => fakeNow;
      reminderRepo.preservedSettingsByOwner[_ownerA] =
          HydrationReminderSettings(
            enabled: true,
            intervalMinutes: 60,
            pauseWhenDailyGoalReached: true,
          );
      final hydrationRepo = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: _ownerA,
          targetMl: 1500,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        );
      hydrationRepo.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174099',
          userId: _ownerA,
          amountMl: 1600,
          consumedDate: fakeNow,
          consumedAt: fakeNow,
          createdAt: fakeNow,
          updatedAt: fakeNow,
        ),
      );

      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        entryRepository: hydrationRepo.entryRepository,
        goalRepository: hydrationRepo.goalRepository,
        now: () => fakeNow,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA);
      expect(controller.hydrationSnapshot?.dateKey, '2026-12-30');
      expect(controller.hydrationSnapshot?.consumedMl, 1600);
      expect(controller.isDailyGoalPaused, isTrue);

      // Advance past local midnight and simulate transient intake read failure.
      fakeNow = DateTime(2026, 12, 31, 8, 5);
      hydrationRepo.readEntriesFailure = HydrationFailureKind.unavailable;
      await controller.handleAppResumed();

      expect(controller.hydrationSnapshot?.consumedMl, isNull);
      expect(controller.hydrationSnapshot?.dateKey, isNull);
      expect(controller.hydrationSnapshot?.targetMl, 1500);
      expect(controller.isDailyGoalPaused, isFalse);
      expect(controller.syncedDateKey, isNull);
    });

    test(
      'syncOwner completes across zones and recovers queue after failure',
      () async {
        final reminderRepo = FakeHydrationReminderRepository()
          ..preservedSettingsByOwner[_ownerA] = HydrationReminderSettings(
            enabled: true,
            intervalMinutes: 60,
          )
          ..preservedSettingsByOwner[_ownerB] = HydrationReminderSettings(
            enabled: true,
            intervalMinutes: 120,
          );
        final hydrationRepo = FakeHydrationRepository();
        // Construct in the outer zone, then await syncOwner() in a child zone.
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydrationRepo.entryRepository,
          goalRepository: hydrationRepo.goalRepository,
          now: () => DateTime(2026, 12, 30, 10, 0),
        );
        addTearDown(controller.dispose);

        await runZoned(() async {
          // 1) Initial sync completes cleanly across zones.
          await controller.syncOwner(_ownerA);
          expect(controller.status, HydrationReminderControllerStatus.ready);
          expect(controller.activeOwnerUserId, _ownerA);

          // 2) Failed activation does not poison the operation queue.
          reminderRepo.activateFailure =
              HydrationReminderFailureKind.storageError;
          await controller.syncOwner(_ownerB, syncProgress: false);
          expect(controller.status, HydrationReminderControllerStatus.error);
          expect(
            controller.lastErrorKind,
            HydrationReminderFailureKind.storageError,
          );

          // 3) Subsequent sync completes and switches owner cleanly.
          reminderRepo.activateFailure = null;
          await controller.syncOwner(_ownerB, syncProgress: false);
          expect(controller.status, HydrationReminderControllerStatus.ready);
          expect(controller.activeOwnerUserId, _ownerB);
          expect(controller.settings.intervalMinutes, 120);
          await controller.waitForPendingOperations();
        });
      },
    );

    test('refreshSchedulingState updates diagnostics and clears stale Active state on failure or missing alarm', () async {
      final reminderRepo = FakeHydrationReminderRepository()
        ..preservedSettingsByOwner[_ownerA] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 60,
        );
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        now: () => DateTime(2026, 12, 30, 10, 0),
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA, syncProgress: false);
      expect(controller.hasPendingAlarm, isTrue);
      expect(controller.nextPlannedTriggerEpochMs, 1700003600000);

      // Native reports missing alarm and diagnostic outcome without Dart saving.
      reminderRepo
        ..hasPendingAlarmOverride = false
        ..scheduleStatusOverride = HydrationScheduleSyncStatus.scheduleFailed
        ..useNextPlannedTriggerOverride = true
        ..nextPlannedTriggerEpochMsOverride = null
        ..lastDeliveryOutcome = HydrationDeliveryOutcome.nextAlarmScheduleFailed
        ..lastAlarmReceivedEpochMs = 1700003600100
        ..lastAlarmPlannedEpochMs = 1700003600000
        ..lastNotificationPostedEpochMs = 1700000000500
        ..lastAttemptedSlotEpochMs = 1700003600000
        ..lastErrorCategory = HydrationDiagnosticErrorCategory.alarmMissing;

      final refreshed = await controller.refreshSchedulingState();
      expect(
        refreshed,
        isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>(),
      );
      expect(reminderRepo.getSchedulingStateCalls, 1);
      expect(controller.hasPendingAlarm, isFalse);
      expect(controller.nextPlannedTriggerEpochMs, isNull);
      expect(
        controller.scheduleStatus,
        HydrationScheduleSyncStatus.scheduleFailed,
      );
      expect(
        controller.lastDeliveryOutcome,
        HydrationDeliveryOutcome.nextAlarmScheduleFailed,
      );
      expect(controller.lastAlarmReceivedEpochMs, 1700003600100);
      expect(controller.lastAlarmPlannedEpochMs, 1700003600000);
      expect(controller.lastNotificationPostedEpochMs, 1700000000500);
      expect(controller.lastAttemptedSlotEpochMs, 1700003600000);
      expect(
        controller.lastErrorCategory,
        HydrationDiagnosticErrorCategory.alarmMissing,
      );

      // Recover to valid scheduled state, then verify storage error clears stale state.
      reminderRepo
        ..hasPendingAlarmOverride = true
        ..scheduleStatusOverride = HydrationScheduleSyncStatus.scheduled
        ..useNextPlannedTriggerOverride = false
        ..lastErrorCategory = null;
      await controller.refreshSchedulingState();
      expect(controller.hasPendingAlarm, isTrue);
      expect(controller.nextPlannedTriggerEpochMs, 1700003600000);

      reminderRepo.getSchedulingStateFailure =
          HydrationReminderFailureKind.storageError;
      await controller.refreshSchedulingState();
      expect(controller.status, HydrationReminderControllerStatus.error);
      expect(controller.schedulingState, isNull);
      expect(controller.hasPendingAlarm, isNull);
      expect(controller.nextPlannedTriggerEpochMs, isNull);
    });

    test('handleAppResumed always refreshes permission, channel state, and diagnostics without unnecessary writes even when scheduling state is cached', () async {
      final now = DateTime(2026, 12, 30, 10, 0);
      final reminderRepo = FakeHydrationReminderRepository()
        ..preservedSettingsByOwner[_ownerA] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 60,
        );
      reminderRepo.now = () => now;
      final hydrationRepo = FakeHydrationRepository();
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        entryRepository: hydrationRepo.entryRepository,
        goalRepository: hydrationRepo.goalRepository,
        now: () => now,
      );
      addTearDown(controller.dispose);

      // Sync once (syncProgress: true -> _syncedDateKey == todayKey and cached state).
      await controller.syncOwner(_ownerA);
      expect(controller.syncedDateKey, '2026-12-30');
      expect(controller.permission.uiState, HydrationPermissionUiState.granted);
      expect(reminderRepo.activateOwnerCalls, 1);
      expect(reminderRepo.saveCalls, 0);

      // Change native channel state to missing & update delivery history in background.
      reminderRepo
        ..permission = const HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.denied,
          notificationsEnabled: true,
          channelEnabled: false,
          channelState: HydrationChannelState.missing,
          runtimePermissionGranted: true,
          canShowNotification: false,
          hasRequestedPermission: true,
          notificationManagerAvailable: true,
          errorCategory: HydrationDiagnosticErrorCategory.channelMissing,
        )
        ..lastDeliveryOutcome =
            HydrationDeliveryOutcome.suppressedChannelDisabled
        ..lastErrorCategory = HydrationDiagnosticErrorCategory.channelMissing
        ..lastScheduleOutcome = HydrationDeliveryOutcome.nextAlarmScheduleFailed
        ..lastScheduleErrorCategory =
            HydrationDiagnosticErrorCategory.alarmMissing
        ..deliveryEventHistory = const <HydrationDeliveryEvent>[
          HydrationDeliveryEvent(
            eventEpochMs: 1700000000500,
            plannedSlotEpochMs: 1700000000000,
            outcome: HydrationDeliveryOutcome.suppressedChannelDisabled,
            errorCategory: HydrationDiagnosticErrorCategory.channelMissing,
          ),
        ];

      // Same-day resume must still refresh permission/channelState and diagnostics read-only.
      await controller.handleAppResumed();

      expect(reminderRepo.getSchedulingStateCalls, 1);
      expect(reminderRepo.activateOwnerCalls, 1);
      expect(reminderRepo.saveCalls, 0);
      expect(
        controller.permission.uiState,
        HydrationPermissionUiState.channelMissing,
      );
      expect(controller.channelState, HydrationChannelState.missing);
      expect(
        controller.lastDeliveryOutcome,
        HydrationDeliveryOutcome.suppressedChannelDisabled,
      );
      expect(
        controller.lastScheduleOutcome,
        HydrationDeliveryOutcome.nextAlarmScheduleFailed,
      );
      expect(controller.deliveryEventHistory, hasLength(1));
    });

    test('failed snapshot sync does not leave stale permission displayed and recovery clears stale errors', () async {
      final now = DateTime(2026, 12, 30, 10, 0);
      final reminderRepo = FakeHydrationReminderRepository()..now = () => now;
      final hydrationRepo = FakeHydrationRepository();
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        entryRepository: hydrationRepo.entryRepository,
        goalRepository: hydrationRepo.goalRepository,
        now: () => now,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA);
      expect(controller.permission.uiState, HydrationPermissionUiState.granted);

      // Update OS permission to notificationsDisabled AND fail snapshot sync.
      reminderRepo
        ..permission = const HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.denied,
          notificationsEnabled: false,
          channelEnabled: true,
          channelState: HydrationChannelState.enabled,
          runtimePermissionGranted: true,
          canShowNotification: false,
          notificationManagerAvailable: true,
          errorCategory:
              HydrationDiagnosticErrorCategory.appNotificationsDisabled,
        )
        ..syncSnapshotFailure = HydrationReminderFailureKind.storageError;

      await controller.handleAppResumed();
      expect(controller.status, HydrationReminderControllerStatus.error);
      expect(controller.errorMessage, isNotNull);
      // Permission must still reflect updated live native permission, not stale granted.
      expect(
        controller.permission.uiState,
        HydrationPermissionUiState.notificationsDisabled,
      );

      // Recover on manual refresh -> clears stale controller errors cleanly.
      reminderRepo
        ..syncSnapshotFailure = null
        ..permission = const HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.granted,
          notificationsEnabled: true,
          channelEnabled: true,
          channelState: HydrationChannelState.enabled,
          runtimePermissionGranted: true,
          canShowNotification: true,
          hasRequestedPermission: true,
        );
      await controller.refreshSchedulingState();
      expect(controller.status, HydrationReminderControllerStatus.ready);
      expect(controller.lastErrorKind, isNull);
      expect(controller.errorMessage, isNull);
      expect(controller.permission.uiState, HydrationPermissionUiState.granted);
    });

    test('refreshSchedulingState uses checkPermission fallback on failure and discards stale cross-owner responses', () async {
      final now = DateTime(2026, 12, 30, 10, 0);
      final gate =
          Completer<
            HydrationReminderResult<HydrationReminderSchedulingState>
          >();
      final reminderRepo = FakeHydrationReminderRepository()
        ..preservedSettingsByOwner[_ownerA] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 30,
        )
        ..preservedSettingsByOwner[_ownerB] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 180,
        );
      reminderRepo.now = () => now;
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        now: () => now,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA, syncProgress: false);

      // Fail getSchedulingState -> checkPermission keeps permission updated.
      reminderRepo
        ..getSchedulingStateFailure = HydrationReminderFailureKind.storageError
        ..permission = const HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.denied,
          notificationsEnabled: true,
          channelEnabled: false,
          channelState: HydrationChannelState.error,
          runtimePermissionGranted: true,
          canShowNotification: false,
          notificationManagerAvailable: false,
          errorCategory:
              HydrationDiagnosticErrorCategory.notificationManagerUnavailable,
        );
      await controller.refreshSchedulingState();
      expect(controller.status, HydrationReminderControllerStatus.error);
      expect(reminderRepo.checkPermissionCalls, 1);
      expect(
        controller.permission.uiState,
        HydrationPermissionUiState.channelError,
      );

      // Slow refreshSchedulingState superseded by account switch must be discarded.
      reminderRepo
        ..getSchedulingStateFailure = null
        ..getSchedulingStateGate = gate
        ..permission = const HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.granted,
          notificationsEnabled: true,
          channelEnabled: true,
          runtimePermissionGranted: true,
          canShowNotification: true,
        );
      final staleRefresh = controller.refreshSchedulingState();
      reminderRepo.getSchedulingStateGate = null;
      final switchOwner = controller.syncOwner(_ownerB, syncProgress: false);
      gate.complete(
        HydrationReminderSuccess<HydrationReminderSchedulingState>(
          reminderRepo.buildState(owner: _ownerA),
        ),
      );
      await Future.wait(<Future<void>>[staleRefresh, switchOwner]);

      expect(controller.activeOwnerUserId, _ownerB);
      expect(controller.settings.intervalMinutes, 180);
    });

    test('offline transient read failure preserves cached today snapshot and goal pause without changing settings or revision', () async {
      final now = DateTime(2026, 12, 30, 14, 0);
      final reminderRepo = FakeHydrationReminderRepository()..now = () => now;
      reminderRepo.preservedSettingsByOwner[_ownerA] =
          HydrationReminderSettings(
            enabled: true,
            intervalMinutes: 60,
            pauseWhenDailyGoalReached: true,
            scheduleRevision: 4,
          );
      final hydrationRepo = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: _ownerA,
          targetMl: 2000,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        );
      hydrationRepo.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174051',
          userId: _ownerA,
          amountMl: 2000,
          consumedDate: now,
          consumedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        entryRepository: hydrationRepo.entryRepository,
        goalRepository: hydrationRepo.goalRepository,
        now: () => now,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA);
      expect(controller.hydrationSnapshot?.consumedMl, 2000);
      expect(controller.hydrationSnapshot?.targetMl, 2000);
      expect(controller.hydrationSnapshot?.dateKey, '2026-12-30');
      expect(controller.isDailyGoalPaused, isTrue);
      expect(controller.settings.scheduleRevision, 4);
      final initialSyncCalls = reminderRepo.syncSnapshotCalls;
      final initialSaveCalls = reminderRepo.saveCalls;

      // Transient network failure on resume preserves cached snapshot & goal pause.
      hydrationRepo
        ..readEntriesFailure = HydrationFailureKind.unavailable
        ..readGoalFailure = HydrationFailureKind.unavailable;
      await controller.handleAppResumed();

      expect(reminderRepo.syncSnapshotCalls, initialSyncCalls);
      expect(reminderRepo.saveCalls, initialSaveCalls);
      expect(controller.hydrationSnapshot?.consumedMl, 2000);
      expect(controller.hydrationSnapshot?.targetMl, 2000);
      expect(controller.hydrationSnapshot?.dateKey, '2026-12-30');
      expect(controller.isDailyGoalPaused, isTrue);
      expect(controller.settings.scheduleRevision, 4);
      expect(reminderRepo.requestPermissionCalls, 0);

      // Unexpected failure also preserves cached snapshot for today.
      hydrationRepo
        ..readEntriesFailure = HydrationFailureKind.unexpected
        ..readGoalFailure = HydrationFailureKind.unexpected;
      await controller.syncHydrationProgress();
      expect(reminderRepo.syncSnapshotCalls, initialSyncCalls);
      expect(controller.hydrationSnapshot?.consumedMl, 2000);
      expect(controller.isDailyGoalPaused, isTrue);

      // A later authoritative online refresh replaces the cached snapshot.
      hydrationRepo
        ..readEntriesFailure = null
        ..readGoalFailure = null;
      hydrationRepo.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174052',
          userId: _ownerA,
          amountMl: 500,
          consumedDate: now,
          consumedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await controller.syncHydrationProgress();
      expect(reminderRepo.syncSnapshotCalls, initialSyncCalls + 1);
      expect(controller.hydrationSnapshot?.consumedMl, 2500);
      expect(controller.hydrationSnapshot?.targetMl, 2000);
      expect(controller.isDailyGoalPaused, isTrue);

      // Authoritative failure clears stale intake rather than masking auth/permission errors.
      hydrationRepo.readEntriesFailure = HydrationFailureKind.permissionDenied;
      await controller.syncHydrationProgress();
      expect(controller.hydrationSnapshot?.consumedMl, isNull);
      expect(controller.hydrationSnapshot?.dateKey, isNull);
      expect(controller.isDailyGoalPaused, isFalse);
    });

    test('distinguishes known zero intake, known amount, unknown intake, and no historical snapshot', () async {
      var now = DateTime(2026, 12, 30, 10, 0);
      final reminderRepo = FakeHydrationReminderRepository()..now = () => now;
      final hydrationRepo = FakeHydrationRepository()
        ..readEntriesFailure = HydrationFailureKind.unavailable;
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        entryRepository: hydrationRepo.entryRepository,
        goalRepository: hydrationRepo.goalRepository,
        now: () => now,
      );
      addTearDown(controller.dispose);

      // No historical snapshot + transient failure -> unknown intake (null, not 0).
      await controller.syncOwner(_ownerA);
      expect(controller.hydrationSnapshot?.consumedMl, isNull);
      expect(controller.hydrationSnapshot?.dateKey, isNull);

      // Known zero intake -> explicit 0 with today's dateKey.
      hydrationRepo.readEntriesFailure = null;
      await controller.syncHydrationProgress();
      expect(controller.hydrationSnapshot?.consumedMl, 0);
      expect(controller.hydrationSnapshot?.dateKey, '2026-12-30');

      // Known zero intake survives a subsequent same-day transient failure.
      final callsAtZero = reminderRepo.syncSnapshotCalls;
      hydrationRepo.readEntriesFailure = HydrationFailureKind.unavailable;
      await controller.syncHydrationProgress();
      expect(reminderRepo.syncSnapshotCalls, callsAtZero);
      expect(controller.hydrationSnapshot?.consumedMl, 0);
      expect(controller.hydrationSnapshot?.dateKey, '2026-12-30');

      // Known positive intake updates cleanly and survives midnight only until rollover.
      hydrationRepo.readEntriesFailure = null;
      hydrationRepo.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174061',
          userId: _ownerA,
          amountMl: 750,
          consumedDate: now,
          consumedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await controller.syncHydrationProgress();
      expect(controller.hydrationSnapshot?.consumedMl, 750);
      expect(controller.hydrationSnapshot?.dateKey, '2026-12-30');

      // Next day + transient failure -> unknown intake (never carries yesterday's 750 ml into today).
      now = DateTime(2026, 12, 31, 8, 10);
      hydrationRepo.readEntriesFailure = HydrationFailureKind.unavailable;
      await controller.handleAppResumed();
      expect(controller.hydrationSnapshot?.consumedMl, isNull);
      expect(controller.hydrationSnapshot?.dateKey, isNull);
    });

    test('transient auth unavailable preserves active owner while sign-out and owner switch clear state', () async {
      final authRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: _ownerA,
      );
      final authController = AuthSessionController(authRepo);
      final reminderRepo = FakeHydrationReminderRepository()
        ..preservedSettingsByOwner[_ownerA] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 30,
        )
        ..preservedSettingsByOwner[_ownerB] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 120,
        );
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        now: () => DateTime(2026, 12, 30, 10, 0),
      );
      addTearDown(() {
        controller.dispose();
        authController.dispose();
        unawaited(authRepo.changes.close());
      });

      controller.bindAuthController(authController);
      await authController.start();
      await controller.waitForPendingOperations();

      expect(controller.activeOwnerUserId, _ownerA);
      expect(controller.settings.intervalMinutes, 30);
      expect(reminderRepo.clearActiveOwnerCalls, 0);

      // Temporary auth stream error transitions auth to unavailable -> must NOT clear native owner.
      authRepo.changes.addError(StateError('temporary network failure'));
      await Future<void>.delayed(Duration.zero);
      await controller.waitForPendingOperations();
      expect(authController.status, AuthSessionStatus.unavailable);
      expect(controller.activeOwnerUserId, _ownerA);
      expect(controller.settings.intervalMinutes, 30);
      expect(reminderRepo.clearActiveOwnerCalls, 0);

      // Recovering to the same authenticated user keeps state without clearing.
      authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerA);
      await Future<void>.delayed(Duration.zero);
      await controller.waitForPendingOperations();
      expect(controller.activeOwnerUserId, _ownerA);
      expect(reminderRepo.clearActiveOwnerCalls, 0);

      // Confirmed owner switch isolates state and activates ownerB.
      authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
      await Future<void>.delayed(Duration.zero);
      await controller.waitForPendingOperations();
      expect(controller.activeOwnerUserId, _ownerB);
      expect(controller.settings.intervalMinutes, 120);

      // Genuine sign-out clears active owner and cancels local alarms.
      authRepo.emitSession(AuthSessionStatus.unauthenticated);
      await Future<void>.delayed(Duration.zero);
      await controller.waitForPendingOperations();
      expect(controller.activeOwnerUserId, isNull);
      expect(controller.settings, const HydrationReminderSettings.defaults());
      expect(reminderRepo.clearActiveOwnerCalls, 1);
    });

    test('cold start transitioning initializing to unavailable does not clear active native owner', () async {
      final authRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.unavailable,
      );
      final authController = AuthSessionController(authRepo);
      final reminderRepo = FakeHydrationReminderRepository()
        ..activeOwnerUserId = _ownerA
        ..preservedSettingsByOwner[_ownerA] = HydrationReminderSettings(
          enabled: true,
          intervalMinutes: 60,
        );
      final controller = HydrationReminderController(
        reminderRepository: reminderRepo,
        now: () => DateTime(2026, 12, 30, 10, 0),
      );
      addTearDown(() {
        controller.dispose();
        authController.dispose();
        unawaited(authRepo.changes.close());
      });

      controller.bindAuthController(authController);
      await authController.start();
      await controller.waitForPendingOperations();

      expect(authController.status, AuthSessionStatus.unavailable);
      expect(reminderRepo.clearActiveOwnerCalls, 0);
      expect(reminderRepo.activeOwnerUserId, _ownerA);
    });
  });
}
