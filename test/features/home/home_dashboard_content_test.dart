import 'dart:async';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_surface_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_content.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_weekly_section.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/nutrition/domain/daily_nutrition_summary.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/feature_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_auth_repository.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174099';
const _id1 = '123e4567-e89b-42d3-a456-426614174100';
const _id2 = '123e4567-e89b-42d3-a456-426614174101';
const _id3 = '123e4567-e89b-42d3-a456-426614174102';
final _now = DateTime.now().toUtc();
final _today = DateTime.now();

void main() {
  testWidgets('weekly charts preserve missing days and show saved zero', (
    tester,
  ) async {
    final summary = HomeDashboardWeeklySummary(
      from: DateTime(2026, 12, 7),
      through: DateTime(2026, 12, 10),
      days: [
        HomeDashboardWeeklyDay(date: DateTime(2026, 12, 7), steps: 0),
        HomeDashboardWeeklyDay(date: DateTime(2026, 12, 8)),
        HomeDashboardWeeklyDay(date: DateTime(2026, 12, 9), steps: 4000),
        HomeDashboardWeeklyDay(date: DateTime(2026, 12, 10), steps: 2500),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomeDashboardWeeklySection(
              summary: summary,
              loading: false,
              onRetry: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Weekly activity'), findsOneWidget);
    expect(find.text('Steps by day'), findsOneWidget);
    expect(find.text('—'), findsWidgets);
    expect(find.text('Mo'), findsWidgets);
    expect(find.text('Tu'), findsWidgets);
    final bars = tester.widgetList<Semantics>(find.byType(Semantics));
    expect(
      bars.any(
        (node) =>
            (node.properties.label ?? '').startsWith('Steps by day:') &&
            (node.properties.label ?? '').contains(
              'Dec 7, 2026 0 steps, Dec 8, 2026 not recorded',
            ),
      ),
      isTrue,
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
  });

  testWidgets('weekly charts expand with the actual week-to-date range', (
    tester,
  ) async {
    final monday = DateTime(2026, 12, 14);
    HomeDashboardWeeklySummary summaryForDays(int count) =>
        HomeDashboardWeeklySummary(
          from: monday,
          through: monday.add(Duration(days: count - 1)),
          days: List.generate(
            count,
            (index) => HomeDashboardWeeklyDay(
              date: monday.add(Duration(days: index)),
              steps: 0,
              hydrationMl: 0,
              consumedCaloriesKcal: 0,
              completedStrengthWorkouts: 0,
              cardioActivities: 0,
            ),
          ),
        );
    Future<void> pumpSummary(HomeDashboardWeeklySummary summary) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: summary,
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
    }

    await pumpSummary(summaryForDays(2));
    expect(find.text('Mo'), findsNWidgets(4));
    expect(find.text('Tu'), findsNWidgets(4));
    expect(find.text('We'), findsNothing);

    await pumpSummary(summaryForDays(7));
    expect(find.text('Mo'), findsNWidgets(4));
    expect(find.text('We'), findsNWidgets(4));
    expect(find.text('Su'), findsNWidgets(4));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
  });

  testWidgets('weekly charts label daily values and highlight the period end', (
    tester,
  ) async {
    final from = DateTime(2026, 12, 14);
    final summary = HomeDashboardWeeklySummary(
      from: from,
      through: from.add(const Duration(days: 2)),
      days: [
        HomeDashboardWeeklyDay(
          date: from,
          steps: 7000,
          hydrationMl: 1000,
          consumedCaloriesKcal: 1800,
          completedStrengthWorkouts: 1,
          cardioActivities: 0,
        ),
        HomeDashboardWeeklyDay(date: from.add(const Duration(days: 1))),
        HomeDashboardWeeklyDay(
          date: from.add(const Duration(days: 2)),
          steps: 6500,
          hydrationMl: 1500,
          consumedCaloriesKcal: 2100,
          completedStrengthWorkouts: 0,
          cardioActivities: 1,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomeDashboardWeeklySection(
              summary: summary,
              loading: false,
              onRetry: () {},
            ),
          ),
        ),
      ),
    );

    final stepsChart = find.byKey(const Key('weekly_chart_steps'));
    expect(
      find.descendant(of: stepsChart, matching: find.text('7,000')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: stepsChart, matching: find.text('6,500')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: stepsChart, matching: find.text('—')),
      findsOneWidget,
    );
    final todayCell = tester.widget<DecoratedBox>(
      find.byKey(const Key('weekly_chart_steps_day_2')),
    );
    expect(
      todayCell.decoration,
      BoxDecoration(
        color: AppTheme.light.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.compact),
      ),
    );
    expect(
      find.descendant(of: stepsChart, matching: find.text('Today')),
      findsOneWidget,
    );

    final stepsBar = tester.widget<Container>(
      find.byKey(const Key('weekly_chart_steps_bar_0')),
    );
    final waterBar = tester.widget<Container>(
      find.byKey(const Key('weekly_chart_hydration_bar_0')),
    );
    final caloriesBar = tester.widget<Container>(
      find.byKey(const Key('weekly_chart_calories_bar_0')),
    );
    final stepsColor = (stepsBar.decoration! as BoxDecoration).color;
    final waterColor = (waterBar.decoration! as BoxDecoration).color;
    final caloriesColor = (caloriesBar.decoration! as BoxDecoration).color;
    expect(stepsColor, AppTheme.light.colorScheme.secondary);
    expect(waterColor, AppColors.dataBlueOf(Brightness.light));
    expect(caloriesColor, AppTheme.light.colorScheme.tertiary);
    expect({stepsColor, waterColor, caloriesColor}.length, 3);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
  });

  testWidgets('weekly charts distinguish empty and unavailable data', (
    tester,
  ) async {
    final from = DateTime(2026, 12, 14);
    HomeDashboardWeeklySummary summary({bool stepsAvailable = true}) =>
        HomeDashboardWeeklySummary(
          from: from,
          through: from.add(const Duration(days: 1)),
          stepsAvailable: stepsAvailable,
          days: [
            HomeDashboardWeeklyDay(date: from),
            HomeDashboardWeeklyDay(date: from.add(const Duration(days: 1))),
          ],
        );
    Future<void> pumpSummary(HomeDashboardWeeklySummary value) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: value,
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
    }

    await pumpSummary(summary());
    expect(
      find.descendant(
        of: find.byKey(const Key('weekly_chart_steps')),
        matching: find.text('No daily values were recorded in this period.'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('weekly_chart_calories')),
        matching: find.text('No meals were recorded in this period.'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('weekly_chart_steps')),
        matching: find.byKey(const Key('weekly_chart_steps_bar_0')),
      ),
      findsNothing,
    );

    await pumpSummary(summary(stepsAvailable: false));
    expect(
      find.descendant(
        of: find.byKey(const Key('weekly_chart_steps')),
        matching: find.text('This metric is unavailable for this period.'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
  });

  testWidgets('weekly loading placeholders match daily chart structure', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomeDashboardWeeklySection(
              summary: null,
              loading: true,
              onRetry: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.byType(AppCard), findsNWidgets(5));
    for (final entry in const [
      ('steps', 'steps', 'Steps by day'),
      ('hydration', 'hydration', 'Water by day'),
      ('nutrition', 'calories', 'Calories by day'),
      ('training', 'workouts', 'Workouts by day'),
      ('weight', 'weight', 'Weight by day'),
    ]) {
      final groupFinder = find.byKey(
        Key('weekly_metric_group_loading_${entry.$1}'),
      );
      final chartFinder = find.byKey(Key('weekly_chart_loading_${entry.$2}'));
      expect(groupFinder, findsOneWidget);
      expect(
        find.descendant(of: groupFinder, matching: chartFinder),
        findsOneWidget,
      );
      final placeholder = tester.widget<Semantics>(chartFinder);
      expect(placeholder.properties.label, 'Loading ${entry.$3} chart');
    }
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
  });

  testWidgets(
    'weekly charts live inside domain cards, handle Weight range and empty states, and avoid pill legends',
    (tester) async {
      final from = DateTime.utc(2026, 12, 14);
      final summary = HomeDashboardWeeklySummary(
        from: from,
        through: from.add(const Duration(days: 2)),
        days: [
          HomeDashboardWeeklyDay(
            date: from,
            completedStrengthWorkouts: 1,
            cardioActivities: 0,
            consumedCaloriesKcal: 1800,
            hydrationMl: 1500,
            steps: 12345,
            weightMeasurements: 1,
            firstWeightKg: 72,
            latestWeightKg: 72,
            minimumWeightKg: 72,
            maximumWeightKg: 72,
          ),
          HomeDashboardWeeklyDay(date: from.add(const Duration(days: 1))),
          HomeDashboardWeeklyDay(
            date: from.add(const Duration(days: 2)),
            steps: 6500,
            weightMeasurements: 1,
            firstWeightKg: 71.5,
            latestWeightKg: 71.5,
            minimumWeightKg: 71.5,
            maximumWeightKg: 71.5,
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: summary,
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );

      // Five domain AppCards total (no standalone chart cards).
      expect(find.byType(AppCard), findsNWidgets(5));
      for (final pair in const [
        ('training', 'workouts'),
        ('nutrition', 'calories'),
        ('hydration', 'hydration'),
        ('steps', 'steps'),
        ('weight', 'weight'),
      ]) {
        expect(
          find.descendant(
            of: find.byKey(Key('weekly_metric_group_${pair.$1}')),
            matching: find.byKey(Key('weekly_chart_${pair.$2}')),
          ),
          findsOneWidget,
        );
      }

      // No AppRadii.pill legend badges inside weekly charts.
      final pillBoxes = tester.widgetList<DecoratedBox>(
        find.byType(DecoratedBox),
      );
      expect(
        pillBoxes.any((box) {
          final decoration = box.decoration;
          return decoration is BoxDecoration &&
              decoration.borderRadius == BorderRadius.circular(AppRadii.pill);
        }),
        isFalse,
      );

      // Compact label visually ('12.3k') while preserving exact value and
      // UTC-safe localized date in Semantics and Tooltip.
      expect(
        find.descendant(
          of: find.byKey(const Key('weekly_chart_steps')),
          matching: find.text('12.3k'),
        ),
        findsOneWidget,
      );
      final stepsSemantics = tester.widget<Semantics>(
        find.byKey(const Key('weekly_chart_steps')),
      );
      expect(
        stepsSemantics.properties.label,
        contains('Dec 14, 2026 12,345 steps'),
      );
      final day0Tooltip = tester.widget<Tooltip>(
        find.ancestor(
          of: find.byKey(const Key('weekly_chart_steps_day_0')),
          matching: find.byType(Tooltip),
        ),
      );
      expect(
        day0Tooltip.message,
        contains('Monday · Dec 14, 2026 · 12,345 steps'),
      );

      // Weight focused range (72 & 71.5 -> 71–72.5 kg), missing day preserved.
      expect(find.text('Displayed range: 71–72.5 kg'), findsOneWidget);
      final weightSemantics = tester.widget<Semantics>(
        find.byKey(const Key('weekly_chart_weight')),
      );
      expect(weightSemantics.properties.label, contains('Dec 14, 2026 72 kg'));
      expect(
        weightSemantics.properties.label,
        contains('Dec 15, 2026 not measured'),
      );
      expect(
        weightSemantics.properties.label,
        contains('Dec 16, 2026 Today · 71.5 kg'),
      );

      // Single measurement.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: HomeDashboardWeeklySummary(
                  from: from,
                  through: from,
                  days: [
                    HomeDashboardWeeklyDay(
                      date: from,
                      weightMeasurements: 1,
                      firstWeightKg: 71.5,
                      latestWeightKg: 71.5,
                      minimumWeightKg: 71.5,
                      maximumWeightKg: 71.5,
                    ),
                  ],
                ),
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Displayed range: 71–72 kg'), findsOneWidget);
      expect(
        find.text('One measurement recorded. Add another to track change.'),
        findsOneWidget,
      );

      // Identical measurements across multiple days.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: HomeDashboardWeeklySummary(
                  from: from,
                  through: from.add(const Duration(days: 1)),
                  days: [
                    HomeDashboardWeeklyDay(
                      date: from,
                      weightMeasurements: 1,
                      firstWeightKg: 70,
                      latestWeightKg: 70,
                      minimumWeightKg: 70,
                      maximumWeightKg: 70,
                    ),
                    HomeDashboardWeeklyDay(
                      date: from.add(const Duration(days: 1)),
                      weightMeasurements: 1,
                      firstWeightKg: 70,
                      latestWeightKg: 70,
                      minimumWeightKg: 70,
                      maximumWeightKg: 70,
                    ),
                  ],
                ),
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Displayed range: 69.5–70.5 kg'), findsOneWidget);

      // Empty vs unavailable weight chart.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: HomeDashboardWeeklySummary(
                  from: from,
                  through: from,
                  days: [HomeDashboardWeeklyDay(date: from)],
                ),
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('No weight was measured in this period.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('weekly_weight_chart_range')), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: HomeDashboardWeeklySummary(
                  from: from,
                  through: from,
                  weightAvailable: false,
                  days: [HomeDashboardWeeklyDay(date: from)],
                ),
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('weekly_chart_weight')),
          matching: find.text('This metric is unavailable for this period.'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
      );
    },
  );

  testWidgets(
    'workouts chart preserves available source and shows scoped partial notices',
    (tester) async {
      final from = DateTime(2026, 12, 14);

      // Cardio unavailable: strength values (including genuine 0) remain.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: HomeDashboardWeeklySummary(
                  from: from,
                  through: from.add(const Duration(days: 1)),
                  partial: true,
                  cardioAvailable: false,
                  stepsPartial: true,
                  days: [
                    HomeDashboardWeeklyDay(
                      date: from,
                      completedStrengthWorkouts: 0,
                      steps: 4000,
                    ),
                    HomeDashboardWeeklyDay(
                      date: from.add(const Duration(days: 1)),
                      completedStrengthWorkouts: 2,
                      steps: 5000,
                    ),
                  ],
                ),
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('Showing strength only; cardio data is unavailable.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('weekly_chart_workouts_bar_0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('weekly_chart_workouts_bar_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('weekly_chart_partial_steps')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('weekly_chart_partial_hydration')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('weekly_chart_partial_calories')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('weekly_chart_partial_weight')),
        findsNothing,
      );

      // Strength unavailable: cardio values remain.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: HomeDashboardWeeklySummary(
                  from: from,
                  through: from,
                  partial: true,
                  workoutsAvailable: false,
                  days: [
                    HomeDashboardWeeklyDay(date: from, cardioActivities: 1),
                  ],
                ),
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('Showing cardio only; strength data is unavailable.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('weekly_chart_workouts_bar_0')),
        findsOneWidget,
      );

      // Both workout sources unavailable: empty unavailable state, no bars,
      // no duplicate partial warning inside workouts chart.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: HomeDashboardWeeklySummary(
                  from: from,
                  through: from,
                  partial: true,
                  workoutsAvailable: false,
                  cardioAvailable: false,
                  days: [HomeDashboardWeeklyDay(date: from)],
                ),
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('weekly_chart_workouts')),
          matching: find.text('This metric is unavailable for this period.'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('weekly_chart_workouts_bar_0')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('weekly_chart_partial_workouts')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
      );
    },
  );

  testWidgets('weekly metrics remain in their five labeled groups', (
    tester,
  ) async {
    final from = DateTime(2026, 12, 14);
    final days = List.generate(
      2,
      (index) => HomeDashboardWeeklyDay(
        date: from.add(Duration(days: index)),
        completedStrengthWorkouts: 1,
        cardioActivities: 1,
        workoutDurationSeconds: 3600,
        strengthDurationSeconds: 2400,
        cardioDurationSeconds: 1200,
        cardioDistanceKm: 4.25,
        cardioDistanceRecordedActivities: 1,
        consumedCaloriesKcal: 1800,
        nutritionEntries: 2,
        proteinG: 120,
        carbohydratesG: 210,
        fatG: 65,
        hydrationMl: 1800,
        steps: 6500,
        weightMeasurements: 1,
        firstWeightKg: 72,
        latestWeightKg: 71.5,
        minimumWeightKg: 71.5,
        maximumWeightKg: 72,
      ),
    );
    final summary = HomeDashboardWeeklySummary(
      from: from,
      through: from.add(const Duration(days: 1)),
      days: days,
      hydrationGoalMl: 2000,
      stepsGoal: 8000,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomeDashboardWeeklySection(
              summary: summary,
              loading: false,
              onRetry: () {},
            ),
          ),
        ),
      ),
    );

    for (final group in [
      'Training',
      'Nutrition',
      'Hydration',
      'Steps',
      'Weight',
    ]) {
      expect(find.text(group), findsWidgets);
    }
    expect(find.text('Consistency'), findsNothing);
    expect(
      find.ancestor(
        of: find.text('Strength'),
        matching: find.byKey(const Key('weekly_metric_group_training')),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Strength duration'),
        matching: find.byKey(const Key('weekly_metric_group_training')),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Cardio duration'),
        matching: find.byKey(const Key('weekly_metric_group_training')),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Cardio distance'),
        matching: find.byKey(const Key('weekly_metric_group_training')),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Calories total'),
        matching: find.byKey(const Key('weekly_metric_group_nutrition')),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Calories total'),
        matching: find.byKey(const Key('weekly_metric_group_training')),
      ),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.text('Nutrition days'),
        matching: find.byKey(const Key('weekly_metric_group_nutrition')),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Water days'),
        matching: find.byKey(const Key('weekly_metric_group_hydration')),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Best step day'),
        matching: find.byKey(const Key('weekly_metric_group_steps')),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Weight range'),
        matching: find.byKey(const Key('weekly_metric_group_weight')),
      ),
      findsOneWidget,
    );

    const metricLabels = [
      'Strength:',
      'Cardio:',
      'Active days:',
      'Recorded strength + cardio:',
      'Strength duration:',
      'Cardio duration:',
      'Cardio distance:',
      'Calories total:',
      'Nutrition days:',
      'Protein total:',
      'Carbs total:',
      'Fat total:',
      'Water total:',
      'Water days:',
      'Steps total:',
      'Step days:',
      'Best step day:',
      'Weight:',
      'Weight change:',
      'Weight range:',
      'Weight first → latest:',
    ];
    final semanticsLabels = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .map((node) => node.properties.label ?? '')
        .toList();
    expect(
      semanticsLabels.any((value) => value.startsWith('Consistency:')),
      isFalse,
    );
    for (final label in metricLabels) {
      expect(semanticsLabels.any((value) => value.startsWith(label)), isTrue);
    }
    expect(
      semanticsLabels.where(
        (value) => metricLabels.any((label) => value.startsWith(label)),
      ),
      hasLength(21),
    );
    expect(find.text('2 of 2 days'), findsOneWidget);
    expect(find.text('2h 0m'), findsOneWidget);
    expect(find.text('1h 20m'), findsOneWidget);
    expect(find.text('0h 40m'), findsOneWidget);
    expect(find.text('8.5 km'), findsOneWidget);
    expect(find.text('3,600 kcal · avg 1,800'), findsOneWidget);
    expect(find.text('3.6 L · avg 1.8 L'), findsOneWidget);
    expect(find.text('13,000 · avg 6,500'), findsOneWidget);
    expect(find.text('2 measurements'), findsOneWidget);
    expect(find.text('-0.5 kg'), findsOneWidget);
    expect(find.text('71.5–72 kg'), findsOneWidget);
    expect(find.text('72 → 71.5 kg'), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
  });

  testWidgets(
    'weekly metrics format partial workout coverage, weight-change guards, unavailable states, and semantics',
    (tester) async {
      final from = DateTime(2026, 12, 14);
      final singleMeasurementSummary = HomeDashboardWeeklySummary(
        from: from,
        through: from.add(const Duration(days: 1)),
        days: [
          HomeDashboardWeeklyDay(
            date: from,
            completedStrengthWorkouts: 1,
            cardioActivities: 2,
            strengthDurationSeconds: 1800,
            cardioDurationSeconds: 900,
            cardioDistanceKm: 4.25,
            cardioDistanceRecordedActivities: 1,
            weightMeasurements: 1,
            firstWeightKg: 71.5,
            latestWeightKg: 71.5,
            minimumWeightKg: 71.5,
            maximumWeightKg: 71.5,
          ),
          HomeDashboardWeeklyDay(date: from.add(const Duration(days: 1))),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: singleMeasurementSummary,
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('1 workout'), findsOneWidget);
      expect(find.text('2 sessions'), findsOneWidget);
      expect(find.text('1 of 2 days'), findsOneWidget);
      expect(find.text('4.25 km (1 of 2 recorded)'), findsOneWidget);
      expect(find.text('1 measurement'), findsOneWidget);
      expect(find.text('Not enough records'), findsOneWidget);
      expect(find.text('+0.0 kg'), findsNothing);
      expect(find.text('71.5 kg'), findsNWidgets(2));
      expect(find.text('Consistency'), findsNothing);

      final activeDaysSemantics = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.container &&
            (widget.properties.label ?? '').startsWith('Active days:'),
      );
      expect(activeDaysSemantics, findsOneWidget);
      expect(
        find.descendant(
          of: activeDaysSemantics,
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );
      expect(
        find.ancestor(
          of: find.byIcon(Icons.fitness_center_outlined),
          matching: find.byType(ExcludeSemantics),
        ),
        findsOneWidget,
      );

      // Equal measurements report genuine 0 kg instead of Not enough records.
      final equalWeightSummary = HomeDashboardWeeklySummary(
        from: from,
        through: from.add(const Duration(days: 1)),
        days: [
          HomeDashboardWeeklyDay(
            date: from,
            cardioActivities: 1,
            cardioDurationSeconds: 0,
            cardioDistanceKm: 0,
            cardioDistanceRecordedActivities: 1,
            weightMeasurements: 1,
            firstWeightKg: 70,
            latestWeightKg: 70,
            minimumWeightKg: 70,
            maximumWeightKg: 70,
          ),
          HomeDashboardWeeklyDay(
            date: from.add(const Duration(days: 1)),
            weightMeasurements: 1,
            firstWeightKg: 70,
            latestWeightKg: 70,
            minimumWeightKg: 70,
            maximumWeightKg: 70,
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: equalWeightSummary,
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('0 kg'), findsOneWidget);
      expect(find.text('0h 0m'), findsOneWidget);
      expect(find.text('0 km'), findsOneWidget);

      // Unavailable sources stay distinct from loaded-empty sources.
      final mixedAvailabilitySummary = HomeDashboardWeeklySummary(
        from: from,
        through: from,
        workoutsAvailable: false,
        weightAvailable: false,
        days: [HomeDashboardWeeklyDay(date: from)],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: mixedAvailabilitySummary,
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );

      final semanticsLabels = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .map((node) => node.properties.label ?? '')
          .toList();
      expect(
        semanticsLabels.contains('Recorded strength + cardio: Unavailable'),
        isTrue,
      );
      expect(
        semanticsLabels.contains('Strength duration: Unavailable'),
        isTrue,
      );
      expect(semanticsLabels.contains('Cardio duration: Not recorded'), isTrue);
      expect(semanticsLabels.contains('Cardio distance: Not recorded'), isTrue);
      expect(semanticsLabels.contains('Weight change: Unavailable'), isTrue);
      expect(semanticsLabels.contains('Weight range: Unavailable'), isTrue);
      expect(
        semanticsLabels.contains('Weight first → latest: Unavailable'),
        isTrue,
      );
      expect(semanticsLabels.contains('Weight: Unavailable'), isTrue);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
      );
    },
  );

  testWidgets('weekly section remains readable in dark narrow layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    final summary = HomeDashboardWeeklySummary(
      from: DateTime(2026, 12, 7),
      through: DateTime(2026, 12, 10),
      stepsAvailable: false,
      days: List.generate(
        4,
        (i) => HomeDashboardWeeklyDay(date: DateTime(2026, 12, 7 + i)),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.teal,
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomeDashboardWeeklySection(
              summary: summary,
              loading: false,
              onRetry: () {},
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final semantics = tester.widgetList<Semantics>(find.byType(Semantics));
    expect(
      semantics.any(
        (node) => (node.properties.label ?? '').contains(
          'Steps by day: Dec 7, 2026 unavailable',
        ),
      ),
      isTrue,
    );
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('weekly unavailable state exposes a working retry action', (
    tester,
  ) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomeDashboardWeeklySection(
              summary: null,
              loading: false,
              onRetry: () => retried = true,
            ),
          ),
        ),
      ),
    );

    expect(
      find.text('Weekly activity is unavailable right now.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
    final retryButton = find.byKey(const Key('home_weekly_retry'));
    expect(retryButton, findsOneWidget);
    expect(
      tester.getSize(retryButton).height,
      greaterThanOrEqualTo(AppSizes.minimumTapTarget),
    );
    expect(
      find.ancestor(of: retryButton, matching: find.byType(AppCard)),
      findsOneWidget,
    );
    await tester.tap(retryButton);
    expect(retried, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'weekly section uses top-level localized header, partial banner, and responsive domain AppCards',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final from = DateTime.utc(2026, 12, 7);
      final through = DateTime.utc(2026, 12, 13);
      final summary = HomeDashboardWeeklySummary(
        from: from,
        through: through,
        partial: true,
        days: List.generate(
          7,
          (i) => HomeDashboardWeeklyDay(
            date: from.add(Duration(days: i)),
            steps: i == 2 ? null : 3000 + i * 1800,
            hydrationMl: 1200 + i * 200,
            consumedCaloriesKcal: 1800 + i * 100,
            completedStrengthWorkouts: i.isEven ? 1 : 0,
            cardioActivities: i.isOdd ? 1 : 0,
            weightMeasurements: i == 3 ? 0 : 1,
            firstWeightKg: i == 3 ? null : 72 - i * 0.1,
            latestWeightKg: i == 3 ? null : 72 - i * 0.1,
            minimumWeightKg: i == 3 ? null : 72 - i * 0.1,
            maximumWeightKg: i == 3 ? null : 72 - i * 0.1,
          ),
        ),
      );

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final contentWidth in const <double>[
          320,
          360,
          390,
          600,
          720,
          840,
          1024,
          1280,
        ]) {
          tester.view.physicalSize = Size(
            contentWidth + AppSpacing.md * 2,
            900,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: HomeDashboardWeeklySection(
                    summary: summary,
                    loading: false,
                    onRetry: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          final reason = '${theme.brightness.name} @ ${contentWidth.toInt()}px';
          expect(
            find.ancestor(
              of: find.text('Weekly activity'),
              matching: find.byType(AppCard),
            ),
            findsNothing,
            reason: reason,
          );
          final loc = MaterialLocalizations.of(
            tester.element(find.text('Weekly activity')),
          );
          final expectedSubtitle =
              '${loc.formatMediumDate(DateTime(from.year, from.month, from.day))} – '
              '${loc.formatMediumDate(DateTime(through.year, through.month, through.day))} · Week to date';
          expect(find.text(expectedSubtitle), findsOneWidget, reason: reason);
          expect(
            find.byKey(const Key('home_weekly_partial_notice')),
            findsOneWidget,
            reason: reason,
          );

          final wrapFinder = contentWidth >= 720
              ? find.byKey(const Key('home_weekly_groups_wide'))
              : find.byKey(const Key('home_weekly_groups_compact'));
          expect(wrapFinder, findsOneWidget, reason: reason);
          final wrapRect = tester.getRect(wrapFinder);
          final weightSlotRect = tester.getRect(
            find.byKey(const Key('home_weekly_weight_group_slot')),
          );
          expect(
            weightSlotRect.width,
            closeTo(wrapRect.width, 1),
            reason: reason,
          );
          expect(tester.takeException(), isNull, reason: reason);
        }
      }

      // Live-region partial banner, excluded decorative icons, and tooltips
      // excluded from duplicate semantics announcements.
      final partialSemantics = tester.widget<Semantics>(
        find
            .ancestor(
              of: find.byKey(const Key('home_weekly_partial_notice')),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(partialSemantics.properties.liveRegion, isTrue);
      expect(
        find.ancestor(
          of: find.descendant(
            of: find.byKey(const Key('home_weekly_partial_notice')),
            matching: find.byIcon(Icons.info_outline),
          ),
          matching: find.byType(ExcludeSemantics),
        ),
        findsOneWidget,
      );
      final tooltips = tester.widgetList<Tooltip>(find.byType(Tooltip));
      expect(tooltips, isNotEmpty);
      expect(tooltips.every((tip) => tip.excludeFromSemantics == true), isTrue);

      // Non-partial summary hides partial banner.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: HomeDashboardWeeklySummary(
                  from: from,
                  through: through,
                  partial: false,
                  days: List.generate(
                    7,
                    (i) => HomeDashboardWeeklyDay(
                      date: from.add(Duration(days: i)),
                    ),
                  ),
                ),
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('home_weekly_partial_notice')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'weekly section handles elevated text scales, loading breakpoint, and unavailable semantics',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final from = DateTime.utc(2026, 12, 14);
      final through = from.add(const Duration(days: 6));
      final summary = HomeDashboardWeeklySummary(
        from: from,
        through: through,
        partial: true,
        cardioAvailable: false,
        days: List.generate(
          7,
          (i) => HomeDashboardWeeklyDay(
            date: from.add(Duration(days: i)),
            steps: 12345 - i * 1100,
            hydrationMl: 2000,
            consumedCaloriesKcal: 2100,
            completedStrengthWorkouts: i.isEven ? 1 : 0,
            weightMeasurements: 1,
            firstWeightKg: 100.5 - i * 0.1,
            latestWeightKg: 100.5 - i * 0.1,
            minimumWeightKg: 100.5 - i * 0.1,
            maximumWeightKg: 100.5 - i * 0.1,
          ),
        ),
      );

      for (final width in const <double>[320, 720, 1280]) {
        for (final scale in const <double>[1.3, 1.5, 2.0]) {
          tester.view.physicalSize = Size(width + AppSpacing.md * 2, 1200);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: HomeDashboardWeeklySection(
                    summary: summary,
                    loading: false,
                    onRetry: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: '${width.toInt()}px @ ${scale}x',
          );
        }
      }

      // Loading breakpoint switches at 720px with full-width Weight slot.
      tester.view.physicalSize = Size(360 + AppSpacing.md * 2, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: HomeDashboardWeeklySection(
                summary: null,
                loading: true,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const Key('home_weekly_loading_groups_compact')),
        findsOneWidget,
      );

      tester.view.physicalSize = Size(720 + AppSpacing.md * 2, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: HomeDashboardWeeklySection(
                summary: null,
                loading: true,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const Key('home_weekly_loading_groups_wide')),
        findsOneWidget,
      );
      final loadingWrapRect = tester.getRect(
        find.byKey(const Key('home_weekly_loading_groups_wide')),
      );
      final loadingWeightRect = tester.getRect(
        find.byKey(const Key('home_weekly_loading_weight_group_slot')),
      );
      expect(loadingWeightRect.width, closeTo(loadingWrapRect.width, 1));

      // Unavailable state keeps Retry >= 48x48 and excludes decorative icon.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardWeeklySection(
                summary: null,
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      final retrySize = tester.getSize(
        find.byKey(const Key('home_weekly_retry')),
      );
      expect(retrySize.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
      expect(retrySize.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
      expect(
        find.ancestor(
          of: find.byIcon(Icons.cloud_off_outlined),
          matching: find.byType(ExcludeSemantics),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('populated overview displays real feature summaries', (
    tester,
  ) async {
    await _pumpContent(tester, _populatedSummary());

    expect(find.text('2 activities'), findsOneWidget);
    expect(find.text('620.5 kcal'), findsWidgets);
    expect(find.text('750 ml'), findsWidgets);
    expect(find.text('6,000 steps'), findsWidgets);
    expect(find.textContaining('72.50 kg'), findsWidgets);
    expect(find.text('45 min'), findsOneWidget);
    expect(find.text('Upper Body Strength'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('home_strength_sessions_metric')),
        matching: find.text('Strength sessions'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('home_cardio_activities_metric')),
        matching: find.text('Cardio activities'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('home_cardio_activities_metric')),
        matching: find.text('30 min'),
      ),
      findsOneWidget,
    );
    expect(find.text('Protein'), findsWidgets);
    expect(find.text('Carbs'), findsOneWidget);
    expect(find.text('40.5 g'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('home_daily_goal_calories')),
        matching: find.text('620.5'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('home_daily_goal_calories')),
        matching: find.text('/ 2,000 kcal'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('home_daily_goal_calories')),
        matching: find.text('31.0% · 1,379.5 kcal remaining'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('home_daily_goal_protein')),
        matching: find.text('of 120 g'),
      ),
      findsOneWidget,
    );
    expect(find.text('1.25 L'), findsNothing);
    expect(find.text('4,000 steps'), findsNothing);
    expect(find.text('2.50 kg above target'), findsOneWidget);
    expect(find.text('1,379.5 kcal'), findsNothing);
    expect(find.text('0 of 6 configured daily goals achieved'), findsOneWidget);
    expect(
      find.byKey(const Key('home_daily_goal_progress_calories')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_daily_goal_progress_protein')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_daily_goal_progress_carbohydrates')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_daily_goal_progress_fat')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_daily_goal_progress_water')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_daily_goal_progress_steps')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_calories_consumed_metric')),
      findsNothing,
    );
    expect(find.byKey(const Key('home_nutrition_macro_summary')), findsNothing);
    expect(find.text('Meals recorded today.'), findsOneWidget);
    expect(
      find.byKey(const Key('home_nutrition_meal_fallback')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_strength_sessions_metric')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_hydration_intake_metric')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('home_steps_recorded_metric')), findsOneWidget);
    expect(find.byKey(const Key('home_weight_latest_metric')), findsOneWidget);
  });

  testWidgets('step and hydration metrics show progress only with valid data', (
    tester,
  ) async {
    await _pumpContent(
      tester,
      _populatedSummary(
        hydrationMl: 1000,
        hydrationGoal: _hydrationGoal(2000),
        stepRecord: _stepRecord(5000),
        stepGoal: _stepGoal(10000),
      ),
    );

    expect(
      find.byKey(const Key('home_hydration_goal_indicator')),
      findsNothing,
    );
    expect(find.byKey(const Key('home_steps_goal_indicator')), findsNothing);
    expect(
      find.byKey(const Key('home_daily_goal_progress_water')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_daily_goal_progress_steps')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('home_hydration_intake_metric')),
        matching: find.text('1 L'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('home_steps_recorded_metric')),
        matching: find.text('5,000'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpContent(
      tester,
      _populatedSummary(
        hydrationMl: 0,
        hydrationGoal: _hydrationGoal(2000),
        stepGoal: _stepGoal(10000),
        stepsSection: HomeDashboardAvailable(
          HomeDashboardStepsSummary(
            record: null,
            goal: HomeDashboardAvailable(_stepGoal(10000)),
          ),
        ),
      ),
    );
    expect(
      find.byKey(const Key('home_hydration_goal_indicator')),
      findsNothing,
    );
    expect(find.byKey(const Key('home_steps_goal_indicator')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('home_hydration_intake_metric')),
        matching: find.text('0 ml'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('home_hydration_intake_metric')),
        matching: find.text('No water logged today.'),
      ),
      findsOneWidget,
    );
    expect(find.text('No water logged'), findsWidgets);
    expect(find.text('Not recorded'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('over-target step and hydration indicators stay neutral', (
    tester,
  ) async {
    await _pumpContent(
      tester,
      _populatedSummary(
        hydrationMl: 2500,
        hydrationGoal: _hydrationGoal(2000),
        stepRecord: _stepRecord(12500),
        stepGoal: _stepGoal(10000),
      ),
    );
    expect(
      find.byKey(const Key('home_hydration_goal_indicator')),
      findsNothing,
    );
    expect(find.byKey(const Key('home_steps_goal_indicator')), findsNothing);
    expect(
      find.byKey(const Key('home_hydration_intake_metric')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('home_steps_recorded_metric')), findsOneWidget);
    expect(find.byKey(const Key('home_weight_latest_metric')), findsOneWidget);
    expect(
      find.byKey(const Key('home_strength_sessions_metric')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_cardio_activities_metric')),
      findsOneWidget,
    );
  });

  testWidgets('goal indicators retain raw progress below at and above target', (
    tester,
  ) async {
    final goal = _nutritionGoal(
      calories: 1000,
      protein: 40,
      carbohydrates: 100,
      fat: 20,
    );
    await _pumpContent(
      tester,
      _populatedSummary(
        calories: 500,
        protein: 40,
        carbohydrates: 150,
        fat: 0,
        nutritionGoal: goal,
        hydrationMl: 3000,
        hydrationGoal: _hydrationGoal(2000),
        stepRecord: _stepRecord(15000),
        stepGoal: _stepGoal(10000),
      ),
    );

    final semantics = tester.ensureSemantics();
    try {
      expect(find.text('50% · 500 kcal remaining'), findsOneWidget);
      expect(find.text('150%'), findsNWidgets(2));
      expect(find.text('Goal reached'), findsWidgets);
      expect(find.text('50 g over goal'), findsOneWidget);
      expect(find.text('1 L over goal'), findsWidgets);
      expect(find.text('5,000 steps over goal'), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(const Key('home_daily_goal_carbohydrates')),
          matching: find.text('150 g'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_daily_goal_carbohydrates')),
          matching: find.text('of 100 g'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'Protein: 40 g of 40 g, 100 percent')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(r'Carbohydrates: 150 g of 100 g, 150 percent'),
        ),
        findsOneWidget,
      );
      expect(find.text('3 L of 2 L'), findsOneWidget);
      expect(find.text('15,000 steps of 10,000 steps'), findsOneWidget);

      final caloriesIndicator = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('home_daily_goal_progress_calories')),
      );
      final carbsIndicator = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('home_daily_goal_progress_carbohydrates')),
      );
      final overGoalIndicator = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('home_daily_goal_progress_water')),
      );
      expect(caloriesIndicator.value, 0.5);
      expect(carbsIndicator.value, 1);
      expect(overGoalIndicator.value, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          calories: 1000,
          nutritionGoal: _nutritionGoal(calories: 1000),
        ),
      );
      expect(find.text('100% · Goal reached'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          calories: 1500,
          nutritionGoal: _nutritionGoal(calories: 1000),
        ),
      );
      expect(find.text('150% · 500 kcal over goal'), findsOneWidget);
      final caloriesOverGoal = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('home_daily_goal_progress_calories')),
      );
      expect(caloriesOverGoal.value, 1);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'logged zero intake is distinct from missing intake; unset targets do not',
    (tester) async {
      await _pumpContent(
        tester,
        _populatedSummary(
          mealCount: 1,
          calories: 0,
          protein: 0,
          carbohydrates: 0,
          fat: 0,
          nutritionGoal: _nutritionGoal(calories: 1000),
          hydrationMl: 500,
          hydrationGoal: _hydrationGoal(2000),
          stepRecord: _stepRecord(0),
          stepGoal: _stepGoal(10000),
        ),
      );
      expect(
        find.text('0 of 3 configured daily goals achieved'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_daily_goal_calories')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_daily_goal_calories')),
          matching: find.text('/ 1,000 kcal'),
        ),
        findsOneWidget,
      );
      expect(find.text('0% · 1,000 kcal remaining'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('home_daily_goal_progress_calories')),
            )
            .value,
        0,
      );
      expect(find.text('500 ml of 2 L'), findsOneWidget);
      expect(find.text('0 steps of 10,000 steps'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          mealCount: 0,
          noNutritionGoal: true,
          noHydrationGoal: true,
          noStepGoal: true,
          weightGoal: _weightGoal(65),
        ),
      );
      expect(find.text('No daily goals configured'), findsOneWidget);
      expect(find.text('Weight goal'), findsOneWidget);
      expect(find.text('65.00 kg'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    },
  );

  testWidgets(
    'missing meal and hydration records await data while saved zero steps count',
    (tester) async {
      await _pumpContent(
        tester,
        _populatedSummary(
          mealCount: 0,
          nutritionGoal: _nutritionGoal(calories: 1000),
          hydrationMl: 0,
          hydrationGoal: _hydrationGoal(2000),
          stepRecord: _stepRecord(0),
          stepGoal: _stepGoal(10000),
        ),
      );

      expect(
        find.text(
          '0 of 1 evaluable daily goals achieved · 2 awaiting today’s data',
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_daily_goal_calories')),
          matching: find.text('Not recorded'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_daily_goal_calories')),
          matching: find.text('/ 1,000 kcal'),
        ),
        findsOneWidget,
      );
      expect(find.text('No meals logged today.'), findsNWidgets(2));
      expect(
        find.descendant(
          of: find.byKey(const Key('home_nutrition_empty_state')),
          matching: find.text('No meals logged today.'),
        ),
        findsOneWidget,
      );
      expect(find.text('Not recorded of 2 L'), findsOneWidget);
      expect(find.text('No water logged today'), findsWidgets);
      expect(find.text('0 steps of 10,000 steps'), findsOneWidget);
      expect(
        find.byKey(const Key('home_daily_goal_progress_calories')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('home_daily_goal_progress_water')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('home_daily_goal_progress_steps')),
        findsOneWidget,
      );
    },
  );

  testWidgets('partial and unavailable data are excluded from goal counts', (
    tester,
  ) async {
    await _pumpContent(
      tester,
      _populatedSummary(
        calories: 500,
        nutritionGoal: _nutritionGoal(calories: 1000),
        partialNutrition: true,
        stepsSection: HomeDashboardAvailable(
          HomeDashboardStepsSummary(
            record: _stepRecord(5000),
            goal: const HomeDashboardUnavailable(
              HomeDashboardUnavailableReason.unavailable,
            ),
          ),
          partial: true,
        ),
      ),
    );
    expect(find.text('Partial intake · progress unavailable.'), findsOneWidget);
    expect(find.textContaining('50%'), findsNothing);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('home_daily_goal_completion')))
          .data,
      '0 of 1 evaluable daily goals achieved · 1 awaiting today’s data · Some data unavailable',
    );
    expect(find.textContaining('Some data unavailable'), findsOneWidget);
    expect(find.byKey(const Key('home_daily_goals_partial')), findsOneWidget);
    expect(
      find.byKey(const Key('home_daily_goal_progress_calories')),
      findsNothing,
    );
  });

  testWidgets('goal setup and management actions use existing feature routes', (
    tester,
  ) async {
    final opened = <String>[];
    await _pumpContent(
      tester,
      _populatedSummary(
        mealCount: 0,
        noNutritionGoal: true,
        noHydrationGoal: true,
        noStepGoal: true,
      ),
      onOpen: (section) => opened.add(section),
    );
    for (final entry in [
      (const Key('home_manage_nutrition_goals'), 'nutrition'),
      (const Key('home_manage_hydration_goal'), 'hydration'),
      (const Key('home_manage_steps_goal'), 'steps'),
    ]) {
      final button = find.byKey(entry.$1);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
    }
    expect(opened, ['nutrition', 'hydration', 'steps']);
  });

  testWidgets('refresh and Home reactivation reload updated goal data', (
    tester,
  ) async {
    var refreshVersion = 0;
    late StateSetter updateParent;
    final steps = _CountingSteps();
    final repository = HomeDashboardRepository(
      currentUserId: () => _owner,
      steps: steps,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: StatefulBuilder(
          builder: (context, setState) {
            updateParent = setState;
            return HomePage(
              refreshVersion: refreshVersion,
              dashboardRepository: repository,
            );
          },
        ),
      ),
    );
    await _pumpSettleSafe(tester);
    expect(steps.goalReads, 1);
    expect(find.text('Daily steps goal not set.'), findsOneWidget);

    steps.goal = _stepGoal(8000);
    await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
    await _pumpSettleSafe(tester);
    expect(steps.goalReads, 2);
    expect(find.textContaining('8,000 step goal'), findsOneWidget);

    steps.goal = _stepGoal(9000);
    updateParent(() => refreshVersion++);
    await _pumpSettleSafe(tester);
    expect(steps.goalReads, 3);
    expect(find.textContaining('9,000 step goal'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets(
    'Home loading placeholders stay valid at narrow viewport widths',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final daily = Completer<DailyStepsResult<DailyStepRecord?>>();
      final weekly = Completer<DailyStepsResult<List<DailyStepRecord>>>();
      final repository = HomeDashboardRepository(
        currentUserId: () => _owner,
        steps: _GatedSteps(daily, weeklyPending: weekly),
      );

      for (final width in [320.0, 360.0, 375.0, 430.0]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: Scaffold(body: HomePage(dashboardRepository: repository)),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('home_dashboard_loading_content')),
          findsOneWidget,
          reason:
              'Home should remain in the controlled loading state at $width px',
        );
        final metricsWrap = find.byKey(
          const Key('home_loading_overview_metrics'),
        );
        expect(metricsWrap, findsOneWidget);
        final placeholderFinder = find.descendant(
          of: metricsWrap,
          matching: find.byType(SizedBox),
        );
        final placeholders = tester.widgetList<SizedBox>(placeholderFinder);
        expect(placeholders, hasLength(4));
        for (final placeholder in placeholders) {
          final size = tester.getSize(find.byWidget(placeholder));
          expect(size.width, greaterThan(0), reason: 'at $width px');
          expect(size.height, 96, reason: 'at $width px');
        }
        expect(tester.takeException(), isNull, reason: 'at $width px');
      }

      daily.complete(const DailyStepsSuccess(null));
      weekly.complete(const DailyStepsSuccess(<DailyStepRecord>[]));
      await _pumpSettleSafe(tester);
      expect(find.text('Daily overview'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      repository.dispose();
    },
  );

  testWidgets(
    'first-load layout preserves scroll position across daily and weekly completion',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final daily = Completer<DailyStepsResult<DailyStepRecord?>>();
      final weekly = Completer<DailyStepsResult<List<DailyStepRecord>>>();
      final repository = HomeDashboardRepository(
        currentUserId: () => _owner,
        steps: _GatedSteps(daily, weeklyPending: weekly),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          home: Scaffold(body: HomePage(dashboardRepository: repository)),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('home_dashboard_loading_content')),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is LinearProgressIndicator &&
              widget.semanticsLabel == 'Loading weekly activity',
        ),
        findsOneWidget,
      );
      final listFinder = find.byKey(const Key('home_dashboard_scroll_view'));
      expect(find.byType(SingleChildScrollView), findsOneWidget);
      expect(find.byType(ListView), findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
        findsOneWidget,
      );
      final controller = tester
          .widget<SingleChildScrollView>(listFinder)
          .controller!;
      await tester.drag(listFinder, const Offset(0, -430));
      await tester.pump(const Duration(milliseconds: 500));
      final offsetBeforeDaily = controller.offset;
      expect(offsetBeforeDaily, greaterThan(100));

      daily.complete(const DailyStepsSuccess(null));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Daily overview'), findsOneWidget);
      expect(
        find.byKey(const Key('home_dashboard_loading_content')),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is LinearProgressIndicator &&
              widget.semanticsLabel == 'Loading weekly activity',
        ),
        findsOneWidget,
      );
      expect(controller.offset, closeTo(offsetBeforeDaily, 1));

      weekly.complete(const DailyStepsSuccess(<DailyStepRecord>[]));
      await _pumpSettleSafe(tester);
      expect(find.text('Steps by day'), findsOneWidget);
      expect(controller.offset, closeTo(offsetBeforeDaily, 1));
      expect(tester.takeException(), isNull);

      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expect(
        controller.offset,
        closeTo(controller.position.maxScrollExtent, 1),
      );
      expect(find.text('Weight management'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(controller.hasClients, isFalse);
      repository.dispose();
    },
  );

  testWidgets('refreshing populated Home retains its current scroll offset', (
    tester,
  ) async {
    final firstDaily = Completer<DailyStepsResult<DailyStepRecord?>>();
    final secondDaily = Completer<DailyStepsResult<DailyStepRecord?>>();
    final pullRefreshDaily = Completer<DailyStepsResult<DailyStepRecord?>>();
    final steps = _GatedSteps(firstDaily);
    final repository = HomeDashboardRepository(
      currentUserId: () => _owner,
      steps: steps,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: Scaffold(body: HomePage(dashboardRepository: repository)),
      ),
    );
    firstDaily.complete(const DailyStepsSuccess(null));
    await _pumpSettleSafe(tester);
    steps.pending = secondDaily;

    await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
    await tester.pump();
    expect(steps.dateReads, 2);
    final listFinder = find.byKey(const Key('home_dashboard_scroll_view'));
    final controller = tester
        .widget<SingleChildScrollView>(listFinder)
        .controller!;
    controller.jumpTo(360);
    await tester.pump();
    final offsetBeforeCompletion = controller.offset;

    secondDaily.complete(const DailyStepsSuccess(null));
    await _pumpSettleSafe(tester);
    expect(controller.offset, closeTo(offsetBeforeCompletion, 1));

    steps.pending = pullRefreshDaily;
    controller.jumpTo(0);
    await tester.pump();

    final scrollViewTopLeft = tester.getTopLeft(listFinder);
    final pullGesture = await tester.startGesture(
      scrollViewTopLeft + const Offset(120, 80),
    );
    for (var step = 0; step < 12; step++) {
      await pullGesture.moveBy(const Offset(0, 25));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await pullGesture.up();
    await tester.pump();
    // RefreshIndicator invokes onRefresh after its snap-to-refresh animation.
    await tester.pump(const Duration(milliseconds: 250));
    expect(steps.dateReads, 3);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    pullRefreshDaily.complete(const DailyStepsSuccess(null));
    await _pumpSettleSafe(tester);
    expect(steps.dateReads, 3);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(controller.hasClients, isFalse);
    repository.dispose();
  });

  testWidgets('Home refreshes daily data when injected local date changes', (
    tester,
  ) async {
    final today = DateTime.now();
    var now = DateTime(today.year, today.month, today.day, 23, 59);
    late void Function() fireDateBoundary;
    Duration? scheduledDelay;
    var refreshVersion = 0;
    late StateSetter updateParent;
    final steps = _CountingSteps();
    final repository = HomeDashboardRepository(
      currentUserId: () => _owner,
      steps: steps,
      clock: () => now,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: StatefulBuilder(
          builder: (context, setState) {
            updateParent = setState;
            return Scaffold(
              body: HomePage(
                refreshVersion: refreshVersion,
                dashboardRepository: repository,
                clock: () => now,
                timerFactory: (delay, callback) {
                  scheduledDelay = delay;
                  fireDateBoundary = callback;
                  return Timer(const Duration(days: 1), () {});
                },
              ),
            );
          },
        ),
      ),
    );
    await _pumpSettleSafe(tester);
    final oldDateLabel = tester
        .widget<Text>(find.byKey(const Key('home_dashboard_date')))
        .data;
    expect(steps.dateReads, 1);
    expect(steps.lastDate, DateTime.utc(today.year, today.month, today.day));
    expect(scheduledDelay, const Duration(minutes: 1));

    now = DateTime(today.year, today.month, today.day + 1);
    fireDateBoundary();
    await _pumpSettleSafe(tester);
    expect(steps.dateReads, 2);
    expect(
      steps.lastDate,
      DateTime.utc(today.year, today.month, today.day + 1),
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('home_dashboard_date'))).data,
      isNot(oldDateLabel),
    );
    updateParent(() => refreshVersion++);
    await _pumpSettleSafe(tester);
    expect(steps.dateReads, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets('confirmed zero, no records, and unset goals stay distinct', (
    tester,
  ) async {
    final summary = _populatedSummary(
      strengthCount: 0,
      strengthDuration: 0,
      recentWorkout: null,
      cardioCount: 0,
      mealCount: 0,
      calories: 0,
      protein: 0,
      carbohydrates: 0,
      fat: 0,
      nutritionGoal: null,
      hydrationMl: 0,
      hydrationGoal: null,
      stepRecord: null,
      stepGoal: null,
      latestWeight: null,
      weightGoal: null,
    );
    await _pumpContent(tester, summary);

    expect(find.text('No activity'), findsOneWidget);
    expect(find.text('No meals logged'), findsWidgets);
    expect(find.text('No water logged'), findsWidgets);
    expect(find.text('Not recorded'), findsWidgets);
    expect(find.text('Not set'), findsWidgets);
    expect(find.text('0 steps'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpContent(
      tester,
      _populatedSummary(
        strengthCount: 0,
        strengthDuration: 0,
        recentWorkout: null,
        cardioCount: 0,
        mealCount: 0,
        calories: 0,
        protein: 0,
        carbohydrates: 0,
        fat: 0,
        nutritionGoal: null,
        hydrationMl: 0,
        hydrationGoal: null,
        stepRecord: _stepRecord(0),
        stepGoal: null,
        latestWeight: null,
        weightGoal: null,
      ),
    );
    expect(find.text('0 steps'), findsWidgets);
  });

  testWidgets('one unavailable feature leaves other sections visible', (
    tester,
  ) async {
    await _pumpContent(
      tester,
      _populatedSummary(
        hydrationSection: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
      ),
    );

    expect(
      find.textContaining('Some dashboard information is unavailable'),
      findsOneWidget,
    );
    expect(find.text('620.5 kcal'), findsWidgets);
    expect(find.text('6,000 steps'), findsWidgets);
    expect(find.text('Water'), findsWidgets);
    expect(find.text('Temporarily unavailable'), findsWidgets);
  });

  testWidgets('summary actions preserve routes and expose accessible labels', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final opened = <String>[];
      await _pumpContent(
        tester,
        _populatedSummary(),
        onOpen: (section) => opened.add(section),
      );

      for (final entry in [
        ('Open Workouts', 'workouts'),
        ('Open Nutrition', 'nutrition'),
        ('Open Hydration', 'hydration'),
        ('Open Daily Steps', 'steps'),
        ('Open Weight Management', 'weight'),
      ]) {
        final button = find.widgetWithText(OutlinedButton, entry.$1);
        await tester.ensureVisible(button);
        await _pumpSettleSafe(tester);
        await tester.tap(button);
        await tester.pump();
      }

      expect(opened, ['workouts', 'nutrition', 'hydration', 'steps', 'weight']);
      for (final key in [
        'home_open_workouts',
        'home_open_nutrition',
        'home_open_hydration',
        'home_open_daily_steps',
        'home_open_weight_management',
      ]) {
        expect(find.byKey(Key(key)), findsOneWidget);
      }
      expect(
        find.bySemanticsLabel(RegExp(r'Steps: 6,000\s*steps')),
        findsWidgets,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(r'Calories: 620\.5 kcal of 2,000 kcal, 31\.0 percent'),
        ),
        findsOneWidget,
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Home greeting fallback and localized date remain available', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 16, 9);
    final repository = HomeDashboardRepository(currentUserId: () => _owner);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: HomePage(dashboardRepository: repository, clock: () => now),
        ),
      ),
    );
    await _pumpSettleSafe(tester);

    expect(find.text('Welcome back'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('home_dashboard_date'))).data,
      MaterialLocalizations.of(
        tester.element(find.byKey(const Key('home_dashboard_date'))),
      ).formatFullDate(now),
    );
    expect(find.byKey(const Key('home_dashboard_refresh')), findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(tester.takeException(), isNull);

    for (final size in [const Size(768, 900), const Size(1280, 900)]) {
      tester.view.physicalSize = size;
      await _pumpSettleSafe(tester);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.byKey(const Key('home_dashboard_date')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets(
    'Home Daily overview renders without outer FeatureSurface in both themes',
    (tester) async {
      final repository = HomeDashboardRepository(currentUserId: () => _owner);
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            darkTheme: theme,
            home: Scaffold(body: HomePage(dashboardRepository: repository)),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byType(FeatureSurface), findsNothing);
        final context = tester.element(find.text('Daily overview'));
        expect(Theme.of(context).extension<AppSurfaceColors>(), isNotNull);
        expect(find.text('Daily overview'), findsOneWidget);
        for (final label in const [
          'Workouts',
          'Calories',
          'Water',
          'Steps',
          'Latest weight',
        ]) {
          expect(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  widget.properties.label?.startsWith('$label: ') == true,
            ),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      repository.dispose();
    },
  );

  testWidgets('Home sections follow the editorial hierarchy', (tester) async {
    await _pumpContent(tester, _populatedSummary());
    final orderedHeadings = [
      'Daily overview',
      'Daily goals',
      'Quick actions',
      'Today’s activity',
      'Workout activity',
      'Weekly activity',
    ];
    final offsets = orderedHeadings
        .map((heading) => tester.getTopLeft(find.text(heading).first).dy)
        .toList();
    for (var index = 1; index < offsets.length; index++) {
      expect(offsets[index], greaterThan(offsets[index - 1]));
    }
    expect(find.text('Nutrition'), findsWidgets);
    expect(find.text('Hydration'), findsWidgets);
    expect(find.text('Daily steps'), findsOneWidget);
    expect(find.text('Weight management'), findsOneWidget);
  });

  testWidgets('Home supporting sections adapt to mobile tablet and desktop', (
    tester,
  ) async {
    const sizes = [Size(320, 760), Size(768, 900), Size(1280, 900)];
    tester.view.physicalSize = sizes.first;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpContent(tester, _populatedSummary());

    for (final size in sizes) {
      tester.view.physicalSize = size;
      await _pumpSettleSafe(tester);
      expect(
        find.byKey(
          Key(
            size.width >= 720
                ? 'home_activity_sections_wide'
                : 'home_activity_sections_compact',
          ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('dashboard sections fit a narrow dark theme without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomeDashboardContent(
              summary: _populatedSummary(),
              onOpenWorkouts: () {},
              onOpenNutrition: () {},
              onOpenHydration: () {},
              onOpenSteps: () {},
              onOpenWeight: () {},
              onLogWeight: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('Daily overview'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.text('Daily overview'))).brightness,
      Brightness.dark,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home content supports narrow widths at 200 percent text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final theme in [AppTheme.light, AppTheme.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeDashboardContent(
                summary: _populatedSummary(),
                weeklySummary: _populatedWeeklySummary(),
                onOpenWorkouts: () {},
                onOpenNutrition: () {},
                onOpenHydration: () {},
                onOpenSteps: () {},
                onOpenWeight: () {},
                onLogWeight: () {},
              ),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.text('Daily overview'), findsOneWidget);
      expect(find.text('Weekly activity'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Daily goals keep outer AppCard, wrap unavailable pills at 320 px / 200%, and use onSurface foreground',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: HomeDashboardContent(
                  summary: _populatedSummary(
                    partialNutrition: true,
                    hydrationMl: 0,
                    hydrationGoal: _hydrationGoal(2000),
                  ),
                  onOpenWorkouts: () {},
                  onOpenNutrition: () {},
                  onOpenHydration: () {},
                  onOpenSteps: () {},
                  onOpenWeight: () {},
                  onLogWeight: () {},
                ),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(
          find.ancestor(
            of: find.text('Daily goals'),
            matching: find.byType(AppCard),
          ),
          findsOneWidget,
        );
        expect(find.text('Calories and macronutrients'), findsOneWidget);
        expect(find.text('Hydration'), findsWidgets);
        expect(find.text('Steps'), findsWidgets);
        expect(
          find.byKey(const Key('home_manage_nutrition_goals')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('home_manage_hydration_goal')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('home_manage_steps_goal')), findsOneWidget);
        expect(find.text('Carbs'), findsOneWidget);
        expect(find.text('No water logged today'), findsOneWidget);
        expect(find.text('Not available'), findsWidgets);

        final unavailablePill = tester.widget<Text>(
          find.text('Not available').first,
        );
        expect(unavailablePill.style?.color, theme.colorScheme.onSurface);
        expect(tester.takeException(), isNull);
      }

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('available profile name refreshes when account changes', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final controller = AuthSessionController(auth);
    await controller.start();
    var owner = _owner;
    final ownerChanges = StreamController<String?>.broadcast();
    final repository = HomeDashboardRepository(
      currentUserId: () => owner,
      authenticatedUserChanges: ownerChanges.stream,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: AuthRepositoryScope(
          repository: auth,
          sessionController: controller,
          child: HomePage(dashboardRepository: repository),
        ),
      ),
    );
    await _pumpSettleSafe(tester);
    expect(find.text('Welcome, Alex Morgan'), findsOneWidget);

    auth.accountProfile = const AuthAccountProfile(
      email: 'new@example.com',
      fullName: 'Jamie Lee',
    );
    owner = '123e4567-e89b-42d3-a456-426614174200';
    ownerChanges.add(owner);
    await _pumpSettleSafe(tester);
    expect(find.text('Welcome, Jamie Lee'), findsOneWidget);
    expect(find.text('Welcome, Alex Morgan'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
    controller.dispose();
    await ownerChanges.close();
    await auth.changes.close();
  });

  testWidgets('account switch discards an old steps result from Home', (
    tester,
  ) async {
    var owner = _owner;
    final ownerChanges = StreamController<String?>.broadcast();
    final pending = Completer<DailyStepsResult<DailyStepRecord?>>();
    final repository = HomeDashboardRepository(
      currentUserId: () => owner,
      authenticatedUserChanges: ownerChanges.stream,
      steps: _GatedSteps(pending),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: HomePage(dashboardRepository: repository),
      ),
    );
    await tester.pump();

    owner = '123e4567-e89b-42d3-a456-426614174200';
    ownerChanges.add(owner);
    pending.complete(DailyStepsSuccess(_stepRecord(11111)));
    await _pumpSettleSafe(tester);

    expect(find.text('11,111 steps'), findsNothing);
    expect(find.text('11111 steps'), findsNothing);
    expect(find.text('Data unavailable'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
    await ownerChanges.close();
  });

  testWidgets(
    'Daily Goals Nutrition supports calories-only, macro-only, and partial targets',
    (tester) async {
      await _pumpContent(
        tester,
        _populatedSummary(nutritionGoal: _nutritionGoal(calories: 1800)),
      );
      expect(find.byKey(const Key('home_daily_goal_calories')), findsOneWidget);
      expect(find.byKey(const Key('home_daily_goal_protein')), findsNothing);
      expect(
        find.byKey(const Key('home_daily_goal_carbohydrates')),
        findsNothing,
      );
      expect(find.byKey(const Key('home_daily_goal_fat')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(nutritionGoal: _nutritionGoal(protein: 100, fat: 60)),
      );
      expect(find.byKey(const Key('home_daily_goal_calories')), findsNothing);
      expect(find.byKey(const Key('home_daily_goal_protein')), findsOneWidget);
      expect(
        find.byKey(const Key('home_daily_goal_carbohydrates')),
        findsNothing,
      );
      expect(find.byKey(const Key('home_daily_goal_fat')), findsOneWidget);
      expect(
        find.byKey(const Key('home_daily_goal_progress_protein')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('home_daily_goal_progress_fat')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(tester, _populatedSummary(noNutritionGoal: true));
      expect(find.text('No nutrition targets set.'), findsOneWidget);
      expect(find.byKey(const Key('home_daily_goal_calories')), findsNothing);
      expect(find.byKey(const Key('home_daily_goal_protein')), findsNothing);
    },
  );

  testWidgets(
    'Daily Goals Nutrition deduplicates empty notice across configured macros',
    (tester) async {
      await _pumpContent(
        tester,
        _populatedSummary(
          mealCount: 0,
          nutritionGoal: _nutritionGoal(
            calories: 2000,
            protein: 120,
            carbohydrates: 250,
            fat: 70,
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Daily goals'),
            matching: find.byType(AppCard),
          ),
          matching: find.text('No meals logged today.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_nutrition_empty_state')),
          matching: find.text('No meals logged today.'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('home_daily_goal_progress_calories')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('home_daily_goal_progress_protein')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('home_daily_goal_progress_carbohydrates')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('home_daily_goal_progress_fat')),
        findsNothing,
      );
      for (final keyName in const [
        'calories',
        'protein',
        'carbohydrates',
        'fat',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(Key('home_daily_goal_$keyName')),
            matching: find.text('Not recorded'),
          ),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(
          of: find.byKey(const Key('home_daily_goal_calories')),
          matching: find.text('Not available'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Daily Goals Nutrition adapts macro columns cleanly across widths, text scales, and themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const cases = <(double width, double scale, int expectedColumns)>[
        (320, 1.0, 2),
        (320, 1.5, 1),
        (320, 2.0, 1),
        (360, 1.0, 2),
        (360, 1.5, 1),
        (360, 2.0, 1),
        (375, 1.0, 2),
        (375, 1.5, 1),
        (375, 2.0, 1),
        (430, 1.0, 3),
        (430, 1.5, 1),
        (430, 2.0, 1),
        (480, 1.0, 3),
        (480, 1.5, 2),
        (480, 2.0, 1),
        (768, 1.0, 3),
        (768, 1.5, 3),
        (768, 2.0, 2),
        (840, 1.0, 3),
        (840, 1.5, 3),
        (840, 2.0, 2),
        (1280, 1.0, 3),
        (1280, 1.5, 3),
        (1280, 2.0, 3),
      ];

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final expectedRaised = theme.extension<AppSurfaceColors>()!.raised;
        for (final (width, scale, expectedColumns) in cases) {
          final size = Size(width, 900);
          tester.view.physicalSize = size;
          final page = SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentWide,
                ),
                child: HomeDashboardContent(
                  summary: _populatedSummary(),
                  onOpenWorkouts: () {},
                  onOpenNutrition: () {},
                  onOpenHydration: () {},
                  onOpenSteps: () {},
                  onOpenWeight: () {},
                  onLogWeight: () {},
                ),
              ),
            ),
          );
          final body = width >= AppBreakpoints.desktopNavigation
              ? Row(
                  children: [
                    // Mirrors AppShell NavigationRail (80 px) + VerticalDivider (1 px).
                    const SizedBox(width: 81),
                    Expanded(child: page),
                  ],
                )
              : page;

          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(body: body),
            ),
          );
          await _pumpSettleSafe(tester);

          final caloriesDecorated = tester.widget<DecoratedBox>(
            find
                .descendant(
                  of: find.byKey(const Key('home_daily_goal_calories')),
                  matching: find.byType(DecoratedBox),
                )
                .first,
          );
          expect(
            (caloriesDecorated.decoration as BoxDecoration).color,
            expectedRaised,
          );

          final proteinBar = tester.widget<LinearProgressIndicator>(
            find.byKey(const Key('home_daily_goal_progress_protein')),
          );
          final carbsBar = tester.widget<LinearProgressIndicator>(
            find.byKey(const Key('home_daily_goal_progress_carbohydrates')),
          );
          final fatBar = tester.widget<LinearProgressIndicator>(
            find.byKey(const Key('home_daily_goal_progress_fat')),
          );
          expect({proteinBar.color, carbsBar.color, fatBar.color}.length, 3);

          final proteinRect = tester.getRect(
            find.byKey(const Key('home_daily_goal_protein')),
          );
          final carbsRect = tester.getRect(
            find.byKey(const Key('home_daily_goal_carbohydrates')),
          );
          final fatRect = tester.getRect(
            find.byKey(const Key('home_daily_goal_fat')),
          );
          final label =
              '${theme.brightness.name} @ ${width.toInt()}px / ${(scale * 100).toInt()}%';
          if (expectedColumns == 3) {
            expect(carbsRect.top, closeTo(proteinRect.top, 1), reason: label);
            expect(fatRect.top, closeTo(proteinRect.top, 1), reason: label);
          } else if (expectedColumns == 2) {
            expect(carbsRect.top, closeTo(proteinRect.top, 1), reason: label);
            expect(fatRect.top, greaterThan(proteinRect.bottom), reason: label);
          } else {
            expect(
              carbsRect.top,
              greaterThan(proteinRect.bottom),
              reason: label,
            );
            expect(fatRect.top, greaterThan(carbsRect.bottom), reason: label);
          }
          expect(tester.takeException(), isNull, reason: label);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Daily Goals Nutrition handles partial intake with zero, populated, and macro-only targets',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final fullGoal = _nutritionGoal(
          calories: 2000,
          protein: 120,
          carbohydrates: 250,
          fat: 70,
        );
        await _pumpContent(
          tester,
          _populatedSummary(
            mealCount: 0,
            partialNutrition: true,
            nutritionGoal: fullGoal,
          ),
        );
        final dailyGoalsNutrition = find
            .ancestor(
              of: find.byKey(const Key('home_daily_goal_calories')),
              matching: find.byType(Column),
            )
            .first;
        expect(
          find.descendant(
            of: dailyGoalsNutrition,
            matching: find.text('Partial intake · progress unavailable.'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dailyGoalsNutrition,
            matching: find.text('No meals logged today.'),
          ),
          findsNothing,
        );
        for (final keyName in const [
          'calories',
          'protein',
          'carbohydrates',
          'fat',
        ]) {
          expect(
            find.descendant(
              of: find.byKey(Key('home_daily_goal_$keyName')),
              matching: find.text('Not recorded'),
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(Key('home_daily_goal_progress_$keyName')),
            findsNothing,
          );
        }
        expect(
          find.bySemanticsLabel(
            RegExp(
              r'Calories: Not recorded of 2,000 kcal; progress unavailable',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp(
              r'Carbohydrates: Not recorded of 250 g; progress unavailable',
            ),
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpContent(
          tester,
          _populatedSummary(
            mealCount: 2,
            calories: 620.5,
            protein: 40.5,
            carbohydrates: 72,
            fat: 18,
            partialNutrition: true,
            nutritionGoal: fullGoal,
          ),
        );
        expect(
          find.text('Partial intake · progress unavailable.'),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_daily_goal_calories')),
            matching: find.text('620.5'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_daily_goal_protein')),
            matching: find.text('40.5 g'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_daily_goal_carbohydrates')),
            matching: find.text('72 g'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_daily_goal_fat')),
            matching: find.text('18 g'),
          ),
          findsOneWidget,
        );
        for (final keyName in const [
          'calories',
          'protein',
          'carbohydrates',
          'fat',
        ]) {
          expect(
            find.byKey(Key('home_daily_goal_progress_$keyName')),
            findsNothing,
          );
        }
        expect(
          find.bySemanticsLabel(
            RegExp(r'Protein: 40\.5 g of 120 g; progress unavailable'),
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpContent(
          tester,
          _populatedSummary(
            mealCount: 0,
            partialNutrition: true,
            nutritionGoal: _nutritionGoal(protein: 100, fat: 60),
          ),
        );
        expect(find.byKey(const Key('home_daily_goal_calories')), findsNothing);
        expect(
          find.text('Partial intake · progress unavailable.'),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Daily Goals Nutrition preserves genuine zero macros and unavailable goals',
    (tester) async {
      await _pumpContent(
        tester,
        _populatedSummary(
          mealCount: 1,
          calories: 0,
          protein: 0,
          carbohydrates: 0,
          fat: 0,
          nutritionGoal: _nutritionGoal(
            calories: 2000,
            protein: 120,
            carbohydrates: 250,
            fat: 70,
          ),
        ),
      );
      expect(find.text('No meals logged today.'), findsNothing);
      for (final (keyName, targetLabel, leftLabel) in const [
        ('protein', 'of 120 g', '120 g left'),
        ('carbohydrates', 'of 250 g', '250 g left'),
        ('fat', 'of 70 g', '70 g left'),
      ]) {
        final container = find.byKey(Key('home_daily_goal_$keyName'));
        expect(
          find.descendant(of: container, matching: find.text('0 g')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: container, matching: find.text(targetLabel)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: container, matching: find.text(leftLabel)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: container, matching: find.text('Not recorded')),
          findsNothing,
        );
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(Key('home_daily_goal_progress_$keyName')),
              )
              .value,
          0,
        );
      }

      await tester.pumpWidget(const SizedBox.shrink());
      final date = DateTime.utc(_today.year, _today.month, _today.day);
      await _pumpContent(
        tester,
        _populatedSummary(
          nutritionSection: HomeDashboardAvailable(
            HomeDashboardNutritionSummary(
              intake: DailyNutritionSummary(
                date: date,
                caloriesKcal: 620.5,
                proteinG: 40.5,
                carbohydratesG: 72,
                fatG: 18,
                entryCount: 2,
                mealCounts: const {},
                mealCalories: const {},
              ),
              goals: const HomeDashboardUnavailable(
                HomeDashboardUnavailableReason.unavailable,
              ),
            ),
            partial: true,
          ),
        ),
      );
      expect(
        find.text('Nutrition goals: Temporarily unavailable'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('home_daily_goal_calories')), findsNothing);
      expect(find.byKey(const Key('home_daily_goal_protein')), findsNothing);
    },
  );

  testWidgets(
    'Daily Goals Nutrition styles over-target bars and status text in light and dark themes',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final expectedOverColor = theme.brightness == Brightness.dark
              ? theme.colorScheme.tertiary
              : AppColors.deepCoral;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: HomeDashboardContent(
                    summary: _populatedSummary(
                      mealCount: 3,
                      calories: 2400,
                      protein: 140,
                      carbohydrates: 300,
                      fat: 85,
                      nutritionGoal: _nutritionGoal(
                        calories: 2000,
                        protein: 120,
                        carbohydrates: 250,
                        fat: 70,
                      ),
                    ),
                    onOpenWorkouts: () {},
                    onOpenNutrition: () {},
                    onOpenHydration: () {},
                    onOpenSteps: () {},
                    onOpenWeight: () {},
                    onLogWeight: () {},
                  ),
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);

          for (final (keyName, statusText) in const [
            ('calories', '120% · 400 kcal over goal'),
            ('protein', '20 g over goal'),
            ('carbohydrates', '50 g over goal'),
            ('fat', '15 g over goal'),
          ]) {
            final bar = tester.widget<LinearProgressIndicator>(
              find.byKey(Key('home_daily_goal_progress_$keyName')),
            );
            expect(bar.value, 1, reason: '${theme.brightness.name} $keyName');
            expect(
              bar.color,
              expectedOverColor,
              reason: '${theme.brightness.name} $keyName',
            );
            final status = tester.widget<Text>(
              find.descendant(
                of: find.byKey(Key('home_daily_goal_$keyName')),
                matching: find.text(statusText),
              ),
            );
            expect(status.style?.color, expectedOverColor);
            expect(status.style?.fontWeight, FontWeight.w600);
          }

          expect(
            find.bySemanticsLabel(
              RegExp(r'Calories: 2,400 kcal of 2,000 kcal, 120 percent'),
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(
              RegExp(r'Protein: 140 g of 120 g, 116\.7 percent'),
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(
              RegExp(r'Carbohydrates: 300 g of 250 g, 120 percent'),
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(RegExp(r'Fat: 85 g of 70 g, 121\.4 percent')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('Daily Goals Nutrition preserves unavailable data message', (
    tester,
  ) async {
    await _pumpContent(
      tester,
      _populatedSummary(
        nutritionSection: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
      ),
    );
    expect(
      find.text('Nutrition data: Temporarily unavailable'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('home_daily_goal_calories')), findsNothing);
    expect(find.byKey(const Key('home_daily_goal_protein')), findsNothing);
  });

  testWidgets(
    'Workout Activity renders Strength sessions, recent workout, and cardio byType breakdown with optional metrics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final summary = _populatedSummary(
          strengthCount: 2,
          strengthDuration: 5400,
          recentWorkout: 'Push Day Hypertrophy',
          cardioAnalytics: const CardioAnalytics(
            activityCount: 3,
            durationSeconds: 3600,
            distance: CardioMetricTotal(value: 8.25, recordedCount: 2),
            calories: CardioMetricTotal(value: 450, recordedCount: 2),
            byType: [
              CardioActivityTypeAnalytics(
                activityType: CardioActivityType.running,
                activityCount: 2,
                durationSeconds: 2400,
                distance: CardioMetricTotal(value: 8.25, recordedCount: 1),
                calories: CardioMetricTotal(value: 320, recordedCount: 2),
              ),
              CardioActivityTypeAnalytics(
                activityType: CardioActivityType.outdoorCycling,
                activityCount: 1,
                durationSeconds: 1200,
                distance: CardioMetricTotal(value: 0, recordedCount: 0),
                calories: CardioMetricTotal(value: 0, recordedCount: 0),
              ),
            ],
          ),
        );
        await _pumpContent(tester, summary);

        expect(
          find.text('Your strength and cardio sessions today.'),
          findsOneWidget,
        );
        expect(find.text('Completed workouts'), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('home_strength_sessions_metric')),
            matching: find.text('Strength sessions'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_strength_sessions_metric')),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_strength_sessions_metric')),
            matching: find.text('90 min'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_cardio_activities_metric')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_cardio_activities_metric')),
            matching: find.text('60 min'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_recent_workout_row')),
            matching: find.text('Push Day Hypertrophy'),
          ),
          findsOneWidget,
        );
        expect(find.text('Cardio breakdown'), findsOneWidget);
        final runningRow = find.byKey(const Key('home_cardio_type_running'));
        expect(runningRow, findsOneWidget);
        expect(
          find.descendant(of: runningRow, matching: find.text('Running')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: runningRow,
            matching: find.text(
              '2 sessions · 40 min · 8.25 km (1 of 2) · 320 kcal burned',
            ),
          ),
          findsOneWidget,
        );
        final cyclingRow = find.byKey(
          const Key('home_cardio_type_outdoor_cycling'),
        );
        expect(cyclingRow, findsOneWidget);
        expect(
          find.descendant(
            of: cyclingRow,
            matching: find.text('Outdoor cycling'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: cyclingRow,
            matching: find.text('1 session · 20 min'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('home_cardio_aggregate_metrics')),
          findsNothing,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'Strength sessions: 2, 90 min')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'Cardio activities: 3, 60 min')),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Workout Activity falls back to aggregate cardio totals when byType is empty',
    (tester) async {
      final summaryWithTotals = _populatedSummary(
        strengthCount: 0,
        strengthDuration: 0,
        recentWorkout: null,
        cardioAnalytics: const CardioAnalytics(
          activityCount: 1,
          durationSeconds: 1800,
          distance: CardioMetricTotal(value: 5.5, recordedCount: 1),
          calories: CardioMetricTotal(value: 280, recordedCount: 1),
          byType: [],
        ),
      );
      await _pumpContent(tester, summaryWithTotals);

      expect(find.text('Cardio breakdown'), findsNothing);
      final totalsRow = find.byKey(const Key('home_cardio_aggregate_metrics'));
      expect(totalsRow, findsOneWidget);
      expect(
        find.descendant(
          of: totalsRow,
          matching: find.text('5.5 km · 280 kcal burned'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_recent_workout_row')),
          matching: find.text('No strength workout today'),
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          cardioAnalytics: const CardioAnalytics(
            activityCount: 1,
            durationSeconds: 1500,
            distance: CardioMetricTotal(value: 0, recordedCount: 0),
            calories: CardioMetricTotal(value: 0, recordedCount: 0),
            byType: [],
          ),
        ),
      );
      expect(
        find.byKey(const Key('home_cardio_aggregate_metrics')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_cardio_activities_metric')),
          matching: find.text('25 min'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Workout Activity groups empty state and keeps strength and cardio failures independent',
    (tester) async {
      await _pumpContent(
        tester,
        _populatedSummary(
          strengthCount: 0,
          strengthDuration: 0,
          recentWorkout: null,
          cardioCount: 0,
        ),
      );
      expect(find.byKey(const Key('home_workout_empty_state')), findsOneWidget);
      expect(
        find.text('No strength or cardio sessions recorded today.'),
        findsOneWidget,
      );
      expect(find.text('None today'), findsNothing);
      expect(find.byKey(const Key('home_recent_workout_row')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          workoutsSection: HomeDashboardAvailable(
            HomeDashboardWorkoutSummary(
              completedStrengthSessions: const HomeDashboardUnavailable(
                HomeDashboardUnavailableReason.unavailable,
              ),
              completedStrengthDurationSeconds: const HomeDashboardUnavailable(
                HomeDashboardUnavailableReason.unavailable,
              ),
              recentStrengthWorkoutName: const HomeDashboardUnavailable(
                HomeDashboardUnavailableReason.unavailable,
              ),
              cardio: HomeDashboardAvailable(
                const CardioAnalytics(
                  activityCount: 1,
                  durationSeconds: 1200,
                  distance: CardioMetricTotal(value: 3, recordedCount: 1),
                  calories: CardioMetricTotal(value: 190, recordedCount: 1),
                  byType: [
                    CardioActivityTypeAnalytics(
                      activityType: CardioActivityType.walking,
                      activityCount: 1,
                      durationSeconds: 1200,
                      distance: CardioMetricTotal(value: 3, recordedCount: 1),
                      calories: CardioMetricTotal(value: 190, recordedCount: 1),
                    ),
                  ],
                ),
              ),
            ),
            partial: true,
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_strength_sessions_metric')),
          matching: find.text('Temporarily unavailable'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('home_cardio_type_walking')), findsOneWidget);
      expect(find.byKey(const Key('home_workout_empty_state')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          workoutsSection: HomeDashboardAvailable(
            HomeDashboardWorkoutSummary(
              completedStrengthSessions: const HomeDashboardAvailable(1),
              completedStrengthDurationSeconds: const HomeDashboardAvailable(
                null,
              ),
              recentStrengthWorkoutName: const HomeDashboardAvailable(
                'Lower Body',
              ),
              cardio: const HomeDashboardUnavailable(
                HomeDashboardUnavailableReason.permissionDenied,
              ),
            ),
            partial: true,
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_strength_sessions_metric')),
          matching: find.text('Duration not recorded'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_recent_workout_row')),
          matching: find.text('Lower Body'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_cardio_activities_metric')),
          matching: find.text('Access unavailable'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('home_workout_partial_notice')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Workout Activity adapts summary tiles across widths, text scales, and themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const cases = <(double width, double scale, int expectedColumns)>[
        (320, 1.0, 1),
        (320, 1.5, 1),
        (320, 2.0, 1),
        (360, 1.0, 2),
        (360, 1.5, 1),
        (360, 2.0, 1),
        (375, 1.0, 2),
        (375, 1.5, 1),
        (375, 2.0, 1),
        (430, 1.0, 2),
        (430, 1.5, 1),
        (430, 2.0, 1),
        (768, 1.0, 2),
        (768, 1.5, 1),
        (768, 2.0, 1),
        (840, 1.0, 2),
        (840, 1.5, 1),
        (840, 2.0, 1),
        (1280, 1.0, 2),
        (1280, 1.5, 1),
        (1280, 2.0, 1),
      ];

      final summary = _populatedSummary(
        cardioAnalytics: const CardioAnalytics(
          activityCount: 1,
          durationSeconds: 1800,
          distance: CardioMetricTotal(value: 5, recordedCount: 1),
          calories: CardioMetricTotal(value: 300, recordedCount: 1),
          byType: [
            CardioActivityTypeAnalytics(
              activityType: CardioActivityType.running,
              activityCount: 1,
              durationSeconds: 1800,
              distance: CardioMetricTotal(value: 5, recordedCount: 1),
              calories: CardioMetricTotal(value: 300, recordedCount: 1),
            ),
          ],
        ),
      );

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final (width, scale, expectedColumns) in cases) {
          tester.view.physicalSize = Size(width, 900);
          final page = SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentWide,
                ),
                child: HomeDashboardContent(
                  summary: summary,
                  onOpenWorkouts: () {},
                  onOpenNutrition: () {},
                  onOpenHydration: () {},
                  onOpenSteps: () {},
                  onOpenWeight: () {},
                  onLogWeight: () {},
                ),
              ),
            ),
          );
          final body = width >= AppBreakpoints.desktopNavigation
              ? Row(
                  children: [
                    const SizedBox(width: 81),
                    Expanded(child: page),
                  ],
                )
              : page;

          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(body: body),
            ),
          );
          await _pumpSettleSafe(tester);

          final strengthRect = tester.getRect(
            find.byKey(const Key('home_strength_sessions_metric')),
          );
          final cardioRect = tester.getRect(
            find.byKey(const Key('home_cardio_activities_metric')),
          );
          final reason =
              '${theme.brightness.name} @ ${width.toInt()}px / ${(scale * 100).toInt()}%';
          if (expectedColumns == 2) {
            expect(
              cardioRect.top,
              closeTo(strengthRect.top, 1),
              reason: reason,
            );
          } else {
            expect(
              cardioRect.top,
              greaterThan(strengthRect.bottom),
              reason: reason,
            );
          }
          expect(tester.takeException(), isNull, reason: reason);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Nutrition card shows chronological meal breakdown without duplicating Daily Goals',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _pumpContent(
          tester,
          _populatedSummary(
            mealCount: 5,
            calories: 1650.5,
            mealCounts: const {
              MealType.snacks: 2,
              MealType.dinner: 1,
              MealType.lunch: 0,
              MealType.breakfast: 2,
            },
            mealCalories: const {
              MealType.snacks: 250.5,
              MealType.dinner: 680,
              MealType.breakfast: 720,
            },
          ),
        );

        expect(find.text('Meals recorded today.'), findsOneWidget);
        expect(find.text('Daily calorie target'), findsNothing);
        expect(find.text('Calories consumed'), findsNothing);
        expect(
          find.byKey(const Key('home_calories_consumed_metric')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('home_nutrition_macro_summary')),
          findsNothing,
        );
        // Daily Goals and Daily Overview stay intact.
        expect(
          find.byKey(const Key('home_daily_goal_calories')),
          findsOneWidget,
        );
        expect(find.text('1,650.5 kcal'), findsWidgets);

        final breakfast = find.byKey(
          const Key('home_nutrition_meal_breakfast'),
        );
        final lunch = find.byKey(const Key('home_nutrition_meal_lunch'));
        final dinner = find.byKey(const Key('home_nutrition_meal_dinner'));
        final snacks = find.byKey(const Key('home_nutrition_meal_snacks'));
        expect(breakfast, findsOneWidget);
        expect(lunch, findsNothing);
        expect(dinner, findsOneWidget);
        expect(snacks, findsOneWidget);

        expect(
          tester.getTopLeft(breakfast).dy,
          lessThan(tester.getTopLeft(dinner).dy),
        );
        expect(
          tester.getTopLeft(dinner).dy,
          lessThan(tester.getTopLeft(snacks).dy),
        );

        expect(
          find.descendant(of: breakfast, matching: find.text('Breakfast')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: breakfast, matching: find.text('2 entries')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: breakfast, matching: find.text('720 kcal')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: breakfast,
            matching: find.byIcon(Icons.wb_sunny_outlined),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: dinner, matching: find.text('1 entry')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: dinner, matching: find.text('680 kcal')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dinner,
            matching: find.byIcon(Icons.dinner_dining_outlined),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: snacks, matching: find.text('250.5 kcal')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: snacks,
            matching: find.byIcon(Icons.cookie_outlined),
          ),
          findsOneWidget,
        );

        expect(
          find.bySemanticsLabel(RegExp(r'Breakfast: 2 entries, 720 kcal')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'Dinner: 1 entry, 680 kcal')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'Snacks: 2 entries, 250\.5 kcal')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('home_nutrition_partial_notice')),
          findsNothing,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Nutrition card handles single category, missing mealCalories, and genuine zero calories',
    (tester) async {
      await _pumpContent(
        tester,
        _populatedSummary(
          mealCount: 1,
          calories: 420,
          mealCounts: const {MealType.lunch: 1},
          mealCalories: const {MealType.lunch: 420},
        ),
      );
      expect(
        find.byKey(const Key('home_nutrition_meal_lunch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('home_nutrition_meal_breakfast')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_nutrition_meal_lunch')),
          matching: find.byIcon(Icons.lunch_dining_outlined),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_nutrition_meal_lunch')),
          matching: find.text('1 entry'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_nutrition_meal_lunch')),
          matching: find.text('420 kcal'),
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          mealCount: 2,
          calories: 0,
          mealCounts: const {MealType.breakfast: 1, MealType.dinner: 1},
          mealCalories: const {MealType.breakfast: 0},
        ),
      );
      final breakfast = find.byKey(const Key('home_nutrition_meal_breakfast'));
      final dinner = find.byKey(const Key('home_nutrition_meal_dinner'));
      expect(
        find.descendant(of: breakfast, matching: find.text('0 kcal')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dinner, matching: find.textContaining('kcal')),
        findsNothing,
      );
      expect(
        find.descendant(of: dinner, matching: find.text('1 entry')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Nutrition card falls back gracefully when entryCount is positive and meal maps are empty',
    (tester) async {
      await _pumpContent(
        tester,
        _populatedSummary(
          mealCount: 3,
          calories: 900,
          mealCounts: const {},
          mealCalories: const {},
        ),
      );
      expect(find.byKey(const Key('home_nutrition_meal_list')), findsNothing);
      final fallback = find.byKey(const Key('home_nutrition_meal_fallback'));
      expect(fallback, findsOneWidget);
      expect(
        find.descendant(of: fallback, matching: find.text('Recorded meals')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: fallback,
          matching: find.text('3 entries · Meal breakdown unavailable.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: fallback, matching: find.textContaining('kcal')),
        findsNothing,
      );
      expect(find.text('Breakfast'), findsNothing);
      expect(find.text('Lunch'), findsNothing);
      expect(find.text('Dinner'), findsNothing);
      expect(find.text('Snacks'), findsNothing);
    },
  );

  testWidgets(
    'Nutrition card shows single empty notice and surfaces partial data notice',
    (tester) async {
      await _pumpContent(
        tester,
        _populatedSummary(mealCount: 0, noNutritionGoal: true),
      );
      expect(
        find.byKey(const Key('home_nutrition_empty_state')),
        findsOneWidget,
      );
      expect(find.text('No meals logged today.'), findsOneWidget);
      expect(
        find.byKey(const Key('home_nutrition_partial_notice')),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          mealCount: 1,
          partialNutrition: true,
          mealCounts: const {MealType.breakfast: 1},
          mealCalories: const {MealType.breakfast: 310},
        ),
      );
      expect(
        find.byKey(const Key('home_nutrition_meal_breakfast')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('home_nutrition_partial_notice')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Partial meal records loaded. Displayed meal details may be incomplete.',
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          mealCount: 0,
          partialNutrition: true,
          noNutritionGoal: true,
        ),
      );
      expect(
        find.byKey(const Key('home_nutrition_empty_state')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('home_nutrition_partial_notice')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Nutrition card adapts cleanly across widths, text scales, and themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const widths = <double>[320, 360, 375, 430, 768, 840, 1280];
      const scales = <double>[1.0, 1.5, 2.0];
      final summary = _populatedSummary(
        mealCount: 4,
        calories: 1580.5,
        mealCounts: const {
          MealType.breakfast: 1,
          MealType.lunch: 1,
          MealType.dinner: 1,
          MealType.snacks: 1,
        },
        mealCalories: const {
          MealType.breakfast: 380,
          MealType.lunch: 540.5,
          MealType.dinner: 510,
          MealType.snacks: 150,
        },
      );

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final expectedIconColor = theme.brightness == Brightness.dark
            ? theme.colorScheme.tertiary
            : AppColors.deepCoral;
        for (final width in widths) {
          for (final scale in scales) {
            tester.view.physicalSize = Size(width, 900);
            final page = SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.pageContentWide,
                  ),
                  child: HomeDashboardContent(
                    summary: summary,
                    onOpenWorkouts: () {},
                    onOpenNutrition: () {},
                    onOpenHydration: () {},
                    onOpenSteps: () {},
                    onOpenWeight: () {},
                    onLogWeight: () {},
                  ),
                ),
              ),
            );
            final body = width >= AppBreakpoints.desktopNavigation
                ? Row(
                    children: [
                      const SizedBox(width: 81),
                      Expanded(child: page),
                    ],
                  )
                : page;

            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: Scaffold(body: body),
              ),
            );
            await _pumpSettleSafe(tester);

            final icon = tester.widget<Icon>(
              find.descendant(
                of: find.byKey(const Key('home_nutrition_meal_breakfast')),
                matching: find.byIcon(Icons.wb_sunny_outlined),
              ),
            );
            final reason =
                '${theme.brightness.name} @ ${width.toInt()}px / ${(scale * 100).toInt()}%';
            expect(icon.color, expectedIconColor, reason: reason);
            expect(tester.takeException(), isNull, reason: reason);
          }
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Hydration card focuses on recorded intake and handles zero, missing goal, partial, and unavailable states',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _pumpContent(
          tester,
          _populatedSummary(hydrationMl: 1750, noHydrationGoal: true),
        );
        final card = find.ancestor(
          of: find.byKey(const Key('home_hydration_intake_metric')),
          matching: find.byType(AppCard),
        );
        expect(card, findsOneWidget);
        expect(
          find.descendant(
            of: card,
            matching: find.text('Water recorded today.'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('Water consumed')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('1.75 L')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('Daily goal')),
          findsNothing,
        );
        expect(
          find.descendant(of: card, matching: find.text('Remaining')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('home_hydration_goal_indicator')),
          findsNothing,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'Water consumed: 1\.75 L')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('home_hydration_partial_notice')),
          findsNothing,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpContent(
          tester,
          _populatedSummary(
            hydrationSection: const HomeDashboardAvailable(
              HomeDashboardHydrationSummary(
                consumedMl: 0,
                goal: HomeDashboardAvailable(null),
              ),
              partial: true,
            ),
          ),
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_hydration_intake_metric')),
            matching: find.text('0 ml'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_hydration_intake_metric')),
            matching: find.text('No water logged today.'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('home_hydration_partial_notice')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpContent(
          tester,
          _populatedSummary(
            hydrationSection: const HomeDashboardUnavailable(
              HomeDashboardUnavailableReason.unavailable,
            ),
          ),
        );
        expect(
          find.byKey(const Key('home_hydration_intake_metric')),
          findsNothing,
        );
        expect(find.text('Temporarily unavailable'), findsWidgets);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Daily steps card shows grouped count, dynamic recording source, confirmed zero, missing record, partial, and unavailable states',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        for (final (source, expectedLabel) in const [
          (StepRecordingSource.manual, 'Manual entry'),
          (StepRecordingSource.device, 'Device recorded'),
          (StepRecordingSource.healthIntegration, 'Health integration'),
        ]) {
          await _pumpContent(
            tester,
            _populatedSummary(
              stepRecord: _stepRecord(12345, source: source),
              stepGoal: _stepGoal(10000),
            ),
          );
          final card = find.ancestor(
            of: find.byKey(const Key('home_steps_recorded_metric')),
            matching: find.byType(AppCard),
          );
          expect(
            find.descendant(of: card, matching: find.text('Daily steps')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: card,
              matching: find.text('Steps recorded today.'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: card, matching: find.text('Steps recorded')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: card, matching: find.text('12,345')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: card, matching: find.text('steps')),
            findsOneWidget,
          );
          expect(
            tester
                .widget<Text>(find.byKey(const Key('home_steps_source_label')))
                .data,
            expectedLabel,
          );
          expect(
            find.descendant(of: card, matching: find.text('Daily goal')),
            findsNothing,
          );
          expect(
            find.descendant(of: card, matching: find.text('Goal status')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('home_steps_goal_indicator')),
            findsNothing,
          );
          expect(
            find.bySemanticsLabel(
              RegExp('Steps recorded: 12,345 steps, $expectedLabel'),
            ),
            findsOneWidget,
          );
          await tester.pumpWidget(const SizedBox.shrink());
        }

        // Confirmed zero steps keeps numeric 0 and source.
        await _pumpContent(
          tester,
          _populatedSummary(
            stepsSection: HomeDashboardAvailable(
              HomeDashboardStepsSummary(
                record: _stepRecord(0, source: StepRecordingSource.manual),
                goal: const HomeDashboardAvailable(null),
              ),
              partial: true,
            ),
          ),
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_steps_recorded_metric')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('home_steps_source_label')))
              .data,
          'Manual entry',
        );
        expect(
          find.byKey(const Key('home_steps_partial_notice')),
          findsOneWidget,
        );

        // Missing record shows Not recorded with no source claim.
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpContent(
          tester,
          _populatedSummary(
            stepsSection: const HomeDashboardAvailable(
              HomeDashboardStepsSummary(
                record: null,
                goal: HomeDashboardAvailable(null),
              ),
            ),
          ),
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_steps_recorded_metric')),
            matching: find.text('Not recorded'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('home_steps_source_label')), findsNothing);
        expect(find.text('Manual entry'), findsNothing);

        // Unavailable steps section shows no fabricated count.
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpContent(
          tester,
          _populatedSummary(
            stepsSection: const HomeDashboardUnavailable(
              HomeDashboardUnavailableReason.permissionDenied,
            ),
          ),
        );
        expect(
          find.byKey(const Key('home_steps_recorded_metric')),
          findsNothing,
        );
        expect(find.text('Access unavailable'), findsWidgets);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Hydration and Daily steps cards adapt cleanly across widths, text scales, and themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const widths = <double>[320, 360, 375, 430, 768, 840, 1280];
      const scales = <double>[1.0, 1.5, 2.0];
      final summary = _populatedSummary(
        hydrationMl: 2250,
        stepRecord: _stepRecord(
          14820,
          source: StepRecordingSource.healthIntegration,
        ),
      );

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final width in widths) {
          for (final scale in scales) {
            tester.view.physicalSize = Size(width, 900);
            final page = SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.pageContentWide,
                  ),
                  child: HomeDashboardContent(
                    summary: summary,
                    onOpenWorkouts: () {},
                    onOpenNutrition: () {},
                    onOpenHydration: () {},
                    onOpenSteps: () {},
                    onOpenWeight: () {},
                    onLogWeight: () {},
                  ),
                ),
              ),
            );
            final body = width >= AppBreakpoints.desktopNavigation
                ? Row(
                    children: [
                      const SizedBox(width: 81),
                      Expanded(child: page),
                    ],
                  )
                : page;

            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: Scaffold(body: body),
              ),
            );
            await _pumpSettleSafe(tester);

            final reason =
                '${theme.brightness.name} @ ${width.toInt()}px / ${(scale * 100).toInt()}%';
            expect(
              find.byKey(const Key('home_hydration_intake_metric')),
              findsOneWidget,
              reason: reason,
            );
            expect(
              find.byKey(const Key('home_steps_recorded_metric')),
              findsOneWidget,
              reason: reason,
            );
            expect(tester.takeException(), isNull, reason: reason);
          }
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Weight management distinguishes Measured today vs Last recorded date and renders goal and difference',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final today = DateTime.utc(_today.year, _today.month, _today.day);
        await _pumpContent(
          tester,
          _populatedSummary(
            latestWeight: WeightRecord(
              id: _id1,
              ownerUserId: _owner,
              weightKg: 72.5,
              measuredOn: today,
              createdAt: _now,
              updatedAt: _now,
            ),
            weightGoal: _weightGoal(70),
          ),
        );

        final card = find.ancestor(
          of: find.byKey(const Key('home_weight_latest_metric')),
          matching: find.byType(AppCard),
        );
        expect(card, findsOneWidget);
        expect(
          find.descendant(of: card, matching: find.text('Weight management')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.text('Your latest recorded measurement.'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_weight_latest_metric')),
            matching: find.text('72.50 kg'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('home_weight_recency_label')))
              .data,
          'Measured today',
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_weight_goal_metric')),
            matching: find.text('70.00 kg'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home_weight_difference_metric')),
            matching: find.text('2.50 kg above target'),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp(r'Latest weight: 72\.50 kg, Measured today'),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'Weight goal: 70\.00 kg')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'Difference: 2\.50 kg above target')),
          findsOneWidget,
        );

        // Older measurement shows actual recorded date, not Measured today.
        final olderDate = today.subtract(const Duration(days: 5));
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpContent(
          tester,
          _populatedSummary(
            latestWeight: WeightRecord(
              id: _id1,
              ownerUserId: _owner,
              weightKg: 68.4,
              measuredOn: olderDate,
              createdAt: _now.subtract(const Duration(days: 5)),
              updatedAt: _now.subtract(const Duration(days: 5)),
            ),
            weightGoal: _weightGoal(70),
          ),
        );
        final formattedOlder =
            MaterialLocalizations.of(
              tester.element(
                find.byKey(const Key('home_weight_recency_label')),
              ),
            ).formatMediumDate(
              DateTime(olderDate.year, olderDate.month, olderDate.day),
            );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('home_weight_recency_label')))
              .data,
          'Last recorded $formattedOlder',
        );
        expect(find.text('Measured today'), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('home_weight_difference_metric')),
            matching: find.text('1.60 kg below target'),
          ),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Weight management handles missing goal, empty measurement, partial, unavailable, and log action callback',
    (tester) async {
      final actions = <String>[];
      final today = DateTime.utc(_today.year, _today.month, _today.day);
      await _pumpContent(
        tester,
        _populatedSummary(
          weightSection: HomeDashboardAvailable(
            HomeDashboardWeightSummary(
              latest: WeightRecord(
                id: _id1,
                ownerUserId: _owner,
                weightKg: 74.0,
                measuredOn: today,
                createdAt: _now,
                updatedAt: _now,
              ),
              goal: const HomeDashboardUnavailable(
                HomeDashboardUnavailableReason.unavailable,
              ),
            ),
            partial: true,
          ),
        ),
        onOpen: actions.add,
      );
      expect(
        find.byKey(const Key('home_weight_difference_metric')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_weight_goal_metric')),
          matching: find.text('Temporarily unavailable'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('home_weight_partial_notice')),
        findsOneWidget,
      );
      final logButton = find.byKey(const Key('home_log_weight'));
      expect(logButton, findsOneWidget);
      final buttonSize = tester.getSize(logButton);
      expect(
        buttonSize.height,
        greaterThanOrEqualTo(AppSizes.minimumTapTarget),
      );
      await tester.ensureVisible(logButton);
      await tester.tap(logButton);
      await tester.pump();
      expect(actions, ['logWeight']);

      // Empty measurement with target still set omits Difference.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          weightSection: HomeDashboardAvailable(
            HomeDashboardWeightSummary(
              latest: null,
              goal: HomeDashboardAvailable(_weightGoal(70)),
            ),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_weight_latest_metric')),
          matching: find.text('No measurement recorded'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('home_weight_recency_label')), findsNothing);
      expect(
        find.byKey(const Key('home_weight_difference_metric')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_weight_goal_metric')),
          matching: find.text('70.00 kg'),
        ),
        findsOneWidget,
      );

      // Entire section unavailable.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpContent(
        tester,
        _populatedSummary(
          weightSection: const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.permissionDenied,
          ),
        ),
      );
      expect(find.byKey(const Key('home_weight_latest_metric')), findsNothing);
      expect(find.byKey(const Key('home_log_weight')), findsNothing);
      expect(find.text('Access unavailable'), findsWidgets);
    },
  );

  testWidgets(
    'Weight management spans full width at wide breakpoints and adapts across widths, text scales, and themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const widths = <double>[320, 360, 375, 430, 768, 840, 1280];
      const scales = <double>[1.0, 1.5, 2.0];
      final summary = _populatedSummary();

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final width in widths) {
          for (final scale in scales) {
            tester.view.physicalSize = Size(width, 900);
            final page = SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.pageContentWide,
                  ),
                  child: HomeDashboardContent(
                    summary: summary,
                    onOpenWorkouts: () {},
                    onOpenNutrition: () {},
                    onOpenHydration: () {},
                    onOpenSteps: () {},
                    onOpenWeight: () {},
                    onLogWeight: () {},
                  ),
                ),
              ),
            );
            final body = width >= AppBreakpoints.desktopNavigation
                ? Row(
                    children: [
                      const SizedBox(width: 81),
                      Expanded(child: page),
                    ],
                  )
                : page;

            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: Scaffold(body: body),
              ),
            );
            await _pumpSettleSafe(tester);

            final reason =
                '${theme.brightness.name} @ ${width.toInt()}px / ${(scale * 100).toInt()}%';
            final slotRect = tester.getRect(
              find.byKey(const Key('home_weight_activity_slot')),
            );
            final wrapFinder = width >= 720
                ? find.byKey(const Key('home_activity_sections_wide'))
                : find.byKey(const Key('home_activity_sections_compact'));
            if (wrapFinder.evaluate().isNotEmpty) {
              final wrapRect = tester.getRect(wrapFinder);
              expect(
                slotRect.width,
                closeTo(wrapRect.width, 1),
                reason: reason,
              );
            }
            expect(
              find.byKey(const Key('home_weight_latest_metric')),
              findsOneWidget,
              reason: reason,
            );
            expect(tester.takeException(), isNull, reason: reason);
          }
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Today\'s activity loading placeholders match card order, casing, and wide Weight slot',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const titles = [
        'Workout activity',
        'Nutrition',
        'Hydration',
        'Daily steps',
        'Weight management',
      ];
      const widths = <double>[320, 360, 375, 430, 768, 840, 1280];

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final width in widths) {
          tester.view.physicalSize = Size(width, 900);
          final page = SingleChildScrollView(
            padding: EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: AppSizes.pageContentWide),
                child: HomeDashboardLoadingContent(),
              ),
            ),
          );
          final body = width >= AppBreakpoints.desktopNavigation
              ? Row(
                  children: [
                    const SizedBox(width: 81),
                    Expanded(child: page),
                  ],
                )
              : page;

          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(body: body),
            ),
          );
          await tester.pump();

          final reason = '${theme.brightness.name} @ ${width.toInt()}px';
          final offsets = <double>[];
          for (final title in titles) {
            final finder = find.text(title);
            expect(finder, findsOneWidget, reason: '$title ($reason)');
            offsets.add(tester.getTopLeft(finder).dy);
          }
          expect(offsets[4], greaterThan(offsets[3]), reason: reason);
          expect(find.text('Daily Steps'), findsNothing, reason: reason);
          expect(find.text('Weight Management'), findsNothing, reason: reason);

          final wrapFinder = width >= 720
              ? find.byKey(const Key('home_loading_activity_sections_wide'))
              : find.byKey(const Key('home_loading_activity_sections_compact'));
          if (wrapFinder.evaluate().isNotEmpty) {
            final wrapRect = tester.getRect(wrapFinder);
            final slotRect = tester.getRect(
              find.byKey(const Key('home_loading_weight_activity_slot')),
            );
            expect(slotRect.width, closeTo(wrapRect.width, 1), reason: reason);
          }
          expect(tester.takeException(), isNull, reason: reason);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

Future<void> _pumpContent(
  WidgetTester tester,
  HomeDashboardDailySummary summary, {
  void Function(String section)? onOpen,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      home: Scaffold(
        body: SingleChildScrollView(
          child: HomeDashboardContent(
            summary: summary,
            onOpenWorkouts: () => onOpen?.call('workouts'),
            onOpenNutrition: () => onOpen?.call('nutrition'),
            onOpenHydration: () => onOpen?.call('hydration'),
            onOpenSteps: () => onOpen?.call('steps'),
            onOpenWeight: () => onOpen?.call('weight'),
            onLogWeight: () => onOpen?.call('logWeight'),
          ),
        ),
      ),
    ),
  );
  await _pumpSettleSafe(tester);
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

HomeDashboardDailySummary _populatedSummary({
  int strengthCount = 1,
  int strengthDuration = 2700,
  String? recentWorkout = 'Upper Body Strength',
  int cardioCount = 1,
  CardioAnalytics? cardioAnalytics,
  HomeDashboardSection<HomeDashboardWorkoutSummary>? workoutsSection,
  int mealCount = 2,
  double calories = 620.5,
  double protein = 40.5,
  double carbohydrates = 72,
  double fat = 18,
  Map<MealType, int> mealCounts = const {},
  Map<MealType, double> mealCalories = const {},
  NutritionGoals? nutritionGoal,
  bool noNutritionGoal = false,
  bool noHydrationGoal = false,
  bool noStepGoal = false,
  bool partialNutrition = false,
  HomeDashboardSection<HomeDashboardNutritionSummary>? nutritionSection,
  HomeDashboardSection<HomeDashboardStepsSummary>? stepsSection,
  int hydrationMl = 750,
  HydrationGoal? hydrationGoal,
  DailyStepRecord? stepRecord,
  StepGoal? stepGoal,
  WeightRecord? latestWeight,
  WeightGoal? weightGoal,
  HomeDashboardSection<HomeDashboardHydrationSummary>? hydrationSection,
  HomeDashboardSection<HomeDashboardWeightSummary>? weightSection,
}) {
  final date = DateTime.utc(_today.year, _today.month, _today.day);
  final created = _now.subtract(const Duration(days: 5));
  final nutrition =
      nutritionGoal ??
      (mealCount == 0 || noNutritionGoal
          ? null
          : NutritionGoals(
              userId: _owner,
              dailyCaloriesKcal: 2000,
              dailyProteinG: 120,
              dailyCarbohydratesG: 250,
              dailyFatG: 70,
              createdAt: created,
              updatedAt: _now,
            ));
  final hydration =
      hydrationGoal ??
      (hydrationMl == 0 || noHydrationGoal
          ? null
          : HydrationGoal(
              userId: _owner,
              targetMl: 2000,
              createdAt: created,
              updatedAt: _now,
            ));
  final steps = stepRecord ?? (mealCount == 0 ? null : _stepRecord(6000));
  final stepsGoal =
      stepGoal ??
      (mealCount == 0 || noStepGoal
          ? null
          : StepGoal(
              userId: _owner,
              dailyTarget: 10000,
              createdAt: created,
              updatedAt: _now,
            ));
  final latest =
      latestWeight ??
      (mealCount == 0
          ? null
          : WeightRecord(
              id: _id1,
              ownerUserId: _owner,
              weightKg: 72.5,
              measuredOn: date,
              createdAt: created,
              updatedAt: _now,
            ));
  final goal =
      weightGoal ??
      (mealCount == 0
          ? null
          : WeightGoal(
              id: _id2,
              ownerUserId: _owner,
              targetWeightKg: 70,
              goalCreatedOn: date,
              createdAt: created,
              updatedAt: _now,
            ));
  final cardios =
      cardioAnalytics ??
      CardioAnalytics(
        activityCount: cardioCount,
        durationSeconds: cardioCount * 1800,
        distance: const CardioMetricTotal(value: 0, recordedCount: 0),
        calories: const CardioMetricTotal(value: 0, recordedCount: 0),
        byType: const [],
      );
  final intake = DailyNutritionSummary(
    date: date,
    caloriesKcal: calories,
    proteinG: protein,
    carbohydratesG: carbohydrates,
    fatG: fat,
    entryCount: mealCount,
    mealCounts: mealCounts,
    mealCalories: mealCalories,
  );
  return HomeDashboardDailySummary(
    date: date,
    workouts:
        workoutsSection ??
        HomeDashboardAvailable(
          HomeDashboardWorkoutSummary(
            completedStrengthSessions: HomeDashboardAvailable(strengthCount),
            completedStrengthDurationSeconds: HomeDashboardAvailable(
              strengthDuration,
            ),
            recentStrengthWorkoutName: HomeDashboardAvailable(recentWorkout),
            cardio: HomeDashboardAvailable(cardios),
          ),
        ),
    nutrition:
        nutritionSection ??
        HomeDashboardAvailable(
          HomeDashboardNutritionSummary(
            intake: intake,
            goals: HomeDashboardAvailable(nutrition),
          ),
          partial: partialNutrition,
        ),
    hydration:
        hydrationSection ??
        HomeDashboardAvailable(
          HomeDashboardHydrationSummary(
            consumedMl: hydrationMl,
            goal: HomeDashboardAvailable(hydration),
          ),
        ),
    steps:
        stepsSection ??
        HomeDashboardAvailable(
          HomeDashboardStepsSummary(
            record: steps,
            goal: HomeDashboardAvailable(stepsGoal),
          ),
        ),
    weight:
        weightSection ??
        HomeDashboardAvailable(
          HomeDashboardWeightSummary(
            latest: latest,
            goal: HomeDashboardAvailable(goal),
          ),
        ),
    fitnessTargets: HomeDashboardAvailable(FitnessTargets(userId: _owner)),
  );
}

NutritionGoals _nutritionGoal({
  double? calories,
  double? protein,
  double? carbohydrates,
  double? fat,
}) => NutritionGoals(
  userId: _owner,
  dailyCaloriesKcal: calories,
  dailyProteinG: protein,
  dailyCarbohydratesG: carbohydrates,
  dailyFatG: fat,
  createdAt: _now.subtract(const Duration(days: 5)),
  updatedAt: _now,
);

HydrationGoal _hydrationGoal(int targetMl) => HydrationGoal(
  userId: _owner,
  targetMl: targetMl,
  createdAt: _now.subtract(const Duration(days: 5)),
  updatedAt: _now,
);

StepGoal _stepGoal(int target) => StepGoal(
  userId: _owner,
  dailyTarget: target,
  createdAt: _now.subtract(const Duration(days: 5)),
  updatedAt: _now,
);

WeightGoal _weightGoal(double targetKg) => WeightGoal(
  id: _id2,
  ownerUserId: _owner,
  targetWeightKg: targetKg,
  goalCreatedOn: DateTime.utc(_today.year, _today.month, _today.day),
  createdAt: _now,
  updatedAt: _now,
);

HomeDashboardWeeklySummary _populatedWeeklySummary() {
  final from = DateTime.utc(2026, 12, 14);
  return HomeDashboardWeeklySummary(
    from: from,
    through: from.add(const Duration(days: 1)),
    days: List.generate(
      2,
      (index) => HomeDashboardWeeklyDay(
        date: from.add(Duration(days: index)),
        completedStrengthWorkouts: 1,
        cardioActivities: 1,
        workoutDurationSeconds: 1800,
        consumedCaloriesKcal: 1800,
        nutritionEntries: 2,
        proteinG: 100,
        carbohydratesG: 200,
        fatG: 60,
        hydrationMl: 1600,
        steps: 7000,
        weightMeasurements: 1,
        firstWeightKg: 72,
        latestWeightKg: 71.8,
        minimumWeightKg: 71.8,
        maximumWeightKg: 72,
      ),
    ),
    hydrationGoalMl: 2000,
    stepsGoal: 8000,
  );
}

DailyStepRecord _stepRecord(
  int count, {
  StepRecordingSource source = StepRecordingSource.manual,
}) => DailyStepRecord(
  id: _id3,
  ownerUserId: _owner,
  calendarDate: DateTime.utc(_today.year, _today.month, _today.day),
  stepCount: count,
  source: source,
  createdAt: _now,
  updatedAt: _now,
);

class _GatedSteps implements DailyStepsRepository {
  _GatedSteps(this.pending, {this.weeklyPending});
  Completer<DailyStepsResult<DailyStepRecord?>> pending;
  final Completer<DailyStepsResult<List<DailyStepRecord>>>? weeklyPending;
  int dateReads = 0;

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(DateTime date) {
    dateReads++;
    return pending.future;
  }

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) =>
      weeklyPending?.future ??
      Future.value(const DailyStepsSuccess(<DailyStepRecord>[]));

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async =>
      const DailyStepsSuccess(null);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingSteps implements DailyStepsRepository {
  StepGoal? goal;
  int goalReads = 0;
  int dateReads = 0;
  DateTime? lastDate;

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(DateTime date) async {
    dateReads++;
    lastDate = date;
    return const DailyStepsSuccess(null);
  }

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async {
    goalReads++;
    return DailyStepsSuccess(goal);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
