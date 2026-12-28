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
          'Compared to $expectedFrom – $expectedThrough (same weekdays).',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Calorie deltas compare matching-day totals.'),
        findsNothing,
      );
      expect(
        find.textContaining(
          'Comparisons use the same weekdays from the preceding week.',
        ),
        findsNothing,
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
    'compact weekly snapshot renders four metrics, keeps five consistency rows, and adapts at 320px 2.0x',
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
          final scorecard = find.byKey(
            const Key('weekly_consistency_scorecard'),
          );
          for (final rowTitle in [
            'Training',
            'Nutrition',
            'Steps',
            'Hydration',
            'Weight',
          ]) {
            expect(
              find.descendant(of: scorecard, matching: find.text(rowTitle)),
              findsOneWidget,
            );
          }

          final snapshotGrid = find.byKey(const Key('weekly_snapshot_grid'));
          final trainingTile = find.byKey(
            const Key('weekly_snapshot_training'),
          );
          final nutritionTile = find.byKey(
            const Key('weekly_snapshot_nutrition'),
          );
          final stepsTile = find.byKey(const Key('weekly_snapshot_steps'));
          final hydrationTile = find.byKey(
            const Key('weekly_snapshot_hydration'),
          );

          expect(snapshotGrid, findsOneWidget);
          expect(
            find.descendant(of: trainingTile, matching: find.text('Training')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: trainingTile, matching: find.text('5h 50m')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: trainingTile,
              matching: find.text('7 / 7 active days'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: nutritionTile,
              matching: find.text('Nutrition'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: nutritionTile,
              matching: find.text('1,800 kcal / day'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: stepsTile, matching: find.text('Steps')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: stepsTile, matching: find.text('56,000 steps')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: hydrationTile,
              matching: find.text('Hydration'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: hydrationTile, matching: find.text('10.5 L')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: snapshotGrid, matching: find.text('Weight')),
            findsNothing,
          );

          for (final removedHeading in [
            'Training',
            'Nutrition',
            'Daily activity',
            'Weight',
          ]) {
            expect(
              find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics &&
                    widget.properties.header == true &&
                    widget.properties.label == removedHeading,
              ),
              findsNothing,
            );
          }

          for (final removedText in [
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
            'Daily activity',
            '7 weigh-ins',
            'Total 12,600 kcal',
            'Total 700 g',
            'Total 1,400 g',
            'Total 420 g',
            '70.0 kg → 69.5 kg',
            'Change: -0.5 kg',
            'Range: 69.5–70.0 kg',
          ]) {
            expect(find.text(removedText), findsNothing);
          }
          expect(find.textContaining('Goal hit:'), findsNothing);
          expect(find.textContaining('Best:'), findsNothing);
          expect(find.textContaining('kg latest'), findsNothing);
          expect(find.textContaining('records'), findsNothing);
          expect(find.textContaining('No complete comparison'), findsNothing);
          expect(find.textContaining('Comparison unavailable'), findsNothing);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'training snapshot formats combined duration and distinguishes missing vs unavailable sources',
    (tester) async {
      final start = DateTime.utc(2025, 1, 6);
      final trainingTile = find.byKey(const Key('weekly_snapshot_training'));
      final summary = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            completedStrengthWorkouts: 1,
            cardioActivities: 1,
            workoutDurationSeconds: 7500, // 2h 5m
            strengthDurationSeconds: 29,
            cardioDurationSeconds: 0,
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

      expect(
        find.descendant(of: trainingTile, matching: find.text('2h 5m')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: trainingTile,
          matching: find.text('1 / 7 active days'),
        ),
        findsOneWidget,
      );
      expect(find.text('29s'), findsNothing);
      expect(find.text('0 min'), findsNothing);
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
      expect(
        find.descendant(of: trainingTile, matching: find.text('Not recorded')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: trainingTile,
          matching: find.text('7 / 7 active days'),
        ),
        findsOneWidget,
      );

      final unavailableSource = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        cardioAvailable: false,
        days: [
          for (var i = 0; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: unavailableSource,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: trainingTile, matching: find.text('Unavailable')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: trainingTile,
          matching: find.text('Active days unavailable'),
        ),
        findsOneWidget,
      );

      final partialSourceDuration = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        cardioAvailable: false,
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            completedStrengthWorkouts: 1,
            workoutDurationSeconds: 1800,
            strengthDurationSeconds: 1800,
          ),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: partialSourceDuration,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: trainingTile, matching: find.text('30 min')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: trainingTile,
          matching: find.text('1 / 7 active days · One source unavailable'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'nutrition snapshot shows average daily calories without macro split bar and preserves unavailable states',
    (tester) async {
      final start = DateTime.utc(2025, 1, 6);
      final nutritionTile = find.byKey(const Key('weekly_snapshot_nutrition'));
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

      expect(
        find.descendant(
          of: nutritionTile,
          matching: find.text('1,800 kcal / day'),
        ),
        findsOneWidget,
      );
      expect(find.text('2 nutrition days recorded'), findsNothing);
      expect(find.textContaining(RegExp(r'Protein \d+%')), findsNothing);
      expect(find.textContaining(RegExp(r'Carbs \d+%')), findsNothing);
      expect(find.textContaining(RegExp(r'Fat \d+%')), findsNothing);

      final unavailable = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        nutritionAvailable: false,
        days: [
          for (var i = 0; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: unavailable,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: nutritionTile, matching: find.text('Unavailable')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'steps and hydration snapshot tiles use distinct icons, format ml/L, and omit goal lines',
    (tester) async {
      final start = DateTime.utc(2025, 1, 6);
      final stepsTile = find.byKey(const Key('weekly_snapshot_steps'));
      final hydrationTile = find.byKey(const Key('weekly_snapshot_hydration'));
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

      expect(
        find.descendant(
          of: stepsTile,
          matching: find.byIcon(Icons.directions_walk_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hydrationTile,
          matching: find.byIcon(Icons.water_drop_outlined),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stepsTile, matching: find.text('9,000 steps')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hydrationTile, matching: find.text('750 ml')),
        findsOneWidget,
      );
      expect(find.textContaining('Goal hit:'), findsNothing);
      expect(find.textContaining('Best:'), findsNothing);

      final liters = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(date: start, steps: 9000, hydrationMl: 1500),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: liters,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: hydrationTile, matching: find.text('1.5 L')),
        findsOneWidget,
      );

      final unavailable = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        stepsAvailable: false,
        hydrationAvailable: false,
        days: [
          for (var i = 0; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: unavailable,
            previous: null,
            comparisonDayCount: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: stepsTile, matching: find.text('Unavailable')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hydrationTile, matching: find.text('Unavailable')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'weight stays in Daily consistency and is not duplicated in the snapshot',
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

      final scorecard = find.byKey(const Key('weekly_consistency_scorecard'));
      final snapshotGrid = find.byKey(const Key('weekly_snapshot_grid'));
      expect(
        find.descendant(of: scorecard, matching: find.text('Weight')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: snapshotGrid, matching: find.text('Weight')),
        findsNothing,
      );
      expect(find.text('2 weigh-ins'), findsNothing);
      expect(find.text('70.0 kg → 69.5 kg'), findsNothing);
      expect(find.text('Change: -0.5 kg'), findsNothing);
      expect(find.text('Range: 69.5–70.0 kg'), findsNothing);
      expect(find.textContaining('kg latest'), findsNothing);
      expect(find.textContaining('records'), findsNothing);

      final weightSemantics = tester
          .getSemantics(find.bySemanticsLabel(RegExp('Daily recorded weight')))
          .label;
      expect(weightSemantics, contains('Tuesday: not measured'));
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
      nutritionAvailable: false,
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
      find.descendant(
        of: find.byKey(const Key('weekly_snapshot_steps')),
        matching: find.text('Partial subtotal'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('weekly_snapshot_nutrition')),
        matching: find.text('Unavailable'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('weekly_snapshot_hydration')),
        matching: find.text('Not recorded'),
      ),
      findsOneWidget,
    );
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

  testWidgets('historical week navigation updates compact snapshot values', (
    tester,
  ) async {
    final currentWeekStart = DateTime.utc(2025, 1, 6);
    final previousWeekStart = DateTime.utc(2024, 12, 30);
    final currentSummary = HomeDashboardWeeklySummary(
      from: currentWeekStart,
      through: currentWeekStart.add(const Duration(days: 6)),
      days: [
        for (var i = 0; i < 7; i++)
          HomeDashboardWeeklyDay(
            date: currentWeekStart.add(Duration(days: i)),
            completedStrengthWorkouts: 1,
            workoutDurationSeconds: 1800,
            strengthDurationSeconds: 1800,
            consumedCaloriesKcal: 2100,
            steps: 2000,
            hydrationMl: 2000,
          ),
      ],
    );
    final previousSummary = HomeDashboardWeeklySummary(
      from: previousWeekStart,
      through: previousWeekStart.add(const Duration(days: 6)),
      days: [
        for (var i = 0; i < 7; i++)
          HomeDashboardWeeklyDay(
            date: previousWeekStart.add(Duration(days: i)),
            completedStrengthWorkouts: i < 3 ? 1 : 0,
            workoutDurationSeconds: i < 3 ? 900 : 0,
            strengthDurationSeconds: i < 3 ? 900 : 0,
            consumedCaloriesKcal: 1700,
            steps: 1000,
            hydrationMl: 1000,
          ),
      ],
    );

    var showingPrevious = false;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => _host(
          WeeklyProgressAnalytics(
            current: showingPrevious ? previousSummary : currentSummary,
            previous: null,
            comparisonDayCount: 7,
          ),
          selectedDate: showingPrevious
              ? DateTime(2024, 12, 30)
              : DateTime(2025, 1, 8),
          currentWeekStart: DateTime(2025, 1, 6),
          onPrevious: () => setState(() => showingPrevious = true),
          onNext: () => setState(() => showingPrevious = false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('3h 30m'), findsOneWidget);
    expect(find.text('2,100 kcal / day'), findsOneWidget);
    expect(find.text('14,000 steps'), findsOneWidget);
    expect(find.text('14 L'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous week'));
    await tester.pumpAndSettle();

    expect(find.text('45 min'), findsOneWidget);
    expect(find.text('3 / 7 active days'), findsOneWidget);
    expect(find.text('1,700 kcal / day'), findsOneWidget);
    expect(find.text('7,000 steps'), findsOneWidget);
    expect(find.text('7 L'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'compact snapshot renders concise comparisons, combines training deltas, and omits incomplete baselines',
    (tester) async {
      final start = DateTime.utc(2025, 1, 6);
      final prevStart = start.subtract(const Duration(days: 7));
      final trainingTile = find.byKey(const Key('weekly_snapshot_training'));
      final nutritionTile = find.byKey(const Key('weekly_snapshot_nutrition'));
      final hydrationTile = find.byKey(const Key('weekly_snapshot_hydration'));

      // Zero baseline for duration and hydration (>= 1 L), plus mismatched nutrition coverage.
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

      expect(
        find.descendant(
          of: trainingTile,
          matching: find.text('+30 min vs last wk'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hydrationTile,
          matching: find.text('+1.5 L vs last wk'),
        ),
        findsOneWidget,
      );
      expect(find.text('+1 workout vs last wk'), findsNothing);
      expect(find.text('+1 session vs last wk'), findsNothing);
      // Mismatched nutrition coverage omits comparison while keeping daily avg.
      expect(
        find.descendant(
          of: nutritionTile,
          matching: find.text('1,800 kcal / day'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: nutritionTile,
          matching: find.textContaining('vs last wk'),
        ),
        findsNothing,
      );
      expect(find.text('Total 1,800 kcal'), findsNothing);
      expect(find.text('Total 90 g'), findsNothing);
      // Weight is not duplicated inside the snapshot.
      expect(
        find.descendant(
          of: find.byKey(const Key('weekly_snapshot_grid')),
          matching: find.text('Weight'),
        ),
        findsNothing,
      );
      expect(find.text('2 weigh-ins'), findsNothing);
      expect(find.text('70.0 kg → 69.5 kg'), findsNothing);
      expect(find.text('Change: -0.5 kg'), findsNothing);
      expect(find.text('Range: 69.5–70.0 kg'), findsNothing);
      expect(find.textContaining('No complete comparison'), findsNothing);
      expect(find.textContaining('Comparison unavailable'), findsNothing);
      expect(find.textContaining('Previous total was 0'), findsNothing);
      expect(find.textContaining('percentage unavailable'), findsNothing);

      // Nonzero baselines: strength-only duration, ml hydration delta, and nutrition %.
      final nonzeroCurrent = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            completedStrengthWorkouts: 4,
            cardioActivities: 1,
            workoutDurationSeconds: 2700,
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
            workoutDurationSeconds: 1800,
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

      expect(
        find.descendant(
          of: trainingTile,
          matching: find.text('+15 min vs last wk (+50%)'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hydrationTile,
          matching: find.text('-500 ml vs last wk (-50%)'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: nutritionTile,
          matching: find.text('1,800 kcal / day'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: nutritionTile,
          matching: find.text('+600 kcal vs last wk (+20%)'),
        ),
        findsOneWidget,
      );
      expect(find.text('+2 workouts vs last wk (+100%)'), findsNothing);
      expect(find.text('-1 session vs last wk (-50%)'), findsNothing);
      expect(find.text('Total 3,600 kcal'), findsNothing);
      expect(find.text('100 g/day'), findsNothing);
      final nonzeroLocalizations = MaterialLocalizations.of(
        tester.element(find.byType(WeeklyProgressSection)),
      );
      final nonzeroFrom = nonzeroLocalizations.formatMediumDate(
        DateTime(prevStart.year, prevStart.month, prevStart.day),
      );
      final nonzeroThrough = nonzeroLocalizations.formatMediumDate(
        DateTime(prevStart.year, prevStart.month, prevStart.day + 6),
      );
      expect(
        find.byKey(const Key('weekly_comparison_context')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Compared to $nonzeroFrom – $nonzeroThrough (same weekdays). '
          'Calorie deltas compare matching-day totals.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Comparisons use the same weekdays from the preceding week.',
        ),
        findsNothing,
      );
      expect(
        find.textContaining(
          'Calorie comparisons use weekly totals across matching recorded days.',
        ),
        findsNothing,
      );
      expect(find.textContaining('saved meal snapshots'), findsNothing);
      expect(find.textContaining('historical goal values'), findsNothing);

      // Combined strength + cardio durations sum their deltas when both sources are complete.
      final combinedCurrent = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: start,
            completedStrengthWorkouts: 1,
            cardioActivities: 1,
            workoutDurationSeconds: 3000,
            strengthDurationSeconds: 1800,
            cardioDurationSeconds: 1200,
          ),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      final combinedPrevious = HomeDashboardWeeklySummary(
        from: prevStart,
        through: prevStart.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(
            date: prevStart,
            completedStrengthWorkouts: 1,
            cardioActivities: 1,
            workoutDurationSeconds: 1800,
            strengthDurationSeconds: 1200,
            cardioDurationSeconds: 600,
          ),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: prevStart.add(Duration(days: i))),
        ],
      );

      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: combinedCurrent,
            previous: combinedPrevious,
            comparisonDayCount: 7,
          ),
          selectedDate: DateTime(2025, 1, 8),
          currentWeekStart: start,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: trainingTile, matching: find.text('50 min')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: trainingTile,
          matching: find.text('+20 min vs last wk (+67%)'),
        ),
        findsOneWidget,
      );

      // Partial cardio source withholds the combined training comparison delta.
      final partialCardioCurrent = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        cardioPartial: true,
        days: combinedCurrent.days,
      );
      await tester.pumpWidget(
        _host(
          WeeklyProgressAnalytics(
            current: partialCardioCurrent,
            previous: combinedPrevious,
            comparisonDayCount: 7,
          ),
          selectedDate: DateTime(2025, 1, 8),
          currentWeekStart: start,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: trainingTile,
          matching: find.textContaining('vs last wk'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: trainingTile,
          matching: find.text('Partial subtotal'),
        ),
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
        expect(
          find.byKey(const Key('weekly_comparison_context')),
          findsNothing,
        );
        expect(
          find.textContaining(
            'Previous-week comparison period is unavailable.',
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'compact comparison footer wraps cleanly without overflow at 320px 2.0x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final start = DateTime.utc(2025, 1, 6);
      final prevStart = DateTime.utc(2024, 12, 30);
      final current = HomeDashboardWeeklySummary(
        from: start,
        through: start.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(date: start, consumedCaloriesKcal: 2000),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ],
      );
      final previous = HomeDashboardWeeklySummary(
        from: prevStart,
        through: prevStart.add(const Duration(days: 6)),
        days: [
          HomeDashboardWeeklyDay(date: prevStart, consumedCaloriesKcal: 1800),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: prevStart.add(Duration(days: i))),
        ],
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: WeeklyProgressSection(
                  analytics: WeeklyProgressAnalytics(
                    current: current,
                    previous: previous,
                    comparisonDayCount: 7,
                  ),
                  selectedDate: DateTime(2025, 1, 12),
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
        DateTime(prevStart.year, prevStart.month, prevStart.day),
      );
      final expectedThrough = localizations.formatMediumDate(
        DateTime(prevStart.year, prevStart.month, prevStart.day + 6),
      );
      expect(
        find.byKey(const Key('weekly_comparison_context')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Compared to $expectedFrom – $expectedThrough (same weekdays). '
          'Calorie deltas compare matching-day totals.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Daily consistency announces complete summary ratios and keeps 5-day denominators consistent',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(600, 900);

        final start = DateTime.utc(2025, 1, 6);
        final end = start.add(const Duration(days: 4));
        final summary = HomeDashboardWeeklySummary(
          from: start,
          through: end,
          stepsGoal: 8000,
          hydrationGoalMl: 2000,
          days: [
            HomeDashboardWeeklyDay(
              date: start,
              completedStrengthWorkouts: 1,
              nutritionEntries: 2,
              consumedCaloriesKcal: 1900,
              steps: 4200,
              hydrationMl: 2200,
              weightMeasurements: 1,
              firstWeightKg: 70.0,
              latestWeightKg: 70.0,
              minimumWeightKg: 70.0,
              maximumWeightKg: 70.0,
            ),
            HomeDashboardWeeklyDay(
              date: start.add(const Duration(days: 1)),
              weightMeasurements: 1,
              firstWeightKg: 69.8,
              latestWeightKg: 69.8,
              minimumWeightKg: 69.8,
              maximumWeightKg: 69.8,
            ),
            for (var i = 2; i < 5; i++)
              HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
          ],
        );

        await tester.pumpWidget(
          _host(
            WeeklyProgressAnalytics(
              current: summary,
              previous: null,
              comparisonDayCount: 5,
            ),
            selectedDate: DateTime(2025, 1, 10),
            currentWeekStart: DateTime(2025, 1, 6),
          ),
        );
        await tester.pumpAndSettle();

        final scorecard = find.byKey(const Key('weekly_consistency_scorecard'));
        expect(
          find.descendant(of: scorecard, matching: find.text('1/1 hit')),
          findsNothing,
        );
        expect(
          find.descendant(of: scorecard, matching: find.text('0/1 hit')),
          findsNothing,
        );
        expect(
          find.descendant(of: scorecard, matching: find.text('1/5 logged')),
          findsNWidgets(2),
        );
        expect(
          find.descendant(of: scorecard, matching: find.text('2/5 logged')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: scorecard,
            matching: find.text('1/5 logged · 0 hit'),
          ),
          findsOneWidget,
        );
        final hydrationSummary = tester.widget<Text>(
          find.descendant(
            of: scorecard,
            matching: find.text('1/5 logged · 1 hit'),
          ),
        );
        expect(hydrationSummary.overflow, isNot(TextOverflow.ellipsis));

        final trainingLabel = tester
            .getSemantics(
              find.bySemanticsLabel(RegExp('Daily activity sessions')),
            )
            .label;
        expect(
          trainingLabel,
          startsWith(
            'Daily activity sessions, 1/5 logged, '
            'Some days are missing one workout source., Monday:',
          ),
        );
        expect(trainingLabel, contains('Monday: 1 sessions'));
        expect(trainingLabel, contains('Tuesday: no workouts recorded'));
        expect(trainingLabel, contains('Wednesday: no workouts recorded'));
        expect(trainingLabel, contains('Thursday: no workouts recorded'));
        expect(trainingLabel, contains('Friday: no workouts recorded'));
        expect(
          tester
              .getSemantics(find.bySemanticsLabel(RegExp('Daily calories')))
              .label,
          contains('Daily calories, 1/5 logged, Monday:'),
        );
        expect(
          tester
              .getSemantics(find.bySemanticsLabel(RegExp('Daily steps')))
              .label,
          contains('Daily steps, 1/5 logged · 0 hit, Monday:'),
        );
        expect(
          tester
              .getSemantics(find.bySemanticsLabel(RegExp('Daily hydration')))
              .label,
          contains('Daily hydration, 1/5 logged · 1 hit, Monday:'),
        );
        expect(
          tester
              .getSemantics(
                find.bySemanticsLabel(RegExp('Daily recorded weight')),
              )
              .label,
          contains('Daily recorded weight, 2/5 logged, Monday:'),
        );
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Daily consistency semantics announce zero logged, partial, and unavailable states without duplication or 0/0',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final start = DateTime.utc(2025, 1, 6);
        final end = start.add(const Duration(days: 4));
        final summary = HomeDashboardWeeklySummary(
          from: start,
          through: end,
          stepsGoal: 8000,
          hydrationGoalMl: 2000,
          hydrationPartial: true,
          weightAvailable: false,
          days: [
            HomeDashboardWeeklyDay(date: start, hydrationMl: 2100),
            for (var i = 1; i < 5; i++)
              HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
          ],
        );

        await tester.pumpWidget(
          _host(
            WeeklyProgressAnalytics(
              current: summary,
              previous: null,
              comparisonDayCount: 5,
            ),
            selectedDate: DateTime(2025, 1, 10),
            currentWeekStart: DateTime(2025, 1, 6),
          ),
        );
        await tester.pumpAndSettle();

        final scorecard = find.byKey(const Key('weekly_consistency_scorecard'));
        expect(
          find.descendant(of: scorecard, matching: find.textContaining('0/0')),
          findsNothing,
        );
        expect(
          find.descendant(of: scorecard, matching: find.text('0/5 logged')),
          findsNWidgets(3),
        );
        expect(
          find.descendant(
            of: scorecard,
            matching: find.text('1/5 logged · 1 hit'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: scorecard, matching: find.text('Unavailable')),
          findsAtLeastNWidgets(1),
        );

        expect(
          tester
              .getSemantics(find.bySemanticsLabel(RegExp('Daily steps')))
              .label,
          contains('Daily steps, 0/5 logged, Monday:'),
        );
        final hydrationLabel = tester
            .getSemantics(find.bySemanticsLabel(RegExp('Daily hydration')))
            .label;
        expect(
          hydrationLabel,
          contains(
            'Daily hydration, 1/5 logged · 1 hit, Hydration data is partial for this week.',
          ),
        );
        final weightLabel = tester
            .getSemantics(
              find.bySemanticsLabel(RegExp('Daily recorded weight')),
            )
            .label;
        expect(
          weightLabel,
          startsWith('Daily recorded weight, unavailable, Monday: unavailable'),
        );
        expect(weightLabel, isNot(contains('Unavailable')));
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  group('estimated strength duration visibility in Progress', () {
    HomeDashboardWeeklySummary weekWithDays(
      DateTime start,
      List<HomeDashboardWeeklyDay> days, {
      bool workoutsAvailable = true,
      bool cardioAvailable = true,
      bool workoutsPartial = false,
      bool cardioPartial = false,
    }) => HomeDashboardWeeklySummary(
      from: start,
      through: start.add(const Duration(days: 6)),
      workoutsAvailable: workoutsAvailable,
      cardioAvailable: cardioAvailable,
      workoutsPartial: workoutsPartial,
      cardioPartial: cardioPartial,
      days: days,
    );

    testWidgets(
      'cardio plus estimated strength keeps recorded total unchanged and discloses estimate separately',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final start = DateTime.utc(2025, 1, 6);
          final summary = weekWithDays(start, [
            for (var i = 0; i < 7; i++)
              if (i == 4)
                HomeDashboardWeeklyDay(
                  date: start.add(Duration(days: i)),
                  completedStrengthWorkouts: 4,
                  cardioActivities: 1,
                  workoutDurationSeconds: 1800,
                  cardioDurationSeconds: 1800,
                  estimatedStrengthDurationSeconds: 840,
                )
              else
                HomeDashboardWeeklyDay(
                  date: start.add(Duration(days: i)),
                  completedStrengthWorkouts: 0,
                  cardioActivities: 0,
                ),
          ]);
          final analytics = WeeklyProgressAnalytics(
            current: summary,
            previous: null,
            comparisonDayCount: 7,
          );

          expect(
            analytics
                .metric(WeeklyProgressMetricKind.cardioDuration)
                .currentTotal,
            1800,
          );
          expect(
            analytics
                .metric(WeeklyProgressMetricKind.strengthDuration)
                .currentTotal,
            isNull,
          );
          expect(analytics.current.workoutDurationSeconds, 1800);
          expect(analytics.current.estimatedStrengthDurationSeconds, 840);

          await tester.pumpWidget(
            _host(
              analytics,
              selectedDate: DateTime(2025, 1, 12),
              currentWeekStart: DateTime(2025, 1, 6),
            ),
          );
          await tester.pumpAndSettle();

          final trainingTile = find.byKey(
            const Key('weekly_snapshot_training'),
          );
          expect(
            find.descendant(of: trainingTile, matching: find.text('30 min')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: trainingTile,
              matching: find.text(
                '1 / 7 active days · ~14 min est. strength excluded',
              ),
            ),
            findsOneWidget,
          );
          expect(
            tester.getSemantics(trainingTile).label,
            contains('estimated strength ~14 min excluded from recorded total'),
          );

          final chart = find.byKey(const Key('weekly_training_duration_chart'));
          expect(chart, findsOneWidget);
          expect(
            find.descendant(of: chart, matching: find.text('Recorded')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: chart,
              matching: find.text('Estimated strength (excluded)'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: chart, matching: find.text('30m')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: chart, matching: find.text('~14m')),
            findsOneWidget,
          );
          expect(
            tester
                .getSemantics(
                  find.bySemanticsLabel(RegExp('Weekly activity duration')),
                )
                .label,
            'Weekly activity duration, estimated strength excluded from recorded totals',
          );
          expect(
            tester
                .getSemantics(
                  find.byKey(const Key('weekly_training_duration_day_5')),
                )
                .label,
            'Friday recorded activity: 30 min; estimated strength: ~14 min (excluded from recorded total)',
          );
          expect(
            tester
                .getSemantics(
                  find.byKey(const Key('weekly_training_duration_day_1')),
                )
                .label,
            'Monday: no activity',
          );
          expect(
            tester
                .getSemantics(
                  find.bySemanticsLabel(RegExp('Daily activity sessions')),
                )
                .label,
            contains('estimated strength ~14 min excluded from recorded total'),
          );
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'estimated-only strength week is distinguishable from empty, missing, and unavailable states',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final start = DateTime.utc(2025, 1, 6);
          final summary = weekWithDays(start, [
            HomeDashboardWeeklyDay(
              date: start,
              completedStrengthWorkouts: 1,
              cardioActivities: 0,
              estimatedStrengthDurationSeconds: 600,
            ),
            for (var i = 1; i < 7; i++)
              HomeDashboardWeeklyDay(
                date: start.add(Duration(days: i)),
                completedStrengthWorkouts: 0,
                cardioActivities: 0,
              ),
          ]);

          await tester.pumpWidget(
            _host(
              WeeklyProgressAnalytics(
                current: summary,
                previous: null,
                comparisonDayCount: 7,
              ),
              selectedDate: DateTime(2025, 1, 12),
              currentWeekStart: DateTime(2025, 1, 6),
            ),
          );
          await tester.pumpAndSettle();

          final trainingTile = find.byKey(
            const Key('weekly_snapshot_training'),
          );
          expect(
            find.descendant(
              of: trainingTile,
              matching: find.text('Estimated only'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: trainingTile,
              matching: find.text('Not recorded'),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: trainingTile,
              matching: find.text('Unavailable'),
            ),
            findsNothing,
          );
          expect(
            find.descendant(of: trainingTile, matching: find.text('0 min')),
            findsNothing,
          );
          expect(
            find.descendant(
              of: trainingTile,
              matching: find.text(
                '1 / 7 active days · ~10 min est. strength excluded',
              ),
            ),
            findsOneWidget,
          );
          expect(
            tester.getSemantics(trainingTile).label,
            contains(
              'no recorded duration; estimated strength ~10 min excluded from recorded total',
            ),
          );

          final chart = find.byKey(const Key('weekly_training_duration_chart'));
          expect(chart, findsOneWidget);
          expect(
            find.descendant(of: chart, matching: find.text('~10m')),
            findsOneWidget,
          );
          expect(
            tester
                .getSemantics(
                  find.byKey(const Key('weekly_training_duration_day_1')),
                )
                .label,
            'Monday: no recorded duration; estimated strength: ~10 min (excluded from recorded total)',
          );
          expect(
            tester
                .getSemantics(
                  find.byKey(const Key('weekly_training_duration_day_2')),
                )
                .label,
            'Tuesday: no activity',
          );
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'cardio-only and recorded-strength-only weeks remain unchanged without estimate disclosures',
      (tester) async {
        final start = DateTime.utc(2025, 1, 6);
        final trainingTile = find.byKey(const Key('weekly_snapshot_training'));
        final chart = find.byKey(const Key('weekly_training_duration_chart'));

        final cardioOnly = weekWithDays(start, [
          HomeDashboardWeeklyDay(
            date: start,
            cardioActivities: 1,
            workoutDurationSeconds: 1800,
            cardioDurationSeconds: 1800,
          ),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ]);
        await tester.pumpWidget(
          _host(
            WeeklyProgressAnalytics(
              current: cardioOnly,
              previous: null,
              comparisonDayCount: 7,
            ),
            selectedDate: DateTime(2025, 1, 12),
            currentWeekStart: DateTime(2025, 1, 6),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: trainingTile, matching: find.text('30 min')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: trainingTile,
            matching: find.textContaining('est. strength'),
          ),
          findsNothing,
        );
        expect(chart, findsNothing);

        final recordedStrengthOnly = weekWithDays(start, [
          HomeDashboardWeeklyDay(
            date: start,
            completedStrengthWorkouts: 1,
            workoutDurationSeconds: 1500,
            strengthDurationSeconds: 1500,
          ),
          for (var i = 1; i < 7; i++)
            HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
        ]);
        await tester.pumpWidget(
          _host(
            WeeklyProgressAnalytics(
              current: recordedStrengthOnly,
              previous: null,
              comparisonDayCount: 7,
            ),
            selectedDate: DateTime(2025, 1, 12),
            currentWeekStart: DateTime(2025, 1, 6),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: trainingTile, matching: find.text('25 min')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: trainingTile,
            matching: find.textContaining('est. strength'),
          ),
          findsNothing,
        );
        expect(chart, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'mixed recorded and estimated strength on same day keeps recorded total exact',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final start = DateTime.utc(2025, 1, 6);
          final mixed = weekWithDays(start, [
            for (var i = 0; i < 7; i++)
              if (i == 2)
                HomeDashboardWeeklyDay(
                  date: start.add(Duration(days: i)),
                  completedStrengthWorkouts: 2,
                  workoutDurationSeconds: 1200,
                  strengthDurationSeconds: 1200,
                  estimatedStrengthDurationSeconds: 600,
                )
              else
                HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
          ]);
          final analytics = WeeklyProgressAnalytics(
            current: mixed,
            previous: null,
            comparisonDayCount: 7,
          );
          expect(
            analytics
                .metric(WeeklyProgressMetricKind.strengthDuration)
                .currentTotal,
            1200,
          );

          await tester.pumpWidget(
            _host(
              analytics,
              selectedDate: DateTime(2025, 1, 12),
              currentWeekStart: DateTime(2025, 1, 6),
            ),
          );
          await tester.pumpAndSettle();

          final trainingTile = find.byKey(
            const Key('weekly_snapshot_training'),
          );
          expect(
            find.descendant(of: trainingTile, matching: find.text('20 min')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: trainingTile, matching: find.text('30 min')),
            findsNothing,
          );
          final chart = find.byKey(const Key('weekly_training_duration_chart'));
          expect(
            find.descendant(of: chart, matching: find.text('20m')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: chart, matching: find.text('~10m')),
            findsOneWidget,
          );
          expect(
            tester
                .getSemantics(
                  find.byKey(const Key('weekly_training_duration_day_3')),
                )
                .label,
            'Wednesday recorded activity: 20 min; estimated strength: ~10 min (excluded from recorded total)',
          );
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'previous week navigation updates and hides estimated duration chart accurately',
      (tester) async {
        final week0Start = DateTime.utc(2025, 1, 6);
        final week1Start = week0Start.subtract(const Duration(days: 7));
        final week2Start = week1Start.subtract(const Duration(days: 7));
        final weeks = [
          WeeklyProgressAnalytics(
            current: weekWithDays(week0Start, [
              HomeDashboardWeeklyDay(
                date: week0Start,
                completedStrengthWorkouts: 1,
                cardioActivities: 1,
                workoutDurationSeconds: 1800,
                cardioDurationSeconds: 1800,
                estimatedStrengthDurationSeconds: 840,
              ),
              for (var i = 1; i < 7; i++)
                HomeDashboardWeeklyDay(date: week0Start.add(Duration(days: i))),
            ]),
            previous: null,
            comparisonDayCount: 7,
          ),
          WeeklyProgressAnalytics(
            current: weekWithDays(week1Start, [
              for (var i = 0; i < 7; i++)
                if (i == 3)
                  HomeDashboardWeeklyDay(
                    date: week1Start.add(Duration(days: i)),
                    completedStrengthWorkouts: 1,
                    estimatedStrengthDurationSeconds: 600,
                  )
                else
                  HomeDashboardWeeklyDay(
                    date: week1Start.add(Duration(days: i)),
                  ),
            ]),
            previous: null,
            comparisonDayCount: 7,
          ),
          WeeklyProgressAnalytics(
            current: weekWithDays(week2Start, [
              HomeDashboardWeeklyDay(
                date: week2Start,
                cardioActivities: 1,
                workoutDurationSeconds: 1200,
                cardioDurationSeconds: 1200,
              ),
              for (var i = 1; i < 7; i++)
                HomeDashboardWeeklyDay(date: week2Start.add(Duration(days: i))),
            ]),
            previous: null,
            comparisonDayCount: 7,
          ),
        ];
        final selectedDates = [
          DateTime(2025, 1, 12),
          DateTime(2025, 1, 5),
          DateTime(2024, 12, 29),
        ];
        var index = 0;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => _host(
              weeks[index],
              selectedDate: selectedDates[index],
              currentWeekStart: DateTime(2025, 1, 6),
              onPrevious: () => setState(() => index++),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final chart = find.byKey(const Key('weekly_training_duration_chart'));
        final trainingTile = find.byKey(const Key('weekly_snapshot_training'));
        expect(chart, findsOneWidget);
        expect(
          find.descendant(of: chart, matching: find.text('~14m')),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Previous week'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: trainingTile,
            matching: find.text('Estimated only'),
          ),
          findsOneWidget,
        );
        expect(chart, findsOneWidget);
        expect(
          find.descendant(of: chart, matching: find.text('~10m')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: chart, matching: find.text('~14m')),
          findsNothing,
        );

        await tester.tap(find.byTooltip('Previous week'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: trainingTile, matching: find.text('20 min')),
          findsOneWidget,
        );
        expect(chart, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'genuine unavailable, partial-source, and error states remain distinct from estimated-only',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final start = DateTime.utc(2025, 1, 6);
          final trainingTile = find.byKey(
            const Key('weekly_snapshot_training'),
          );
          final chart = find.byKey(const Key('weekly_training_duration_chart'));

          final bothUnavailable = weekWithDays(
            start,
            [
              for (var i = 0; i < 7; i++)
                HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
            ],
            workoutsAvailable: false,
            cardioAvailable: false,
          );
          await tester.pumpWidget(
            _host(
              WeeklyProgressAnalytics(
                current: bothUnavailable,
                previous: null,
                comparisonDayCount: 7,
              ),
              selectedDate: DateTime(2025, 1, 12),
              currentWeekStart: DateTime(2025, 1, 6),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: trainingTile,
              matching: find.text('Unavailable'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: trainingTile,
              matching: find.text('Active days unavailable'),
            ),
            findsOneWidget,
          );
          expect(chart, findsNothing);

          final cardioUnavailableWithEstimate = weekWithDays(
            start,
            [
              HomeDashboardWeeklyDay(
                date: start,
                completedStrengthWorkouts: 1,
                estimatedStrengthDurationSeconds: 600,
              ),
              for (var i = 1; i < 7; i++)
                HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
            ],
            workoutsAvailable: true,
            cardioAvailable: false,
          );
          await tester.pumpWidget(
            _host(
              WeeklyProgressAnalytics(
                current: cardioUnavailableWithEstimate,
                previous: null,
                comparisonDayCount: 7,
              ),
              selectedDate: DateTime(2025, 1, 12),
              currentWeekStart: DateTime(2025, 1, 6),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: trainingTile,
              matching: find.text('Unavailable'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: trainingTile,
              matching: find.text(
                '1 / 7 active days · ~10 min est. strength excluded',
              ),
            ),
            findsOneWidget,
          );
          expect(
            tester
                .getSemantics(
                  find.byKey(const Key('weekly_training_duration_day_1')),
                )
                .label,
            'Monday: no recorded duration; estimated strength: ~10 min (excluded from recorded total); cardio data unavailable',
          );

          await tester.pumpWidget(
            _host(
              null,
              selectedDate: DateTime(2025, 1, 12),
              currentWeekStart: DateTime(2025, 1, 6),
              error: 'Could not load weekly summary.',
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Could not load weekly summary.'), findsOneWidget);
          expect(find.text('Retry'), findsOneWidget);
          expect(chart, findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'weekly training duration chart renders cleanly at 320px width and 200% text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final start = DateTime.utc(2025, 1, 6);
        final analytics = WeeklyProgressAnalytics(
          current: weekWithDays(start, [
            HomeDashboardWeeklyDay(
              date: start,
              completedStrengthWorkouts: 1,
              cardioActivities: 1,
              workoutDurationSeconds: 1800,
              cardioDurationSeconds: 1800,
              estimatedStrengthDurationSeconds: 840,
            ),
            HomeDashboardWeeklyDay(
              date: start.add(const Duration(days: 1)),
              completedStrengthWorkouts: 1,
              estimatedStrengthDurationSeconds: 600,
            ),
            HomeDashboardWeeklyDay(
              date: start.add(const Duration(days: 2)),
              cardioActivities: 1,
              workoutDurationSeconds: 3665,
              cardioDurationSeconds: 3665,
            ),
            for (var i = 3; i < 7; i++)
              HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
          ]),
          previous: null,
          comparisonDayCount: 7,
        );

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: WeeklyProgressSection(
                    analytics: analytics,
                    selectedDate: DateTime(2025, 1, 12),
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
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('weekly_training_duration_chart')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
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
  bool nutritionAvailable = true,
  bool partial = false,
}) => HomeDashboardWeeklySummary(
  from: from,
  through: through,
  days: days,
  stepsPartial: stepsPartial,
  nutritionAvailable: nutritionAvailable,
  partial: partial,
);

HomeDashboardWeeklyDay _day(DateTime date, {int? steps, int? strength}) =>
    HomeDashboardWeeklyDay(
      date: date,
      steps: steps,
      completedStrengthWorkouts: strength,
    );
