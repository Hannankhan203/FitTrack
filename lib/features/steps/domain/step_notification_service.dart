import 'package:flutter/foundation.dart';

/// Platform-independent state of OS notification permission for FitTrack's
/// ongoing step-count notification.
///
/// Limitations on Android:
/// - [notRequired] reflects Android API levels below 33 where runtime
///   `POST_NOTIFICATIONS` is not required **and** app-level notification
///   delivery (`NotificationManager.areNotificationsEnabled()`) is enabled.
/// - [denied] means permission is not granted or app-level OS notifications are
///   disabled.
/// - [permanentlyDenied] is reported only when the native bridge has sufficient
///   evidence of a prior denial with rationale suppressed.
/// - [unavailable] means the platform bridge or notification facility cannot be
///   used (for example on non-Android platforms, missing plugin, platform
///   errors, or malformed native responses).
/// - Channel-specific suppression configured in Android system settings after
///   the notification channel is created may not be detectable through the
///   current native app-level `areNotificationsEnabled()` response.
enum StepNotificationPermissionState {
  granted('granted'),
  notRequired('not_required'),
  denied('denied'),
  permanentlyDenied('permanently_denied'),
  unavailable('unavailable');

  const StepNotificationPermissionState(this.id);

  final String id;

  /// Whether this permission state allows FitTrack to attempt displaying the
  /// persistent step-count notification.
  ///
  /// Does not guarantee visibility if the user muted the specific Android
  /// notification channel in system settings.
  bool get canDisplay =>
      this == StepNotificationPermissionState.granted ||
      this == StepNotificationPermissionState.notRequired;

  /// Decodes a native status string, returning [unavailable] for null,
  /// non-string, or unrecognized values so unknown responses never grant
  /// notification permission.
  static StepNotificationPermissionState fromId(Object? value) {
    if (value is! String) return StepNotificationPermissionState.unavailable;
    for (final state in values) {
      if (state.id == value &&
          state != StepNotificationPermissionState.unavailable) {
        return state;
      }
    }
    return StepNotificationPermissionState.unavailable;
  }
}

/// Typed result of checking or requesting notification permission.
///
/// Channel-specific muting in Android system settings may not be reflected in
/// [notificationsEnabled], which reports the app-level OS notification setting.
@immutable
final class StepNotificationPermissionResult {
  const StepNotificationPermissionResult({
    required this.state,
    required this.notificationsEnabled,
    required this.runtimePermissionGranted,
    required this.canShowNotification,
    this.errorCode,
  });

  const StepNotificationPermissionResult.unavailable({this.errorCode})
    : state = StepNotificationPermissionState.unavailable,
      notificationsEnabled = false,
      runtimePermissionGranted = false,
      canShowNotification = false;

  final StepNotificationPermissionState state;

  /// App-level OS notification setting reported by Android
  /// (`NotificationManager.areNotificationsEnabled()`).
  final bool notificationsEnabled;

  /// Whether runtime `POST_NOTIFICATIONS` is granted (always `true` when not
  /// required on Android API levels below 33; `false` when unavailable or on
  /// malformed responses).
  final bool runtimePermissionGranted;

  /// Derived eligibility indicating whether FitTrack can currently attempt to
  /// post the notification.
  final bool canShowNotification;

  /// Optional platform error code when a bridge call failed.
  final String? errorCode;

