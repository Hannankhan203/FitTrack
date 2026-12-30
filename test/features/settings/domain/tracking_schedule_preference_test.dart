import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/progress/domain/tracking_schedule.dart';
import 'package:fittrack/features/settings/domain/tracking_schedule_preference.dart';

void main() {
  const userId = '123e4567-e89b-42d3-a456-426614174000';
  const entryId = '223e4567-e89b-42d3-a456-426614174001';
  final timestamp = '2026-12-23T12:00:00.000Z';

  group('nextTrackingScheduleEffectiveDate', () {
    test('returns same day when reference date is Monday', () {
      final monday = DateTime(2026, 12, 28, 23, 59);
      expect(monday.weekday, DateTime.monday);
      expect(
        nextTrackingScheduleEffectiveDate(monday),
        DateTime.utc(2026, 12, 28),
      );
    });

    test('advances Tuesday through Sunday to upcoming Monday', () {
      final cases = <(DateTime, DateTime)>[
        (DateTime(2026, 12, 22), DateTime.utc(2026, 12, 28)), // Tuesday
        (DateTime(2026, 12, 23), DateTime.utc(2026, 12, 28)), // Wednesday
        (DateTime(2026, 12, 24), DateTime.utc(2026, 12, 28)), // Thursday
        (DateTime(2026, 12, 25), DateTime.utc(2026, 12, 28)), // Friday
        (DateTime(2026, 12, 26), DateTime.utc(2026, 12, 28)), // Saturday
        (DateTime(2026, 12, 27), DateTime.utc(2026, 12, 28)), // Sunday
      ];
      for (final (input, expected) in cases) {
        expect(nextTrackingScheduleEffectiveDate(input), expected);
      }
    });

    test('handles month and year rollover cleanly', () {
      final dec30 = DateTime(2026, 12, 30); // Wednesday
      expect(
        nextTrackingScheduleEffectiveDate(dec30),
        DateTime.utc(2027, 1, 4),
      );
    });
  });

  group('TrackingScheduleCategory configurability and legacy decoding', () {
    test('marks Training as the only configurable category', () {
      expect(TrackingScheduleCategory.configurableCategories, [
        TrackingScheduleCategory.training,
      ]);
      expect(TrackingScheduleCategory.training.isConfigurable, isTrue);
      expect(TrackingScheduleCategory.nutrition.isConfigurable, isFalse);
      expect(TrackingScheduleCategory.steps.isConfigurable, isFalse);
      expect(TrackingScheduleCategory.hydration.isConfigurable, isFalse);
      expect(TrackingScheduleCategory.weight.isConfigurable, isFalse);
    });

    test('retains storage key decoding for all five categories', () {
      final expected = <String, TrackingScheduleCategory>{
        'training': TrackingScheduleCategory.training,
        'nutrition': TrackingScheduleCategory.nutrition,
        'steps': TrackingScheduleCategory.steps,
        'hydration': TrackingScheduleCategory.hydration,
        'weight': TrackingScheduleCategory.weight,
      };
      expect(TrackingScheduleCategory.values, hasLength(expected.length));
      for (final entry in expected.entries) {
        final decoded = TrackingScheduleCategory.fromStorageKey(entry.key);
        expect(decoded, entry.value);
        expect(decoded.storageKey, entry.key);
      }
      expect(
        () => TrackingScheduleCategory.fromStorageKey('sleep'),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
      expect(
        () => TrackingScheduleCategory.fromStorageKey(42),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
    });
  });

  group('TrackingScheduleEntry serialization and validation', () {
    test('round-trips unconfigured, flexible weekly, and fixed weekdays', () {
      final date = DateTime.utc(2026, 12, 28);

      final unconfiguredPayload = TrackingScheduleEntry.toDatabaseJson(
        category: TrackingScheduleCategory.steps,
        schedule: UnconfiguredTrackingSchedule.fromDate(date),
        effectiveFrom: date,
      );
      final unconfigured = TrackingScheduleEntry.fromJson({
        ...unconfiguredPayload,
        'id': entryId,
        'user_id': userId,
        'created_at': timestamp,
        'updated_at': timestamp,
      });
      expect(unconfigured.category, TrackingScheduleCategory.steps);
      expect(unconfigured.schedule, isA<UnconfiguredTrackingSchedule>());
      expect(unconfigured.effectiveFrom, date);

      final flexiblePayload = TrackingScheduleEntry.toDatabaseJson(
        category: TrackingScheduleCategory.nutrition,
        schedule: FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 5,
          effectiveFrom: date,
        ),
        effectiveFrom: date,
      );
      final flexible = TrackingScheduleEntry.fromJson({
        ...flexiblePayload,
        'id': entryId,
        'user_id': userId,
        'created_at': timestamp,
        'updated_at': timestamp,
      });
      expect(
        flexible.schedule,
        FlexibleWeeklyTrackingSchedule(daysPerWeek: 5, effectiveFrom: date),
      );

      final fixedPayload = TrackingScheduleEntry.toDatabaseJson(
        category: TrackingScheduleCategory.training,
        schedule: FixedWeekdaysTrackingSchedule(
          weekdays: const {
            DateTime.friday,
            DateTime.monday,
            DateTime.wednesday,
          },
          effectiveFrom: date,
        ),
        effectiveFrom: date,
      );
      expect(fixedPayload['weekdays'], [1, 3, 5]);
      final fixed = TrackingScheduleEntry.fromJson({
        ...fixedPayload,
        'id': entryId,
        'user_id': userId,
        'created_at': timestamp,
        'updated_at': timestamp,
      });
      expect(
        fixed.schedule,
        FixedWeekdaysTrackingSchedule(
          weekdays: const {1, 3, 5},
          effectiveFrom: date,
        ),
      );
    });

    test('rejects invalid frequencies, weekdays, and mismatched shapes', () {
      Map<String, dynamic> baseRow(Map<String, dynamic> overrides) => {
        'id': entryId,
        'user_id': userId,
        'category': 'training',
        'schedule_kind': 'unconfigured',
        'days_per_week': null,
        'weekdays': null,
        'effective_from': '2026-12-28',
        'created_at': timestamp,
        'updated_at': timestamp,
        ...overrides,
      };

      expect(
        () => TrackingScheduleEntry.fromJson(
          baseRow({'schedule_kind': 'flexible_weekly', 'days_per_week': 0}),
        ),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
      expect(
        () => TrackingScheduleEntry.fromJson(
          baseRow({'schedule_kind': 'flexible_weekly', 'days_per_week': 8}),
        ),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
      expect(
        () => TrackingScheduleEntry.fromJson(
          baseRow({
            'schedule_kind': 'flexible_weekly',
            'days_per_week': 3,
            'weekdays': [1],
          }),
        ),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
      expect(
        () => TrackingScheduleEntry.fromJson(
          baseRow({'schedule_kind': 'fixed_weekdays', 'weekdays': <int>[]}),
        ),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
      expect(
        () => TrackingScheduleEntry.fromJson(
          baseRow({
            'schedule_kind': 'fixed_weekdays',
            'weekdays': [0, 3],
          }),
        ),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
      expect(
        () => TrackingScheduleEntry.fromJson(
          baseRow({
            'schedule_kind': 'fixed_weekdays',
            'weekdays': [1, 8],
          }),
        ),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
      expect(
        () => TrackingScheduleEntry.fromJson(
          baseRow({
            'schedule_kind': 'fixed_weekdays',
            'weekdays': [2, 2],
          }),
        ),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
      expect(
        () => TrackingScheduleEntry.fromJson(
          baseRow({'schedule_kind': 'unconfigured', 'days_per_week': 3}),
        ),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
      expect(
        () => TrackingScheduleEntry.fromJson(baseRow({'category': 'sleep'})),
        throwsA(isA<TrackingSchedulePreferenceValidationException>()),
      );
    });
  });

  group('TrackingScheduleHistory resolution', () {
    test('empty history resolves all categories to unconfigured', () {
      final history = TrackingScheduleHistory.empty();
      final date = DateTime.utc(2026, 12, 28);
      for (final category in TrackingScheduleCategory.values) {
        expect(
          history.resolveForDate(category, date),
          const UnconfiguredTrackingSchedule(),
        );
        expect(history.pendingAfter(category, date), isNull);
      }
    });

    test('resolves effective-dated entries independently per category', () {
      final dec07 = DateTime.utc(2026, 12, 7);
      final dec28 = DateTime.utc(2026, 12, 28);
      final created = DateTime.parse(timestamp);

      final history = TrackingScheduleHistory.fromEntries([
        TrackingScheduleEntry(
          id: '223e4567-e89b-42d3-a456-426614174011',
          userId: userId,
          category: TrackingScheduleCategory.training,
          schedule: FixedWeekdaysTrackingSchedule(
            weekdays: const {1, 3, 5},
            effectiveFrom: dec07,
          ),
          createdAt: created,
          updatedAt: created,
        ),
        TrackingScheduleEntry(
          id: '223e4567-e89b-42d3-a456-426614174012',
          userId: userId,
          category: TrackingScheduleCategory.training,
          schedule: UnconfiguredTrackingSchedule.fromDate(dec28),
          createdAt: created,
          updatedAt: created,
        ),
        TrackingScheduleEntry(
          id: '223e4567-e89b-42d3-a456-426614174013',
          userId: userId,
          category: TrackingScheduleCategory.weight,
          schedule: FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 2,
            effectiveFrom: dec07,
          ),
          createdAt: created,
          updatedAt: created,
        ),
      ]);

      expect(
        history.resolveForDate(
          TrackingScheduleCategory.training,
          DateTime.utc(2026, 12, 6),
        ),
        const UnconfiguredTrackingSchedule(),
      );
      expect(
        history.resolveForDate(
          TrackingScheduleCategory.training,
          DateTime.utc(2026, 12, 20),
        ),
        FixedWeekdaysTrackingSchedule(
          weekdays: const {1, 3, 5},
          effectiveFrom: dec07,
        ),
      );
      expect(
        history.resolveForDate(
          TrackingScheduleCategory.training,
          DateTime.utc(2026, 12, 28),
        ),
        UnconfiguredTrackingSchedule.fromDate(dec28),
      );
      expect(
        history
            .pendingAfter(
              TrackingScheduleCategory.training,
              DateTime.utc(2026, 12, 23),
            )
            ?.schedule,
        UnconfiguredTrackingSchedule.fromDate(dec28),
      );
      expect(
        history.resolveForDate(
          TrackingScheduleCategory.weight,
          DateTime.utc(2026, 12, 28),
        ),
        FlexibleWeeklyTrackingSchedule(daysPerWeek: 2, effectiveFrom: dec07),
      );
      expect(
        history.resolveForDate(
          TrackingScheduleCategory.hydration,
          DateTime.utc(2026, 12, 28),
        ),
        const UnconfiguredTrackingSchedule(),
      );
    });
  });
}
