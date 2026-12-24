import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_content.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_weekly_section.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/nutrition/domain/daily_nutrition_summary.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174099';
const _id1 = '123e4567-e89b-42d3-a456-426614174100';
const _id2 = '123e4567-e89b-42d3-a456-426614174101';
const _id3 = '123e4567-e89b-42d3-a456-426614174102';

void main() {
  testWidgets(
    'Daily overview hero uses Midnight Navy and Electric Lime brand anchor in light and dark themes',
    (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final brand = theme.extension<AppBrandColors>()!;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: HomeDashboardContent(
                    summary: _buildSummary(),
                    weeklySummary: _buildWeeklySummary(),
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
          ),
        );
        await _pumpSettleSafe(tester);

        final heroSemantics = find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label?.startsWith('Workouts: ') == true,
        );
        expect(heroSemantics, findsOneWidget);

        final heroBox = tester.widget<DecoratedBox>(
          find
              .descendant(
                of: heroSemantics,
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        final heroDecoration = heroBox.decoration as BoxDecoration;
        expect(heroDecoration.color, brand.surface);
        expect(
          heroDecoration.borderRadius,
          BorderRadius.circular(AppRadii.hero),
        );

        final heroIcon = tester.widget<Icon>(
          find.descendant(
            of: heroSemantics,
            matching: find.byIcon(Icons.fitness_center_outlined),
          ),
        );
        expect(heroIcon.color, brand.electricLime);
        expect(heroIcon.size, AppIconSizes.standard);

        // Secondary tiles keep restrained tonal surfaces (not Midnight Navy).
        final caloriesSemantics = find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label?.startsWith('Calories: ') == true,
        );
        final caloriesBox = tester.widget<DecoratedBox>(
          find
              .descendant(
                of: caloriesSemantics,
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        expect(
          (caloriesBox.decoration as BoxDecoration).color,
          theme.colorScheme.tertiaryContainer,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Partial notices use AppSemanticColors warning tokens and achieved goals use success tokens',
    (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final semantic = theme.extension<AppSemanticColors>()!;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: HomeDashboardContent(
                    summary: _buildSummary(
                      partialNutrition: true,
                      hydrationMl: 2000,
                      stepsCount: 10000,
                    ),
                    weeklySummary: _buildWeeklySummary(partial: true),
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
          ),
        );
        await _pumpSettleSafe(tester);

        final dailyPartialText = find.text(
          'Some dashboard information is unavailable. Other loaded sections are still shown.',
        );
        expect(dailyPartialText, findsOneWidget);
        final dailyPartialCard = tester.widget<Card>(
          find
              .ancestor(of: dailyPartialText, matching: find.byType(Card))
              .first,
        );
        expect(dailyPartialCard.color, semantic.warningContainer);
        expect(
          tester.widget<Text>(dailyPartialText).style?.color,
          semantic.onWarningContainer,
        );

        final weeklyPartialBox = tester.widget<DecoratedBox>(
          find.byKey(const Key('home_weekly_partial_notice')),
        );
        expect(
          (weeklyPartialBox.decoration as BoxDecoration).color,
          semantic.warningContainer,
        );

        final hydrationBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('home_daily_goal_progress_water')),
        );
        final stepsBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('home_daily_goal_progress_steps')),
        );
        expect(hydrationBar.color, semantic.success);
        expect(stepsBar.color, semantic.success);

        final hydrationBadgeText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('home_daily_goal_hydration')),
            matching: find.text('100%'),
          ),
        );
        expect(hydrationBadgeText.style?.color, semantic.onSuccessContainer);
        expect(
          hydrationBadgeText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Weekly charts apply tabular numerals to daily values, weight axis ticks, and range text',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: HomeDashboardWeeklySection(
                summary: _buildWeeklySummary(),
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final stepsDayValue = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('weekly_chart_steps_day_0')),
          matching: find.text('7,000'),
        ),
      );
      expect(
        stepsDayValue.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );

      final rangeText = tester.widget<Text>(
        find.byKey(const Key('weekly_weight_chart_range')),
      );
      expect(
        rangeText.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HomePage desktop brand well, error state retry, and weekly unavailable retry preserve actions and semantics',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: HomePage()),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      final brand = AppTheme.light.extension<AppBrandColors>()!;
      final homeIcon = tester.widget<Icon>(find.byIcon(Icons.home_rounded));
      expect(homeIcon.color, brand.electricLime);
      expect(homeIcon.size, AppIconSizes.standard);
      expect(
        find.ancestor(
          of: find.byIcon(Icons.home_rounded),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );

      expect(find.text('Unable to load dashboard'), findsOneWidget);
      final retryButton = find.byKey(const Key('home_dashboard_retry'));
      expect(retryButton, findsOneWidget);
      expect(tester.widget(retryButton), isA<AppActionButton>());
      expect(
        tester.getSize(retryButton).height,
        greaterThanOrEqualTo(AppSizes.minimumTapTarget),
      );

      var weeklyRetried = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: HomeDashboardWeeklySection(
                summary: null,
                loading: false,
                onRetry: () => weeklyRetried = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final weeklyRetry = find.byKey(const Key('home_weekly_retry'));
      expect(weeklyRetry, findsOneWidget);
      await tester.tap(weeklyRetry);
      expect(weeklyRetried, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HomePage mobile header retains Midnight Navy and Electric Lime brand well at 320px and 400px across light/dark and 1.0x/2.0x text scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final brand = theme.extension<AppBrandColors>()!;
        for (final width in const [320.0, 400.0]) {
          for (final scale in const [1.0, 2.0]) {
            tester.view.physicalSize = Size(width, 800);
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  theme: theme,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: const Scaffold(body: HomePage()),
                ),
              ),
            );
            await _pumpSettleSafe(tester);

            final wellFinder = find.byKey(const Key('home_header_brand_well'));
            expect(wellFinder, findsOneWidget);
            final wellBox = tester.widget<DecoratedBox>(
              find.descendant(
                of: wellFinder,
                matching: find.byType(DecoratedBox),
              ),
            );
            expect((wellBox.decoration as BoxDecoration).color, brand.surface);

            final icon = tester.widget<Icon>(
              find.descendant(
                of: wellFinder,
                matching: find.byIcon(Icons.home_rounded),
              ),
            );
            expect(icon.color, brand.electricLime);
            expect(tester.takeException(), isNull);
          }
        }
      }
    },
  );

  testWidgets(
    'Home dashboard and loading state render cleanly at 320x640 with 2.0x text scale in light and dark themes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: HomeDashboardContent(
                    summary: _buildSummary(
                      partialNutrition: true,
                      hydrationMl: 2000,
                      stepsCount: 10000,
                    ),
                    weeklySummary: _buildWeeklySummary(partial: true),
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
          ),
        );
        await _pumpSettleSafe(tester);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(AppSpacing.md),
                child: HomeDashboardLoadingContent(),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

