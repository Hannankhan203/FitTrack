import 'dart:async';

import 'package:fittrack/features/workout_reminders/domain/workout_reminder_repository.dart';
import 'package:fittrack/features/workout_reminders/domain/workout_reminder_settings.dart';

/// In-memory fake implementation of [WorkoutReminderRepository] for unit,
/// controller, and scope widget tests.
///
/// Mirrors the native Android `WorkoutReminderStore` and
/// `WorkoutReminderPlanner` contracts: per-owner preferences and effective-dated
/// weekday histories remain dormant across sign-out and account switches, owner
/// UUIDs are validated canonically, completion snapshots are owner- and
/// date-scoped, and `schedulingFailed` failures can attach partial
/// [WorkoutReminderState] snapshots.
class FakeWorkoutReminderRepository implements WorkoutReminderRepository {
  FakeWorkoutReminderRepository({
    this.isSupported = true,
    this.isSchemaSupported = true,
    WorkoutNotificationPermissionSnapshot? permission,
    DateTime Function()? now,
  }) : permission =
           permission ??
           const WorkoutNotificationPermissionSnapshot(
             status: WorkoutReminderPermissionStatus.granted,
             notificationsEnabled: true,
             channelEnabled: true,
             runtimePermissionGranted: true,
             canShowNotification: true,
             hasRequestedPermission: true,
             channelState: WorkoutChannelState.enabled,
           ),
       now = now ?? (() => DateTime(2026, 12, 30, 10, 0));

  @override
  final bool isSupported;

  bool isSchemaSupported;
  String? activeOwnerUserId;
  DateTime Function() now;

  final Map<String, WorkoutReminderSettings> preservedSettingsByOwner =
      <String, WorkoutReminderSettings>{};
  final Map<String, WorkoutReminderDailyCompletionSnapshot>
  completionSnapshotsByOwner =
      <String, WorkoutReminderDailyCompletionSnapshot>{};

  WorkoutNotificationPermissionSnapshot permission;
  WorkoutNotificationPermissionSnapshot? permissionAfterRequest;
  bool openNotificationSettingsResult = true;

  WorkoutNotificationDestination? pendingDestination;
  void Function(WorkoutNotificationDestination destination)? destinationHandler;

  int activateOwnerCalls = 0;
  int signOutCalls = 0;
  int getSettingsCalls = 0;
  int saveSettingsCalls = 0;
  int setMasterEnabledCalls = 0;
  int syncWeekdayScheduleCalls = 0;
  int syncCompletionSnapshotCalls = 0;
  int cancelPendingRemindersCalls = 0;
  int getPermissionCalls = 0;
  int requestPermissionCalls = 0;
  int openNotificationSettingsCalls = 0;
  int consumePendingDestinationCalls = 0;

  final List<String> activatedOwnersLog = <String>[];
  final List<WorkoutReminderSettings> savedSettingsLog =
      <WorkoutReminderSettings>[];
  final List<({String ownerUserId, bool masterEnabled})> masterEnabledLog =
      <({String ownerUserId, bool masterEnabled})>[];
  final List<
    ({
      String ownerUserId,
      Set<int>? weekdays,
      String? effectiveFromDateKey,
      List<WorkoutWeekdayScheduleEntry>? scheduleHistory,
    })
  >
  syncedWeekdaySchedulesLog =
      <
        ({
          String ownerUserId,
          Set<int>? weekdays,
          String? effectiveFromDateKey,
          List<WorkoutWeekdayScheduleEntry>? scheduleHistory,
        })
      >[];
  final List<WorkoutReminderDailyCompletionSnapshot> syncedSnapshotsLog =
      <WorkoutReminderDailyCompletionSnapshot>[];

  Completer<WorkoutReminderResult<WorkoutReminderState>>? activateGate;
  Completer<WorkoutReminderResult<WorkoutReminderState>>? signOutGate;
  Completer<WorkoutReminderResult<WorkoutReminderState>>? getSettingsGate;
  Completer<WorkoutReminderResult<WorkoutReminderState>>? saveGate;
  Completer<WorkoutReminderResult<WorkoutReminderState>>? masterGate;
  Completer<WorkoutReminderResult<WorkoutReminderState>>? syncWeekdayGate;
  Completer<WorkoutReminderResult<WorkoutReminderState>>? syncCompletionGate;
  Completer<WorkoutReminderResult<WorkoutReminderState>>? cancelGate;
  Completer<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>?
  getPermissionGate;
  Completer<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>?
  requestPermissionGate;
  Completer<WorkoutReminderResult<bool>>? openSettingsGate;

