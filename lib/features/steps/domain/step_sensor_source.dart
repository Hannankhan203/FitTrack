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
}
