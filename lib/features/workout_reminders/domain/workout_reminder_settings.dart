import 'package:flutter/foundation.dart';

/// Canonical UUID normalization aligned with FitTrack's native Android
/// `WorkoutIdentifiers.normalizeOwnerUuid`.
final RegExp _workoutReminderUuidRegex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

final RegExp _workoutReminderIsoDateRegex = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})$',
);

/// Normalizes and validates an owner UUID for workout reminder isolation,
/// returning lowercase canonical UUID or `null` when invalid or blank.
String? normalizeWorkoutReminderOwner(String? ownerUserId) {
  if (ownerUserId == null) return null;
  final candidate = ownerUserId.trim().toLowerCase();
  if (candidate.isEmpty) return null;
  return _workoutReminderUuidRegex.hasMatch(candidate) ? candidate : null;
}

/// Normalizes and validates an ISO-8601 calendar date key (`yyyy-MM-dd`),
/// rejecting out-of-range calendar dates such as `2026-02-30`.
String? normalizeWorkoutReminderIsoDate(String? rawDate) {
  if (rawDate == null) return null;
  final candidate = rawDate.trim();
  final match = _workoutReminderIsoDateRegex.firstMatch(candidate);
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

/// Formats the calendar date components of [localDate] as `yyyy-MM-dd`.
String formatWorkoutReminderLocalDate(DateTime localDate) {
  final year = localDate.year.toString().padLeft(4, '0');
  final month = localDate.month.toString().padLeft(2, '0');
  final day = localDate.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

/// Formats a local minute-of-day (`0..1439`) as zero-padded `HH:mm`.
String formatWorkoutReminderMinuteOfDay(int minuteOfDay) {
  final clamped = minuteOfDay.clamp(
    WorkoutReminderSettings.minMinuteOfDay,
    WorkoutReminderSettings.maxMinuteOfDay,
  );
  final hour = (clamped ~/ 60).toString().padLeft(2, '0');
  final minute = (clamped % 60).toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Full Monday-first ISO weekday labels (`DateTime.monday == 1 .. sunday == 7`).
String workoutReminderWeekdayLabel(int isoWeekday) => switch (isoWeekday) {
  DateTime.monday => 'Monday',
  DateTime.tuesday => 'Tuesday',
  DateTime.wednesday => 'Wednesday',
  DateTime.thursday => 'Thursday',
  DateTime.friday => 'Friday',
  DateTime.saturday => 'Saturday',
  DateTime.sunday => 'Sunday',
  _ => throw ArgumentError.value(
    isoWeekday,
    'isoWeekday',
    'Must be between 1 (Monday) and 7 (Sunday).',
  ),
};

/// Short Monday-first ISO weekday labels (`1 = Mon .. 7 = Sun`).
String workoutReminderWeekdayShortLabel(int isoWeekday) => switch (isoWeekday) {
  DateTime.monday => 'Mon',
  DateTime.tuesday => 'Tue',
  DateTime.wednesday => 'Wed',
  DateTime.thursday => 'Thu',
  DateTime.friday => 'Fri',
  DateTime.saturday => 'Sat',
  DateTime.sunday => 'Sun',
  _ => throw ArgumentError.value(
    isoWeekday,
    'isoWeekday',
    'Must be between 1 (Monday) and 7 (Sunday).',
  ),
};

/// Returns `true` when [isoWeekday] is in `1..7` (`Monday..Sunday`).
bool isValidWorkoutIsoWeekday(int isoWeekday) =>
    isoWeekday >= DateTime.monday && isoWeekday <= DateTime.sunday;

/// Validation error identifiers matching Kotlin `WorkoutSettingsValidationError`.
enum WorkoutSettingsValidationError {
  invalidTimeWindow('invalid_time_window'),
  invalidRemindersPerDay('invalid_reminders_per_day'),
  invalidMinSpacing('invalid_min_spacing'),
  invalidWeekday('invalid_weekday'),
  invalidScheduleHistory('invalid_schedule_history'),
  invalidScheduleRevision('invalid_schedule_revision');

  const WorkoutSettingsValidationError(this.id);

  final String id;

  static WorkoutSettingsValidationError? fromId(Object? value) {
    if (value is! String) return null;
    for (final error in values) {
      if (error.id == value) return error;
    }
    return null;
  }
}

final class WorkoutReminderValidationException implements Exception {
  const WorkoutReminderValidationException(this.errors, this.message);

  final List<WorkoutSettingsValidationError> errors;
  final String message;

  @override
  String toString() =>
      'WorkoutReminderValidationException(${errors.map((e) => e.id).join(', ')}): $message';
}

/// Effective-dated weekday configuration matching Kotlin
/// `WorkoutWeekdayScheduleEntry` and Dart `TrackingSchedule.resolveForDate`:
/// - [effectiveFromDateKey] == `null`: undated fallback/baseline entry.
/// - [effectiveFromDateKey] != `null`: inclusive ISO `yyyy-MM-dd` start date.
/// - [weekdays]: sorted unique ISO 8601 weekdays (`1 = Monday .. 7 = Sunday`).
///   An empty set explicitly represents rest/inactive days from this date.
@immutable
final class WorkoutWeekdayScheduleEntry {
  WorkoutWeekdayScheduleEntry({
    String? effectiveFromDateKey,
    required Iterable<int> weekdays,
  }) : effectiveFromDateKey = effectiveFromDateKey?.trim(),
       weekdays = Set<int>.unmodifiable((weekdays.toList()..sort()).toSet()) {
    if (this.effectiveFromDateKey != null &&
        normalizeWorkoutReminderIsoDate(this.effectiveFromDateKey) !=
            this.effectiveFromDateKey) {
      throw ArgumentError.value(
        effectiveFromDateKey,
        'effectiveFromDateKey',
        'Must be null or a valid yyyy-MM-dd ISO calendar date.',
      );
    }
    if (!this.weekdays.every(isValidWorkoutIsoWeekday)) {
      throw ArgumentError.value(
        weekdays,
        'weekdays',
        'Weekdays must use ISO numbering (1 = Monday .. 7 = Sunday).',
      );
    }
  }

  final String? effectiveFromDateKey;
  final Set<int> weekdays;

  List<int> get sortedWeekdays =>
      List<int>.unmodifiable(weekdays.toList()..sort());

  bool get isValid =>
      (effectiveFromDateKey == null ||
          normalizeWorkoutReminderIsoDate(effectiveFromDateKey) ==
              effectiveFromDateKey) &&
      weekdays.every(isValidWorkoutIsoWeekday);

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'effectiveFromDateKey': effectiveFromDateKey,
    'weekdays': sortedWeekdays,
  };

  static WorkoutWeekdayScheduleEntry? fromChannelMap(
    Map<Object?, Object?> map,
  ) {
    final rawDate = map['effectiveFromDateKey'];
    if (rawDate != null && rawDate is! String) return null;
    final String? normalizedDate;
    if (rawDate is String) {
      normalizedDate = normalizeWorkoutReminderIsoDate(rawDate);
      if (normalizedDate == null) return null;
    } else {
      normalizedDate = null;
    }

    final parsedWeekdays = _parseIsoWeekdaySet(map['weekdays']);
    if (parsedWeekdays == null) return null;

    return WorkoutWeekdayScheduleEntry(
      effectiveFromDateKey: normalizedDate,
      weekdays: parsedWeekdays,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkoutWeekdayScheduleEntry &&
          other.effectiveFromDateKey == effectiveFromDateKey &&
          setEquals(other.weekdays, weekdays);

  @override
  int get hashCode =>
      Object.hash(effectiveFromDateKey, Object.hashAll(sortedWeekdays));
}

/// Pure deterministic resolver mirroring Kotlin `WorkoutEffectiveScheduleResolver`
/// and `TrackingSchedule.resolveForDate` without generating reminder slots in Dart.
abstract final class WorkoutEffectiveScheduleResolver {
  /// Validates, deduplicates, and sorts [entries] chronologically with an
  /// optional undated entry ordered first. Returns `null` if [entries] contains
  /// invalid dates, invalid weekdays, or duplicate effective dates.
  static List<WorkoutWeekdayScheduleEntry>? normalizeHistory(
    Iterable<WorkoutWeekdayScheduleEntry> entries,
  ) {
    final seenDates = <String?>{};
    final normalized = <WorkoutWeekdayScheduleEntry>[];
    for (final entry in entries) {
      if (!entry.isValid) return null;
      if (!seenDates.add(entry.effectiveFromDateKey)) {
        return null;
      }
      normalized.add(
        WorkoutWeekdayScheduleEntry(
          effectiveFromDateKey: entry.effectiveFromDateKey,
          weekdays: entry.sortedWeekdays,
        ),
      );
    }
    normalized.sort((a, b) {
      if (a.effectiveFromDateKey == b.effectiveFromDateKey) return 0;
      if (a.effectiveFromDateKey == null) return -1;
      if (b.effectiveFromDateKey == null) return 1;
      return a.effectiveFromDateKey!.compareTo(b.effectiveFromDateKey!);
    });
    return List<WorkoutWeekdayScheduleEntry>.unmodifiable(normalized);
  }

  /// Resolves the effective schedule entry applicable on [dateKey].
  static WorkoutWeekdayScheduleEntry? resolveEntryForDate(
    String dateKey,
    List<WorkoutWeekdayScheduleEntry> history,
  ) {
    final targetDateKey = normalizeWorkoutReminderIsoDate(dateKey);
    if (targetDateKey == null || history.isEmpty) return null;
    WorkoutWeekdayScheduleEntry? bestDated;
    WorkoutWeekdayScheduleEntry? undatedFallback;
    for (final entry in history) {
      if (!entry.isValid) continue;
      final effectiveFrom = entry.effectiveFromDateKey;
      if (effectiveFrom == null) {
        undatedFallback ??= entry;
      } else if (effectiveFrom.compareTo(targetDateKey) <= 0) {
        if (bestDated == null ||
            effectiveFrom.compareTo(bestDated.effectiveFromDateKey!) > 0) {
          bestDated = entry;
        }
      }
    }
    return bestDated ?? undatedFallback;
  }

  /// Resolves the active ISO weekdays on [dateKey].
  static Set<int> resolveForDate({
    required String dateKey,
    required List<WorkoutWeekdayScheduleEntry> history,
    required Set<int> fallbackWeekdays,
  }) {
    final targetDateKey = normalizeWorkoutReminderIsoDate(dateKey);
    if (targetDateKey == null) return const <int>{};
    if (history.isEmpty) {
      final filtered = fallbackWeekdays.where(isValidWorkoutIsoWeekday).toList()
        ..sort();
      return Set<int>.unmodifiable(filtered);
    }
    final entry = resolveEntryForDate(targetDateKey, history);
    if (entry == null) return const <int>{};
    return entry.weekdays;
  }
}

/// Validated per-owner Gym and Cardio Reminder configuration matching Android
/// `WorkoutReminderSettings`.
///
/// Daily randomized reminder timestamps are always planned and persisted on native
/// Android; Dart mirrors validation, effective-date weekday resolution, and
/// serialization without duplicating the slot randomizer.
@immutable
final class WorkoutReminderSettings {
  WorkoutReminderSettings({
    this.masterEnabled = defaultMasterEnabled,
    this.startMinuteOfDay = defaultStartMinuteOfDay,
    this.endMinuteOfDay = defaultEndMinuteOfDay,
    this.remindersPerDay = defaultRemindersPerDay,
    this.minSpacingMinutes = defaultMinSpacingMinutes,
    Iterable<int> weekdays = const <int>[],
    Iterable<WorkoutWeekdayScheduleEntry> scheduleHistory =
        const <WorkoutWeekdayScheduleEntry>[],
    this.scheduleRevision = initialScheduleRevision,
    bool allowInvalid = false,
  }) : weekdays = Set<int>.unmodifiable((weekdays.toList()..sort()).toSet()),
       scheduleHistory = List<WorkoutWeekdayScheduleEntry>.unmodifiable(
         scheduleHistory,
       ) {
    if (!allowInvalid) {
      final errors = validate();
      if (errors.isNotEmpty) {
        throw WorkoutReminderValidationException(
          errors,
          messageForValidationError(errors.first),
        );
      }
    }
  }

  const WorkoutReminderSettings._validated({
    required this.masterEnabled,
    required this.startMinuteOfDay,
    required this.endMinuteOfDay,
    required this.remindersPerDay,
    required this.minSpacingMinutes,
    required this.weekdays,
    required this.scheduleHistory,
    required this.scheduleRevision,
  });

  const WorkoutReminderSettings.defaults({
    bool masterEnabled = defaultMasterEnabled,
    int scheduleRevision = initialScheduleRevision,
  }) : this._validated(
         masterEnabled: masterEnabled,
         startMinuteOfDay: defaultStartMinuteOfDay,
         endMinuteOfDay: defaultEndMinuteOfDay,
         remindersPerDay: defaultRemindersPerDay,
         minSpacingMinutes: defaultMinSpacingMinutes,
         weekdays: const <int>{},
         scheduleHistory: const <WorkoutWeekdayScheduleEntry>[],
         scheduleRevision: scheduleRevision >= initialScheduleRevision
             ? scheduleRevision
             : initialScheduleRevision,
       );

  static const bool defaultMasterEnabled = false;
  static const int defaultStartMinuteOfDay = 9 * 60; // 09:00
  static const int defaultEndMinuteOfDay = 20 * 60; // 20:00
  static const int defaultRemindersPerDay = 3;
  static const int defaultMinSpacingMinutes = 90;

  static const int minMinuteOfDay = 0;
  static const int maxMinuteOfDay = 1439; // 23:59
  static const int minRemindersPerDay = 1;
  static const int maxRemindersPerDay = 12;
  static const int minSpacingLowerBound = 15;
  static const int minSpacingUpperBound = 720;
  static const int initialScheduleRevision = 1;

  final bool masterEnabled;
  final int startMinuteOfDay;
  final int endMinuteOfDay;
  final int remindersPerDay;
  final int minSpacingMinutes;
  final Set<int> weekdays;
  final List<WorkoutWeekdayScheduleEntry> scheduleHistory;
  final int scheduleRevision;

  int get windowDurationMinutes =>
      (endMinuteOfDay - startMinuteOfDay).clamp(0, maxMinuteOfDay);

  int get startHour => startMinuteOfDay ~/ 60;

  int get startMinute => startMinuteOfDay % 60;

  int get endHour => endMinuteOfDay ~/ 60;

  int get endMinute => endMinuteOfDay % 60;

  List<int> get sortedWeekdays =>
      List<int>.unmodifiable(weekdays.toList()..sort());

  static int maxSlotsForWindow(
    int windowDurationMinutes,
    int minSpacingMinutes,
  ) {
    if (windowDurationMinutes < 0 || minSpacingMinutes <= 0) return 0;
    return (windowDurationMinutes ~/ minSpacingMinutes) + 1;
  }

  static int effectiveMaxRemindersForWindow(
    int windowDurationMinutes,
    int minSpacingMinutes,
  ) {
    if (windowDurationMinutes < 0 || minSpacingMinutes <= 0) return 0;
    final slots = maxSlotsForWindow(windowDurationMinutes, minSpacingMinutes);
    return slots < maxRemindersPerDay ? slots : maxRemindersPerDay;
  }

  int get maxPossibleSlots =>
      maxSlotsForWindow(windowDurationMinutes, minSpacingMinutes);

  int get effectiveMaxRemindersPerDay =>
      effectiveMaxRemindersForWindow(windowDurationMinutes, minSpacingMinutes);

  int get effectiveRemindersPerDay =>
      remindersPerDay.clamp(0, effectiveMaxRemindersPerDay);

  bool get isValid => validate().isEmpty;

  List<WorkoutSettingsValidationError> validate() => validateFields(
    startMinuteOfDay: startMinuteOfDay,
    endMinuteOfDay: endMinuteOfDay,
    remindersPerDay: remindersPerDay,
    minSpacingMinutes: minSpacingMinutes,
    weekdays: weekdays,
    scheduleHistory: scheduleHistory,
    scheduleRevision: scheduleRevision,
  );

  static List<WorkoutSettingsValidationError> validateFields({
    required int startMinuteOfDay,
    required int endMinuteOfDay,
    required int remindersPerDay,
    int minSpacingMinutes = defaultMinSpacingMinutes,
    Iterable<int> weekdays = const <int>[],
    Iterable<WorkoutWeekdayScheduleEntry> scheduleHistory =
        const <WorkoutWeekdayScheduleEntry>[],
    int scheduleRevision = initialScheduleRevision,
  }) {
    final errors = <WorkoutSettingsValidationError>[];
    final hasValidTimeWindow =
        startMinuteOfDay >= minMinuteOfDay &&
        startMinuteOfDay <= maxMinuteOfDay &&
        endMinuteOfDay >= minMinuteOfDay &&
        endMinuteOfDay <= maxMinuteOfDay &&
        startMinuteOfDay < endMinuteOfDay;
    final hasValidMinSpacing =
        minSpacingMinutes >= minSpacingLowerBound &&
        minSpacingMinutes <= minSpacingUpperBound;

    if (!hasValidTimeWindow) {
      errors.add(WorkoutSettingsValidationError.invalidTimeWindow);
    }

    final effectiveMax = hasValidTimeWindow && hasValidMinSpacing
        ? effectiveMaxRemindersForWindow(
            endMinuteOfDay - startMinuteOfDay,
            minSpacingMinutes,
          )
        : maxRemindersPerDay;

    if (remindersPerDay < minRemindersPerDay ||
        remindersPerDay > effectiveMax) {
      errors.add(WorkoutSettingsValidationError.invalidRemindersPerDay);
    }
    if (!hasValidMinSpacing) {
      errors.add(WorkoutSettingsValidationError.invalidMinSpacing);
    }
    if (!weekdays.every(isValidWorkoutIsoWeekday)) {
      errors.add(WorkoutSettingsValidationError.invalidWeekday);
    }
    if (WorkoutEffectiveScheduleResolver.normalizeHistory(scheduleHistory) ==
        null) {
      errors.add(WorkoutSettingsValidationError.invalidScheduleHistory);
    }
    if (scheduleRevision < initialScheduleRevision) {
      errors.add(WorkoutSettingsValidationError.invalidScheduleRevision);
    }
    return List<WorkoutSettingsValidationError>.unmodifiable(errors);
  }

  static String messageForValidationError(
    WorkoutSettingsValidationError error,
  ) => switch (error) {
    WorkoutSettingsValidationError.invalidTimeWindow =>
      'Start time must be before end time within the same day (00:00 to 23:59).',
    WorkoutSettingsValidationError.invalidRemindersPerDay =>
      'Daily reminder count must be between $minRemindersPerDay and $maxRemindersPerDay.',
    WorkoutSettingsValidationError.invalidMinSpacing =>
      'Minimum spacing between reminders must be between $minSpacingLowerBound and $minSpacingUpperBound minutes.',
    WorkoutSettingsValidationError.invalidWeekday =>
      'Selected training days must use valid Monday–Sunday weekdays.',
    WorkoutSettingsValidationError.invalidScheduleHistory =>
      'Training schedule history contains invalid or duplicate effective dates.',
    WorkoutSettingsValidationError.invalidScheduleRevision =>
      'Reminder schedule revision must be at least $initialScheduleRevision.',
  };

  Set<int> resolvedWeekdaysForDate(String dateKey) =>
      WorkoutEffectiveScheduleResolver.resolveForDate(
        dateKey: dateKey,
        history: scheduleHistory,
        fallbackWeekdays: weekdays,
      );

  bool isDateScheduled(String dateKey, int isoWeekday) =>
      isValidWorkoutIsoWeekday(isoWeekday) &&
      resolvedWeekdaysForDate(dateKey).contains(isoWeekday);

  WorkoutReminderSettings copyWith({
    bool? masterEnabled,
    int? startMinuteOfDay,
    int? endMinuteOfDay,
    int? remindersPerDay,
    int? minSpacingMinutes,
    Iterable<int>? weekdays,
    Iterable<WorkoutWeekdayScheduleEntry>? scheduleHistory,
    int? scheduleRevision,
  }) => WorkoutReminderSettings(
    masterEnabled: masterEnabled ?? this.masterEnabled,
    startMinuteOfDay: startMinuteOfDay ?? this.startMinuteOfDay,
    endMinuteOfDay: endMinuteOfDay ?? this.endMinuteOfDay,
    remindersPerDay: remindersPerDay ?? this.remindersPerDay,
    minSpacingMinutes: minSpacingMinutes ?? this.minSpacingMinutes,
    weekdays: weekdays ?? this.weekdays,
    scheduleHistory: scheduleHistory ?? this.scheduleHistory,
    scheduleRevision: scheduleRevision ?? this.scheduleRevision,
  );

  /// Serializes into the argument map expected by native `saveSettings`.
  Map<String, Object?> toSaveChannelMap(
    String ownerUserId, {
    bool includeScheduleHistory = false,
  }) {
    final normalizedOwner = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      throw ArgumentError.value(
        ownerUserId,
        'ownerUserId',
        'Must be a valid canonical UUID.',
      );
    }
    return <String, Object?>{
      'ownerUserId': normalizedOwner,
      'masterEnabled': masterEnabled,
      'startMinuteOfDay': startMinuteOfDay,
      'endMinuteOfDay': endMinuteOfDay,
      'remindersPerDay': remindersPerDay,
      'minSpacingMinutes': minSpacingMinutes,
      'weekdays': sortedWeekdays,
      if (includeScheduleHistory)
        'scheduleHistory': scheduleHistory
            .map((entry) => entry.toChannelMap())
            .toList(growable: false),
    };
  }

  /// Parses settings from a native `buildStateMap()['settings']` payload,
  /// returning `null` if any required field is missing, wrong-typed, or
  /// violates validation rules.
  static WorkoutReminderSettings? fromChannelMap(Map<Object?, Object?> map) {
    final masterEnabled = map['masterEnabled'];
    final startMinute = _readInt(map['startMinuteOfDay']);
    final endMinute = _readInt(map['endMinuteOfDay']);
    final remindersPerDay = _readInt(map['remindersPerDay']);
    final minSpacing = _readInt(map['minSpacingMinutes']);
    final weekdays = _parseIsoWeekdaySet(map['weekdays']);
    final rawHistory = map['scheduleHistory'];
    final revision = _readInt(map['scheduleRevision']);

    if (masterEnabled is! bool ||
        startMinute == null ||
        endMinute == null ||
        remindersPerDay == null ||
        minSpacing == null ||
        weekdays == null ||
        revision == null) {
      return null;
    }

    final List<WorkoutWeekdayScheduleEntry> parsedHistory;
    if (rawHistory == null) {
      parsedHistory = const <WorkoutWeekdayScheduleEntry>[];
    } else if (rawHistory is List<Object?>) {
      final list = <WorkoutWeekdayScheduleEntry>[];
      for (final item in rawHistory) {
        if (item is! Map<Object?, Object?>) return null;
        final entry = WorkoutWeekdayScheduleEntry.fromChannelMap(item);
        if (entry == null) return null;
        list.add(entry);
      }
      final normalized = WorkoutEffectiveScheduleResolver.normalizeHistory(list);
      if (normalized == null) return null;
      parsedHistory = normalized;
    } else {
      return null;
    }

    if (validateFields(
      startMinuteOfDay: startMinute,
      endMinuteOfDay: endMinute,
      remindersPerDay: remindersPerDay,
      minSpacingMinutes: minSpacing,
      weekdays: weekdays,
      scheduleHistory: parsedHistory,
      scheduleRevision: revision,
    ).isNotEmpty) {
      return null;
    }

    return WorkoutReminderSettings._validated(
      masterEnabled: masterEnabled,
      startMinuteOfDay: startMinute,
      endMinuteOfDay: endMinute,
      remindersPerDay: remindersPerDay,
      minSpacingMinutes: minSpacing,
      weekdays: Set<int>.unmodifiable((weekdays.toList()..sort()).toSet()),
      scheduleHistory: parsedHistory,
      scheduleRevision: revision,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkoutReminderSettings &&
          other.masterEnabled == masterEnabled &&
          other.startMinuteOfDay == startMinuteOfDay &&
          other.endMinuteOfDay == endMinuteOfDay &&
          other.remindersPerDay == remindersPerDay &&
          other.minSpacingMinutes == minSpacingMinutes &&
          setEquals(other.weekdays, weekdays) &&
          listEquals(other.scheduleHistory, scheduleHistory) &&
          other.scheduleRevision == scheduleRevision;

  @override
  int get hashCode => Object.hash(
    masterEnabled,
    startMinuteOfDay,
    endMinuteOfDay,
    remindersPerDay,
    minSpacingMinutes,
    Object.hashAll(sortedWeekdays),
    Object.hashAll(scheduleHistory),
    scheduleRevision,
  );
}

/// Validated daily workout completion snapshot for a specific authenticated owner
/// and local calendar date (`yyyy-MM-dd`), matching Kotlin
/// `WorkoutDailyCompletionSnapshot`.
///
/// Missing or failed workout/cardio reads must preserve unknown state rather than
/// fabricating `completed = false`.
@immutable
final class WorkoutReminderDailyCompletionSnapshot {
  WorkoutReminderDailyCompletionSnapshot({
    required String ownerUserId,
    required String dateKey,
    required this.completed,
    this.capturedAtEpochMs = 0,
  }) : ownerUserId =
           normalizeWorkoutReminderOwner(ownerUserId) ??
           (throw ArgumentError.value(
             ownerUserId,
             'ownerUserId',
             'Must be a valid canonical UUID.',
           )),
       dateKey =
           normalizeWorkoutReminderIsoDate(dateKey) ??
           (throw ArgumentError.value(
             dateKey,
             'dateKey',
             'Must be a valid yyyy-MM-dd ISO calendar date.',
           )) {
    if (capturedAtEpochMs < 0) {
      throw ArgumentError.value(
        capturedAtEpochMs,
        'capturedAtEpochMs',
        'Must not be negative.',
      );
    }
  }

  final String ownerUserId;
  final String dateKey;
  final bool completed;
  final int capturedAtEpochMs;

  /// Returns `true` only when this snapshot proves today's workout completion for
  /// [activeOwnerUserId] and [currentLocalDateKey].
  bool isAuthoritativeFor(
    String? activeOwnerUserId,
    String? currentLocalDateKey,
  ) {
    final normalizedOwner = normalizeWorkoutReminderOwner(activeOwnerUserId);
    final normalizedDate = normalizeWorkoutReminderIsoDate(currentLocalDateKey);
    if (normalizedOwner == null || normalizedDate == null) return false;
    return ownerUserId == normalizedOwner &&
        dateKey == normalizedDate &&
        completed;
  }

  /// Returns `true` when this snapshot carries an explicit completion determination
  /// (`true` or `false`) for [activeOwnerUserId] on [currentLocalDateKey].
  bool matchesOwnerAndDate(
    String? activeOwnerUserId,
    String? currentLocalDateKey,
  ) {
    final normalizedOwner = normalizeWorkoutReminderOwner(activeOwnerUserId);
    final normalizedDate = normalizeWorkoutReminderIsoDate(currentLocalDateKey);
    if (normalizedOwner == null || normalizedDate == null) return false;
    return ownerUserId == normalizedOwner && dateKey == normalizedDate;
  }

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'ownerUserId': ownerUserId,
    'dateKey': dateKey,
    'completed': completed,
    'capturedAtEpochMs': capturedAtEpochMs,
  };

  static WorkoutReminderDailyCompletionSnapshot? fromChannelMap(
    Map<Object?, Object?> map,
  ) {
    final rawOwner = map['ownerUserId'];
    final normalizedOwner = rawOwner is String
        ? normalizeWorkoutReminderOwner(rawOwner)
        : null;
    final rawDateKey = map['dateKey'];
    final normalizedDateKey = rawDateKey is String
        ? normalizeWorkoutReminderIsoDate(rawDateKey)
        : null;
    final completed = map['completed'];
    final rawCaptured = map['capturedAtEpochMs'];
    final capturedAt = rawCaptured == null ? 0 : (_readInt(rawCaptured) ?? -1);

    if (normalizedOwner == null ||
        normalizedDateKey == null ||
        completed is! bool ||
        capturedAt < 0) {
      return null;
    }

    return WorkoutReminderDailyCompletionSnapshot(
      ownerUserId: normalizedOwner,
      dateKey: normalizedDateKey,
      completed: completed,
      capturedAtEpochMs: capturedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkoutReminderDailyCompletionSnapshot &&
          other.ownerUserId == ownerUserId &&
          other.dateKey == dateKey &&
          other.completed == completed &&
          other.capturedAtEpochMs == capturedAtEpochMs;

  @override
  int get hashCode =>
      Object.hash(ownerUserId, dateKey, completed, capturedAtEpochMs);
}

/// Platform-independent OS notification permission status for workout reminders.
enum WorkoutReminderPermissionStatus {
  granted('granted'),
  notRequired('not_required'),
  denied('denied'),
  permanentlyDenied('permanently_denied'),
  unavailable('unavailable');

  const WorkoutReminderPermissionStatus(this.id);

  final String id;

  bool get canDisplay =>
      this == WorkoutReminderPermissionStatus.granted ||
      this == WorkoutReminderPermissionStatus.notRequired;

  static WorkoutReminderPermissionStatus fromId(Object? value) {
    if (value is! String) {
      return WorkoutReminderPermissionStatus.unavailable;
    }
    for (final status in values) {
      if (status.id == value &&
          status != WorkoutReminderPermissionStatus.unavailable) {
        return status;
      }
    }
    return WorkoutReminderPermissionStatus.unavailable;
  }
}

/// Android notification channel state matching native `WorkoutChannelState`.
enum WorkoutChannelState {
  enabled('enabled'),
  missing('missing'),
  disabled('disabled'),
  error('error');

  const WorkoutChannelState(this.id);

  final String id;

  static WorkoutChannelState? fromId(Object? value) {
    if (value is! String) return null;
    for (final state in values) {
      if (state.id == value) return state;
    }
    return null;
  }
}

/// User-facing permission and Android notification channel state.
enum WorkoutPermissionUiState {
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

/// Typed permission snapshot returned by Android
/// `WorkoutNotificationPermissionHelper`.
@immutable
final class WorkoutNotificationPermissionSnapshot {
  const WorkoutNotificationPermissionSnapshot({
    required this.status,
    required this.notificationsEnabled,
    required this.channelEnabled,
    required this.runtimePermissionGranted,
    required this.canShowNotification,
    this.hasRequestedPermission = true,
    this.channelState,
    this.notificationManagerAvailable = true,
    this.errorCategory,
  });

  const WorkoutNotificationPermissionSnapshot.unavailable()
    : status = WorkoutReminderPermissionStatus.unavailable,
      notificationsEnabled = false,
      channelEnabled = false,
      runtimePermissionGranted = false,
      canShowNotification = false,
      hasRequestedPermission = false,
      channelState = null,
      notificationManagerAvailable = false,
      errorCategory = null;

  final WorkoutReminderPermissionStatus status;
  final bool notificationsEnabled;
  final bool channelEnabled;
  final bool runtimePermissionGranted;
  final bool canShowNotification;
  final bool hasRequestedPermission;
  final WorkoutChannelState? channelState;
  final bool notificationManagerAvailable;
  final String? errorCategory;

  WorkoutChannelState get effectiveChannelState =>
      channelState ??
      (channelEnabled
          ? WorkoutChannelState.enabled
          : WorkoutChannelState.disabled);

  WorkoutPermissionUiState get uiState {
    if (status == WorkoutReminderPermissionStatus.unavailable) {
      return WorkoutPermissionUiState.unavailable;
    }
    if (!notificationManagerAvailable) {
      return WorkoutPermissionUiState.channelError;
    }
    final resolvedChannel = effectiveChannelState;
    if (!notificationsEnabled) {
      return WorkoutPermissionUiState.notificationsDisabled;
    }
    if (resolvedChannel == WorkoutChannelState.missing) {
      return WorkoutPermissionUiState.channelMissing;
    }
    if (resolvedChannel == WorkoutChannelState.error) {
      return WorkoutPermissionUiState.channelError;
    }
    if (!channelEnabled || resolvedChannel == WorkoutChannelState.disabled) {
      return WorkoutPermissionUiState.channelBlocked;
    }
    if (canShowNotification) {
      return WorkoutPermissionUiState.granted;
    }
    if (status == WorkoutReminderPermissionStatus.permanentlyDenied) {
      return WorkoutPermissionUiState.permanentlyDenied;
    }
    if (!hasRequestedPermission) {
      return WorkoutPermissionUiState.notYetRequested;
    }
    return WorkoutPermissionUiState.denied;
  }

  /// Parses the native permission snapshot map fail-closed.
  factory WorkoutNotificationPermissionSnapshot.fromChannelMap(
    Map<Object?, Object?> map,
  ) {
    final parsedStatus = WorkoutReminderPermissionStatus.fromId(map['status']);
    final notificationsEnabled = map['notificationsEnabled'];
    final channelEnabled = map['channelEnabled'];
    final runtimePermissionGranted = map['runtimePermissionGranted'];
    final canShowFlag = map['canShowNotification'];
    final rawHasRequested = map['hasRequestedPermission'];
    final parsedChannelState = WorkoutChannelState.fromId(map['channelState']);
    final rawManagerAvailable = map['notificationManagerAvailable'];
    final rawErrorCategory = map['errorCategory'];

    if (parsedStatus == WorkoutReminderPermissionStatus.unavailable ||
        notificationsEnabled is! bool ||
        channelEnabled is! bool ||
        runtimePermissionGranted is! bool ||
        canShowFlag is! bool) {
      return const WorkoutNotificationPermissionSnapshot.unavailable();
    }

    final managerAvailable = rawManagerAvailable is bool
        ? rawManagerAvailable
        : rawErrorCategory != 'notification_manager_unavailable';
    final resolvedChannelState =
        parsedChannelState ??
        (channelEnabled
            ? WorkoutChannelState.enabled
            : WorkoutChannelState.disabled);
    final effectiveChannelEnabled =
        channelEnabled &&
        managerAvailable &&
        resolvedChannelState == WorkoutChannelState.enabled;
    final effectiveCanShow =
        parsedStatus.canDisplay &&
        managerAvailable &&
        notificationsEnabled &&
        effectiveChannelEnabled &&
        runtimePermissionGranted &&
        canShowFlag;
    final effectiveStatus = parsedStatus.canDisplay && !effectiveCanShow
        ? WorkoutReminderPermissionStatus.denied
        : parsedStatus;

    return WorkoutNotificationPermissionSnapshot(
      status: effectiveStatus,
      notificationsEnabled: notificationsEnabled,
      channelEnabled: effectiveChannelEnabled,
      runtimePermissionGranted: runtimePermissionGranted,
      canShowNotification: effectiveCanShow,
      hasRequestedPermission: rawHasRequested is bool ? rawHasRequested : true,
      channelState: resolvedChannelState,
      notificationManagerAvailable: managerAvailable,
      errorCategory: rawErrorCategory is String && rawErrorCategory.isNotEmpty
          ? rawErrorCategory
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkoutNotificationPermissionSnapshot &&
          other.status == status &&
          other.notificationsEnabled == notificationsEnabled &&
          other.channelEnabled == channelEnabled &&
          other.runtimePermissionGranted == runtimePermissionGranted &&
          other.canShowNotification == canShowNotification &&
          other.hasRequestedPermission == hasRequestedPermission &&
          other.channelState == channelState &&
          other.notificationManagerAvailable == notificationManagerAvailable &&
          other.errorCategory == errorCategory;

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
  );
}

enum WorkoutScheduleSyncStatus {
  scheduled('scheduled'),
  cancelled('cancelled'),
  scheduleFailed('schedule_failed'),
  unavailable('unavailable');

  const WorkoutScheduleSyncStatus(this.id);

  final String id;

  static WorkoutScheduleSyncStatus fromId(Object? value) {
    if (value is! String) return WorkoutScheduleSyncStatus.unavailable;
    for (final status in values) {
      if (status.id == value &&
          status != WorkoutScheduleSyncStatus.unavailable) {
        return status;
      }
    }
    return WorkoutScheduleSyncStatus.unavailable;
  }
}

enum WorkoutPlanReason {
  slotToday('slot_today'),
  nextSelectedDay('next_selected_day'),
  noActiveOwner('no_active_owner'),
  invalidSettings('invalid_settings'),
  remindersDisabled('reminders_disabled'),
  noSelectedWeekdays('no_selected_weekdays'),
  completedToday('completed_today'),
  noValidSlotsInWindow('no_valid_slots_in_window');

  const WorkoutPlanReason(this.id);

  final String id;

  static WorkoutPlanReason? fromId(Object? value) {
    if (value is! String) return null;
    for (final reason in values) {
      if (reason.id == value) return reason;
    }
    return null;
  }
}

/// Native runtime metadata and daily randomized slots state returned in
/// `WorkoutReminderChannelHandler.buildStateMap()['runtimeState']`.
@immutable
final class WorkoutReminderRuntimeState {
  WorkoutReminderRuntimeState({
    this.lastFiredDateKey,
    this.lastFiredSlotEpochMs,
    this.nextPlannedTriggerEpochMs,
    this.lastScheduledRevision,
    this.dailySlotsDateKey,
    List<int>? dailySlotsEpochMs,
    this.completionSnapshot,
  }) : dailySlotsEpochMs = dailySlotsEpochMs == null
           ? null
           : List<int>.unmodifiable(dailySlotsEpochMs);

  const WorkoutReminderRuntimeState.empty()
    : lastFiredDateKey = null,
      lastFiredSlotEpochMs = null,
      nextPlannedTriggerEpochMs = null,
      lastScheduledRevision = null,
      dailySlotsDateKey = null,
      dailySlotsEpochMs = null,
      completionSnapshot = null;

  final String? lastFiredDateKey;
  final int? lastFiredSlotEpochMs;
  final int? nextPlannedTriggerEpochMs;
  final int? lastScheduledRevision;
  final String? dailySlotsDateKey;
  final List<int>? dailySlotsEpochMs;
  final WorkoutReminderDailyCompletionSnapshot? completionSnapshot;

  static WorkoutReminderRuntimeState? fromChannelMap(
    Map<Object?, Object?> map,
  ) {
    final rawLastFiredDate = map['lastFiredDateKey'];
    if (rawLastFiredDate != null && rawLastFiredDate is! String) return null;
    final lastFiredDateKey = rawLastFiredDate is String
        ? normalizeWorkoutReminderIsoDate(rawLastFiredDate)
        : null;
    if (rawLastFiredDate != null && lastFiredDateKey == null) return null;

    final rawDailySlotsDate = map['dailySlotsDateKey'];
    if (rawDailySlotsDate != null && rawDailySlotsDate is! String) return null;
    final dailySlotsDateKey = rawDailySlotsDate is String
        ? normalizeWorkoutReminderIsoDate(rawDailySlotsDate)
        : null;
    if (rawDailySlotsDate != null && dailySlotsDateKey == null) return null;

    final rawSlots = map['dailySlotsEpochMs'];
    List<int>? dailySlotsEpochMs;
    if (rawSlots != null) {
      if (rawSlots is! List<Object?>) return null;
      final parsedSlots = <int>[];
      for (final item in rawSlots) {
        final slot = _readPositiveInt(item);
        if (slot == null) return null;
        parsedSlots.add(slot);
      }
      dailySlotsEpochMs = List<int>.unmodifiable(parsedSlots);
    }

    final rawSnapshot = map['completionSnapshot'];
    WorkoutReminderDailyCompletionSnapshot? completionSnapshot;
    if (rawSnapshot != null) {
      if (rawSnapshot is! Map<Object?, Object?>) return null;
      completionSnapshot =
          WorkoutReminderDailyCompletionSnapshot.fromChannelMap(rawSnapshot);
      if (completionSnapshot == null) return null;
    }

    return WorkoutReminderRuntimeState(
      lastFiredDateKey: lastFiredDateKey,
      lastFiredSlotEpochMs: _readPositiveInt(map['lastFiredSlotEpochMs']),
      nextPlannedTriggerEpochMs: _readPositiveInt(
        map['nextPlannedTriggerEpochMs'],
      ),
      lastScheduledRevision: _readPositiveInt(map['lastScheduledRevision']),
      dailySlotsDateKey: dailySlotsDateKey,
      dailySlotsEpochMs: dailySlotsEpochMs,
      completionSnapshot: completionSnapshot,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkoutReminderRuntimeState &&
          other.lastFiredDateKey == lastFiredDateKey &&
          other.lastFiredSlotEpochMs == lastFiredSlotEpochMs &&
          other.nextPlannedTriggerEpochMs == nextPlannedTriggerEpochMs &&
          other.lastScheduledRevision == lastScheduledRevision &&
          other.dailySlotsDateKey == dailySlotsDateKey &&
          listEquals(other.dailySlotsEpochMs, dailySlotsEpochMs) &&
          other.completionSnapshot == completionSnapshot;

  @override
  int get hashCode => Object.hash(
    lastFiredDateKey,
    lastFiredSlotEpochMs,
    nextPlannedTriggerEpochMs,
    lastScheduledRevision,
    dailySlotsDateKey,
    dailySlotsEpochMs == null ? null : Object.hashAll(dailySlotsEpochMs!),
    completionSnapshot,
  );
}

/// Complete typed scheduling and permission snapshot returned by native Android
/// `WorkoutReminderChannelHandler.buildStateMap()`.
@immutable
final class WorkoutReminderState {
  const WorkoutReminderState({
    required this.isSchemaSupported,
    required this.hasActiveOwner,
    required this.activeOwnerUserId,
    required this.scheduleStatus,
    required this.hasPendingAlarm,
    required this.planReason,
    required this.nextTriggerEpochMs,
    required this.nextTriggerDateKey,
    required this.isTodayScheduled,
    required this.isCompletedToday,
    required this.settings,
    required this.runtimeState,
    required this.permission,
    this.errorCategory,
  });

  const WorkoutReminderState.unavailable()
    : isSchemaSupported = false,
      hasActiveOwner = false,
      activeOwnerUserId = null,
      scheduleStatus = WorkoutScheduleSyncStatus.unavailable,
      hasPendingAlarm = false,
      planReason = null,
      nextTriggerEpochMs = null,
      nextTriggerDateKey = null,
      isTodayScheduled = false,
      isCompletedToday = false,
      settings = null,
      runtimeState = const WorkoutReminderRuntimeState.empty(),
      permission = const WorkoutNotificationPermissionSnapshot.unavailable(),
      errorCategory = null;

  final bool isSchemaSupported;
  final bool hasActiveOwner;
  final String? activeOwnerUserId;
  final WorkoutScheduleSyncStatus scheduleStatus;
  final bool hasPendingAlarm;
  final WorkoutPlanReason? planReason;
  final int? nextTriggerEpochMs;
  final String? nextTriggerDateKey;
  final bool isTodayScheduled;
  final bool isCompletedToday;
  final WorkoutReminderSettings? settings;
  final WorkoutReminderRuntimeState runtimeState;
  final WorkoutNotificationPermissionSnapshot permission;
  final String? errorCategory;

  /// Parses the native `buildStateMap()` payload defensively.
  ///
  /// When [allowErrorPayload] is `true`, accepts `"ok": false` so partial state
  /// attached to a `scheduling_failed` `PlatformException` is preserved.
  static WorkoutReminderState? fromChannelMap(
    Map<Object?, Object?> map, {
    bool allowErrorPayload = false,
  }) {
    final rawOk = map['ok'];
    if (!allowErrorPayload && rawOk == false) {
      return null;
    }

    final isSchemaSupported = map['isSchemaSupported'];
    final hasActiveOwner = map['hasActiveOwner'];
    final scheduleStatus = WorkoutScheduleSyncStatus.fromId(
      map['scheduleStatus'],
    );
    final hasPendingAlarm = map['hasPendingAlarm'];
    final isTodayScheduled = map['isTodayScheduled'];
    final isCompletedToday = map['isCompletedToday'];
    final rawPermission = map['permission'];

    if (isSchemaSupported is! bool ||
        hasActiveOwner is! bool ||
        scheduleStatus == WorkoutScheduleSyncStatus.unavailable ||
        hasPendingAlarm is! bool ||
        isTodayScheduled is! bool ||
        isCompletedToday is! bool ||
        rawPermission is! Map<Object?, Object?>) {
      return null;
    }

    final rawOwner = map['activeOwnerUserId'];
    if (rawOwner != null && rawOwner is! String) return null;
    final ownerId = rawOwner is String
        ? normalizeWorkoutReminderOwner(rawOwner)
        : null;
    if (rawOwner != null && ownerId == null) return null;

    final rawNextTriggerDate = map['nextTriggerDateKey'];
    if (rawNextTriggerDate != null && rawNextTriggerDate is! String) {
      return null;
    }
    final nextTriggerDateKey = rawNextTriggerDate is String
        ? normalizeWorkoutReminderIsoDate(rawNextTriggerDate)
        : null;
    if (rawNextTriggerDate != null && nextTriggerDateKey == null) return null;

    final rawSettings = map['settings'];
    WorkoutReminderSettings? settings;
    if (rawSettings != null) {
      if (rawSettings is! Map<Object?, Object?>) return null;
      settings = WorkoutReminderSettings.fromChannelMap(rawSettings);
      if (settings == null) return null;
    }

    final rawRuntime = map['runtimeState'];
    final WorkoutReminderRuntimeState runtimeState;
    if (rawRuntime == null) {
      runtimeState = const WorkoutReminderRuntimeState.empty();
    } else if (rawRuntime is Map<Object?, Object?>) {
      final parsedRuntime = WorkoutReminderRuntimeState.fromChannelMap(
        rawRuntime,
      );
      if (parsedRuntime == null) return null;
      runtimeState = parsedRuntime;
    } else {
      return null;
    }

    final rawErrorCategory = map['errorCategory'];

    return WorkoutReminderState(
      isSchemaSupported: isSchemaSupported,
      hasActiveOwner: hasActiveOwner && ownerId != null,
      activeOwnerUserId: ownerId,
      scheduleStatus: scheduleStatus,
      hasPendingAlarm: hasPendingAlarm,
      planReason: WorkoutPlanReason.fromId(map['planReason']),
      nextTriggerEpochMs: _readPositiveInt(map['nextTriggerEpochMs']),
      nextTriggerDateKey: nextTriggerDateKey,
      isTodayScheduled: isTodayScheduled,
      isCompletedToday: isCompletedToday,
      settings: settings,
      runtimeState: runtimeState,
      permission: WorkoutNotificationPermissionSnapshot.fromChannelMap(
        rawPermission,
      ),
      errorCategory: rawErrorCategory is String && rawErrorCategory.isNotEmpty
          ? rawErrorCategory
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkoutReminderState &&
          other.isSchemaSupported == isSchemaSupported &&
          other.hasActiveOwner == hasActiveOwner &&
          other.activeOwnerUserId == activeOwnerUserId &&
          other.scheduleStatus == scheduleStatus &&
          other.hasPendingAlarm == hasPendingAlarm &&
          other.planReason == planReason &&
          other.nextTriggerEpochMs == nextTriggerEpochMs &&
          other.nextTriggerDateKey == nextTriggerDateKey &&
          other.isTodayScheduled == isTodayScheduled &&
          other.isCompletedToday == isCompletedToday &&
          other.settings == settings &&
          other.runtimeState == runtimeState &&
          other.permission == permission &&
          other.errorCategory == errorCategory;

  @override
  int get hashCode => Object.hash(
    isSchemaSupported,
    hasActiveOwner,
    activeOwnerUserId,
    scheduleStatus,
    hasPendingAlarm,
    planReason,
    nextTriggerEpochMs,
    nextTriggerDateKey,
    isTodayScheduled,
    isCompletedToday,
    settings,
    runtimeState,
    permission,
    errorCategory,
  );
}

/// Typed navigation payload delivered when a user taps a workout reminder
/// notification (cold start or warm start).
@immutable
final class WorkoutNotificationDestination {
  const WorkoutNotificationDestination({
    required this.destination,
  });

  static const String destinationWorkouts = 'workouts';

  final String destination;

  bool get isWorkouts => destination == destinationWorkouts;

  static WorkoutNotificationDestination? fromChannelValue(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final rawDestination = raw['destination'];
    if (rawDestination is! String) return null;
    final normalized = rawDestination.trim();
    if (normalized != destinationWorkouts) return null;
    return WorkoutNotificationDestination(destination: normalized);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkoutNotificationDestination &&
          other.destination == destination;

  @override
  int get hashCode => destination.hashCode;
}

Set<int>? _parseIsoWeekdaySet(Object? raw) {
  if (raw is! List<Object?>) return null;
  final result = <int>[];
  for (final item in raw) {
    final day = _readInt(item);
    if (day == null || !isValidWorkoutIsoWeekday(day)) return null;
    result.add(day);
  }
  result.sort();
  return Set<int>.unmodifiable(result.toSet());
}

int? _readInt(Object? raw) => raw is int ? raw : null;

int? _readPositiveInt(Object? raw) {
  final value = _readInt(raw);
  if (value == null || value <= 0) return null;
  return value;
}
