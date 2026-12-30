import 'hydration_reminder_settings.dart';

/// Sanitized native bridge and persistence failure categories for hydration
/// reminder operations.
enum HydrationReminderFailureKind {
  unsupportedPlatform,
  unavailable,
  invalidOwner,
  ownerMismatch,
  invalidSettings,
  invalidArguments,
  schedulingFailed,
  storageError,
  unexpected,
}

sealed class HydrationReminderResult<T> {
  const HydrationReminderResult();
}

final class HydrationReminderSuccess<T> extends HydrationReminderResult<T> {
  const HydrationReminderSuccess(this.value);

  final T value;
}

final class HydrationReminderFailure<T> extends HydrationReminderResult<T> {
  const HydrationReminderFailure(
    this.kind, {
    this.schedulingState,
    this.validationError,
    this.errorCode,
  });

  final HydrationReminderFailureKind kind;
  final HydrationReminderSchedulingState? schedulingState;
  final HydrationReminderValidationError? validationError;
  final String? errorCode;
}

/// Platform-independent repository contract for native hydration reminder
/// scheduling, OS notification permissions, owner isolation, and snapshot sync.
abstract interface class HydrationReminderRepository {
  bool get isSupported;

  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  checkPermission();

  /// Triggers an OS permission prompt **only** for explicit user interaction.
  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  requestPermission();

  Future<HydrationReminderResult<bool>> openNotificationSettings();

  /// Activates [ownerUserId] in the native store, clearing transient runtime
  /// state from any prior account while restoring that owner's preserved native
  /// reminder configuration and scheduling alarms if enabled.
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  activateOwner(String ownerUserId);

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  getSchedulingState();

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  saveAndActivateSettings({
    required String ownerUserId,
    required HydrationReminderSettings settings,
    HydrationDailySnapshot? snapshot,
  });

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  disableAndCancel({String? ownerUserId});

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  syncHydrationSnapshot({
    required String ownerUserId,
    required HydrationDailySnapshot snapshot,
  });

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  clearActiveOwner();

  Future<String?> consumePendingDestination();

  void setDestinationHandler(void Function(String destination)? handler);
}
