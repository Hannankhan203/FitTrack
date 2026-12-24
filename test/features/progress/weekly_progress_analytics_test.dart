import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/progress/domain/weekly_progress_analytics.dart';
import 'package:fittrack/features/progress/presentation/weekly_progress_section.dart';

void main() {
  test('week bounds start Monday and cross month and year boundaries', () {
    final bounds = WeeklyProgressAnalytics.bounds(
      DateTime(2025, 1, 1),
      now: DateTime(2025, 1, 2),
    );
    expect(bounds.from, DateTime.utc(2024, 12, 30));
    expect(bounds.through, DateTime.utc(2025, 1, 2));
  });

  test('rejects a selected date after local today', () {
    expect(
      () => WeeklyProgressAnalytics.bounds(
        DateTime(2025, 1, 3),
        now: DateTime(2025, 1, 2),
      ),
      throwsArgumentError,
    );
  });

  test('compares same weekdays and withholds percent for a zero baseline', () {
    final now = DateTime(2025, 1, 8);
    final today = DateTime.utc(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final current = _summary(
      monday,
      List.generate(
        today.weekday,
        (i) => _day(
          monday.add(Duration(days: i)),
          steps: i == 0 ? 0 : (i == 2 ? 300 : null),
          strength: i == 0 ? 1 : 0,
        ),
      ),
      through: today,
    );
    final previous = _summary(
      monday.subtract(const Duration(days: 7)),
      List.generate(7, (i) {
        final day = monday
            .subtract(const Duration(days: 7))
            .add(Duration(days: i));
        return _day(day, steps: i == 0 ? 0 : (i == 2 ? 0 : null), strength: 0);
      }),
      through: monday.subtract(const Duration(days: 1)),
    );
    final analytics = WeeklyProgressAnalytics(
      current: current,
      previous: previous,
      comparisonDayCount: current.days.length,
    );

    final strength = analytics.metric(
      WeeklyProgressMetricKind.strengthWorkouts,
    );
    expect(strength.currentTotal, 1);
    expect(strength.previousTotal, 0);
    expect(strength.delta, 1);
    expect(strength.percentChange, isNull);
    final steps = analytics.metric(WeeklyProgressMetricKind.steps);
    expect(steps.currentTotal, 300);
    expect(steps.currentRecordedDays, 2);
    expect(steps.previousTotal, 0);
    expect(steps.percentChange, isNull);
  });

  test('unavailable and partial sources do not report comparisons', () {
    final start = DateTime.utc(2025, 1, 6);
    final current = _summary(
      start,
      List.generate(7, (i) => _day(start.add(Duration(days: i)), steps: i)),
      through: start.add(const Duration(days: 6)),
      stepsPartial: true,
    );
    final previous = _summary(
      start.subtract(const Duration(days: 7)),
      List.generate(
        7,
        (i) => _day(
          start.subtract(const Duration(days: 7)).add(Duration(days: i)),
          steps: 1,
        ),
      ),
      through: start.subtract(const Duration(days: 1)),
    );
    final metric = WeeklyProgressAnalytics(
      current: current,
      previous: previous,
      comparisonDayCount: 7,
    ).metric(WeeklyProgressMetricKind.steps);
    expect(metric.currentTotal, 21);
    expect(metric.partial, isTrue);
    expect(metric.delta, isNull);
    expect(metric.percentChange, isNull);
  });

  test('does not compare totals when recorded-day coverage differs', () {
    final start = DateTime.utc(2025, 1, 6);
    final current = _summary(
      start,
      List.generate(
        7,
        (i) => _day(start.add(Duration(days: i)), steps: i == 1 ? null : 10),
      ),
      through: start.add(const Duration(days: 6)),
    );
    final previousStart = start.subtract(const Duration(days: 7));
    final previous = _summary(
      previousStart,
      List.generate(
        7,
        (i) => _day(previousStart.add(Duration(days: i)), steps: 10),
      ),
      through: previousStart.add(const Duration(days: 6)),
    );
    final metric = WeeklyProgressAnalytics(
      current: current,
      previous: previous,
      comparisonDayCount: 7,
    ).metric(WeeklyProgressMetricKind.steps);
    expect(metric.currentTotal, 60);
    expect(metric.delta, isNull);
    expect(metric.percentChange, isNull);
  });

  testWidgets('weekly controls are accessible and render in both themes', (
    tester,
  ) async {
    final start = DateTime.utc(2025, 1, 6);
    final summary = _summary(
      start,
      List.generate(
        7,
        (i) => _day(start.add(Duration(days: i)), steps: i * 100),
      ),
      through: start.add(const Duration(days: 6)),
    );
    var previousCount = 0;
    var nextCount = 0;
    await tester.binding.setSurfaceSize(const Size(360, 760));
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: ThemeData(
              colorSchemeSeed: Colors.teal,
              brightness: brightness,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: WeeklyProgressSection(
                  analytics: WeeklyProgressAnalytics(
                    current: summary,
                    previous: null,
                    comparisonDayCount: 7,
                  ),
                  selectedDate: DateTime(2025, 1, 8),
                  currentWeekStart: DateTime(2025, 1, 6),
                  loading: false,
                  error: null,
                  onPrevious: () => previousCount++,
                  onNext: () => nextCount++,
                  onRetry: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Weekly progress'), findsOneWidget);
      expect(find.byTooltip('Previous week'), findsOneWidget);
      expect(find.byTooltip('Next week'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Previous week'));
      await tester.pump();
    }
    expect(previousCount, 2);
    expect(nextCount, 0);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
    'weekly comparison names its dates and omits percentage noise on zero baseline',
    (tester) async {
      final start = DateTime.utc(2025, 1, 6);
      final current = _summary(
        start,
        List.generate(
          7,
          (index) => _day(start.add(Duration(days: index)), steps: 1000),
        ),
        through: start.add(const Duration(days: 6)),
      );
      final previousStart = start.subtract(const Duration(days: 7));
      final previous = _summary(
        previousStart,
        List.generate(
          7,
          (index) => _day(previousStart.add(Duration(days: index)), steps: 0),
        ),
        through: start.subtract(const Duration(days: 1)),
      );
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: WeeklyProgressSection(
                  analytics: WeeklyProgressAnalytics(
                    current: current,
                    previous: previous,
                    comparisonDayCount: 7,
                  ),
                  selectedDate: DateTime(2025, 1, 8),
                  currentWeekStart: start,
                  loading: false,
                  error: null,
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

      final localizations = MaterialLocalizations.of(
        tester.element(find.byType(WeeklyProgressSection)),
      );
      final expectedFrom = localizations.formatMediumDate(
        DateTime(2024, 12, 30),
      );
      final expectedThrough = localizations.formatMediumDate(
        DateTime(2025, 1, 5),
      );
      expect(
        find.text(
          'Comparison period (same weekdays): $expectedFrom – $expectedThrough.',
        ),
        findsOneWidget,
      );
      expect(find.text('+7,000 steps vs last wk'), findsOneWidget);
      expect(find.textContaining('previous total 0'), findsNothing);
      expect(find.textContaining('percentage unavailable'), findsNothing);
      expect(find.textContaining('Previous total was 0'), findsNothing);
      expect(find.textContaining('No complete comparison'), findsNothing);
      expect(find.textContaining('vs previous week'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'all weekly measures are grouped and adapt to narrow enlarged layouts',
    (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final start = DateTime.utc(2025, 1, 6);
      final summary = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          for (var index = 0; index < 7; index++)
            HomeDashboardWeeklyDay(
              date: start.add(Duration(days: index)),
              completedStrengthWorkouts: 1,
              cardioActivities: 1,
              workoutDurationSeconds: 3000,
              strengthDurationSeconds: 1800,
              cardioDurationSeconds: 1200,
              cardioDistanceKm: 2.5,
              consumedCaloriesKcal: 1800,
              proteinG: 100,
              carbohydratesG: 200,
              fatG: 60,
              hydrationMl: 1500,
              steps: 8000,
              weightMeasurements: 1,
              firstWeightKg: 70,
              latestWeightKg: 69.5,
              minimumWeightKg: 69.5,
              maximumWeightKg: 70,
            ),
        ],
      );
      final analytics = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 7,
      );
      for (final brightness in [Brightness.light, Brightness.dark]) {
        for (final scale in [1.5, 2.0]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: ThemeData(
                  colorSchemeSeed: Colors.teal,
                  brightness: brightness,
                ),
                home: Builder(
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: Scaffold(
                      body: SingleChildScrollView(
                        child: WeeklyProgressSection(
                          analytics: analytics,
                          selectedDate: DateTime(2025, 1, 8),
                          currentWeekStart: DateTime(2025, 1, 6),
                          loading: false,
                          error: null,
                          onPrevious: () {},
                          onNext: () {},
                          onRetry: () {},
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          for (final heading in [
            'Training',
            'Nutrition',
            'Daily activity',
            'Weight',
          ]) {
            expect(
              find.descendant(
                of: find.byWidgetPredicate(
                  (widget) =>
                      widget is Semantics &&
                      widget.properties.header == true &&
                      widget.properties.label == heading,
                ),
                matching: find.text(heading),
              ),
              findsOneWidget,
            );
          }
          for (final metric in [
            'Active days',
            'Total duration',
            'Strength workouts',
            'Cardio sessions',
            'Strength duration',
            'Cardio duration',
            'Cardio distance',
            'Average daily calories',
            'Protein',
            'Carbohydrates',
            'Fat',
            '7 weigh-ins',
          ]) {
            expect(find.text(metric), findsOneWidget);
          }
          final scorecard = find.byKey(
            const Key('weekly_consistency_scorecard'),
          );
          for (final activityTitle in ['Hydration', 'Steps']) {
            expect(
              find.descendant(
                of: scorecard,
                matching: find.text(activityTitle),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: find.byWidgetPredicate(
                  (widget) =>
                      widget is Semantics &&
                      (widget.properties.label?.startsWith(
                            '$activityTitle, ',
                          ) ??
                          false),
                ),
                matching: find.text(activityTitle),
              ),
              findsOneWidget,
            );
          }
          expect(find.text('1,800 kcal / day'), findsOneWidget);
          expect(find.text('Total 12,600 kcal'), findsOneWidget);
          expect(find.text('Total 700 g'), findsOneWidget);
          expect(find.text('Total 1,400 g'), findsOneWidget);
          expect(find.text('Total 420 g'), findsOneWidget);
          expect(find.text('70.0 kg → 69.5 kg'), findsOneWidget);
          expect(find.text('Change: -0.5 kg'), findsOneWidget);
          expect(find.text('Range: 69.5–70.0 kg'), findsOneWidget);
          expect(find.textContaining('kg latest'), findsNothing);
          expect(find.textContaining('records'), findsNothing);
          expect(find.textContaining('No complete comparison'), findsNothing);
          expect(find.textContaining('Comparison unavailable'), findsNothing);
          expect(find.textContaining('56,000 steps'), findsOneWidget);
          expect(find.textContaining('10.5 L'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'training formats human-readable durations and handles missing duration',
    (tester) async {
      final start = DateTime.utc(2025, 1, 6);
      final summary = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            completedStrengthWorkouts: 1,
            cardioActivities: 1,
            workoutDurationSeconds: 7500, // 2h 5m
            strengthDurationSeconds: 29, // 29s
            cardioDurationSeconds: 0, // 0 min
          ),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(
              date: start.add(Duration(days: i)),
              completedStrengthWorkouts: 0,
              cardioActivities: 0,
            ),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: summary,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 / 7 days'), findsOneWidget);
      expect(find.text('2h 5m'), findsOneWidget);
      expect(find.text('29s'), findsOneWidget);
      expect(find.text('0 min'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final missingDuration = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          for (var i = 0; i < 7; i++)
            HomeDashboardWeeklyDay(
              date: start.add(Duration(days: i)),
              completedStrengthWorkouts: 1,
              cardioActivities: 0,
            ),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: missingDuration,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Not recorded'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'nutrition shows single coverage label and omits macro bar when incomplete',
    (tester) async {
      final start = DateTime.utc(2025, 1, 6);
      final complete = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            nutritionEntries: 2,
            consumedCaloriesKcal: 2000,
            proteinG: 100,
            carbohydratesG: 200,
            fatG: 50,
          ),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 1)),
            nutritionEntries: 1,
            consumedCaloriesKcal: 1600,
            proteinG: 80,
            carbohydratesG: 160,
            fatG: 40,
          ),
          for (var i = 2; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: complete,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 nutrition days recorded'), findsOneWidget);
      expect(find.text('1,800 kcal / day'), findsOneWidget);
      expect(find.textContaining('Protein '), findsOneWidget);

      final missingMacro = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            nutritionEntries: 1,
            consumedCaloriesKcal: 1800,
            proteinG: 100,
            carbohydratesG: 200,
            fatG: null,
          ),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: missingMacro,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 nutrition day recorded'), findsOneWidget);
      expect(find.textContaining(RegExp(r'Protein \d+%')), findsNothing);
      expect(find.textContaining(RegExp(r'Carbs \d+%')), findsNothing);
      expect(find.textContaining(RegExp(r'Fat \d+%')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'daily activity uses distinct icons, formats ml/L, and guards goals',
    (tester) async {
      final start = DateTime.utc(2025, 1, 6);
      final withGoals = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        stepsGoal: 8000,
        hydrationGoalMl: 1000,
        days: [
          HomeDashboardWeeklyDay(date: start, steps: 9000, hydrationMl: 750),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: withGoals,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.directions_walk_rounded), findsOneWidget);
      expect(find.byIcon(Icons.water_drop_outlined), findsOneWidget);
      expect(find.text('9,000 steps'), findsOneWidget);
      expect(find.text('750 ml'), findsOneWidget);
      expect(find.text('Goal hit: 1/1 days'), findsOneWidget);
      expect(find.text('Goal hit: 0/1 days'), findsOneWidget);

      final unavailableGoals = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        stepsGoal: 8000,
        hydrationGoalMl: 2000,
        stepsGoalAvailable: false,
        hydrationGoalAvailable: false,
        days: [
          HomeDashboardWeeklyDay(date: start, steps: 9000, hydrationMl: 1500),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: unavailableGoals,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1.5 L'), findsOneWidget);
      expect(find.textContaining('Goal hit:'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'weight uses neutral progression, avoids duplicate counts, and handles single weigh-in',
    (tester) async {
      final start = DateTime.utc(2025, 1, 6);
      final multi = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            weightMeasurements: 1,
            firstWeightKg: 70.0,
            latestWeightKg: 70.0,
            minimumWeightKg: 70.0,
            maximumWeightKg: 70.0,
          ),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 3)),
            weightMeasurements: 1,
            firstWeightKg: 69.5,
            latestWeightKg: 69.5,
            minimumWeightKg: 69.5,
            maximumWeightKg: 69.5,
          ),
          for (var i = 0; i < 7; i++)
            if (i != 0 && i != 3)
              HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ]..sort((a, b) => a.date.compareTo(b.date)),
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: multi,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 weigh-ins'), findsOneWidget);
      expect(find.text('70.0 kg → 69.5 kg'), findsOneWidget);
      expect(find.text('Change: -0.5 kg'), findsOneWidget);
      expect(find.text('Range: 69.5–70.0 kg'), findsOneWidget);
      expect(find.textContaining('kg latest'), findsNothing);
      expect(find.textContaining('records'), findsNothing);
      final changeBox = tester.widget<DecoratedBox>(
        find
            .ancestor(
              of: find.text('Change: -0.5 kg'),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final decoration = changeBox.decoration as BoxDecoration;
      final theme = Theme.of(tester.element(find.text('Change: -0.5 kg')));
      expect(decoration.color, theme.colorScheme.surfaceContainerHighest);
      expect(decoration.color, isNot(theme.colorScheme.errorContainer));

      final weightSemantics = tester
          .getSemantics(find.bySemanticsLabel(RegExp('Daily recorded weight')))
          .label;
      expect(weightSemantics, contains('Tuesday: not measured'));

      final single = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            weightMeasurements: 1,
            firstWeightKg: 70.0,
            latestWeightKg: 70.0,
            minimumWeightKg: 70.0,
            maximumWeightKg: 70.0,
          ),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: single,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 weigh-in'), findsOneWidget);
      expect(find.text('70.0 kg'), findsOneWidget);
      expect(find.textContaining('Change:'), findsNothing);
      expect(find.textContaining('kg latest'), findsNothing);
      expect(find.textContaining('records'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('partial, error, loading, and empty states render faithfully', (
    tester,
  ) async {
    final start = DateTime.utc(2025, 1, 6);
    var retries = 0;

    await tester.pumpWidget(_host(null, loading: true));
    await tester.pump();
    expect(find.byKey(const Key('weekly_progress_loading')), findsOneWidget);

    await tester.pumpWidget(
      _host(
        null,
        error: 'Network timeout while loading summary',
        onRetry: () => retries++,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Network timeout while loading summary'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(retries, 1);

    await tester.pumpWidget(_host(null));
    await tester.pumpAndSettle();
    expect(find.text('No weekly data is available yet.'), findsOneWidget);

    final partial = _summary(
      start,
      List.generate(
        7,
        (i) => _day(start.add(Duration(days: i)), steps: i == 0 ? 500 : null),
      ),
      through: start.add(const Duration(days: 6)),
      stepsPartial: true,
      partial: true,
    );
    await tester.pumpWidget(
      _host(
        WeeklyProgressAnalytics(
          current: partial,
          previous: null,
          comparisonDayCount: 7,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('weekly_progress_partial')), findsOneWidget);
    expect(find.text('Steps data is partial for this week.'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Daily steps'))).label,
      contains('Tuesday: not fully loaded'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'week navigation disables Next week on current week and enables it on prior week',
    (tester) async {
      final currentWeekStart = DateTime(2025, 1, 6);
      final summary = _summary(
        DateTime.utc(2025, 1, 6),
        List.generate(
          7,
          (i) =>
              _day(DateTime.utc(2025, 1, 6).add(Duration(days: i)), steps: 100),
        ),
        through: DateTime.utc(2025, 1, 12),
      );
      var nextCalls = 0;

      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: summary,
            previous: null,
            comparisonDayCount: 7,
          ),
          selectedDate: DateTime(2025, 1, 8),
          currentWeekStart: currentWeekStart,
          onNext: () => nextCalls++,
        ),
      );
      await tester.pumpAndSettle();

      final disabledNext = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.chevron_right),
          matching: find.byType(IconButton),
        ),
      );
      expect(disabledNext.onPressed, isNull);

      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: summary,
            previous: null,
            comparisonDayCount: 7,
          ),
          selectedDate: DateTime(2025, 1, 1),
          currentWeekStart: currentWeekStart,
          onNext: () => nextCalls++,
        ),
      );
      await tester.pumpAndSettle();

      final enabledNext = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.chevron_right),
          matching: find.byType(IconButton),
        ),
      );
      expect(enabledNext.onPressed, isNotNull);
      await tester.tap(find.byTooltip('Next week'));
      await tester.pump();
      expect(nextCalls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'training, hydration, nutrition, and weight render concise comparisons and omit missing baselines',
    (tester) async {
      final start = DateTime.utc(2025, 1, 6);
      final prevStart = start.subtract(const Duration(days: 7));

      // Zero baseline for workouts, cardio sessions, duration, hydration (>= 1 L),
      // plus weight with shifted weigh-in days across weeks.
      final zeroBaselineCurrent = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            completedStrengthWorkouts: 1,
            cardioActivities: 1,
            workoutDurationSeconds: 1800,
            strengthDurationSeconds: 1800,
            hydrationMl: 1500,
            consumedCaloriesKcal: 1800,
            proteinG: 90,
            carbohydratesG: 180,
            fatG: 60,
            weightMeasurements: 1,
            firstWeightKg: 70.0,
            latestWeightKg: 70.0,
            minimumWeightKg: 70.0,
            maximumWeightKg: 70.0,
          ),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 3)),
            weightMeasurements: 1,
            firstWeightKg: 69.5,
            latestWeightKg: 69.5,
            minimumWeightKg: 69.5,
            maximumWeightKg: 69.5,
          ),
          for (var i = 0; i < 7; i++)
            if (i != 0 && i != 3)
              HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ]..sort((a, b) => a.date.compareTo(b.date)),
      );
      final zeroBaselinePrevious = HomeDashboardWeeklySummary(
        from: prevStart,
        through: prevStart.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: prevStart,
            completedStrengthWorkouts: 0,
            cardioActivities: 0,
            workoutDurationSeconds: 0,
            strengthDurationSeconds: 0,
            hydrationMl: 0,
          ),
          HomeDashboardWeeklyDay(
            date: prevStart.add(const Duration(days: 1)),
            consumedCaloriesKcal: 1500,
            proteinG: 80,
            carbohydratesG: 150,
            fatG: 50,
            weightMeasurements: 1,
            firstWeightKg: 70.5,
            latestWeightKg: 70.5,
            minimumWeightKg: 70.5,
            maximumWeightKg: 70.5,
          ),
          for (var i = 2; i < 7; i++)
            HomeDashboardWeeklyDay(date: prevStart.add(Duration(days: i))),
        ],
      );

      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: zeroBaselineCurrent,
            previous: zeroBaselinePrevious,
            comparisonDayCount: 7,
          ),
          selectedDate: DateTime(2025, 1, 8),
          currentWeekStart: start,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('+1 workout vs last wk'), findsOneWidget);
      expect(find.text('+1 session vs last wk'), findsOneWidget);
      expect(find.text('+30 min vs last wk'), findsOneWidget);
      expect(find.text('+1.5 L vs last wk'), findsOneWidget);
      // Mismatched nutrition coverage omits comparison while keeping daily avg + weekly total.
      expect(find.text('1,800 kcal / day'), findsOneWidget);
      expect(find.text('Total 1,800 kcal'), findsOneWidget);
      expect(find.text('Total 90 g'), findsOneWidget);
      // Weight keeps count, progression, change, range, and drops latest/record comparison.
      expect(find.text('2 weigh-ins'), findsOneWidget);
      expect(find.text('70.0 kg → 69.5 kg'), findsOneWidget);
      expect(find.text('Change: -0.5 kg'), findsOneWidget);
      expect(find.text('Range: 69.5–70.0 kg'), findsOneWidget);
      expect(find.textContaining('kg latest'), findsNothing);
      expect(find.textContaining('records'), findsNothing);
      expect(find.textContaining('No complete comparison'), findsNothing);
      expect(find.textContaining('Comparison unavailable'), findsNothing);
      expect(find.textContaining('Previous total was 0'), findsNothing);
      expect(find.textContaining('percentage unavailable'), findsNothing);

      // Nonzero baselines: plural/singular workouts, ml hydration delta, and nutrition %.
      final nonzeroCurrent = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            completedStrengthWorkouts: 4,
            cardioActivities: 1,
            strengthDurationSeconds: 2700,
            hydrationMl: 500,
            consumedCaloriesKcal: 2000,
            proteinG: 110,
            carbohydratesG: 150,
            fatG: 50,
          ),
          HomeDashboardWeeklyDay(
            date: start.add(const Duration(days: 1)),
            consumedCaloriesKcal: 1600,
            proteinG: 90,
            carbohydratesG: 150,
            fatG: 50,
          ),
          for (var i = 2; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      final nonzeroPrevious = HomeDashboardWeeklySummary(
        from: prevStart,
        through: prevStart.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: prevStart,
            completedStrengthWorkouts: 2,
            cardioActivities: 2,
            strengthDurationSeconds: 1800,
            hydrationMl: 1000,
            consumedCaloriesKcal: 1500,
            proteinG: 80,
            carbohydratesG: 150,
            fatG: 50,
          ),
          HomeDashboardWeeklyDay(
            date: prevStart.add(const Duration(days: 1)),
            consumedCaloriesKcal: 1500,
            proteinG: 80,
            carbohydratesG: 150,
            fatG: 50,
          ),
          for (var i = 2; i < 7; i++)
            HomeDashboardWeeklyDay(date: prevStart.add(Duration(days: i))),
        ],
      );

      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: nonzeroCurrent,
            previous: nonzeroPrevious,
            comparisonDayCount: 7,
          ),
          selectedDate: DateTime(2025, 1, 8),
          currentWeekStart: start,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('+2 workouts vs last wk (+100%)'), findsOneWidget);
      expect(find.text('-1 session vs last wk (-50%)'), findsOneWidget);
      expect(find.text('+15 min vs last wk (+50%)'), findsOneWidget);
      expect(find.text('-500 ml vs last wk (-50%)'), findsOneWidget);
      expect(find.text('1,800 kcal / day'), findsOneWidget);
      expect(
        find.text('Total 3,600 kcal · +600 kcal vs last wk (+20%)'),
        findsOneWidget,
      );
      expect(find.text('100 g/day'), findsOneWidget);
      expect(
        find.text('Total 200 g · +40 g vs last wk (+25%)'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('weekly_comparison_context')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DST transition weeks render all seven distinct calendar weekday labels',
    (tester) async {
      for (final start in [
        DateTime.utc(2026, 3, 2),
        DateTime.utc(2026, 3, 23),
      ]) {
        final summary = _summary(
          start,
          List.generate(
            7,
            (i) => _day(
              DateTime.utc(start.year, start.month, start.day + i),
              steps: (i + 1) * 1000,
            ),
          ),
          through: DateTime.utc(start.year, start.month, start.day + 6),
        );
        await tester.pumpWidget(
          _host(
            WeeklyProgressAnalytics(
              current: summary,
              previous: null,
              comparisonDayCount: 7,
            ),
            selectedDate: DateTime(start.year, start.month, start.day + 6),
            currentWeekStart: DateTime(start.year, start.month, start.day),
          ),
        );
        await tester.pumpAndSettle();

        final stepsSemantics = tester
            .getSemantics(find.bySemanticsLabel(RegExp('Daily steps')))
            .label;
        for (final weekday in const [
          'Monday:',
          'Tuesday:',
          'Wednesday:',
          'Thursday:',
          'Friday:',
          'Saturday:',
          'Sunday:',
        ]) {
          expect(stepsSemantics, contains(weekday));
        }
        for (final shortLabel in const [
          'Mo',
          'Tu',
          'We',
          'Th',
          'Fr',
          'Sa',
          'Su',
        ]) {
          expect(find.text(shortLabel), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }
    },
  );
}

Widget _host(
  WeeklyProgressAnalytics? analytics, {
  DateTime? selectedDate,
  DateTime? currentWeekStart,
  bool loading = false,
  String? error,
  VoidCallback? onPrevious,
  VoidCallback? onNext,
  VoidCallback? onRetry,
}) => _reducedMotionApp(
  MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: WeeklyProgressSection(
          analytics: analytics,
          selectedDate: selectedDate ?? DateTime(2025, 1, 8),
          currentWeekStart: currentWeekStart ?? DateTime(2025, 1, 6),
          loading: loading,
          error: error,
          onPrevious: onPrevious ?? () {},
          onNext: onNext ?? () {},
          onRetry: onRetry ?? () {},
        ),
      ),
    ),
  ),
);

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

HomeDashboardWeeklySummary _summary(
  DateTime from,
  List<HomeDashboardWeeklyDay> days, {
  required DateTime through,
  bool stepsPartial = false,
  bool partial = false,
}) => HomeDashboardWeeklySummary(
  from: from,
  through: through,
  days: days,
  stepsPartial: stepsPartial,
  partial: partial,
);

HomeDashboardWeeklyDay _day(DateTime date, {int? steps, int? strength}) =>
    HomeDashboardWeeklyDay(
      date: date,
      steps: steps,
      completedStrengthWorkouts: strength,
    );
