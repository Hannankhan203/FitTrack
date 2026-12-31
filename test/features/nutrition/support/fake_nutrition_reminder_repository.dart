import 'dart:async';

import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_reminder_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_reminder_settings.dart';

/// In-memory fake implementation of [NutritionReminderRepository] for unit,
/// integration, navigation, and widget tests.
///
/// Mirrors the native Android owner-scoped contract: individual meal
/// preferences are preserved across master-switch toggles and sign-outs,
/// owner UUIDs are validated canonically, and mutation failures can attach
/// partial [NutritionReminderState] snapshots when simulating scheduling errors.
class FakeNutritionReminderRepository implements NutritionReminderRepository {
  FakeNutritionReminderRepository({
    this.isSupported = true,
    this.isSchemaSupported = true,
    NutritionNotificationPermissionSnapshot? permission,
  }) : permission =
           permission ??
           const NutritionNotificationPermissionSnapshot(
             status: NutritionNotificationPermissionStatus.granted,
             notificationsEnabled: true,
             channelEnabled: true,
             runtimePermissionGranted: true,
             canShowNotification: true,
             hasRequestedPermission: true,
             channelState: NutritionChannelState.enabled,
           );

  @override
  final bool isSupported;

  bool isSchemaSupported;
  String? activeOwnerUserId;

  final Map<String, NutritionReminderSettings> preservedSettingsByOwner =
      <String, NutritionReminderSettings>{};

  NutritionNotificationPermissionSnapshot permission;
  NutritionNotificationPermissionSnapshot? permissionAfterRequest;
  bool openNotificationSettingsResult = true;

  NutritionNotificationDestination? pendingDestination;
  void Function(NutritionNotificationDestination destination)?
  destinationHandler;

  int activateOwnerCalls = 0;
  int getSettingsCalls = 0;
  int saveSettingsCalls = 0;
  int setMasterEnabledCalls = 0;
  int updateMealConfigCalls = 0;
  int signOutCalls = 0;
  int getPermissionCalls = 0;
  int requestPermissionCalls = 0;
  int openNotificationSettingsCalls = 0;
  int consumePendingDestinationCalls = 0;

  final List<String> activatedOwnersLog = <String>[];
  final List<NutritionReminderSettings> savedSettingsLog =
      <NutritionReminderSettings>[];
  final List<({String ownerUserId, bool masterEnabled})> masterEnabledLog =
      <({String ownerUserId, bool masterEnabled})>[];
  final List<
    ({
      String ownerUserId,
      MealType mealType,
      bool enabled,
      int minuteOfDay,
    })
  >
  updatedMealsLog =
      <
        ({
          String ownerUserId,
          MealType mealType,
          bool enabled,
          int minuteOfDay,
        })
      >[];

  Completer<NutritionReminderResult<NutritionReminderState>>? activateGate;
  Completer<NutritionReminderResult<NutritionReminderState>>? getSettingsGate;
  Completer<NutritionReminderResult<NutritionReminderState>>? saveGate;
  Completer<NutritionReminderResult<NutritionReminderState>>? masterGate;
  Completer<NutritionReminderResult<NutritionReminderState>>? updateMealGate;
  Completer<NutritionReminderResult<NutritionReminderState>>? signOutGate;
  Completer<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>?
  requestPermissionGate;
  Completer<NutritionReminderResult<bool>>? openSettingsGate;

  NutritionReminderFailureKind? activateFailure;
  NutritionReminderFailureKind? getSettingsFailure;
  NutritionReminderFailureKind? saveFailure;
  NutritionReminderFailureKind? masterFailure;
  NutritionReminderFailureKind? updateMealFailure;
  NutritionReminderFailureKind? signOutFailure;
  NutritionReminderFailureKind? permissionFailure;
  NutritionReminderFailureKind? requestPermissionFailure;
  NutritionReminderFailureKind? openSettingsFailure;
  String? failureMessage;

  NutritionScheduleSyncStatus? scheduleStatusOverride;
  bool? hasPendingAlarmOverride;
  Map<MealType, NutritionScheduleSyncStatus> mealScheduleStatusOverrides =
      const <MealType, NutritionScheduleSyncStatus>{};
  Map<MealType, String?> mealErrorCategoryOverrides =
      const <MealType, String?>{};