  WorkoutReminderFailureKind? activateFailure;
  WorkoutReminderFailureKind? signOutFailure;
  WorkoutReminderFailureKind? getSettingsFailure;
  WorkoutReminderFailureKind? saveFailure;
  WorkoutReminderFailureKind? masterFailure;
  WorkoutReminderFailureKind? syncWeekdayFailure;
  WorkoutReminderFailureKind? syncCompletionFailure;
  WorkoutReminderFailureKind? cancelFailure;
  WorkoutReminderFailureKind? permissionFailure;
  WorkoutReminderFailureKind? requestPermissionFailure;
  WorkoutReminderFailureKind? openSettingsFailure;
  String? failureMessage;

  WorkoutScheduleSyncStatus? scheduleStatusOverride;
  bool? hasPendingAlarmOverride;
  WorkoutPlanReason? planReasonOverride;
  int? nextTriggerEpochMsOverride;
  String? errorCategoryOverride;

  void emitWarmDestination(WorkoutNotificationDestination destination) {
    destinationHandler?.call(destination);
  }

  /// Builds a typed [WorkoutReminderState] matching native `buildStateMap()`.
  WorkoutReminderState buildState({
    required String? owner,
    WorkoutScheduleSyncStatus? scheduleStatusOverride,
    bool? hasPendingAlarmOverride,
    bool? isSchemaSupportedOverride,
    String? errorCategoryOverride,
  }) {
    if (!isSupported) {
      return const WorkoutReminderState.unavailable();
    }
    final schemaSupported = isSchemaSupportedOverride ?? isSchemaSupported;
    final normalizedOwner = normalizeWorkoutReminderOwner(owner);
    final settings = normalizedOwner == null
        ? null
        : (preservedSettingsByOwner[normalizedOwner] ??
              const WorkoutReminderSettings.defaults());
    final snapshot = normalizedOwner == null
        ? null
        : completionSnapshotsByOwner[normalizedOwner];

    final localNow = now();
    final todayKey = formatWorkoutReminderLocalDate(localNow);
    final resolvedTodayWeekdays =
        settings?.resolvedWeekdaysForDate(todayKey) ?? const <int>{};
    final isTodayScheduled =
        normalizedOwner != null &&
        settings != null &&
        resolvedTodayWeekdays.contains(localNow.weekday);
    final isCompletedToday =
        normalizedOwner != null &&
        snapshot != null &&
        snapshot.isAuthoritativeFor(normalizedOwner, todayKey);
    final hasAnyConfiguredWeekdays =
        settings != null &&
        (settings.weekdays.isNotEmpty ||
            settings.scheduleHistory.any((entry) => entry.weekdays.isNotEmpty));

    final bool shouldSchedule;
    final WorkoutPlanReason planReason;
    if (normalizedOwner == null) {
      shouldSchedule = false;
      planReason = WorkoutPlanReason.noActiveOwner;
    } else if (!settings!.masterEnabled) {
      shouldSchedule = false;
      planReason = WorkoutPlanReason.remindersDisabled;
    } else if (!hasAnyConfiguredWeekdays) {
      shouldSchedule = false;
      planReason = WorkoutPlanReason.noSelectedWeekdays;
    } else if (isTodayScheduled && isCompletedToday) {
      shouldSchedule = false;
      planReason = WorkoutPlanReason.completedToday;
    } else if (isTodayScheduled) {
      shouldSchedule = true;
      planReason = WorkoutPlanReason.slotToday;
    } else {
      shouldSchedule = true;
      planReason = WorkoutPlanReason.nextSelectedDay;
    }

    final resolvedStatus =
        scheduleStatusOverride ??
        this.scheduleStatusOverride ??
        (shouldSchedule
            ? WorkoutScheduleSyncStatus.scheduled
            : WorkoutScheduleSyncStatus.cancelled);
    final failed = resolvedStatus == WorkoutScheduleSyncStatus.scheduleFailed;
    final resolvedPending =
        hasPendingAlarmOverride ??
        this.hasPendingAlarmOverride ??
        (shouldSchedule && !failed);
    final triggerMs = resolvedPending
        ? (nextTriggerEpochMsOverride ??
              localNow.add(const Duration(hours: 2)).millisecondsSinceEpoch)
        : null;

    return WorkoutReminderState(
      isSchemaSupported: schemaSupported,
      hasActiveOwner: normalizedOwner != null,
      activeOwnerUserId: normalizedOwner,
      scheduleStatus: resolvedStatus,
      hasPendingAlarm: resolvedPending,
      planReason: planReasonOverride ?? planReason,
      nextTriggerEpochMs: triggerMs,
      nextTriggerDateKey: resolvedPending ? todayKey : null,
      isTodayScheduled: isTodayScheduled,
      isCompletedToday: isCompletedToday,
      settings: settings,
      runtimeState: WorkoutReminderRuntimeState(
        nextPlannedTriggerEpochMs: triggerMs,
        lastScheduledRevision: settings?.scheduleRevision,
        dailySlotsDateKey: resolvedPending ? todayKey : null,
        dailySlotsEpochMs: resolvedPending ? <int>[triggerMs!] : null,
        completionSnapshot: snapshot,
      ),
      permission: permission,
      errorCategory: errorCategoryOverride ?? this.errorCategoryOverride,
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> activateOwner(
    String ownerUserId,
  ) async {
    activateOwnerCalls++;
    final gate = activateGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalized = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalized == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidOwner,
      );
    }
    if (activateFailure case final kind?) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        kind,
        message: failureMessage,
      );
    }
    activeOwnerUserId = normalized;
    activatedOwnersLog.add(normalized);
    preservedSettingsByOwner.putIfAbsent(
      normalized,
      () => const WorkoutReminderSettings.defaults(),
    );
    return WorkoutReminderSuccess<WorkoutReminderState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> signOut() async {
    signOutCalls++;
    final gate = signOutGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    if (signOutFailure case final kind?) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        kind,
        message: failureMessage,
      );
    }
    activeOwnerUserId = null;
    pendingDestination = null;
    return WorkoutReminderSuccess<WorkoutReminderState>(
      buildState(owner: null),
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> getSettings({
    String? ownerUserId,
  }) async {
    getSettingsCalls++;
    final gate = getSettingsGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    if (getSettingsFailure case final kind?) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        kind,
        message: failureMessage,
      );
    }
    if (ownerUserId != null) {
      final normalized = normalizeWorkoutReminderOwner(ownerUserId);
      if (normalized == null) {
        return const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.invalidOwner,
        );
      }
      if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
        return const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.ownerMismatch,
        );
      }
      return WorkoutReminderSuccess<WorkoutReminderState>(
        buildState(owner: normalized),
      );
    }
    return WorkoutReminderSuccess<WorkoutReminderState>(
      buildState(owner: activeOwnerUserId),
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> saveSettings({
    required String ownerUserId,
    required WorkoutReminderSettings settings,
    bool includeScheduleHistory = false,
  }) async {
    saveSettingsCalls++;
    savedSettingsLog.add(settings);
    final gate = saveGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalized = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalized == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidOwner,
      );
    }
    if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.ownerMismatch,
      );
    }
    final errors = settings.validate();
    if (errors.isNotEmpty) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidSettings,
        validationErrors: errors,
        message: WorkoutReminderSettings.messageForValidationError(
          errors.first,
        ),
      );
    }
    final failureKind = saveFailure;
    if (failureKind != null &&
        failureKind != WorkoutReminderFailureKind.schedulingFailed) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        failureKind,
        message: failureMessage,
      );
    }

    final current =
        preservedSettingsByOwner[normalized] ??
        const WorkoutReminderSettings.defaults();
    final updated = settings.copyWith(
      scheduleRevision: current.scheduleRevision + 1,
      scheduleHistory: includeScheduleHistory
          ? settings.scheduleHistory
          : current.scheduleHistory,
    );
    activeOwnerUserId = normalized;
    preservedSettingsByOwner[normalized] = updated;

    if (failureKind == WorkoutReminderFailureKind.schedulingFailed) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.schedulingFailed,
        state: buildState(
          owner: normalized,
          scheduleStatusOverride: WorkoutScheduleSyncStatus.scheduleFailed,
          hasPendingAlarmOverride: false,
          errorCategoryOverride: 'alarm_schedule_failed',
        ),
        message: failureMessage,
      );
    }

    return WorkoutReminderSuccess<WorkoutReminderState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> setMasterEnabled({
    required String ownerUserId,
    required bool masterEnabled,
  }) async {
    setMasterEnabledCalls++;
    masterEnabledLog.add((
      ownerUserId: ownerUserId,
      masterEnabled: masterEnabled,
    ));
    final gate = masterGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalized = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalized == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidOwner,
      );
    }
    if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.ownerMismatch,
      );
    }
    final failureKind = masterFailure;
    if (failureKind != null &&
        failureKind != WorkoutReminderFailureKind.schedulingFailed) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        failureKind,
        message: failureMessage,
      );
    }

    final current =
        preservedSettingsByOwner[normalized] ??
        const WorkoutReminderSettings.defaults();
    activeOwnerUserId = normalized;
    preservedSettingsByOwner[normalized] = current.copyWith(
      masterEnabled: masterEnabled,
      scheduleRevision: current.scheduleRevision + 1,
    );

    if (failureKind == WorkoutReminderFailureKind.schedulingFailed) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.schedulingFailed,
        state: buildState(
          owner: normalized,
          scheduleStatusOverride: WorkoutScheduleSyncStatus.scheduleFailed,
          hasPendingAlarmOverride: false,
          errorCategoryOverride: 'alarm_schedule_failed',
        ),
        message: failureMessage,
      );
    }

    return WorkoutReminderSuccess<WorkoutReminderState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> syncWeekdaySchedule({
    required String ownerUserId,
    Set<int>? weekdays,
    String? effectiveFromDateKey,
    List<WorkoutWeekdayScheduleEntry>? scheduleHistory,
  }) async {
    syncWeekdayScheduleCalls++;
    syncedWeekdaySchedulesLog.add((
      ownerUserId: ownerUserId,
      weekdays: weekdays == null ? null : Set<int>.unmodifiable(weekdays),
      effectiveFromDateKey: effectiveFromDateKey,
      scheduleHistory: scheduleHistory == null
          ? null
          : List<WorkoutWeekdayScheduleEntry>.unmodifiable(scheduleHistory),
    ));
    final gate = syncWeekdayGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalized = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalized == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidOwner,
      );
    }
    if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.ownerMismatch,
      );
    }
    if (weekdays == null && scheduleHistory == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidArguments,
      );
    }

    final failureKind = syncWeekdayFailure;
    if (failureKind != null &&
        failureKind != WorkoutReminderFailureKind.schedulingFailed) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        failureKind,
        message: failureMessage,
      );
    }

    final current =
        preservedSettingsByOwner[normalized] ??
        const WorkoutReminderSettings.defaults();
    var nextHistory = current.scheduleHistory;
    if (scheduleHistory != null) {
      final normalizedHistory =
          WorkoutEffectiveScheduleResolver.normalizeHistory(scheduleHistory);
      if (normalizedHistory == null) {
        return const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.invalidSettings,
          validationErrors: <WorkoutSettingsValidationError>[
            WorkoutSettingsValidationError.invalidScheduleHistory,
          ],
        );
      }
      nextHistory = normalizedHistory;
    } else if (effectiveFromDateKey != null && weekdays != null) {
      final merged =
          current.scheduleHistory
              .where((e) => e.effectiveFromDateKey != effectiveFromDateKey)
              .toList()
            ..add(
              WorkoutWeekdayScheduleEntry(
                effectiveFromDateKey: effectiveFromDateKey,
                weekdays: weekdays,
              ),
            );
      final normalizedHistory =
          WorkoutEffectiveScheduleResolver.normalizeHistory(merged);
      if (normalizedHistory == null) {
        return const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.invalidSettings,
          validationErrors: <WorkoutSettingsValidationError>[
            WorkoutSettingsValidationError.invalidScheduleHistory,
          ],
        );
      }
      nextHistory = normalizedHistory;
    }

    final nextWeekdays =
        weekdays ??
        WorkoutEffectiveScheduleResolver.resolveForDate(
          dateKey: formatWorkoutReminderLocalDate(now()),
          history: nextHistory,
          fallbackWeekdays: current.weekdays,
        );

    activeOwnerUserId = normalized;
    preservedSettingsByOwner[normalized] = current.copyWith(
      weekdays: nextWeekdays,
      scheduleHistory: nextHistory,
      scheduleRevision: current.scheduleRevision + 1,
    );

    if (failureKind == WorkoutReminderFailureKind.schedulingFailed) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.schedulingFailed,
        state: buildState(
          owner: normalized,
          scheduleStatusOverride: WorkoutScheduleSyncStatus.scheduleFailed,
          hasPendingAlarmOverride: false,
          errorCategoryOverride: 'alarm_schedule_failed',
        ),
        message: failureMessage,
      );
    }

    return WorkoutReminderSuccess<WorkoutReminderState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> syncCompletionSnapshot({
    required String ownerUserId,
    required WorkoutReminderDailyCompletionSnapshot snapshot,
  }) async {
    syncCompletionSnapshotCalls++;
    syncedSnapshotsLog.add(snapshot);
    final gate = syncCompletionGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalized = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalized == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidOwner,
      );
    }
    if (snapshot.ownerUserId != normalized ||
        (activeOwnerUserId != null && activeOwnerUserId != normalized)) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.ownerMismatch,
      );
    }
    final failureKind = syncCompletionFailure;
    if (failureKind != null &&
        failureKind != WorkoutReminderFailureKind.schedulingFailed) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        failureKind,
        message: failureMessage,
      );
    }

    completionSnapshotsByOwner[normalized] = snapshot;
    if (failureKind == WorkoutReminderFailureKind.schedulingFailed) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.schedulingFailed,
        state: buildState(
          owner: normalized,
          scheduleStatusOverride: WorkoutScheduleSyncStatus.scheduleFailed,
          hasPendingAlarmOverride: false,
        ),
        message: failureMessage,
      );
    }

    return WorkoutReminderSuccess<WorkoutReminderState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>>
  cancelPendingReminders() async {
    cancelPendingRemindersCalls++;
    final gate = cancelGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    if (cancelFailure case final kind?) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        kind,
        message: failureMessage,
      );
    }
    return WorkoutReminderSuccess<WorkoutReminderState>(
      buildState(
        owner: activeOwnerUserId,
        scheduleStatusOverride: WorkoutScheduleSyncStatus.cancelled,
        hasPendingAlarmOverride: false,
      ),
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  getNotificationPermissionStatus() async {
    getPermissionCalls++;
    final gate = getPermissionGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<
        WorkoutNotificationPermissionSnapshot
      >(WorkoutReminderFailureKind.unsupportedPlatform);
    }
    if (permissionFailure case final kind?) {
      return WorkoutReminderFailure<WorkoutNotificationPermissionSnapshot>(
        kind,
        message: failureMessage,
      );
    }
    return WorkoutReminderSuccess<WorkoutNotificationPermissionSnapshot>(
      permission,
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  requestNotificationPermission() async {
    requestPermissionCalls++;
    final gate = requestPermissionGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<
        WorkoutNotificationPermissionSnapshot
      >(WorkoutReminderFailureKind.unsupportedPlatform);
    }
    if (requestPermissionFailure case final kind?) {
      return WorkoutReminderFailure<WorkoutNotificationPermissionSnapshot>(
        kind,
        message: failureMessage,
      );
    }
    if (permissionAfterRequest != null) {
      permission = permissionAfterRequest!;
    }
    return WorkoutReminderSuccess<WorkoutNotificationPermissionSnapshot>(
      permission,
    );
  }

  @override
  Future<WorkoutReminderResult<bool>> openNotificationSettings() async {
    openNotificationSettingsCalls++;
    final gate = openSettingsGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const WorkoutReminderFailure<bool>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    if (openSettingsFailure case final kind?) {
      return WorkoutReminderFailure<bool>(kind, message: failureMessage);
    }
    return WorkoutReminderSuccess<bool>(openNotificationSettingsResult);
  }

  @override
  Future<WorkoutNotificationDestination?> consumePendingDestination() async {
    consumePendingDestinationCalls++;
    final value = pendingDestination;
    pendingDestination = null;
    return value;
  }

  @override
  void setDestinationHandler(
    void Function(WorkoutNotificationDestination destination)? handler,
  ) {
    destinationHandler = handler;
  }
}
