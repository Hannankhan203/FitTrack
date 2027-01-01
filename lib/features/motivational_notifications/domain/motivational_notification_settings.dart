import 'package:flutter/foundation.dart';

final RegExp _ownerUuidRegex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
final RegExp _isoDateRegex = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

const List<int> _daysInMonth = <int>[
  31,
  28,
  31,
  30,
  31,
  30,
  31,
  31,
  30,
  31,
  30,
  31,
];

/// Normalizes and validates an authenticated owner UUID to lowercase canonical
/// form matching native Kotlin `MotivationIdentifiers.normalizeOwnerUuid`.
String? normalizeMotivationalNotificationOwner(String? raw) {
  if (raw == null) return null;
  final normalized = raw.trim().toLowerCase();
  if (!_ownerUuidRegex.hasMatch(normalized)) return null;
  return normalized;
}

/// Validates and returns an ISO `YYYY-MM-DD` local date key, or `null` if
/// malformed or not a real calendar date.
String? normalizeMotivationalNotificationDateKey(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  final match = _isoDateRegex.firstMatch(trimmed);
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  if (year < 1 || month < 1 || month > 12) return null;
  final isLeapYear = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);
  final maxDay = month == 2 && isLeapYear ? 29 : _daysInMonth[month - 1];
  if (day < 1 || day > maxDay) return null;
  return '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';
}

/// Formats a minute-of-day value (`0..1439`) as 24-hour `HH:mm`.
String formatMotivationalNotificationMinuteOfDay(int minuteOfDay) {
  final clamped = minuteOfDay.clamp(
    MotivationalNotificationSettings.minMinuteOfDay,
    MotivationalNotificationSettings.maxMinuteOfDay,
  );
  final hours = clamped ~/ 60;
  final minutes = clamped % 60;
  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}';
}

/// Validation errors matching Kotlin `MotivationalSettingsValidationError`.
enum MotivationalSettingsValidationError {
  invalidTimeWindow('invalid_time_window'),
  invalidNotificationsPerDay('invalid_notifications_per_day'),
  invalidMinSpacing('invalid_min_spacing'),
  invalidScheduleRevision('invalid_schedule_revision');

  const MotivationalSettingsValidationError(this.id);

  final String id;

  static MotivationalSettingsValidationError? fromId(Object? raw) {
    if (raw is! String) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.id == normalized) return value;
    }
    return null;
  }
}

/// Sync statuses matching Kotlin `MotivationalScheduleSyncStatus`.
enum MotivationalScheduleSyncStatus {
  scheduled('scheduled'),
  cancelled('cancelled'),
  scheduleFailed('schedule_failed');

  const MotivationalScheduleSyncStatus(this.id);

  final String id;

  static MotivationalScheduleSyncStatus? fromId(Object? raw) {
    if (raw is! String) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.id == normalized) return value;
    }
    return null;
  }
}

/// Planner reasons matching Kotlin `MotivationalPlanReason`.
enum MotivationalPlanReason {
  slotToday('slot_today'),
  nextDay('next_day'),
  noActiveOwner('no_active_owner'),
  invalidSettings('invalid_settings'),
  notificationsDisabled('notifications_disabled'),
  noValidSlotsInWindow('no_valid_slots_in_window');

  const MotivationalPlanReason(this.id);

  final String id;

  static MotivationalPlanReason? fromId(Object? raw) {
    if (raw is! String) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.id == normalized) return value;
    }
    return null;
  }
}

/// Message pillars matching Kotlin `MotivationalCategory`.
enum MotivationalCategory {
  consistency('consistency', 'Consistency'),
  workouts('workouts', 'Workouts'),
  movementAndSteps('movement_and_steps', 'Movement & Steps'),
  hydration('hydration', 'Hydration'),
  nutrition('nutrition', 'Nutrition'),
  recovery('recovery', 'Recovery'),
  healthyHabits('healthy_habits', 'Healthy Habits');

  const MotivationalCategory(this.id, this.label);

  final String id;
  final String label;

  static MotivationalCategory? fromId(Object? raw) {
    if (raw is! String) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.id == normalized) return value;
    }
    return null;
  }
}

