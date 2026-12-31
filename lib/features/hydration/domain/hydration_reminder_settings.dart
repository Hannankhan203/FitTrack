import 'package:flutter/foundation.dart';

import 'hydration_values.dart';

/// Canonical UUID normalization aligned with FitTrack's native Android
/// `HydrationIdentifiers.normalizeOwnerUuid`.
final RegExp _hydrationReminderUuidRegex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

final RegExp _hydrationReminderIsoDateRegex = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})$',
);

/// Normalizes and validates an owner UUID for reminder account isolation,
/// returning lowercase canonical UUID or `null` when invalid or blank.
String? normalizeHydrationReminderOwner(String? ownerUserId) {
  if (ownerUserId == null) return null;
  final candidate = ownerUserId.trim().toLowerCase();
  if (candidate.isEmpty) return null;
  return _hydrationReminderUuidRegex.hasMatch(candidate) ? candidate : null;
}

/// Normalizes and validates an ISO-8601 calendar date key (`yyyy-MM-dd`),
/// rejecting out-of-range calendar dates such as `2026-02-30`.
String? normalizeHydrationReminderIsoDate(String? rawDate) {
  if (rawDate == null) return null;
  final candidate = rawDate.trim();
  final match = _hydrationReminderIsoDateRegex.firstMatch(candidate);
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  if (year < 1 || month < 1 || month > 12) return null;
  final maxDay = _daysInMonth(year, month);
  if (day < 1 || day > maxDay) return null;
  return candidate;
}

int _daysInMonth(int year, int month) => switch (month) {
  1 || 3 || 5 || 7 || 8 || 10 || 12 => 31,
  4 || 6 || 9 || 11 => 30,
  2 => ((year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)) ? 29 : 28,
  _ => 0,
};

/// Discrete customizable interval presets matching FitTrack's native Android
/// `HydrationReminderIntervalPreset`.
enum HydrationReminderIntervalPreset {
  every30Minutes(30, 'Every 30 minutes'),
  every60Minutes(60, 'Every 1 hour'),
  every120Minutes(120, 'Every 2 hours'),
  every180Minutes(180, 'Every 3 hours'),

  /// TEMPORARY DIAGNOSTIC MODE:
  /// Five-minute interval strictly for verifying real-device hydration alarm
  /// scheduling and notification delivery without waiting 30 minutes.
  /// Android uses inexact alarms (`setAndAllowWhileIdle` / `set`); 5-minute
  /// delivery may be deferred during Doze or battery restrictions and is not
  /// guaranteed.
  ///
  /// Remove this entry to disable the temporary diagnostic mode without
  /// impacting normal user settings or historical hydration logs.
  every5MinutesDiagnostic(
    5,
    '5 minutes (Diagnostic Only)',
    isDiagnosticOnly: true,
  );

  const HydrationReminderIntervalPreset(
    this.minutes,
    this.label, {
    this.isDiagnosticOnly = false,
  });

  final int minutes;
  final String label;
  final bool isDiagnosticOnly;

  static List<HydrationReminderIntervalPreset> get productionValues =>
      values.where((preset) => !preset.isDiagnosticOnly).toList(growable: false);

  static Set<int> get productionMinutes =>
      productionValues.map((preset) => preset.minutes).toSet();

  static Set<int> get supportedMinutes =>
      values.map((preset) => preset.minutes).toSet();

  static bool isSupported(int minutes) =>
      values.any((preset) => preset.minutes == minutes);

  static HydrationReminderIntervalPreset? fromMinutes(int? minutes) {
    if (minutes == null) return null;
    for (final preset in values) {
      if (preset.minutes == minutes) return preset;
    }
    return null;
  }
}

/// Validation failure reasons matching Kotlin `HydrationSettingsValidationError`.
enum HydrationReminderValidationError {
  invalidStartMinute('invalid_start_minute'),
  invalidEndMinute('invalid_end_minute'),
  equalStartAndEnd('equal_start_and_end'),
  unsupportedInterval('unsupported_interval'),
  invalidScheduleRevision('invalid_schedule_revision'),
  invalidOwner('invalid_owner'),
  invalidSnapshot('invalid_snapshot');

  const HydrationReminderValidationError(this.id);

  final String id;

  static HydrationReminderValidationError? fromId(Object? value) {
    if (value is! String) return null;
    for (final error in values) {
      if (error.id == value) return error;
    }
    return null;
  }
}

final class HydrationReminderValidationException implements Exception {
  const HydrationReminderValidationException(this.error, this.message);

  final HydrationReminderValidationError error;
  final String message;

  @override
  String toString() =>
      'HydrationReminderValidationException(${error.id}): $message';
}

/// Validated per-owner Smart Hydration Reminder configuration matching Android
/// `HydrationReminderSettings`.
///
/// Intentionally carries no default daily water goal. Daily targets stay
/// explicitly user-configured through FitTrack's hydration goal repository.
@immutable
final class HydrationReminderSettings {
  HydrationReminderSettings({
    this.enabled = defaultEnabled,
    this.startMinuteOfDay = defaultStartMinuteOfDay,
    this.endMinuteOfDay = defaultEndMinuteOfDay,
    this.intervalMinutes = defaultIntervalMinutes,
    this.pauseWhenDailyGoalReached = defaultPauseWhenDailyGoalReached,
    this.scheduleRevision = initialScheduleRevision,
  }) {
    final validationError = validateFields(
      startMinuteOfDay: startMinuteOfDay,
      endMinuteOfDay: endMinuteOfDay,
      intervalMinutes: intervalMinutes,
      scheduleRevision: scheduleRevision,
    );
    if (validationError != null) {
      throw HydrationReminderValidationException(
        validationError,
        messageForValidationError(validationError),
      );
    }
  }

  const HydrationReminderSettings._validated({
    required this.enabled,
    required this.startMinuteOfDay,
    required this.endMinuteOfDay,
    required this.intervalMinutes,
    required this.pauseWhenDailyGoalReached,
    required this.scheduleRevision,
  });