  void emitWarmDestination(NutritionNotificationDestination destination) {
    destinationHandler?.call(destination);
  }

  /// Builds a typed [NutritionReminderState] snapshot matching the native
  /// Android contract for [owner].
  NutritionReminderState buildState({
    required String? owner,
    NutritionScheduleSyncStatus? scheduleStatusOverride,
    bool? hasPendingAlarmOverride,
    bool? isSchemaSupportedOverride,
    Map<MealType, NutritionScheduleSyncStatus>? mealScheduleStatusOverrides,
    Map<MealType, String?>? mealErrorCategoryOverrides,
  }) {
    if (!isSupported) {
      return const NutritionReminderState.unavailable();
    }
    final schemaSupported = isSchemaSupportedOverride ?? isSchemaSupported;
    final normalizedOwner = normalizeNutritionReminderOwner(owner);
    final settings = normalizedOwner == null
        ? null
        : (preservedSettingsByOwner[normalizedOwner] ??
              NutritionReminderSettings.defaults());

    final effectiveMealStatuses =
        mealScheduleStatusOverrides ?? this.mealScheduleStatusOverrides;
    final effectiveMealErrors =
        mealErrorCategoryOverrides ?? this.mealErrorCategoryOverrides;
    final resolvedGlobalOverride =
        scheduleStatusOverride ?? this.scheduleStatusOverride;

    final meals = <MealType, NutritionMealReminderState>{};
    var anyPending = false;
    var anyScheduleFailed = false;

    for (final meal in MealType.values) {
      final config = settings?.configFor(meal);
      final isActive =
          schemaSupported &&
          normalizedOwner != null &&
          (settings?.masterEnabled ?? false) &&
          (config?.enabled ?? false);
      final mealStatus =
          effectiveMealStatuses[meal] ??
          resolvedGlobalOverride ??
          (isActive
              ? NutritionScheduleSyncStatus.scheduled
              : NutritionScheduleSyncStatus.cancelled);
      final failed = mealStatus == NutritionScheduleSyncStatus.scheduleFailed;
      if (failed) {
        anyScheduleFailed = true;
      }
      final pendingAlarm =
          hasPendingAlarmOverride ??
          this.hasPendingAlarmOverride ??
          (isActive && !failed);
      if (pendingAlarm) {
        anyPending = true;
      }

      final planReason = normalizedOwner == null
          ? NutritionPlanReason.noActiveOwner
          : !(settings?.masterEnabled ?? false)
          ? NutritionPlanReason.masterDisabled
          : !(config?.enabled ?? false)
          ? NutritionPlanReason.mealDisabled
          : NutritionPlanReason.scheduledToday;

      meals[meal] = NutritionMealReminderState(
        mealType: meal,
        enabled: config?.enabled,
        minuteOfDay: config?.minuteOfDay,
        isActive: isActive,
        shouldScheduleAlarm: isActive,
        planReason: planReason,
        scheduleStatus: mealStatus,
        hasPendingAlarm: pendingAlarm,
        lastScheduledRevision: isActive ? settings?.scheduleRevision : null,
        errorCategory: effectiveMealErrors[meal],
      );
    }

    final overallStatus =
        resolvedGlobalOverride ??
        (anyScheduleFailed
            ? NutritionScheduleSyncStatus.scheduleFailed
            : anyPending
            ? NutritionScheduleSyncStatus.scheduled
            : NutritionScheduleSyncStatus.cancelled);

    return NutritionReminderState(
      isSchemaSupported: schemaSupported,
      hasActiveOwner: normalizedOwner != null,
      activeOwnerUserId: normalizedOwner,
      scheduleStatus: overallStatus,
      hasAnyPendingAlarm:
          hasPendingAlarmOverride ?? this.hasPendingAlarmOverride ?? anyPending,
      settings: settings,
      meals: Map<MealType, NutritionMealReminderState>.unmodifiable(meals),
      permission: permission,
    );
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> activateOwner(
    String ownerUserId,
  ) async {
    activateOwnerCalls++;
    final gate = activateGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalized = normalizeNutritionReminderOwner(ownerUserId);
    if (normalized == null) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidOwner,
      );
    }
    if (activateFailure case final kind?) {
      return NutritionReminderFailure<NutritionReminderState>(
        kind,
        message: failureMessage,
      );
    }
    activeOwnerUserId = normalized;
    activatedOwnersLog.add(normalized);
    preservedSettingsByOwner.putIfAbsent(
      normalized,
      () => NutritionReminderSettings.defaults(),
    );
    return NutritionReminderSuccess<NutritionReminderState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> getSettings({
    String? ownerUserId,
  }) async {
    getSettingsCalls++;
    final gate = getSettingsGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    if (getSettingsFailure case final kind?) {
      return NutritionReminderFailure<NutritionReminderState>(
        kind,
        message: failureMessage,
      );
    }
    if (ownerUserId != null) {
      final normalized = normalizeNutritionReminderOwner(ownerUserId);
      if (normalized == null) {
        return const NutritionReminderFailure<NutritionReminderState>(
          NutritionReminderFailureKind.invalidOwner,
        );
      }
      if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
        return const NutritionReminderFailure<NutritionReminderState>(
          NutritionReminderFailureKind.ownerMismatch,
        );
      }
      return NutritionReminderSuccess<NutritionReminderState>(
        buildState(owner: normalized),
      );
    }
    return NutritionReminderSuccess<NutritionReminderState>(
      buildState(owner: activeOwnerUserId),
    );
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> saveSettings({
    required String ownerUserId,
    required NutritionReminderSettings settings,
  }) async {
    saveSettingsCalls++;
    savedSettingsLog.add(settings);
    final gate = saveGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalized = normalizeNutritionReminderOwner(ownerUserId);
    if (normalized == null) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidOwner,
      );
    }
    if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.ownerMismatch,
      );
    }
    final failureKind = saveFailure;
    if (failureKind != null &&
        failureKind != NutritionReminderFailureKind.schedulingFailed) {
      return NutritionReminderFailure<NutritionReminderState>(
        failureKind,
        message: failureMessage,
      );
    }

    final current = preservedSettingsByOwner[normalized];
    final nextRevision = current == null
        ? settings.scheduleRevision
        : (settings.scheduleRevision > current.scheduleRevision
              ? settings.scheduleRevision
              : current.scheduleRevision + 1);
    activeOwnerUserId = normalized;
    preservedSettingsByOwner[normalized] = settings.copyWith(
      scheduleRevision: nextRevision,
    );

    if (failureKind == NutritionReminderFailureKind.schedulingFailed) {
      return NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.schedulingFailed,
        state: buildState(
          owner: normalized,
          scheduleStatusOverride: NutritionScheduleSyncStatus.scheduleFailed,
          hasPendingAlarmOverride: false,
        ),
        message: failureMessage,
      );
    }

    return NutritionReminderSuccess<NutritionReminderState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> setMasterEnabled({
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
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalized = normalizeNutritionReminderOwner(ownerUserId);
    if (normalized == null) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidOwner,
      );
    }
    if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.ownerMismatch,
      );
    }
    final failureKind = masterFailure;
    if (failureKind != null &&
        failureKind != NutritionReminderFailureKind.schedulingFailed) {
      return NutritionReminderFailure<NutritionReminderState>(
        failureKind,
        message: failureMessage,
      );
    }

    final current =
        preservedSettingsByOwner[normalized] ??
        NutritionReminderSettings.defaults();
    activeOwnerUserId = normalized;
    preservedSettingsByOwner[normalized] = current.copyWith(
      masterEnabled: masterEnabled,
      scheduleRevision: current.scheduleRevision + 1,
    );

    if (failureKind == NutritionReminderFailureKind.schedulingFailed) {
      return NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.schedulingFailed,
        state: buildState(
          owner: normalized,
          scheduleStatusOverride: NutritionScheduleSyncStatus.scheduleFailed,
          hasPendingAlarmOverride: false,
        ),
        message: failureMessage,
      );
    }

    return NutritionReminderSuccess<NutritionReminderState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> updateMealConfig({
    required String ownerUserId,
    required MealType mealType,
    required bool enabled,
    required int minuteOfDay,
  }) async {
    updateMealConfigCalls++;
    updatedMealsLog.add((
      ownerUserId: ownerUserId,
      mealType: mealType,
      enabled: enabled,
      minuteOfDay: minuteOfDay,
    ));
    final gate = updateMealGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalized = normalizeNutritionReminderOwner(ownerUserId);
    if (normalized == null) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidOwner,
      );
    }
    if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.ownerMismatch,
      );
    }
    final validationError = NutritionMealReminderConfig.validate(
      mealType: mealType,
      minuteOfDay: minuteOfDay,
    );
    if (validationError != null) {
      return NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidSettings,
        validationError: validationError,
        mealType: mealType,
        message: NutritionMealReminderConfig.messageForError(
          validationError,
          mealType: mealType,
        ),
      );
    }
    final failureKind = updateMealFailure;
    if (failureKind != null &&
        failureKind != NutritionReminderFailureKind.schedulingFailed) {
      return NutritionReminderFailure<NutritionReminderState>(
        failureKind,
        message: failureMessage,
      );
    }

    final current =
        preservedSettingsByOwner[normalized] ??
        NutritionReminderSettings.defaults();
    final updatedConfig = NutritionMealReminderConfig(
      mealType: mealType,
      enabled: enabled,
      minuteOfDay: minuteOfDay,
    );
    activeOwnerUserId = normalized;
    preservedSettingsByOwner[normalized] = current
        .withMealConfig(updatedConfig)
        .copyWith(scheduleRevision: current.scheduleRevision + 1);

    if (failureKind == NutritionReminderFailureKind.schedulingFailed) {
      return NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.schedulingFailed,
        state: buildState(
          owner: normalized,
          scheduleStatusOverride: NutritionScheduleSyncStatus.scheduleFailed,
          hasPendingAlarmOverride: false,
          mealScheduleStatusOverrides: <MealType, NutritionScheduleSyncStatus>{
            ...mealScheduleStatusOverrides,
            mealType: NutritionScheduleSyncStatus.scheduleFailed,
          },
        ),
        mealType: mealType,
        message: failureMessage,
      );
    }

    return NutritionReminderSuccess<NutritionReminderState>(
      buildState(owner: normalized),
    );
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> signOut() async {
    signOutCalls++;
    final gate = signOutGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    if (signOutFailure case final kind?) {
      return NutritionReminderFailure<NutritionReminderState>(
        kind,
        message: failureMessage,
      );
    }
    activeOwnerUserId = null;
    pendingDestination = null;
    return NutritionReminderSuccess<NutritionReminderState>(
      buildState(owner: null),
    );
  }

  @override
  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  getNotificationPermissionStatus() async {
    getPermissionCalls++;
    if (!isSupported) {
      return const NutritionReminderFailure<
        NutritionNotificationPermissionSnapshot
      >(NutritionReminderFailureKind.unsupportedPlatform);
    }
    if (permissionFailure case final kind?) {
      return NutritionReminderFailure<NutritionNotificationPermissionSnapshot>(
        kind,
        message: failureMessage,
      );
    }
    return NutritionReminderSuccess<NutritionNotificationPermissionSnapshot>(
      permission,
    );
  }

  @override
  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  requestNotificationPermission() async {
    requestPermissionCalls++;
    final gate = requestPermissionGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const NutritionReminderFailure<
        NutritionNotificationPermissionSnapshot
      >(NutritionReminderFailureKind.unsupportedPlatform);
    }
    if (requestPermissionFailure case final kind?) {
      return NutritionReminderFailure<NutritionNotificationPermissionSnapshot>(
        kind,
        message: failureMessage,
      );
    }
    if (permissionAfterRequest != null) {
      permission = permissionAfterRequest!;
    }
    return NutritionReminderSuccess<NutritionNotificationPermissionSnapshot>(
      permission,
    );
  }

  @override
  Future<NutritionReminderResult<bool>> openNotificationSettings() async {
    openNotificationSettingsCalls++;
    final gate = openSettingsGate;
    if (gate != null) {
      return gate.future;
    }
    if (!isSupported) {
      return const NutritionReminderFailure<bool>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    if (openSettingsFailure case final kind?) {
      return NutritionReminderFailure<bool>(kind, message: failureMessage);
    }
    return NutritionReminderSuccess<bool>(openNotificationSettingsResult);
  }

  @override
  Future<NutritionNotificationDestination?> consumePendingDestination() async {
    consumePendingDestinationCalls++;
    final value = pendingDestination;
    pendingDestination = null;
    return value;
  }

  @override
  void setDestinationHandler(
    void Function(NutritionNotificationDestination destination)? handler,
  ) {
    destinationHandler = handler;
  }
}
