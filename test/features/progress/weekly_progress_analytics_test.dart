import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
    'weekly comparison names its dates and explains a zero baseline',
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
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Comparison period (same weekdays): 12/30/2024 – 1/5/2025.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('previous total 0; percentage unavailable'),
        findsOneWidget,
      );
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
            ),
        ],
      );
      final analytics = WeeklyProgressAnalytics(
        current: summary,
        previous: null,
        comparisonDayCount: 7,
      );
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              colorSchemeSeed: Colors.teal,
              brightness: brightness,
            ),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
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
        );
        for (final heading in [
          'Training',
          'Nutrition',
          'Daily activity',
          'Weight',
        ]) {
          expect(find.text(heading), findsOneWidget);
        }
        for (final metric in [
          'Strength workouts',
          'Cardio sessions',
          'Strength duration',
          'Cardio duration',
          'Recorded cardio distance',
          'Calories',
          'Protein',
          'Carbohydrates',
          'Fat',
          'Hydration',
          'Steps',
          'Weight measurements',
        ]) {
          expect(find.text(metric), findsOneWidget);
        }
        expect(find.textContaining('69.5 kg latest'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}

HomeDashboardWeeklySummary _summary(
  DateTime from,
  List<HomeDashboardWeeklyDay> days, {
  required DateTime through,
  bool stepsPartial = false,
}) => HomeDashboardWeeklySummary(
  from: from,
  through: through,
  days: days,
  stepsPartial: stepsPartial,
);

HomeDashboardWeeklyDay _day(DateTime date, {int? steps, int? strength}) =>
    HomeDashboardWeeklyDay(
      date: date,
      steps: steps,
      completedStrengthWorkouts: strength,
    );
