import 'motivational_notification_settings.dart';

/// Sanitized native bridge and persistence failure categories for Personalized
/// Motivational Notification operations.
enum MotivationalNotificationFailureKind {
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

sealed class MotivationalNotificationResult<T> {
  const MotivationalNotificationResult();
}

final class MotivationalNotificationSuccess<T>
    extends MotivationalNotificationResult<T> {
  const MotivationalNotificationSuccess(this.value);

  final T value;
}

final class MotivationalNotificationFailure<T>
    extends MotivationalNotificationResult<T> {
  const MotivationalNotificationFailure(
    this.kind, {
    this.state,
    this.validationErrors = const <MotivationalSettingsValidationError>[],
    this.storeStatus,
    this.errorCode,
    this.message,
  });

  final MotivationalNotificationFailureKind kind;
  final MotivationalNotificationState? state;
  final List<MotivationalSettingsValidationError> validationErrors;
  final String? storeStatus;
  final String? errorCode;
  final String? message;
}

/// Platform-independent repository contract for native Personalized
/// Motivational Notification scheduling, OS notification permissions, owner
/// isolation, and notification tap routing.
abstract interface class MotivationalNotificationRepository {
  bool get isSupported;

  /// Activates [ownerUserId] natively, isolating transient runtime state from
  /// any prior user while preserving dormant per-owner preferences and
  /// rescheduling active motivational notifications for that owner.
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  activateOwner(String ownerUserId);

  /// Clears active owner state and cancels pending motivational alarms and
  /// active notifications while preserving dormant per-owner preferences on
  /// disk.
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  signOut();

  /// Reads the active owner's persisted settings, runtime state, and permission
  /// snapshot without prompting for OS permissions.
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  getState({String? ownerUserId});

  /// Persists reminder enabled state, same-day time window, frequency, and
  /// spacing and reconciles the native schedule.
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  saveSettings({
    required String ownerUserId,
    required MotivationalNotificationSettings settings,
  });

  /// Triggers an OS permission prompt strictly for an explicit user action.
  Future<
    MotivationalNotificationResult<MotivationalNotificationPermissionSnapshot>
  >
  requestPermission();

  /// Opens the Android notification settings page for FitTrack.
  Future<MotivationalNotificationResult<bool>> openNotificationSettings();

  /// Consumes any buffered cold-start notification tap destination.
  Future<MotivationalNotificationDestination?> consumePendingDestination();

  /// Registers or clears the warm-start notification destination listener.
  void setDestinationHandler(
    void Function(MotivationalNotificationDestination destination)? handler,
  );
}
