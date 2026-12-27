import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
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
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/presentation/food_detail_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/presentation/step_record_details_page.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_floating_particles.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';
import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';

import '../steps/support/fake_daily_steps_repository.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
const _customBananaId = '123e4567-e89b-42d3-a456-426614174010';
const _foodHeaderHostKey = Key('food_detail_header_motion_host');
const _foodHeaderBackdropKey = Key('food_detail_header_motion_backdrop');

FoodItem _customBanana() {
  final timestamp = DateTime.utc(2026, 12, 18);
  return FoodItem(
    id: _customBananaId,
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
    servings: [
      FoodServing(id: 'medium', label: '1 medium', weightGrams: 118),
    ],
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

class _FixtureFoodRepo implements FoodRepository {
  _FixtureFoodRepo(this._foods);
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

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

AmbientTickerController _controllerOf(WidgetTester tester, Key backdropKey) =>
    AmbientMotionScope.maybeControllerOf(
      tester.element(find.byKey(backdropKey)),
    )!;

Widget _wrapApp(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget wrapped = child;
  if (motionConfig != null) {
    wrapped = FitTrackMotionScope(config: motionConfig, child: wrapped);
  }
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner ?? const SizedBox.shrink(),
    ),
    home: wrapped,
  );
}

class _FakeMealRepo implements MealRepository {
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
  }) async => const MealRepositorySuccess([]);

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async => const MealRepositorySuccess([]);

  @override
  Future<MealRepositoryResult<MealEntry>> update(
    String id,
    MealEntryDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async => const MealRepositoryFailure(MealRepositoryFailureKind.unexpected);
}

class _FakeGoalsRepo implements NutritionGoalsRepository {
  @override
  String? get currentUserId => _owner;

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async =>
      const NutritionGoalsSuccess(null);

