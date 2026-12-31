import 'dart:async';

import 'package:fittrack/features/hydration/domain/hydration_reminder_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_reminder_settings.dart';
import 'package:fittrack/features/hydration/domain/hydration_values.dart';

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
        hasRequestedPermission: true,
      );

  HydrationNotificationPermissionSnapshot? permissionAfterRequest;
  bool openNotificationSettingsResult = true;
  String? pendingDestination;
  void Function(String destination)? destinationHandler;

  int checkPermissionCalls = 0;
  int requestPermissionCalls = 0;
  int openNotificationSettingsCalls = 0;
  int activateOwnerCalls = 0;
  int getSchedulingStateCalls = 0;
  int clearActiveOwnerCalls = 0;
  int saveCalls = 0;
  int disableCalls = 0;
  int syncSnapshotCalls = 0;
  int consumePendingDestinationCalls = 0;

  bool? hasPendingAlarmOverride;
  int? nextPlannedTriggerEpochMsOverride;
  bool useNextPlannedTriggerOverride = false;
  int? nextTriggerEpochMsOverride;
  bool useNextTriggerOverride = false;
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

  final List<HydrationReminderSettings> savedSettingsLog =
      <HydrationReminderSettings>[];

  Completer<HydrationReminderResult<HydrationReminderSchedulingState>>?
  saveGate;
  Completer<HydrationReminderResult<HydrationReminderSchedulingState>>?
  disableGate;
  HydrationReminderFailureKind? saveFailure;
  HydrationReminderFailureKind? disableFailure;
  HydrationReminderFailureKind? openSettingsFailure;
  HydrationReminderFailureKind? getSchedulingStateFailure;

  DateTime Function() now = () => DateTime(2026, 12, 30, 10, 0);

  void emitWarmDestination(String destination) {
    destinationHandler?.call(destination);
  }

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
    final effectivePlannedTrigger = useNextPlannedTriggerOverride
        ? nextPlannedTriggerEpochMsOverride
        : (scheduled ? 1700003600000 : null);
    final effectiveCandidateTrigger = useNextTriggerOverride
        ? nextTriggerEpochMsOverride
        : (scheduled ? 1700003600000 : null);

    return HydrationReminderSchedulingState(
      isSchemaSupported: true,
      hasActiveOwner: owner != null,
      activeOwnerUserId: owner,
      settings: settings,
      hydrationSnapshot: snapshot,
      snoozeUntilEpochMs: null,
      lastFiredSlotEpochMs: null,
      nextPlannedTriggerEpochMs: effectivePlannedTrigger,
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
      nextTriggerEpochMs: effectiveCandidateTrigger,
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
    if (permissionAfterRequest != null) {
      permission = permissionAfterRequest!;
    }
    return HydrationReminderSuccess<HydrationNotificationPermissionSnapshot>(
      permission,
    );
  }

  @override
  Future<HydrationReminderResult<bool>> openNotificationSettings() async {
    openNotificationSettingsCalls++;
    if (!isSupported) {
      return const HydrationReminderFailure<bool>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    if (openSettingsFailure case final kind?) {
      return HydrationReminderFailure<bool>(kind);
    }
    return HydrationReminderSuccess<bool>(openNotificationSettingsResult);
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  activateOwner(String ownerUserId) async {
    activateOwnerCalls++;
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
    savedSettingsLog.add(settings);
    if (saveGate != null) {
      return saveGate!.future;
    }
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
    if (saveFailure case final kind?) {
      if (kind == HydrationReminderFailureKind.schedulingFailed) {
        return HydrationReminderFailure<HydrationReminderSchedulingState>(
          kind,
          schedulingState: buildState(
            owner: normalized,
            scheduleStatusOverride: HydrationScheduleSyncStatus.scheduleFailed,
            hasPendingAlarmOverride: false,
            lastErrorCategoryOverride:
                HydrationDiagnosticErrorCategory.alarmScheduleFailed,
          ),
        );
      }
      return HydrationReminderFailure<HydrationReminderSchedulingState>(kind);
    }
    activeOwnerUserId = normalized;
    preservedSettingsByOwner[normalized] = settings;
    if (snapshot != null) {
      snapshotsByOwner[normalized] = snapshot;
    }
    return HydrationReminderSuccess<HydrationReminderSchedulingState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  disableAndCancel({String? ownerUserId}) async {
    disableCalls++;
    if (disableGate != null) {
      return disableGate!.future;
    }
    if (!isSupported) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    if (disableFailure case final kind?) {
      return HydrationReminderFailure<HydrationReminderSchedulingState>(kind);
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
    if (!isSupported) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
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
    pendingDestination = null;
    return HydrationReminderSuccess<HydrationReminderSchedulingState>(
      buildState(owner: null),
    );
  }

  @override
  Future<String?> consumePendingDestination() async {
    consumePendingDestinationCalls++;
    final value = pendingDestination;
    pendingDestination = null;
    return value;
  }

  @override
  void setDestinationHandler(void Function(String destination)? handler) {
    destinationHandler = handler;
  }
}