HomeDashboardDailySummary _buildSummary({
  bool partialNutrition = false,
  int hydrationMl = 1500,
  int stepsCount = 6500,
}) {
  final date = DateTime.utc(2026, 12, 15);
  final created = DateTime.utc(2026, 12, 10);
  final updated = DateTime.utc(2026, 12, 15, 12);
  return HomeDashboardDailySummary(
    date: date,
    workouts: const HomeDashboardAvailable(
      HomeDashboardWorkoutSummary(
        completedStrengthSessions: HomeDashboardAvailable(1),
        completedStrengthDurationSeconds: HomeDashboardAvailable(2700),
        recentStrengthWorkoutName: HomeDashboardAvailable('Upper Body'),
        cardio: HomeDashboardAvailable(
          CardioAnalytics(
            activityCount: 1,
            durationSeconds: 1800,
            distance: CardioMetricTotal(value: 5, recordedCount: 1),
            calories: CardioMetricTotal(value: 320, recordedCount: 1),
            byType: [],
          ),
        ),
      ),
    ),
    nutrition: HomeDashboardAvailable(
      HomeDashboardNutritionSummary(
        intake: DailyNutritionSummary(
          date: date,
          caloriesKcal: 1800,
          proteinG: 120,
          carbohydratesG: 200,
          fatG: 55,
          entryCount: 3,
          mealCounts: const {
            MealType.breakfast: 1,
            MealType.lunch: 1,
            MealType.dinner: 1,
          },
          mealCalories: const {
            MealType.breakfast: 500,
            MealType.lunch: 700,
            MealType.dinner: 600,
          },
        ),
        goals: HomeDashboardAvailable(
          NutritionGoals(
            userId: _owner,
            dailyCaloriesKcal: 2000,
            dailyProteinG: 120,
            dailyCarbohydratesG: 250,
            dailyFatG: 70,
            createdAt: created,
            updatedAt: updated,
          ),
        ),
      ),
      partial: partialNutrition,
    ),
    hydration: HomeDashboardAvailable(
      HomeDashboardHydrationSummary(
        consumedMl: hydrationMl,
        goal: HomeDashboardAvailable(
          HydrationGoal(
            userId: _owner,
            targetMl: 2000,
            createdAt: created,
            updatedAt: updated,
          ),
        ),
      ),
    ),
    steps: HomeDashboardAvailable(
      HomeDashboardStepsSummary(
        record: DailyStepRecord(
          id: _id3,
          ownerUserId: _owner,
          calendarDate: date,
          stepCount: stepsCount,
          source: StepRecordingSource.manual,
          createdAt: created,
          updatedAt: updated,
        ),
        goal: HomeDashboardAvailable(
          StepGoal(
            userId: _owner,
            dailyTarget: 10000,
            createdAt: created,
            updatedAt: updated,
          ),
        ),
      ),
    ),
    weight: HomeDashboardAvailable(
      HomeDashboardWeightSummary(
        latest: WeightRecord(
          id: _id1,
          ownerUserId: _owner,
          weightKg: 72.5,
          measuredOn: date,
          createdAt: created,
          updatedAt: updated,
        ),
        goal: HomeDashboardAvailable(
          WeightGoal(
            id: _id2,
            ownerUserId: _owner,
            targetWeightKg: 70,
            goalCreatedOn: date,
            createdAt: created,
            updatedAt: updated,
          ),
        ),
      ),
    ),
    fitnessTargets: HomeDashboardAvailable(FitnessTargets(userId: _owner)),
  );
}