/// OS permission statuses matching Kotlin
/// `MotivationalNotificationPermissionHelper.STATUS_*`.
enum MotivationalNotificationPermissionStatus {
  granted('granted'),
  denied('denied'),
  permanentlyDenied('permanently_denied'),
  notRequired('not_required'),
  unavailable('unavailable');

  const MotivationalNotificationPermissionStatus(this.id);

  final String id;

  static MotivationalNotificationPermissionStatus fromId(Object? raw) {
    if (raw is! String) {
      return MotivationalNotificationPermissionStatus.unavailable;
    }
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.id == normalized) return value;
    }
    return MotivationalNotificationPermissionStatus.unavailable;
  }
}

/// Android notification channel states matching Kotlin
/// `MotivationalNotificationPermissionHelper.CHANNEL_STATE_*`.
enum MotivationalNotificationChannelState {
  enabled('enabled'),
  missing('missing'),
  disabled('disabled'),
  error('error');

  const MotivationalNotificationChannelState(this.id);

  final String id;

  static MotivationalNotificationChannelState fromId(Object? raw) {
    if (raw is! String) return MotivationalNotificationChannelState.error;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.id == normalized) return value;
    }
    return MotivationalNotificationChannelState.error;
  }
}

/// Immutable per-owner configuration for Personalized Motivational
/// Notifications matching Kotlin `MotivationalNotificationSettings`.
@immutable
class MotivationalNotificationSettings {
  const MotivationalNotificationSettings({
    this.enabled = defaultEnabled,
    this.startMinuteOfDay = defaultStartMinuteOfDay,
    this.endMinuteOfDay = defaultEndMinuteOfDay,
    this.notificationsPerDay = defaultNotificationsPerDay,
    this.minSpacingMinutes = defaultMinSpacingMinutes,
    this.scheduleRevision = initialScheduleRevision,
  });

  const MotivationalNotificationSettings.defaults({
    this.enabled = defaultEnabled,
    this.scheduleRevision = initialScheduleRevision,
  }) : startMinuteOfDay = defaultStartMinuteOfDay,
       endMinuteOfDay = defaultEndMinuteOfDay,
       notificationsPerDay = defaultNotificationsPerDay,
       minSpacingMinutes = defaultMinSpacingMinutes;

  static const bool defaultEnabled = false;
  static const int defaultStartMinuteOfDay = 9 * 60; // 09:00
  static const int defaultEndMinuteOfDay = 20 * 60; // 20:00
  static const int defaultNotificationsPerDay = 3;
  static const int defaultMinSpacingMinutes = 90;

  static const int minMinuteOfDay = 0;
  static const int maxMinuteOfDay = 1439; // 23:59
  static const int minNotificationsPerDay = 1;
  static const int maxNotificationsPerDay = 12;
  static const int minSpacingLowerBound = 15;
  static const int minSpacingUpperBound = 720;
  static const int initialScheduleRevision = 1;

  final bool enabled;
  final int startMinuteOfDay;
  final int endMinuteOfDay;
  final int notificationsPerDay;
  final int minSpacingMinutes;
  final int scheduleRevision;

  bool get hasValidTimeWindow =>
      startMinuteOfDay >= minMinuteOfDay &&
      startMinuteOfDay <= maxMinuteOfDay &&
      endMinuteOfDay >= minMinuteOfDay &&
      endMinuteOfDay <= maxMinuteOfDay &&
      startMinuteOfDay < endMinuteOfDay;

  bool get hasValidMinSpacing =>
      minSpacingMinutes >= minSpacingLowerBound &&
      minSpacingMinutes <= minSpacingUpperBound;

  int get windowDurationMinutes =>
      hasValidTimeWindow ? endMinuteOfDay - startMinuteOfDay : 0;

  int get maxPossibleSlots => !hasValidTimeWindow || !hasValidMinSpacing
      ? 0
      : maxSlotsForWindow(windowDurationMinutes, minSpacingMinutes);

  int get effectiveMaxNotificationsPerDay =>
      !hasValidTimeWindow || !hasValidMinSpacing
      ? 0
      : effectiveMaxNotificationsForWindow(
          windowDurationMinutes,
          minSpacingMinutes,
        );

  int get effectiveNotificationsPerDay {
    final max = effectiveMaxNotificationsPerDay;
    if (max < minNotificationsPerDay) return 0;
    return notificationsPerDay.clamp(minNotificationsPerDay, max);
  }

