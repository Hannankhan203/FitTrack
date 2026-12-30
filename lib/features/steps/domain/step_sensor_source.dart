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

/// Optional extension for [StepSensorSource] implementations that verify
/// the last applied reading identity when advancing the durable native spool
/// acknowledgement watermark.
abstract interface class VerifiedSpoolAckStepSensorSource
    implements StepSensorSource {
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadingsVerified({
    required String ownerUserId,
    required int upToSequence,
    String? expectedLastReadingId,
  });
}

/// Optional extension for [StepSensorSource] implementations that support
/// seeding the native detached-mode notification display projection.
abstract interface class DisplayProjectionStepSensorSource
    implements StepSensorSource {
  Future<DisplayProjectionSeedResult> seedDisplayProjection(
    DisplayProjectionSeedPayload payload,
  );
}

/// Optional extension for [StepSensorSource] implementations that forward a
/// structured privacy-safe display snapshot when updating the active
/// background notification.
abstract interface class StructuredBackgroundNotificationStepSensorSource
    implements StepSensorSource {
  Future<BackgroundNotificationUpdateResult>
  updateBackgroundNotificationWithSnapshot({
    required String ownerUserId,
    required String title,
    required String body,
    Map<String, Object?>? displaySnapshot,
  });
}

/// Optional extension for [StepSensorSource] implementations that forward a
/// structured privacy-safe display snapshot when starting background tracking.
abstract interface class StructuredBackgroundStartStepSensorSource
    implements StepSensorSource {
  Future<BackgroundTrackingStartResult> startBackgroundTrackingWithSnapshot({
    required String ownerUserId,
    required bool trackingEnabled,
    String? notificationTitle,
    String? notificationBody,
    Map<String, Object?>? displaySnapshot,
  });
}

