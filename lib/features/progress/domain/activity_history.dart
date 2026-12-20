import 'package:flutter/foundation.dart';

import '../../cardio/domain/cardio_activity.dart';

/// Categories exposed by the Progress activity timeline.
enum ProgressActivityCategory {
  all('All activities'),
  workouts('Strength workouts'),
  cardio('Cardio activities'),
  steps('Steps'),
  hydration('Hydration'),
  nutrition('Nutrition'),
  weight('Weight'),
  photos('Progress photos');

  const ProgressActivityCategory(this.label);
  final String label;
}

/// One projection of an existing feature record; it is never persisted.
@immutable
final class ProgressActivity {
  const ProgressActivity({
    required this.category,
    required this.recordId,
    required this.calendarDate,
    required this.title,
    required this.description,
    this.occurredAt,
    this.cardioType,
  });

  final ProgressActivityCategory category;
  final String recordId;

  /// A local calendar date for presentation and range grouping.
  final DateTime calendarDate;

  /// Null for date-only sources. Never synthesize a display time from a date.
  final DateTime? occurredAt;
  final String title;
  final String description;

  /// Underlying cardio subtype when [category] is [ProgressActivityCategory.cardio].
  /// Null for non-cardio rows or when subtype information is unavailable.
  final CardioActivityType? cardioType;

  String get stableKey => '${category.name}:$recordId';
}

enum ActivitySourceState { loaded, empty, unavailable, partial }

@immutable
final class ActivityHistoryResult {
  ActivityHistoryResult({
    required Iterable<ProgressActivity> activities,
    required Map<ProgressActivityCategory, ActivitySourceState> sources,
    this.stale = false,
  }) : activities = List.unmodifiable(_orderedUnique(activities)),
       sources = Map.unmodifiable(sources);

  final List<ProgressActivity> activities;
  final Map<ProgressActivityCategory, ActivitySourceState> sources;
  final bool stale;

  bool get isPartial =>
      sources.values.any((state) => state == ActivitySourceState.partial);
  bool get hasUnavailable =>
      sources.values.any((state) => state == ActivitySourceState.unavailable);

  List<ProgressActivity> forCategory(ProgressActivityCategory category) =>
      category == ProgressActivityCategory.all
      ? activities
      : activities.where((item) => item.category == category).toList();
}

List<ProgressActivity> _orderedUnique(Iterable<ProgressActivity> values) {
  final unique = <String, ProgressActivity>{};
  for (final item in values) {
    unique.putIfAbsent(item.stableKey, () => item);
  }
  final result = unique.values.toList()..sort(compareProgressActivities);
  return result;
}

/// Newest first; actual timestamps precede date-only records on the same day.
/// Date-only records use midnight only as a stable sort key and show no time.
int compareProgressActivities(ProgressActivity left, ProgressActivity right) {
  final day = _compareDate(right.calendarDate, left.calendarDate);
  if (day != 0) return day;
  if ((left.occurredAt == null) != (right.occurredAt == null)) {
    return left.occurredAt == null ? 1 : -1;
  }
  if (left.occurredAt != null && right.occurredAt != null) {
    final time = right.occurredAt!.compareTo(left.occurredAt!);
    if (time != 0) return time;
  }
  final category = left.category.index.compareTo(right.category.index);
  return category != 0 ? category : left.recordId.compareTo(right.recordId);
}

int _compareDate(DateTime left, DateTime right) {
  final year = left.year.compareTo(right.year);
  if (year != 0) return year;
  final month = left.month.compareTo(right.month);
  return month != 0 ? month : left.day.compareTo(right.day);
}
