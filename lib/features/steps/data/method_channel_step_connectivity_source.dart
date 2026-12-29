import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/step_connectivity_source.dart';

/// MethodChannel / EventChannel implementation of [StepConnectivitySource]
/// backed by Android's `ConnectivityManager.NetworkCallback`.
///
/// Degrades gracefully to a silent empty stream and `false` availability on
/// non-Android platforms, missing plugins, platform errors, or malformed native
/// events without crashing or interfering with offline step tracking.
class MethodChannelStepConnectivitySource implements StepConnectivitySource {
  MethodChannelStepConnectivitySource({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    bool? isAndroidOverride,
  }) : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName),
       _eventChannel = eventChannel ?? const EventChannel(eventChannelName),
       _isAndroidOverride = isAndroidOverride;

  static const String methodChannelName =
      'com.example.fittrack/step_connectivity';
  static const String eventChannelName =
      'com.example.fittrack/step_connectivity_events';

  static const String methodIsNetworkAvailable = 'isNetworkAvailable';
  static const String eventRestored = 'restored';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final bool? _isAndroidOverride;

  Stream<StepConnectivityRestoredEvent>? _restoredStream;

  bool get _isAndroid =>
      _isAndroidOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  Stream<StepConnectivityRestoredEvent> get onConnectivityRestored {
    if (!_isAndroid) {
      return const Stream<StepConnectivityRestoredEvent>.empty();
    }
    return _restoredStream ??= _createSafeRestoredStream();
  }

  @override
  Future<bool> isUsableNetworkAvailable() async {
    if (!_isAndroid) return false;
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodIsNetworkAvailable,
      );
      return raw == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Stream<StepConnectivityRestoredEvent> _createSafeRestoredStream() {
    StreamSubscription<dynamic>? platformSubscription;
    late final StreamController<StepConnectivityRestoredEvent> controller;

    controller = StreamController<StepConnectivityRestoredEvent>.broadcast(
      onListen: () {
        if (platformSubscription != null) return;
        try {
          platformSubscription = _eventChannel.receiveBroadcastStream().listen(
            (dynamic rawEvent) {
              final parsed = _parseRestoredEvent(rawEvent);
              if (parsed != null && !controller.isClosed) {
                controller.add(parsed);
              }
            },
            onError: (Object error, StackTrace _) {
              // MissingPluginException / PlatformException degrade cleanly so
              // offline tracking and scheduled retries continue unaffected.
              if (error is MissingPluginException ||
                  error is PlatformException) {
                return;
              }
            },
            cancelOnError: false,
          );
        } on MissingPluginException {
          platformSubscription = null;
        } on PlatformException {
          platformSubscription = null;
        }
      },
      onCancel: () {
        final active = platformSubscription;
        platformSubscription = null;
        if (active != null) {
          unawaited(
            active.cancel().catchError((Object _) {
              // Ignore MissingPluginException / PlatformException on teardown.
            }),
          );
        }
      },
    );

    return controller.stream;
  }

  StepConnectivityRestoredEvent? _parseRestoredEvent(dynamic rawEvent) {
    if (rawEvent is! Map<Object?, Object?>) return null;
    final event = rawEvent['event'];
    if (event != eventRestored) return null;
    final rawTimestamp = rawEvent['timestampMs'];
    if (rawTimestamp is int && rawTimestamp >= 0) {
      return StepConnectivityRestoredEvent(
        occurredAt: DateTime.fromMillisecondsSinceEpoch(
          rawTimestamp,
          isUtc: true,
        ),
      );
    }
    return StepConnectivityRestoredEvent();
  }
}
