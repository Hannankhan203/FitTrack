import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('weekly range preserves local date semantics for calendar and timestamp data', () {
    final now = DateTime(2026, 12, 10, 23, 45);
    final calendar = ProgressAnalyticsRange.sevenDays.calendarBounds(now: now);
    expect(calendar.from, DateTime.utc(2026, 12, 4));
    expect(calendar.through, DateTime.utc(2026, 12, 10));

    final timestamp = ProgressAnalyticsRange.sevenDays.timestampBounds(
      now: now,
    );
    expect(timestamp.from, DateTime(2026, 12, 4));
    expect(timestamp.through, DateTime(2026, 12, 11));
  });

  test('monthly and 90-day windows are inclusive calendar periods', () {
    final now = DateTime(2026, 3, 1, 12);
    expect(
      ProgressAnalyticsRange.thirtyDays.calendarBounds(now: now).from,
      DateTime.utc(2026, 1, 31),
    );
    expect(
      ProgressAnalyticsRange.ninetyDays.calendarBounds(now: now).from,
      DateTime.utc(2025, 12, 2),
    );
  });

  test(
    'all history has no timestamp lower bound and a supported date origin',
    () {
      final now = DateTime(2026, 3, 1);
      final timestamp = ProgressAnalyticsRange.allHistory.timestampBounds(
        now: now,
      );
      expect(timestamp.from, isNull);
      expect(timestamp.through, isNull);
      final calendar = ProgressAnalyticsRange.allHistory.calendarBounds(
        now: now,
        earliestDate: DateTime.utc(1),
      );
      expect(calendar.from, DateTime.utc(1));
      expect(calendar.through, DateTime.utc(2026, 3, 1));
    },
  );

  test(
    'timestampBounds uses local calendar boundaries without Duration day drift',
    () {
      for (final now in [
        DateTime(2026, 3, 10, 23, 30),
        DateTime(2026, 3, 31, 0, 15),
        DateTime(2026, 11, 2, 0, 15),
      ]) {
        for (final range in const [
          ProgressAnalyticsRange.sevenDays,
          ProgressAnalyticsRange.thirtyDays,
          ProgressAnalyticsRange.ninetyDays,
        ]) {
          final bounds = range.timestampBounds(now: now);
          final expectedThrough = DateTime(now.year, now.month, now.day + 1);
          final days = switch (range) {
            ProgressAnalyticsRange.sevenDays => 7,
            ProgressAnalyticsRange.thirtyDays => 30,
            ProgressAnalyticsRange.ninetyDays => 90,
            ProgressAnalyticsRange.allHistory => 0,
          };
          expect(bounds.through, expectedThrough);
          expect(
            bounds.from,
            DateTime(now.year, now.month, now.day + 1 - days),
          );
          expect(bounds.from!.hour, 0);
          expect(bounds.from!.minute, 0);
          expect(bounds.from!.second, 0);
          expect(bounds.through!.hour, 0);
          expect(bounds.through!.minute, 0);
        }
      }
    },
  );

  test(
    'analyticsBounds leaves allHistory lower bound open while keeping fixed windows bounded',
    () {
      final now = DateTime(2026, 12, 10, 23, 45);
      final sevenDay = ProgressAnalyticsRange.sevenDays.analyticsBounds(
        now: now,
      );
      expect(sevenDay.from, DateTime.utc(2026, 12, 4));
      expect(sevenDay.through, DateTime.utc(2026, 12, 10));

      final thirtyDay = ProgressAnalyticsRange.thirtyDays.analyticsBounds(
        now: now,
      );
      expect(thirtyDay.from, DateTime.utc(2026, 11, 11));
      expect(thirtyDay.through, DateTime.utc(2026, 12, 10));

      final ninetyDay = ProgressAnalyticsRange.ninetyDays.analyticsBounds(
        now: now,
      );
      expect(ninetyDay.from, DateTime.utc(2026, 9, 12));
      expect(ninetyDay.through, DateTime.utc(2026, 12, 10));

      final allHistory = ProgressAnalyticsRange.allHistory.analyticsBounds(
        now: now,
      );
      expect(allHistory.from, isNull);
      expect(allHistory.through, DateTime.utc(2026, 12, 10));
    },
  );
}