  @override
  Future<NutritionGoalsResult<NutritionGoals>> save(
    NutritionGoalsDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async => const NutritionGoalsFailure(NutritionGoalsFailureKind.unexpected);
}

void main() {
  testWidgets(
    'FoodDetailPage applies calm Style E gradient only on its introductory header and keeps serving selection, actions, and nutrition data static',
    (tester) async {
      final meals = _FakeMealRepo();
      final repository = _FixtureFoodRepo([_customBanana()]);
      await tester.pumpWidget(
        _wrapApp(
          FoodDetailPage(
            foodId: _customBananaId,
            repository: repository,
            mealRepository: meals,
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_foodHeaderHostKey), findsOneWidget);

      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_foodHeaderBackdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, isNull);
      expect(find.byType(FitTrackFlowingLines), findsNothing);
      expect(find.byType(FitTrackEnergyPulse), findsNothing);
      expect(find.byType(FitTrackFloatingParticles), findsNothing);
      expect(find.byType(FitTrackHeartRateRings), findsNothing);

      final controller = _controllerOf(tester, _foodHeaderBackdropKey);
      final gradient = tester.widget<FitTrackAnimatedGradient>(
        find.descendant(
          of: find.byKey(_foodHeaderBackdropKey),
          matching: find.byType(FitTrackAnimatedGradient),
        ),
      );
      expect(identical(gradient.progress, controller.progress), isTrue);
      expect(controller.isAnimating, isTrue);

      expect(
        find.descendant(
          of: find.byKey(_foodHeaderBackdropKey),
          matching: find.byType(IgnorePointer),
        ),
        findsAtLeastNWidgets(1),
      );
      expect(
        find.descendant(
          of: find.byKey(_foodHeaderBackdropKey),
          matching: find.byType(ExcludeSemantics),
        ),
        findsAtLeastNWidgets(1),
      );

      expect(
        find.descendant(
          of: find.byKey(_foodHeaderBackdropKey),
          matching: find.text('Banana'),
        ),
        findsOneWidget,
      );
      expect(find.text('User-provided'), findsOneWidget);
      expect(find.textContaining('Built-in'), findsNothing);

      for (final finder in [
        find.text('Log this food'),
        find.text('Serving size'),
        find.text('150 g'),
        find.text('Nutrition'),
        find.text('89.0 kcal'),
      ]) {
        expect(finder, findsOneWidget);
        expect(
          find.ancestor(
            of: finder,
            matching: find.byType(FitTrackAmbientBackdrop),
          ),
          findsNothing,
        );
      }

      // Serving interaction continues to update values without recreating the header controller.
      await tester.tap(find.text('150 g'));
      await _pumpSettleSafe(tester);
      expect(find.text('133.5 kcal'), findsOneWidget);
      expect(
        identical(_controllerOf(tester, _foodHeaderBackdropKey), controller),
        isTrue,
      );

      // Missing food state remains static.
      await tester.pumpWidget(
        _wrapApp(
          FoodDetailPage(
            foodId: 'missing-id',
            repository: repository,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('Food not found'), findsOneWidget);
      expect(find.byType(AmbientMotionHost), findsNothing);
    },
  );

  testWidgets(
    'FoodDetailPage respects reduced motion, visible gate, lifecycle, TickerMode, disposal, and responsive themes',
    (tester) async {
      final repository = _FixtureFoodRepo([_customBanana()]);
      await tester.pumpWidget(
        _wrapApp(
          FoodDetailPage(
            foodId: _customBananaId,
            repository: repository,
          ),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);
      final reduced = _controllerOf(tester, _foodHeaderBackdropKey);
      expect(reduced.isAnimating, isFalse);
      expect(reduced.value, FitTrackMotion.reducedMotionStaticProgress);

      const pageKey = ValueKey('live_food_detail');
      await tester.pumpWidget(
        _wrapApp(
          FoodDetailPage(
            key: pageKey,
            foodId: _customBananaId,
            repository: repository,
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      final controller = _controllerOf(tester, _foodHeaderBackdropKey);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          FoodDetailPage(
            key: pageKey,
            foodId: _customBananaId,
            repository: repository,
            visible: false,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(
        identical(_controllerOf(tester, _foodHeaderBackdropKey), controller),
        isTrue,
      );
      expect(controller.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrapApp(
          FoodDetailPage(
            key: pageKey,
            foodId: _customBananaId,
            repository: repository,
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Overlay')),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);

      navigator.pop();
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      expect(controller.isDisposed, isTrue);

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const viewports = [
        (size: Size(320, 640), scale: 2.0),
        (size: Size(412, 915), scale: 1.0),
        (size: Size(720, 1600), scale: 1.0),
      ];
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final vp in viewports) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = vp.size;
          await tester.pumpWidget(
            _wrapApp(
              FoodDetailPage(
                key: ValueKey('food_${mode.name}_${vp.size.width}'),
                foodId: _customBananaId,
                repository: repository,
              ),
              themeMode: mode,
              textScale: vp.scale,
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
          expect(find.byKey(_foodHeaderHostKey), findsOneWidget);
        }
      }
    },
  );

  testWidgets(
    'Sensitive and record-only form/detail pages remain completely static',
    (tester) async {
      await tester.pumpWidget(
        _wrapApp(NutritionGoalsPage(repository: _FakeGoalsRepo())),
      );
      await _pumpSettleSafe(tester);
      expect(
        find.byKey(const Key('nutrition_goals_form_content')),
        findsOneWidget,
      );
      expect(find.byType(AmbientMotionHost), findsNothing);
      expect(find.byType(FitTrackAmbientBackdrop), findsNothing);

      final stepsRepo = FakeDailyStepsRepository();
      final record = DailyStepRecord(
        id: '123e4567-e89b-42d3-a456-400000000001',
        ownerUserId: fakeStepsOwner,
        calendarDate: DateTime.utc(2026, 12, 18),
        stepCount: 8450,
        source: StepRecordingSource.manual,
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      await tester.pumpWidget(
        _wrapApp(StepRecordDetailsPage(repository: stepsRepo, record: record)),
      );
      await _pumpSettleSafe(tester);
      expect(
        find.byKey(const Key('step_record_details_count')),
        findsOneWidget,
      );
      expect(find.byType(AmbientMotionHost), findsNothing);
      expect(find.byType(FitTrackAmbientBackdrop), findsNothing);
    },
  );
}