  /// Maximum feasible slots inside a same-day window of
  /// [windowDurationMinutes] with [minSpacingMinutes] elapsed spacing.
  static int maxSlotsForWindow(
    int windowDurationMinutes,
    int minSpacingMinutes,
  ) {
    if (windowDurationMinutes <= 0 || minSpacingMinutes <= 0) return 0;
    return (windowDurationMinutes ~/ minSpacingMinutes) + 1;
  }

  /// Effective maximum notifications per day capped at
  /// [maxNotificationsPerDay].
  static int effectiveMaxNotificationsForWindow(
    int windowDurationMinutes,
    int minSpacingMinutes,
  ) {
    if (windowDurationMinutes <= 0 || minSpacingMinutes <= 0) return 0;
    final raw = maxSlotsForWindow(windowDurationMinutes, minSpacingMinutes);
    return raw < maxNotificationsPerDay ? raw : maxNotificationsPerDay;
  }

  /// Validates settings with rules mirroring Kotlin
  /// `MotivationalNotificationSettings.validate()`.
  List<MotivationalSettingsValidationError> validate() {
    final errors = <MotivationalSettingsValidationError>[];
    if (!hasValidTimeWindow) {
      errors.add(MotivationalSettingsValidationError.invalidTimeWindow);
    }
    final effectiveMax = hasValidTimeWindow && hasValidMinSpacing
        ? effectiveMaxNotificationsForWindow(
            endMinuteOfDay - startMinuteOfDay,
            minSpacingMinutes,
          )
        : maxNotificationsPerDay;
    if (notificationsPerDay < minNotificationsPerDay ||
        notificationsPerDay > effectiveMax) {
      errors.add(
        MotivationalSettingsValidationError.invalidNotificationsPerDay,
      );
    }
    if (!hasValidMinSpacing) {
      errors.add(MotivationalSettingsValidationError.invalidMinSpacing);
    }
    if (scheduleRevision < initialScheduleRevision) {
      errors.add(MotivationalSettingsValidationError.invalidScheduleRevision);
    }
    return List<MotivationalSettingsValidationError>.unmodifiable(errors);
  }

  bool get isValid => validate().isEmpty;

  MotivationalNotificationSettings copyWith({
    bool? enabled,
    int? startMinuteOfDay,
    int? endMinuteOfDay,
    int? notificationsPerDay,
    int? minSpacingMinutes,
    int? scheduleRevision,
  }) => MotivationalNotificationSettings(
    enabled: enabled ?? this.enabled,
    startMinuteOfDay: startMinuteOfDay ?? this.startMinuteOfDay,
    endMinuteOfDay: endMinuteOfDay ?? this.endMinuteOfDay,
    notificationsPerDay: notificationsPerDay ?? this.notificationsPerDay,
    minSpacingMinutes: minSpacingMinutes ?? this.minSpacingMinutes,
    scheduleRevision: scheduleRevision ?? this.scheduleRevision,
  );

