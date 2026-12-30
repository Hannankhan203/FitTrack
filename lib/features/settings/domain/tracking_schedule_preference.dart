import 'package:flutter/foundation.dart';

import '../../progress/domain/tracking_schedule.dart';
import '../../steps/domain/daily_steps_values.dart';

/// Tracking schedule categories aligned with FitTrack's Progress domains.
///
/// Only [training] is currently user-configurable and writable. [nutrition],
/// [steps], [hydration], and [weight] are retained solely so existing stored
/// historical rows continue to decode cleanly without breaking Training history.
enum TrackingScheduleCategory {
  training(
    storageKey: 'training',
    label: 'Training',
    description: 'Strength workouts and cardio sessions',
  ),
  nutrition(
    storageKey: 'nutrition',
    label: 'Nutrition',
    description: 'Meals, calories, and macro logs',
  ),
  steps(storageKey: 'steps', label: 'Steps', description: 'Daily step counts'),
  hydration(
    storageKey: 'hydration',
    label: 'Hydration',
    description: 'Daily water intake',
  ),
  weight(
    storageKey: 'weight',
    label: 'Weight',
    description: 'Body weight check-ins',
  );

  const TrackingScheduleCategory({
    required this.storageKey,
    required this.label,
    required this.description,
  });

  /// Categories that can currently be configured as user-defined weekly
  /// schedules in Settings and written to persistence.
  static const List<TrackingScheduleCategory> configurableCategories = [
    TrackingScheduleCategory.training,
  ];

  final String storageKey;
  final String label;
  final String description;

  /// Whether this category accepts new user-configured schedule writes.
  bool get isConfigurable => this == TrackingScheduleCategory.training;

  static TrackingScheduleCategory fromStorageKey(Object? value) {
    if (value is! String) {
      throw const TrackingSchedulePreferenceValidationException('category');
    }
    for (final category in TrackingScheduleCategory.values) {
      if (category.storageKey == value) return category;
    }
    throw const TrackingSchedulePreferenceValidationException('category');
  }
}

/// Returns the effective date for a newly saved or cleared tracking schedule.
///
/// Effective-date policy:
/// - If [referenceDate] is Monday, returns [referenceDate] (effective today).
/// - Otherwise returns the upcoming Monday so the current week's active
///   schedule stays intact for the remainder of the week.
DateTime nextTrackingScheduleEffectiveDate(DateTime referenceDate) {
  final day = stepsCalendarDate(referenceDate);
  if (day.weekday == DateTime.monday) return day;
  final daysUntilMonday = 8 - day.weekday;
  return DateTime.utc(day.year, day.month, day.day + daysUntilMonday);
}

