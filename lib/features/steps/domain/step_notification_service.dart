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

/// Immutable, privacy-safe structured display snapshot shared between FitTrack's
/// compact and expanded Android step-tracking notifications.
///
/// Contains no account identifiers, emails, or personal IDs.
@immutable
final class StepNotificationDisplaySnapshot {
  const StepNotificationDisplaySnapshot({
    required this.stepCount,
    required this.distanceText,
    required this.caloriesText,
    required this.measurementUnit,
    required this.dailyGoal,
    required this.progressPercent,
    required this.remainingSteps,
    required this.goalReached,
    required this.noGoalState,
  });

  factory StepNotificationDisplaySnapshot.create({
    required int? stepCount,
    required String? distanceText,
    required String? caloriesText,
    String measurementUnit = 'metric',
    int? dailyGoal,
  }) {
    final validSteps = stepCount != null && stepCount >= 0 ? stepCount : null;
    final validGoal =
        dailyGoal != null && dailyGoal >= 1 && dailyGoal <= 100000
        ? dailyGoal
        : null;
    final normalizedUnit =
        measurementUnit.trim().toLowerCase() == 'imperial'
        ? 'imperial'
        : 'metric';
    final cleanDistance = distanceText?.trim();
    final effectiveDistance = cleanDistance != null && cleanDistance.isNotEmpty
        ? cleanDistance
        : null;
    final cleanCalories = caloriesText?.trim();
    final effectiveCalories = cleanCalories != null && cleanCalories.isNotEmpty
        ? cleanCalories
        : null;

    final int? progressPercent;
    final int? remainingSteps;
    final bool goalReached;
    if (validGoal != null && validSteps != null) {
      progressPercent = ((validSteps * 100) ~/ validGoal).clamp(0, 100);
      remainingSteps = (validGoal - validSteps) > 0
          ? (validGoal - validSteps)
          : 0;
      goalReached = validSteps >= validGoal;
    } else {
      progressPercent = null;
      remainingSteps = null;
      goalReached = false;
    }

    return StepNotificationDisplaySnapshot(
      stepCount: validSteps,
      distanceText: effectiveDistance,
      caloriesText: effectiveCalories,
      measurementUnit: normalizedUnit,
      dailyGoal: validGoal,
      progressPercent: progressPercent,
      remainingSteps: remainingSteps,
      goalReached: goalReached,
      noGoalState: validGoal == null,
    );
  }

  final int? stepCount;
  final String? distanceText;
  final String? caloriesText;
  final String measurementUnit;
  final int? dailyGoal;
  final int? progressPercent;
  final int? remainingSteps;
  final bool goalReached;
  final bool noGoalState;

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'stepCount': stepCount,
    'distanceText': distanceText,
    'caloriesText': caloriesText,
    'measurementUnit': measurementUnit,
    'dailyGoal': dailyGoal,
    'progressPercent': progressPercent,
    'remainingSteps': remainingSteps,
    'goalReached': goalReached,
    'noGoalState': noGoalState,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepNotificationDisplaySnapshot &&
          other.stepCount == stepCount &&
          other.distanceText == distanceText &&
          other.caloriesText == caloriesText &&
          other.measurementUnit == measurementUnit &&
          other.dailyGoal == dailyGoal &&
          other.progressPercent == progressPercent &&
          other.remainingSteps == remainingSteps &&
          other.goalReached == goalReached &&
          other.noGoalState == noGoalState;

  @override
  int get hashCode => Object.hash(
    stepCount,
    distanceText,
    caloriesText,
    measurementUnit,
    dailyGoal,
    progressPercent,
    remainingSteps,
    goalReached,
    noGoalState,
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
    this.displaySnapshot,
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

  /// Optional structured snapshot driving both compact and expanded Android
  /// notification states from a single source of truth.
  final StepNotificationDisplaySnapshot? displaySnapshot;

  /// Serializes the fields accepted by the native `showOrUpdate` contract.
  /// Omits `displaySnapshot` when absent so legacy `{title, body}` callers and
  /// tests remain backward-compatible.
  Map<String, Object?> toChannelMap() => <String, Object?>{
    'title': title,
    'body': body,
    if (displaySnapshot != null)
      'displaySnapshot': displaySnapshot!.toChannelMap(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepNotificationPayload &&
          other.title == title &&
          other.body == body &&
          other.stepCount == stepCount &&
          other.displaySnapshot == displaySnapshot;

  @override
  int get hashCode => Object.hash(title, body, stepCount, displaySnapshot);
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