  /// Parses the native `checkPermission` / `requestPermission` response map.
  ///
  /// Fails closed to [unavailable] when required keys are missing or have
  /// unexpected types, and downgrades contradictory `granted` / `not_required`
  /// responses when any eligibility flag is `false`.
  factory StepNotificationPermissionResult.fromChannelMap(
    Map<Object?, Object?> map,
  ) {
    final parsedState = StepNotificationPermissionState.fromId(map['status']);
    final notificationsEnabled = map['notificationsEnabled'];
    final runtimePermissionGranted = map['runtimePermissionGranted'];
    final canShowFlag = map['canShowNotification'];

    if (parsedState == StepNotificationPermissionState.unavailable ||
        notificationsEnabled is! bool ||
        runtimePermissionGranted is! bool ||
        canShowFlag is! bool) {
      return const StepNotificationPermissionResult.unavailable();
    }

    final effectiveCanShow =
        parsedState.canDisplay &&
        notificationsEnabled &&
        runtimePermissionGranted &&
        canShowFlag;

    final effectiveState = parsedState.canDisplay && !effectiveCanShow
        ? StepNotificationPermissionState.denied
        : parsedState;

    return StepNotificationPermissionResult(
      state: effectiveState,
      notificationsEnabled: notificationsEnabled,
      runtimePermissionGranted: runtimePermissionGranted,
      canShowNotification: effectiveCanShow,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepNotificationPermissionResult &&
          other.state == state &&
          other.notificationsEnabled == notificationsEnabled &&
          other.runtimePermissionGranted == runtimePermissionGranted &&
          other.canShowNotification == canShowNotification &&
          other.errorCode == errorCode;

  @override
  int get hashCode => Object.hash(
    state,
    notificationsEnabled,
    runtimePermissionGranted,
    canShowNotification,
    errorCode,
  );
}

/// Validated content payload for FitTrack's ongoing step-count notification.
///
/// [stepCount] remains `null` when the daily count is unavailable so callers
/// never fabricate a zero step count.
@immutable
final class StepNotificationPayload {
  StepNotificationPayload({
    required String title,
    required String body,
    this.stepCount,
  }) : title = title.trim(),
       body = body.trim() {
    if (this.title.isEmpty) {
      throw ArgumentError.value(title, 'title', 'Must not be blank.');
    }
    if (this.body.isEmpty) {
      throw ArgumentError.value(body, 'body', 'Must not be blank.');
    }
    final count = stepCount;
    if (count != null && count < 0) {
      throw ArgumentError.value(count, 'stepCount', 'Must not be negative.');
    }
  }

  static const String defaultTitle = 'FitTrack step tracking active';
  static const String fallbackBody = 'Listening for steps today';

  final String title;
  final String body;

  /// Optional daily step count associated with this notification, or `null`
  /// when unavailable. Never serialized as a fabricated zero.
  final int? stepCount;

  /// Serializes only the fields accepted by the native `showOrUpdate` contract.
  Map<String, String> toChannelMap() => <String, String>{
    'title': title,
    'body': body,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepNotificationPayload &&
          other.title == title &&
          other.body == body &&
          other.stepCount == stepCount;

  @override
  int get hashCode => Object.hash(title, body, stepCount);
}

/// Typed result of attempting to display or update the persistent step
/// notification.
@immutable
final class StepNotificationUpdateResult {
  const StepNotificationUpdateResult({
    required this.shown,
    required this.deduplicated,
    required this.notificationsEnabled,
    required this.permissionState,
    this.errorCode,
  });

  const StepNotificationUpdateResult.unavailable({this.errorCode})
    : shown = false,
      deduplicated = false,
      notificationsEnabled = false,
      permissionState = StepNotificationPermissionState.unavailable;

  final bool shown;
  final bool deduplicated;
  final bool notificationsEnabled;
  final StepNotificationPermissionState permissionState;

  /// Optional platform error code when a bridge call failed.
  final String? errorCode;

  /// Parses the native `showOrUpdate` response map.
  ///
  /// Fails closed to [unavailable] when required fields are missing or have
  /// unexpected types.
  factory StepNotificationUpdateResult.fromChannelMap(
    Map<Object?, Object?> map,
  ) {
    final shown = map['shown'];
    final deduplicated = map['deduplicated'];
    final notificationsEnabled = map['notificationsEnabled'];
    final permissionState = StepNotificationPermissionState.fromId(
      map['permissionStatus'],
    );

    if (shown is! bool ||
        deduplicated is! bool ||
        notificationsEnabled is! bool ||
        permissionState == StepNotificationPermissionState.unavailable) {
      return const StepNotificationUpdateResult.unavailable();
    }

    return StepNotificationUpdateResult(
      shown: shown,
      deduplicated: deduplicated,
      notificationsEnabled: notificationsEnabled,
      permissionState: permissionState,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepNotificationUpdateResult &&
          other.shown == shown &&
          other.deduplicated == deduplicated &&
          other.notificationsEnabled == notificationsEnabled &&
          other.permissionState == permissionState &&
          other.errorCode == errorCode;

  @override
  int get hashCode => Object.hash(
    shown,
    deduplicated,
    notificationsEnabled,
    permissionState,
    errorCode,
  );
}

/// Platform-independent contract for managing FitTrack's persistent daily
/// step-count notification.
///
/// Implementations must degrade gracefully when notifications are unsupported
/// or permission is denied so automatic step tracking is never blocked.
/// Android channel-specific suppression may not be detectable through app-level
/// permission checks.
abstract interface class StepNotificationService {
  Future<StepNotificationPermissionResult> checkPermission();

  Future<StepNotificationPermissionResult> requestPermission();

  Future<StepNotificationUpdateResult> showOrUpdate(
    StepNotificationPayload payload,
  );

  Future<bool> cancel();
}
