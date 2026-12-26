import 'dart:async';
import 'dart:math' as math;

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/core/theme/app_typography.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_analytics.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_progress_section.dart';
import 'package:fittrack/features/progress/domain/calendar_timeline_series.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/progress/presentation/progress_timeline_chart.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174000';
const _ownerB = '123e4567-e89b-42d3-a456-426614174001';

void main() {
  testWidgets('Progress renders saved snapshot trends and current targets', (
    tester,
  ) async {
    final semanticsHandle = tester.ensureSemantics();
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final today = _today;
    final meals = _Meals(_ownerA, [
      _entry(10, today.subtract(const Duration(days: 2)), 400),
      _entry(11, today.subtract(const Duration(days: 2)), 600),
      _entry(12, today, 0),
    ]);
    final goals = _Goals(_ownerA, _goal(_ownerA, calories: 500));
    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pumpWidget(_app(meals, goals));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('analytics_range_sevenDays')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('progress_nutrition_section')),
      400,
      scrollable: _progressScrollable(),
    );
    final nutritionSection = find.byKey(
      const Key('progress_nutrition_section'),
    );
    expect(nutritionSection, findsOneWidget);
    expect(find.byType(AppCard), findsWidgets);
    expect(
      find.descendant(
        of: nutritionSection,
        matching: find.byType(SectionHeader),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: nutritionSection, matching: find.byType(Chip)),
      findsNothing,
    );
    expect(
      find.descendant(of: nutritionSection, matching: find.byType(Card)),
      findsOneWidget,
    );
    expect(
      find.textContaining('7 days · saved meal snapshots'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('progress_nutrition_kpi_calories_total')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('progress_nutrition_kpi_protein_total')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('progress_nutrition_kpi_carbs_total')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('progress_nutrition_kpi_fat_total')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('progress_nutrition_kpi_recorded_days')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('progress_nutrition_kpi_meal_entries')),
      findsNothing,
    );
    expect(find.text('Recorded calories'), findsNothing);
    expect(find.text('Recorded protein'), findsNothing);
    expect(find.text('Recorded carbohydrates'), findsNothing);
    expect(find.text('Recorded fat'), findsNothing);
    expect(find.text('Recorded days'), findsNothing);
    expect(find.text('Meal entries'), findsNothing);
    expect(
      find.byKey(const Key('progress_nutrition_kpi_calories_avg')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('progress_nutrition_kpi_protein_avg')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('progress_nutrition_kpi_carbs_avg')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('progress_nutrition_kpi_fat_avg')),
      findsOneWidget,
    );
    expect(find.text('Average calories per recorded day'), findsOneWidget);
    expect(find.text('Average protein per recorded day'), findsOneWidget);
    expect(find.text('Average carbs per recorded day'), findsOneWidget);
    expect(find.text('Average fat per recorded day'), findsOneWidget);
    expect(find.textContaining('500 kcal/day'), findsOneWidget);
    expect(
      find.byKey(const Key('progress_nutrition_coverage_summary')),
      findsOneWidget,
    );
    expect(find.text('2 recorded days · 3 meal entries'), findsOneWidget);
    expect(
      find.byKey(const Key('progress_nutrition_interactive_chart')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('progress_nutrition_chart_daily_calories')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('progress_nutrition_chart_daily_protein')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('progress_nutrition_chart_daily_carbohydrates')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('progress_nutrition_chart_daily_fat')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('progress_nutrition_goals_section')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('progress_nutrition_goal_calories')),
      findsNothing,
    );
    expect(find.textContaining('limit reached'), findsNothing);
    expect(find.textContaining('within limit'), findsNothing);
    final caloriesLegend = find.byKey(
      const Key('progress_nutrition_legend_daily_calories'),
    );
    expect(
      find.descendant(
        of: caloriesLegend,
        matching: find.text('Recorded intake · kcal'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: caloriesLegend, matching: find.text('Target met')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: caloriesLegend,
        matching: find.text('Daily target · 500 kcal'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: caloriesLegend, matching: find.text('Above target')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('progress_nutrition_over_target_note_calories')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(
              const Key('progress_nutrition_over_target_note_calories'),
            ),
          )
          .data,
      '1 day over target',
    );
    final caloriesChart = find.byKey(
      const Key('progress_nutrition_chart_daily_calories'),
    );
    final chartLabel = tester.getSemantics(caloriesChart).label;
    final olderDateLabel = MaterialLocalizations.of(
      tester.element(caloriesChart),
    ).formatMediumDate(today.subtract(const Duration(days: 2)));
    final todayLabel = MaterialLocalizations.of(tester.element(caloriesChart))
        .formatMediumDate(today);
    final missingDateLabel = MaterialLocalizations.of(
      tester.element(caloriesChart),
    ).formatMediumDate(today.subtract(const Duration(days: 1)));
    expect(
      chartLabel,
      contains('$olderDateLabel: 1000 kcal (met, over target)'),
    );
    expect(chartLabel, contains('$todayLabel: 0 kcal (not met)'));
    expect(chartLabel, isNot(contains('$missingDateLabel:')));
    expect(chartLabel, contains('5 days with no meals recorded'));
    expect(
      chartLabel,
      contains('Dashed reference is the daily target, 500 kcal.'),
    );
    expect(chartLabel, contains('1 of 2 recorded days met.'));
    expect(chartLabel, contains('1 day over target.'));
    expect(
      chartLabel.indexOf(olderDateLabel),
      lessThan(chartLabel.indexOf(todayLabel)),
    );

    // Switching metrics updates the single chart in place with appropriate units.
    final proteinToggle = find.byKey(
      const Key('progress_nutrition_metric_protein'),
    );
    await tester.ensureVisible(proteinToggle);
    await tester.pumpAndSettle();
    await tester.tap(proteinToggle);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('progress_nutrition_chart_daily_protein')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('progress_nutrition_chart_daily_calories')),
      findsNothing,
    );
    final proteinLegend = find.byKey(
      const Key('progress_nutrition_legend_daily_protein'),
    );
    expect(
      find.descendant(
        of: proteinLegend,
        matching: find.text('Recorded intake · g'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: proteinLegend, matching: find.text('Target met')),
      findsNothing,
    );
    expect(
      find.descendant(of: proteinLegend, matching: find.text('Above target')),
      findsNothing,
    );

    final carbsToggle = find.byKey(
      const Key('progress_nutrition_metric_carbohydrates'),
    );
    await tester.ensureVisible(carbsToggle);
    await tester.pumpAndSettle();
    await tester.tap(carbsToggle);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('progress_nutrition_chart_daily_carbohydrates')),
      findsOneWidget,
    );
    expect(find.text('Daily carbs'), findsOneWidget);
    expect(find.text('Daily carbohydrates'), findsNothing);

    final fatToggle = find.byKey(const Key('progress_nutrition_metric_fat'));
    await tester.ensureVisible(fatToggle);
    await tester.pumpAndSettle();
    await tester.tap(fatToggle);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('progress_nutrition_chart_daily_fat')),
      findsOneWidget,
    );
    semanticsHandle.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'nutrition chart labels respect enlarged text on narrow screens',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(320, 700));
      final meals = _Meals(_ownerA, [
        _entry(30, _today.subtract(const Duration(days: 2)), 450),
        _entry(31, _today, 700),
      ]);
      await tester.pumpWidget(
        _app(
          meals,
          _Goals(_ownerA, _goal(_ownerA, calories: 2000)),
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();
      final chart = find.byKey(
        const Key('progress_nutrition_chart_daily_calories'),
      );
      await tester.scrollUntilVisible(
        chart,
        300,
        scrollable: _progressScrollable(),
      );
      expect(chart, findsOneWidget);
      expect(tester.getSize(chart).height, greaterThan(190));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('stale page is discarded after the meal account changes', (
    tester,
  ) async {
    final meals = _Meals(_ownerA, [])..pending = Completer();
    await tester.pumpWidget(_app(meals, _Goals(_ownerA, null)));
    await tester.pump();
    meals.currentUserId = _ownerB;
    meals.pending!.complete(MealRepositorySuccess([_entry(20, _today, 900)]));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('progress_nutrition_section')),
      400,
      scrollable: _progressScrollable(),
    );

    expect(find.text('900 kcal/day'), findsNothing);
    expect(
      find.text('Nutrition history changed accounts. Retry to reload.'),
      findsOneWidget,
    );
  });

  testWidgets('empty history does not turn missing dates into zero days', (
    tester,
  ) async {
    final meals = _Meals(_ownerA, []);
    await tester.pumpWidget(_app(meals, _Goals(_ownerA, null)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('progress_nutrition_section')),
      400,
      scrollable: _progressScrollable(),
    );
    expect(find.byKey(const Key('progress_nutrition_empty')), findsOneWidget);
    expect(
      find.byKey(const Key('progress_nutrition_goals_section')),
      findsNothing,
    );
    expect(find.byKey(const Key('progress_nutrition_kpi_grid')), findsNothing);
    expect(
      find.byKey(const Key('progress_nutrition_coverage_summary')),
      findsNothing,
    );
  });

  testWidgets(
    'later-page failure retains known meals and disables day counts',
    (tester) async {
      final entries = List.generate(
        100,
        (index) => _entry(
          index + 100,
          _today.subtract(Duration(days: index % 30)),
          500,
        ),
      );
      final meals = _Meals(_ownerA, entries)..failOnContinuation = true;
      await tester.pumpWidget(
        _app(meals, _Goals(_ownerA, _goal(_ownerA, calories: 500))),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('progress_nutrition_section')),
        400,
        scrollable: _progressScrollable(),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('analytics_range_ninetyDays')), findsNothing);
      expect(find.byKey(const Key('analytics_range_allHistory')), findsNothing);
      expect(
        find.byKey(const Key('progress_nutrition_partial')),
        findsOneWidget,
      );
      expect(find.text('Loaded calories (partial)'), findsNothing);
      expect(find.text('Loaded protein (partial)'), findsNothing);
      expect(find.text('Loaded carbs (partial)'), findsNothing);
      expect(find.text('Loaded fat (partial)'), findsNothing);
      expect(find.text('Loaded days (partial)'), findsNothing);
      expect(find.text('Loaded entries (partial)'), findsNothing);
      expect(find.text('Average calories per loaded day'), findsOneWidget);
      expect(find.text('Average protein per loaded day'), findsOneWidget);
      expect(find.text('Average carbs per loaded day'), findsOneWidget);
      expect(find.text('Average fat per loaded day'), findsOneWidget);
      expect(
        find.byKey(const Key('progress_nutrition_coverage_summary')),
        findsOneWidget,
      );
      expect(
        find.text('30 loaded days · 100 loaded meal entries (partial)'),
        findsOneWidget,
      );
      expect(find.text('Recorded calories'), findsNothing);
      expect(
        find.byKey(const Key('progress_nutrition_goals_section')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('progress_nutrition_goal_calories')),
        findsNothing,
      );
      expect(find.text('1666.7 kcal/day'), findsOneWidget);
    },
  );

  test(
    'NutritionChartAxis preserves precision and unique ticks across scales',
    () {
      final zero = NutritionChartAxis.fromMaximum(0);
      expect(zero.labels, ['1', '0.75', '0.5', '0.25', '0']);
      expect(zero.labels.toSet(), hasLength(zero.labels.length));

      final tiny = NutritionChartAxis.fromMaximum(0.05);
      expect(tiny.labels, ['0.06', '0.04', '0.02', '0']);
      expect(tiny.labels.toSet(), hasLength(tiny.labels.length));
      expect(tiny.max, greaterThanOrEqualTo(0.05));

      final halfGram = NutritionChartAxis.fromMaximum(0.5);
      expect(halfGram.labels, ['0.6', '0.4', '0.2', '0']);
      expect(halfGram.labels.toSet(), hasLength(halfGram.labels.length));

      final oneGram = NutritionChartAxis.fromMaximum(1.0);
      expect(oneGram.labels, ['1.5', '1', '0.5', '0']);
      expect(oneGram.labels.toSet(), hasLength(oneGram.labels.length));

      final twoGrams = NutritionChartAxis.fromMaximum(2.0);
      expect(twoGrams.labels, ['3', '2', '1', '0']);
      expect(twoGrams.labels.toSet(), hasLength(twoGrams.labels.length));

      final calories = NutritionChartAxis.fromMaximum(1850);
      expect(calories.labels, ['2000', '1500', '1000', '500', '0']);
      expect(calories.labels.toSet(), hasLength(calories.labels.length));
      expect(calories.max, greaterThanOrEqualTo(1850));

      final sanitized = NutritionChartAxis.forSeries(
        values: const [double.nan, double.infinity, -5, 0.3],
        target: null,
      );
      expect(sanitized.labels, ['0.4', '0.3', '0.2', '0.1', '0']);
      expect(sanitized.labels.toSet(), hasLength(sanitized.labels.length));
    },
  );

  testWidgets(
    'meal distribution renders share percentages, singular/plural counts, and target-day copy responsively',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final analytics = NutritionRangeAnalytics.calculate(
        entries: [
          _entryWithMeal(
            1,
            _today.subtract(const Duration(days: 2)),
            400,
            MealType.breakfast,
          ),
          _entryWithMeal(
            2,
            _today.subtract(const Duration(days: 1)),
            500,
            MealType.lunch,
          ),
          _entryWithMeal(
            3,
            _today.subtract(const Duration(days: 1)),
            100,
            MealType.lunch,
          ),
          _entryWithMeal(4, _today, 1000, MealType.dinner),
        ],
        from: _today.subtract(const Duration(days: 2)),
        through: _today,
        currentGoals: _goal(_ownerA, calories: 600),
        now: _today,
      );

      for (final size in const [Size(320, 800), Size(720, 800)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: ThemeData(
                colorSchemeSeed: Colors.teal,
                brightness: size.width > 500
                    ? Brightness.dark
                    : Brightness.light,
                useMaterial3: true,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: NutritionProgressSection(
                    loading: false,
                    rangeLabel: '7 days',
                    error: null,
                    analytics: analytics,
                    partial: false,
                    onRetry: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppCard), findsOneWidget);
        expect(find.byType(SectionHeader), findsOneWidget);
        expect(find.byType(Chip), findsNothing);
        expect(
          find.byKey(const Key('progress_nutrition_goals_section')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('progress_nutrition_goal_calories')),
          findsNothing,
        );

        final breakfast = find.byKey(
          const Key('progress_meal_distribution_breakfast'),
        );
        expect(
          find.descendant(of: breakfast, matching: find.text('400 kcal · 20%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: breakfast, matching: find.text('1 entry')),
          findsOneWidget,
        );

        final lunch = find.byKey(const Key('progress_meal_distribution_lunch'));
        expect(
          find.descendant(of: lunch, matching: find.text('600 kcal · 30%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: lunch, matching: find.text('2 entries')),
          findsOneWidget,
        );

        final snacks = find.byKey(
          const Key('progress_meal_distribution_snacks'),
        );
        expect(
          find.descendant(of: snacks, matching: find.text('0 kcal · 0%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: snacks, matching: find.text('0 entries')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Progress Goal Completion and Nutrition goals agree on unified minimum-target semantics',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(400, 900));

      final meals = _Meals(_ownerA, [
        MealEntry(
          id: '123e4567-e89b-42d3-a456-426614174901',
          ownerUserId: _ownerA,
          foodId: 'naan-plain',
          foodName: 'Audit meal',
          mealType: MealType.lunch,
          calendarDate: _today,
          quantityGrams: 100,
          nutrition: FoodNutrition(
            caloriesKcal: 611,
            proteinG: 7.1,
            carbohydratesG: 156,
            fatG: 2.9,
          ),
          createdAt: DateTime.utc(_today.year, _today.month, _today.day, 12),
          updatedAt: DateTime.utc(_today.year, _today.month, _today.day, 12),
        ),
      ]);
      final now = DateTime.now().toUtc();
      final goals = _Goals(
        _ownerA,
        NutritionGoals(
          userId: _ownerA,
          dailyCaloriesKcal: 1900,
          dailyProteinG: 180,
          dailyCarbohydratesG: 200,
          dailyFatG: 50,
          createdAt: now,
          updatedAt: now,
        ),
      );

      await tester.pumpWidget(_app(meals, goals));
      await tester.pumpAndSettle();
      final sevenDays = find.byKey(const Key('analytics_range_sevenDays'));
      await tester.ensureVisible(sevenDays);
      await tester.tap(sevenDays);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('progress_goal_completion_section')),
        400,
        scrollable: _progressScrollable(),
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('goal_completion_fat')),
        200,
        scrollable: _progressScrollable(),
      );

      for (final metric in ['calories', 'carbohydrates', 'fat']) {
        final row = find.byKey(Key('goal_completion_$metric'));
        expect(
          find.descendant(of: row, matching: find.text('0 of 1 day met')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text('0% of recorded days')),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_protein')),
          matching: find.text('0 of 1 day met'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_protein')),
          matching: find.text('0% of recorded days'),
        ),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.byKey(const Key('progress_nutrition_section')),
        400,
        scrollable: _progressScrollable(),
      );

      expect(
        find.byKey(const Key('progress_nutrition_goals_section')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('progress_nutrition_goal_calories')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('progress_nutrition_goal_protein')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('progress_nutrition_goal_carbohydrates')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('progress_nutrition_goal_fat')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'meal history failure preserves configured nutrition goals in Goal Completion and retry restores full state',
    (tester) async {
      final meals = _Meals(_ownerA, [_entry(1, _today, 1450)])..failAll = true;
      final goals = _Goals(
        _ownerA,
        NutritionGoals(
          userId: _ownerA,
          dailyCaloriesKcal: 1900,
          dailyProteinG: 160,
          dailyCarbohydratesG: 200,
          dailyFatG: 60,
          createdAt: _today.toUtc(),
          updatedAt: _today.toUtc(),
        ),
      );
      await tester.pumpWidget(_app(meals, goals));
      await tester.pumpAndSettle();

      final goalSection = find.byKey(const Key('progress_goal_completion'));
      for (final targetText in const [
        'Calories: target 1,900 kcal',
        'Protein: target 160 g',
        'Carbohydrates: target 200 g',
        'Fat: target 60 g',
      ]) {
        expect(
          find.descendant(of: goalSection, matching: find.text(targetText)),
          findsOneWidget,
        );
      }
      for (final unavailableText in const [
        'Calories: target unavailable.',
        'Protein: target unavailable.',
        'Carbohydrates: target unavailable.',
        'Fat: target unavailable.',
      ]) {
        expect(
          find.descendant(
            of: goalSection,
            matching: find.text(unavailableText),
          ),
          findsNothing,
        );
      }
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('Hydration: target unavailable.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('Steps: target unavailable.'),
        ),
        findsOneWidget,
      );

      meals.failAll = false;
      final retryButton = find
          .descendant(of: goalSection, matching: find.text('Retry'))
          .first;
      await tester.ensureVisible(retryButton);
      await tester.pumpAndSettle();
      final callsBeforeRetry = meals.listCalls;
      await tester.tap(retryButton);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_calories')),
          matching: find.text('0 of 1 day met'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_calories')),
          matching: find.text('0% of recorded days'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_protein')),
          matching: find.text('0 of 1 day met'),
        ),
        findsOneWidget,
      );
      expect(meals.listCalls - callsBeforeRetry, 1);

      // Goal failure with intact meals keeps intake metrics while flagging target unavailability.
      goals.failLoad = true;
      final sevenDays = find.byKey(const Key('analytics_range_sevenDays'));
      await Scrollable.ensureVisible(tester.element(sevenDays), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(sevenDays);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text(
            'Target unavailable; completion is not assessed.',
          ),
        ),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('progress_nutrition_section')),
        400,
        scrollable: _progressScrollable(),
      );
      expect(find.text('1450 kcal/day'), findsOneWidget);
      expect(find.text('1 recorded day · 1 meal entry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'all four nutrition trend charts use unified atOrAboveTarget highlighting, neutral over-target notes, and reconciled summary counts across light and dark themes',
    (tester) async {
      final today = _today;
      final analytics = NutritionRangeAnalytics.calculate(
        entries: [
          // Below target
          _customEntry(
            1,
            today,
            calories: 1000,
            protein: 60,
            carbs: 100,
            fat: 30,
          ),
          // Recorded zero
          _customEntry(
            2,
            today.subtract(const Duration(days: 1)),
            calories: 0,
            protein: 0,
            carbs: 0,
            fat: 0,
          ),
          // Exact target (Met, NOT over target)
          _customEntry(
            3,
            today.subtract(const Duration(days: 2)),
            calories: 2000,
            protein: 120,
            carbs: 200,
            fat: 60,
          ),
          // Above target (Met AND independently over target)
          _customEntry(
            4,
            today.subtract(const Duration(days: 3)),
            calories: 2400,
            protein: 150,
            carbs: 260,
            fat: 80,
          ),
        ],
        from: today.subtract(const Duration(days: 6)),
        through: today,
        currentGoals: NutritionGoals(
          userId: _ownerA,
          dailyCaloriesKcal: 2000,
          dailyProteinG: 120,
          dailyCarbohydratesG: 200,
          dailyFatG: 60,
          createdAt: today.toUtc(),
          updatedAt: today.toUtc(),
        ),
        now: today,
      );

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final semantic = theme.extension<AppSemanticColors>()!;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: NutritionProgressSection(
                    loading: false,
                    range: ProgressAnalyticsRange.sevenDays,
                    rangeLabel: '7 days',
                    error: null,
                    analytics: analytics,
                    partial: false,
                    onRetry: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final (metric, slug, unit, targetText) in const [
          (NutritionMetric.calories, 'calories', 'kcal', '2000 kcal'),
          (NutritionMetric.protein, 'protein', 'g', '120 g'),
          (NutritionMetric.carbohydrates, 'carbohydrates', 'g', '200 g'),
          (NutritionMetric.fat, 'fat', 'g', '60 g'),
        ]) {
          final toggle = find.byKey(
            Key('progress_nutrition_metric_${metric.name}'),
          );
          await tester.ensureVisible(toggle);
          await tester.pumpAndSettle();
          await tester.tap(toggle);
          await tester.pumpAndSettle();

          final chart = tester.widget<ProgressTimelineChart>(
            find.byType(ProgressTimelineChart),
          );
          expect(chart.highlightMode, TimelineHighlightMode.atOrAboveTarget);
          expect(chart.highlightColor, semantic.success);
          expect(chart.highlightColor, isNot(theme.colorScheme.error));
          expect(chart.highlightColor, isNot(semantic.warning));
          expect(chart.goalMetric, metric.goalMetric);
          expect(chart.showOverTargetDetail, isTrue);

          final legend = find.byKey(
            Key('progress_nutrition_legend_daily_$slug'),
          );
          expect(
            find.descendant(
              of: legend,
              matching: find.text('Recorded intake · $unit'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: legend, matching: find.text('Target met')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: legend,
              matching: find.text('Daily target · $targetText'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: legend, matching: find.text('Above target')),
            findsNothing,
          );

          final overNote = tester.widget<Text>(
            find.byKey(Key('progress_nutrition_over_target_note_$slug')),
          );
          expect(overNote.data, '1 day over target');
          expect(overNote.style?.color, theme.colorScheme.onSurfaceVariant);
          expect(overNote.style?.color, isNot(theme.colorScheme.error));
          expect(overNote.style?.color, isNot(semantic.warning));

          final chartSemantics = tester
              .widget<Semantics>(
                find.byKey(Key('progress_nutrition_chart_daily_$slug')),
              )
              .properties
              .label!;
          expect(chartSemantics, contains('(not met)'));
          expect(chartSemantics, contains('(met)'));
          expect(chartSemantics, contains('(met, over target)'));
          expect(chartSemantics, contains('2 of 4 recorded days met.'));
          expect(chartSemantics, contains('1 day over target.'));

          expect(
            find.byKey(Key('progress_nutrition_goal_${metric.name}')),
            findsNothing,
          );
        }

        expect(
          find.byKey(const Key('progress_nutrition_goals_section')),
          findsNothing,
        );
        expect(find.textContaining('limit reached'), findsNothing);
        expect(find.textContaining('within limit'), findsNothing);
        expect(find.textContaining('Upper limit'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'ProgressTimelineChart enforces epsilon parity for hydration and preserves default Steps readout wording',
    (tester) async {
      final today = _today;
      final hydrationSeries = CalendarTimelineSeries.build(
        observations: [
          (date: today.subtract(const Duration(days: 3)), value: 0),
          (date: today.subtract(const Duration(days: 2)), value: 1999.9999995),
          (date: today.subtract(const Duration(days: 1)), value: 2000),
          (date: today, value: 2500),
        ],
        range: ProgressAnalyticsRange.sevenDays,
        mode: TimelineBucketMode.average,
        now: today,
      );

      CalendarTimelineBucket? selectedBucket;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 350,
                child: ProgressTimelineChart(
                  key: const Key('hydration_epsilon_chart'),
                  series: hydrationSeries,
                  color: Colors.blue,
                  unit: 'ml',
                  seriesLabel: 'Hydration history',
                  target: 2000,
                  highlightColor: Colors.green,
                  highlightMode: TimelineHighlightMode.atOrAboveTarget,
                  goalMetric: DailyProgressGoalMetric.hydration,
                  showOverTargetDetail: true,
                  onBucketSelected: (bucket) => selectedBucket = bucket,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapSlot(
        Key chartKey,
        CalendarTimelineSeries series,
        double target,
        int slotIndex, {
        bool integer = false,
      }) async {
        final gesture = find.descendant(
          of: find.byKey(chartKey),
          matching: find.byType(GestureDetector),
        );
        final chartRect = tester.getRect(gesture);
        final axis = CalendarTimelineAxis.forSeries(
          values: series.buckets.map((b) => b.value),
          target: target,
          integer: integer,
        );
        final style = AppTypography.chartLabel(
          color: AppTheme.light.colorScheme.onSurfaceVariant,
          fontSize: 10,
        ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
        final widestY = axis.labels.fold<double>(0, (maxWidth, label) {
          final painter = TextPainter(
            text: TextSpan(text: label, style: style),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();
          return math.max(maxWidth, painter.width);
        });
        final axisInset = math.max(38.0, widestY + 10.0);
        const right = 8.0;
        final plotWidth = chartRect.width - axisInset - right;
        final dx =
            chartRect.left +
            axisInset +
            plotWidth * (slotIndex + 0.5) / series.buckets.length;
        await tester.tapAt(Offset(dx, chartRect.center.dy));
        await tester.pumpAndSettle();
      }

      // Slot 3: 0 ml -> not met.
      await tapSlot(
        const Key('hydration_epsilon_chart'),
        hydrationSeries,
        2000,
        3,
      );
      expect(selectedBucket?.value, 0);
      expect(find.textContaining('(not met)'), findsOneWidget);
      // Slot 4: 1999.9999995 ml (within kGoalComparisonEpsilon of 2000) -> met, not over target.
      await tapSlot(
        const Key('hydration_epsilon_chart'),
        hydrationSeries,
        2000,
        4,
      );
      expect(selectedBucket?.value, 1999.9999995);
      expect(find.textContaining('(met)'), findsOneWidget);
      expect(find.textContaining('over target'), findsNothing);
      // Slot 6: 2500 ml -> met · over target.
      await tapSlot(
        const Key('hydration_epsilon_chart'),
        hydrationSeries,
        2000,
        6,
      );
      expect(selectedBucket?.value, 2500);
      expect(find.textContaining('(met · over target)'), findsOneWidget);

      // Default goalMetric == null preserves existing Steps wording unchanged.
      final stepsSeries = CalendarTimelineSeries.build(
        observations: [
          (date: today.subtract(const Duration(days: 1)), value: 5000),
          (date: today, value: 12000),
        ],
        range: ProgressAnalyticsRange.sevenDays,
        mode: TimelineBucketMode.average,
        now: today,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 350,
                child: ProgressTimelineChart(
                  key: const Key('steps_default_chart'),
                  series: stepsSeries,
                  color: Colors.indigo,
                  unit: 'steps',
                  seriesLabel: 'Step history',
                  target: 10000,
                  highlightColor: Colors.green,
                  highlightMode: TimelineHighlightMode.atOrAboveTarget,
                  integer: true,
                  onBucketSelected: (bucket) => selectedBucket = bucket,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tapSlot(
        const Key('steps_default_chart'),
        stepsSeries,
        10000,
        5,
        integer: true,
      );
      expect(selectedBucket?.value, 5000);
      expect(find.textContaining('(below target)'), findsOneWidget);
      await tapSlot(
        const Key('steps_default_chart'),
        stepsSeries,
        10000,
        6,
        integer: true,
      );
      expect(selectedBucket?.value, 12000);
      expect(find.textContaining('(target met)'), findsOneWidget);
      expect(find.textContaining('over target'), findsNothing);

      // Legacy TimelineHighlightMode.aboveTarget stays source- and behavior-compatible.
      final legacySeries = CalendarTimelineSeries.build(
        observations: [
          (date: today.subtract(const Duration(days: 1)), value: 2000),
          (date: today, value: 2200),
        ],
        range: ProgressAnalyticsRange.sevenDays,
        mode: TimelineBucketMode.average,
        now: today,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 350,
                child: ProgressTimelineChart(
                  key: const Key('legacy_above_target_chart'),
                  series: legacySeries,
                  color: Colors.blue,
                  unit: 'kcal',
                  seriesLabel: 'Legacy calories',
                  target: 2000,
                  highlightColor: Colors.orange,
                  highlightMode: TimelineHighlightMode.aboveTarget,
                  onBucketSelected: (bucket) => selectedBucket = bucket,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tapSlot(
        const Key('legacy_above_target_chart'),
        legacySeries,
        2000,
        5,
      );
      expect(selectedBucket?.value, 2000);
      expect(find.textContaining('(within target)'), findsOneWidget);
      await tapSlot(
        const Key('legacy_above_target_chart'),
        legacySeries,
        2000,
        6,
      );
      expect(selectedBucket?.value, 2200);
      expect(find.textContaining('(above target)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Finder _progressScrollable() => find
    .descendant(
      of: find.byKey(const Key('progress_analytics_list')),
      matching: find.byType(Scrollable),
    )
    .first;

Widget _app(_Meals meals, _Goals goals, {double textScale = 1}) =>
    _reducedMotionApp(
      MaterialApp(
        theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
        darkTheme: ThemeData(
          colorSchemeSeed: Colors.teal,
          brightness: Brightness.dark,
          useMaterial3: true,
        ),
        home: Scaffold(
          body: ProgressPage(
            mealRepository: meals,
            nutritionGoalsRepository: goals,
          ),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    );

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

final DateTime _today = _calendar(DateTime.now());
DateTime _calendar(DateTime value) =>
    DateTime(value.year, value.month, value.day);

int _compareDateOnly(DateTime left, DateTime right) {
  final year = left.year.compareTo(right.year);
  if (year != 0) return year;
  final month = left.month.compareTo(right.month);
  return month != 0 ? month : left.day.compareTo(right.day);
}

MealEntry _entry(int number, DateTime day, double kcal) =>
    _entryWithMeal(number, day, kcal, MealType.lunch);

MealEntry _entryWithMeal(
  int number,
  DateTime day,
  double kcal,
  MealType mealType,
) {
  final timestamp = DateTime.utc(day.year, day.month, day.day, 12, number % 60);
  return MealEntry(
    id: '123e4567-e89b-42d3-a456-426614174${number.toString().padLeft(3, '0')}',
    ownerUserId: _ownerA,
    foodId: 'naan-plain',
    foodName: 'Snapshot food',
    mealType: mealType,
    calendarDate: day,
    quantityGrams: 100,
    nutrition: FoodNutrition(
      caloriesKcal: kcal,
      proteinG: kcal / 20,
      carbohydratesG: kcal / 10,
      fatG: kcal / 50,
    ),
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}

MealEntry _customEntry(
  int number,
  DateTime day, {
  required double calories,
  required double protein,
  required double carbs,
  required double fat,
}) {
  final timestamp = DateTime.utc(day.year, day.month, day.day, 12, number % 60);
  return MealEntry(
    id: '123e4567-e89b-42d3-a456-${(number + 500).toString().padLeft(12, '0')}',
    ownerUserId: _ownerA,
    foodId: 'naan-plain',
    foodName: 'Unified test food',
    mealType: MealType.lunch,
    calendarDate: day,
    quantityGrams: 100,
    nutrition: FoodNutrition(
      caloriesKcal: calories,
      proteinG: protein,
      carbohydratesG: carbs,
      fatG: fat,
    ),
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}

NutritionGoals _goal(String owner, {required double calories}) {
  final now = DateTime.now().toUtc();
  return NutritionGoals(
    userId: owner,
    dailyCaloriesKcal: calories,
    dailyProteinG: null,
    dailyCarbohydratesG: null,
    dailyFatG: null,
    createdAt: now,
    updatedAt: now,
  );
}

class _Meals implements MealRepository {
  _Meals(this.currentUserId, this.entries);
  @override
  String? currentUserId;
  final List<MealEntry> entries;
  Completer<MealRepositoryResult<List<MealEntry>>>? pending;
  bool failOnContinuation = false;
  bool failAll = false;
  int listCalls = 0;

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async {
    listCalls++;
    if (pending != null) return pending!.future;
    if (failAll) {
      return const MealRepositoryFailure(MealRepositoryFailureKind.unavailable);
    }
    if (failOnContinuation) {
      if (before != null) {
        return const MealRepositoryFailure(
          MealRepositoryFailureKind.unavailable,
        );
      }
      final sorted = entries.toList()
        ..sort((a, b) {
          final date = b.calendarDate.compareTo(a.calendarDate);
          if (date != 0) return date;
          final time = b.createdAt.compareTo(a.createdAt);
          return time != 0 ? time : b.id.compareTo(a.id);
        });
      return MealRepositorySuccess(sorted.take(limit).toList());
    }
    final result =
        entries.where((entry) {
          final d = entry.calendarDate;
          final inRange =
              _compareDateOnly(d, from) >= 0 &&
              _compareDateOnly(d, through) <= 0;
          if (!inRange || (mealType != null && entry.mealType != mealType)) {
            return false;
          }
          if (before == null) {
            return true;
          }
          final dateCmp = d.compareTo(before.calendarDate);
          if (dateCmp != 0) return dateCmp < 0;
          final timeCmp = entry.createdAt.compareTo(before.createdAt);
          return timeCmp != 0 ? timeCmp < 0 : entry.id.compareTo(before.id) < 0;
        }).toList()..sort((a, b) {
          final date = b.calendarDate.compareTo(a.calendarDate);
          if (date != 0) return date;
          final time = b.createdAt.compareTo(a.createdAt);
          return time != 0 ? time : b.id.compareTo(a.id);
        });
    return MealRepositorySuccess(result.take(limit).toList());
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Goals implements NutritionGoalsRepository {
  _Goals(this.currentUserId, this.value);
  @override
  final String? currentUserId;
  final NutritionGoals? value;
  bool failLoad = false;
  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async => failLoad
      ? const NutritionGoalsFailure(NutritionGoalsFailureKind.unavailable)
      : NutritionGoalsSuccess(value);
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