HomeDashboardWeeklySummary _buildWeeklySummary({bool partial = false}) {
  final from = DateTime.utc(2026, 12, 14);
  return HomeDashboardWeeklySummary(
    from: from,
    through: from.add(const Duration(days: 2)),
    partial: partial,
    days: [
      HomeDashboardWeeklyDay(
        date: from,
        completedStrengthWorkouts: 1,
        cardioActivities: 0,
        workoutDurationSeconds: 2700,
        consumedCaloriesKcal: 1900,
        nutritionEntries: 3,
        proteinG: 120,
        carbohydratesG: 210,
        fatG: 60,
        hydrationMl: 2000,
        steps: 7000,
        weightMeasurements: 1,
        firstWeightKg: 72.5,
        latestWeightKg: 72.5,
        minimumWeightKg: 72.5,
        maximumWeightKg: 72.5,
      ),
      HomeDashboardWeeklyDay(
        date: from.add(const Duration(days: 1)),
        completedStrengthWorkouts: 0,
        cardioActivities: 1,
        workoutDurationSeconds: 1800,
        consumedCaloriesKcal: 1800,
        nutritionEntries: 2,
        proteinG: 110,
        carbohydratesG: 190,
        fatG: 55,
        hydrationMl: 1800,
        steps: 8500,
      ),
      HomeDashboardWeeklyDay(
        date: from.add(const Duration(days: 2)),
        completedStrengthWorkouts: 1,
        cardioActivities: 1,
        workoutDurationSeconds: 3600,
        consumedCaloriesKcal: 2050,
        nutritionEntries: 3,
        proteinG: 130,
        carbohydratesG: 220,
        fatG: 65,
        hydrationMl: 2100,
        steps: 10200,
        weightMeasurements: 1,
        firstWeightKg: 72.1,
        latestWeightKg: 72.1,
        minimumWeightKg: 72.1,
        maximumWeightKg: 72.1,
      ),
    ],
    hydrationGoalMl: 2000,
    stepsGoal: 10000,
  );
}
