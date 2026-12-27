import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_page.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/presentation/daily_meals_page.dart';
import 'package:fittrack/features/nutrition/presentation/daily_nutrition_dashboard_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/shared/widgets/feature_surface.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';
import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

AmbientTickerController _controllerOf(WidgetTester tester, Key backdropKey) =>
    AmbientMotionScope.maybeControllerOf(
      tester.element(find.byKey(backdropKey)),
    )!;

MealEntry _mealEntry({
  required int index,
  required MealType type,
  required double calories,
  double protein = 25,
  double carbs = 45,
  double fat = 10,
  DateTime? date,
}) {
  final now = DateTime.now().toUtc();
  return MealEntry(
    id: '123e4567-e89b-42d3-a456-${(index + 1).toString().padLeft(12, '0')}',
    ownerUserId: _owner,
    foodId: 'mango-chaunsa',
    foodName: 'Mango',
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

NutritionGoals _goal({double? calories = 2000}) {
  final now = DateTime.now().toUtc();
  return NutritionGoals(
    userId: _owner,
    dailyCaloriesKcal: calories,
    dailyProteinG: 140,
    dailyCarbohydratesG: 220,
    dailyFatG: 65,
    createdAt: now,
    updatedAt: now,
  );
}

class _FakeMealRepo implements MealRepository {
  _FakeMealRepo({this.entries = const []});
  List<MealEntry> entries;

  @override
  String? get currentUserId => _owner;

  @override
  Future<MealRepositoryResult<MealEntry>> add(MealEntryDraft draft) async =>
      const MealRepositoryFailure(MealRepositoryFailureKind.unexpected);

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
    final matching = entries
        .where((e) => mealType == null || e.mealType == mealType)
        .take(limit)
        .toList();
    return MealRepositorySuccess(matching);
  }

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async {
    final matching = entries
        .where((e) => mealType == null || e.mealType == mealType)
        .take(limit)
        .toList();
    return MealRepositorySuccess(matching);
  }

  @override
  Future<MealRepositoryResult<MealEntry>> update(
    String id,
    MealEntryDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async => const MealRepositoryFailure(MealRepositoryFailureKind.unexpected);
}

class _FakeGoalsRepo implements NutritionGoalsRepository {
  _FakeGoalsRepo({this.saved});
  NutritionGoals? saved;

  @override
  String? get currentUserId => _owner;

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async =>
      NutritionGoalsSuccess(saved);

  @override
  Future<NutritionGoalsResult<NutritionGoals>> save(
    NutritionGoalsDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async => const NutritionGoalsFailure(NutritionGoalsFailureKind.unexpected);
}

class _FakeFoodRepo implements FoodRepository {
  const _FakeFoodRepo();

  static final List<FoodItem> _foods = [
    FoodItem(
      id: '123e4567-e89b-42d3-a456-426614174101',
      englishName: 'Saved oatmeal',
      category: FoodCategory.rice,
      description: 'Custom breakfast oats.',
      nutrition: FoodNutrition(
        caloriesKcal: 150,
        proteinG: 5,
        carbohydratesG: 27,
        fatG: 3,
      ),
      servings: const [],
      isBuiltIn: false,
      ownerUserId: _owner,
      aliases: const ['oats'],
      provenance: FoodProvenance(
        sourceName: 'User provided',
        sourceReference: 'Custom food entry',
        quality: FoodDataQuality.userProvided,
        notes: 'Not independently verified.',
      ),
      createdAt: DateTime.utc(2026, 12, 18),
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
  ];

  @override
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  }) async {
    final term = query.trim().toLowerCase();
    final matching = _foods
        .where(
          (food) =>
              term.isEmpty ||
              food.englishName.toLowerCase().contains(term) ||
              food.aliases.any((alias) => alias.toLowerCase().contains(term)),
        )
        .toList();
    return FoodPage(
      foods: matching.skip(offset).take(limit).toList(),
      totalCount: matching.length,
      offset: offset,
    );
  }

  @override
  Future<FoodItem?> getById(String id) async =>
      _foods.where((food) => food.id == id).firstOrNull;
}

Widget _wrap({
  required Widget child,
  ThemeData? theme,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget body = child;
  if (motionConfig != null) {
    body = FitTrackMotionScope(config: motionConfig, child: body);
  }
  return MaterialApp(
    theme: theme ?? AppTheme.light,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner!,
    ),
    home: Scaffold(body: body),
  );
}

void main() {
  testWidgets(
    'overview hero renders Style E and Style C sharing one controller in light and dark themes with static macro tiles',
    (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final meals = _FakeMealRepo(
          entries: [_mealEntry(index: 1, type: MealType.lunch, calories: 1200)],
        );
        final goals = _FakeGoalsRepo(saved: _goal(calories: 2000));
        final brand = theme.extension<AppBrandColors>()!;

        await tester.pumpWidget(
          _wrap(
            theme: theme,
            child: DailyNutritionDashboardPage(
              key: ValueKey('overview_${theme.brightness}'),
              date: _today(),
              onDateChanged: (_) {},
              mealRepository: meals,
              goalsRepository: goals,
              onViewMeals: () {},
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final heroFinder = find.byKey(const ValueKey('nutrition_calorie_hero'));
        final heroSurface = tester.widget<FeatureSurface>(heroFinder);
        expect(heroSurface.accentColor, theme.colorScheme.primary);

        final backdropKey = const Key('nutrition_calorie_hero_motion_backdrop');
        final backdrop = tester.widget<FitTrackAmbientBackdrop>(
          find.byKey(backdropKey),
        );
        expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
        expect(backdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);

        expect(
          find.descendant(
            of: heroFinder,
            matching: find.byType(FitTrackAnimatedGradient),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: heroFinder,
            matching: find.byType(FitTrackFlowingLines),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: heroFinder,
            matching: find.byType(FitTrackHeartRateRings),
          ),
          findsNothing,
        );
        // Goal is not yet reached (1200 / 2000), so pulse accent is absent.
        expect(
          find.byKey(const ValueKey('nutrition_calorie_goal_pulse')),
          findsNothing,
        );

        final hostController = _controllerOf(tester, backdropKey);
        final gradient = tester.widget<FitTrackAnimatedGradient>(
          find.descendant(
            of: heroFinder,
            matching: find.byType(FitTrackAnimatedGradient),
          ),
        );
        final lines = tester.widget<FitTrackFlowingLines>(
          find.descendant(
            of: heroFinder,
            matching: find.byType(FitTrackFlowingLines),
          ),
        );
        expect(identical(gradient.progress, hostController.progress), isTrue);
        expect(identical(lines.progress, hostController.progress), isTrue);
        expect(hostController.isAnimating, isTrue);

        // Existing brand icon well and numeric readout remain intact.
        final iconWell = find.byKey(
          const ValueKey('nutrition_calorie_hero_icon_well'),
        );
        final wellBox = tester.widget<DecoratedBox>(
          find.descendant(of: iconWell, matching: find.byType(DecoratedBox)),
        );
        expect((wellBox.decoration as BoxDecoration).color, brand.surface);
        expect(find.text('1200 / 2000 kcal'), findsOneWidget);

        // Decorative layers block pointer interception and accessibility semantics.
        final ignorePointer = find.descendant(
          of: find.byKey(backdropKey),
          matching: find.ancestor(
            of: find.byType(FitTrackAnimatedGradient),
            matching: find.byType(IgnorePointer),
          ),
        );
        expect(ignorePointer, findsWidgets);
        final excludeSemantics = find.descendant(
          of: find.byKey(backdropKey),
          matching: find.ancestor(
            of: find.byType(FitTrackAnimatedGradient),
            matching: find.byType(ExcludeSemantics),
          ),
        );
        expect(excludeSemantics, findsWidgets);

        // Macro tiles stay static without ambient hosts.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('nutrition_macro_tile_protein')),
            matching: find.byType(AmbientMotionHost),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'overview calorie hero adds restrained Style A pulse sharing the hero controller only when daily goal is reached',
    (tester) async {
      final meals = _FakeMealRepo(
        entries: [_mealEntry(index: 1, type: MealType.dinner, calories: 2000)],
      );
      final goals = _FakeGoalsRepo(saved: _goal(calories: 2000));

      await tester.pumpWidget(
        _wrap(
          child: DailyNutritionDashboardPage(
            date: _today(),
            onDateChanged: (_) {},
            mealRepository: meals,
            goalsRepository: goals,
            onViewMeals: () {},
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      final backdropKey = const Key('nutrition_calorie_hero_motion_backdrop');
      final controller = _controllerOf(tester, backdropKey);
      final pulseFinder = find.byKey(
        const ValueKey('nutrition_calorie_goal_pulse'),
      );
      expect(pulseFinder, findsOneWidget);
      final pulse = tester.widget<FitTrackEnergyPulse>(pulseFinder);
      expect(identical(pulse.progress, controller.progress), isTrue);
      expect(find.text('Met'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nutrition_calorie_hero')),
          matching: find.byType(AmbientMotionHost),
        ),
        findsOneWidget,
      );

      // Excessive intake keeps status as Met with neutral over-target detail and suppresses celebratory pulse.
      final overTargetMeals = _FakeMealRepo(
        entries: [_mealEntry(index: 2, type: MealType.dinner, calories: 2400)],
      );
      await tester.pumpWidget(
        _wrap(
          child: DailyNutritionDashboardPage(
            key: const ValueKey('overview_over_target'),
            date: _today(),
            onDateChanged: (_) {},
            mealRepository: overTargetMeals,
            goalsRepository: goals,
            onViewMeals: () {},
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(pulseFinder, findsNothing);
      expect(find.text('Met'), findsOneWidget);
      expect(find.text('400 kcal over target'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    },
  );

  testWidgets(
    'NutritionPage applies Style E to Foods header and Style E + Style C to Meals summary while gating hidden IndexedStack sections',
    (tester) async {
      final meals = _FakeMealRepo(
        entries: [
          _mealEntry(index: 1, type: MealType.breakfast, calories: 450),
        ],
      );
      final goals = _FakeGoalsRepo(saved: _goal(calories: 2000));

      await tester.pumpWidget(
        _wrap(
          child: NutritionPage(
            repository: const _FakeFoodRepo(),
            mealRepository: meals,
            nutritionGoalsRepository: goals,
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      final overviewCtrl = _controllerOf(
        tester,
        const Key('nutrition_calorie_hero_motion_backdrop'),
      );
      expect(overviewCtrl.isAnimating, isTrue);

      // Switch to Foods tab: Overview pauses, Foods header animates with Style E only.
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await _pumpSettleSafe(tester);

      final foodsBackdropKey = const Key('food_library_header_motion_backdrop');
      final foodsBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(foodsBackdropKey),
      );
      expect(foodsBackdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(foodsBackdrop.secondaryStyle, isNull);
      final foodsCtrl = _controllerOf(tester, foodsBackdropKey);
      expect(overviewCtrl.isAnimating, isFalse);
      expect(foodsCtrl.isAnimating, isTrue);

      // Custom-only library omits source filter chips and keeps cards static.
      expect(find.byType(ChoiceChip), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(
            const Key('food_result_123e4567-e89b-42d3-a456-426614174101'),
          ),
          matching: find.byType(AmbientMotionHost),
        ),
        findsNothing,
      );

      // Switch to Meals tab: Foods pauses, Meals summary animates with Style E + Style C.
      await tester.tap(find.byKey(const Key('nutrition_section_meals')));
      await _pumpSettleSafe(tester);

      final mealsBackdropKey = const Key('daily_meals_summary_motion_backdrop');
      final mealsBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(mealsBackdropKey),
      );
      expect(mealsBackdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(mealsBackdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);
      final mealsCtrl = _controllerOf(tester, mealsBackdropKey);
      expect(overviewCtrl.isAnimating, isFalse);
      expect(foodsCtrl.isAnimating, isFalse);
      expect(mealsCtrl.isAnimating, isTrue);

      // Meal group cards remain static.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('daily_meals_group_breakfast')),
          matching: find.byType(AmbientMotionHost),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DailyMealsPage empty summary card also shares one controller with Style E and Style C',
    (tester) async {
      final meals = _FakeMealRepo(entries: const []);
      await tester.pumpWidget(
        _wrap(
          child: DailyMealsPage(
            date: _today(),
            repository: meals,
            foodRepository: const _FakeFoodRepo(),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      final backdropKey = const Key('daily_meals_summary_motion_backdrop');
      final ctrl = _controllerOf(tester, backdropKey);
      expect(ctrl.isAnimating, isTrue);
      expect(
        find.descendant(
          of: find.byKey(const Key('daily_meals_empty_card')),
          matching: find.byType(AmbientMotionHost),
        ),
        findsOneWidget,
      );
      expect(find.text('Nothing logged for this day'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'respects reduced motion, app lifecycle pause/resume, visible gate, and disposes cleanly',
    (tester) async {
      final meals = _FakeMealRepo(
        entries: [_mealEntry(index: 1, type: MealType.lunch, calories: 1500)],
      );
      final goals = _FakeGoalsRepo(saved: _goal(calories: 2000));

      // Reduced motion freezes ambient motion on static progress while preserving readouts.
      await tester.pumpWidget(
        _wrap(
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
          child: DailyNutritionDashboardPage(
            date: _today(),
            onDateChanged: (_) {},
            mealRepository: meals,
            goalsRepository: goals,
            onViewMeals: () {},
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      final backdropKey = const Key('nutrition_calorie_hero_motion_backdrop');
      final reducedCtrl = _controllerOf(tester, backdropKey);
      expect(reducedCtrl.isAnimating, isFalse);
      expect(
        reducedCtrl.progress.value,
        FitTrackMotion.reducedMotionStaticProgress,
      );
      expect(find.text('1500 / 2000 kcal'), findsOneWidget);

      // Visible gate pauses/resumes while preserving controller identity.
      await tester.pumpWidget(
        _wrap(
          child: DailyNutritionDashboardPage(
            visible: false,
            date: _today(),
            onDateChanged: (_) {},
            mealRepository: meals,
            goalsRepository: goals,
            onViewMeals: () {},
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      final ctrl = _controllerOf(tester, backdropKey);
      expect(ctrl.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrap(
          child: DailyNutritionDashboardPage(
            visible: true,
            date: _today(),
            onDateChanged: (_) {},
            mealRepository: meals,
            goalsRepository: goals,
            onViewMeals: () {},
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(identical(_controllerOf(tester, backdropKey), ctrl), isTrue);
      expect(ctrl.isAnimating, isTrue);

      // Lifecycle pause and resume.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(ctrl.isAnimating, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(ctrl.isAnimating, isTrue);

      // Clean disposal.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(ctrl.isDisposed, isTrue);
      expect(reducedCtrl.isDisposed, isTrue);
    },
  );

  testWidgets(
    'renders cleanly across 320px/2.0x text scale, 412px phone, and 720x1600 Chrome viewports',
    (tester) async {
      final viewports = <(Size, double)>[
        (const Size(320, 640), 2.0),
        (const Size(412, 915), 1.0),
        (const Size(720, 1600), 1.0),
      ];
      final meals = _FakeMealRepo(
        entries: [_mealEntry(index: 1, type: MealType.lunch, calories: 2000)],
      );
      final goals = _FakeGoalsRepo(saved: _goal(calories: 2000));

      for (final (size, scale) in viewports) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              textScale: scale,
              child: NutritionPage(
                key: ValueKey('nutrition_${size.width}_${theme.brightness}'),
                repository: const _FakeFoodRepo(),
                mealRepository: meals,
                nutritionGoalsRepository: goals,
              ),
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
