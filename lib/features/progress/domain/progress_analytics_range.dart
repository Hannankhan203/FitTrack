/// Shared historical windows selected by the Progress destination.
enum ProgressAnalyticsRange { sevenDays, thirtyDays, ninetyDays, allHistory }

extension ProgressAnalyticsRangeValues on ProgressAnalyticsRange {
  String get label => switch (this) {
    ProgressAnalyticsRange.sevenDays => '7 days',
    ProgressAnalyticsRange.thirtyDays => '30 days',
    ProgressAnalyticsRange.ninetyDays => '90 days',
    ProgressAnalyticsRange.allHistory => 'All history',
  };

  int? get dayCount => switch (this) {
    ProgressAnalyticsRange.sevenDays => 7,
    ProgressAnalyticsRange.thirtyDays => 30,
    ProgressAnalyticsRange.ninetyDays => 90,
    ProgressAnalyticsRange.allHistory => null,
  };

  /// Inclusive date-only bounds represented as UTC carriers without shifting
  /// the selected local calendar components.
  ({DateTime from, DateTime through}) calendarBounds({
    DateTime? now,
    DateTime? earliestDate,
  }) {
    final local = now ?? DateTime.now();
    final today = DateTime.utc(local.year, local.month, local.day);
    final days = dayCount;
    return (
      from: days == null
          ? earliestDate ?? DateTime.utc(1)
          : today.subtract(Duration(days: days - 1)),
      through: today,
    );
  }

  /// Date-only analytics bounds where fixed windows define an inclusive start
  /// date and [ProgressAnalyticsRange.allHistory] leaves the lower bound open.
  ({DateTime? from, DateTime through}) analyticsBounds({DateTime? now}) {
    final local = now ?? DateTime.now();
    final today = DateTime.utc(local.year, local.month, local.day);
    final days = dayCount;
    return (
      from: days == null ? null : today.subtract(Duration(days: days - 1)),
      through: today,
    );
  }

  /// Timestamp bounds use local midnights and an exclusive next-day end.
  /// All-history requests leave the lower bound open, matching existing
  /// repository contracts.
  ({DateTime? from, DateTime? through}) timestampBounds({DateTime? now}) {
    final local = now ?? DateTime.now();
    final through = DateTime(local.year, local.month, local.day + 1);
    final days = dayCount;
    return (
      from: days == null
          ? null
          : DateTime(local.year, local.month, local.day + 1 - days),
      through: days == null ? null : through,
    );
  }
}
