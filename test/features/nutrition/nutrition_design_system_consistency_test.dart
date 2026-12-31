import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_surface_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_page.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_serving.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_analytics.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/presentation/custom_food_form_page.dart';
import 'package:fittrack/features/nutrition/presentation/daily_meals_page.dart';
import 'package:fittrack/features/nutrition/presentation/daily_nutrition_dashboard_page.dart';
import 'package:fittrack/features/nutrition/presentation/food_detail_page.dart';
import 'package:fittrack/features/nutrition/presentation/meal_entry_form_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_progress_section.dart';
import 'package:fittrack/features/progress/presentation/progress_timeline_chart.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/feature_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('NutritionProgressSection chart contrast and semantics', () {
    for (final entry in <(String, ThemeData)>[
      ('light', AppTheme.light),
      ('dark', AppTheme.dark),
    ]) {
      final mode = entry.$1;
      final theme = entry.$2;

      testWidgets(
        'renders four distinct theme-aware series colors and over-target legend in $mode theme',
        (tester) async {
          final today = _today();
          final analytics = NutritionRangeAnalytics.calculate(
            entries: [
              _entry(
                1,
                MealType.breakfast,
                calories: 2400,
                protein: 150,
                carbs: 280,
                fat: 80,
                date: today.subtract(const Duration(days: 2)),
              ),
              _entry(
                2,
                MealType.lunch,
                calories: 1600,
                protein: 100,
                carbs: 180,
                fat: 55,
                date: today,
              ),
            ],
            from: today.subtract(const Duration(days: 6)),
            through: today,
            currentGoals: _goal(
              calories: 2000,
              protein: 120,
              carbs: 240,
              fat: 70,
            ),
            now: today,
          );

          await tester.pumpWidget(
            _wrap(
              theme: theme,
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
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
          );
          await tester.pumpAndSettle();

          expect(
            find.descendant(
              of: find.byKey(const Key('progress_nutrition_section')),
              matching: find.byType(Card),
            ),
            findsOneWidget,
          );

          final sectionContext = tester.element(
            find.byKey(const Key('progress_nutrition_section')),
          );
          final caloriesColor = nutritionSeriesColor(
            sectionContext,
            NutritionMetric.calories,
          );
          final proteinColor = nutritionSeriesColor(
            sectionContext,
            NutritionMetric.protein,
          );
          final carbsColor = nutritionSeriesColor(
            sectionContext,
            NutritionMetric.carbohydrates,
          );
          final fatColor = nutritionSeriesColor(
            sectionContext,
            NutritionMetric.fat,
          );

          final brand = theme.extension<AppBrandColors>()!;
          expect(caloriesColor, brand.accent);
          expect(proteinColor, AppColors.dataBlueOf(theme.brightness));
          expect(proteinColor, isNot(caloriesColor));
          expect(carbsColor, theme.colorScheme.secondary);
          expect(fatColor, theme.colorScheme.tertiary);
          expect({caloriesColor, proteinColor, carbsColor, fatColor}.length, 4);

          // Unified chart legend uses Recorded intake, Target met (success),
          // and Daily target (dashed line) alongside a neutral over-target
          // note below the chart — never error red or warning amber.
          final semantic = theme.extension<AppSemanticColors>()!;
          Future<void> expectActiveLegend(String slug, String shortSlug) async {
            final legendFinder = find.byKey(
              Key('progress_nutrition_legend_$slug'),
            );
            expect(legendFinder, findsOneWidget);
            expect(
              find.descendant(
                of: legendFinder,
                matching: find.byType(CustomPaint),
              ),
              findsNWidgets(3),
            );
            expect(
              find.descendant(
                of: legendFinder,
                matching: find.text('Target met'),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: legendFinder,
                matching: find.textContaining('Daily target ·'),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: legendFinder,
                matching: find.text('Above target'),
              ),
              findsNothing,
            );
            final chartWidget = tester.widget<ProgressTimelineChart>(
              find.byType(ProgressTimelineChart),
            );
            expect(
              chartWidget.highlightMode,
              TimelineHighlightMode.atOrAboveTarget,
            );
            expect(chartWidget.highlightColor, semantic.success);
            expect(chartWidget.highlightColor, isNot(theme.colorScheme.error));
            expect(chartWidget.highlightColor, isNot(semantic.warning));

            final overNote = tester.widget<Text>(
              find.byKey(Key('progress_nutrition_over_target_note_$shortSlug')),
            );
            expect(overNote.data, '1 day over target');
            expect(overNote.style?.color, theme.colorScheme.onSurfaceVariant);
            expect(overNote.style?.color, isNot(theme.colorScheme.error));
            expect(overNote.style?.color, isNot(semantic.warning));

            final chartFinder = find.byKey(
              Key('progress_nutrition_chart_$slug'),
            );
            expect(chartFinder, findsOneWidget);
            final chartLabel = tester
                .widget<Semantics>(chartFinder)
                .properties
                .label!;
            expect(chartLabel, contains('met, over target'));
            expect(chartLabel, contains('1 day over target.'));
          }

          await expectActiveLegend('daily_calories', 'calories');

          for (final metric in const [
            ('protein', 'daily_protein'),
            ('carbohydrates', 'daily_carbohydrates'),
            ('fat', 'daily_fat'),
          ]) {
            final toggle = find.byKey(
              Key('progress_nutrition_metric_${metric.$1}'),
            );
            await tester.ensureVisible(toggle);
            await tester.pumpAndSettle();
            await tester.tap(toggle);
            await tester.pumpAndSettle();
            await expectActiveLegend(metric.$2, metric.$1);
          }

          expect(caloriesColor, isNot(equals(theme.colorScheme.error)));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'styles partial warning and load error notices semantically and survives 320px at 2.0x text in $mode theme',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final today = _today();
          final analytics = NutritionRangeAnalytics.calculate(
            entries: [
              _entry(
                1,
                MealType.dinner,
                calories: 2150,
                protein: 130,
                carbs: 220,
                fat: 65,
                date: today,
              ),
            ],
            from: today.subtract(const Duration(days: 6)),
            through: today,
            currentGoals: _goal(
              calories: 2000,
              protein: 120,
              carbs: 240,
              fat: 70,
            ),
            isPartial: true,
            now: today,
          );

          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 2.0,
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: NutritionProgressSection(
                    loading: false,
                    rangeLabel: '7 days',
                    error: null,
                    analytics: analytics,
                    partial: true,
                    onRetry: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final semantic = theme.extension<AppSemanticColors>()!;
          final partialBanner = find.byKey(
            const Key('progress_nutrition_partial'),
          );
          expect(partialBanner, findsOneWidget);
          expect(
            _panelDecorationColor(tester, partialBanner),
            semantic.warningContainer,
          );
          expect(tester.takeException(), isNull);

          // Error state uses errorContainer and liveRegion semantics.
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 2.0,
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: NutritionProgressSection(
                    loading: false,
                    rangeLabel: '7 days',
                    error: 'Nutrition history could not be loaded.',
                    analytics: null,
                    partial: false,
                    onRetry: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final errorNotice = find.byKey(const Key('progress_nutrition_error'));
          expect(errorNotice, findsOneWidget);
          expect(
            _panelDecorationColor(tester, errorNotice),
            theme.colorScheme.errorContainer,
          );
          expect(
            find.ancestor(
              of: errorNotice,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.liveRegion == true,
              ),
            ),
            findsWidgets,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('DailyNutritionDashboardPage visual and responsive alignment', () {
    for (final entry in <(String, ThemeData)>[
      ('light', AppTheme.light),
      ('dark', AppTheme.dark),
    ]) {
      final mode = entry.$1;
      final theme = entry.$2;

      testWidgets(
        'shows semantic goal states, meal-specific icons, and errorContainer load failure at 320px/2.0x in $mode theme',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 840));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final today = _today();
          final meals = _FakeMeals()
            ..entries = [
              _entry(
                1,
                MealType.breakfast,
                calories: 2300,
                protein: 120,
                carbs: 180,
                fat: 40,
                date: today,
              ),
            ];
          final goals = _FakeGoals()
            ..saved = _goal(calories: 2000, protein: 120, carbs: 240, fat: 70);

          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 2.0,
              child: Scaffold(
                body: DailyNutritionDashboardPage(
                  key: ValueKey('dashboard_loaded_$mode'),
                  date: today,
                  onDateChanged: (_) {},
                  mealRepository: meals,
                  goalsRepository: goals,
                  onViewMeals: () {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final semantic = theme.extension<AppSemanticColors>()!;
          final dashboardScrollable = find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          );
          final caloriesBarFinder = find.byKey(
            const ValueKey('nutrition_calories_progress_bar'),
          );
          await tester.scrollUntilVisible(
            caloriesBarFinder,
            200,
            scrollable: dashboardScrollable,
          );
          await tester.pumpAndSettle();
          final caloriesBar = tester.widget<LinearProgressIndicator>(
            caloriesBarFinder,
          );
          // Met calories (including above target) uses semantic success green,
          // never warning amber or error red.
          expect(caloriesBar.color, semantic.success);
          expect(caloriesBar.color, isNot(equals(semantic.warning)));
          expect(caloriesBar.color, isNot(equals(theme.colorScheme.error)));
          expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);

          final proteinBarFinder = find.byKey(
            const ValueKey('nutrition_macro_progress_protein'),
          );
          await tester.scrollUntilVisible(
            proteinBarFinder,
            200,
            scrollable: dashboardScrollable,
          );
          await tester.pumpAndSettle();
          final proteinBar = tester.widget<LinearProgressIndicator>(
            proteinBarFinder,
          );
          // Reached protein target uses semantic success.
          expect(proteinBar.color, semantic.success);

          for (final macroKey in const [
            ValueKey('nutrition_macro_progress_carbohydrates'),
            ValueKey('nutrition_macro_progress_fat'),
          ]) {
            final macroBarFinder = find.byKey(macroKey);
            await tester.scrollUntilVisible(
              macroBarFinder,
              200,
              scrollable: dashboardScrollable,
            );
            await tester.pumpAndSettle();
            expect(macroBarFinder, findsOneWidget);
          }

          await tester.scrollUntilVisible(
            find.text('Snacks'),
            300,
            scrollable: dashboardScrollable,
          );
          await tester.pumpAndSettle();

          expect(find.byIcon(Icons.wb_sunny_outlined), findsOneWidget);
          expect(find.byIcon(Icons.lunch_dining_outlined), findsOneWidget);
          expect(find.byIcon(Icons.dinner_dining_outlined), findsOneWidget);
          expect(find.byIcon(Icons.cookie_outlined), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Load error uses themed errorContainer and liveRegion semantics.
          SharedPreferences.setMockInitialValues(<String, Object>{});
          final failingMeals = _FakeMeals()..failListHistory = true;
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 2.0,
              child: Scaffold(
                body: DailyNutritionDashboardPage(
                  key: ValueKey('dashboard_error_$mode'),
                  date: today,
                  onDateChanged: (_) {},
                  mealRepository: failingMeals,
                  goalsRepository: goals,
                  onViewMeals: () {},
                  refreshVersion: 1,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final errorTitleFinder = find.text('Meal data is unavailable');
          await tester.scrollUntilVisible(
            errorTitleFinder,
            200,
            scrollable: dashboardScrollable,
          );
          await tester.pumpAndSettle();
          expect(errorTitleFinder, findsOneWidget);
          final errorCard = tester.widget<Card>(
            find
                .ancestor(of: errorTitleFinder, matching: find.byType(Card))
                .first,
          );
          expect(errorCard.color, theme.colorScheme.errorContainer);
          expect(
            find.ancestor(
              of: errorTitleFinder,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.liveRegion == true,
              ),
            ),
            findsWidgets,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('Nutrition hub, Foods, Meals, and Forms consistency', () {
    testWidgets(
      'NutritionPage, DailyMealsPage, and FoodDetailPage render cleanly at 320px/2.0x in light and dark themes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final meals = _FakeMeals()
          ..entries = [
            _entry(
              1,
              MealType.lunch,
              calories: 480,
              protein: 32,
              carbs: 54,
              fat: 14,
            ),
          ];
        final goals = _FakeGoals()
          ..saved = _goal(calories: 2000, protein: 120, carbs: 240, fat: 70);
        final food = _customFoodFixture();
        final foodRepository = _FakeFoodRepository([food]);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          // At 320px and 2.0x text scale, NutritionPage unpins the switcher into
          // the active scrollable and intentionally omits the pinned divider.
          await tester.binding.setSurfaceSize(const Size(320, 800));
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 2.0,
              child: Scaffold(
                body: NutritionPage(
                  key: ValueKey('nutrition_narrow_${theme.brightness}'),
                  repository: foodRepository,
                  mealRepository: meals,
                  nutritionGoalsRepository: goals,
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);
          expect(
            find.byKey(const Key('nutrition_section_switcher')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('nutrition_section_switcher_divider')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);

          // At a standard width where the switcher is pinned, scrolling reveals
          // the pinned divider cleanly.
          await tester.binding.setSurfaceSize(const Size(480, 800));
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 1.0,
              child: Scaffold(
                body: NutritionPage(
                  key: ValueKey('nutrition_pinned_${theme.brightness}'),
                  repository: foodRepository,
                  mealRepository: meals,
                  nutritionGoalsRepository: goals,
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);
          expect(
            find.byKey(const Key('nutrition_section_switcher_divider')),
            findsNothing,
          );
          await tester.drag(
            find.byType(ListView).hitTestable().first,
            const Offset(0, -240),
          );
          await _pumpSettleSafe(tester);
          expect(
            find.byKey(const Key('nutrition_section_switcher_divider')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          await tester.binding.setSurfaceSize(const Size(320, 800));

          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 2.0,
              child: Scaffold(
                body: DailyMealsPage(
                  repository: meals,
                  foodRepository: foodRepository,
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);
          expect(find.text('Naan'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 2.0,
              child: FoodDetailPage(
                foodId: food.id,
                repository: foodRepository,
                date: _today(),
                mealRepository: meals,
              ),
            ),
          );
          await _pumpSettleSafe(tester);
          expect(find.text(food.englishName), findsWidgets);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'CustomFoodFormPage, MealEntryFormPage, and NutritionGoalsPage apply semantic status surfaces in light and dark themes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final surfaces = theme.extension<AppSurfaceColors>()!;
          final semantic = theme.extension<AppSemanticColors>()!;

          // 1. CustomFoodFormPage unavailable surface uses raised surface token.
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 2.0,
              child: const CustomFoodFormPage(),
            ),
          );
          await tester.pumpAndSettle();
          final unavailableCard = tester.widget<AppCard>(find.byType(AppCard));
          expect(unavailableCard.color, surfaces.raised);
          expect(tester.takeException(), isNull);

          // 2. MealEntryFormPage uses semantic warning AppCard when editing an
          // entry whose original saved food is unavailable.
          final orphanEntry = _entry(
            99,
            MealType.dinner,
            calories: 320,
            protein: 18,
            carbs: 40,
            fat: 9,
            foodId: 'deleted-custom-food-id',
          );
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 1.5,
              child: MealEntryFormPage(
                date: _today(),
                repository: _FakeFoodRepository([_customFoodFixture()]),
                mealRepository: _FakeMeals(),
                existing: orphanEntry,
              ),
            ),
          );
          await tester.pumpAndSettle();
          final warningCard = tester.widget<AppCard>(
            find
                .ancestor(
                  of: find.textContaining(
                    'is no longer available in your food library',
                  ),
                  matching: find.byType(AppCard),
                )
                .first,
          );
          expect(warningCard.color, semantic.warningContainer);
          expect(tester.takeException(), isNull);

          // 3. NutritionGoalsPage retryable load error uses errorContainer icon
          // well inside a liveRegion, and conflict reload status confirmation
          // uses semantic successContainer inside a liveRegion.
          final failingGoals = _FakeGoals()..failLoad = true;
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 2.0,
              child: NutritionGoalsPage(
                key: ValueKey('nutrition_goals_error_${theme.brightness}'),
                repository: failingGoals,
              ),
            ),
          );
          await tester.pumpAndSettle();
          final statusCard = find.byKey(
            const Key('nutrition_goals_status_card'),
          );
          expect(statusCard, findsOneWidget);
          expect(
            find.ancestor(
              of: statusCard,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.liveRegion == true,
              ),
            ),
            findsWidgets,
          );
          final icon = tester.widget<Icon>(
            find.descendant(
              of: statusCard,
              matching: find.byIcon(Icons.cloud_off_outlined),
            ),
          );
          expect(icon.color, theme.colorScheme.onErrorContainer);
          expect(icon.size, AppIconSizes.standard);
          expect(tester.takeException(), isNull);

          // Conflict reload status banner uses semantic successContainer.
          final conflictGoals = _FakeGoals()
            ..saved = _goal(calories: 2000, protein: 120)
            ..saveFailure = NutritionGoalsFailureKind.conflict;
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: 1.5,
              child: NutritionGoalsPage(
                key: ValueKey('nutrition_goals_conflict_${theme.brightness}'),
                repository: conflictGoals,
              ),
            ),
          );
          await tester.pumpAndSettle();
          await _enterTextVisible(
            tester,
            find.byKey(const Key('nutrition_goals_calories_field')),
            '2100',
          );
          final saveButton = find.byKey(
            const Key('nutrition_goals_save_button'),
          );
          await _tapVisible(tester, saveButton);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('nutrition_goals_error_banner')),
            findsOneWidget,
          );
          final reloadButton = find.byKey(
            const Key('nutrition_goals_reload_button'),
          );
          expect(reloadButton, findsOneWidget);

          conflictGoals
            ..saveFailure = null
            ..saved = _goal(calories: 2200, protein: 130);
          await _tapVisible(tester, reloadButton);
          await tester.pumpAndSettle();

          final successBanner = find.byKey(
            const Key('nutrition_goals_status_banner'),
          );
          await _ensureVisibleVertical(tester, successBanner);
          expect(successBanner, findsOneWidget);
          expect(
            find.ancestor(
              of: successBanner,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.liveRegion == true,
              ),
            ),
            findsOneWidget,
          );
          final successBox = tester.widget<DecoratedBox>(
            find
                .descendant(
                  of: successBanner,
                  matching: find.byType(DecoratedBox),
                )
                .first,
          );
          expect(
            (successBox.decoration as BoxDecoration).color,
            semantic.successContainer,
          );
          final successIcon = tester.widget<Icon>(
            find.descendant(
              of: successBanner,
              matching: find.byIcon(Icons.check_circle_outline),
            ),
          );
          expect(successIcon.color, semantic.onSuccessContainer);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  testWidgets(
    'DailyNutritionDashboardPage calorie hero pairs brand icon well with semantic Met badge and neutral over-target label at 320px 2.0x in light and dark themes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final today = _today();
      final meals = _FakeMeals()
        ..entries = [
          _entry(
            1,
            MealType.lunch,
            calories: 2400,
            protein: 130,
            carbs: 260,
            fat: 75,
            date: today,
          ),
        ];
      final goals = _FakeGoals()
        ..saved = _goal(calories: 2000, protein: 120, carbs: 240, fat: 70);

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final brand = theme.extension<AppBrandColors>()!;
        final semantic = theme.extension<AppSemanticColors>()!;

        await tester.pumpWidget(
          _wrap(
            theme: theme,
            textScale: 2.0,
            child: Scaffold(
              body: DailyNutritionDashboardPage(
                key: ValueKey('nutrition_hero_brand_${theme.brightness}'),
                date: today,
                onDateChanged: (_) {},
                mealRepository: meals,
                goalsRepository: goals,
                onViewMeals: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final heroFinder = find.byKey(const ValueKey('nutrition_calorie_hero'));
        expect(heroFinder, findsOneWidget);
        final heroSurface = tester.widget<FeatureSurface>(heroFinder);
        expect(heroSurface.accentColor, theme.colorScheme.primary);

        final iconWell = find.byKey(
          const ValueKey('nutrition_calorie_hero_icon_well'),
        );
        expect(iconWell, findsOneWidget);
        final wellBox = tester.widget<DecoratedBox>(
          find.descendant(of: iconWell, matching: find.byType(DecoratedBox)),
        );
        final wellDecoration = wellBox.decoration as BoxDecoration;
        expect(wellDecoration.color, brand.surface);

        final wellIcon = tester.widget<Icon>(
          find.descendant(
            of: iconWell,
            matching: find.byIcon(Icons.local_fire_department_rounded),
          ),
        );
        expect(wellIcon.color, brand.electricLime);

        final badge = find.byKey(
          const ValueKey('nutrition_calorie_goal_badge'),
        );
        await tester.ensureVisible(badge);
        await tester.pumpAndSettle();
        final badgeBox = tester.widget<DecoratedBox>(
          find.descendant(of: badge, matching: find.byType(DecoratedBox)).first,
        );
        expect(
          (badgeBox.decoration as BoxDecoration).color,
          semantic.successContainer,
        );
        expect(
          find.descendant(of: heroFinder, matching: find.text('Met')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: heroFinder,
            matching: find.text('400 kcal over target'),
          ),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );
}

Widget _wrap({
  required ThemeData theme,
  required Widget child,
  double textScale = 1.0,
}) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: MaterialApp(
    theme: theme,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner!,
    ),
    home: child,
  ),
);

Color? _panelDecorationColor(WidgetTester tester, Finder descendant) {
  final containers = tester
      .widgetList<Container>(
        find.ancestor(of: descendant, matching: find.byType(Container)),
      )
      .where((c) => c.decoration is BoxDecoration)
      .toList();
  expect(containers, isNotEmpty);
  return (containers.first.decoration! as BoxDecoration).color;
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

NutritionGoals _goal({
  double? calories,
  double? protein,
  double? carbs,
  double? fat,
}) {
  final now = DateTime.now().toUtc();
  return NutritionGoals(
    userId: _owner,
    dailyCaloriesKcal: calories,
    dailyProteinG: protein,
    dailyCarbohydratesG: carbs,
    dailyFatG: fat,
    createdAt: now,
    updatedAt: now,
  );
}

MealEntry _entry(
  int index,
  MealType type, {
  required double calories,
  required double protein,
  required double carbs,
  required double fat,
  DateTime? date,
  String foodId = 'naan-plain',
}) {
  final now = DateTime.now().toUtc();
  return MealEntry(
    id: '123e4567-e89b-42d3-a456-${(index + 16).toString().padLeft(12, '0')}',
    ownerUserId: _owner,
    foodId: foodId,
    foodName: 'Naan',
    mealType: type,
    calendarDate: date ?? _today(),
    quantityGrams: 100,
    nutrition: FoodNutrition(
      caloriesKcal: calories,
      proteinG: protein,
      carbohydratesG: carbs,
      fatG: fat,
    ),
    createdAt: now,
    updatedAt: now,
  );
}

FoodItem _customFoodFixture() {
  final timestamp = DateTime.utc(2026, 12, 18);
  return FoodItem(
    id: '123e4567-e89b-42d3-a456-426614174010',
    englishName: 'Banana',
    category: FoodCategory.fruits,
    description: 'User-entered banana fixture.',
    nutrition: FoodNutrition(
      caloriesKcal: 89,
      proteinG: 1.1,
      carbohydratesG: 22.8,
      fatG: 0.3,
      fiberG: 2.6,
      sugarG: 12.2,
    ),
    servings: [FoodServing(id: 'medium', label: '1 medium', weightGrams: 118)],
    isBuiltIn: false,
    ownerUserId: _owner,
    aliases: const ['kela'],
    provenance: FoodProvenance(
      sourceName: 'User provided',
      sourceReference: 'Custom food entry',
      quality: FoodDataQuality.userProvided,
      notes: 'Synthetic test fixture.',
    ),
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}

class _FakeFoodRepository implements FoodRepository {
  _FakeFoodRepository(this._foods);
  final List<FoodItem> _foods;

  @override
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  }) async {
    final page = _foods.skip(offset).take(limit).toList();
    return FoodPage(foods: page, totalCount: _foods.length, offset: offset);
  }

  @override
  Future<FoodItem?> getById(String id) async =>
      _foods.where((food) => food.id == id).firstOrNull;
}

class _FakeMeals implements MealRepository {
  List<MealEntry> entries = const [];
  bool failListForDate = false;
  bool failListHistory = false;

  @override
  String? get currentUserId => _owner;

  @override
  Future<MealRepositoryResult<MealEntry>> add(MealEntryDraft draft) async =>
      throw UnimplementedError();

  @override
  Future<MealRepositoryResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async => const MealRepositorySuccess(null);

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listForDate(
    DateTime date, {
    MealType? mealType,
    int limit = 100,
  }) async {
    if (failListForDate) {
      return const MealRepositoryFailure(MealRepositoryFailureKind.unavailable);
    }
    return MealRepositorySuccess(
      entries
          .where((e) => mealType == null || e.mealType == mealType)
          .take(limit)
          .toList(),
    );
  }

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async {
    if (failListHistory) {
      return const MealRepositoryFailure(MealRepositoryFailureKind.unavailable);
    }
    return MealRepositorySuccess(entries.take(limit).toList());
  }

  @override
  Future<MealRepositoryResult<MealEntry>> update(
    String id,
    MealEntryDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async => throw UnimplementedError();
}

class _FakeGoals implements NutritionGoalsRepository {
  NutritionGoals? saved;
  bool failLoad = false;
  NutritionGoalsFailureKind? saveFailure;

  @override
  String? get currentUserId => _owner;

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async {
    if (failLoad) {
      return const NutritionGoalsFailure(NutritionGoalsFailureKind.unavailable);
    }
    return NutritionGoalsSuccess(saved);
  }

  @override
  Future<NutritionGoalsResult<NutritionGoals>> save(
    NutritionGoalsDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async {
    if (saveFailure case final kind?) {
      return NutritionGoalsFailure(kind);
    }
    saved = _goal(
      calories: draft.dailyCaloriesKcal,
      protein: draft.dailyProteinG,
      carbs: draft.dailyCarbohydratesG,
      fat: draft.dailyFatG,
    );
    return NutritionGoalsSuccess(saved!);
  }
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _ensureVisibleVertical(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  if (finder.evaluate().isEmpty) {
    final verticalScrollables = find
        .byWidgetPredicate(
          (widget) => widget is Scrollable && widget.axis == Axis.vertical,
        )
        .hitTestable();
    if (verticalScrollables.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: verticalScrollables.last,
      );
    }
  }
  expect(finder, findsOneWidget);
  final targetElement = tester.element(finder);
  final targetObject = targetElement.renderObject;
  if (targetObject != null) {
    var revealObject = targetObject;
    targetElement.visitAncestorElements((ancestor) {
      if (ancestor is StatefulElement && ancestor.state is ScrollableState) {
        final scrollableState = ancestor.state as ScrollableState;
        if (scrollableState.widget.axis == Axis.vertical) {
          scrollableState.position.ensureVisible(
            revealObject,
            alignment: 0.5,
            duration: Duration.zero,
          );
          final scrollableObject = ancestor.renderObject;
          if (scrollableObject != null) {
            revealObject = scrollableObject;
          }
        }
      }
      return true;
    });
  }
  await tester.pumpAndSettle();
  expect(finder, findsOneWidget);
}

Future<void> _enterTextVisible(
  WidgetTester tester,
  Finder field,
  String text,
) async {
  await _ensureVisibleVertical(tester, field);
  expect(field.hitTestable(), findsOneWidget);
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await _ensureVisibleVertical(tester, finder);
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
}
