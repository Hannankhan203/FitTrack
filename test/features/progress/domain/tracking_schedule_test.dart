import 'package:fittrack/features/progress/domain/tracking_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final monday = DateTime.utc(2026, 12, 7);
  final tuesday = DateTime.utc(2026, 12, 8);
  final wednesday = DateTime.utc(2026, 12, 9);
  final thursday = DateTime.utc(2026, 12, 10);
  final friday = DateTime.utc(2026, 12, 11);
  final saturday = DateTime.utc(2026, 12, 12);
  final sunday = DateTime.utc(2026, 12, 13);

  group('UnconfiguredTrackingSchedule', () {
    test('never invents a denominator or marks days as missed', () {
      const schedule = UnconfiguredTrackingSchedule();
      expect(schedule.kind, TrackingScheduleKind.unconfigured);
      expect(schedule.isDateScheduled(monday), isNull);
      expect(schedule.expectedDaysInRange(monday, sunday), isNull);

      final evaluation = TrackingScheduleEvaluator.evaluateRange(
        schedule: schedule,
        from: monday,
        through: sunday,
        today: sunday,
        loggedDates: {monday, thursday},
      );

      expect(evaluation.kind, TrackingScheduleKind.unconfigured);
      expect(evaluation.expectedDays, isNull);
      expect(evaluation.loggedDays, 2);
      expect(evaluation.scheduledLoggedDays, 0);
      expect(evaluation.missedDays, 0);
      expect(evaluation.bonusDays, 0);
      expect(evaluation.upcomingScheduledDays, 0);
      expect(evaluation.notScheduledDays, 0);
      expect(evaluation.isScheduleMet, isFalse);
      expect(evaluation.scheduleSummaryLabel, '2 logged');
      expect(
        evaluation.days
            .where((d) => !d.isLogged)
            .every((d) => d.status == TrackingScheduleDayStatus.notRecorded),
        isTrue,
      );
    });
  });

  group('FlexibleWeeklyTrackingSchedule', () {
    test('supports weekly frequencies of 1, 2, 3, 5, and 7 days', () {
      for (final daysPerWeek in [1, 2, 3, 5, 7]) {
        final schedule = FlexibleWeeklyTrackingSchedule(
          daysPerWeek: daysPerWeek,
        );
        expect(schedule.kind, TrackingScheduleKind.flexibleWeekly);
        expect(schedule.daysPerWeek, daysPerWeek);
        expect(schedule.isDateScheduled(monday), isNull);
        expect(schedule.expectedDaysInRange(monday, sunday), daysPerWeek);
        expect(schedule.expectedDaysInRange(monday, friday), daysPerWeek);

        final evaluation = TrackingScheduleEvaluator.evaluateRange(
          schedule: schedule,
          from: monday,
          through: sunday,
          today: sunday,
          loggedDates: {monday},
        );
        expect(evaluation.expectedDays, daysPerWeek);
        expect(evaluation.missedDays, 0);
        expect(evaluation.scheduleSummaryLabel, '1/$daysPerWeek planned');
        expect(
          evaluation.days
              .where((d) => !d.isLogged)
              .every((d) => d.status == TrackingScheduleDayStatus.notRecorded),
          isTrue,
        );
      }
    });

    test('reports 2/3 planned without marking unlogged days missed', () {
      final schedule = FlexibleWeeklyTrackingSchedule(daysPerWeek: 3);
      final evaluation = TrackingScheduleEvaluator.evaluateRange(
        schedule: schedule,
        from: monday,
        through: sunday,
        today: friday,
        loggedDates: {monday, wednesday},
      );

      expect(evaluation.loggedDays, 2);
      expect(evaluation.scheduledLoggedDays, 2);
      expect(evaluation.expectedDays, 3);
      expect(evaluation.missedDays, 0);
      expect(evaluation.bonusDays, 0);
      expect(evaluation.hasBonus, isFalse);
      expect(evaluation.isScheduleMet, isFalse);
      expect(evaluation.scheduleSummaryLabel, '2/3 planned');
    });

    test('tracks bonus logging when logged days exceed weekly target', () {
      final schedule = FlexibleWeeklyTrackingSchedule(daysPerWeek: 3);
      final evaluation = TrackingScheduleEvaluator.evaluateRange(
        schedule: schedule,
        from: monday,
        through: sunday,
        today: sunday,
        loggedDates: {monday, tuesday, thursday, saturday},
      );

      expect(evaluation.loggedDays, 4);
      expect(evaluation.expectedDays, 3);
      expect(evaluation.bonusDays, 1);
      expect(evaluation.hasBonus, isTrue);
      expect(evaluation.isScheduleMet, isTrue);
      expect(evaluation.missedDays, 0);
      expect(evaluation.scheduleSummaryLabel, '4/3 planned');
      expect(evaluation.days.where((d) => d.isBonus).map((d) => d.date), [
        saturday,
      ]);
    });

    test('does not prorate ranges longer than a single 7-day week', () {
      final schedule = FlexibleWeeklyTrackingSchedule(daysPerWeek: 3);
      expect(
        schedule.expectedDaysInRange(monday, DateTime.utc(2026, 12, 20)),
        isNull,
      );
    });
  });

  group('FixedWeekdaysTrackingSchedule', () {
    test('uses ISO weekday numbering (Monday = 1 through Sunday = 7)', () {
      final training = FixedWeekdaysTrackingSchedule(
        weekdays: {DateTime.monday, DateTime.wednesday, DateTime.friday},
      );
      expect(training.sortedWeekdays, [1, 3, 5]);
      expect(training.isDateScheduled(monday), isTrue);
      expect(training.isDateScheduled(tuesday), isFalse);
      expect(training.isDateScheduled(wednesday), isTrue);
      expect(training.isDateScheduled(thursday), isFalse);
      expect(training.isDateScheduled(friday), isTrue);
      expect(training.isDateScheduled(saturday), isFalse);
      expect(training.isDateScheduled(sunday), isFalse);
      expect(training.expectedDaysInRange(monday, sunday), 3);

      final daily = FixedWeekdaysTrackingSchedule(
        weekdays: {1, 2, 3, 4, 5, 6, 7},
      );
      expect(daily.expectedDaysInRange(monday, sunday), 7);
    });

    test('evaluates past missed, rest days, and future scheduled days', () {
      final weight = FixedWeekdaysTrackingSchedule(
        weekdays: {DateTime.monday, DateTime.thursday},
      );

      // Completed Monday, missed Thursday (in the past).
      final pastWeek = TrackingScheduleEvaluator.evaluateRange(
        schedule: weight,
        from: monday,
        through: sunday,
        today: friday,
        loggedDates: {monday},
      );
      expect(pastWeek.expectedDays, 2);
      expect(pastWeek.scheduledLoggedDays, 1);
      expect(pastWeek.missedDays, 1);
      expect(pastWeek.upcomingScheduledDays, 0);
      expect(pastWeek.notScheduledDays, 5);
      expect(pastWeek.isScheduleMet, isFalse);
      expect(pastWeek.scheduleSummaryLabel, '1/2 scheduled');
      expect(
        pastWeek.days.firstWhere((d) => d.date == tuesday).status,
        TrackingScheduleDayStatus.notScheduled,
      );
      expect(
        pastWeek.days.firstWhere((d) => d.date == thursday).status,
        TrackingScheduleDayStatus.missed,
      );

      // Same week evaluated on Wednesday: Thursday is still in the future.
      final midWeek = TrackingScheduleEvaluator.evaluateRange(
        schedule: weight,
        from: monday,
        through: sunday,
        today: wednesday,
        loggedDates: {monday},
      );
      expect(midWeek.missedDays, 0);
      expect(midWeek.upcomingScheduledDays, 1);
      expect(
        midWeek.days.firstWhere((d) => d.date == thursday).status,
        TrackingScheduleDayStatus.notRecorded,
      );

      // On Thursday itself: not yet missed.
      expect(
        TrackingScheduleEvaluator.evaluateDay(
          schedule: weight,
          date: thursday,
          today: thursday,
          hasRecord: false,
        ),
        TrackingScheduleDayStatus.notRecorded,
      );
    });

    test('records off-schedule bonus activity without masking missed scheduled days', () {
      final weight = FixedWeekdaysTrackingSchedule(
        weekdays: {DateTime.monday, DateTime.thursday},
      );
      final evaluation = TrackingScheduleEvaluator.evaluateRange(
        schedule: weight,
        from: monday,
        through: sunday,
        today: friday,
        loggedDates: {monday, tuesday},
      );

      expect(evaluation.loggedDays, 2);
      expect(evaluation.scheduledLoggedDays, 1);
      expect(evaluation.bonusDays, 1);
      expect(evaluation.missedDays, 1);
      expect(evaluation.scheduleSummaryLabel, '1/2 scheduled');
      expect(
        evaluation.days.firstWhere((d) => d.date == tuesday).isBonus,
        isTrue,
      );
      expect(
        evaluation.days.firstWhere((d) => d.date == tuesday).status,
        TrackingScheduleDayStatus.logged,
      );
    });

    test('keeps numeric goal achievement separate from schedule adherence', () {
      final schedule = FixedWeekdaysTrackingSchedule(
        weekdays: {DateTime.monday, DateTime.wednesday, DateTime.friday},
      );
      final evaluation = TrackingScheduleEvaluator.evaluateRange(
        schedule: schedule,
        from: monday,
        through: sunday,
        today: sunday,
        loggedDates: {monday, wednesday, friday},
        goalMetDates: {monday},
        belowTargetDates: {wednesday},
      );

      expect(evaluation.isScheduleMet, isTrue);
      expect(evaluation.scheduleSummaryLabel, '3/3 scheduled');
      expect(evaluation.numericGoalEvaluableDays, 2);
      expect(evaluation.numericGoalMetDays, 1);
      expect(
        evaluation.days.firstWhere((d) => d.date == monday).status,
        TrackingScheduleDayStatus.goalMet,
      );
      expect(
        evaluation.days.firstWhere((d) => d.date == wednesday).status,
        TrackingScheduleDayStatus.belowTarget,
      );
      expect(
        evaluation.days.firstWhere((d) => d.date == friday).status,
        TrackingScheduleDayStatus.logged,
      );
    });

    test(
      'treats partial and unavailable sources without marking missed days',
      () {
        final schedule = FixedWeekdaysTrackingSchedule(
          weekdays: {DateTime.monday, DateTime.wednesday},
        );
        final partial = TrackingScheduleEvaluator.evaluateRange(
          schedule: schedule,
          from: monday,
          through: sunday,
          today: sunday,
          loggedDates: {monday},
          sourcePartial: true,
        );
        expect(partial.partial, isTrue);
        expect(partial.missedDays, 0);
        expect(
          partial.days.firstWhere((d) => d.date == wednesday).status,
          TrackingScheduleDayStatus.partial,
        );
        expect(
          partial.days.firstWhere((d) => d.date == tuesday).status,
          TrackingScheduleDayStatus.notScheduled,
        );

        final unavailable = TrackingScheduleEvaluator.evaluateRange(
          schedule: schedule,
          from: monday,
          through: sunday,
          today: sunday,
          loggedDates: {monday},
          sourceAvailable: false,
        );
        expect(unavailable.available, isFalse);
        expect(unavailable.missedDays, 0);
        expect(unavailable.loggedDays, 0);
        expect(unavailable.scheduleSummaryLabel, 'Unavailable');
        expect(
          unavailable.days.every(
            (d) => d.status == TrackingScheduleDayStatus.unavailable,
          ),
          isTrue,
        );
      },
    );
  });

  group('Historical compatibility', () {
    test('leaves periods before effectiveFrom unconfigured without missed or rest days', () {
      final fixed = FixedWeekdaysTrackingSchedule(
        weekdays: {DateTime.monday, DateTime.wednesday, DateTime.friday},
        effectiveFrom: monday,
      );
      final priorMonday = DateTime.utc(2026, 11, 30);
      final priorSunday = DateTime.utc(2026, 12, 6);

      expect(fixed.isActiveOn(priorSunday), isFalse);
      expect(fixed.isActiveOn(monday), isTrue);
      expect(fixed.isDateScheduled(priorMonday), isNull);
      expect(fixed.expectedDaysInRange(priorMonday, priorSunday), isNull);
      expect(
        fixed.effectiveOn(priorSunday),
        const UnconfiguredTrackingSchedule(),
      );

      final priorEval = TrackingScheduleEvaluator.evaluateRange(
        schedule: fixed,
        from: priorMonday,
        through: priorSunday,
        today: sunday,
        loggedDates: {priorMonday},
      );
      expect(priorEval.kind, TrackingScheduleKind.unconfigured);
      expect(priorEval.expectedDays, isNull);
      expect(priorEval.missedDays, 0);
      expect(priorEval.notScheduledDays, 0);
      expect(priorEval.scheduleSummaryLabel, '1 logged');
    });

    test('does not retroactively apply mid-week flexible schedule changes', () {
      final flexible = FlexibleWeeklyTrackingSchedule(
        daysPerWeek: 4,
        effectiveFrom: wednesday,
      );
      expect(flexible.expectedDaysInRange(monday, sunday), isNull);
      final eval = TrackingScheduleEvaluator.evaluateRange(
        schedule: flexible,
        from: monday,
        through: sunday,
        today: sunday,
        loggedDates: {monday, wednesday},
      );
      expect(eval.kind, TrackingScheduleKind.unconfigured);
      expect(eval.missedDays, 0);
      expect(eval.scheduleSummaryLabel, '2 logged');
    });

    test('resolves latest effective-dated entry from history', () {
      final oldSchedule = FlexibleWeeklyTrackingSchedule(
        daysPerWeek: 2,
        effectiveFrom: DateTime.utc(2026, 11, 1),
      );
      final newSchedule = FixedWeekdaysTrackingSchedule(
        weekdays: {DateTime.monday, DateTime.thursday},
        effectiveFrom: monday,
      );
      final cleared = UnconfiguredTrackingSchedule.fromDate(
        DateTime.utc(2027, 1, 1),
      );
      final history = [oldSchedule, newSchedule, cleared];

      expect(
        TrackingSchedule.resolveForDate(history, DateTime.utc(2026, 10, 31)),
        const UnconfiguredTrackingSchedule(),
      );
      expect(
        TrackingSchedule.resolveForDate(history, DateTime.utc(2026, 12, 6)),
        oldSchedule,
      );
      expect(TrackingSchedule.resolveForDate(history, monday), newSchedule);
      expect(
        TrackingSchedule.resolveForDate(history, DateTime.utc(2027, 1, 1)),
        cleared,
      );
    });
  });

  group('Validation, immutability, and value equality', () {
    test(
      'rejects invalid weekly frequencies, weekdays, and inverted ranges',
      () {
        for (final invalid in [-1, 0, 8, 100]) {
          expect(
            () => FlexibleWeeklyTrackingSchedule(daysPerWeek: invalid),
            throwsArgumentError,
          );
        }
        expect(
          () => FixedWeekdaysTrackingSchedule(weekdays: {}),
          throwsArgumentError,
        );
        for (final invalid in [-1, 0, 8]) {
          expect(
            () => FixedWeekdaysTrackingSchedule(weekdays: {invalid}),
            throwsArgumentError,
          );
        }
        expect(
          () => TrackingScheduleEvaluator.evaluateRange(
            schedule: const UnconfiguredTrackingSchedule(),
            from: sunday,
            through: monday,
            today: sunday,
            loggedDates: const {},
          ),
          throwsArgumentError,
        );
      },
    );

    test(
      'defensively copies mutable sets and enforces unmodifiable outputs',
      () {
        final input = {DateTime.monday, DateTime.friday};
        final schedule = FixedWeekdaysTrackingSchedule(weekdays: input);
        input.add(DateTime.sunday);

        expect(schedule.weekdays, {DateTime.monday, DateTime.friday});
        expect(
          () => schedule.weekdays.add(DateTime.tuesday),
          throwsUnsupportedError,
        );
        expect(() => schedule.sortedWeekdays.add(7), throwsUnsupportedError);

        final evaluation = TrackingScheduleEvaluator.evaluateRange(
          schedule: schedule,
          from: monday,
          through: sunday,
          today: sunday,
          loggedDates: {monday},
        );
        expect(() => evaluation.days.clear(), throwsUnsupportedError);
      },
    );

    test('implements deterministic value equality and hashCode', () {
      expect(
        const UnconfiguredTrackingSchedule(),
        const UnconfiguredTrackingSchedule(),
      );
      expect(
        UnconfiguredTrackingSchedule.fromDate(monday),
        UnconfiguredTrackingSchedule.fromDate(
          DateTime.utc(2026, 12, 7, 23, 59),
        ),
      );
      expect(
        FlexibleWeeklyTrackingSchedule(daysPerWeek: 3, effectiveFrom: monday),
        FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 3,
          effectiveFrom: DateTime.utc(2026, 12, 7, 8, 30),
        ),
      );
      expect(
        FlexibleWeeklyTrackingSchedule(daysPerWeek: 3).hashCode,
        FlexibleWeeklyTrackingSchedule(daysPerWeek: 3).hashCode,
      );
      expect(
        FixedWeekdaysTrackingSchedule(
          weekdays: {DateTime.friday, DateTime.monday},
          effectiveFrom: monday,
        ),
        FixedWeekdaysTrackingSchedule(
          weekdays: {DateTime.monday, DateTime.friday},
          effectiveFrom: monday,
        ),
      );
      expect(
        FixedWeekdaysTrackingSchedule(weekdays: {1, 3, 5}).hashCode,
        FixedWeekdaysTrackingSchedule(weekdays: {5, 1, 3}).hashCode,
      );
    });
  });
}