  const HydrationReminderSettings.defaults({
    bool enabled = defaultEnabled,
    int scheduleRevision = initialScheduleRevision,
  }) : this._validated(
         enabled: enabled,
         startMinuteOfDay: defaultStartMinuteOfDay,
         endMinuteOfDay: defaultEndMinuteOfDay,
         intervalMinutes: defaultIntervalMinutes,
         pauseWhenDailyGoalReached: defaultPauseWhenDailyGoalReached,
         scheduleRevision: scheduleRevision >= initialScheduleRevision
             ? scheduleRevision
             : initialScheduleRevision,
       );

  static const int minMinuteOfDay = 0;
  static const int maxMinuteOfDay = 1439;
  static const int minutesPerDay = 1440;

  static const bool defaultEnabled = false;
  static const int defaultStartMinuteOfDay = 8 * 60; // 08:00
  static const int defaultEndMinuteOfDay = 21 * 60; // 21:00
  static const int defaultIntervalMinutes = 60;
  static const bool defaultPauseWhenDailyGoalReached = true;
  static const int initialScheduleRevision = 1;

  final bool enabled;
  final int startMinuteOfDay;
  final int endMinuteOfDay;
  final int intervalMinutes;
  final bool pauseWhenDailyGoalReached;
  final int scheduleRevision;

  bool get crossesMidnight => startMinuteOfDay > endMinuteOfDay;

  int get windowDurationMinutes => !crossesMidnight
      ? endMinuteOfDay - startMinuteOfDay
      : (minutesPerDay - startMinuteOfDay) + endMinuteOfDay;

  HydrationReminderIntervalPreset get intervalPreset =>
      HydrationReminderIntervalPreset.fromMinutes(intervalMinutes)!;

  int get startHour => startMinuteOfDay ~/ 60;

  int get startMinute => startMinuteOfDay % 60;

  int get endHour => endMinuteOfDay ~/ 60;

  int get endMinute => endMinuteOfDay % 60;

  static int minuteOfDay(int hour, int minute) {
    if (hour < 0 || hour > 23) {
      throw const HydrationReminderValidationException(
        HydrationReminderValidationError.invalidStartMinute,
        'Hour must be between 0 and 23.',
      );
    }
    if (minute < 0 || minute > 59) {
      throw const HydrationReminderValidationException(
        HydrationReminderValidationError.invalidStartMinute,
        'Minute must be between 0 and 59.',
      );
    }
    return hour * 60 + minute;
  }

  static HydrationReminderValidationError? validateFields({
    required int startMinuteOfDay,
    required int endMinuteOfDay,
    required int intervalMinutes,
    int scheduleRevision = initialScheduleRevision,
  }) {
    if (startMinuteOfDay < minMinuteOfDay ||
        startMinuteOfDay > maxMinuteOfDay) {
      return HydrationReminderValidationError.invalidStartMinute;
    }
    if (endMinuteOfDay < minMinuteOfDay || endMinuteOfDay > maxMinuteOfDay) {
      return HydrationReminderValidationError.invalidEndMinute;
    }
    if (startMinuteOfDay == endMinuteOfDay) {
      return HydrationReminderValidationError.equalStartAndEnd;
    }
    if (!HydrationReminderIntervalPreset.isSupported(intervalMinutes)) {
      return HydrationReminderValidationError.unsupportedInterval;
    }
    if (scheduleRevision < initialScheduleRevision) {
      return HydrationReminderValidationError.invalidScheduleRevision;
    }
    return null;
  }

  static String messageForValidationError(
    HydrationReminderValidationError error,
  ) => switch (error) {
    HydrationReminderValidationError.invalidStartMinute =>
      'Start time must be between 00:00 and 23:59.',
    HydrationReminderValidationError.invalidEndMinute =>
      'End time must be between 00:00 and 23:59.',
    HydrationReminderValidationError.equalStartAndEnd =>
      'Start time and end time must be different.',
    HydrationReminderValidationError.unsupportedInterval =>
      'Reminder interval must be 30, 60, 120, or 180 minutes (or 5 minutes diagnostic only).',
    HydrationReminderValidationError.invalidScheduleRevision =>
      'Schedule revision must be at least $initialScheduleRevision.',
    HydrationReminderValidationError.invalidOwner =>
      'A valid signed-in user identifier is required.',
    HydrationReminderValidationError.invalidSnapshot =>
      'Hydration snapshot values must use valid calendar dates and bounds.',
  };

  HydrationReminderSettings copyWith({
    bool? enabled,
    int? startMinuteOfDay,
    int? endMinuteOfDay,
    int? intervalMinutes,
    bool? pauseWhenDailyGoalReached,
    int? scheduleRevision,
  }) => HydrationReminderSettings(
    enabled: enabled ?? this.enabled,
    startMinuteOfDay: startMinuteOfDay ?? this.startMinuteOfDay,
    endMinuteOfDay: endMinuteOfDay ?? this.endMinuteOfDay,
    intervalMinutes: intervalMinutes ?? this.intervalMinutes,
    pauseWhenDailyGoalReached:
        pauseWhenDailyGoalReached ?? this.pauseWhenDailyGoalReached,
    scheduleRevision: scheduleRevision ?? this.scheduleRevision,
  );

