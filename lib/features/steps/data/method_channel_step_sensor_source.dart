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
    bool? isAndroidOverride,
  }) : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName),
       _eventChannel = eventChannel ?? const EventChannel(eventChannelName),
       _isAndroidOverride = isAndroidOverride;

  static const String methodChannelName = 'com.example.fittrack/step_sensor';
  static const String eventChannelName =
      'com.example.fittrack/step_sensor_events';

  static const String methodGetCapabilities = 'getCapabilities';
  static const String methodCheckPermission = 'checkPermission';
  static const String methodRequestPermission = 'requestPermission';
  static const String methodOpenAppSettings = 'openAppSettings';
  static const String methodStartListening = 'startListening';
  static const String methodStopListening = 'stopListening';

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