/// Short Monday-first ISO weekday labels (`1 = Mon .. 7 = Sun`).
String trackingScheduleWeekdayShortLabel(int isoWeekday) =>
    switch (isoWeekday) {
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

/// Human-readable description of a [TrackingSchedule] configuration.
String describeTrackingSchedule(TrackingSchedule schedule) =>
    switch (schedule) {
      UnconfiguredTrackingSchedule() => 'No schedule set',
      FlexibleWeeklyTrackingSchedule(:final daysPerWeek) =>
        daysPerWeek == 1 ? '1 day per week' : '$daysPerWeek days per week',
      FixedWeekdaysTrackingSchedule(:final sortedWeekdays) =>
        sortedWeekdays.map(trackingScheduleWeekdayShortLabel).join(', '),
    };

final class TrackingSchedulePreferenceValidationException implements Exception {
  const TrackingSchedulePreferenceValidationException(this.field);
  final String field;
}

/// Database storage key for [TrackingScheduleKind].
String trackingScheduleKindStorageKey(TrackingScheduleKind kind) =>
    switch (kind) {
      TrackingScheduleKind.unconfigured => 'unconfigured',
      TrackingScheduleKind.flexibleWeekly => 'flexible_weekly',
      TrackingScheduleKind.fixedWeekdays => 'fixed_weekdays',
    };

TrackingScheduleKind trackingScheduleKindFromStorageKey(Object? value) =>
    switch (value) {
      'unconfigured' => TrackingScheduleKind.unconfigured,
      'flexible_weekly' => TrackingScheduleKind.flexibleWeekly,
      'fixed_weekdays' => TrackingScheduleKind.fixedWeekdays,
      _ => throw const TrackingSchedulePreferenceValidationException(
        'schedule_kind',
      ),
    };

/// Immutable persisted record for one effective-dated tracking schedule entry.
@immutable
final class TrackingScheduleEntry {
  TrackingScheduleEntry({
    required this.id,
    required this.userId,
    required this.category,
    required this.schedule,
    required this.createdAt,
    required this.updatedAt,
  }) : effectiveFrom = _requireEffectiveFrom(schedule);

  final String id;
  final String userId;
  final TrackingScheduleCategory category;
  final TrackingSchedule schedule;
  final DateTime effectiveFrom;
  final DateTime createdAt;
  final DateTime updatedAt;

  static DateTime _requireEffectiveFrom(TrackingSchedule schedule) {
    final start = schedule.effectiveFrom;
    if (start == null) {
      throw const TrackingSchedulePreferenceValidationException(
        'effective_from',
      );
    }
    return stepsCalendarDate(start);
  }

  /// Validates and builds the database payload for inserting or updating an
  /// effective-dated preference row.
  static Map<String, dynamic> toDatabaseJson({
    required TrackingScheduleCategory category,
    required TrackingSchedule schedule,
    required DateTime effectiveFrom,
  }) {
    final normalizedDate = stepsCalendarDate(effectiveFrom);
    final payload = <String, dynamic>{
      'category': category.storageKey,
      'schedule_kind': trackingScheduleKindStorageKey(schedule.kind),
      'effective_from': formatStepsDate(normalizedDate),
    };
    switch (schedule) {
      case UnconfiguredTrackingSchedule():
        payload['days_per_week'] = null;
        payload['weekdays'] = null;
      case FlexibleWeeklyTrackingSchedule(:final daysPerWeek):
        if (daysPerWeek < 1 || daysPerWeek > 7) {
          throw const TrackingSchedulePreferenceValidationException(
            'days_per_week',
          );
        }
        payload['days_per_week'] = daysPerWeek;
        payload['weekdays'] = null;
      case FixedWeekdaysTrackingSchedule(:final sortedWeekdays):
        if (sortedWeekdays.isEmpty ||
            sortedWeekdays.any((day) => day < 1 || day > 7)) {
          throw const TrackingSchedulePreferenceValidationException('weekdays');
        }
        payload['days_per_week'] = null;
        payload['weekdays'] = sortedWeekdays;
    }
    return payload;
  }

  factory TrackingScheduleEntry.fromJson(Map<String, dynamic> json) {
    final id = _requiredUuid(json['id'], 'id');
    final userId = _requiredUuid(json['user_id'], 'user_id');
    final category = TrackingScheduleCategory.fromStorageKey(json['category']);
    final kind = trackingScheduleKindFromStorageKey(json['schedule_kind']);
    final effectiveFrom = _parseDateField(json['effective_from']);
    final daysPerWeek = json['days_per_week'];
    final rawWeekdays = json['weekdays'];
    final schedule = switch (kind) {
      TrackingScheduleKind.unconfigured => () {
        if (daysPerWeek != null || rawWeekdays != null) {
          throw const TrackingSchedulePreferenceValidationException(
            'schedule_kind',
          );
        }
        return UnconfiguredTrackingSchedule.fromDate(effectiveFrom);
      }(),
      TrackingScheduleKind.flexibleWeekly => () {
        if (daysPerWeek is! int ||
            daysPerWeek < 1 ||
            daysPerWeek > 7 ||
            rawWeekdays != null) {
          throw const TrackingSchedulePreferenceValidationException(
            'days_per_week',
          );
        }
        return FlexibleWeeklyTrackingSchedule(
          daysPerWeek: daysPerWeek,
          effectiveFrom: effectiveFrom,
        );
      }(),
      TrackingScheduleKind.fixedWeekdays => () {
        if (daysPerWeek != null ||
            rawWeekdays is! List ||
            rawWeekdays.isEmpty) {
          throw const TrackingSchedulePreferenceValidationException('weekdays');
        }
        final weekdays = <int>{};
        for (final value in rawWeekdays) {
          if (value is! int || value < 1 || value > 7 || !weekdays.add(value)) {
            throw const TrackingSchedulePreferenceValidationException(
              'weekdays',
            );
          }
        }
        return FixedWeekdaysTrackingSchedule(
          weekdays: weekdays,
          effectiveFrom: effectiveFrom,
        );
      }(),
    };
    return TrackingScheduleEntry(
      id: id,
      userId: userId,
      category: category,
      schedule: schedule,
      createdAt: _requiredTimestamp(json['created_at'], 'created_at'),
      updatedAt: _requiredTimestamp(json['updated_at'], 'updated_at'),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrackingScheduleEntry &&
          other.id == id &&
          other.userId == userId &&
          other.category == category &&
          other.schedule == schedule &&
          other.effectiveFrom == effectiveFrom &&
          other.createdAt == createdAt &&
          other.updatedAt == updatedAt);

  @override
  int get hashCode => Object.hash(
    id,
    userId,
    category,
    schedule,
    effectiveFrom,
    createdAt,
    updatedAt,
  );
}

/// Complete effective-dated history grouped by [TrackingScheduleCategory].
@immutable
final class TrackingScheduleHistory {
  TrackingScheduleHistory._(
    Map<TrackingScheduleCategory, List<TrackingScheduleEntry>>
    entriesByCategory,
  ) : _entriesByCategory = Map.unmodifiable({
        for (final category in TrackingScheduleCategory.values)
          category: List<TrackingScheduleEntry>.unmodifiable(
            _sortedEntries(entriesByCategory[category] ?? const []),
          ),
      });

  factory TrackingScheduleHistory.empty() =>
      TrackingScheduleHistory._(const {});

  factory TrackingScheduleHistory.fromEntries(
    Iterable<TrackingScheduleEntry> entries,
  ) {
    final grouped = <TrackingScheduleCategory, List<TrackingScheduleEntry>>{};
    for (final entry in entries) {
      (grouped[entry.category] ??= []).add(entry);
    }
    return TrackingScheduleHistory._(grouped);
  }

  final Map<TrackingScheduleCategory, List<TrackingScheduleEntry>>
  _entriesByCategory;

  static List<TrackingScheduleEntry> _sortedEntries(
    Iterable<TrackingScheduleEntry> entries,
  ) {
    final copy = entries.toList();
    copy.sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
    return copy;
  }

  /// Chronological (oldest first) entries for [category].
  List<TrackingScheduleEntry> entriesFor(TrackingScheduleCategory category) =>
      _entriesByCategory[category] ?? const [];

  /// Resolves the schedule active on [date] for [category].
  /// Returns [UnconfiguredTrackingSchedule] when no entry applies.
  TrackingSchedule resolveForDate(
    TrackingScheduleCategory category,
    DateTime date,
  ) => TrackingSchedule.resolveForDate(
    entriesFor(category).map((entry) => entry.schedule),
    date,
  );

  /// Latest scheduled entry whose [effectiveFrom] is strictly after [date],
  /// if any pending change is stored.
  TrackingScheduleEntry? pendingAfter(
    TrackingScheduleCategory category,
    DateTime date,
  ) {
    final target = stepsCalendarDate(date);
    TrackingScheduleEntry? latest;
    for (final entry in entriesFor(category)) {
      if (entry.effectiveFrom.isAfter(target)) {
        if (latest == null ||
            entry.effectiveFrom.isAfter(latest.effectiveFrom)) {
          latest = entry;
        }
      }
    }
    return latest;
  }

  /// Returns a new [TrackingScheduleHistory] with [entry] inserted or
  /// replacing any entry with the same category and [effectiveFrom].
  TrackingScheduleHistory withEntry(TrackingScheduleEntry entry) {
    final updated = <TrackingScheduleCategory, List<TrackingScheduleEntry>>{
      for (final category in TrackingScheduleCategory.values)
        category: entriesFor(category).toList(),
    };
    final list = updated[entry.category]!;
    list.removeWhere(
      (existing) => existing.effectiveFrom == entry.effectiveFrom,
    );
    list.add(entry);
    return TrackingScheduleHistory._(updated);
  }
}

enum TrackingScheduleFailureKind {
  unauthenticated,
  permissionDenied,
  ownershipMismatch,
  invalidData,
  conflict,
  unavailable,
  unexpected,
}

sealed class TrackingScheduleResult<T> {
  const TrackingScheduleResult();
}

final class TrackingScheduleSuccess<T> extends TrackingScheduleResult<T> {
  const TrackingScheduleSuccess(this.value);
  final T value;
}

final class TrackingScheduleFailure<T> extends TrackingScheduleResult<T> {
  const TrackingScheduleFailure(this.kind);
  final TrackingScheduleFailureKind kind;

  String get userMessage => switch (kind) {
    TrackingScheduleFailureKind.unauthenticated =>
      'Sign in to manage tracking preferences.',
    TrackingScheduleFailureKind.permissionDenied ||
    TrackingScheduleFailureKind.ownershipMismatch => 'Your account session changed. Refresh tracking preferences and try again.',
    TrackingScheduleFailureKind.invalidData => 'Choose a valid tracking frequency or at least one weekday before saving.',
    TrackingScheduleFailureKind.conflict => 'A schedule is already saved for this effective date. Existing entries cannot be overwritten.',
    TrackingScheduleFailureKind.unavailable =>
      'Tracking preferences are temporarily unavailable. Please try again.',
    TrackingScheduleFailureKind.unexpected =>
      'Tracking preferences could not be saved right now. Please try again.',
  };
}

abstract interface class TrackingSchedulePreferencesRepository {
  String? get currentUserId;
  Stream<String?> get authenticatedUserChanges;

  Future<TrackingScheduleResult<TrackingScheduleHistory>> loadHistory();

  Future<TrackingScheduleResult<TrackingScheduleEntry>> savePreference({
    required TrackingScheduleCategory category,
    required TrackingSchedule schedule,
    required DateTime effectiveFrom,
  });

  /// Records an effective-dated [UnconfiguredTrackingSchedule] without deleting
  /// prior historical rows.
  Future<TrackingScheduleResult<TrackingScheduleEntry>> clearPreference({
    required TrackingScheduleCategory category,
    required DateTime effectiveFrom,
  });
}

final RegExp _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);

String _requiredUuid(Object? value, String field) {
  if (value is! String || !_uuidPattern.hasMatch(value)) {
    throw TrackingSchedulePreferenceValidationException(field);
  }
  return value;
}

DateTime _parseDateField(Object? value) {
  try {
    return parseStepsDate(value);
  } on DailyStepsValidationException {
    throw const TrackingSchedulePreferenceValidationException('effective_from');
  }
}

DateTime _requiredTimestamp(Object? value, String field) {
  if (value is! String) {
    throw TrackingSchedulePreferenceValidationException(field);
  }
  try {
    return DateTime.parse(value).toUtc();
  } on FormatException {
    throw TrackingSchedulePreferenceValidationException(field);
  }
}
