import 'package:flutter/foundation.dart';

import 'meal_entry.dart';

/// Canonical UUID normalization aligned with native Android
/// `NutritionIdentifiers.normalizeOwnerUuid`.
final RegExp _nutritionReminderUuidRegex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

final RegExp _nutritionReminderIsoDateRegex = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})$',
);

/// Normalizes and validates an owner UUID for reminder account isolation,
/// returning a lowercase canonical UUID or `null` when invalid or blank.
String? normalizeNutritionReminderOwner(String? ownerUserId) {
  if (ownerUserId == null) return null;
  final candidate = ownerUserId.trim().toLowerCase();
  if (candidate.isEmpty) return null;
  return _nutritionReminderUuidRegex.hasMatch(candidate) ? candidate : null;
}

/// Safely parses a [MealType] identifier from a native payload without throwing.
MealType? tryParseNutritionMealType(Object? raw) {
  if (raw is! String) return null;
  final normalized = raw.trim().toLowerCase();
  for (final meal in MealType.values) {
    if (meal.id == normalized) return meal;
  }
  return null;
}

/// Normalizes and validates an ISO-8601 calendar date key (`yyyy-MM-dd`),
/// rejecting out-of-range calendar dates such as `2026-02-30`.
String? normalizeNutritionReminderIsoDate(String? rawDate) {
  if (rawDate == null) return null;
  final candidate = rawDate.trim();
  final match = _nutritionReminderIsoDateRegex.firstMatch(candidate);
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

/// Formats a local minute-of-day (`0..1439`) as zero-padded `HH:mm`.
String formatNutritionMinuteOfDay(int minuteOfDay) {
  final clamped = minuteOfDay.clamp(
    NutritionReminderSettings.minMinuteOfDay,
    NutritionReminderSettings.maxMinuteOfDay,
  );
  final hour = (clamped ~/ 60).toString().padLeft(2, '0');
  final minute = (clamped % 60).toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Approved inclusive wall-clock time window and default reminder time for a
/// single [MealType], matching Android `NutritionMealTimeWindow`.
@immutable
final class NutritionMealTimeWindow {
  const NutritionMealTimeWindow({
    required this.minMinuteOfDay,
    required this.maxMinuteOfDay,
    required this.defaultMinuteOfDay,
    this.stepMinutes = NutritionReminderSettings.timeIncrementMinutes,
  }) : assert(minMinuteOfDay >= NutritionReminderSettings.minMinuteOfDay),
       assert(maxMinuteOfDay <= NutritionReminderSettings.maxMinuteOfDay),
       assert(minMinuteOfDay <= maxMinuteOfDay),
       assert(stepMinutes > 0),
       assert(minMinuteOfDay % stepMinutes == 0),
       assert(maxMinuteOfDay % stepMinutes == 0),
       assert(defaultMinuteOfDay >= minMinuteOfDay),
       assert(defaultMinuteOfDay <= maxMinuteOfDay),
       assert(defaultMinuteOfDay % stepMinutes == 0);

  /// Centralized approved meal reminder windows and defaults.
  static const Map<MealType, NutritionMealTimeWindow> windows =
      <MealType, NutritionMealTimeWindow>{
        MealType.breakfast: NutritionMealTimeWindow(
          minMinuteOfDay: 5 * 60, // 05:00
          maxMinuteOfDay: 11 * 60, // 11:00
          defaultMinuteOfDay: 8 * 60, // 08:00
        ),
        MealType.lunch: NutritionMealTimeWindow(
          minMinuteOfDay: 11 * 60, // 11:00
          maxMinuteOfDay: 15 * 60, // 15:00
          defaultMinuteOfDay: 12 * 60 + 30, // 12:30
        ),
        MealType.dinner: NutritionMealTimeWindow(
          minMinuteOfDay: 17 * 60, // 17:00
          maxMinuteOfDay: 23 * 60, // 23:00
          defaultMinuteOfDay: 19 * 60, // 19:00
        ),
        MealType.snacks: NutritionMealTimeWindow(
          minMinuteOfDay: 14 * 60, // 14:00
          maxMinuteOfDay: 19 * 60, // 19:00
          defaultMinuteOfDay: 16 * 60 + 30, // 16:30
        ),
      };

  static NutritionMealTimeWindow forMeal(MealType mealType) =>
      windows[mealType]!;

  final int minMinuteOfDay;
  final int maxMinuteOfDay;
  final int defaultMinuteOfDay;
  final int stepMinutes;

  bool isValidMinute(int minuteOfDay) =>
      minuteOfDay >= minMinuteOfDay &&
      minuteOfDay <= maxMinuteOfDay &&
      minuteOfDay % stepMinutes == 0;

  /// All valid selectable minute-of-day options within this inclusive window.
  List<int> get allowedMinutes => List<int>.unmodifiable(<int>[
    for (var m = minMinuteOfDay; m <= maxMinuteOfDay; m += stepMinutes) m,
  ]);
}

/// Validation failure reasons matching Kotlin `NutritionSettingsValidationError`.
enum NutritionReminderValidationError {
  invalidMealType('invalid_meal_type'),
  invalidMinuteOfDay('invalid_minute_of_day'),
  timeOutsideWindow('time_outside_window'),
  timeInvalidIncrement('time_invalid_increment'),
  invalidScheduleRevision('invalid_schedule_revision'),
  invalidOwner('invalid_owner');

  const NutritionReminderValidationError(this.id);

  final String id;

  static NutritionReminderValidationError? fromId(Object? value) {
    if (value is! String) return null;
    for (final error in values) {
      if (error.id == value) return error;
    }
    return null;
  }
}

final class NutritionReminderValidationException implements Exception {
  const NutritionReminderValidationException(
    this.error,
    this.message, {
    this.mealType,
  });

  final NutritionReminderValidationError error;
  final String message;
  final MealType? mealType;

  @override
  String toString() =>
      'NutritionReminderValidationException(${error.id}, meal: ${mealType?.id}): $message';
}

/// Per-meal reminder preference independent of the master switch.
@immutable
final class NutritionMealReminderConfig {
  NutritionMealReminderConfig({
    required this.mealType,
    this.enabled = NutritionReminderSettings.defaultMealEnabled,
    int? minuteOfDay,
  }) : minuteOfDay =
           minuteOfDay ??
           NutritionMealTimeWindow.forMeal(mealType).defaultMinuteOfDay {
    final error = validate(mealType: mealType, minuteOfDay: this.minuteOfDay);
    if (error != null) {
      throw NutritionReminderValidationException(
        error,
        messageForError(error, mealType: mealType),
        mealType: mealType,
      );
    }
  }

  const NutritionMealReminderConfig._validated({
    required this.mealType,
    required this.enabled,
    required this.minuteOfDay,
  });

  factory NutritionMealReminderConfig.defaultFor(MealType mealType) =>
      NutritionMealReminderConfig._validated(
        mealType: mealType,
        enabled: NutritionReminderSettings.defaultMealEnabled,
        minuteOfDay: NutritionMealTimeWindow.forMeal(
          mealType,
        ).defaultMinuteOfDay,
      );

  final MealType mealType;
  final bool enabled;
  final int minuteOfDay;

  NutritionMealTimeWindow get window =>
      NutritionMealTimeWindow.forMeal(mealType);

  int get hour => minuteOfDay ~/ 60;
  int get minute => minuteOfDay % 60;

  static NutritionReminderValidationError? validate({
    required MealType mealType,
    required int minuteOfDay,
  }) {
    if (minuteOfDay < NutritionReminderSettings.minMinuteOfDay ||
        minuteOfDay > NutritionReminderSettings.maxMinuteOfDay) {
      return NutritionReminderValidationError.invalidMinuteOfDay;
    }
    final window = NutritionMealTimeWindow.forMeal(mealType);
    if (minuteOfDay < window.minMinuteOfDay ||
        minuteOfDay > window.maxMinuteOfDay) {
      return NutritionReminderValidationError.timeOutsideWindow;
    }
    if (minuteOfDay % window.stepMinutes != 0) {
      return NutritionReminderValidationError.timeInvalidIncrement;
    }
    return null;
  }

  static String messageForError(
    NutritionReminderValidationError error, {
    MealType? mealType,
  }) {
    final label = mealType?.label ?? 'Meal';
    final window = mealType == null
        ? null
        : NutritionMealTimeWindow.forMeal(mealType);
    return switch (error) {
      NutritionReminderValidationError.invalidMealType =>
        'Unknown meal type.',
      NutritionReminderValidationError.invalidMinuteOfDay =>
        '$label reminder time must be between 00:00 and 23:59.',
      NutritionReminderValidationError.timeOutsideWindow =>
        window == null
            ? '$label reminder time is outside the allowed window.'
            : '$label reminder time must be between ${formatNutritionMinuteOfDay(window.minMinuteOfDay)} and ${formatNutritionMinuteOfDay(window.maxMinuteOfDay)}.',
      NutritionReminderValidationError.timeInvalidIncrement =>
        '$label reminder time must be on a ${NutritionReminderSettings.timeIncrementMinutes}-minute increment.',
      NutritionReminderValidationError.invalidScheduleRevision =>
        'Schedule revision must be at least ${NutritionReminderSettings.initialScheduleRevision}.',
      NutritionReminderValidationError.invalidOwner =>
        'A valid signed-in user identifier is required.',
    };
  }

  NutritionMealReminderConfig copyWith({bool? enabled, int? minuteOfDay}) =>
      NutritionMealReminderConfig(
        mealType: mealType,
        enabled: enabled ?? this.enabled,
        minuteOfDay: minuteOfDay ?? this.minuteOfDay,
      );

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'enabled': enabled,
    'minuteOfDay': minuteOfDay,
  };

  static NutritionMealReminderConfig? fromChannelMap(
    MealType mealType,
    Map<Object?, Object?> map,
  ) {
    final enabled = map['enabled'];
    final minuteOfDay = _readInt(map['minuteOfDay']);
    if (enabled is! bool || minuteOfDay == null) {
      return null;
    }
    if (validate(mealType: mealType, minuteOfDay: minuteOfDay) != null) {
      return null;
    }
    return NutritionMealReminderConfig._validated(
      mealType: mealType,
      enabled: enabled,
      minuteOfDay: minuteOfDay,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NutritionMealReminderConfig &&
          other.mealType == mealType &&
          other.enabled == enabled &&
          other.minuteOfDay == minuteOfDay;

  @override
  int get hashCode => Object.hash(mealType, enabled, minuteOfDay);
}

/// Validated per-owner Nutrition Meal Reminder configuration matching Android
/// `NutritionReminderSettings`.
///
/// The [masterEnabled] switch governs whether alarms are active without erasing
/// individual meal preferences. Native SharedPreferences remain authoritative.
@immutable
final class NutritionReminderSettings {
  NutritionReminderSettings({
    this.masterEnabled = defaultMasterEnabled,
    NutritionMealReminderConfig? breakfast,
    NutritionMealReminderConfig? lunch,
    NutritionMealReminderConfig? dinner,
    NutritionMealReminderConfig? snacks,
    this.scheduleRevision = initialScheduleRevision,
  }) : breakfast =
           breakfast ??
           NutritionMealReminderConfig.defaultFor(MealType.breakfast),
       lunch =
           lunch ?? NutritionMealReminderConfig.defaultFor(MealType.lunch),
       dinner =
           dinner ?? NutritionMealReminderConfig.defaultFor(MealType.dinner),
       snacks =
           snacks ?? NutritionMealReminderConfig.defaultFor(MealType.snacks) {
    if (this.breakfast.mealType != MealType.breakfast ||
        this.lunch.mealType != MealType.lunch ||
        this.dinner.mealType != MealType.dinner ||
        this.snacks.mealType != MealType.snacks) {
      throw const NutritionReminderValidationException(
        NutritionReminderValidationError.invalidMealType,
        'Each meal reminder config must match its assigned meal slot.',
      );
    }
    if (scheduleRevision < initialScheduleRevision) {
      throw NutritionReminderValidationException(
        NutritionReminderValidationError.invalidScheduleRevision,
        NutritionMealReminderConfig.messageForError(
          NutritionReminderValidationError.invalidScheduleRevision,
        ),
      );
    }
  }

  const NutritionReminderSettings._validated({
    required this.masterEnabled,
    required this.breakfast,
    required this.lunch,
    required this.dinner,
    required this.snacks,
    required this.scheduleRevision,
  });

  factory NutritionReminderSettings.defaults({
    bool masterEnabled = defaultMasterEnabled,
    int scheduleRevision = initialScheduleRevision,
  }) => NutritionReminderSettings._validated(
    masterEnabled: masterEnabled,
    breakfast: NutritionMealReminderConfig.defaultFor(MealType.breakfast),
    lunch: NutritionMealReminderConfig.defaultFor(MealType.lunch),
    dinner: NutritionMealReminderConfig.defaultFor(MealType.dinner),
    snacks: NutritionMealReminderConfig.defaultFor(MealType.snacks),
    scheduleRevision: scheduleRevision >= initialScheduleRevision
        ? scheduleRevision
        : initialScheduleRevision,
  );

  static const int minMinuteOfDay = 0;
  static const int maxMinuteOfDay = 1439;
  static const int timeIncrementMinutes = 15;

  static const bool defaultMasterEnabled = false;
  static const bool defaultMealEnabled = true;
  static const int initialScheduleRevision = 1;

  final bool masterEnabled;
  final NutritionMealReminderConfig breakfast;
  final NutritionMealReminderConfig lunch;
  final NutritionMealReminderConfig dinner;
  final NutritionMealReminderConfig snacks;
  final int scheduleRevision;

  NutritionMealReminderConfig configFor(MealType mealType) =>
      switch (mealType) {
        MealType.breakfast => breakfast,
        MealType.lunch => lunch,
        MealType.dinner => dinner,
        MealType.snacks => snacks,
      };

  List<NutritionMealReminderConfig> get allMealConfigs =>
      List<NutritionMealReminderConfig>.unmodifiable(
        <NutritionMealReminderConfig>[breakfast, lunch, dinner, snacks],
      );

  bool isMealActive(MealType mealType) =>
      masterEnabled && configFor(mealType).enabled;

  List<NutritionMealReminderConfig> get activeMeals => masterEnabled
      ? List<NutritionMealReminderConfig>.unmodifiable(
          allMealConfigs.where((config) => config.enabled),
        )
      : const <NutritionMealReminderConfig>[];

  NutritionReminderSettings withMealConfig(
    NutritionMealReminderConfig config,
  ) => switch (config.mealType) {
    MealType.breakfast => copyWith(breakfast: config),
    MealType.lunch => copyWith(lunch: config),
    MealType.dinner => copyWith(dinner: config),
    MealType.snacks => copyWith(snacks: config),
  };

  NutritionReminderSettings copyWith({
    bool? masterEnabled,
    NutritionMealReminderConfig? breakfast,
    NutritionMealReminderConfig? lunch,
    NutritionMealReminderConfig? dinner,
    NutritionMealReminderConfig? snacks,
    int? scheduleRevision,
  }) => NutritionReminderSettings(
    masterEnabled: masterEnabled ?? this.masterEnabled,
    breakfast: breakfast ?? this.breakfast,
    lunch: lunch ?? this.lunch,
    dinner: dinner ?? this.dinner,
    snacks: snacks ?? this.snacks,
    scheduleRevision: scheduleRevision ?? this.scheduleRevision,
  );

  /// Serializes into the argument map expected by native `saveSettings`.
  Map<String, Object?> toSaveChannelMap(String ownerUserId) {
    final normalizedOwner = normalizeNutritionReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      throw NutritionReminderValidationException(
        NutritionReminderValidationError.invalidOwner,
        NutritionMealReminderConfig.messageForError(
          NutritionReminderValidationError.invalidOwner,
        ),
      );
    }
    return <String, Object?>{
      'ownerUserId': normalizedOwner,
      'masterEnabled': masterEnabled,
      'meals': <String, Object?>{
        for (final config in allMealConfigs)
          config.mealType.id: config.toChannelMap(),
      },
    };
  }

  /// Parses settings from a native state response map, returning `null` when
  /// any required field is missing, malformed, or outside approved bounds.
  static NutritionReminderSettings? fromChannelMap(Map<Object?, Object?> map) {
    final masterEnabled = map['masterEnabled'];
    final scheduleRevision = _readInt(map['scheduleRevision']);
    final rawMeals = map['meals'];
    if (masterEnabled is! bool ||
        scheduleRevision == null ||
        scheduleRevision < initialScheduleRevision ||
        rawMeals is! Map<Object?, Object?>) {
      return null;
    }

    final parsed = <MealType, NutritionMealReminderConfig>{};
    for (final meal in MealType.values) {
      final rawConfig = rawMeals[meal.id];
      if (rawConfig is! Map<Object?, Object?>) return null;
      final config = NutritionMealReminderConfig.fromChannelMap(
        meal,
        rawConfig,
      );
      if (config == null) return null;
      parsed[meal] = config;
    }

    return NutritionReminderSettings._validated(
      masterEnabled: masterEnabled,
      breakfast: parsed[MealType.breakfast]!,
      lunch: parsed[MealType.lunch]!,
      dinner: parsed[MealType.dinner]!,
      snacks: parsed[MealType.snacks]!,
      scheduleRevision: scheduleRevision,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NutritionReminderSettings &&
          other.masterEnabled == masterEnabled &&
          other.breakfast == breakfast &&
          other.lunch == lunch &&
          other.dinner == dinner &&
          other.snacks == snacks &&
          other.scheduleRevision == scheduleRevision;

  @override
  int get hashCode => Object.hash(
    masterEnabled,
    breakfast,
    lunch,
    dinner,
    snacks,
    scheduleRevision,
  );
}

/// Platform-independent OS notification permission status for meal reminders.
enum NutritionNotificationPermissionStatus {
  granted('granted'),
  notRequired('not_required'),
  denied('denied'),
  permanentlyDenied('permanently_denied'),
  unavailable('unavailable');

  const NutritionNotificationPermissionStatus(this.id);

  final String id;

  bool get canDisplay =>
      this == NutritionNotificationPermissionStatus.granted ||
      this == NutritionNotificationPermissionStatus.notRequired;

  static NutritionNotificationPermissionStatus fromId(Object? value) {
    if (value is! String) {
      return NutritionNotificationPermissionStatus.unavailable;
    }
    for (final status in values) {
      if (status.id == value &&
          status != NutritionNotificationPermissionStatus.unavailable) {
        return status;
      }
    }
    return NutritionNotificationPermissionStatus.unavailable;
  }
}

/// Android notification channel state matching native `NutritionChannelState`.
enum NutritionChannelState {
  enabled('enabled'),
  missing('missing'),
  disabled('disabled'),
  error('error');

  const NutritionChannelState(this.id);

  final String id;

  static NutritionChannelState? fromId(Object? value) {
    if (value is! String) return null;
    for (final state in values) {
      if (state.id == value) return state;
    }
    return null;
  }
}

/// User-facing notification permission and channel state for the upcoming
/// Meal Reminders Settings UI.
enum NutritionPermissionUiState {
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

/// Typed permission snapshot returned by native
/// `NutritionNotificationPermissionHelper`.
@immutable
final class NutritionNotificationPermissionSnapshot {
  const NutritionNotificationPermissionSnapshot({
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

  const NutritionNotificationPermissionSnapshot.unavailable({this.errorCode})
    : status = NutritionNotificationPermissionStatus.unavailable,
      notificationsEnabled = false,
      channelEnabled = false,
      runtimePermissionGranted = false,
      canShowNotification = false,
      hasRequestedPermission = null,
      channelState = null,
      notificationManagerAvailable = false,
      errorCategory = null;

  final NutritionNotificationPermissionStatus status;
  final bool notificationsEnabled;
  final bool channelEnabled;
  final bool runtimePermissionGranted;
  final bool canShowNotification;
  final bool? hasRequestedPermission;
  final NutritionChannelState? channelState;
  final bool notificationManagerAvailable;
  final String? errorCategory;
  final String? errorCode;

  NutritionChannelState get effectiveChannelState =>
      channelState ??
      (channelEnabled
          ? NutritionChannelState.enabled
          : NutritionChannelState.disabled);

  NutritionPermissionUiState get uiState {
    if (status == NutritionNotificationPermissionStatus.unavailable) {
      return NutritionPermissionUiState.unavailable;
    }
    if (!notificationManagerAvailable) {
      return NutritionPermissionUiState.channelError;
    }
    final resolvedChannel = effectiveChannelState;
    if (!notificationsEnabled) {
      return NutritionPermissionUiState.notificationsDisabled;
    }
    if (resolvedChannel == NutritionChannelState.missing) {
      return NutritionPermissionUiState.channelMissing;
    }
    if (resolvedChannel == NutritionChannelState.error) {
      return NutritionPermissionUiState.channelError;
    }
    if (!channelEnabled || resolvedChannel == NutritionChannelState.disabled) {
      return NutritionPermissionUiState.channelBlocked;
    }
    if (canShowNotification) {
      return NutritionPermissionUiState.granted;
    }
    if (status == NutritionNotificationPermissionStatus.permanentlyDenied) {
      return NutritionPermissionUiState.permanentlyDenied;
    }
    if (hasRequestedPermission == false) {
      return NutritionPermissionUiState.notYetRequested;
    }
    return NutritionPermissionUiState.denied;
  }

  /// Parses the native permission snapshot map, failing closed to
  /// [NutritionNotificationPermissionSnapshot.unavailable] on missing or
  /// malformed fields and downgrading contradictory `granted` responses.
  factory NutritionNotificationPermissionSnapshot.fromChannelMap(
    Map<Object?, Object?> map,
  ) {
    final parsedStatus = NutritionNotificationPermissionStatus.fromId(
      map['status'],
    );
    final notificationsEnabled = map['notificationsEnabled'];
    final channelEnabled = map['channelEnabled'];
    final runtimePermissionGranted = map['runtimePermissionGranted'];
    final canShowFlag = map['canShowNotification'];
    final rawHasRequested = map['hasRequestedPermission'];
    final parsedChannelState = NutritionChannelState.fromId(
      map['channelState'],
    );
    final rawManagerAvailable = map['notificationManagerAvailable'];
    final rawErrorCategory = map['errorCategory'];

    if (parsedStatus == NutritionNotificationPermissionStatus.unavailable ||
        notificationsEnabled is! bool ||
        channelEnabled is! bool ||
        runtimePermissionGranted is! bool ||
        canShowFlag is! bool) {
      return const NutritionNotificationPermissionSnapshot.unavailable();
    }

    final errorCategory = rawErrorCategory is String &&
            rawErrorCategory.trim().isNotEmpty
        ? rawErrorCategory.trim()
        : null;
    final managerAvailable = rawManagerAvailable is bool
        ? rawManagerAvailable
        : errorCategory != 'notification_manager_unavailable';
    final resolvedChannelState =
        parsedChannelState ??
        switch (errorCategory) {
          'channel_missing' => NutritionChannelState.missing,
          'channel_disabled' => NutritionChannelState.disabled,
          'channel_check_failed' ||
          'notification_manager_unavailable' => NutritionChannelState.error,
          _ =>
            channelEnabled
                ? NutritionChannelState.enabled
                : NutritionChannelState.disabled,
        };
    final effectiveChannelEnabled =
        channelEnabled &&
        managerAvailable &&
        resolvedChannelState == NutritionChannelState.enabled;
    final effectiveCanShow =
        parsedStatus.canDisplay &&
        managerAvailable &&
        notificationsEnabled &&
        effectiveChannelEnabled &&
        runtimePermissionGranted &&
        canShowFlag;
    final effectiveStatus = parsedStatus.canDisplay && !effectiveCanShow
        ? NutritionNotificationPermissionStatus.denied
        : parsedStatus;

    return NutritionNotificationPermissionSnapshot(
      status: effectiveStatus,
      notificationsEnabled: notificationsEnabled,
      channelEnabled: effectiveChannelEnabled,
      runtimePermissionGranted: runtimePermissionGranted,
      canShowNotification: effectiveCanShow,
      hasRequestedPermission: rawHasRequested is bool ? rawHasRequested : null,
      channelState: resolvedChannelState,
      notificationManagerAvailable: managerAvailable,
      errorCategory: errorCategory,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NutritionNotificationPermissionSnapshot &&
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

enum NutritionScheduleSyncStatus {
  scheduled('scheduled'),
  cancelled('cancelled'),
  scheduleFailed('schedule_failed'),
  unavailable('unavailable');

  const NutritionScheduleSyncStatus(this.id);

  final String id;

  static NutritionScheduleSyncStatus fromId(Object? value) {
    if (value is! String) return NutritionScheduleSyncStatus.unavailable;
    for (final status in values) {
      if (status.id == value &&
          status != NutritionScheduleSyncStatus.unavailable) {
        return status;
      }
    }
    return NutritionScheduleSyncStatus.unavailable;
  }
}

enum NutritionPlanReason {
  scheduledToday('scheduled_today'),
  scheduledTomorrow('scheduled_tomorrow'),
  noActiveOwner('no_active_owner'),
  masterDisabled('master_disabled'),
  mealDisabled('meal_disabled');

  const NutritionPlanReason(this.id);

  final String id;

  static NutritionPlanReason? fromId(Object? value) {
    if (value is! String) return null;
    for (final reason in values) {
      if (reason.id == value) return reason;
    }
    return null;
  }
}

/// Per-meal scheduling and delivery state reported by native Android.
@immutable
final class NutritionMealReminderState {
  const NutritionMealReminderState({
    required this.mealType,
    required this.enabled,
    required this.minuteOfDay,
    required this.isActive,
    required this.shouldScheduleAlarm,
    required this.planReason,
    required this.scheduleStatus,
    required this.hasPendingAlarm,
    this.nextTriggerEpochMs,
    this.nextTriggerDateKey,
    this.lastFiredDateKey,
    this.lastFiredSlotEpochMs,
    this.nextPlannedTriggerEpochMs,
    this.lastScheduledRevision,
    this.errorCategory,
  });

  final MealType mealType;
  final bool? enabled;
  final int? minuteOfDay;
  final bool isActive;
  final bool shouldScheduleAlarm;
  final NutritionPlanReason? planReason;
  final NutritionScheduleSyncStatus scheduleStatus;
  final bool hasPendingAlarm;
  final int? nextTriggerEpochMs;
  final String? nextTriggerDateKey;
  final String? lastFiredDateKey;
  final int? lastFiredSlotEpochMs;
  final int? nextPlannedTriggerEpochMs;
  final int? lastScheduledRevision;
  final String? errorCategory;

  NutritionMealTimeWindow get window =>
      NutritionMealTimeWindow.forMeal(mealType);

  static NutritionMealReminderState? fromChannelMap(
    MealType expectedMeal,
    Map<Object?, Object?> map,
  ) {
    final parsedMeal = map['mealType'] == null
        ? expectedMeal
        : tryParseNutritionMealType(map['mealType']);
    if (parsedMeal != expectedMeal) return null;

    final rawEnabled = map['enabled'];
    if (rawEnabled != null && rawEnabled is! bool) return null;
    final rawMinute = map['minuteOfDay'];
    final minuteOfDay = rawMinute == null ? null : _readInt(rawMinute);
    if (rawMinute != null &&
        (minuteOfDay == null ||
            !NutritionMealTimeWindow.forMeal(
              expectedMeal,
            ).isValidMinute(minuteOfDay))) {
      return null;
    }

    final isActive = map['isActive'];
    final shouldScheduleAlarm = map['shouldScheduleAlarm'];
    final hasPendingAlarm = map['hasPendingAlarm'];
    final scheduleStatus = NutritionScheduleSyncStatus.fromId(
      map['scheduleStatus'],
    );
    if (isActive is! bool ||
        shouldScheduleAlarm is! bool ||
        hasPendingAlarm is! bool ||
        scheduleStatus == NutritionScheduleSyncStatus.unavailable) {
      return null;
    }

    final rawNextDateKey = map['nextTriggerDateKey'];
    if (rawNextDateKey != null && rawNextDateKey is! String) return null;
    final nextDateKey = rawNextDateKey is String
        ? normalizeNutritionReminderIsoDate(rawNextDateKey)
        : null;
    if (rawNextDateKey != null && nextDateKey == null) return null;

    final rawFiredDateKey = map['lastFiredDateKey'];
    if (rawFiredDateKey != null && rawFiredDateKey is! String) return null;
    final lastFiredDateKey = rawFiredDateKey is String
        ? normalizeNutritionReminderIsoDate(rawFiredDateKey)
        : null;
    if (rawFiredDateKey != null && lastFiredDateKey == null) return null;

    final rawErrorCategory = map['errorCategory'];
    final errorCategory = rawErrorCategory is String &&
            rawErrorCategory.trim().isNotEmpty
        ? rawErrorCategory.trim()
        : null;

    return NutritionMealReminderState(
      mealType: expectedMeal,
      enabled: rawEnabled as bool?,
      minuteOfDay: minuteOfDay,
      isActive: isActive,
      shouldScheduleAlarm: shouldScheduleAlarm,
      planReason: NutritionPlanReason.fromId(map['planReason']),
      scheduleStatus: scheduleStatus,
      hasPendingAlarm: hasPendingAlarm,
      nextTriggerEpochMs: _readPositiveInt(map['nextTriggerEpochMs']),
      nextTriggerDateKey: nextDateKey,
      lastFiredDateKey: lastFiredDateKey,
      lastFiredSlotEpochMs: _readPositiveInt(map['lastFiredSlotEpochMs']),
      nextPlannedTriggerEpochMs: _readPositiveInt(
        map['nextPlannedTriggerEpochMs'],
      ),
      lastScheduledRevision: _readPositiveInt(map['lastScheduledRevision']),
      errorCategory: errorCategory,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NutritionMealReminderState &&
          other.mealType == mealType &&
          other.enabled == enabled &&
          other.minuteOfDay == minuteOfDay &&
          other.isActive == isActive &&
          other.shouldScheduleAlarm == shouldScheduleAlarm &&
          other.planReason == planReason &&
          other.scheduleStatus == scheduleStatus &&
          other.hasPendingAlarm == hasPendingAlarm &&
          other.nextTriggerEpochMs == nextTriggerEpochMs &&
          other.nextTriggerDateKey == nextTriggerDateKey &&
          other.lastFiredDateKey == lastFiredDateKey &&
          other.lastFiredSlotEpochMs == lastFiredSlotEpochMs &&
          other.nextPlannedTriggerEpochMs == nextPlannedTriggerEpochMs &&
          other.lastScheduledRevision == lastScheduledRevision &&
          other.errorCategory == errorCategory;

  @override
  int get hashCode => Object.hash(
    mealType,
    enabled,
    minuteOfDay,
    isActive,
    shouldScheduleAlarm,
    planReason,
    scheduleStatus,
    hasPendingAlarm,
    nextTriggerEpochMs,
    nextTriggerDateKey,
    lastFiredDateKey,
    lastFiredSlotEpochMs,
    nextPlannedTriggerEpochMs,
    lastScheduledRevision,
    errorCategory,
  );
}

/// Complete typed state snapshot returned by native Android
/// `NutritionReminderChannelHandler`.
@immutable
final class NutritionReminderState {
  const NutritionReminderState({
    required this.isSchemaSupported,
    required this.hasActiveOwner,
    required this.activeOwnerUserId,
    required this.scheduleStatus,
    required this.hasAnyPendingAlarm,
    required this.settings,
    required this.meals,
    required this.permission,
  });

  const NutritionReminderState.unavailable()
    : isSchemaSupported = false,
      hasActiveOwner = false,
      activeOwnerUserId = null,
      scheduleStatus = NutritionScheduleSyncStatus.unavailable,
      hasAnyPendingAlarm = false,
      settings = null,
      meals = const <MealType, NutritionMealReminderState>{},
      permission = const NutritionNotificationPermissionSnapshot.unavailable();

  final bool isSchemaSupported;
  final bool hasActiveOwner;
  final String? activeOwnerUserId;
  final NutritionScheduleSyncStatus scheduleStatus;
  final bool hasAnyPendingAlarm;
  final NutritionReminderSettings? settings;
  final Map<MealType, NutritionMealReminderState> meals;
  final NutritionNotificationPermissionSnapshot permission;

  NutritionMealReminderState? mealStateFor(MealType mealType) =>
      meals[mealType];

  /// Parses the native `buildStateMap()` response defensively.
  ///
  /// When [allowErrorPayload] is `true`, permits `"ok": false` so partial state
  /// attached to a `scheduling_failed` `PlatformException` can still be read.
  static NutritionReminderState? fromChannelMap(
    Map<Object?, Object?> map, {
    bool allowErrorPayload = false,
  }) {
    final rawOk = map['ok'];
    if (!allowErrorPayload && rawOk == false) {
      return null;
    }

    final isSchemaSupported = map['isSchemaSupported'];
    final hasActiveOwner = map['hasActiveOwner'];
    final hasAnyPendingAlarm = map['hasAnyPendingAlarm'];
    final scheduleStatus = NutritionScheduleSyncStatus.fromId(
      map['scheduleStatus'],
    );
    final rawPermission = map['permission'];

    if (isSchemaSupported is! bool ||
        hasActiveOwner is! bool ||
        hasAnyPendingAlarm is! bool ||
        scheduleStatus == NutritionScheduleSyncStatus.unavailable ||
        rawPermission is! Map<Object?, Object?>) {
      return null;
    }

    final rawOwner = map['activeOwnerUserId'];
    if (rawOwner != null && rawOwner is! String) return null;
    final ownerId = rawOwner is String
        ? normalizeNutritionReminderOwner(rawOwner)
        : null;
    if (rawOwner != null && ownerId == null) return null;

    final rawSettings = map['settings'];
    NutritionReminderSettings? settings;
    if (rawSettings != null) {
      if (rawSettings is! Map<Object?, Object?>) return null;
      settings = NutritionReminderSettings.fromChannelMap(rawSettings);
      if (settings == null) return null;
    }

    final rawMeals = map['meals'];
    if (rawMeals is! Map<Object?, Object?>) return null;
    final mealStates = <MealType, NutritionMealReminderState>{};
    for (final meal in MealType.values) {
      final rawMealState = rawMeals[meal.id];
      if (rawMealState == null) {
        if (hasActiveOwner && isSchemaSupported) return null;
        continue;
      }
      if (rawMealState is! Map<Object?, Object?>) return null;
      final parsedMealState = NutritionMealReminderState.fromChannelMap(
        meal,
        rawMealState,
      );
      if (parsedMealState == null) return null;
      mealStates[meal] = parsedMealState;
    }

    return NutritionReminderState(
      isSchemaSupported: isSchemaSupported,
      hasActiveOwner: hasActiveOwner && ownerId != null,
      activeOwnerUserId: ownerId,
      scheduleStatus: scheduleStatus,
      hasAnyPendingAlarm: hasAnyPendingAlarm,
      settings: settings,
      meals: Map<MealType, NutritionMealReminderState>.unmodifiable(mealStates),
      permission: NutritionNotificationPermissionSnapshot.fromChannelMap(
        rawPermission,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NutritionReminderState &&
          other.isSchemaSupported == isSchemaSupported &&
          other.hasActiveOwner == hasActiveOwner &&
          other.activeOwnerUserId == activeOwnerUserId &&
          other.scheduleStatus == scheduleStatus &&
          other.hasAnyPendingAlarm == hasAnyPendingAlarm &&
          other.settings == settings &&
          mapEquals(other.meals, meals) &&
          other.permission == permission;

  @override
  int get hashCode => Object.hash(
    isSchemaSupported,
    hasActiveOwner,
    activeOwnerUserId,
    scheduleStatus,
    hasAnyPendingAlarm,
    settings,
    Object.hashAll(
      MealType.values.map((meal) => meals[meal]),
    ),
    permission,
  );
}

/// Typed navigation payload delivered when a user taps a meal reminder
/// notification (cold start or warm start).
@immutable
final class NutritionNotificationDestination {
  const NutritionNotificationDestination({
    required this.destination,
    this.mealType,
  });

  static const String destinationNutrition = 'nutrition';

  final String destination;
  final MealType? mealType;

  bool get isNutrition => destination == destinationNutrition;

  static NutritionNotificationDestination? fromChannelValue(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final rawDestination = raw['destination'];
    if (rawDestination is! String) return null;
    final normalized = rawDestination.trim();
    if (normalized != destinationNutrition) return null;
    final rawMealType = raw['mealType'];
    if (rawMealType != null && rawMealType is! String) return null;
    return NutritionNotificationDestination(
      destination: normalized,
      mealType: tryParseNutritionMealType(rawMealType),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NutritionNotificationDestination &&
          other.destination == destination &&
          other.mealType == mealType;

  @override
  int get hashCode => Object.hash(destination, mealType);
}

int? _readInt(Object? raw) {
  if (raw is int) return raw;
  return null;
}

int? _readPositiveInt(Object? raw) {
  final value = _readInt(raw);
  if (value == null || value <= 0) return null;
  return value;
}
