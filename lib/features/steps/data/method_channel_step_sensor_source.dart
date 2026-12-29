import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/step_sensor_source.dart';
import '../domain/step_tracking_models.dart';

/// Platform-channel implementation of [StepSensorSource] backed by FitTrack's
/// native Android step-sensor bridge.
///
/// On non-Android platforms (Web, iOS, desktop) or when the native plugin is
/// absent ([MissingPluginException]), all methods degrade gracefully without
/// crashing so manual step tracking remains unaffected.
class MethodChannelStepSensorSource implements StepSensorSource {
  MethodChannelStepSensorSource({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    this._isAndroidOverride,
  }) : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName),
       _eventChannel = eventChannel ?? const EventChannel(eventChannelName);

  static const String methodChannelName = 'com.example.fittrack/step_sensor';
  static const String eventChannelName =
      'com.example.fittrack/step_sensor_events';

  static const String methodGetCapabilities = 'getCapabilities';
  static const String methodCheckPermission = 'checkPermission';
  static const String methodRequestPermission = 'requestPermission';
  static const String methodOpenAppSettings = 'openAppSettings';
  static const String methodStartListening = 'startListening';
  static const String methodStopListening = 'stopListening';

  static const String methodStartBackgroundTracking = 'startBackgroundTracking';
  static const String methodStopBackgroundTracking = 'stopBackgroundTracking';
  static const String methodGetBackgroundTrackingState =
      'getBackgroundTrackingState';
  static const String methodDrainBufferedReadings = 'drainBufferedReadings';
  static const String methodAcknowledgeBufferedReadings =
      'acknowledgeBufferedReadings';
  static const String methodClearBackgroundOwnerState =
      'clearBackgroundOwnerState';
  static const String methodUpdateBackgroundNotification =
      'updateBackgroundNotification';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final bool? _isAndroidOverride;

  Stream<StepSensorReading>? _readingsStream;

  bool get _isAndroid =>
      _isAndroidOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  Future<StepSensorCapabilities> getCapabilities() async {
    if (!_isAndroid) return const StepSensorCapabilities.unsupported();
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodGetCapabilities,
      );
      if (raw is Map<Object?, Object?>) {
        return StepSensorCapabilities.fromChannelMap(raw);
      }
      return const StepSensorCapabilities.unsupported();
    } on MissingPluginException {
      return const StepSensorCapabilities.unsupported();
    } on PlatformException {
      return const StepSensorCapabilities.unsupported();
    }
  }

  @override
  Future<StepPermissionState> checkPermission() async {
    if (!_isAndroid) return StepPermissionState.unknown;
    return _invokePermissionMethod(methodCheckPermission);
  }

  @override
  Future<StepPermissionState> requestPermission() async {
    if (!_isAndroid) return StepPermissionState.unknown;
    return _invokePermissionMethod(methodRequestPermission);
  }

  @override
  Future<bool> openAppSettings() async {
    if (!_isAndroid) return false;
    try {
      final result = await _methodChannel.invokeMethod<Object?>(
        methodOpenAppSettings,
      );
      return result == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<StepSensorStartResult> startListening() async {
    if (!_isAndroid) return const StepSensorStartResult.unsupported();
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodStartListening,
      );
      if (raw is Map<Object?, Object?>) {
        return StepSensorStartResult.fromChannelMap(raw);
      }
      return const StepSensorStartResult(
        started: false,
        status: StepTrackingStatus.error,
        activeSensor: StepSensorKind.none,
        permissionState: StepPermissionState.unknown,
      );
    } on MissingPluginException {
      return const StepSensorStartResult.unsupported();
    } on PlatformException {
      return const StepSensorStartResult(
        started: false,
        status: StepTrackingStatus.error,
        activeSensor: StepSensorKind.none,
        permissionState: StepPermissionState.unknown,
      );
    }
  }

  @override
  Future<void> stopListening() async {
    if (!_isAndroid) return;
    try {
      await _methodChannel.invokeMethod<Object?>(methodStopListening);
    } on MissingPluginException {
      // Gracefully ignore when native bridge is unavailable.
    } on PlatformException {
      // Stop is best-effort and idempotent.
    }
  }

  @override
  Stream<StepSensorReading> get readings {
    if (!_isAndroid) return const Stream<StepSensorReading>.empty();
    return _readingsStream ??= _createSafeReadingsStream();
  }

  @override
  Future<BackgroundTrackingStartResult> startBackgroundTracking({
    required String ownerUserId,
    required bool trackingEnabled,
    String? notificationTitle,
    String? notificationBody,
  }) async {
    final normalizedOwner = ownerUserId.trim();
    if (normalizedOwner.isEmpty) {
      return const BackgroundTrackingStartResult(
        started: false,
        status: BackgroundTrackingStartStatus.invalidOwner,
        sensorOwnership: StepSensorOwnership.stopped,
        activeSensor: StepSensorKind.none,
        permissionState: StepPermissionState.unknown,
        message: 'ownerUserId must be non-blank.',
      );
    }
    if (!trackingEnabled) {
      return const BackgroundTrackingStartResult(
        started: false,
        status: BackgroundTrackingStartStatus.trackingDisabled,
        sensorOwnership: StepSensorOwnership.stopped,
        activeSensor: StepSensorKind.none,
        permissionState: StepPermissionState.unknown,
      );
    }
    if (!_isAndroid) return const BackgroundTrackingStartResult.unsupported();

    final args = <String, Object?>{
      'ownerUserId': normalizedOwner,
      'trackingEnabled': true,
      if (notificationTitle != null && notificationTitle.trim().isNotEmpty)
        'title': notificationTitle.trim(),
      if (notificationBody != null && notificationBody.trim().isNotEmpty)
        'body': notificationBody.trim(),
    };
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodStartBackgroundTracking,
        args,
      );
      return BackgroundTrackingStartResult.fromChannelMap(raw);
    } on MissingPluginException {
      return const BackgroundTrackingStartResult.unsupported();
    } on PlatformException catch (error) {
      return BackgroundTrackingStartResult(
        started: false,
        status: BackgroundTrackingStartStatus.error,
        sensorOwnership: StepSensorOwnership.stopped,
        activeSensor: StepSensorKind.none,
        permissionState: StepPermissionState.unknown,
        message: error.message,
      );
    }
  }

  @override
  Future<BackgroundTrackingStopResult> stopBackgroundTracking({
    String? ownerUserId,
    bool forceStop = false,
  }) => _invokeStopMethod(
    methodStopBackgroundTracking,
    ownerUserId: ownerUserId,
    forceStop: forceStop,
  );

  @override
  Future<BackgroundTrackingStopResult> clearBackgroundOwnerState({
    String? ownerUserId,
    bool forceStop = false,
  }) => _invokeStopMethod(
    methodClearBackgroundOwnerState,
    ownerUserId: ownerUserId,
    forceStop: forceStop,
  );

  @override
  Future<BackgroundTrackingState> getBackgroundTrackingState() async {
    if (!_isAndroid) return const BackgroundTrackingState.inactive();
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodGetBackgroundTrackingState,
      );
      return BackgroundTrackingState.tryFromChannelMap(raw) ??
          const BackgroundTrackingState.inactive();
    } on MissingPluginException {
      return const BackgroundTrackingState.inactive();
    } on PlatformException {
      return const BackgroundTrackingState.inactive();
    }
  }

  @override
  Future<BufferedReadingsDrainResult> drainBufferedReadings({
    required String ownerUserId,
  }) async {
    final normalizedOwner = ownerUserId.trim();
    if (normalizedOwner.isEmpty) {
      return const BufferedReadingsDrainResult.empty(
        status: BufferedReadingsDrainStatus.invalidOwner,
      );
    }
    if (!_isAndroid) {
      return BufferedReadingsDrainResult.empty(ownerUserId: normalizedOwner);
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodDrainBufferedReadings,
        <String, Object?>{'ownerUserId': normalizedOwner},
      );
      return BufferedReadingsDrainResult.fromChannelMap(
        expectedOwnerUserId: normalizedOwner,
        payload: raw,
      );
    } on MissingPluginException {
      return BufferedReadingsDrainResult.empty(ownerUserId: normalizedOwner);
    } on PlatformException {
      return BufferedReadingsDrainResult.empty(
        status: BufferedReadingsDrainStatus.error,
        ownerUserId: normalizedOwner,
      );
    }
  }

  @override
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadings({
    required String ownerUserId,
    required int upToSequence,
  }) async {
    final normalizedOwner = ownerUserId.trim();
    if (normalizedOwner.isEmpty) {
      return const BufferedReadingsAckResult.error(
        status: BufferedReadingsAckStatus.invalidOwner,
      );
    }
    if (upToSequence <= 0) {
      return const BufferedReadingsAckResult.error(
        status: BufferedReadingsAckStatus.invalidSequence,
      );
    }
    if (!_isAndroid) {
      return const BufferedReadingsAckResult(
        acknowledged: false,
        status: BufferedReadingsAckStatus.ok,
        acknowledgedCount: 0,
        lastAcknowledgedSequence: 0,
      );
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodAcknowledgeBufferedReadings,
        <String, Object?>{
          'ownerUserId': normalizedOwner,
          'upToSequence': upToSequence,
        },
      );
      return BufferedReadingsAckResult.fromChannelMap(raw);
    } on MissingPluginException {
      return const BufferedReadingsAckResult.error();
    } on PlatformException {
      return const BufferedReadingsAckResult.error();
    }
  }

  @override
  Future<BackgroundNotificationUpdateResult> updateBackgroundNotification({
    required String ownerUserId,
    required String title,
    required String body,
  }) async {
    final normalizedOwner = ownerUserId.trim();
    final cleanTitle = title.trim();
    final cleanBody = body.trim();
    if (normalizedOwner.isEmpty) {
      return const BackgroundNotificationUpdateResult(
        updated: false,
        deduplicated: false,
        notificationsEnabled: false,
        status: BackgroundNotificationUpdateStatus.invalidOwner,
      );
    }
    if (cleanTitle.isEmpty || cleanBody.isEmpty) {
      return const BackgroundNotificationUpdateResult(
        updated: false,
        deduplicated: false,
        notificationsEnabled: false,
        status: BackgroundNotificationUpdateStatus.invalidArguments,
      );
    }
    if (!_isAndroid) {
      return const BackgroundNotificationUpdateResult.notActive();
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodUpdateBackgroundNotification,
        <String, Object?>{
          'ownerUserId': normalizedOwner,
          'title': cleanTitle,
          'body': cleanBody,
        },
      );
      return BackgroundNotificationUpdateResult.fromChannelMap(raw);
    } on MissingPluginException {
      return const BackgroundNotificationUpdateResult.notActive();
    } on PlatformException catch (error) {
      return BackgroundNotificationUpdateResult(
        updated: false,
        deduplicated: false,
        notificationsEnabled: false,
        status: BackgroundNotificationUpdateStatus.error,
        message: error.message,
      );
    }
  }

  Future<BackgroundTrackingStopResult> _invokeStopMethod(
    String method, {
    String? ownerUserId,
    bool forceStop = false,
  }) async {
    if (!_isAndroid) return const BackgroundTrackingStopResult.notActive();
    final normalizedOwner = ownerUserId?.trim();
    if (!forceStop && (normalizedOwner == null || normalizedOwner.isEmpty)) {
      return const BackgroundTrackingStopResult(
        stopped: false,
        status: BackgroundTrackingStopStatus.invalidOwner,
        sensorOwnership: StepSensorOwnership.stopped,
      );
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        method,
        <String, Object?>{
          if (normalizedOwner != null && normalizedOwner.isNotEmpty)
            'ownerUserId': normalizedOwner,
          'forceStop': forceStop,
        },
      );
      return BackgroundTrackingStopResult.fromChannelMap(raw);
    } on MissingPluginException {
      return const BackgroundTrackingStopResult.notActive();
    } on PlatformException catch (error) {
      return BackgroundTrackingStopResult(
        stopped: false,
        status: BackgroundTrackingStopStatus.error,
        sensorOwnership: StepSensorOwnership.stopped,
        message: error.message,
      );
    }
  }

  Stream<StepSensorReading> _createSafeReadingsStream() {
    late final StreamController<StepSensorReading> controller;
    StreamSubscription<dynamic>? subscription;

    controller = StreamController<StepSensorReading>.broadcast(
      onListen: () {
        if (subscription != null) return;
        try {
          subscription = _eventChannel.receiveBroadcastStream().listen(
            (event) {
              final reading = StepSensorReading.tryFromChannelMap(event);
              if (reading != null && !controller.isClosed) {
                controller.add(reading);
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              if (error is MissingPluginException ||
                  error is PlatformException) {
                return;
              }
              if (!controller.isClosed) {
                controller.addError(error, stackTrace);
              }
            },
          );
        } on MissingPluginException {
          subscription = null;
        } on PlatformException {
          subscription = null;
        }
      },
      onCancel: () async {
        final active = subscription;
        subscription = null;
        if (active != null) {
          try {
            await active.cancel();
          } on MissingPluginException {
            // Gracefully ignore when native stream handler is absent.
          } on PlatformException {
            // Gracefully ignore cancellation errors.
          }
        }
      },
    );

    return controller.stream;
  }

  Future<StepPermissionState> _invokePermissionMethod(String method) async {
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(method);
      if (raw is Map<Object?, Object?>) {
        return StepPermissionState.fromId(raw['status']);
      }
      if (raw is String) {
        return StepPermissionState.fromId(raw);
      }
      return StepPermissionState.unknown;
    } on MissingPluginException {
      return StepPermissionState.unknown;
    } on PlatformException {
      return StepPermissionState.unknown;
    }
  }
}
