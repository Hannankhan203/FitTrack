import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/step_notification_service.dart';

/// MethodChannel implementation of [StepNotificationService] backed by
/// FitTrack's native Android step-notification bridge.
///
/// Uses the dedicated [methodChannelName] channel without modifying or reusing
/// Point 3's step-sensor channels. Degrades gracefully to safe `unavailable` /
/// `false` results on non-Android platforms, missing plugins, platform errors,
/// and malformed native responses without crashing or interfering with
/// automatic step tracking.
///
/// Android channel-specific muting configured by the user in system settings
/// may not be detectable from the native app-level `notificationsEnabled` flag.
class MethodChannelStepNotificationService implements StepNotificationService {
  MethodChannelStepNotificationService({
    MethodChannel? methodChannel,
    this._isAndroidOverride,
  }) : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName);

  static const String methodChannelName =
      'com.example.fittrack/step_notification';

  static const String methodCheckPermission = 'checkPermission';
  static const String methodRequestPermission = 'requestPermission';
  static const String methodShowOrUpdate = 'showOrUpdate';
  static const String methodCancel = 'cancel';
  static const String methodConsumePendingDestination =
      'consumePendingDestination';
  static const String methodOnOpenDestination = 'onOpenDestination';
  static const String destinationDailySteps = 'daily_steps';

  final MethodChannel _methodChannel;
  final bool? _isAndroidOverride;
  void Function(String destination)? _destinationHandler;

  bool get _isAndroid =>
      _isAndroidOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  /// Registers a listener for warm-start `"Open Daily Steps"` notification
  /// actions delivered by `MainActivity.onNewIntent(...)`.
  void setDestinationHandler(void Function(String destination)? handler) {
    _destinationHandler = handler;
    if (!_isAndroid) return;
    if (handler == null) {
      _methodChannel.setMethodCallHandler(null);
      return;
    }
    _methodChannel.setMethodCallHandler((call) async {
      if (call.method == methodOnOpenDestination && call.arguments is String) {
        final destination = (call.arguments as String).trim();
        if (destination.isNotEmpty) {
          _destinationHandler?.call(destination);
        }
      }
    });
  }

  /// Consumes any one-shot cold-start notification destination recorded by
  /// `MainActivity`, returning `null` on non-Android platforms or when absent.
  Future<String?> consumePendingDestination() async {
    if (!_isAndroid) return null;
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodConsumePendingDestination,
      );
      if (raw is String) {
        final clean = raw.trim();
        return clean.isEmpty ? null : clean;
      }
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<StepNotificationPermissionResult> checkPermission() async {
    if (!_isAndroid) {
      return const StepNotificationPermissionResult.unavailable();
    }
    return _invokePermissionMethod(methodCheckPermission);
  }

  @override
  Future<StepNotificationPermissionResult> requestPermission() async {
    if (!_isAndroid) {
      return const StepNotificationPermissionResult.unavailable();
    }
    return _invokePermissionMethod(methodRequestPermission);
  }

  @override
  Future<StepNotificationUpdateResult> showOrUpdate(
    StepNotificationPayload payload,
  ) async {
    if (!_isAndroid) {
      return const StepNotificationUpdateResult.unavailable();
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodShowOrUpdate,
        payload.toChannelMap(),
      );
      if (raw is Map<Object?, Object?>) {
        return StepNotificationUpdateResult.fromChannelMap(raw);
      }
      return const StepNotificationUpdateResult.unavailable();
    } on MissingPluginException {
      return const StepNotificationUpdateResult.unavailable();
    } on PlatformException catch (error) {
      return StepNotificationUpdateResult.unavailable(errorCode: error.code);
    }
  }

  @override
  Future<bool> cancel() async {
    if (!_isAndroid) return false;
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(methodCancel);
      return raw == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<StepNotificationPermissionResult> _invokePermissionMethod(
    String method,
  ) async {
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(method);
      if (raw is Map<Object?, Object?>) {
        return StepNotificationPermissionResult.fromChannelMap(raw);
      }
      return const StepNotificationPermissionResult.unavailable();
    } on MissingPluginException {
      return const StepNotificationPermissionResult.unavailable();
    } on PlatformException catch (error) {
      return StepNotificationPermissionResult.unavailable(
        errorCode: error.code,
      );
    }
  }
}
