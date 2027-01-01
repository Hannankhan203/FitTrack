import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_repository.dart';
import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_settings.dart';

class FakeMotivationalNotificationRepository
    implements MotivationalNotificationRepository {
  FakeMotivationalNotificationRepository({this.isSupported = true});

  @override
  bool isSupported;

  String? activeOwnerUserId;
  final Map<String, MotivationalNotificationSettings> settingsByOwner =
      <String, MotivationalNotificationSettings>{};
  final Map<String, MotivationalNotificationRuntimeState> runtimeByOwner =
      <String, MotivationalNotificationRuntimeState>{};

  MotivationalNotificationPermissionSnapshot permissionSnapshot =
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

  MotivationalNotificationDestination? pendingDestination;
  void Function(MotivationalNotificationDestination destination)?
  destinationHandler;

  final List<String> calls = <String>[];
  int activateOwnerCalls = 0;
  int signOutCalls = 0;
  int getStateCalls = 0;
  int saveSettingsCalls = 0;
  int requestPermissionCalls = 0;
  int openSettingsCalls = 0;
  int consumePendingDestinationCalls = 0;
  int setDestinationHandlerCalls = 0;
  bool openSettingsResult = true;

  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  Function(String ownerUserId)?
  onActivateOwner;
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  Function()?
  onSignOut;
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  Function(String? ownerUserId)?
  onGetState;
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  Function(String ownerUserId, MotivationalNotificationSettings settings)?
  onSaveSettings;
  Future<
    MotivationalNotificationResult<MotivationalNotificationPermissionSnapshot>
  >
  Function()?
  onRequestPermission;

  MotivationalNotificationState buildState({
    String? ownerUserId,
    MotivationalScheduleSyncStatus? scheduleStatus,
    bool? hasPendingAlarm,
    MotivationalPlanReason? planReason,
  }) {
    final owner = ownerUserId ?? activeOwnerUserId;
    final settings = owner == null
        ? null
        : (settingsByOwner[owner] ??
              const MotivationalNotificationSettings.defaults());
    final enabled = settings?.enabled ?? false;
    return MotivationalNotificationState(
      ok: true,
      isSchemaSupported: true,
      hasActiveOwner: owner != null,
      activeOwnerUserId: owner,
      scheduleStatus:
          scheduleStatus ??
          (owner != null && enabled
              ? MotivationalScheduleSyncStatus.scheduled
              : MotivationalScheduleSyncStatus.cancelled),
      hasPendingAlarm: hasPendingAlarm ?? (owner != null && enabled),
      planReason:
          planReason ??
          (owner == null
              ? MotivationalPlanReason.noActiveOwner
              : enabled
              ? MotivationalPlanReason.slotToday
              : MotivationalPlanReason.notificationsDisabled),
      settings: settings,
      runtimeState: owner == null
          ? const MotivationalNotificationRuntimeState.empty()
          : (runtimeByOwner[owner] ??
                const MotivationalNotificationRuntimeState.empty()),
      permission: permissionSnapshot,
    );
  }

  void emitDestination(MotivationalNotificationDestination destination) {
    destinationHandler?.call(destination);
  }

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  activateOwner(String ownerUserId) async {
    calls.add('activateOwner:$ownerUserId');
    activateOwnerCalls++;
    if (onActivateOwner != null) {
      return onActivateOwner!(ownerUserId);
    }
    if (!isSupported) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.unsupportedPlatform);
    }
    final normalized = normalizeMotivationalNotificationOwner(ownerUserId);
    if (normalized == null) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.invalidOwner);
    }
    if (activeOwnerUserId != normalized) {
      pendingDestination = null;
    }
    activeOwnerUserId = normalized;
    settingsByOwner.putIfAbsent(
      normalized,
      () => const MotivationalNotificationSettings.defaults(),
    );
    return MotivationalNotificationSuccess<MotivationalNotificationState>(
      buildState(ownerUserId: normalized),
    );
  }

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  signOut() async {
    calls.add('signOut');
    signOutCalls++;
    if (onSignOut != null) {
      return onSignOut!();
    }
    if (!isSupported) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.unsupportedPlatform);
    }
    activeOwnerUserId = null;
    pendingDestination = null;
    return MotivationalNotificationSuccess<MotivationalNotificationState>(
      buildState(
        ownerUserId: null,
        scheduleStatus: MotivationalScheduleSyncStatus.cancelled,
        hasPendingAlarm: false,
        planReason: MotivationalPlanReason.noActiveOwner,
      ),
    );
  }

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  getState({String? ownerUserId}) async {
    calls.add('getState:${ownerUserId ?? 'null'}');
    getStateCalls++;
    if (onGetState != null) {
      return onGetState!(ownerUserId);
    }
    if (!isSupported) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.unsupportedPlatform);
    }
    if (ownerUserId != null) {
      final normalized = normalizeMotivationalNotificationOwner(ownerUserId);
      if (normalized == null) {
        return const MotivationalNotificationFailure<
          MotivationalNotificationState
        >(MotivationalNotificationFailureKind.invalidOwner);
      }
      if (activeOwnerUserId != normalized) {
        return const MotivationalNotificationFailure<
          MotivationalNotificationState
        >(MotivationalNotificationFailureKind.ownerMismatch);
      }
    }
    return MotivationalNotificationSuccess<MotivationalNotificationState>(
      buildState(ownerUserId: activeOwnerUserId),
    );
  }

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  saveSettings({
    required String ownerUserId,
    required MotivationalNotificationSettings settings,
  }) async {
    calls.add('saveSettings:$ownerUserId');
    saveSettingsCalls++;
    if (onSaveSettings != null) {
      return onSaveSettings!(ownerUserId, settings);
    }
    if (!isSupported) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.unsupportedPlatform);
    }
    final normalized = normalizeMotivationalNotificationOwner(ownerUserId);
    if (normalized == null) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.invalidOwner);
    }
    if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.ownerMismatch);
    }
    final errors = settings.validate();
    if (errors.isNotEmpty) {
      return MotivationalNotificationFailure<MotivationalNotificationState>(
        MotivationalNotificationFailureKind.invalidSettings,
        validationErrors: errors,
      );
    }
    final existing =
        settingsByOwner[normalized] ??
        const MotivationalNotificationSettings.defaults();
    final saved = settings.copyWith(
      scheduleRevision: existing.scheduleRevision + 1,
    );
    activeOwnerUserId = normalized;
    settingsByOwner[normalized] = saved;
    return MotivationalNotificationSuccess<MotivationalNotificationState>(
      buildState(ownerUserId: normalized),
    );
  }

  @override
  Future<
    MotivationalNotificationResult<MotivationalNotificationPermissionSnapshot>
  >
  requestPermission() async {
    calls.add('requestPermission');
    requestPermissionCalls++;
    if (onRequestPermission != null) {
      return onRequestPermission!();
    }
    if (!isSupported) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationPermissionSnapshot
      >(MotivationalNotificationFailureKind.unsupportedPlatform);
    }
    return MotivationalNotificationSuccess<
      MotivationalNotificationPermissionSnapshot
    >(permissionSnapshot);
  }

  @override
  Future<MotivationalNotificationResult<bool>>
  openNotificationSettings() async {
    calls.add('openNotificationSettings');
    openSettingsCalls++;
    if (!isSupported) {
      return const MotivationalNotificationFailure<bool>(
        MotivationalNotificationFailureKind.unsupportedPlatform,
      );
    }
    return MotivationalNotificationSuccess<bool>(openSettingsResult);
  }

  @override
  Future<MotivationalNotificationDestination?>
  consumePendingDestination() async {
    calls.add('consumePendingDestination');
    consumePendingDestinationCalls++;
    if (!isSupported) return null;
    final consumed = pendingDestination;
    pendingDestination = null;
    return consumed;
  }

  @override
  void setDestinationHandler(
    void Function(MotivationalNotificationDestination destination)? handler,
  ) {
    setDestinationHandlerCalls++;
    destinationHandler = handler;
  }
}