  /// Serializes into the argument map expected by native `saveAndActivateSettings`.
  Map<String, Object?> toSaveChannelMap(
    String ownerUserId, {
    HydrationDailySnapshot? snapshot,
  }) {
    final normalizedOwner = normalizeHydrationReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      throw HydrationReminderValidationException(
        HydrationReminderValidationError.invalidOwner,
        messageForValidationError(
          HydrationReminderValidationError.invalidOwner,
        ),
      );
    }
    return <String, Object?>{
      'ownerUserId': normalizedOwner,
      'enabled': enabled,
      'startMinuteOfDay': startMinuteOfDay,
      'endMinuteOfDay': endMinuteOfDay,
      'intervalMinutes': intervalMinutes,
      'pauseWhenDailyGoalReached': pauseWhenDailyGoalReached,
      if (snapshot != null) ...<String, Object?>{
        'dateKey': snapshot.dateKey,
        'consumedMl': snapshot.consumedMl,
        'targetMl': snapshot.targetMl,
      },
    };
  }

  /// Parses settings from a native scheduling-state response map, returning `null`
  /// if any required field is missing, wrong-typed, or out of range.
  static HydrationReminderSettings? fromChannelMap(Map<Object?, Object?> map) {
    final enabled = map['enabled'];
    final startMinute = _readInt(map['startMinuteOfDay']);
    final endMinute = _readInt(map['endMinuteOfDay']);
    final intervalMinutes = _readInt(map['intervalMinutes']);
    final pause = map['pauseWhenDailyGoalReached'];
    final revision = _readInt(map['scheduleRevision']);

    if (enabled is! bool ||
        startMinute == null ||
        endMinute == null ||
        intervalMinutes == null ||
        pause is! bool ||
        revision == null) {
      return null;
    }

    if (validateFields(
          startMinuteOfDay: startMinute,
          endMinuteOfDay: endMinute,
          intervalMinutes: intervalMinutes,
          scheduleRevision: revision,
        ) !=
        null) {
      return null;
    }

    return HydrationReminderSettings._validated(
      enabled: enabled,
      startMinuteOfDay: startMinute,
      endMinuteOfDay: endMinute,
      intervalMinutes: intervalMinutes,
      pauseWhenDailyGoalReached: pause,
      scheduleRevision: revision,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HydrationReminderSettings &&
          other.enabled == enabled &&
          other.startMinuteOfDay == startMinuteOfDay &&
          other.endMinuteOfDay == endMinuteOfDay &&
          other.intervalMinutes == intervalMinutes &&
          other.pauseWhenDailyGoalReached == pauseWhenDailyGoalReached &&
          other.scheduleRevision == scheduleRevision;

  @override
  int get hashCode => Object.hash(
    enabled,
    startMinuteOfDay,
    endMinuteOfDay,
    intervalMinutes,
    pauseWhenDailyGoalReached,
    scheduleRevision,
  );
}

/// Privacy-safe daily hydration progress and goal snapshot synchronized with
/// the native Android scheduler store.
///
/// Missing or failed intake reads MUST leave [consumedMl] `null` (unknown)
/// rather than fabricating `0 ml`.
@immutable
final class HydrationDailySnapshot {
  HydrationDailySnapshot({
    String? dateKey,
    this.consumedMl,
    this.targetMl,
    this.capturedAtEpochMs = 0,
  }) : dateKey = dateKey == null
           ? null
           : normalizeHydrationReminderIsoDate(dateKey) {
    if (dateKey != null && this.dateKey == null) {
      throw const HydrationReminderValidationException(
        HydrationReminderValidationError.invalidSnapshot,
        'dateKey must be a valid yyyy-MM-dd ISO calendar date.',
      );
    }
    final consumed = consumedMl;
    if (consumed != null && (consumed < 0 || consumed > maxHydrationTotalMl)) {
      throw const HydrationReminderValidationException(
        HydrationReminderValidationError.invalidSnapshot,
        'consumedMl must be a non-negative integer.',
      );
    }
    if (consumed != null && this.dateKey == null) {
      throw const HydrationReminderValidationException(
        HydrationReminderValidationError.invalidSnapshot,
        'dateKey is required whenever consumedMl is provided.',
      );
    }
    final target = targetMl;
    if (target != null && (target < 1 || target > maxHydrationGoalMl)) {
      throw HydrationReminderValidationException(
        HydrationReminderValidationError.invalidSnapshot,
        'targetMl must be in 1..$maxHydrationGoalMl.',
      );
    }
    if (capturedAtEpochMs < 0) {
      throw const HydrationReminderValidationException(
        HydrationReminderValidationError.invalidSnapshot,
        'capturedAtEpochMs must not be negative.',
      );
    }
  }

  /// Creates an empty unknown-intake snapshot that clears cached intake without
  /// fabricating `0 ml`, optionally carrying a known [targetMl].
  HydrationDailySnapshot.unknownIntake({
    int? targetMl,
    int capturedAtEpochMs = 0,
  }) : this(
         dateKey: null,
         consumedMl: null,
         targetMl: targetMl,
         capturedAtEpochMs: capturedAtEpochMs,
       );

  /// Creates a snapshot for a specific local calendar [localDate].
  ///
  /// When [consumedMl] is `null` (intake unavailable/failed), `dateKey` is
  /// omitted (`null`) to match Kotlin's store contract cleanly without
  /// fabricating `0 ml`.
  factory HydrationDailySnapshot.forDate({
    required DateTime localDate,
    required int? consumedMl,
    required int? targetMl,
    int capturedAtEpochMs = 0,
  }) {
    final normalizedDate = consumedMl != null
        ? formatHydrationDate(hydrationCalendarDate(localDate))
        : null;
    return HydrationDailySnapshot(
      dateKey: normalizedDate,
      consumedMl: consumedMl,
      targetMl: targetMl,
      capturedAtEpochMs: capturedAtEpochMs,
    );
  }

  final String? dateKey;
  final int? consumedMl;
  final int? targetMl;
  final int capturedAtEpochMs;

  bool isFreshForDate(String currentLocalDateKey) =>
      dateKey != null &&
      dateKey == currentLocalDateKey &&
      consumedMl != null &&
      consumedMl! >= 0;

  int? get validGoalMl =>
      targetMl != null && targetMl! >= 1 && targetMl! <= maxHydrationGoalMl
      ? targetMl
      : null;

  bool isGoalReachedForDate(String currentLocalDateKey) {
    if (!isFreshForDate(currentLocalDateKey)) return false;
    final goal = validGoalMl;
    if (goal == null) return false;
    return consumedMl! >= goal;
  }

  HydrationGoalProgress? progressForDate(String currentLocalDateKey) {
    if (!isFreshForDate(currentLocalDateKey)) return null;
    return HydrationGoalProgress.calculate(
      consumedMl: consumedMl!,
      targetMl: validGoalMl,
    );
  }

  Map<String, Object?> toChannelMap(String ownerUserId) {
    final normalizedOwner = normalizeHydrationReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      throw HydrationReminderValidationException(
        HydrationReminderValidationError.invalidOwner,
        messageForOwner(),
      );
    }
    return <String, Object?>{
      'ownerUserId': normalizedOwner,
      'dateKey': dateKey,
      'consumedMl': consumedMl,
      'targetMl': targetMl,
    };
  }

  static String messageForOwner() =>
      HydrationReminderSettings.messageForValidationError(
        HydrationReminderValidationError.invalidOwner,
      );

  static HydrationDailySnapshot? fromChannelMap(Map<Object?, Object?> map) {
    final rawDateKey = map['dateKey'];
    if (rawDateKey != null && rawDateKey is! String) return null;
    final normalizedDate = rawDateKey is String
        ? normalizeHydrationReminderIsoDate(rawDateKey)
        : null;
    if (rawDateKey != null && normalizedDate == null) return null;

    final rawConsumed = map['consumedMl'];
    final int? consumed;
    if (rawConsumed == null) {
      consumed = null;
    } else {
      final parsed = _readInt(rawConsumed);
      if (parsed == null || parsed < 0 || parsed > maxHydrationTotalMl) {
        return null;
      }
      consumed = normalizedDate != null ? parsed : null;
    }

    final rawTarget = map['targetMl'];
    final int? target;
    if (rawTarget == null) {
      target = null;
    } else {
      final parsed = _readInt(rawTarget);
      if (parsed == null || parsed < 1 || parsed > maxHydrationGoalMl) {
        return null;
      }
      target = parsed;
    }

    final rawCaptured = map['capturedAtEpochMs'];
    final capturedAt = rawCaptured == null ? 0 : (_readInt(rawCaptured) ?? -1);
    if (capturedAt < 0) return null;

    if (normalizedDate == null && consumed == null && target == null) {
      return null;
    }

    return HydrationDailySnapshot(
      dateKey: consumed != null ? normalizedDate : null,
      consumedMl: consumed,
      targetMl: target,
      capturedAtEpochMs: capturedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HydrationDailySnapshot &&
          other.dateKey == dateKey &&
          other.consumedMl == consumedMl &&
          other.targetMl == targetMl &&
          other.capturedAtEpochMs == capturedAtEpochMs;

  @override
  int get hashCode =>
      Object.hash(dateKey, consumedMl, targetMl, capturedAtEpochMs);
}

/// Platform-independent state of OS notification permission for hydration
/// reminders.
enum HydrationNotificationPermissionStatus {
  granted('granted'),
  notRequired('not_required'),
  denied('denied'),
  permanentlyDenied('permanently_denied'),
  unavailable('unavailable');

  const HydrationNotificationPermissionStatus(this.id);

  final String id;

  bool get canDisplay =>
      this == HydrationNotificationPermissionStatus.granted ||
      this == HydrationNotificationPermissionStatus.notRequired;

  static HydrationNotificationPermissionStatus fromId(Object? value) {
    if (value is! String) {
      return HydrationNotificationPermissionStatus.unavailable;
    }
    for (final state in values) {
      if (state.id == value &&
          state != HydrationNotificationPermissionStatus.unavailable) {
        return state;
      }
    }
    return HydrationNotificationPermissionStatus.unavailable;
  }
}

/// Android notification channel availability state matching native
/// `HydrationChannelState`.
enum HydrationChannelState {
  enabled('enabled'),
  missing('missing'),
  disabled('disabled'),
  error('error');

  const HydrationChannelState(this.id);

  final String id;

  static HydrationChannelState? fromId(Object? value) {
    if (value is! String) return null;
    for (final state in values) {
      if (state.id == value) return state;
    }
    return null;
  }
}

/// User-facing notification permission and Android channel availability state
/// for Smart Hydration Reminders.
enum HydrationPermissionUiState {
  granted,
  notYetRequested,
  denied,
  permanentlyDenied,
  notificationsDisabled,
  channelMissing,
  channelBlocked,
  channelError,
  unavailable,
}

/// Typed permission snapshot returned by Android `HydrationNotificationPermissionHelper`.
@immutable
final class HydrationNotificationPermissionSnapshot {
  const HydrationNotificationPermissionSnapshot({
    required this.status,
    required this.notificationsEnabled,
    required this.channelEnabled,
    required this.runtimePermissionGranted,
    required this.canShowNotification,
    this.hasRequestedPermission,
    this.channelState,
    this.notificationManagerAvailable = true,
    this.errorCategory,
    this.errorCode,
  });

  const HydrationNotificationPermissionSnapshot.unavailable({this.errorCode})
    : status = HydrationNotificationPermissionStatus.unavailable,
      notificationsEnabled = false,
      channelEnabled = false,
      runtimePermissionGranted = false,
      canShowNotification = false,
      hasRequestedPermission = null,
      channelState = null,
      notificationManagerAvailable = false,
      errorCategory = null;

  final HydrationNotificationPermissionStatus status;
  final bool notificationsEnabled;
  final bool channelEnabled;
  final bool runtimePermissionGranted;
  final bool canShowNotification;
  final bool? hasRequestedPermission;
  final HydrationChannelState? channelState;
  final bool notificationManagerAvailable;
  final HydrationDiagnosticErrorCategory? errorCategory;
  final String? errorCode;

  HydrationChannelState get effectiveChannelState =>
      channelState ??
      switch (errorCategory) {
        HydrationDiagnosticErrorCategory.channelMissing =>
          HydrationChannelState.missing,
        HydrationDiagnosticErrorCategory.channelDisabled =>
          HydrationChannelState.disabled,
        HydrationDiagnosticErrorCategory.channelCheckFailed ||
        HydrationDiagnosticErrorCategory.notificationManagerUnavailable =>
          HydrationChannelState.error,
        _ =>
          channelEnabled
              ? HydrationChannelState.enabled
              : HydrationChannelState.disabled,
      };

  HydrationPermissionUiState get uiState {
    if (status == HydrationNotificationPermissionStatus.unavailable) {
      return HydrationPermissionUiState.unavailable;
    }
    if (!notificationManagerAvailable) {
      return HydrationPermissionUiState.channelError;
    }
    final resolvedChannelState = effectiveChannelState;
    if (!notificationsEnabled) {
      return HydrationPermissionUiState.notificationsDisabled;
    }
    if (resolvedChannelState == HydrationChannelState.missing) {
      return HydrationPermissionUiState.channelMissing;
    }
    if (resolvedChannelState == HydrationChannelState.error) {
      return HydrationPermissionUiState.channelError;
    }
    if (!channelEnabled ||
        resolvedChannelState == HydrationChannelState.disabled) {
      return HydrationPermissionUiState.channelBlocked;
    }
    if (canShowNotification) {
      return HydrationPermissionUiState.granted;
    }
    if (status == HydrationNotificationPermissionStatus.permanentlyDenied) {
      return HydrationPermissionUiState.permanentlyDenied;
    }
    if (hasRequestedPermission == false) {
      return HydrationPermissionUiState.notYetRequested;
    }
    return HydrationPermissionUiState.denied;
  }

  /// Parses the native permission snapshot map.
  ///
  /// Fails closed to [HydrationNotificationPermissionSnapshot.unavailable] when
  /// required keys are missing or have invalid types, downgrades contradictory
  /// `granted` / `not_required` responses when any flag or channel check fails,
  /// and safely tolerates older native maps omitting newer structured fields.
  factory HydrationNotificationPermissionSnapshot.fromChannelMap(
    Map<Object?, Object?> map,
  ) {
    final parsedStatus = HydrationNotificationPermissionStatus.fromId(
      map['status'],
    );
    final notificationsEnabled = map['notificationsEnabled'];
    final channelEnabled = map['channelEnabled'];
    final runtimePermissionGranted = map['runtimePermissionGranted'];
    final canShowFlag = map['canShowNotification'];
    final rawHasRequested = map['hasRequestedPermission'];
    final parsedChannelState = HydrationChannelState.fromId(
      map['channelState'],
    );
    final rawManagerAvailable = map['notificationManagerAvailable'];
    final parsedErrorCategory = HydrationDiagnosticErrorCategory.fromId(
      map['errorCategory'],
    );

    if (parsedStatus == HydrationNotificationPermissionStatus.unavailable ||
        notificationsEnabled is! bool ||
        channelEnabled is! bool ||
        runtimePermissionGranted is! bool ||
        canShowFlag is! bool) {
      return const HydrationNotificationPermissionSnapshot.unavailable();
    }

    final managerAvailable = rawManagerAvailable is bool
        ? rawManagerAvailable
        : parsedErrorCategory !=
              HydrationDiagnosticErrorCategory.notificationManagerUnavailable;

    final resolvedChannelState =
        parsedChannelState ??
        switch (parsedErrorCategory) {
          HydrationDiagnosticErrorCategory.channelMissing =>
            HydrationChannelState.missing,
          HydrationDiagnosticErrorCategory.channelDisabled =>
            HydrationChannelState.disabled,
          HydrationDiagnosticErrorCategory.channelCheckFailed ||
          HydrationDiagnosticErrorCategory.notificationManagerUnavailable =>
            HydrationChannelState.error,
          _ =>
            channelEnabled
                ? HydrationChannelState.enabled
                : HydrationChannelState.disabled,
        };

    final effectiveChannelEnabled =
        channelEnabled &&
        managerAvailable &&
        resolvedChannelState == HydrationChannelState.enabled;

    final effectiveCanShow =
        parsedStatus.canDisplay &&
        managerAvailable &&
        notificationsEnabled &&
        effectiveChannelEnabled &&
        runtimePermissionGranted &&
        canShowFlag;

    final effectiveStatus = parsedStatus.canDisplay && !effectiveCanShow
        ? HydrationNotificationPermissionStatus.denied
        : parsedStatus;

    return HydrationNotificationPermissionSnapshot(
      status: effectiveStatus,
      notificationsEnabled: notificationsEnabled,
      channelEnabled: effectiveChannelEnabled,
      runtimePermissionGranted: runtimePermissionGranted,
      canShowNotification: effectiveCanShow,
      hasRequestedPermission: rawHasRequested is bool ? rawHasRequested : null,
      channelState: resolvedChannelState,
      notificationManagerAvailable: managerAvailable,
      errorCategory: parsedErrorCategory,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HydrationNotificationPermissionSnapshot &&
          other.status == status &&
          other.notificationsEnabled == notificationsEnabled &&
          other.channelEnabled == channelEnabled &&
          other.runtimePermissionGranted == runtimePermissionGranted &&
          other.canShowNotification == canShowNotification &&
          other.hasRequestedPermission == hasRequestedPermission &&
          other.channelState == channelState &&
          other.notificationManagerAvailable == notificationManagerAvailable &&
          other.errorCategory == errorCategory &&
          other.errorCode == errorCode;

  @override
  int get hashCode => Object.hash(
    status,
    notificationsEnabled,
    channelEnabled,
    runtimePermissionGranted,
    canShowNotification,
    hasRequestedPermission,
    channelState,
    notificationManagerAvailable,
    errorCategory,
    errorCode,
  );
}

enum HydrationScheduleSyncStatus {
  scheduled('scheduled'),
  cancelled('cancelled'),
  scheduleFailed('schedule_failed'),
  unavailable('unavailable');

  const HydrationScheduleSyncStatus(this.id);

  final String id;

  static HydrationScheduleSyncStatus fromId(Object? value) {
    if (value is! String) return HydrationScheduleSyncStatus.unavailable;
    for (final status in values) {
      if (status.id == value &&
          status != HydrationScheduleSyncStatus.unavailable) {
        return status;
      }
    }
    return HydrationScheduleSyncStatus.unavailable;
  }
}

enum HydrationPlanStatus {
  scheduledRegular('scheduled_regular'),
  scheduledSnooze('scheduled_snooze'),
  suppressed('suppressed');

  const HydrationPlanStatus(this.id);

  final String id;

  static HydrationPlanStatus? fromId(Object? value) {
    if (value is! String) return null;
    for (final status in values) {
      if (status.id == value) return status;
    }
    return null;
  }
}

enum HydrationPlanReason {
  regularSlotInWindow('regular_slot_in_window'),
  nextWindowStart('next_window_start'),
  snoozeActive('snooze_active'),
  nextDayAfterGoalReached('next_day_after_goal_reached'),
  noActiveOwner('no_active_owner'),
  remindersDisabled('reminders_disabled');

  const HydrationPlanReason(this.id);

  final String id;

  static HydrationPlanReason? fromId(Object? value) {
    if (value is! String) return null;
    for (final reason in values) {
      if (reason.id == value) return reason;
    }
    return null;
  }
}

enum HydrationTriggerKind {
  regular('regular'),
  snooze('snooze');

  const HydrationTriggerKind(this.id);

  final String id;

  static HydrationTriggerKind? fromId(Object? value) {
    if (value is! String) return null;
    for (final kind in values) {
      if (kind.id == value) return kind;
    }
    return null;
  }
}

/// Privacy-safe delivery outcomes reported by Android `HydrationDeliveryOutcome`.
enum HydrationDeliveryOutcome {
  alarmScheduled('alarm_scheduled'),
  alarmReceived('alarm_received'),
  suppressedNoActiveOwner('suppressed_no_active_owner'),
  suppressedOwnerMismatch('suppressed_owner_mismatch'),
  suppressedDisabled('suppressed_disabled'),
  suppressedStaleRevision('suppressed_stale_revision'),
  suppressedGoalReached('suppressed_goal_reached'),
  suppressedOutsideActiveWindow('suppressed_outside_active_window'),
  suppressedSnoozeActive('suppressed_snooze_active'),
  suppressedDuplicateSlot('suppressed_duplicate_slot'),
  suppressedPermissionDenied('suppressed_permission_denied'),
  suppressedChannelDisabled('suppressed_channel_disabled'),
  notificationPosted('notification_posted'),
  notificationPostFailed('notification_post_failed'),
  nextAlarmScheduleFailed('next_alarm_schedule_failed');

  const HydrationDeliveryOutcome(this.id);

  final String id;

  bool get isSchedulingOutcome =>
      this == HydrationDeliveryOutcome.alarmScheduled ||
      this == HydrationDeliveryOutcome.nextAlarmScheduleFailed;

  bool get isSuppressionOutcome => switch (this) {
    HydrationDeliveryOutcome.suppressedNoActiveOwner ||
    HydrationDeliveryOutcome.suppressedOwnerMismatch ||
    HydrationDeliveryOutcome.suppressedDisabled ||
    HydrationDeliveryOutcome.suppressedStaleRevision ||
    HydrationDeliveryOutcome.suppressedGoalReached ||
    HydrationDeliveryOutcome.suppressedOutsideActiveWindow ||
    HydrationDeliveryOutcome.suppressedSnoozeActive ||
    HydrationDeliveryOutcome.suppressedDuplicateSlot ||
    HydrationDeliveryOutcome.suppressedPermissionDenied ||
    HydrationDeliveryOutcome.suppressedChannelDisabled => true,
    _ => false,
  };

  static HydrationDeliveryOutcome? fromId(Object? value) {
    if (value is! String) return null;
    for (final outcome in values) {
      if (outcome.id == value) return outcome;
    }
    return null;
  }
}

/// Sanitized diagnostic error categories matching Android
/// `HydrationDiagnosticErrorCategory`.
///
/// Unknown strings map to `null` so raw exception text or internal identifiers
/// never propagate into Flutter state or UI.
enum HydrationDiagnosticErrorCategory {
  permissionDenied('permission_denied'),
  appNotificationsDisabled('app_notifications_disabled'),
  channelDisabled('channel_disabled'),
  channelMissing('channel_missing'),
  channelCheckFailed('channel_check_failed'),
  postNotificationsDenied('post_notifications_denied'),
  securityException('security_exception'),
  notificationManagerUnavailable('notification_manager_unavailable'),
  alarmManagerUnavailable('alarm_manager_unavailable'),
  pendingIntentFailed('pending_intent_failed'),
  alarmCancelFailed('alarm_cancel_failed'),
  alarmScheduleFailed('alarm_schedule_failed'),
  alarmMissing('alarm_missing'),
  receiverRuntimeError('receiver_runtime_error'),
  systemRecoveryError('system_recovery_error'),
  snoozeRuntimeError('snooze_runtime_error'),
  runtimeException('runtime_exception');

  const HydrationDiagnosticErrorCategory(this.id);

  final String id;

  static HydrationDiagnosticErrorCategory? fromId(Object? value) {
    if (value is! String) return null;
    for (final category in values) {
      if (category.id == value) return category;
    }
    return null;
  }
}

/// Privacy-safe scheduling or delivery history entry matching Android
/// `HydrationDeliveryEvent`.
@immutable
final class HydrationDeliveryEvent {
  const HydrationDeliveryEvent({
    required this.eventEpochMs,
    this.plannedSlotEpochMs,
    required this.outcome,
    this.errorCategory,
  });

  final int eventEpochMs;
  final int? plannedSlotEpochMs;
  final HydrationDeliveryOutcome outcome;
  final HydrationDiagnosticErrorCategory? errorCategory;

  static HydrationDeliveryEvent? fromChannelMap(Map<Object?, Object?> map) {
    final eventEpochMs = _readPositiveInt(map['eventEpochMs']);
    final outcome = HydrationDeliveryOutcome.fromId(map['outcome']);
    if (eventEpochMs == null || outcome == null) {
      return null;
    }
    return HydrationDeliveryEvent(
      eventEpochMs: eventEpochMs,
      plannedSlotEpochMs: _readPositiveInt(map['plannedSlotEpochMs']),
      outcome: outcome,
      errorCategory: HydrationDiagnosticErrorCategory.fromId(
        map['errorCategory'],
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HydrationDeliveryEvent &&
          other.eventEpochMs == eventEpochMs &&
          other.plannedSlotEpochMs == plannedSlotEpochMs &&
          other.outcome == outcome &&
          other.errorCategory == errorCategory;

  @override
  int get hashCode => Object.hash(
    eventEpochMs,
    plannedSlotEpochMs,
    outcome,
    errorCategory,
  );
}

/// Complete typed scheduling and runtime state returned by the Android
/// `HydrationReminderChannelHandler`.
@immutable
final class HydrationReminderSchedulingState {
  static const int maxDeliveryEventHistory = 20;

  const HydrationReminderSchedulingState({
    required this.isSchemaSupported,
    required this.hasActiveOwner,
    required this.activeOwnerUserId,
    required this.settings,
    required this.hydrationSnapshot,
    required this.snoozeUntilEpochMs,
    required this.lastFiredSlotEpochMs,
    required this.nextPlannedTriggerEpochMs,
    required this.permission,
    required this.scheduleStatus,
    required this.planStatus,
    required this.planReason,
    required this.shouldScheduleAlarm,
    required this.nextTriggerEpochMs,
    required this.nextTriggerKind,
    required this.isInsideActiveWindow,
    required this.isDailyGoalPaused,
    this.hasPendingAlarm,
    this.lastAttemptedSlotEpochMs,
    this.lastDeliveryOutcome,
    this.lastAlarmReceivedEpochMs,
    this.lastAlarmPlannedEpochMs,
    this.lastNotificationPostedEpochMs,
    this.lastErrorCategory,
    this.lastDeliveryAttemptEpochMs,
    this.lastScheduleOutcome,
    this.lastScheduleErrorCategory,
    this.lastScheduleUpdatedEpochMs,
    this.deliveryEventHistory = const <HydrationDeliveryEvent>[],
  });

  const HydrationReminderSchedulingState.unavailable()
    : isSchemaSupported = false,
      hasActiveOwner = false,
      activeOwnerUserId = null,
      settings = null,
      hydrationSnapshot = null,
      snoozeUntilEpochMs = null,
      lastFiredSlotEpochMs = null,
      nextPlannedTriggerEpochMs = null,
      permission = const HydrationNotificationPermissionSnapshot.unavailable(),
      scheduleStatus = HydrationScheduleSyncStatus.unavailable,
      planStatus = null,
      planReason = null,
      shouldScheduleAlarm = false,
      nextTriggerEpochMs = null,
      nextTriggerKind = null,
      isInsideActiveWindow = false,
      isDailyGoalPaused = false,
      hasPendingAlarm = null,
      lastAttemptedSlotEpochMs = null,
      lastDeliveryOutcome = null,
      lastAlarmReceivedEpochMs = null,
      lastAlarmPlannedEpochMs = null,
      lastNotificationPostedEpochMs = null,
      lastErrorCategory = null,
      lastDeliveryAttemptEpochMs = null,
      lastScheduleOutcome = null,
      lastScheduleErrorCategory = null,
      lastScheduleUpdatedEpochMs = null,
      deliveryEventHistory = const <HydrationDeliveryEvent>[];

  final bool isSchemaSupported;
  final bool hasActiveOwner;
  final String? activeOwnerUserId;
  final HydrationReminderSettings? settings;
  final HydrationDailySnapshot? hydrationSnapshot;
  final int? snoozeUntilEpochMs;
  final int? lastFiredSlotEpochMs;
  final int? nextPlannedTriggerEpochMs;
  final HydrationNotificationPermissionSnapshot permission;
  final HydrationScheduleSyncStatus scheduleStatus;
  final HydrationPlanStatus? planStatus;
  final HydrationPlanReason? planReason;
  final bool shouldScheduleAlarm;
  final int? nextTriggerEpochMs;
  final HydrationTriggerKind? nextTriggerKind;
  final bool isInsideActiveWindow;
  final bool isDailyGoalPaused;
  final bool? hasPendingAlarm;
  final int? lastAttemptedSlotEpochMs;
  final HydrationDeliveryOutcome? lastDeliveryOutcome;
  final int? lastAlarmReceivedEpochMs;
  final int? lastAlarmPlannedEpochMs;
  final int? lastNotificationPostedEpochMs;
  final HydrationDiagnosticErrorCategory? lastErrorCategory;
  final int? lastDeliveryAttemptEpochMs;
  final HydrationDeliveryOutcome? lastScheduleOutcome;
  final HydrationDiagnosticErrorCategory? lastScheduleErrorCategory;
  final int? lastScheduleUpdatedEpochMs;
  final List<HydrationDeliveryEvent> deliveryEventHistory;

  static HydrationReminderSchedulingState? fromChannelMap(
    Map<Object?, Object?> map,
  ) {
    final isSchemaSupported = map['isSchemaSupported'];
    final hasActiveOwner = map['hasActiveOwner'];
    final scheduleStatus = HydrationScheduleSyncStatus.fromId(
      map['scheduleStatus'],
    );
    final shouldScheduleAlarm = map['shouldScheduleAlarm'];
    final isInsideActiveWindow = map['isInsideActiveWindow'];
    final isDailyGoalPaused = map['isDailyGoalPaused'];
    final rawPermission = map['permission'];

    if (isSchemaSupported is! bool ||
        hasActiveOwner is! bool ||
        scheduleStatus == HydrationScheduleSyncStatus.unavailable ||
        shouldScheduleAlarm is! bool ||
        isInsideActiveWindow is! bool ||
        isDailyGoalPaused is! bool ||
        rawPermission is! Map<Object?, Object?>) {
      return null;
    }

    final rawOwner = map['activeOwnerUserId'];
    if (rawOwner != null && rawOwner is! String) return null;
    final ownerId = rawOwner is String
        ? normalizeHydrationReminderOwner(rawOwner)
        : null;
    if (rawOwner != null && ownerId == null) return null;

    final rawSettings = map['settings'];
    HydrationReminderSettings? settings;
    if (rawSettings != null) {
      if (rawSettings is! Map<Object?, Object?>) return null;
      settings = HydrationReminderSettings.fromChannelMap(rawSettings);
      if (settings == null) return null;
    }

    final rawSnapshot = map['hydrationSnapshot'];
    HydrationDailySnapshot? snapshot;
    if (rawSnapshot != null) {
      if (rawSnapshot is! Map<Object?, Object?>) return null;
      snapshot = HydrationDailySnapshot.fromChannelMap(rawSnapshot);
      if (snapshot == null) return null;
    }

    final rawHasPendingAlarm = map['hasPendingAlarm'];
    final history = _parseDeliveryHistory(map['deliveryEventHistory']);

    return HydrationReminderSchedulingState(
      isSchemaSupported: isSchemaSupported,
      hasActiveOwner: hasActiveOwner && ownerId != null,
      activeOwnerUserId: ownerId,
      settings: settings,
      hydrationSnapshot: snapshot,
      snoozeUntilEpochMs: _readOptionalInt(map['snoozeUntilEpochMs']),
      lastFiredSlotEpochMs: _readOptionalInt(map['lastFiredSlotEpochMs']),
      nextPlannedTriggerEpochMs: _readOptionalInt(
        map['nextPlannedTriggerEpochMs'],
      ),
      permission: HydrationNotificationPermissionSnapshot.fromChannelMap(
        rawPermission,
      ),
      scheduleStatus: scheduleStatus,
      planStatus: HydrationPlanStatus.fromId(map['planStatus']),
      planReason: HydrationPlanReason.fromId(map['planReason']),
      shouldScheduleAlarm: shouldScheduleAlarm,
      nextTriggerEpochMs: _readOptionalInt(map['nextTriggerEpochMs']),
      nextTriggerKind: HydrationTriggerKind.fromId(map['nextTriggerKind']),
      isInsideActiveWindow: isInsideActiveWindow,
      isDailyGoalPaused: isDailyGoalPaused,
      hasPendingAlarm: rawHasPendingAlarm is bool ? rawHasPendingAlarm : null,
      lastAttemptedSlotEpochMs: _readOptionalInt(
        map['lastAttemptedSlotEpochMs'],
      ),
      lastDeliveryOutcome: HydrationDeliveryOutcome.fromId(
        map['lastDeliveryOutcome'],
      ),
      lastAlarmReceivedEpochMs: _readOptionalInt(
        map['lastAlarmReceivedEpochMs'],
      ),
      lastAlarmPlannedEpochMs: _readOptionalInt(map['lastAlarmPlannedEpochMs']),
      lastNotificationPostedEpochMs: _readOptionalInt(
        map['lastNotificationPostedEpochMs'],
      ),
      lastErrorCategory: HydrationDiagnosticErrorCategory.fromId(
        map['lastErrorCategory'],
      ),
      lastDeliveryAttemptEpochMs: _readPositiveInt(
        map['lastDeliveryAttemptEpochMs'],
      ),
      lastScheduleOutcome: HydrationDeliveryOutcome.fromId(
        map['lastScheduleOutcome'],
      ),
      lastScheduleErrorCategory: HydrationDiagnosticErrorCategory.fromId(
        map['lastScheduleErrorCategory'],
      ),
      lastScheduleUpdatedEpochMs: _readPositiveInt(
        map['lastScheduleUpdatedEpochMs'],
      ),
      deliveryEventHistory: history,
    );
  }

  static List<HydrationDeliveryEvent> _parseDeliveryHistory(Object? raw) {
    if (raw is! List<Object?>) {
      return const <HydrationDeliveryEvent>[];
    }
    final events = <HydrationDeliveryEvent>[];
    for (final item in raw) {
      if (item is Map<Object?, Object?>) {
        final parsed = HydrationDeliveryEvent.fromChannelMap(item);
        if (parsed != null) {
          events.add(parsed);
        }
      }
    }
    if (events.isEmpty) {
      return const <HydrationDeliveryEvent>[];
    }
    events.sort((a, b) => a.eventEpochMs.compareTo(b.eventEpochMs));
    final bounded = events.length > maxDeliveryEventHistory
        ? events.sublist(events.length - maxDeliveryEventHistory)
        : events;
    return List<HydrationDeliveryEvent>.unmodifiable(bounded);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HydrationReminderSchedulingState &&
          other.isSchemaSupported == isSchemaSupported &&
          other.hasActiveOwner == hasActiveOwner &&
          other.activeOwnerUserId == activeOwnerUserId &&
          other.settings == settings &&
          other.hydrationSnapshot == hydrationSnapshot &&
          other.snoozeUntilEpochMs == snoozeUntilEpochMs &&
          other.lastFiredSlotEpochMs == lastFiredSlotEpochMs &&
          other.nextPlannedTriggerEpochMs == nextPlannedTriggerEpochMs &&
          other.permission == permission &&
          other.scheduleStatus == scheduleStatus &&
          other.planStatus == planStatus &&
          other.planReason == planReason &&
          other.shouldScheduleAlarm == shouldScheduleAlarm &&
          other.nextTriggerEpochMs == nextTriggerEpochMs &&
          other.nextTriggerKind == nextTriggerKind &&
          other.isInsideActiveWindow == isInsideActiveWindow &&
          other.isDailyGoalPaused == isDailyGoalPaused &&
          other.hasPendingAlarm == hasPendingAlarm &&
          other.lastAttemptedSlotEpochMs == lastAttemptedSlotEpochMs &&
          other.lastDeliveryOutcome == lastDeliveryOutcome &&
          other.lastAlarmReceivedEpochMs == lastAlarmReceivedEpochMs &&
          other.lastAlarmPlannedEpochMs == lastAlarmPlannedEpochMs &&
          other.lastNotificationPostedEpochMs ==
              lastNotificationPostedEpochMs &&
          other.lastErrorCategory == lastErrorCategory &&
          other.lastDeliveryAttemptEpochMs == lastDeliveryAttemptEpochMs &&
          other.lastScheduleOutcome == lastScheduleOutcome &&
          other.lastScheduleErrorCategory == lastScheduleErrorCategory &&
          other.lastScheduleUpdatedEpochMs == lastScheduleUpdatedEpochMs &&
          listEquals(other.deliveryEventHistory, deliveryEventHistory);

  @override
  int get hashCode => Object.hashAll(<Object?>[
    isSchemaSupported,
    hasActiveOwner,
    activeOwnerUserId,
    settings,
    hydrationSnapshot,
    snoozeUntilEpochMs,
    lastFiredSlotEpochMs,
    nextPlannedTriggerEpochMs,
    permission,
    scheduleStatus,
    planStatus,
    planReason,
    shouldScheduleAlarm,
    nextTriggerEpochMs,
    nextTriggerKind,
    isInsideActiveWindow,
    isDailyGoalPaused,
    hasPendingAlarm,
    lastAttemptedSlotEpochMs,
    lastDeliveryOutcome,
    lastAlarmReceivedEpochMs,
    lastAlarmPlannedEpochMs,
    lastNotificationPostedEpochMs,
    lastErrorCategory,
    lastDeliveryAttemptEpochMs,
    lastScheduleOutcome,
    lastScheduleErrorCategory,
    lastScheduleUpdatedEpochMs,
    Object.hashAll(deliveryEventHistory),
  ]);
}

int? _readInt(Object? raw) => raw is int ? raw : null;

int? _readOptionalInt(Object? raw) {
  if (raw == null) return null;
  final parsed = _readInt(raw);
  return parsed != null && parsed >= 0 ? parsed : null;
}

int? _readPositiveInt(Object? raw) {
  if (raw == null) return null;
  final parsed = _readInt(raw);
  return parsed != null && parsed > 0 ? parsed : null;
}
