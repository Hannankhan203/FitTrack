import 'step_tracking_models.dart';

/// Platform-agnostic hardware step sensor contract.
///
/// Implemented on Android via platform channels and mockable in unit/widget
/// tests without device hardware.
abstract interface class StepSensorSource {
  Future<StepSensorCapabilities> getCapabilities();

  Future<StepPermissionState> checkPermission();

  Future<StepPermissionState> requestPermission();

  Future<bool> openAppSettings();

  Future<StepSensorStartResult> startListening();

  Future<void> stopListening();

  Stream<StepSensorReading> get readings;

  Future<BackgroundTrackingStartResult> startBackgroundTracking({
    required String ownerUserId,
    required bool trackingEnabled,
    String? notificationTitle,
    String? notificationBody,
  });

  Future<BackgroundTrackingStopResult> stopBackgroundTracking({
    String? ownerUserId,
    bool forceStop = false,
  });

  Future<BackgroundTrackingState> getBackgroundTrackingState();

  Future<BufferedReadingsDrainResult> drainBufferedReadings({
    required String ownerUserId,
  });

  Future<BufferedReadingsAckResult> acknowledgeBufferedReadings({
    required String ownerUserId,
    required int upToSequence,
  });

  Future<BackgroundTrackingStopResult> clearBackgroundOwnerState({
    String? ownerUserId,
    bool forceStop = false,
  });

  Future<BackgroundNotificationUpdateResult> updateBackgroundNotification({
    required String ownerUserId,
    required String title,
    required String body,
  });

  Future<BootRestoreSyncResult> syncBootRestoreState({
    required String ownerUserId,
    required bool trackingEnabled,
    required bool hasPendingPriorDayBlock,
    String? lastKnownStepDate,
  });

  Future<BootRestoreSyncResult> clearBootRestoreState({
    required String ownerUserId,
  });
}
