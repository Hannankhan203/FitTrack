import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/progress/domain/tracking_schedule.dart';
import 'package:fittrack/features/progress/domain/weekly_progress_analytics.dart';
import 'package:fittrack/features/progress/presentation/weekly_progress_section.dart';
import 'package:fittrack/features/settings/domain/tracking_schedule_preference.dart';
import 'package:fittrack/features/settings/presentation/tracking_preferences_controller.dart';

void main() {
  // Reference week: Mon 2026-12-21 .. Sun 2026-12-27.
  final mon = DateTime.utc(2026, 12, 21);
  final tue = DateTime.utc(2026, 12, 22);
  final wed = DateTime.utc(2026, 12, 23);
  final thu = DateTime.utc(2026, 12, 24);
  final fri = DateTime.utc(2026, 12, 25);
  final sat = DateTime.utc(2026, 12, 26);
  final sun = DateTime.utc(2026, 12, 27);

  HomeDashboardWeeklyDay emptyDay(DateTime date) =>
      HomeDashboardWeeklyDay(date: date);

  HomeDashboardWeeklySummary buildWeek({
    required List<HomeDashboardWeeklyDay> days,
    int? stepsGoal,
    int? hydrationGoalMl,
    bool workoutsAvailable = true,
    bool cardioAvailable = true,
    bool nutritionAvailable = true,
    bool hydrationAvailable = true,
    bool stepsAvailable = true,
    bool weightAvailable = true,
    bool workoutsPartial = false,
    bool cardioPartial = false,
    bool nutritionPartial = false,
    bool hydrationPartial = false,
    bool stepsPartial = false,
    bool weightPartial = false,
  }) => HomeDashboardWeeklySummary(
    from: days.first.date,
    through: days.last.date,
    days: days,
    stepsGoal: stepsGoal,
    hydrationGoalMl: hydrationGoalMl,
    workoutsAvailable: workoutsAvailable,
    cardioAvailable: cardioAvailable,
    nutritionAvailable: nutritionAvailable,
    hydrationAvailable: hydrationAvailable,
    stepsAvailable: stepsAvailable,
    weightAvailable: weightAvailable,
    workoutsPartial: workoutsPartial,
    cardioPartial: cardioPartial,
    nutritionPartial: nutritionPartial,
    hydrationPartial: hydrationPartial,
    stepsPartial: stepsPartial,
    weightPartial: weightPartial,
  );

  WeeklyConsistencyRow rowFor(
    WeeklyConsistencyMatrix matrix,
    WeeklyConsistencyRowKind kind,
  ) => matrix.rows.firstWhere((row) => row.kind == kind);

  group('Daily Consistency schedule integration — domain', () {
    test('unconfigured categories preserve Prompt 1 semantics with zero missed days', () {
      final summary = buildWeek(
        days: [
          HomeDashboardWeeklyDay(
            date: mon,
            completedStrengthWorkouts: 1,
            nutritionEntries: 3,
            consumedCaloriesKcal: 2100,
            steps: 10500,
            hydrationMl: 2500,
            latestWeightKg: 72.4,
          ),
          emptyDay(tue),
          emptyDay(wed),
          emptyDay(thu),
          emptyDay(fri),
        ],
        stepsGoal: 10000,
        hydrationGoalMl: 2000,
      );

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 5,
        today: fri,
        scheduleResolver: (_, _) => const UnconfiguredTrackingSchedule(),
      ).consistencyMatrix;

      expect(
        rowFor(matrix, WeeklyConsistencyRowKind.training).summaryLabel,
        '1/5 logged',
      );
      expect(
        rowFor(matrix, WeeklyConsistencyRowKind.nutrition).summaryLabel,
        '1/5 logged',
      );
      expect(
        rowFor(matrix, WeeklyConsistencyRowKind.steps).summaryLabel,
        '1/5 logged · 1 hit',
      );
      expect(
        rowFor(matrix, WeeklyConsistencyRowKind.hydration).summaryLabel,
        '1/5 logged · 1 hit',
      );
      expect(
        rowFor(matrix, WeeklyConsistencyRowKind.weight).summaryLabel,
        '1/5 logged',
      );

      for (final row in matrix.rows) {
        expect(row.missedDays, 0);
        expect(row.hasMissed, isFalse);
        expect(row.scheduleActive, isFalse);
      }
    });

    test('flexible weekly tracks completion without marking individual days missed', () {
      final summary = buildWeek(
        days: [
          HomeDashboardWeeklyDay(date: mon, completedStrengthWorkouts: 1),
          emptyDay(tue),
          HomeDashboardWeeklyDay(date: wed, cardioActivities: 1),
          emptyDay(thu),
          emptyDay(fri),
          emptyDay(sat),
          emptyDay(sun),
        ],
      );

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 7,
        today: DateTime.utc(2026, 12, 28),
        scheduleResolver: (kind, _) => kind == WeeklyConsistencyRowKind.training
            ? FlexibleWeeklyTrackingSchedule(daysPerWeek: 3, effectiveFrom: mon)
            : const UnconfiguredTrackingSchedule(),
      ).consistencyMatrix;

      final training = rowFor(matrix, WeeklyConsistencyRowKind.training);
      expect(training.scheduleActive, isTrue);
      expect(training.scheduleKind, TrackingScheduleKind.flexibleWeekly);
      expect(training.expectedDays, 3);
      expect(training.bonusDays, 0);
      expect(training.missedDays, 0);
      expect(training.hasMissed, isFalse);
      expect(training.summaryLabel, '2/3 planned');
      expect(
        training.cells.where(
          (cell) => cell.status == WeeklyConsistencyStatus.notRecorded,
        ),
        hasLength(5),
      );
    });

    test('flexible weekly marks logged days beyond target as bonus', () {
      final summary = buildWeek(
        days: [
          HomeDashboardWeeklyDay(date: mon, completedStrengthWorkouts: 1),
          HomeDashboardWeeklyDay(date: tue, completedStrengthWorkouts: 1),
          HomeDashboardWeeklyDay(date: wed, cardioActivities: 1),
          HomeDashboardWeeklyDay(date: thu, completedStrengthWorkouts: 1),
          emptyDay(fri),
          emptyDay(sat),
          emptyDay(sun),
        ],
      );

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 7,
        today: DateTime.utc(2026, 12, 28),
        scheduleResolver: (kind, _) => kind == WeeklyConsistencyRowKind.training
            ? FlexibleWeeklyTrackingSchedule(daysPerWeek: 3, effectiveFrom: mon)
            : const UnconfiguredTrackingSchedule(),
      ).consistencyMatrix;

      final training = rowFor(matrix, WeeklyConsistencyRowKind.training);
      expect(training.bonusDays, 1);
      expect(training.summaryLabel, '4/3 planned · 1 bonus');
      expect(training.cells[0].isBonus, isFalse);
      expect(training.cells[1].isBonus, isFalse);
      expect(training.cells[2].isBonus, isFalse);
      expect(training.cells[3].isBonus, isTrue);
    });

    test('fixed weekdays tracks scheduled completion, missed past days, rest neutrality, and bonus rest logging independently', () {
      // Mon/Wed/Fri scheduled; today is Thu Dec 24.
      // Mon logged, Tue rest day logged (bonus!), Wed unlogged (missed!), Fri upcoming (beyond summary).
      final summary = buildWeek(
        days: [
          HomeDashboardWeeklyDay(date: mon, completedStrengthWorkouts: 1),
          HomeDashboardWeeklyDay(date: tue, cardioActivities: 1),
          emptyDay(wed),
          emptyDay(thu),
        ],
      );

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 4,
        today: thu,
        scheduleResolver: (kind, _) => kind == WeeklyConsistencyRowKind.training
            ? FixedWeekdaysTrackingSchedule(
                weekdays: const {
                  DateTime.monday,
                  DateTime.wednesday,
                  DateTime.friday,
                },
                effectiveFrom: mon,
              )
            : const UnconfiguredTrackingSchedule(),
      ).consistencyMatrix;

      final training = rowFor(matrix, WeeklyConsistencyRowKind.training);
      expect(training.scheduleKind, TrackingScheduleKind.fixedWeekdays);
      expect(training.scheduledLoggedDays, 1);
      expect(training.missedDays, 1);
      expect(training.elapsedScheduledDays, 2);
      expect(training.upcomingScheduledDays, 1);
      expect(training.bonusDays, 1);
      // Rest-day bonus on Tuesday must NOT hide Wednesday's missed day.
      expect(training.cells[1].isBonus, isTrue);
      expect(training.cells[1].isScheduled, isFalse);
      expect(training.cells[2].status, WeeklyConsistencyStatus.missed);
      expect(training.cells[3].status, WeeklyConsistencyStatus.notScheduled);
      expect(training.summaryLabel, '1/2 scheduled · 1 upcoming · 1 bonus');
    });

    test(
      'today unlogged and future scheduled days remain upcoming, never missed',
      () {
        // Mon/Wed/Fri scheduled; today is Wed Dec 23 (unlogged).
        final summary = buildWeek(
          days: [
            HomeDashboardWeeklyDay(date: mon, latestWeightKg: 70.2),
            emptyDay(tue),
            emptyDay(wed),
          ],
        );

        final matrix = WeeklyProgressAnalytics(
          current: summary,
          previous: null,
          comparisonDayCount: 3,
          today: wed,
          scheduleResolver: (kind, _) => kind == WeeklyConsistencyRowKind.weight
              ? FixedWeekdaysTrackingSchedule(
                  weekdays: const {
                    DateTime.monday,
                    DateTime.wednesday,
                    DateTime.friday,
                  },
                  effectiveFrom: mon,
                )
              : const UnconfiguredTrackingSchedule(),
        ).consistencyMatrix;

        final weight = rowFor(matrix, WeeklyConsistencyRowKind.weight);
        expect(weight.missedDays, 0);
        expect(weight.cells[2].status, WeeklyConsistencyStatus.upcoming);
        expect(weight.upcomingScheduledDays, 2); // Wed (today) + Fri (future)
        expect(weight.summaryLabel, '1/1 scheduled · 2 upcoming');
      },
    );

    test(
      'numeric goal achievement remains separate from schedule adherence',
      () {
        // Steps: 5/5 planned, 3 hit. Hydration: 4/3 planned, 1 bonus, 3 hit.
        final summary = buildWeek(
          days: [
            HomeDashboardWeeklyDay(date: mon, steps: 10000, hydrationMl: 2500),
            HomeDashboardWeeklyDay(date: tue, steps: 10200, hydrationMl: 2100),
            HomeDashboardWeeklyDay(date: wed, steps: 11000, hydrationMl: 2200),
            HomeDashboardWeeklyDay(date: thu, steps: 6000, hydrationMl: 1200),
            HomeDashboardWeeklyDay(date: fri, steps: 7000),
            emptyDay(sat),
            emptyDay(sun),
          ],
          stepsGoal: 10000,
          hydrationGoalMl: 2000,
        );

        final matrix = WeeklyProgressAnalytics(
          current: summary,
          previous: null,
          comparisonDayCount: 7,
          today: DateTime.utc(2026, 12, 28),
          scheduleResolver: (kind, _) => switch (kind) {
            WeeklyConsistencyRowKind.steps => FlexibleWeeklyTrackingSchedule(
              daysPerWeek: 5,
              effectiveFrom: mon,
            ),
            WeeklyConsistencyRowKind.hydration =>
              FlexibleWeeklyTrackingSchedule(
                daysPerWeek: 3,
                effectiveFrom: mon,
              ),
            _ => const UnconfiguredTrackingSchedule(),
          },
        ).consistencyMatrix;

        expect(
          rowFor(matrix, WeeklyConsistencyRowKind.steps).summaryLabel,
          '5/5 planned · 3 hit',
        );
        expect(
          rowFor(matrix, WeeklyConsistencyRowKind.hydration).summaryLabel,
          '4/3 planned · 1 bonus · 3 hit',
        );
      },
    );

    test('effective-dated history protects prior weeks, next-Monday edits, and clearing', () {
      final history = TrackingScheduleHistory.fromEntries([
        TrackingScheduleEntry(
          id: '123e4567-e89b-42d3-a456-426614174010',
          userId: '123e4567-e89b-42d3-a456-426614174001',
          category: TrackingScheduleCategory.training,
          schedule: FixedWeekdaysTrackingSchedule(
            weekdays: const {
              DateTime.monday,
              DateTime.wednesday,
              DateTime.friday,
            },
            effectiveFrom: DateTime.utc(2026, 12, 21),
          ),
          createdAt: DateTime.utc(2026, 12, 18),
          updatedAt: DateTime.utc(2026, 12, 18),
        ),
        TrackingScheduleEntry(
          id: '123e4567-e89b-42d3-a456-426614174011',
          userId: '123e4567-e89b-42d3-a456-426614174001',
          category: TrackingScheduleCategory.training,
          schedule: UnconfiguredTrackingSchedule.fromDate(
            DateTime.utc(2026, 12, 28),
          ),
          createdAt: DateTime.utc(2026, 12, 23),
          updatedAt: DateTime.utc(2026, 12, 23),
        ),
      ]);

      TrackingSchedule resolver(WeeklyConsistencyRowKind kind, DateTime date) =>
          kind == WeeklyConsistencyRowKind.training
          ? history.resolveForDate(TrackingScheduleCategory.training, date)
          : const UnconfiguredTrackingSchedule();

      // Week BEFORE Dec 21 -> remains unconfigured.
      final priorWeek = buildWeek(
        days: [
          for (var i = 0; i < 7; i++) emptyDay(DateTime.utc(2026, 12, 14 + i)),
        ],
      );
      final priorRow = rowFor(
        WeeklyProgressAnalytics(
          current: priorWeek,
          previous: null,
          comparisonDayCount: 7,
          today: DateTime.utc(2026, 12, 23),
          scheduleResolver: resolver,
        ).consistencyMatrix,
        WeeklyConsistencyRowKind.training,
      );
      expect(priorRow.scheduleActive, isFalse);
      expect(priorRow.summaryLabel, '0/7 logged');

      // Active week Dec 21..27 -> NOT affected by next-Monday clear on Dec 28.
      final activeWeek = buildWeek(
        days: [
          HomeDashboardWeeklyDay(date: mon, completedStrengthWorkouts: 1),
          emptyDay(tue),
          emptyDay(wed),
          emptyDay(thu),
          emptyDay(fri),
          emptyDay(sat),
          emptyDay(sun),
        ],
      );
      final activeRow = rowFor(
        WeeklyProgressAnalytics(
          current: activeWeek,
          previous: null,
          comparisonDayCount: 7,
          today: DateTime.utc(2026, 12, 28),
          scheduleResolver: resolver,
        ).consistencyMatrix,
        WeeklyConsistencyRowKind.training,
      );
      expect(activeRow.scheduleKind, TrackingScheduleKind.fixedWeekdays);
      expect(activeRow.summaryLabel, '1/3 scheduled');

      // Week FROM Dec 28 -> cleared, returns to unconfigured.
      final clearedWeek = buildWeek(
        days: [
          for (var i = 0; i < 7; i++) emptyDay(DateTime.utc(2026, 12, 28 + i)),
        ],
      );
      final clearedRow = rowFor(
        WeeklyProgressAnalytics(
          current: clearedWeek,
          previous: null,
          comparisonDayCount: 7,
          today: DateTime.utc(2027, 1, 5),
          scheduleResolver: resolver,
        ).consistencyMatrix,
        WeeklyConsistencyRowKind.training,
      );
      expect(clearedRow.scheduleActive, isFalse);
      expect(clearedRow.missedDays, 0);
      expect(clearedRow.summaryLabel, '0/7 logged');
    });

    test('partial and unavailable data never create missed days', () {
      final summary = buildWeek(
        days: [emptyDay(mon), emptyDay(tue), emptyDay(wed)],
        workoutsAvailable: false,
        cardioAvailable: false,
        stepsPartial: true,
      );

      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 3,
        today: thu,
        scheduleResolver: (_, _) => FixedWeekdaysTrackingSchedule(
          weekdays: const {
            DateTime.monday,
            DateTime.tuesday,
            DateTime.wednesday,
          },
          effectiveFrom: mon,
        ),
      ).consistencyMatrix;

      final training = rowFor(matrix, WeeklyConsistencyRowKind.training);
      expect(training.available, isFalse);
      expect(training.summaryLabel, 'Unavailable');
      expect(training.missedDays, 0);

      final steps = rowFor(matrix, WeeklyConsistencyRowKind.steps);
      expect(steps.missedDays, 0);
      expect(
        steps.cells.every(
          (cell) => cell.status == WeeklyConsistencyStatus.partial,
        ),
        isTrue,
      );
    });

    test('fixed schedule with zero elapsed days never displays 0/0', () {
      // Only Tuesday/Thursday elapsed, scheduled Friday only.
      final summary = buildWeek(days: [emptyDay(mon), emptyDay(tue)]);
      final matrix = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 2,
        today: tue,
        scheduleResolver: (kind, _) => kind == WeeklyConsistencyRowKind.weight
            ? FixedWeekdaysTrackingSchedule(
                weekdays: const {DateTime.friday},
                effectiveFrom: mon,
              )
            : const UnconfiguredTrackingSchedule(),
      ).consistencyMatrix;

      final weight = rowFor(matrix, WeeklyConsistencyRowKind.weight);
      expect(weight.summaryLabel, '1 upcoming');
      expect(weight.summaryLabel.contains('0/0'), isFalse);
    });
  });

  group('Daily Consistency schedule integration — widget & accessibility', () {
    testWidgets(
      'renders schedule labels, semantics, manage action, error banner, and narrow layouts cleanly',
      (tester) async {
        final summary = buildWeek(
          days: [
            HomeDashboardWeeklyDay(
              date: mon,
              completedStrengthWorkouts: 1,
              steps: 10500,
            ),
            HomeDashboardWeeklyDay(date: tue, cardioActivities: 1, steps: 6000),
            HomeDashboardWeeklyDay(date: wed, steps: 11000),
            emptyDay(thu),
          ],
          stepsGoal: 10000,
          hydrationAvailable: false,
        );
        final analytics = WeeklyProgressAnalytics(
          current: summary,
          previous: null,
          comparisonDayCount: 4,
          today: thu,
          scheduleResolver: (kind, _) => switch (kind) {
            WeeklyConsistencyRowKind.training => FixedWeekdaysTrackingSchedule(
              weekdays: const {
                DateTime.monday,
                DateTime.wednesday,
                DateTime.friday,
              },
              effectiveFrom: mon,
            ),
            WeeklyConsistencyRowKind.steps => FlexibleWeeklyTrackingSchedule(
              daysPerWeek: 2,
              effectiveFrom: mon,
            ),
            _ => const UnconfiguredTrackingSchedule(),
          },
        );

        final scheduleError = const TrackingScheduleFailure<void>(
          TrackingScheduleFailureKind.unavailable,
        ).userMessage;

        var manageTapped = 0;
        var retryTapped = 0;

        tester.view.physicalSize = const Size(320, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            FitTrackMotionScope(
              config: const FitTrackMotionConfig(reducedMotion: true),
              child: MaterialApp(
                theme: theme,
                home: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.6),
                  ),
                  child: Scaffold(
                    body: SingleChildScrollView(
                      child: WeeklyProgressSection(
                        analytics: analytics,
                        selectedDate: thu,
                        currentWeekStart: mon,
                        loading: false,
                        error: null,
                        trackingScheduleError: scheduleError,
                        onRetryTrackingSchedules: () => retryTapped++,
                        onOpenTrackingPreferences: () => manageTapped++,
                        onPrevious: () {},
                        onNext: () {},
                        onRetry: () {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(
            find.text('1/2 scheduled · 1 upcoming · 1 bonus'),
            findsOneWidget,
          );
          expect(find.text('3/2 planned · 1 bonus · 2 hit'), findsOneWidget);
          expect(find.text('Rest days stay neutral'), findsOneWidget);
          final errorBanner = find.byKey(
            const Key('daily_consistency_schedule_error'),
          );
          expect(errorBanner, findsOneWidget);
          expect(
            find.descendant(
              of: errorBanner,
              matching: find.textContaining(scheduleError),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: errorBanner,
              matching: find.textContaining('Showing unscheduled totals.'),
            ),
            findsOneWidget,
          );
        }

        await tester.tap(
          find.byKey(const Key('daily_consistency_manage_schedules')),
        );
        final retryFinder = find.byKey(
          const Key('daily_consistency_schedule_retry'),
        );
        await tester.ensureVisible(retryFinder);
        await tester.pumpAndSettle();
        await tester.tap(retryFinder);
        expect(manageTapped, 1);
        expect(retryTapped, 1);

        // Verify screen-reader semantics include schedule roles, bonus markers,
        // numeric goal separation, and avoid duplicate "unavailable".
        final semanticsLabels = tester
            .widgetList<Semantics>(find.byType(Semantics))
            .map((widget) => widget.properties.label ?? '')
            .toList();
        final trainingLabel = semanticsLabels.firstWhere(
          (label) => label.startsWith('Daily activity sessions,'),
        );
        expect(trainingLabel, contains('1/2 scheduled · 1 upcoming · 1 bonus'));
        expect(trainingLabel, contains('bonus'));
        expect(trainingLabel, contains('missed, scheduled'));
        expect(trainingLabel, contains('rest day'));

        final hydrationLabel = semanticsLabels.firstWhere(
          (label) => label.startsWith('Daily hydration,'),
        );
        expect(hydrationLabel, startsWith('Daily hydration, unavailable,'));
        expect(hydrationLabel.contains('Unavailable'), isFalse);
      },
    );

    test('auth account switch clears stale schedules and locked date advances append-only', () async {
      final repo = _FakeRepo(userId: '123e4567-e89b-42d3-a456-426614174001');
      final controller = TrackingPreferencesController(
        repo,
        clock: () => DateTime(2026, 12, 23), // Wed -> next Monday 2026-12-28
      );
      addTearDown(() {
        controller.dispose();
        repo.dispose();
      });

      await controller.load();
      expect(
        controller.effectiveDateForSave(TrackingScheduleCategory.training),
        DateTime.utc(2026, 12, 28),
      );

      controller.setDaysPerWeek(TrackingScheduleCategory.training, 4);
      final savedFirst = await controller.saveCategory(
        TrackingScheduleCategory.training,
      );
      expect(savedFirst, isTrue);
      expect(
        controller.isNextEffectiveDateLocked(TrackingScheduleCategory.training),
        isTrue,
      );
      expect(
        controller.effectiveDateForSave(TrackingScheduleCategory.training),
        DateTime.utc(2027, 1, 4),
      );

      // Switching accounts must immediately wipe prior user's preferences.
      repo.switchUser('123e4567-e89b-42d3-a456-426614174002');
      await Future<void>.delayed(Duration.zero);
      expect(
        controller.latestSavedScheduleFor(TrackingScheduleCategory.training),
        const UnconfiguredTrackingSchedule(),
      );
      expect(
        controller.isNextEffectiveDateLocked(TrackingScheduleCategory.training),
        isFalse,
      );
    });

    testWidgets(
      'unconfigured schedules omit error banner and retry recovers from unavailable loadError',
      (tester) async {
        final summary = buildWeek(
          days: [
            HomeDashboardWeeklyDay(date: mon, completedStrengthWorkouts: 1),
            emptyDay(tue),
            emptyDay(wed),
            emptyDay(thu),
          ],
        );
        final unconfiguredAnalytics = WeeklyProgressAnalytics(
          current: summary,
          previous: null,
          comparisonDayCount: 4,
          today: thu,
          scheduleResolver: (_, _) => const UnconfiguredTrackingSchedule(),
        );

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: WeeklyProgressSection(
                    analytics: unconfiguredAnalytics,
                    selectedDate: thu,
                    currentWeekStart: mon,
                    loading: false,
                    error: null,
                    trackingScheduleError: null,
                    onPrevious: () {},
                    onNext: () {},
                    onRetry: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('daily_consistency_schedule_error')),
          findsNothing,
        );
        expect(find.text('Unlogged days stay neutral'), findsOneWidget);
        expect(find.text('1/4 logged'), findsOneWidget);
        expect(tester.takeException(), isNull);

        final repo = _FakeRepo(userId: '123e4567-e89b-42d3-a456-426614174001');
        await repo.savePreference(
          category: TrackingScheduleCategory.training,
          schedule: FixedWeekdaysTrackingSchedule(
            weekdays: const {
              DateTime.monday,
              DateTime.wednesday,
              DateTime.friday,
            },
            effectiveFrom: mon,
          ),
          effectiveFrom: mon,
        );
        repo.nextLoadFailure = TrackingScheduleFailureKind.unavailable;

        final controller = TrackingPreferencesController(
          repo,
          clock: () => thu,
        );
        addTearDown(() {
          controller.dispose();
          repo.dispose();
        });
        await controller.load();

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: AnimatedBuilder(
                    animation: controller,
                    builder: (context, _) {
                      final analytics = WeeklyProgressAnalytics(
                        current: summary,
                        previous: null,
                        comparisonDayCount: 4,
                        today: thu,
                        scheduleResolver:
                            controller.initialized &&
                                !controller.loading &&
                                controller.loadError == null
                            ? (kind, date) => switch (kind) {
                                WeeklyConsistencyRowKind.training =>
                                  controller.history.resolveForDate(
                                    TrackingScheduleCategory.training,
                                    date,
                                  ),
                                _ => const UnconfiguredTrackingSchedule(),
                              }
                            : null,
                      );
                      return WeeklyProgressSection(
                        analytics: analytics,
                        selectedDate: thu,
                        currentWeekStart: mon,
                        loading: false,
                        error: null,
                        trackingScheduleLoading: controller.loading,
                        trackingScheduleError: controller.loadError,
                        onRetryTrackingSchedules: () =>
                            unawaited(controller.retry()),
                        onPrevious: () {},
                        onNext: () {},
                        onRetry: () {},
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final expectedError = const TrackingScheduleFailure<void>(
          TrackingScheduleFailureKind.unavailable,
        ).userMessage;
        final errorBanner = find.byKey(
          const Key('daily_consistency_schedule_error'),
        );
        expect(errorBanner, findsOneWidget);
        expect(
          find.descendant(
            of: errorBanner,
            matching: find.textContaining(expectedError),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: errorBanner,
            matching: find.textContaining('Showing unscheduled totals.'),
          ),
          findsOneWidget,
        );
        expect(find.text('1/4 logged'), findsOneWidget);

        final retryFinder = find.byKey(
          const Key('daily_consistency_schedule_retry'),
        );
        await tester.ensureVisible(retryFinder);
        await tester.pumpAndSettle();
        await tester.tap(retryFinder);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('daily_consistency_schedule_error')),
          findsNothing,
        );
        expect(find.text('Rest days stay neutral'), findsOneWidget);
        expect(find.text('1/2 scheduled · 1 upcoming'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _FakeRepo implements TrackingSchedulePreferencesRepository {
  _FakeRepo({required this._userId});

  String? _userId;
  final StreamController<String?> _auth = StreamController<String?>.broadcast();
  final List<TrackingScheduleEntry> _entries = [];
  TrackingScheduleFailureKind? nextLoadFailure;
  int _seq = 1;

  void switchUser(String? next) {
    _userId = next;
    _auth.add(next);
  }

  void dispose() => _auth.close();

  @override
  String? get currentUserId => _userId;

  @override
  Stream<String?> get authenticatedUserChanges => _auth.stream;

  @override
  Future<TrackingScheduleResult<TrackingScheduleHistory>> loadHistory() async {
    final failure = nextLoadFailure;
    if (failure != null) {
      nextLoadFailure = null;
      return TrackingScheduleFailure(failure);
    }
    final owner = _userId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    return TrackingScheduleSuccess(
      TrackingScheduleHistory.fromEntries(
        _entries.where((e) => e.userId == owner),
      ),
    );
  }

  @override
  Future<TrackingScheduleResult<TrackingScheduleEntry>> savePreference({
    required TrackingScheduleCategory category,
    required TrackingSchedule schedule,
    required DateTime effectiveFrom,
  }) async {
    final owner = _userId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    final duplicate = _entries.any(
      (e) =>
          e.userId == owner &&
          e.category == category &&
          e.effectiveFrom == effectiveFrom,
    );
    if (duplicate) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.conflict,
      );
    }
    final now = DateTime.utc(2026, 12, 23, 12);
    final entry = TrackingScheduleEntry(
      id: '623e4567-e89b-42d3-a456-${(_seq++).toString().padLeft(12, '0')}',
      userId: owner,
      category: category,
      schedule: schedule,
      createdAt: now,
      updatedAt: now,
    );
    _entries.add(entry);
    return TrackingScheduleSuccess(entry);
  }

  @override
  Future<TrackingScheduleResult<TrackingScheduleEntry>> clearPreference({
    required TrackingScheduleCategory category,
    required DateTime effectiveFrom,
  }) => savePreference(
    category: category,
    schedule: UnconfiguredTrackingSchedule.fromDate(effectiveFrom),
    effectiveFrom: effectiveFrom,
  );
}