  /// Serializes the fields accepted by native `saveSettings`.
  Map<String, Object?> toSaveArguments({required String ownerUserId}) =>
      <String, Object?>{
        'ownerUserId': ownerUserId,
        'enabled': enabled,
        'startMinuteOfDay': startMinuteOfDay,
        'endMinuteOfDay': endMinuteOfDay,
        'notificationsPerDay': notificationsPerDay,
        'minSpacingMinutes': minSpacingMinutes,
      };

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'enabled': enabled,
    'startMinuteOfDay': startMinuteOfDay,
    'endMinuteOfDay': endMinuteOfDay,
    'notificationsPerDay': notificationsPerDay,
    'minSpacingMinutes': minSpacingMinutes,
    'effectiveMaxNotificationsPerDay': effectiveMaxNotificationsPerDay,
    'scheduleRevision': scheduleRevision,
  };

  static MotivationalNotificationSettings? fromChannelMap(Object? raw) {
    final map = _asMap(raw);
    if (map == null) return null;
    final enabled = _asBool(map['enabled']);
    final startMinute = _asInt(map['startMinuteOfDay']);
    final endMinute = _asInt(map['endMinuteOfDay']);
    final count = _asInt(map['notificationsPerDay']);
    final minSpacing = _asInt(map['minSpacingMinutes']);
    final revision = _asInt(map['scheduleRevision']);
    if (enabled == null ||
        startMinute == null ||
        endMinute == null ||
        count == null) {
      return null;
    }
    return MotivationalNotificationSettings(
      enabled: enabled,
      startMinuteOfDay: startMinute,
      endMinuteOfDay: endMinute,
      notificationsPerDay: count,
      minSpacingMinutes: minSpacing ?? defaultMinSpacingMinutes,
      scheduleRevision: revision ?? initialScheduleRevision,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MotivationalNotificationSettings &&
          enabled == other.enabled &&
          startMinuteOfDay == other.startMinuteOfDay &&
          endMinuteOfDay == other.endMinuteOfDay &&
          notificationsPerDay == other.notificationsPerDay &&
          minSpacingMinutes == other.minSpacingMinutes &&
          scheduleRevision == other.scheduleRevision;

  @override
  int get hashCode => Object.hash(
    enabled,
    startMinuteOfDay,
    endMinuteOfDay,
    notificationsPerDay,
    minSpacingMinutes,
    scheduleRevision,
  );
}

/// Snapshot of Android notification permission and motivational channel state.
@immutable
class MotivationalNotificationPermissionSnapshot {
  const MotivationalNotificationPermissionSnapshot({
    required this.status,
    required this.notificationsEnabled,
    required this.channelEnabled,
    required this.channelState,
    required this.runtimePermissionGranted,
    required this.canShowNotification,
    required this.hasRequestedPermission,
    required this.notificationManagerAvailable,
    this.errorCategory,
  });

  const MotivationalNotificationPermissionSnapshot.unavailable({
    this.errorCategory,
  }) : status = MotivationalNotificationPermissionStatus.unavailable,
       notificationsEnabled = false,
       channelEnabled = false,
       channelState = MotivationalNotificationChannelState.error,
       runtimePermissionGranted = false,
       canShowNotification = false,
       hasRequestedPermission = false,
       notificationManagerAvailable = false;

  final MotivationalNotificationPermissionStatus status;
  final bool notificationsEnabled;
  final bool channelEnabled;
  final MotivationalNotificationChannelState channelState;
  final bool runtimePermissionGranted;
  final bool canShowNotification;
  final bool hasRequestedPermission;
  final bool notificationManagerAvailable;
  final String? errorCategory;

  bool get isGranted =>
      canShowNotification &&
      (status == MotivationalNotificationPermissionStatus.granted ||
          status == MotivationalNotificationPermissionStatus.notRequired);

  bool get isPermanentlyDenied =>
      status == MotivationalNotificationPermissionStatus.permanentlyDenied;

  MotivationalNotificationPermissionSnapshot copyWith({
    MotivationalNotificationPermissionStatus? status,
    bool? notificationsEnabled,
    bool? channelEnabled,
    MotivationalNotificationChannelState? channelState,
    bool? runtimePermissionGranted,
    bool? canShowNotification,
    bool? hasRequestedPermission,
    bool? notificationManagerAvailable,
    String? errorCategory,
    bool clearErrorCategory = false,
  }) => MotivationalNotificationPermissionSnapshot(
    status: status ?? this.status,
    notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
    channelEnabled: channelEnabled ?? this.channelEnabled,
    channelState: channelState ?? this.channelState,
    runtimePermissionGranted:
        runtimePermissionGranted ?? this.runtimePermissionGranted,
    canShowNotification: canShowNotification ?? this.canShowNotification,
    hasRequestedPermission:
        hasRequestedPermission ?? this.hasRequestedPermission,
    notificationManagerAvailable:
        notificationManagerAvailable ?? this.notificationManagerAvailable,
    errorCategory: clearErrorCategory
        ? null
        : (errorCategory ?? this.errorCategory),
  );

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'status': status.id,
    'notificationsEnabled': notificationsEnabled,
    'channelEnabled': channelEnabled,
    'channelState': channelState.id,
    'runtimePermissionGranted': runtimePermissionGranted,
    'canShowNotification': canShowNotification,
    'hasRequestedPermission': hasRequestedPermission,
    'notificationManagerAvailable': notificationManagerAvailable,
    'errorCategory': errorCategory,
  };

  static MotivationalNotificationPermissionSnapshot? fromChannelMap(
    Object? raw,
  ) {
    final map = _asMap(raw);
    if (map == null) return null;
    final statusRaw = map['status'];
    if (statusRaw is! String) return null;
    final notificationsEnabled = _asBool(map['notificationsEnabled']);
    final channelEnabled = _asBool(map['channelEnabled']);
    final runtimeGranted = _asBool(map['runtimePermissionGranted']);
    final canShow = _asBool(map['canShowNotification']);
    if (notificationsEnabled == null ||
        channelEnabled == null ||
        runtimeGranted == null ||
        canShow == null) {
      return null;
    }
    final channelState = map.containsKey('channelState')
        ? MotivationalNotificationChannelState.fromId(map['channelState'])
        : (channelEnabled
              ? MotivationalNotificationChannelState.enabled
              : MotivationalNotificationChannelState.disabled);
    return MotivationalNotificationPermissionSnapshot(
      status: MotivationalNotificationPermissionStatus.fromId(statusRaw),
      notificationsEnabled: notificationsEnabled,
      channelEnabled: channelEnabled,
      channelState: channelState,
      runtimePermissionGranted: runtimeGranted,
      canShowNotification: canShow,
      hasRequestedPermission: _asBool(map['hasRequestedPermission']) ?? true,
      notificationManagerAvailable:
          _asBool(map['notificationManagerAvailable']) ?? true,
      errorCategory: _asNonEmptyString(map['errorCategory']),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MotivationalNotificationPermissionSnapshot &&
          status == other.status &&
          notificationsEnabled == other.notificationsEnabled &&
          channelEnabled == other.channelEnabled &&
          channelState == other.channelState &&
          runtimePermissionGranted == other.runtimePermissionGranted &&
          canShowNotification == other.canShowNotification &&
          hasRequestedPermission == other.hasRequestedPermission &&
          notificationManagerAvailable == other.notificationManagerAvailable &&
          errorCategory == other.errorCategory;

  @override
  int get hashCode => Object.hash(
    status,
    notificationsEnabled,
    channelEnabled,
    channelState,
    runtimePermissionGranted,
    canShowNotification,
    hasRequestedPermission,
    notificationManagerAvailable,
    errorCategory,
  );
}

/// Persisted runtime snapshot exposed by native
/// `MotivationalNotificationChannelHandler.buildStateMap`.
@immutable
class MotivationalNotificationRuntimeState {
  const MotivationalNotificationRuntimeState({
    this.lastFiredDateKey,
    this.lastFiredSlotEpochMs,
    this.nextPlannedTriggerEpochMs,
    this.lastScheduledRevision,
    this.dailySlotsDateKey,
    this.dailySlotsEpochMs = const <int>[],
    this.recentMessageIds = const <String>[],
    this.lastDeliveredCategory,
    this.lastDeliveredDateKey,
  });

  const MotivationalNotificationRuntimeState.empty()
    : lastFiredDateKey = null,
      lastFiredSlotEpochMs = null,
      nextPlannedTriggerEpochMs = null,
      lastScheduledRevision = null,
      dailySlotsDateKey = null,
      dailySlotsEpochMs = const <int>[],
      recentMessageIds = const <String>[],
      lastDeliveredCategory = null,
      lastDeliveredDateKey = null;

  final String? lastFiredDateKey;
  final int? lastFiredSlotEpochMs;
  final int? nextPlannedTriggerEpochMs;
  final int? lastScheduledRevision;
  final String? dailySlotsDateKey;
  final List<int> dailySlotsEpochMs;
  final List<String> recentMessageIds;
  final MotivationalCategory? lastDeliveredCategory;
  final String? lastDeliveredDateKey;

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'lastFiredDateKey': lastFiredDateKey,
    'lastFiredSlotEpochMs': lastFiredSlotEpochMs,
    'nextPlannedTriggerEpochMs': nextPlannedTriggerEpochMs,
    'lastScheduledRevision': lastScheduledRevision,
    'dailySlotsDateKey': dailySlotsDateKey,
    'dailySlotsEpochMs': dailySlotsEpochMs,
    'recentMessageIds': recentMessageIds,
    'lastDeliveredCategory': lastDeliveredCategory?.id,
    'lastDeliveredDateKey': lastDeliveredDateKey,
  };

  static MotivationalNotificationRuntimeState fromChannelMap(Object? raw) {
    final map = _asMap(raw);
    if (map == null) return const MotivationalNotificationRuntimeState.empty();
    return MotivationalNotificationRuntimeState(
      lastFiredDateKey: normalizeMotivationalNotificationDateKey(
        _asNonEmptyString(map['lastFiredDateKey']),
      ),
      lastFiredSlotEpochMs: _asInt(map['lastFiredSlotEpochMs']),
      nextPlannedTriggerEpochMs: _asInt(map['nextPlannedTriggerEpochMs']),
      lastScheduledRevision: _asInt(map['lastScheduledRevision']),
      dailySlotsDateKey: normalizeMotivationalNotificationDateKey(
        _asNonEmptyString(map['dailySlotsDateKey']),
      ),
      dailySlotsEpochMs: List<int>.unmodifiable(
        _asIntList(map['dailySlotsEpochMs']),
      ),
      recentMessageIds: List<String>.unmodifiable(
        _asStringList(map['recentMessageIds']),
      ),
      lastDeliveredCategory: MotivationalCategory.fromId(
        map['lastDeliveredCategory'],
      ),
      lastDeliveredDateKey: normalizeMotivationalNotificationDateKey(
        _asNonEmptyString(map['lastDeliveredDateKey']),
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MotivationalNotificationRuntimeState &&
          lastFiredDateKey == other.lastFiredDateKey &&
          lastFiredSlotEpochMs == other.lastFiredSlotEpochMs &&
          nextPlannedTriggerEpochMs == other.nextPlannedTriggerEpochMs &&
          lastScheduledRevision == other.lastScheduledRevision &&
          dailySlotsDateKey == other.dailySlotsDateKey &&
          listEquals(dailySlotsEpochMs, other.dailySlotsEpochMs) &&
          listEquals(recentMessageIds, other.recentMessageIds) &&
          lastDeliveredCategory == other.lastDeliveredCategory &&
          lastDeliveredDateKey == other.lastDeliveredDateKey;

  @override
  int get hashCode => Object.hash(
    lastFiredDateKey,
    lastFiredSlotEpochMs,
    nextPlannedTriggerEpochMs,
    lastScheduledRevision,
    dailySlotsDateKey,
    Object.hashAll(dailySlotsEpochMs),
    Object.hashAll(recentMessageIds),
    lastDeliveredCategory,
    lastDeliveredDateKey,
  );
}

/// Complete state payload returned by native
/// `MotivationalNotificationChannelHandler`.
@immutable
class MotivationalNotificationState {
  const MotivationalNotificationState({
    required this.ok,
    required this.isSchemaSupported,
    required this.hasActiveOwner,
    this.activeOwnerUserId,
    this.scheduleStatus,
    this.hasPendingAlarm = false,
    this.planReason,
    this.nextTriggerEpochMs,
    this.nextTriggerDateKey,
    this.settings,
    this.runtimeState = const MotivationalNotificationRuntimeState.empty(),
    this.permission =
        const MotivationalNotificationPermissionSnapshot.unavailable(),
    this.errorCategory,
  });

  final bool ok;
  final bool isSchemaSupported;
  final bool hasActiveOwner;
  final String? activeOwnerUserId;
  final MotivationalScheduleSyncStatus? scheduleStatus;
  final bool hasPendingAlarm;
  final MotivationalPlanReason? planReason;
  final int? nextTriggerEpochMs;
  final String? nextTriggerDateKey;
  final MotivationalNotificationSettings? settings;
  final MotivationalNotificationRuntimeState runtimeState;
  final MotivationalNotificationPermissionSnapshot permission;
  final String? errorCategory;

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'ok': ok,
    'isSchemaSupported': isSchemaSupported,
    'hasActiveOwner': hasActiveOwner,
    'activeOwnerUserId': activeOwnerUserId,
    'scheduleStatus': scheduleStatus?.id,
    'hasPendingAlarm': hasPendingAlarm,
    'planReason': planReason?.id,
    'nextTriggerEpochMs': nextTriggerEpochMs,
    'nextTriggerDateKey': nextTriggerDateKey,
    'settings': settings?.toChannelMap(),
    'runtimeState': runtimeState.toChannelMap(),
    'permission': permission.toChannelMap(),
    'errorCategory': errorCategory,
  };

  static MotivationalNotificationState? fromChannelMap(Object? raw) {
    final map = _asMap(raw);
    if (map == null) return null;
    final hasActiveOwner = _asBool(map['hasActiveOwner']);
    final isSchemaSupported = _asBool(map['isSchemaSupported']);
    if (hasActiveOwner == null || isSchemaSupported == null) return null;
    return MotivationalNotificationState(
      ok: _asBool(map['ok']) ?? true,
      isSchemaSupported: isSchemaSupported,
      hasActiveOwner: hasActiveOwner,
      activeOwnerUserId: normalizeMotivationalNotificationOwner(
        _asNonEmptyString(map['activeOwnerUserId']),
      ),
      scheduleStatus: MotivationalScheduleSyncStatus.fromId(
        map['scheduleStatus'],
      ),
      hasPendingAlarm: _asBool(map['hasPendingAlarm']) ?? false,
      planReason: MotivationalPlanReason.fromId(map['planReason']),
      nextTriggerEpochMs: _asInt(map['nextTriggerEpochMs']),
      nextTriggerDateKey: normalizeMotivationalNotificationDateKey(
        _asNonEmptyString(map['nextTriggerDateKey']),
      ),
      settings: map['settings'] == null
          ? null
          : MotivationalNotificationSettings.fromChannelMap(map['settings']),
      runtimeState: MotivationalNotificationRuntimeState.fromChannelMap(
        map['runtimeState'],
      ),
      permission:
          MotivationalNotificationPermissionSnapshot.fromChannelMap(
            map['permission'],
          ) ??
          const MotivationalNotificationPermissionSnapshot.unavailable(),
      errorCategory: _asNonEmptyString(map['errorCategory']),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MotivationalNotificationState &&
          ok == other.ok &&
          isSchemaSupported == other.isSchemaSupported &&
          hasActiveOwner == other.hasActiveOwner &&
          activeOwnerUserId == other.activeOwnerUserId &&
          scheduleStatus == other.scheduleStatus &&
          hasPendingAlarm == other.hasPendingAlarm &&
          planReason == other.planReason &&
          nextTriggerEpochMs == other.nextTriggerEpochMs &&
          nextTriggerDateKey == other.nextTriggerDateKey &&
          settings == other.settings &&
          runtimeState == other.runtimeState &&
          permission == other.permission &&
          errorCategory == other.errorCategory;

  @override
  int get hashCode => Object.hash(
    ok,
    isSchemaSupported,
    hasActiveOwner,
    activeOwnerUserId,
    scheduleStatus,
    hasPendingAlarm,
    planReason,
    nextTriggerEpochMs,
    nextTriggerDateKey,
    settings,
    runtimeState,
    permission,
    errorCategory,
  );
}

/// Destination payload emitted when a user taps a motivational notification.
@immutable
class MotivationalNotificationDestination {
  const MotivationalNotificationDestination({required this.destination});

  static const String destinationMotivation = 'motivation';

  final String destination;

  bool get isMotivation => destination == destinationMotivation;

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'destination': destination,
  };

  static MotivationalNotificationDestination? fromChannelValue(Object? raw) {
    String? candidate;
    if (raw is String) {
      candidate = raw.trim();
    } else {
      final map = _asMap(raw);
      candidate = _asNonEmptyString(map?['destination']);
    }
    if (candidate != destinationMotivation) return null;
    return MotivationalNotificationDestination(destination: candidate!);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MotivationalNotificationDestination &&
          destination == other.destination;

  @override
  int get hashCode => destination.hashCode;
}

Map<Object?, Object?>? _asMap(Object? raw) {
  if (raw is Map<Object?, Object?>) return raw;
  return null;
}

bool? _asBool(Object? raw) => raw is bool ? raw : null;

int? _asInt(Object? raw) => raw is int ? raw : null;

String? _asNonEmptyString(Object? raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  return trimmed.isEmpty ? null : trimmed;
}

List<int> _asIntList(Object? raw) {
  if (raw is! List<Object?>) return const <int>[];
  final values = <int>[];
  for (final item in raw) {
    if (item is int) values.add(item);
  }
  return values;
}

List<String> _asStringList(Object? raw) {
  if (raw is! List<Object?>) return const <String>[];
  final values = <String>[];
  for (final item in raw) {
    if (item is String && item.trim().isNotEmpty) {
      values.add(item.trim());
    }
  }
  return values;
}
