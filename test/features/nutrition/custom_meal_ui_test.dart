import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/domain/custom_food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_page.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/presentation/custom_food_form_page.dart';
import 'package:fittrack/features/nutrition/presentation/daily_meals_page.dart'
    as daily_meals;
import 'package:fittrack/features/nutrition/presentation/daily_nutrition_dashboard_page.dart';
import 'package:fittrack/features/nutrition/presentation/meal_entry_form_page.dart';
import 'package:fittrack/features/nutrition/presentation/food_detail_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_surface_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/domain/food_serving.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/app_loading_indicator.dart';
import 'package:fittrack/shared/widgets/section_header.dart';

void main() {
  testWidgets(
    'custom food form requires explicit core values and saves zeroes',
    (tester) async {
      final repository = _FakeCustomFoods();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await _enterForm(tester, 'Food name *', 'My food');
      await _enterForm(tester, 'Calories (kcal) *', '0');
      await _enterForm(tester, 'Protein (g) *', '0');
      await _enterForm(tester, 'Carbohydrates (g) *', '0');
      await _enterForm(tester, 'Fat (g) *', '0');
      await tester.scrollUntilVisible(
        find.text('Save food'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save food'));
      await tester.pumpAndSettle();
      expect(repository.created, hasLength(1));
      expect(repository.created.single.nutrition!.caloriesKcal, 0);
      expect(
        repository.created.single.provenance.quality,
        FoodDataQuality.userProvided,
      );
    },
  );

  testWidgets('custom food form stays usable at 320 px with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: CustomFoodFormPage(repository: _FakeCustomFoods()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Food name *'), findsOneWidget);
    expect(find.text('Category *'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('meal form previews scaled values and saves selected meal type', (
    tester,
  ) async {
    final repository = _FakeMeals();
    final food = _sampleBanana;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: MealEntryFormPage(
          date: DateTime.now(),
          repository: const _SampleFoodsRepository(),
          mealRepository: repository,
          initialFood: food,
          initialMealType: MealType.dinner,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    for (final source in ['All Foods', 'Fruits', 'Custom Foods']) {
      expect(find.text(source), findsNothing);
    }
    expect(find.text('Built-in fruit'), findsNothing);
    expect(find.text('Custom'), findsNothing);
    expect(
      find.text('Search and select a saved food to add to this meal.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Search foods'))
          .decoration
          ?.hintText,
      'Enter a food name or alias',
    );
    expect(
      find.descendant(
        of: find.byKey(Key('meal_entry_food_${food.id}')),
        matching: find.text('Fruits · Per 100 g'),
      ),
      findsOneWidget,
    );
    expect(find.text('All categories'), findsNothing);
    expect(find.text('Breads'), findsNothing);
    final quantityField = find.widgetWithText(
      TextField,
      'Consumed quantity (g)',
    );
    await tester.scrollUntilVisible(
      quantityField,
      250,
      scrollable: _verticalScrollable(),
    );
    await tester.ensureVisible(quantityField);
    await tester.pumpAndSettle();
    await tester.enterText(quantityField, '50');
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('44.5 kcal'),
      250,
      scrollable: _verticalScrollable(),
    );
    expect(find.textContaining('44.5 kcal'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Save meal'),
      250,
      scrollable: _verticalScrollable(),
    );
    await tester.ensureVisible(find.text('Save meal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save meal'));
    await tester.pumpAndSettle();
    expect(repository.entries.single.quantityGrams, 50);
    expect(repository.entries.single.mealType, MealType.dinner);
  });

  testWidgets('food with missing core values cannot be logged', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MealEntryFormPage(
          date: DateTime.now(),
          repository: const _SampleFoodsRepository(),
          mealRepository: _FakeMeals(),
          initialFood: FoodItem(
            id: 'legacy-unavailable',
            englishName: 'Unavailable legacy food',
            category: FoodCategory.fruits,
            description: 'Legacy item with missing nutrient values.',
            nutrition: null,
            servings: const [],
            isBuiltIn: true,
            aliases: const [],
            provenance: FoodProvenance(
              sourceName: 'Values unavailable',
              sourceReference: 'No source supplied',
              quality: FoodDataQuality.unavailable,
              notes: 'Nutrition was not reported.',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Save meal'),
      250,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.ensureVisible(find.text('Save meal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save meal'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('does not have all required nutrition'),
      findsOneWidget,
    );
  });

  testWidgets(
    'food detail carries the selected historical date into meal logging',
    (tester) async {
      final meals = _FakeMeals();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: FoodDetailPage(
              foodId: _sampleBanana.id,
              repository: const _SampleFoodsRepository(),
              date: DateTime(2026, 12, 3, 18),
              mealRepository: meals,
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Log this food'));
      await _pumpSettleSafe(tester);
      final displayedDate = MaterialLocalizations.of(
        tester.element(find.byType(MealEntryFormPage)),
      ).formatMediumDate(DateTime(2026, 12, 3));
      expect(find.text('Meal date · $displayedDate'), findsOneWidget);
    },
  );

  testWidgets(
    'Nutrition selected date travels through Foods and details to logging',
    (tester) async {
      final meals = _FakeMeals();
      final selectedDate = stepsCalendarDate(
        DateTime.now().subtract(const Duration(days: 1)),
      );
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: NutritionPage(
              repository: const _SampleFoodsRepository(),
              mealRepository: meals,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Foods'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Banana'),
        200,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(find.text('Banana'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Banana'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log this food'));
      await tester.pumpAndSettle();
      final displayedDate = MaterialLocalizations.of(
        tester.element(find.byType(MealEntryFormPage)),
      ).formatMediumDate(selectedDate);
      expect(find.text('Meal date · $displayedDate'), findsOneWidget);
    },
  );

  testWidgets('editing available food retains the immutable meal snapshot', (
    tester,
  ) async {
    final repository = _FakeMeals()..entries.add(_savedEntry());
    await tester.pumpWidget(
      MaterialApp(
        home: MealEntryFormPage(
          date: DateTime(2026, 12, 1),
          repository: const _SampleFoodsRepository(),
          mealRepository: repository,
          existing: repository.entries.single,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Editing Saved meal name'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Save changes'),
      250,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.ensureVisible(find.text('Save changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final saved = repository.entries.single;
    expect(saved.foodId, 'banana');
    expect(saved.foodName, 'Saved meal name');
    expect(saved.nutrition.caloriesKcal, 70);
    expect(saved.nutrition.proteinG, 0.9);
  });

  testWidgets('unavailable original food remains unchanged unless replaced', (
    tester,
  ) async {
    final repository = _FakeMeals()
      ..entries.add(_savedEntry(foodId: 'legacy-food'));
    await tester.pumpWidget(
      MaterialApp(
        home: MealEntryFormPage(
          date: DateTime(2026, 12, 1),
          repository: _UnavailableOriginalFoodRepository(),
          mealRepository: repository,
          existing: repository.entries.single,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('no longer available in your food library'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Save changes'),
      250,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.ensureVisible(find.text('Save changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final saved = repository.entries.single;
    expect(saved.foodId, 'legacy-food');
    expect(saved.foodName, 'Saved meal name');
    expect(saved.nutrition.caloriesKcal, 70);
  });

  testWidgets(
    'original-food lookup failure is not mislabeled as a missing item',
    (tester) async {
      final repository = _FakeMeals()
        ..entries.add(_savedEntry(foodId: 'legacy-food'));
      await tester.pumpWidget(
        MaterialApp(
          home: MealEntryFormPage(
            date: DateTime(2026, 12, 1),
            repository: _FailingOriginalFoodRepository(),
            mealRepository: repository,
            existing: repository.entries.single,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be checked'), findsOneWidget);
      expect(
        find.textContaining('no longer available in your food library'),
        findsNothing,
      );
      expect(repository.entries.single.foodName, 'Saved meal name');
    },
  );

  testWidgets(
    'editing meal entry preserves fractional grams and guards extreme preview weights',
    (tester) async {
      final now = DateTime.utc(2026, 12, 1, 12);
      final fractionalEntry = MealEntry(
        id: '123e4567-e89b-42d3-a456-426614174088',
        ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        foodId: 'legacy-food',
        foodName: 'Spice blend',
        mealType: MealType.lunch,
        calendarDate: DateTime(2026, 12, 1),
        quantityGrams: 0.5,
        nutrition: FoodNutrition(
          caloriesKcal: 10,
          proteinG: 0.5,
          carbohydratesG: 1.5,
          fatG: 0.2,
        ),
        createdAt: now,
        updatedAt: now,
      );
      final repository = _FakeMeals()..entries.add(fractionalEntry);
      await tester.pumpWidget(
        MaterialApp(
          home: MealEntryFormPage(
            date: DateTime(2026, 12, 1),
            repository: _FailingOriginalFoodRepository(),
            mealRepository: repository,
            existing: fractionalEntry,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
      await tester.scrollUntilVisible(
        quantity,
        250,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(quantity);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(quantity).controller!.text, '0.5');

      // Entering an out-of-range weight must not throw inside build() and suppresses preview.
      await tester.enterText(quantity, '25000');
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('500000'), findsNothing);
    },
  );

  testWidgets(
    'daily meals shows fractional grams and opens editor when catalog lookup throws',
    (tester) async {
      final now = DateTime.utc(2026, 12, 3, 12);
      final fractionalEntry = MealEntry(
        id: '123e4567-e89b-42d3-a456-426614174089',
        ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        foodId: 'legacy-food',
        foodName: 'Sea salt',
        mealType: MealType.lunch,
        calendarDate: DateTime(2026, 12, 3),
        quantityGrams: 12.5,
        nutrition: FoodNutrition(
          caloriesKcal: 20,
          proteinG: 0,
          carbohydratesG: 0,
          fatG: 0,
        ),
        createdAt: now,
        updatedAt: now,
      );
      final meals = _FakeMeals()..entries.add(fractionalEntry);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: daily_meals.DailyMealsPage(
              repository: meals,
              foodRepository: _FailingOriginalFoodRepository(),
              date: DateTime(2026, 12, 3),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('12.5 g'), findsOneWidget);
      final editSeaSalt = find.bySemanticsLabel('Edit Sea salt');
      await tester.ensureVisible(editSeaSalt);
      await tester.pumpAndSettle();
      await tester.tap(editSeaSalt);
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryFormPage), findsOneWidget);
      expect(find.text('Editing Sea salt'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('meal form can select a food beyond the first 100 results', (
    tester,
  ) async {
    final meals = _FakeMeals();
    await tester.pumpWidget(
      MaterialApp(
        home: MealEntryFormPage(
          date: DateTime.now(),
          repository: _PagedFoodRepository(),
          mealRepository: meals,
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var page = 0; page < 3; page++) {
      await tester.scrollUntilVisible(
        find.text('Load more foods'),
        300,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Load more foods'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Load more foods'));
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(
      find.text('Custom food 104'),
      300,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.ensureVisible(find.text('Custom food 104'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom food 104'));
    await tester.pumpAndSettle();
    final saveMeal = find.widgetWithText(FilledButton, 'Save meal');
    await tester.scrollUntilVisible(
      saveMeal,
      300,
      scrollable: _verticalScrollable(),
    );
    await tester.ensureVisible(saveMeal);
    await tester.pumpAndSettle();
    await tester.tap(saveMeal);
    await tester.pumpAndSettle();
    expect(meals.entries.single.foodName, 'Custom food 104');
  });

  testWidgets(
    'daily meals groups entries and offers compact actions for empty meals',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _FakeMeals()
        ..entries.add(_entry(MealType.lunch, date: DateTime(2026, 12, 3)));
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: daily_meals.DailyMealsPage(
              repository: repository,
              foodRepository: const _SampleFoodsRepository(),
              date: DateTime(2026, 12, 3),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final displayedDate = MaterialLocalizations.of(
        tester.element(find.byType(daily_meals.DailyMealsPage)),
      ).formatMediumDate(DateTime(2026, 12, 3));
      expect(find.text(displayedDate), findsOneWidget);
      expect(find.text('Breakfast'), findsNWidgets(2));
      expect(find.text('Lunch'), findsNWidgets(2));
      expect(find.text('Dinner'), findsNWidgets(2));
      expect(find.text('Snacks'), findsNWidgets(2));
      expect(find.text('No foods logged for this meal.'), findsNWidgets(3));
      for (final meal in MealType.values) {
        expect(find.widgetWithText(FilledButton, meal.label), findsOneWidget);
      }
      final addBreakfast = find.widgetWithText(
        FilledButton,
        MealType.breakfast.label,
      );
      await tester.ensureVisible(addBreakfast);
      await tester.pumpAndSettle();
      await tester.tap(addBreakfast);
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryFormPage), findsOneWidget);
      final form = tester.widget<MealEntryFormPage>(
        find.byType(MealEntryFormPage),
      );
      expect(form.initialMealType, MealType.breakfast);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Banana (saved name)'));
      await tester.pumpAndSettle();
      expect(find.text('Banana (saved name)'), findsOneWidget);
      expect(find.text('1 meal entry'), findsOneWidget);
      expect(find.text('1 · 70 kcal'), findsOneWidget);
      final editBanana = find.bySemanticsLabel('Edit Banana (saved name)');
      final deleteBanana = find.bySemanticsLabel('Delete Banana (saved name)');
      expect(editBanana, findsOneWidget);
      await tester.ensureVisible(deleteBanana);
      await tester.pumpAndSettle();
      await tester.tap(deleteBanana);
      await tester.pumpAndSettle();
      expect(find.text('Delete meal entry?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(repository.deleteCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty day retains compact add actions for every meal type', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: daily_meals.DailyMealsPage(
            repository: _FakeMeals(),
            foodRepository: const _SampleFoodsRepository(),
            date: DateTime(2026, 12, 3),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nothing logged for this day'), findsOneWidget);
    expect(find.text('Choose a meal to start'), findsOneWidget);
    for (final meal in MealType.values) {
      expect(find.widgetWithText(FilledButton, meal.label), findsOneWidget);
    }
    expect(find.text('No foods logged for this meal.'), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('meal entries wrap at narrow width in both FitTrack themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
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
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: daily_meals.DailyMealsPage(
              repository: _FakeMeals()
                ..entries.add(
                  _entry(
                    MealType.dinner,
                    date: DateTime(2026, 12, 3),
                    foodName: 'A very long saved food name that should wrap across narrow screens',
                  ),
                ),
              foodRepository: const _SampleFoodsRepository(),
              date: DateTime(2026, 12, 3),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('very long saved food name'), findsOneWidget);
      expect(find.text('P 0.9 g'), findsOneWidget);
      expect(find.bySemanticsLabel('Protein 0.9 g'), findsOneWidget);
      expect(find.text('No foods logged for this meal.'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('failed meal save keeps the selected food and quantity', (
    tester,
  ) async {
    final meals = _FakeMeals()..failAdd = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MealEntryFormPage(
          date: DateTime(2026, 12, 3),
          repository: const _SampleFoodsRepository(),
          mealRepository: meals,
          initialFood: _sampleBanana,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
    await tester.scrollUntilVisible(
      quantity,
      250,
      scrollable: _verticalScrollable(),
    );
    await tester.ensureVisible(quantity);
    await tester.pumpAndSettle();
    await tester.enterText(quantity, '175');
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Save meal'),
      250,
      scrollable: _verticalScrollable(),
    );
    await tester.ensureVisible(find.text('Save meal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save meal'));
    await tester.pumpAndSettle();
    expect(find.textContaining('changes are still here'), findsOneWidget);
    final selectedFoodCard = find.ancestor(
      of: find.textContaining('Selected food ·'),
      matching: find.byType(AppCard),
    );
    expect(selectedFoodCard, findsOneWidget);
    expect(
      find.descendant(of: selectedFoodCard, matching: find.text('Banana')),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(quantity).controller!.text, '175');
  });

  testWidgets('meal retrieval failure stays distinct and retries', (
    tester,
  ) async {
    final meals = _FakeMeals()..failList = true;
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.dark,
          home: daily_meals.DailyMealsPage(
            repository: meals,
            foodRepository: const _SampleFoodsRepository(),
            date: DateTime(2026, 12, 3),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Meals are unavailable'), findsOneWidget);
    expect(find.text('Nothing logged for this day'), findsNothing);
    meals.failList = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing logged for this day'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'food detail carries selected serving weights into meal form and keeps them editable',
    (tester) async {
      final meals = _FakeMeals();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: _sampleBanana.id,
              repository: const _SampleFoodsRepository(),
              date: DateTime(2026, 12, 3),
              mealRepository: meals,
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('150 g'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Log this food'));
      await _pumpSettleSafe(tester);
      final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
      await tester.scrollUntilVisible(
        quantity,
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(quantity);
      await _pumpSettleSafe(tester);
      expect(tester.widget<TextField>(quantity).controller!.text, '150');
      await tester.enterText(quantity, '125');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await _pumpSettleSafe(tester);
      await tester.scrollUntilVisible(
        find.text('Save meal'),
        250,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(find.text('Save meal'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Save meal'));
      await tester.pumpAndSettle();
      expect(meals.entries.single.quantityGrams, 125);

      await tester.tap(
        find.descendant(
          of: find.byType(FoodDetailPage),
          matching: find.widgetWithText(ChoiceChip, '1 serving (118 g)'),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Log this food'));
      await _pumpSettleSafe(tester);
      await tester.scrollUntilVisible(
        quantity,
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(quantity);
      await _pumpSettleSafe(tester);
      expect(tester.widget<TextField>(quantity).controller!.text, '118');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'meal form defaults quantity to 100 g when no initial weight is given',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MealEntryFormPage(
            date: DateTime(2026, 12, 3),
            repository: const _SampleFoodsRepository(),
            mealRepository: _FakeMeals(),
            initialFood: _sampleBanana,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
      await tester.scrollUntilVisible(
        quantity,
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(quantity);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(quantity).controller!.text, '100');
    },
  );

  testWidgets(
    'logging from food detail shows confirmation and refreshes Overview and Meals without reloading catalog',
    (tester) async {
      final foods = _CountingFoodRepository();
      final meals = _FakeMeals();
      final selectedDate = stepsCalendarDate(
        DateTime.now().subtract(const Duration(days: 1)),
      );
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(repository: foods, mealRepository: meals),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.byTooltip('Previous day'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await _pumpSettleSafe(tester);
      final browseCallsBeforeLog = foods.browseCalls;

      await tester.scrollUntilVisible(
        find.text('Banana'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView).hitTestable().first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text('Banana'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Banana'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Log this food'));
      await _pumpSettleSafe(tester);
      // MealEntryFormPage loads its own food picker once on open.
      final browseCallsAfterPickerLoad = foods.browseCalls;
      expect(browseCallsAfterPickerLoad, browseCallsBeforeLog + 1);
      await tester.scrollUntilVisible(
        find.text('Save meal'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save meal'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Save meal'));
      await tester.pumpAndSettle();

      final displayedDate = MaterialLocalizations.of(
        tester.element(find.byType(FoodDetailPage)),
      ).formatMediumDate(selectedDate);
      expect(
        find.text('Logged Banana for Breakfast ($displayedDate).'),
        findsOneWidget,
      );
      // Saving the meal must not trigger a catalog reload in _FoodLibraryView.
      expect(foods.browseCalls, browseCallsAfterPickerLoad);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(foods.browseCalls, browseCallsAfterPickerLoad);

      await tester.tap(find.byKey(const Key('nutrition_section_overview')));
      await _pumpSettleSafe(tester);
      expect(
        find.descendant(
          of: find.byType(DailyNutritionDashboardPage),
          matching: find.text(displayedDate),
        ),
        findsOneWidget,
      );
      expect(find.text('No meals logged for this date'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nutrition_calories_value')),
          matching: find.text('89 kcal', findRichText: true),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('nutrition_section_meals')));
      await _pumpSettleSafe(tester);
      expect(
        find.descendant(
          of: find.byType(daily_meals.DailyMealsPage),
          matching: find.text('1 meal entry'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(daily_meals.DailyMealsPage),
          matching: find.text('89 kcal'),
        ),
        findsWidgets,
      );
      expect(find.text('Nothing logged for this day'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail delete shows busy guard and uses error theme styling',
    (tester) async {
      final repository = _DetailCustomRepository()
        ..pendingDelete = Completer<CustomFoodResult<void>>();
      bool? popResult;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      popResult = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => FoodDetailPage(
                            foodId: repository.food.id,
                            repository: repository,
                            mealRepository: _FakeMeals(),
                          ),
                        ),
                      );
                    },
                    child: const Text('Open detail'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open detail'));
      await _pumpSettleSafe(tester);

      await tester.tap(find.text('Delete'));
      await _pumpSettleSafe(tester);
      final deleteButtonFinder = find.widgetWithText(FilledButton, 'Delete');
      final colors = Theme.of(tester.element(deleteButtonFinder)).colorScheme;
      final deleteButton = tester.widget<FilledButton>(deleteButtonFinder);
      expect(
        deleteButton.style?.backgroundColor?.resolve(const {}),
        colors.error,
      );
      expect(
        deleteButton.style?.foregroundColor?.resolve(const {}),
        colors.onError,
      );

      await tester.tap(deleteButtonFinder);
      await tester.pump();
      expect(find.text('Deleting…'), findsOneWidget);
      expect(repository.deleteCalls, 1);
      final editButton = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Edit custom food'),
      );
      final deletingButton = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Deleting…'),
      );
      final logButtonFinder = find.widgetWithText(
        FilledButton,
        'Log this food',
      );
      final logButton = tester.widget<FilledButton>(logButtonFinder);
      expect(editButton.onPressed, isNull);
      expect(deletingButton.onPressed, isNull);
      expect(logButton.onPressed, isNull);

      await tester.tap(logButtonFinder, warnIfMissed: false);
      await tester.pump();
      expect(find.byType(MealEntryFormPage), findsNothing);

      repository.pendingDelete!.complete(const CustomFoodSuccess(null));
      await tester.pumpAndSettle();
      expect(find.byType(FoodDetailPage), findsNothing);
      expect(popResult, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail returns true only after a custom food edit and not on view-only back',
    (tester) async {
      final repository = _DetailCustomRepository();
      bool? lastResult = false;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      lastResult = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => FoodDetailPage(
                            foodId: repository.food.id,
                            repository: repository,
                          ),
                        ),
                      );
                    },
                    child: const Text('Open detail'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open detail'));
      await _pumpSettleSafe(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(lastResult, isNull);

      await tester.tap(find.text('Open detail'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Edit custom food'));
      await _pumpSettleSafe(tester);
      await _enterForm(tester, 'Food name *', 'Updated custom sample');
      // Release focus so caret-reveal cannot pull ListView back to the top.
      FocusManager.instance.primaryFocus?.unfocus();
      await _pumpSettleSafe(tester);
      final saveChanges = find.widgetWithText(FilledButton, 'Save changes');
      await tester.ensureVisible(saveChanges);
      await _pumpSettleSafe(tester);
      await tester.tap(saveChanges);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(lastResult, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'external refreshVersion decrement and local meal log never collide or drop refreshes',
    (tester) async {
      final foods = _CountingFoodRepository();
      final meals = _CountingMeals();
      final refreshVersion = ValueNotifier<int>(1);
      addTearDown(refreshVersion.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<int>(
          valueListenable: refreshVersion,
          builder: (context, version, _) => _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: NutritionPage(
                repository: foods,
                mealRepository: meals,
                refreshVersion: version,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Foods and record baseline counts.
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      final listCallsBefore = meals.listCalls;
      final browseCallsBefore = foods.browseCalls;

      // External refresh goes 1 -> 0 while local meal log increments locally.
      // With the old sum (widget.refreshVersion + _mealRefreshVersion),
      // 1 + 0 == 0 + 1 would collide and skip refreshing Overview & Meals.
      refreshVersion.value = 0;
      await tester.pumpAndSettle();
      final listCallsAfterExternal = meals.listCalls;
      expect(listCallsAfterExternal, greaterThan(listCallsBefore));
      final browseCallsAfterExternal = foods.browseCalls;
      expect(browseCallsAfterExternal, greaterThan(browseCallsBefore));

      await tester.scrollUntilVisible(
        find.text('Banana'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView).hitTestable().first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text('Banana'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Banana'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log this food'));
      await tester.pumpAndSettle();
      // MealEntryFormPage loads its own food picker once on open.
      final browseCallsAfterPickerLoad = foods.browseCalls;
      expect(browseCallsAfterPickerLoad, browseCallsAfterExternal + 1);
      await tester.scrollUntilVisible(
        find.text('Save meal'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save meal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save meal'));
      await tester.pumpAndSettle();

      expect(meals.listCalls, greaterThan(listCallsAfterExternal));
      // Saving the meal must not trigger a catalog reload in _FoodLibraryView.
      expect(foods.browseCalls, browseCallsAfterPickerLoad);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(foods.browseCalls, browseCallsAfterPickerLoad);
      await tester.tap(find.byKey(const Key('nutrition_section_overview')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nutrition_calories_value')),
          matching: find.text('89 kcal', findRichText: true),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('nutrition_section_meals')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(daily_meals.DailyMealsPage),
          matching: find.text('1 meal entry'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail constrains width, wraps chips, preserves fractional serving weights, and exposes headers',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _DetailCustomRepository()
        ..food = FoodItem(
          id: '123e4567-e89b-42d3-a456-426614174050',
          englishName: 'Fractional custom food',
          category: FoodCategory.ingredients,
          description: 'Has a 12.5 g serving.',
          nutrition: FoodNutrition(
            caloriesKcal: 200,
            proteinG: 10,
            carbohydratesG: 20,
            fatG: 5,
          ),
          servings: [
            FoodServing(
              id: 'serving-1',
              label: '1 spoon (12.5 g)',
              weightGrams: 12.5,
            ),
          ],
          isBuiltIn: false,
          ownerUserId: _DetailCustomRepository._owner,
          aliases: const [],
          provenance: FoodProvenance(
            sourceName: 'User provided',
            sourceReference: 'Custom food entry',
            quality: FoodDataQuality.userProvided,
            notes: 'Not independently verified.',
          ),
          createdAt: DateTime.utc(2026, 12, 18),
          updatedAt: DateTime.utc(2026, 12, 18),
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: repository.food.id,
              repository: repository,
            ),
          ),
        ),
      );
      expect(find.byType(AppLoadingIndicator), findsOneWidget);
      await _pumpSettleSafe(tester);

      final categoryChip = find.widgetWithText(
        Chip,
        FoodCategory.ingredients.label,
      );
      expect(tester.getRect(categoryChip).width, lessThan(400));
      expect(find.byType(SectionHeader), findsOneWidget);
      expect(find.text('Data source'), findsNothing);
      expect(find.text('Custom food entry'), findsNothing);

      await tester.tap(find.text('1 spoon (12.5 g)'));
      await _pumpSettleSafe(tester);
      expect(find.text('12.5 g serving'), findsOneWidget);
      expect(find.text('13 g serving'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom food form validates cross-field nutrients, serving rows, decimals, and preserves serving IDs',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _FakeCustomFoods();
      final existing = FoodItem(
        id: '123e4567-e89b-42d3-a456-426614174077',
        englishName: 'Granola',
        category: FoodCategory.ingredients,
        description: 'Existing food with servings.',
        nutrition: FoodNutrition(
          caloriesKcal: 400,
          proteinG: 10,
          carbohydratesG: 60,
          fatG: 12,
        ),
        servings: [
          FoodServing(id: 'serving-1', label: 'Small scoop', weightGrams: 30),
          FoodServing(id: 'serving-2', label: 'Large bowl', weightGrams: 80),
        ],
        isBuiltIn: false,
        ownerUserId: repository.authenticatedUserId,
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'User provided',
          sourceReference: 'Custom food entry',
          quality: FoodDataQuality.userProvided,
          notes: 'Not independently verified.',
        ),
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      FoodItem? savedFood;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(
            repository: repository,
            existing: existing,
            onSaved: (food) => savedFood = food,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Reading width constraint on wide desktop viewport.
      final firstCard = find.byType(Card).first;
      expect(
        tester.getRect(firstCard).width,
        lessThanOrEqualTo(AppSizes.pageContentReading + 0.5),
      );
      expect(find.byType(SectionHeader), findsNWidgets(3));

      // Single-decimal input formatter rejects multiple decimal separators.
      await _enterForm(tester, 'Fiber (g)', '12.3.4');
      await tester.pump();
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Fiber (g)'),
            )
            .controller!
            .text,
        isNot('12.3.4'),
      );

      // Cross-field inline validation.
      await _enterForm(tester, 'Fiber (g)', '70');
      await _enterForm(tester, 'Saturated fat (g)', '20');
      await tester.pump();
      expect(find.text('Fiber cannot exceed carbohydrates.'), findsOneWidget);
      expect(
        find.text('Saturated fat cannot exceed total fat.'),
        findsOneWidget,
      );

      // Fix cross-field values.
      await _enterForm(tester, 'Fiber (g)', '5');
      await _enterForm(tester, 'Saturated fat (g)', '2');

      // Remove first serving row and verify second row retains 'serving-2' id.
      final removeButtons = find.byTooltip('Remove serving 1');
      await tester.ensureVisible(removeButtons.first);
      await tester.pumpAndSettle();
      await tester.tap(removeButtons.first);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('serving_row_serving-2')),
        findsOneWidget,
      );

      // Inline serving-row validation when weight is cleared.
      final weightField = find.descendant(
        of: find.byKey(const ValueKey('serving_row_serving-2')),
        matching: find.widgetWithText(TextFormField, 'Weight (g)'),
      );
      await tester.ensureVisible(weightField);
      await tester.pumpAndSettle();
      await tester.enterText(weightField, '');
      await tester.pump();
      expect(find.text('Enter a weight in grams.'), findsOneWidget);

      await tester.enterText(weightField, '85.5');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save changes'),
        250,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(savedFood?.servings.single.id, 'serving-2');
      expect(savedFood?.servings.single.weightGrams, 85.5);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('custom food form renders unavailable state without repository', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: CustomFoodFormPage()));
    await tester.pumpAndSettle();
    expect(find.text('Custom foods are unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'food detail delete clears busy state when repository throws and allows retry',
    (tester) async {
      final repository = _DetailCustomRepository()..throwNextDelete = true;
      bool? popResult;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      popResult = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => FoodDetailPage(
                            foodId: repository.food.id,
                            repository: repository,
                            mealRepository: _FakeMeals(),
                          ),
                        ),
                      );
                    },
                    child: const Text('Open detail'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open detail'));
      await _pumpSettleSafe(tester);

      await tester.tap(find.text('Delete'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await _pumpSettleSafe(tester);

      expect(repository.deleteCalls, 1);
      expect(find.byType(FoodDetailPage), findsOneWidget);
      expect(find.text('Deleting…'), findsNothing);
      expect(
        find.text('Food could not be deleted. Refresh and try again.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Delete'))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Log this food'),
            )
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.text('Delete'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(repository.deleteCalls, 2);
      expect(find.byType(FoodDetailPage), findsNothing);
      expect(popResult, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom food form clears busy state when repository throws and allows retry',
    (tester) async {
      final repository = _FakeCustomFoods()..throwNextCreate = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await _enterForm(tester, 'Food name *', 'Throwing food');
      await _enterForm(tester, 'Calories (kcal) *', '120');
      await _enterForm(tester, 'Protein (g) *', '8');
      await _enterForm(tester, 'Carbohydrates (g) *', '12');
      await _enterForm(tester, 'Fat (g) *', '4');

      await tester.scrollUntilVisible(
        find.text('Save food'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save food'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Food could not be saved. Your entries are still here; try again.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save food'),
            )
            .onPressed,
        isNotNull,
      );

      await tester.ensureVisible(find.text('Save food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save food'));
      await tester.pumpAndSettle();
      expect(repository.created, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'meal form clears busy state when repository throws and allows retry',
    (tester) async {
      final meals = _FakeMeals()..throwNextAdd = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MealEntryFormPage(
            date: DateTime(2026, 12, 3),
            repository: const _SampleFoodsRepository(),
            mealRepository: meals,
            initialFood: _sampleBanana,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save meal'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save meal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save meal'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Meal could not be saved. Your changes are still here; try again.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save meal'),
            )
            .onPressed,
        isNotNull,
      );

      await tester.ensureVisible(find.text('Save meal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save meal'));
      await tester.pumpAndSettle();
      expect(meals.entries, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom food form safely removes a focused serving row without controller disposal errors',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _FakeCustomFoods();
      FoodItem? savedFood;
      final existing = FoodItem(
        id: '123e4567-e89b-42d3-a456-426614174081',
        englishName: 'Focus test granola',
        category: FoodCategory.ingredients,
        description: 'Tests focused serving removal.',
        nutrition: FoodNutrition(
          caloriesKcal: 350,
          proteinG: 9,
          carbohydratesG: 50,
          fatG: 10,
        ),
        servings: [
          FoodServing(id: 'serving-1', label: 'Small scoop', weightGrams: 30),
          FoodServing(id: 'serving-2', label: 'Large bowl', weightGrams: 80),
        ],
        isBuiltIn: false,
        ownerUserId: repository.authenticatedUserId,
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'User provided',
          sourceReference: 'Custom food entry',
          quality: FoodDataQuality.userProvided,
          notes: 'Not independently verified.',
        ),
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(
            repository: repository,
            existing: existing,
            onSaved: (food) => savedFood = food,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final row1 = find.byKey(const ValueKey('serving_row_serving-1'));
      final row1Weight = find.descendant(
        of: row1,
        matching: find.widgetWithText(TextFormField, 'Weight (g)'),
      );
      await tester.ensureVisible(row1Weight);
      await tester.pumpAndSettle();
      await tester.tap(row1Weight);
      await tester.pump();
      await tester.enterText(row1Weight, '32.5');
      await tester.pump();

      final removeRow1 = find.descendant(
        of: row1,
        matching: find.byTooltip('Remove serving 1'),
      );
      await tester.ensureVisible(removeRow1);
      await tester.pumpAndSettle();
      await tester.tap(removeRow1);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(row1, findsNothing);
      expect(
        find.byKey(const ValueKey('serving_row_serving-2')),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('Save changes'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(savedFood?.servings.single.id, 'serving-2');
      expect(savedFood?.servings.single.weightGrams, 80);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'meal form serving chip preserves fractional weights and rejects multiple decimals',
    (tester) async {
      final fractionalFood = FoodItem(
        id: '123e4567-e89b-42d3-a456-426614174082',
        englishName: 'Fractional spoon food',
        category: FoodCategory.ingredients,
        description: 'Tests fractional serving chips.',
        nutrition: FoodNutrition(
          caloriesKcal: 200,
          proteinG: 10,
          carbohydratesG: 20,
          fatG: 5,
        ),
        servings: [
          FoodServing(
            id: 'serving-1',
            label: '1 spoon (12.5 g)',
            weightGrams: 12.5,
          ),
          FoodServing(
            id: 'serving-2',
            label: '1 cup (100 g)',
            weightGrams: 100,
          ),
        ],
        isBuiltIn: false,
        ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'User provided',
          sourceReference: 'Custom food entry',
          quality: FoodDataQuality.userProvided,
          notes: 'Not independently verified.',
        ),
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MealEntryFormPage(
            date: DateTime(2026, 12, 3),
            repository: const _SampleFoodsRepository(),
            mealRepository: _FakeMeals(),
            initialFood: fractionalFood,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fractionalChip = find.widgetWithText(
        ActionChip,
        '1 spoon (12.5 g)',
      );
      await tester.scrollUntilVisible(
        fractionalChip,
        250,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(fractionalChip);
      await tester.pumpAndSettle();
      await tester.tap(fractionalChip);
      await tester.pumpAndSettle();

      final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
      expect(tester.widget<TextField>(quantity).controller!.text, '12.5');
      expect(find.text('Nutrition preview · 12.5 g'), findsOneWidget);

      final cupChip = find.widgetWithText(ActionChip, '1 cup (100 g)');
      await tester.ensureVisible(cupChip);
      await tester.pumpAndSettle();
      await tester.tap(cupChip);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(quantity).controller!.text, '100');
      expect(find.text('Nutrition preview · 100 g'), findsOneWidget);

      await tester.ensureVisible(quantity);
      await tester.pumpAndSettle();
      await tester.enterText(quantity, '12.3');
      await tester.pump();
      expect(tester.widget<TextField>(quantity).controller!.text, '12.3');
      await tester.enterText(quantity, '12.3.4');
      await tester.pump();
      expect(tester.widget<TextField>(quantity).controller!.text, '12.3');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail retry reloads after initial load failure without setState assertion',
    (tester) async {
      final repository = _DetailCustomRepository()..throwNextGetById = true;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: repository.food.id,
              repository: repository,
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(repository.getByIdCalls, 1);
      expect(find.text('Food details could not be loaded'), findsOneWidget);
      final retryButton = find.widgetWithText(FilledButton, 'Retry');
      expect(retryButton, findsOneWidget);

      await tester.tap(retryButton);
      await _pumpSettleSafe(tester);

      expect(repository.getByIdCalls, 2);
      expect(find.text('Custom detail sample'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail reconciles selected custom serving weight after editing and carries updated weight to meal form',
    (tester) async {
      final repository = _DetailCustomRepository();
      repository.food = _detailFoodWithServing(repository.food);
      final meals = _FakeMeals();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: repository.food.id,
              repository: repository,
              mealRepository: meals,
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, '1 bowl'));
      await _pumpSettleSafe(tester);
      expect(find.text('50 g serving'), findsOneWidget);
      expect(find.text('60.0 kcal'), findsOneWidget);

      await tester.tap(find.text('Edit custom food'));
      await _pumpSettleSafe(tester);
      final row1 = find.byKey(const ValueKey('serving_row_serving-1'));
      final row1Weight = find.descendant(
        of: row1,
        matching: find.widgetWithText(TextFormField, 'Weight (g)'),
      );
      await tester.ensureVisible(row1Weight);
      await _pumpSettleSafe(tester);
      await tester.enterText(row1Weight, '250');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await _pumpSettleSafe(tester);
      final saveChanges = find.widgetWithText(FilledButton, 'Save changes');
      await tester.ensureVisible(saveChanges);
      await _pumpSettleSafe(tester);
      await tester.tap(saveChanges);
      await _pumpSettleSafe(tester);

      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '1 bowl'))
            .selected,
        isTrue,
      );
      expect(find.text('250 g serving'), findsOneWidget);
      expect(find.text('300.0 kcal'), findsOneWidget);

      await tester.ensureVisible(find.text('Log this food'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Log this food'));
      await _pumpSettleSafe(tester);
      final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
      await tester.scrollUntilVisible(
        quantity,
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(quantity);
      await _pumpSettleSafe(tester);
      expect(tester.widget<TextField>(quantity).controller!.text, '250');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail resets deleted custom serving selection to 100 g and carries 100 g to meal form',
    (tester) async {
      final repository = _DetailCustomRepository();
      repository.food = _detailFoodWithServing(repository.food);
      final meals = _FakeMeals();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: repository.food.id,
              repository: repository,
              mealRepository: meals,
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, '1 bowl'));
      await _pumpSettleSafe(tester);
      expect(find.text('50 g serving'), findsOneWidget);
      expect(find.text('60.0 kcal'), findsOneWidget);

      await tester.tap(find.text('Edit custom food'));
      await _pumpSettleSafe(tester);
      final row1 = find.byKey(const ValueKey('serving_row_serving-1'));
      final removeRow1 = find.descendant(
        of: row1,
        matching: find.byTooltip('Remove serving 1'),
      );
      await tester.ensureVisible(removeRow1);
      await _pumpSettleSafe(tester);
      await tester.tap(removeRow1);
      await _pumpSettleSafe(tester);
      final saveChanges = find.widgetWithText(FilledButton, 'Save changes');
      await tester.ensureVisible(saveChanges);
      await _pumpSettleSafe(tester);
      await tester.tap(saveChanges);
      await _pumpSettleSafe(tester);

      expect(find.widgetWithText(ChoiceChip, '1 bowl'), findsNothing);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '100 g'))
            .selected,
        isTrue,
      );
      expect(find.text('100 g serving'), findsOneWidget);
      expect(find.text('120.0 kcal'), findsOneWidget);

      await tester.ensureVisible(find.text('Log this food'));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Log this food'));
      await _pumpSettleSafe(tester);
      final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
      await tester.scrollUntilVisible(
        quantity,
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(quantity);
      await _pumpSettleSafe(tester);
      expect(tester.widget<TextField>(quantity).controller!.text, '100');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail nutrient rows avoid overflow and preserve combined semantics across narrow widths, high text scale, and themes',
    (tester) async {
      final repository = _DetailCustomRepository();
      repository.food = FoodItem(
        id: repository.food.id,
        englishName: 'High energy detail sample',
        category: FoodCategory.ingredients,
        description: 'Large nutrient values for responsive verification.',
        nutrition: FoodNutrition(
          caloriesKcal: 12345.6,
          proteinG: 250.5,
          carbohydratesG: 1234.5,
          fatG: 98.7,
          fiberG: 120.4,
          sugarG: 345.6,
        ),
        servings: const [],
        isBuiltIn: false,
        ownerUserId: _DetailCustomRepository._owner,
        aliases: const [],
        provenance: repository.food.provenance,
        createdAt: repository.food.createdAt,
        updatedAt: repository.food.updatedAt,
      );
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final semanticsHandle = tester.ensureSemantics();
      try {
        for (final scenario in const [
          (size: Size(320, 568), scale: 2.0, dark: true, expectStacked: true),
          (size: Size(360, 800), scale: 1.8, dark: false, expectStacked: true),
          (size: Size(390, 844), scale: 1.0, dark: false, expectStacked: false),
        ]) {
          tester.view.physicalSize = scenario.size;
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: scenario.dark ? AppTheme.dark : AppTheme.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scenario.scale)),
                  child: child!,
                ),
                home: FoodDetailPage(
                  foodId: repository.food.id,
                  repository: repository,
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);

          final energyValue = find.text('12,345.6 kcal');
          await tester.ensureVisible(energyValue);
          await _pumpSettleSafe(tester);
          expect(
            tester
                .getSemantics(find.bySemanticsLabel('Energy, 12,345.6 kcal'))
                .getSemanticsData()
                .label,
            'Energy, 12,345.6 kcal',
          );

          final carbsLabel = find.text('Carbohydrates');
          final carbsValue = find.text('1234.5 g');
          await tester.ensureVisible(carbsValue);
          await _pumpSettleSafe(tester);
          expect(
            tester
                .getSemantics(find.bySemanticsLabel('Carbohydrates, 1234.5 g'))
                .getSemanticsData()
                .label,
            'Carbohydrates, 1234.5 g',
          );
          if (scenario.expectStacked) {
            expect(
              tester.getRect(carbsValue).top,
              greaterThan(tester.getRect(carbsLabel).bottom),
            );
          }

          await tester.ensureVisible(find.text('Saturated fat'));
          await _pumpSettleSafe(tester);
          expect(
            tester
                .getSemantics(
                  find.bySemanticsLabel('Saturated fat, not reported'),
                )
                .getSemanticsData()
                .label,
            'Saturated fat, not reported',
          );
          expect(tester.takeException(), isNull);
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'food detail places Log this food before compact secondary Edit and Delete actions without overflow',
    (tester) async {
      final repository = _DetailCustomRepository();
      bool? popResult;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      popResult = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => FoodDetailPage(
                            foodId: repository.food.id,
                            repository: repository,
                            mealRepository: _FakeMeals(),
                          ),
                        ),
                      );
                    },
                    child: const Text('Open detail'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open detail'));
      await _pumpSettleSafe(tester);

      final logFinder = find.widgetWithText(FilledButton, 'Log this food');
      final editFinder = find.widgetWithText(
        OutlinedButton,
        'Edit custom food',
      );
      final deleteFinder = find.widgetWithText(TextButton, 'Delete');

      final logRect = tester.getRect(logFinder);
      final editRect = tester.getRect(editFinder);
      final deleteRect = tester.getRect(deleteFinder);
      expect(logRect.bottom, lessThanOrEqualTo(editRect.top));
      expect(logRect.bottom, lessThanOrEqualTo(deleteRect.top));

      final editButton = tester.widget<OutlinedButton>(editFinder);
      final deleteButton = tester.widget<TextButton>(deleteFinder);
      expect(
        editButton.style?.minimumSize?.resolve(const <WidgetState>{}),
        const Size(AppSizes.minimumTapTarget, 36),
      );
      expect(
        deleteButton.style?.minimumSize?.resolve(const <WidgetState>{}),
        const Size(AppSizes.minimumTapTarget, 36),
      );
      expect(
        editButton.style?.padding?.resolve(const <WidgetState>{}),
        const EdgeInsets.symmetric(horizontal: 14, vertical: AppSpacing.xs),
      );
      expect(
        deleteButton.style?.padding?.resolve(const <WidgetState>{}),
        const EdgeInsets.symmetric(horizontal: 14, vertical: AppSpacing.xs),
      );
      expect(editButton.style?.tapTargetSize, MaterialTapTargetSize.padded);
      expect(deleteButton.style?.tapTargetSize, MaterialTapTargetSize.padded);
      expect(editRect.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
      expect(
        deleteRect.height,
        greaterThanOrEqualTo(AppSizes.minimumTapTarget),
      );

      // Verify narrow viewport + enlarged text scale does not overflow.
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('narrow_dark_app'),
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.8)),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      popResult = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => FoodDetailPage(
                            foodId: repository.food.id,
                            repository: repository,
                            mealRepository: _FakeMeals(),
                          ),
                        ),
                      );
                    },
                    child: const Text('Open detail'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Open detail'));
      await _pumpSettleSafe(tester);
      expect(tester.takeException(), isNull);

      // Edit and Delete remain functional.
      await tester.ensureVisible(editFinder);
      await _pumpSettleSafe(tester);
      await tester.tap(editFinder);
      await tester.pumpAndSettle();
      expect(find.byType(CustomFoodFormPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.ensureVisible(deleteFinder);
      await _pumpSettleSafe(tester);
      await tester.tap(deleteFinder);
      await _pumpSettleSafe(tester);
      expect(find.text('Delete custom food?'), findsOneWidget);
      final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
      await tester.ensureVisible(confirmDelete);
      await _pumpSettleSafe(tester);
      await tester.tap(confirmDelete);
      await _pumpSettleSafe(tester);
      expect(repository.deleteCalls, 1);
      expect(popResult, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail constrains and centers content at reading width on wide screens while filling narrow viewports',
    (tester) async {
      final repository = _DetailCustomRepository();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final semanticsHandle = tester.ensureSemantics();
      try {
        tester.view.physicalSize = const Size(1024, 800);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: FoodDetailPage(
                foodId: repository.food.id,
                repository: repository,
                mealRepository: _FakeMeals(),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final wideCardRect = tester.getRect(find.byType(Card).first);
        expect(wideCardRect.width, closeTo(AppSizes.pageContentReading, 0.5));
        expect(
          wideCardRect.left,
          closeTo((1024 - AppSizes.pageContentReading) / 2, 0.5),
        );
        expect(
          wideCardRect.right,
          closeTo(1024 - (1024 - AppSizes.pageContentReading) / 2, 0.5),
        );
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Energy, 120.0 kcal'))
              .getSemanticsData()
              .label,
          'Energy, 120.0 kcal',
        );
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Carbohydrates, 14.0 g'))
              .getSemanticsData()
              .label,
          'Carbohydrates, 14.0 g',
        );
        expect(
          tester
              .getSemantics(
                find.bySemanticsLabel('Saturated fat, not reported'),
              )
              .getSemanticsData()
              .label,
          'Saturated fat, not reported',
        );
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(360, 800);
        await _pumpSettleSafe(tester);
        final narrowCardRect = tester.getRect(find.byType(Card).first);
        expect(narrowCardRect.left, closeTo(AppSpacing.md, 0.5));
        expect(narrowCardRect.right, closeTo(360 - AppSpacing.md, 0.5));
        expect(narrowCardRect.width, closeTo(360 - (AppSpacing.md * 2), 0.5));
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'food detail highlights Energy and core macros, separates secondary nutrients, and shows data-quality chip',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: FoodDetailPage(
                foodId: _sampleBanana.id,
                repository: const _SampleFoodsRepository(),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(find.widgetWithText(Chip, 'User-provided'), findsOneWidget);
        expect(
          find.byIcon(Icons.local_fire_department_outlined),
          findsOneWidget,
        );
        expect(find.byType(Divider), findsOneWidget);
        expect(find.text('Other nutrients'), findsOneWidget);

        final energyRect = tester.getRect(find.text('Energy'));
        final proteinRect = tester.getRect(find.text('Protein'));
        final dividerRect = tester.getRect(find.byType(Divider));
        final fiberRect = tester.getRect(find.text('Fiber'));
        expect(energyRect.bottom, lessThan(proteinRect.top));
        expect(proteinRect.bottom, lessThan(dividerRect.top));
        expect(dividerRect.bottom, lessThan(fiberRect.top));

        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Energy, 89.0 kcal'))
              .getSemanticsData()
              .label,
          'Energy, 89.0 kcal',
        );
        expect(tester.takeException(), isNull);

        final estimatedRepo = _DetailCustomRepository()
          ..food = FoodItem(
            id: '123e4567-e89b-42d3-a456-426614174105',
            englishName: 'Estimated custom sample',
            category: FoodCategory.ingredients,
            description: 'Estimated data quality sample.',
            nutrition: FoodNutrition(
              caloriesKcal: 100,
              proteinG: 5,
              carbohydratesG: 10,
              fatG: 4,
            ),
            servings: const [],
            isBuiltIn: false,
            ownerUserId: _DetailCustomRepository._owner,
            aliases: const [],
            provenance: FoodProvenance(
              sourceName: 'Estimated source',
              sourceReference: 'Estimated reference',
              quality: FoodDataQuality.estimated,
              notes: 'Estimated values.',
            ),
            createdAt: DateTime.utc(2026, 12, 18),
            updatedAt: DateTime.utc(2026, 12, 18),
          );
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: const ValueKey('estimated_food_app'),
              theme: AppTheme.light,
              home: FoodDetailPage(
                foodId: estimatedRepo.food.id,
                repository: estimatedRepo,
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.widgetWithText(Chip, 'User-provided'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'food detail maps delete failure kinds to specific messages and replaces stale SnackBars',
    (tester) async {
      final repository = _DetailCustomRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: repository.food.id,
              repository: repository,
              mealRepository: _FakeMeals(),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      Future<void> attemptDelete(CustomFoodFailureKind kind) async {
        repository.nextDeleteFailure = kind;
        await tester.tap(find.text('Delete'));
        await _pumpSettleSafe(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await _pumpSettleSafe(tester);
      }

      await attemptDelete(CustomFoodFailureKind.conflict);
      expect(
        find.text('This food changed elsewhere. Refresh before deleting it.'),
        findsOneWidget,
      );

      await attemptDelete(CustomFoodFailureKind.notFound);
      expect(find.text('This custom food no longer exists.'), findsOneWidget);
      expect(
        find.text('This food changed elsewhere. Refresh before deleting it.'),
        findsNothing,
      );

      await attemptDelete(CustomFoodFailureKind.permissionDenied);
      expect(
        find.text('You do not have access to this custom food.'),
        findsOneWidget,
      );
      expect(find.text('This custom food no longer exists.'), findsNothing);

      await attemptDelete(CustomFoodFailureKind.unauthenticated);
      expect(find.text('Sign in to manage custom foods.'), findsOneWidget);
      expect(
        find.text('You do not have access to this custom food.'),
        findsNothing,
      );

      await attemptDelete(CustomFoodFailureKind.unavailable);
      expect(
        find.text('Food could not be deleted. Refresh and try again.'),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail deleting label exposes live-region semantics and confirmation dialog scrolls at enlarged scale',
    (tester) async {
      final longName =
          'Custom roasted lentil and chickpea salad bowl with lemon dressing '
          'and toasted sesame garnish extra large portion sample';
      final repository = _DetailCustomRepository()
        ..pendingDelete = Completer<CustomFoodResult<void>>();
      repository.food = FoodItem(
        id: repository.food.id,
        englishName: longName,
        category: repository.food.category,
        description: repository.food.description,
        nutrition: repository.food.nutrition,
        servings: repository.food.servings,
        isBuiltIn: false,
        ownerUserId: _DetailCustomRepository._owner,
        aliases: const [],
        provenance: repository.food.provenance,
        createdAt: repository.food.createdAt,
        updatedAt: repository.food.updatedAt,
      );
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.dark,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: FoodDetailPage(
                foodId: repository.food.id,
                repository: repository,
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final deleteButton = find.widgetWithText(TextButton, 'Delete');
        await tester.ensureVisible(deleteButton);
        await _pumpSettleSafe(tester);
        await tester.tap(deleteButton);
        await _pumpSettleSafe(tester);

        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        expect(dialog.scrollable, isTrue);
        expect(tester.takeException(), isNull);

        final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
        await tester.ensureVisible(confirmDelete);
        await _pumpSettleSafe(tester);
        await tester.tap(confirmDelete);
        await tester.pump();

        final deletingNode = tester.getSemantics(
          find.bySemanticsLabel('Deleting $longName'),
        );
        expect(deletingNode.flagsCollection.isLiveRegion, isTrue);

        repository.pendingDelete!.complete(
          const CustomFoodFailure(CustomFoodFailureKind.unavailable),
        );
        await _pumpSettleSafe(tester);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'food detail keeps updated food visible and preserves scroll position during post-edit refresh',
    (tester) async {
      final repository = _DetailCustomRepository();
      tester.view.physicalSize = const Size(390, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: repository.food.id,
              repository: repository,
              mealRepository: _FakeMeals(),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      final scrollable = find.byType(Scrollable).first;
      await tester.drag(scrollable, const Offset(0, -180));
      await _pumpSettleSafe(tester);
      final scrollPosition = tester.state<ScrollableState>(scrollable).position;
      final offsetBeforeEdit = scrollPosition.pixels;
      expect(offsetBeforeEdit, greaterThan(0));

      final editButton = find.widgetWithText(
        OutlinedButton,
        'Edit custom food',
      );
      await tester.ensureVisible(editButton);
      await _pumpSettleSafe(tester);
      await tester.tap(editButton);
      await _pumpSettleSafe(tester);

      final nameField = find.widgetWithText(TextFormField, 'Food name *');
      await tester.enterText(nameField, 'Updated without flash');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await _pumpSettleSafe(tester);

      final pendingRefresh = Completer<FoodItem?>();
      repository.pendingGetById = pendingRefresh;
      final saveChanges = find.widgetWithText(FilledButton, 'Save changes');
      await tester.ensureVisible(saveChanges);
      await _pumpSettleSafe(tester);
      await tester.tap(saveChanges);
      await tester.pumpAndSettle();

      expect(find.byType(CustomFoodFormPage), findsNothing);
      expect(pendingRefresh.isCompleted, isFalse);
      expect(find.byType(AppLoadingIndicator), findsNothing);
      expect(find.text('Updated without flash'), findsOneWidget);
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .pixels,
        greaterThan(0),
      );

      repository.pendingGetById = null;
      pendingRefresh.completeError(StateError('background refresh failed'));
      await _pumpSettleSafe(tester);
      expect(find.text('Updated without flash'), findsOneWidget);
      expect(find.text('Food details could not be loaded'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail labels serving selector, exposes log quantity context, ignores repeat selection, notes rounded weights, and handles unavailable nutrition',
    (tester) async {
      final repository = _DetailCustomRepository();
      repository.food = FoodItem(
        id: repository.food.id,
        englishName: 'Precision custom food',
        category: FoodCategory.ingredients,
        description: 'Has a 12.345 g serving.',
        nutrition: repository.food.nutrition,
        servings: [
          FoodServing(
            id: 'serving-precise',
            label: 'Pinch (12.345 g)',
            weightGrams: 12.345,
          ),
        ],
        isBuiltIn: false,
        ownerUserId: _DetailCustomRepository._owner,
        aliases: const [],
        provenance: repository.food.provenance,
        createdAt: repository.food.createdAt,
        updatedAt: repository.food.updatedAt,
      );

      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: FoodDetailPage(
                foodId: repository.food.id,
                repository: repository,
                mealRepository: _FakeMeals(),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(find.text('Serving size'), findsOneWidget);
        expect(find.bySemanticsLabel('Serving size options'), findsOneWidget);
        expect(find.text('Pre-fills 100 g'), findsOneWidget);
        expect(
          tester
              .getSemantics(find.widgetWithText(FilledButton, 'Log this food'))
              .getSemanticsData()
              .hint,
          'Logs 100 g serving',
        );

        await tester.tap(find.widgetWithText(ChoiceChip, '100 g'));
        await _pumpSettleSafe(tester);
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '100 g'))
              .selected,
          isTrue,
        );

        await tester.tap(find.widgetWithText(ChoiceChip, 'Pinch (12.345 g)'));
        await _pumpSettleSafe(tester);
        expect(find.text('≈ 12.35 g serving'), findsOneWidget);
        expect(find.text('Pre-fills ≈ 12.35 g'), findsOneWidget);
        expect(
          tester
              .getSemantics(find.widgetWithText(FilledButton, 'Log this food'))
              .getSemanticsData()
              .hint,
          'Logs ≈ 12.35 g serving',
        );

        repository.food = FoodItem(
          id: 'unavailable-sample',
          englishName: 'Unavailable food detail',
          category: FoodCategory.fruits,
          description: 'No nutrition data reported.',
          nutrition: null,
          servings: const [],
          isBuiltIn: true,
          aliases: const [],
          provenance: FoodProvenance(
            sourceName: 'Unavailable source',
            sourceReference: 'No source supplied',
            quality: FoodDataQuality.unavailable,
            notes: 'Nutrition was not reported.',
          ),
        );
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: const ValueKey('unavailable_food_app'),
              theme: AppTheme.light,
              home: FoodDetailPage(
                foodId: repository.food.id,
                repository: repository,
                mealRepository: _FakeMeals(),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(
          find.widgetWithText(Chip, 'Nutrition unavailable'),
          findsOneWidget,
        );
        expect(
          find.text('Nutrition unavailable; complete values required to save.'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Log this food'),
              )
              .onPressed,
          isNotNull,
        );
        expect(
          tester
              .getSemantics(find.widgetWithText(FilledButton, 'Log this food'))
              .getSemanticsData()
              .hint,
          'Nutrition values are unavailable for this food',
        );
        expect(find.text('Serving size'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'food detail omits localName, reloads on foodId change, and uses consistent tokens',
    (tester) async {
      final repository = _DetailCustomRepository()..throwNextGetById = true;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: repository.food.id,
              repository: repository,
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      final errorIconWell = tester.widget<Container>(
        find
            .ancestor(
              of: find.byIcon(Icons.cloud_off_outlined),
              matching: find.byType(Container),
            )
            .first,
      );
      final errorDecoration = errorIconWell.decoration! as BoxDecoration;
      expect(errorDecoration.color, AppTheme.light.colorScheme.errorContainer);

      final latinFood = FoodItem(
        id: 'latin-local',
        englishName: 'Banana',
        localName: 'Kela (banana)',
        category: FoodCategory.fruits,
        description: 'Latin transliteration local name.',
        nutrition: FoodNutrition(
          caloriesKcal: 89,
          proteinG: 1.1,
          carbohydratesG: 22.8,
          fatG: 0.3,
        ),
        servings: const [],
        isBuiltIn: true,
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'Fixture',
          sourceReference: 'Fixture ref',
          quality: FoodDataQuality.reference,
          notes: 'Reference data.',
        ),
      );
      final urduFood = FoodItem(
        id: 'urdu-local',
        englishName: 'Banana Urdu',
        localName: 'کیلا',
        category: FoodCategory.fruits,
        description: 'Urdu script local name.',
        nutrition: latinFood.nutrition,
        servings: const [],
        isBuiltIn: true,
        aliases: const [],
        provenance: latinFood.provenance,
      );
      final multiRepo = _StaticFoodsRepository([latinFood, urduFood]);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('direction_app'),
            theme: AppTheme.light,
            home: FoodDetailPage(foodId: 'latin-local', repository: multiRepo),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('Kela (banana)'), findsNothing);
      final categoryIcon = tester.widget<Icon>(
        find.byIcon(Icons.restaurant_menu),
      );
      expect(categoryIcon.size, AppIconSizes.small);

      // Updating foodId in place triggers didUpdateWidget reload.
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('direction_app'),
            theme: AppTheme.light,
            home: FoodDetailPage(foodId: 'urdu-local', repository: multiRepo),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('Banana Urdu'), findsOneWidget);
      expect(find.text('کیلا'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail shows Apple through custom-only FoodRepository without Urdu text or Data source section',
    (tester) async {
      const sampleRepository = _SampleFoodsRepository();
      final resolvedApple = await sampleRepository.getById(_sampleApple.id);
      expect(resolvedApple, isNotNull);
      expect(resolvedApple!.id, _sampleApple.id);
      expect(resolvedApple.englishName, 'Apple');
      expect(resolvedApple.localName, 'سیب');
      expect(resolvedApple.aliases, ['seb']);
      expect(resolvedApple.nutrition!.caloriesKcal, 52);
      expect(resolvedApple.servings.single.weightGrams, 182);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: _sampleApple.id,
              repository: sampleRepository,
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.text('Apple'), findsOneWidget);
      expect(find.text('Apple with skin'), findsNothing);
      expect(find.text('سیب'), findsNothing);
      expect(find.widgetWithText(Chip, 'User-provided'), findsOneWidget);
      expect(find.text('52.0 kcal'), findsOneWidget);
      expect(find.text('1 serving (182 g)'), findsOneWidget);
      expect(find.text('Data source'), findsNothing);
      expect(find.textContaining('Food Composition Table'), findsNothing);
      expect(find.textContaining('Prepared dishes vary'), findsNothing);
      expect(find.textContaining('https://www.fao.org/'), findsNothing);
      expect(find.text('Copy source link'), findsNothing);
      expect(find.byType(SectionHeader), findsOneWidget);

      // Verify custom/non-URL attribution also renders no Data source section.
      final nonUrlFood = FoodItem(
        id: 'manual-ref-food',
        englishName: 'Manual reference sample',
        category: FoodCategory.fruits,
        description: 'Has a print reference only.',
        nutrition: FoodNutrition(
          caloriesKcal: 45,
          proteinG: 1,
          carbohydratesG: 10,
          fatG: 0.2,
        ),
        servings: const [],
        isBuiltIn: true,
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'Regional Nutrition Handbook',
          sourceReference: 'Print edition 2024',
          quality: FoodDataQuality.reference,
          notes: 'Not online.',
        ),
      );
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('non_url_source_app'),
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: 'manual-ref-food',
              repository: _StaticFoodsRepository([nonUrlFood]),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('Manual reference sample'), findsOneWidget);
      expect(find.text('Data source'), findsNothing);
      expect(find.text('Regional Nutrition Handbook'), findsNothing);
      expect(find.text('Print edition 2024'), findsNothing);
      expect(find.text('Not online.'), findsNothing);
      expect(find.text('Copy source link'), findsNothing);

      // Verify Mango remains intact without Data source section.
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('mango_detail_app'),
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: _sampleMango.id,
              repository: sampleRepository,
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('Mango'), findsOneWidget);
      expect(find.text('آم'), findsNothing);
      expect(find.text('60.0 kcal'), findsOneWidget);
      expect(find.text('Data source'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom food form omits Urdu/local name and search aliases inputs while preserving existing saved metadata',
    (tester) async {
      final repository = _FakeCustomFoods();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Urdu/local name (optional)'), findsNothing);
      expect(
        find.text('Supports searching and appears on custom-food cards.'),
        findsNothing,
      );
      expect(
        find.text('Search aliases (comma separated, optional)'),
        findsNothing,
      );
      expect(find.text('e.g. daal, masoor'), findsNothing);
      expect(find.textContaining('20 aliases'), findsNothing);

      await _enterForm(tester, 'Food name *', 'Red lentils');
      await _enterForm(
        tester,
        'Description (optional)',
        'Slow-cooked red lentils.',
      );
      await _enterForm(tester, 'Calories (kcal) *', '116');
      await _enterForm(tester, 'Protein (g) *', '9');
      await _enterForm(tester, 'Carbohydrates (g) *', '20');
      await _enterForm(tester, 'Fat (g) *', '0.4');

      await tester.scrollUntilVisible(
        find.text('Save food'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save food'));
      await tester.pumpAndSettle();

      expect(repository.created, hasLength(1));
      expect(repository.created.single.englishName, 'Red lentils');
      expect(repository.created.single.localName, isNull);
      expect(repository.created.single.aliases, isEmpty);
      expect(repository.created.single.description, 'Slow-cooked red lentils.');
      expect(tester.takeException(), isNull);

      // Existing saved custom foods with local names/aliases remain editable
      // without exposing or overwriting those stored fields.
      final existingWithMetadata = FoodItem(
        id: '123e4567-e89b-42d3-a456-426614174091',
        englishName: 'Red lentils',
        localName: 'دال',
        category: FoodCategory.lentils,
        description: 'Slow-cooked red lentils.',
        nutrition: FoodNutrition(
          caloriesKcal: 116,
          proteinG: 9,
          carbohydratesG: 20,
          fatG: 0.4,
        ),
        servings: const [],
        isBuiltIn: false,
        ownerUserId: repository.authenticatedUserId,
        aliases: const ['daal', 'masoor'],
        provenance: FoodProvenance(
          sourceName: 'User provided',
          sourceReference: 'Custom food entry',
          quality: FoodDataQuality.userProvided,
          notes: 'Not independently verified.',
        ),
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      FoodItem? savedExisting;
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('edit_existing_with_local_aliases_app'),
          theme: AppTheme.light,
          home: CustomFoodFormPage(
            repository: repository,
            existing: existingWithMetadata,
            onSaved: (food) => savedExisting = food,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Urdu/local name (optional)'), findsNothing);
      expect(
        find.text('Search aliases (comma separated, optional)'),
        findsNothing,
      );
      expect(find.text('دال'), findsNothing);
      expect(find.text('daal, masoor'), findsNothing);

      await _enterForm(tester, 'Food name *', 'Red masoor lentils');
      await tester.scrollUntilVisible(
        find.text('Save changes'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(savedExisting, isNotNull);
      expect(savedExisting!.englishName, 'Red masoor lentils');
      expect(savedExisting!.localName, 'دال');
      expect(savedExisting!.aliases, const ['daal', 'masoor']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food details card uses explicit field spacing and hides idle character counters while enforcing maxLength',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: _FakeCustomFoods()),
        ),
      );
      await tester.pumpAndSettle();

      // Counters are hidden when fields are empty and unfocused.
      expect(find.text('0/120'), findsNothing);
      expect(find.text('0/600'), findsNothing);

      // Explicit spacing separates every adjacent field in single-column layout.
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpAndSettle();

      final fieldFinders = [
        find.widgetWithText(TextFormField, 'Food name *'),
        find.widgetWithText(
          DropdownButtonFormField<FoodCategory>,
          'Category *',
        ),
        find.widgetWithText(TextFormField, 'Description (optional)'),
      ];
      for (var i = 0; i < fieldFinders.length - 1; i++) {
        await tester.ensureVisible(fieldFinders[i]);
        await tester.ensureVisible(fieldFinders[i + 1]);
        await tester.pumpAndSettle();
        final current = tester.getRect(fieldFinders[i]);
        final next = tester.getRect(fieldFinders[i + 1]);
        expect(next.top - current.bottom, greaterThanOrEqualTo(AppSpacing.md));
      }

      // Focusing an empty field reveals its counter.
      final nameField = find.widgetWithText(TextFormField, 'Food name *');
      await tester.ensureVisible(nameField);
      await tester.pumpAndSettle();
      await tester.tap(nameField);
      await tester.pumpAndSettle();
      expect(find.text('0/120'), findsOneWidget);

      // Short text hides the counter again once unfocused.
      await tester.enterText(nameField, 'My food');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.text('7/120'), findsNothing);

      // Approaching the limit keeps counter visible even when unfocused.
      await tester.enterText(nameField, 'a' * 96);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.text('96/120'), findsOneWidget);

      // Existing maxLength enforcement prevents exceeding limits.
      await tester.enterText(nameField, 'a' * 150);
      await tester.pumpAndSettle();
      final nameWidget = tester.widget<TextFormField>(nameField);
      expect(nameWidget.controller!.text.length, 120);

      final descField = find.widgetWithText(
        TextFormField,
        'Description (optional)',
      );
      await tester.ensureVisible(descField);
      await tester.pumpAndSettle();
      await tester.enterText(descField, 'd' * 480);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.text('480/600'), findsOneWidget);

      await tester.enterText(descField, 'd' * 650);
      await tester.pumpAndSettle();
      final descWidget = tester.widget<TextFormField>(descField);
      expect(descWidget.controller!.text.length, 600);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food details card standardizes labels, keyboard flow, and expandable description',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: _FakeCustomFoods()),
        ),
      );
      await tester.pumpAndSettle();

      // Required legend and consistent labels across the remaining 3 fields.
      expect(find.text('* Required'), findsOneWidget);
      expect(find.text('Food name *'), findsOneWidget);
      expect(find.text('Category *'), findsOneWidget);
      expect(find.text('Description (optional)'), findsOneWidget);
      expect(find.text('Urdu/local name (optional)'), findsNothing);
      expect(
        find.text('Search aliases (comma separated, optional)'),
        findsNothing,
      );

      // Keyboard actions, capitalization, and example hints.
      final nameField = find.widgetWithText(TextFormField, 'Food name *');
      final nameTextField = tester.widget<TextField>(
        find.descendant(of: nameField, matching: find.byType(TextField)),
      );
      final nameEditable = tester.widget<EditableText>(
        find.descendant(of: nameField, matching: find.byType(EditableText)),
      );
      expect(nameEditable.textInputAction, TextInputAction.next);
      expect(nameEditable.textCapitalization, TextCapitalization.sentences);
      expect(nameTextField.decoration?.hintText, 'e.g. Homemade dal');

      // Description expands from 2 to 4 lines and caps at 600 chars.
      final descField = find.widgetWithText(
        TextFormField,
        'Description (optional)',
      );
      await tester.ensureVisible(descField);
      final descEditable = tester.widget<EditableText>(
        find.descendant(of: descField, matching: find.byType(EditableText)),
      );
      expect(descEditable.textCapitalization, TextCapitalization.sentences);
      expect(descEditable.textInputAction, TextInputAction.newline);
      expect(descEditable.minLines, 2);
      expect(descEditable.maxLines, 4);

      final twoLineHeight = tester.getSize(descField).height;
      await tester.enterText(descField, 'Line 1\nLine 2\nLine 3\nLine 4');
      await tester.pumpAndSettle();
      final fourLineHeight = tester.getSize(descField).height;
      expect(fourLineHeight, greaterThan(twoLineHeight));

      await tester.enterText(descField, 'x' * 650);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextFormField>(descField).controller!.text.length,
        600,
      );
      expect(tester.takeException(), isNull);

      // Enlarged text scale on narrow phone stays overflow-free.
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('food_details_scaled_app'),
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: CustomFoodFormPage(repository: _FakeCustomFoods()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('* Required'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food details card aligns copy, responsive wide/narrow layout, and category helper text',
    (tester) async {
      final repository = _FakeCustomFoods();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Wide layout: Food name and Category sit side by side.
      tester.view.physicalSize = const Size(1024, 800);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      // AppBar copy and Food details subtitle.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Create custom food'),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Name, category, and description. Your foods remain private to your account.',
        ),
        findsOneWidget,
      );

      // Category helper text and default FoodCategory.ingredients.
      expect(find.text('Organizes and labels this food.'), findsOneWidget);
      final nameFinder = find.widgetWithText(TextFormField, 'Food name *');
      final categoryFinder = find.widgetWithText(
        DropdownButtonFormField<FoodCategory>,
        'Category *',
      );
      final descFinder = find.widgetWithText(
        TextFormField,
        'Description (optional)',
      );
      expect(
        tester
            .widget<DropdownButtonFormField<FoodCategory>>(categoryFinder)
            .initialValue,
        FoodCategory.ingredients,
      );

      // Wide-screen side-by-side identity row, full-width description below.
      final wideName = tester.getRect(nameFinder);
      final wideCategory = tester.getRect(categoryFinder);
      final wideDesc = tester.getRect(descFinder);
      expect(wideName.top, closeTo(wideCategory.top, 0.5));
      expect(wideCategory.left - wideName.right, closeTo(AppSpacing.md, 0.5));
      expect(wideName.width, greaterThan(wideCategory.width));
      expect(wideDesc.top, greaterThan(wideName.bottom));
      expect(wideDesc.width, closeTo(wideCategory.right - wideName.left, 0.5));
      expect(tester.takeException(), isNull);

      // Category selection still updates and saves.
      await tester.tap(categoryFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text(FoodCategory.lentils.label).last);
      await tester.pumpAndSettle();
      await _enterForm(tester, 'Food name *', 'Masoor dal');
      await _enterForm(tester, 'Calories (kcal) *', '116');
      await _enterForm(tester, 'Protein (g) *', '9');
      await _enterForm(tester, 'Carbohydrates (g) *', '20');
      await _enterForm(tester, 'Fat (g) *', '0.4');
      await tester.scrollUntilVisible(
        find.text('Save food'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save food'));
      await tester.pumpAndSettle();
      expect(repository.created, hasLength(1));
      expect(repository.created.single.category, FoodCategory.lentils);

      // Narrow phone: single-column stacked layout with no overflow.
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('narrow_food_details_app'),
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      final narrowName = tester.getRect(nameFinder);
      final narrowCategory = tester.getRect(categoryFinder);
      expect(
        narrowCategory.top - narrowName.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(narrowName.left, closeTo(narrowCategory.left, 0.5));
      expect(tester.takeException(), isNull);

      // Wide screen with enlarged text scale falls back to single column cleanly.
      tester.view.physicalSize = const Size(1024, 800);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('scaled_wide_food_details_app'),
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      final scaledName = tester.getRect(nameFinder);
      final scaledCategory = tester.getRect(categoryFinder);
      expect(
        scaledCategory.top - scaledName.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'nutrition card uses explicit field spacing, validates numeric bounds and incomplete decimals, and saves large valid values',
    (tester) async {
      final repository = _FakeCustomFoods();
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      // Explicit AppSpacing.md vertical spacing between all 7 nutrient fields.
      const nutrientLabels = [
        'Calories (kcal) *',
        'Protein (g) *',
        'Carbohydrates (g) *',
        'Fat (g) *',
        'Fiber (g)',
        'Sugar (g)',
        'Saturated fat (g)',
      ];
      for (var i = 0; i < nutrientLabels.length - 1; i++) {
        final currentFinder = find.widgetWithText(
          TextFormField,
          nutrientLabels[i],
        );
        final nextFinder = find.widgetWithText(
          TextFormField,
          nutrientLabels[i + 1],
        );
        await tester.ensureVisible(currentFinder);
        await tester.ensureVisible(nextFinder);
        await tester.pumpAndSettle();
        final current = tester.getRect(currentFinder);
        final next = tester.getRect(nextFinder);
        expect(next.top - current.bottom, greaterThanOrEqualTo(AppSpacing.md));
      }

      // Incomplete decimal '.' is permitted while typing and shows plain-language feedback.
      await _enterForm(tester, 'Food name *', 'Oil sample');
      await _enterForm(tester, 'Calories (kcal) *', '.');
      await tester.pump();
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Calories (kcal) *'),
            )
            .controller!
            .text,
        '.',
      );
      expect(find.text('Enter a valid number of 0 or more.'), findsOneWidget);
      expect(find.textContaining('finite number'), findsNothing);

      // Spacing remains at least AppSpacing.md even while an error line renders.
      final calRect = tester.getRect(
        find.widgetWithText(TextFormField, 'Calories (kcal) *'),
      );
      final proteinRect = tester.getRect(
        find.widgetWithText(TextFormField, 'Protein (g) *'),
      );
      expect(
        proteinRect.top - calRect.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );

      // '.5' recovers cleanly as valid decimal input.
      await _enterForm(tester, 'Calories (kcal) *', '.5');
      await tester.pump();
      expect(find.text('Enter a valid number of 0 or more.'), findsNothing);

      // Upper-bound numeric(10,3) validation blocks save for required & optional fields.
      await _enterForm(tester, 'Protein (g) *', '0');
      await _enterForm(tester, 'Carbohydrates (g) *', '0');
      await _enterForm(tester, 'Fat (g) *', '100');
      await _enterForm(tester, 'Calories (kcal) *', '10000000');
      await tester.pump();
      expect(find.text('Enter 9,999,999.999 or less.'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Save food'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save food'));
      await tester.pumpAndSettle();
      expect(repository.created, isEmpty);

      // Optional nutrient over numeric(10,3) max is also rejected inline.
      await _enterForm(tester, 'Calories (kcal) *', '9999999.999');
      await _enterForm(tester, 'Sugar (g)', '9999999.9996');
      await tester.pump();
      expect(find.text('Enter 9,999,999.999 or less.'), findsOneWidget);

      // Supported upper boundary and large valid values (12345 kcal, 100 g fat) save cleanly.
      await _enterForm(tester, 'Sugar (g)', '9999999.999');
      await tester.pump();
      expect(find.text('Enter 9,999,999.999 or less.'), findsNothing);

      await _enterForm(tester, 'Calories (kcal) *', '12345');
      await _enterForm(tester, 'Sugar (g)', '');
      await tester.scrollUntilVisible(
        find.text('Save food'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save food'));
      await tester.pumpAndSettle();

      expect(repository.created, hasLength(1));
      expect(repository.created.single.nutrition!.caloriesKcal, 12345);
      expect(repository.created.single.nutrition!.fatG, 100);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'nutrition card immediately revalidates existing fiber and saturated fat when parent macros decrease',
    (tester) async {
      final repository = _FakeCustomFoods();
      final existing = FoodItem(
        id: '123e4567-e89b-42d3-a456-426614174088',
        englishName: 'Seed cracker',
        category: FoodCategory.snacks,
        description: 'High-fiber test item.',
        nutrition: FoodNutrition(
          caloriesKcal: 360,
          proteinG: 12,
          carbohydratesG: 60,
          fatG: 20,
          fiberG: 10,
          saturatedFatG: 5,
        ),
        servings: const [],
        isBuiltIn: false,
        ownerUserId: repository.authenticatedUserId,
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'User provided',
          sourceReference: 'Custom food entry',
          quality: FoodDataQuality.userProvided,
          notes: 'Not independently verified.',
        ),
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      FoodItem? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(
            repository: repository,
            existing: existing,
            onSaved: (food) => saved = food,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Lowering Carbohydrates below existing untouched Fiber shows error immediately.
      await _enterForm(tester, 'Carbohydrates (g) *', '5');
      await tester.pump();
      expect(find.text('Fiber cannot exceed carbohydrates.'), findsOneWidget);

      // Raising Carbohydrates back above Fiber clears the error immediately.
      await _enterForm(tester, 'Carbohydrates (g) *', '15');
      await tester.pump();
      expect(find.text('Fiber cannot exceed carbohydrates.'), findsNothing);

      // Lowering Fat below existing untouched Saturated fat shows error immediately.
      await _enterForm(tester, 'Fat (g) *', '3');
      await tester.pump();
      expect(
        find.text('Saturated fat cannot exceed total fat.'),
        findsOneWidget,
      );

      // Raising Fat back above Saturated fat clears the error and allows saving.
      await _enterForm(tester, 'Fat (g) *', '8');
      await tester.pump();
      expect(find.text('Saturated fat cannot exceed total fat.'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Save changes'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.nutrition!.carbohydratesG, 15);
      expect(saved!.nutrition!.fatG, 8);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'nutrition card separates core vs optional hierarchy, configures keyboard flow and hints, and prefills clean numbers',
    (tester) async {
      final repository = _FakeCustomFoods();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      // CNV-04: Clear core vs optional subsection hierarchy without breaking labels.
      final coreHeading = find.text('Core nutrients · * Required');
      final optionalHeading = find.text('Optional nutrients');
      expect(coreHeading, findsOneWidget);
      expect(optionalHeading, findsOneWidget);
      expect(find.text('* Required'), findsOneWidget);

      final caloriesFinder = find.widgetWithText(
        TextFormField,
        'Calories (kcal) *',
      );
      final proteinFinder = find.widgetWithText(TextFormField, 'Protein (g) *');
      final carbsFinder = find.widgetWithText(
        TextFormField,
        'Carbohydrates (g) *',
      );
      final fatFinder = find.widgetWithText(TextFormField, 'Fat (g) *');
      final fiberFinder = find.widgetWithText(TextFormField, 'Fiber (g)');
      final sugarFinder = find.widgetWithText(TextFormField, 'Sugar (g)');
      final saturatedFinder = find.widgetWithText(
        TextFormField,
        'Saturated fat (g)',
      );

      expect(
        tester.getTopLeft(coreHeading).dy,
        lessThan(tester.getTopLeft(caloriesFinder).dy),
      );
      expect(
        tester.getBottomLeft(fatFinder).dy,
        lessThan(tester.getTopLeft(optionalHeading).dy),
      );
      expect(
        tester.getBottomLeft(optionalHeading).dy,
        lessThan(tester.getTopLeft(fiberFinder).dy),
      );

      // CNV-06: Hints, cross-field helper text, decimal keyboard, and TextInputAction.
      final expectedDecorations = <(Finder, String, String?, TextInputAction)>[
        (caloriesFinder, 'e.g. 120', null, TextInputAction.next),
        (proteinFinder, 'e.g. 8', null, TextInputAction.next),
        (carbsFinder, 'e.g. 15', null, TextInputAction.next),
        (fatFinder, 'e.g. 4', null, TextInputAction.next),
        (
          fiberFinder,
          'e.g. 2',
          'Cannot exceed carbohydrates.',
          TextInputAction.next,
        ),
        (sugarFinder, 'e.g. 1', null, TextInputAction.next),
        (
          saturatedFinder,
          'e.g. 1',
          'Cannot exceed total fat.',
          TextInputAction.done,
        ),
      ];
      for (final (finder, hint, helper, action) in expectedDecorations) {
        final textField = tester.widget<TextField>(
          find.descendant(of: finder, matching: find.byType(TextField)),
        );
        final editable = tester.widget<EditableText>(
          find.descendant(of: finder, matching: find.byType(EditableText)),
        );
        expect(textField.decoration?.hintText, hint);
        expect(textField.decoration?.helperText, helper);
        if (helper != null) {
          expect(textField.decoration?.helperMaxLines, 2);
        }
        expect(
          editable.keyboardType,
          const TextInputType.numberWithOptions(decimal: true),
        );
        expect(editable.textInputAction, action);
      }

      // Adding a serving transitions the final nutrient field to TextInputAction.next.
      final addServingButton = find.widgetWithText(TextButton, 'Add serving');
      final formListView = find.descendant(
        of: find.byType(CustomFoodFormPage),
        matching: find.byType(ListView),
      );
      final formScrollable = find
          .descendant(
            of: formListView,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .hitTestable()
          .first;
      await tester.scrollUntilVisible(
        addServingButton,
        150,
        scrollable: formScrollable,
      );
      await tester.ensureVisible(addServingButton);
      await tester.pumpAndSettle();
      final formViewport = tester.getRect(formListView);
      final addServingRect = tester.getRect(addServingButton);
      expect(addServingRect.top, greaterThanOrEqualTo(formViewport.top));
      expect(addServingRect.bottom, lessThanOrEqualTo(formViewport.bottom));
      await tester.tap(addServingButton);
      await tester.pumpAndSettle();
      final saturatedAfterServing = tester.widget<EditableText>(
        find.descendant(
          of: saturatedFinder,
          matching: find.byType(EditableText),
        ),
      );
      expect(saturatedAfterServing.textInputAction, TextInputAction.next);
      expect(tester.takeException(), isNull);

      // CNV-07: Edit mode prefills whole numbers without `.0` while preserving decimals & null.
      final existing = FoodItem(
        id: '123e4567-e89b-42d3-a456-426614174089',
        englishName: 'Roasted oats',
        category: FoodCategory.rice,
        description: 'Toasted dry oats.',
        nutrition: FoodNutrition(
          caloriesKcal: 400,
          proteinG: 10,
          carbohydratesG: 60,
          fatG: 12.5,
          fiberG: 0,
          sugarG: null,
          saturatedFatG: 0.4,
        ),
        servings: [
          FoodServing(id: 'serving-1', label: '1 cup', weightGrams: 30),
        ],
        isBuiltIn: false,
        ownerUserId: repository.authenticatedUserId,
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'User provided',
          sourceReference: 'Custom food entry',
          quality: FoodDataQuality.userProvided,
          notes: 'Not independently verified.',
        ),
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      FoodItem? saved;
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('clean_numeric_prefill_app'),
          theme: AppTheme.light,
          home: CustomFoodFormPage(
            repository: repository,
            existing: existing,
            onSaved: (food) => saved = food,
          ),
        ),
      );
      await tester.pumpAndSettle();

      String fieldText(Finder finder) =>
          tester.widget<TextFormField>(finder).controller!.text;

      expect(fieldText(caloriesFinder), '400');
      expect(fieldText(proteinFinder), '10');
      expect(fieldText(carbsFinder), '60');
      expect(fieldText(fatFinder), '12.5');
      expect(fieldText(fiberFinder), '0');
      expect(fieldText(sugarFinder), '');
      expect(fieldText(saturatedFinder), '0.4');
      expect(
        tester
            .widget<TextFormField>(
              find.descendant(
                of: find.byKey(const ValueKey('serving_row_serving-1')),
                matching: find.widgetWithText(TextFormField, 'Weight (g)'),
              ),
            )
            .controller!
            .text,
        '30',
      );

      await tester.scrollUntilVisible(
        find.text('Save changes'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.nutrition!.caloriesKcal, 400);
      expect(saved!.nutrition!.fatG, 12.5);
      expect(saved!.nutrition!.fiberG, 0);
      expect(saved!.nutrition!.sugarG, isNull);
      expect(saved!.nutrition!.saturatedFatG, 0.4);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'nutrition card adapts cleanly between wide two-column layout and narrow or text-scaled single column',
    (tester) async {
      final repository = _FakeCustomFoods();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Wide screen: paired 2-column nutrient rows with consistent column widths.
      tester.view.physicalSize = const Size(1024, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      final caloriesFinder = find.widgetWithText(
        TextFormField,
        'Calories (kcal) *',
      );
      final proteinFinder = find.widgetWithText(TextFormField, 'Protein (g) *');
      final carbsFinder = find.widgetWithText(
        TextFormField,
        'Carbohydrates (g) *',
      );
      final fatFinder = find.widgetWithText(TextFormField, 'Fat (g) *');
      final fiberFinder = find.widgetWithText(TextFormField, 'Fiber (g)');
      final sugarFinder = find.widgetWithText(TextFormField, 'Sugar (g)');
      final saturatedFinder = find.widgetWithText(
        TextFormField,
        'Saturated fat (g)',
      );

      final wideCalories = tester.getRect(caloriesFinder);
      final wideProtein = tester.getRect(proteinFinder);
      final wideCarbs = tester.getRect(carbsFinder);
      final wideFat = tester.getRect(fatFinder);
      final wideFiber = tester.getRect(fiberFinder);
      final wideSugar = tester.getRect(sugarFinder);
      final wideSaturated = tester.getRect(saturatedFinder);

      expect(wideCalories.top, closeTo(wideProtein.top, 0.5));
      expect(
        wideProtein.left - wideCalories.right,
        closeTo(AppSpacing.md, 0.5),
      );
      expect(wideCalories.width, closeTo(wideProtein.width, 0.5));

      expect(wideCarbs.top, closeTo(wideFat.top, 0.5));
      expect(wideFat.left - wideCarbs.right, closeTo(AppSpacing.md, 0.5));
      expect(
        wideCarbs.top - wideCalories.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );

      expect(wideFiber.top, closeTo(wideSugar.top, 0.5));
      expect(wideSugar.left - wideFiber.right, closeTo(AppSpacing.md, 0.5));
      expect(wideSaturated.width, closeTo(wideFiber.width, 0.5));
      expect(
        wideSaturated.top - wideFiber.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );

      // Left-column validation error keeps the right-column field top-aligned.
      await _enterForm(tester, 'Calories (kcal) *', '.');
      await tester.pump();
      expect(
        tester.getRect(caloriesFinder).top,
        closeTo(tester.getRect(proteinFinder).top, 0.5),
      );
      expect(tester.takeException(), isNull);

      // Narrow screen falls back to single-column stacking without overflow.
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('narrow_nutrition_app'),
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      final narrowCalories = tester.getRect(caloriesFinder);
      final narrowProtein = tester.getRect(proteinFinder);
      final narrowFiber = tester.getRect(fiberFinder);
      final narrowSugar = tester.getRect(sugarFinder);
      expect(
        narrowProtein.top - narrowCalories.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(narrowCalories.left, closeTo(narrowProtein.left, 0.5));
      expect(
        narrowSugar.top - narrowFiber.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(tester.takeException(), isNull);

      // Wide screen with enlarged text scale (> 1.35) falls back to single column cleanly.
      tester.view.physicalSize = const Size(1024, 800);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('scaled_wide_nutrition_app'),
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      final scaledCalories = tester.getRect(caloriesFinder);
      final scaledProtein = tester.getRect(proteinFinder);
      expect(
        scaledProtein.top - scaledCalories.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'optional servings card spaces dynamic rows, separates Add serving and Remove buttons, hides idle counter, and configures hints/keyboard',
    (tester) async {
      final repository = _FakeCustomFoods();
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      final addServing = find.text('Add serving');
      await tester.ensureVisible(addServing);
      await tester.pumpAndSettle();
      await tester.tap(addServing);
      await tester.pumpAndSettle();

      final row1 = find.byKey(const ValueKey('serving_row_serving-1'));
      final row1Label = find.descendant(
        of: row1,
        matching: find.widgetWithText(TextFormField, 'Serving name'),
      );
      final row1Weight = find.descendant(
        of: row1,
        matching: find.widgetWithText(TextFormField, 'Weight (g)'),
      );
      final row1Remove = find.byTooltip('Remove serving 1');

      expect(row1Label, findsOneWidget);
      expect(row1Weight, findsOneWidget);
      expect(row1Remove, findsOneWidget);

      // OS-02: Serving name counter is hidden when empty & unfocused, visible on focus / >=80%.
      expect(find.text('0/80'), findsNothing);
      await tester.ensureVisible(row1Label);
      await tester.pumpAndSettle();
      await tester.tap(row1Label);
      await tester.pumpAndSettle();
      expect(find.text('0/80'), findsOneWidget);

      await tester.enterText(row1Label, 's' * 64);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.text('64/80'), findsOneWidget);

      await tester.enterText(row1Label, '');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.text('0/80'), findsNothing);

      // OS-05: Serving hints, capitalization, and single-row keyboard actions.
      final labelTextField = tester.widget<TextField>(
        find.descendant(of: row1Label, matching: find.byType(TextField)),
      );
      final labelEditable = tester.widget<EditableText>(
        find.descendant(of: row1Label, matching: find.byType(EditableText)),
      );
      final weightTextField = tester.widget<TextField>(
        find.descendant(of: row1Weight, matching: find.byType(TextField)),
      );
      final weightEditable = tester.widget<EditableText>(
        find.descendant(of: row1Weight, matching: find.byType(EditableText)),
      );
      expect(labelTextField.decoration?.hintText, 'e.g. 1 bowl');
      expect(labelEditable.textInputAction, TextInputAction.next);
      expect(labelEditable.textCapitalization, TextCapitalization.sentences);
      expect(weightTextField.decoration?.hintText, 'e.g. 50');
      expect(weightEditable.textInputAction, TextInputAction.done);

      // OS-01 & OS-02: Explicit spacing inside row, before Remove, and before Add serving.
      await tester.ensureVisible(addServing);
      await tester.pumpAndSettle();
      final labelRect = tester.getRect(row1Label);
      final weightRect = tester.getRect(row1Weight);
      final removeRect = tester.getRect(row1Remove);
      final addRect = tester.getRect(addServing);
      expect(
        weightRect.top - labelRect.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(
        removeRect.left - weightRect.right,
        greaterThanOrEqualTo(AppSpacing.sm),
      );
      expect(
        addRect.top - weightRect.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );

      // Error below Weight (g) still does not collide with Add serving.
      await tester.enterText(row1Label, '1 bowl');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save food'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a weight in grams.'), findsOneWidget);
      expect(
        tester.getRect(addServing).top - tester.getRect(row1Weight).bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );

      // Add a second serving row: distinguishable tooltips, inter-row gap, updated keyboard actions.
      await tester.ensureVisible(addServing);
      await tester.pumpAndSettle();
      await tester.tap(addServing);
      await tester.pumpAndSettle();

      final row2 = find.byKey(const ValueKey('serving_row_serving-2'));
      final row2Label = find.descendant(
        of: row2,
        matching: find.widgetWithText(TextFormField, 'Serving name'),
      );
      final row2Weight = find.descendant(
        of: row2,
        matching: find.widgetWithText(TextFormField, 'Weight (g)'),
      );
      expect(find.byTooltip('Remove serving 1'), findsOneWidget);
      expect(find.byTooltip('Remove serving 2'), findsOneWidget);
      expect(
        tester.getRect(row2Label).top - tester.getRect(row1Weight).bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(
        tester.getRect(addServing).top - tester.getRect(row2Weight).bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );

      final row1WeightEditable = tester.widget<EditableText>(
        find.descendant(of: row1Weight, matching: find.byType(EditableText)),
      );
      final row2WeightEditable = tester.widget<EditableText>(
        find.descendant(of: row2Weight, matching: find.byType(EditableText)),
      );
      expect(row1WeightEditable.textInputAction, TextInputAction.next);
      expect(row2WeightEditable.textInputAction, TextInputAction.done);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'optional servings cross-validates paired fields, enforces weight bounds, ignores empty rows, and shows live off-screen Save validation summary',
    (tester) async {
      final repository = _FakeCustomFoods();
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: CustomFoodFormPage(repository: repository),
          ),
        );
        await tester.pumpAndSettle();

        // Fill macros while leaving Food name * blank (off-screen at bottom).
        await _enterForm(tester, 'Calories (kcal) *', '120');
        await _enterForm(tester, 'Protein (g) *', '8');
        await _enterForm(tester, 'Carbohydrates (g) *', '15');
        await _enterForm(tester, 'Fat (g) *', '4');

        Future<void> tapSave() async {
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text('Save food'),
            250,
            scrollable: _verticalScrollable(),
          );
          await tester.ensureVisible(find.text('Save food'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Save food'));
          await tester.pumpAndSettle();
        }

        // OS-03: Off-screen invalid fields produce live-region summary near Save food.
        await tapSave();
        final summaryFinder = find.text('Review the highlighted fields above.');
        expect(summaryFinder, findsOneWidget);
        final semanticsNode = tester.getSemantics(summaryFinder);
        expect(semanticsNode.flagsCollection.isLiveRegion, isTrue);
        expect(repository.created, isEmpty);

        // Correcting Food name * immediately clears the summary.
        await _enterForm(tester, 'Food name *', 'Chickpea curry');
        await tester.pump();
        expect(summaryFinder, findsNothing);

        // OS-04 & OS-05: Add serving row and test numeric bounds + paired revalidation.
        final addServing = find.text('Add serving');
        await tester.ensureVisible(addServing);
        await tester.pumpAndSettle();
        await tester.tap(addServing);
        await tester.pumpAndSettle();

        final row1 = find.byKey(const ValueKey('serving_row_serving-1'));
        final row1Label = find.descendant(
          of: row1,
          matching: find.widgetWithText(TextFormField, 'Serving name'),
        );
        final row1Weight = find.descendant(
          of: row1,
          matching: find.widgetWithText(TextFormField, 'Weight (g)'),
        );

        // Incomplete '.', zero '0', and overflow/over-20000 weights show distinct errors.
        await tester.ensureVisible(row1Weight);
        await tester.pumpAndSettle();
        await tester.enterText(row1Weight, '.');
        await tester.pump();
        expect(
          find.text('Enter a valid weight greater than 0.'),
          findsOneWidget,
        );

        await tester.enterText(row1Weight, '0');
        await tester.pump();
        expect(find.text('Enter a weight greater than 0.'), findsOneWidget);

        await tester.enterText(row1Weight, '9' * 310);
        await tester.pump();
        expect(find.text('Enter 20,000 g or less.'), findsOneWidget);

        await tester.enterText(row1Weight, '20000.5');
        await tester.pump();
        expect(find.text('Enter 20,000 g or less.'), findsOneWidget);

        await tester.enterText(row1Weight, '125');
        await tester.pump();
        expect(find.text('Enter 20,000 g or less.'), findsNothing);

        // Trigger missing serving name error, then clear Weight (g) -> stale label error clears immediately.
        await tapSave();
        expect(find.text('Enter a serving name.'), findsOneWidget);
        expect(summaryFinder, findsOneWidget);
        await tester.ensureVisible(row1Weight);
        await tester.pumpAndSettle();
        await tester.enterText(row1Weight, '');
        await tester.pump();
        expect(find.text('Enter a serving name.'), findsNothing);
        expect(summaryFinder, findsNothing);

        // Enter Serving name, trigger missing weight error, then clear Serving name -> stale weight error clears immediately.
        await tester.ensureVisible(row1Label);
        await tester.pumpAndSettle();
        await tester.enterText(row1Label, '1 cup');
        await tester.pump();
        await tapSave();
        expect(find.text('Enter a weight in grams.'), findsOneWidget);
        expect(summaryFinder, findsOneWidget);
        await tester.ensureVisible(row1Label);
        await tester.pumpAndSettle();
        await tester.enterText(row1Label, '');
        await tester.pump();
        expect(find.text('Enter a weight in grams.'), findsNothing);
        expect(summaryFinder, findsNothing);

        // Leave row 1 empty, add row 2 with valid data, and save -> empty row ignored & valid serving persists.
        await tester.ensureVisible(addServing);
        await tester.pumpAndSettle();
        await tester.tap(addServing);
        await tester.pumpAndSettle();
        final row2 = find.byKey(const ValueKey('serving_row_serving-2'));
        final row2Label = find.descendant(
          of: row2,
          matching: find.widgetWithText(TextFormField, 'Serving name'),
        );
        final row2Weight = find.descendant(
          of: row2,
          matching: find.widgetWithText(TextFormField, 'Weight (g)'),
        );
        await tester.ensureVisible(row2Label);
        await tester.pumpAndSettle();
        await tester.enterText(row2Label, ' 1 spoon ');
        await tester.pump();
        await tester.ensureVisible(row2Weight);
        await tester.pumpAndSettle();
        await tester.enterText(row2Weight, '15.5');
        await tester.pump();

        await tapSave();
        expect(summaryFinder, findsNothing);
        expect(repository.created, hasLength(1));
        expect(repository.created.single.servings, hasLength(1));
        expect(repository.created.single.servings.single.label, '1 spoon');
        expect(repository.created.single.servings.single.weightGrams, 15.5);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'optional servings updates subtitle, enforces 48 px Add serving target, and adapts serving row layout by width and text scale',
    (tester) async {
      final repository = _FakeCustomFoods();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Wide screen: updated subtitle, 48 px Add serving target, and two-column serving rows.
      tester.view.physicalSize = const Size(1024, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Add portions like 1 bowl or 1 scoop. You can always log in grams.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Define common portions; users can always enter grams.'),
        findsNothing,
      );

      final addServingFinder = find.widgetWithText(TextButton, 'Add serving');
      await tester.ensureVisible(addServingFinder);
      await tester.pumpAndSettle();
      final addServingButton = tester.widget<TextButton>(addServingFinder);
      expect(
        addServingButton.style?.minimumSize?.resolve(const <WidgetState>{}),
        const Size(AppSizes.minimumTapTarget, AppSizes.minimumTapTarget),
      );
      expect(
        addServingButton.style?.tapTargetSize,
        MaterialTapTargetSize.padded,
      );
      expect(
        tester.getRect(addServingFinder).height,
        greaterThanOrEqualTo(AppSizes.minimumTapTarget),
      );

      await tester.tap(addServingFinder);
      await tester.pumpAndSettle();
      await tester.ensureVisible(addServingFinder);
      await tester.pumpAndSettle();
      await tester.tap(addServingFinder);
      await tester.pumpAndSettle();

      final row1 = find.byKey(const ValueKey('serving_row_serving-1'));
      final row1Label = find.descendant(
        of: row1,
        matching: find.widgetWithText(TextFormField, 'Serving name'),
      );
      final row1Weight = find.descendant(
        of: row1,
        matching: find.widgetWithText(TextFormField, 'Weight (g)'),
      );
      final row1Remove = find.byTooltip('Remove serving 1');

      final row2 = find.byKey(const ValueKey('serving_row_serving-2'));
      final row2Label = find.descendant(
        of: row2,
        matching: find.widgetWithText(TextFormField, 'Serving name'),
      );
      final row2Weight = find.descendant(
        of: row2,
        matching: find.widgetWithText(TextFormField, 'Weight (g)'),
      );

      final wideLabel1 = tester.getRect(row1Label);
      final wideWeight1 = tester.getRect(row1Weight);
      final wideRemove1 = tester.getRect(row1Remove);
      final wideLabel2 = tester.getRect(row2Label);
      expect(wideLabel1.top, closeTo(wideWeight1.top, 0.5));
      expect(wideLabel1.top, closeTo(wideRemove1.top, 0.5));
      expect(wideWeight1.left - wideLabel1.right, closeTo(AppSpacing.md, 0.5));
      expect(wideRemove1.left - wideWeight1.right, closeTo(AppSpacing.sm, 0.5));
      expect(wideLabel1.width, greaterThan(wideWeight1.width));
      expect(
        wideLabel2.top - wideLabel1.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(
        tester.getRect(addServingFinder).top -
            tester.getRect(row2Weight).bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(tester.takeException(), isNull);

      // Narrow screen stacks serving name above weight + remove without overflow.
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('narrow_serving_layout_app'),
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(addServingFinder);
      await tester.pumpAndSettle();
      await tester.tap(addServingFinder);
      await tester.pumpAndSettle();

      final narrowLabel1 = tester.getRect(row1Label);
      final narrowWeight1 = tester.getRect(row1Weight);
      final narrowRemove1 = tester.getRect(row1Remove);
      expect(
        narrowWeight1.top - narrowLabel1.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(
        narrowRemove1.left - narrowWeight1.right,
        greaterThanOrEqualTo(AppSpacing.sm),
      );
      expect(tester.takeException(), isNull);

      // Wide screen with enlarged text scale (> 1.35) falls back to stacked serving layout cleanly.
      tester.view.physicalSize = const Size(1024, 900);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('scaled_wide_serving_layout_app'),
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(addServingFinder);
      await tester.pumpAndSettle();
      await tester.tap(addServingFinder);
      await tester.pumpAndSettle();

      final scaledLabel1 = tester.getRect(row1Label);
      final scaledWeight1 = tester.getRect(row1Weight);
      expect(
        scaledWeight1.top - scaledLabel1.bottom,
        greaterThanOrEqualTo(AppSpacing.md),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom food save action shows Saving… with spinner, styles error banner with errorContainer, and respects bottom SafeArea inset',
    (tester) async {
      final repository = _FakeCustomFoods();
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(padding: const EdgeInsets.only(bottom: 34)),
              child: child!,
            ),
            home: CustomFoodFormPage(repository: repository),
          ),
        );
        await tester.pumpAndSettle();

        final formSafeAreaFinder = find.ancestor(
          of: find.byType(Form),
          matching: find.byType(SafeArea),
        );
        expect(formSafeAreaFinder, findsOneWidget);
        expect(tester.widget<SafeArea>(formSafeAreaFinder).bottom, isTrue);

        await _enterForm(tester, 'Food name *', 'Masoor dal');
        await _enterForm(tester, 'Calories (kcal) *', '115');
        await _enterForm(tester, 'Protein (g) *', '9');
        await _enterForm(tester, 'Carbohydrates (g) *', '20');
        await _enterForm(tester, 'Fat (g) *', '0.5');

        final saveButton = find.byType(FilledButton);
        await tester.scrollUntilVisible(
          saveButton,
          250,
          scrollable: _verticalScrollable(),
        );
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();

        // Bottom SafeArea keeps Save food clear of the 34 px system inset.
        expect(tester.getRect(saveButton).bottom, lessThanOrEqualTo(640 - 34));

        // Pending save displays Saving… alongside CircularProgressIndicator and blocks duplicate submit.
        final pending = Completer<CustomFoodResult<FoodItem>>();
        repository.pendingCreate = pending;
        await tester.tap(saveButton);
        await tester.pump();

        expect(
          find.descendant(of: saveButton, matching: find.text('Saving…')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: saveButton,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .getSemantics(find.text('Saving…'))
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        await tester.tap(saveButton);
        await tester.pump();
        expect(repository.created, isEmpty);

        // Failed save renders an errorContainer banner with readable onErrorContainer foreground.
        pending.complete(
          const CustomFoodFailure(CustomFoodFailureKind.unavailable),
        );
        repository.pendingCreate = null;
        await tester.pumpAndSettle();

        final errorMessageFinder = find.text(
          'Food could not be saved. Your entries are still here; try again.',
        );
        expect(errorMessageFinder, findsOneWidget);
        final bannerFinder = find.ancestor(
          of: errorMessageFinder,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).color ==
                    AppTheme.light.colorScheme.errorContainer,
          ),
        );
        expect(bannerFinder, findsOneWidget);
        expect(
          tester.widget<Text>(errorMessageFinder).style?.color,
          AppTheme.light.colorScheme.onErrorContainer,
        );
        expect(
          tester
              .widget<Icon>(
                find.descendant(
                  of: bannerFinder,
                  matching: find.byIcon(Icons.error_outline),
                ),
              )
              .color,
          AppTheme.light.colorScheme.onErrorContainer,
        );
        expect(
          tester.getSemantics(errorMessageFinder).flagsCollection.isLiveRegion,
          isTrue,
        );

        // Form values remain intact for clean retry.
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        await tester.tap(saveButton);
        await tester.pumpAndSettle();
        expect(repository.created, hasLength(1));
        expect(repository.created.single.englishName, 'Masoor dal');
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'daily meals header aligns with NutritionPage gutters, highlights Today vs selected date, and adapts at narrow/scaled widths',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final pastDate = DateTime(2026, 12, 3);
      final semanticsHandle = tester.ensureSemantics();
      try {
        // 1. Mobile width inside NutritionPage: horizontal gutters match SectionSwitcher & Nutrition heading (AppSpacing.md = 16 px).
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final meals = _FakeMeals();
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: NutritionPage(
                  repository: const _SampleFoodsRepository(),
                  mealRepository: meals,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nutrition_section_meals')));
        await tester.pumpAndSettle();

        final switcherRect = tester.getRect(
          find.byKey(const Key('nutrition_section_switcher')),
        );
        final headingRect = tester.getRect(
          find.byKey(const Key('nutrition_page_heading')),
        );
        final dateCardRect = tester.getRect(
          find.byKey(const Key('daily_meals_date_card')),
        );
        expect(dateCardRect.left, closeTo(headingRect.left, 0.5));
        expect(dateCardRect.left, closeTo(switcherRect.left, 0.5));
        expect(dateCardRect.left, closeTo(AppSpacing.md, 0.5));
        expect(dateCardRect.right, closeTo(390 - AppSpacing.md, 0.5));

        final formattedToday = MaterialLocalizations.of(
          tester.element(find.byType(daily_meals.DailyMealsPage)),
        ).formatMediumDate(today);
        expect(
          find.descendant(
            of: find.byKey(const Key('daily_meals_date_card')),
            matching: find.text('Today'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('daily_meals_date_card')),
            matching: find.text(formattedToday),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('daily_meals_date_card')),
            matching: find.text('Meals'),
          ),
          findsNothing,
        );

        final summaryRect = tester.getRect(
          find.byKey(const Key('daily_meals_date_summary')),
        );
        final chooseDateFinder = find.byKey(
          const Key('daily_meals_choose_date'),
        );
        final chooseDateRect = tester.getRect(chooseDateFinder);
        expect(
          chooseDateRect.height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        if (chooseDateRect.left >= summaryRect.right) {
          expect(
            chooseDateRect.left - summaryRect.right,
            greaterThanOrEqualTo(AppSpacing.md - 0.5),
          );
        } else {
          expect(
            chooseDateRect.top - summaryRect.bottom,
            greaterThanOrEqualTo(AppSpacing.sm - 0.5),
          );
          expect(
            chooseDateRect.right,
            lessThanOrEqualTo(dateCardRect.right - AppSpacing.md + 0.5),
          );
        }
        expect(
          find.descendant(
            of: chooseDateFinder,
            matching: find.byIcon(Icons.calendar_month_outlined),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: chooseDateFinder,
            matching: find.text('Choose date'),
          ),
          findsOneWidget,
        );

        final todayHeaderFinder = find.descendant(
          of: find.byKey(const Key('daily_meals_date_summary')),
          matching: find.bySemanticsLabel('Today'),
        );
        expect(
          tester.getSemantics(todayHeaderFinder).flagsCollection.isHeader,
          isTrue,
        );

        // 1b. Breakpoint width (600 px): uses AppSpacing.lg (24 px) and keeps Daily Meals aligned with NutritionPage.
        tester.view.physicalSize = const Size(600, 844);
        await tester.pumpAndSettle();
        final tabletSwitcherRect = tester.getRect(
          find.byKey(const Key('nutrition_section_switcher')),
        );
        final tabletHeadingRect = tester.getRect(
          find.byKey(const Key('nutrition_page_heading')),
        );
        final tabletDateCardRect = tester.getRect(
          find.byKey(const Key('daily_meals_date_card')),
        );
        expect(tabletDateCardRect.left, closeTo(tabletHeadingRect.left, 0.5));
        expect(tabletDateCardRect.left, closeTo(tabletSwitcherRect.left, 0.5));
        expect(tabletDateCardRect.left, closeTo(AppSpacing.lg, 0.5));
        expect(tabletDateCardRect.right, closeTo(600 - AppSpacing.lg, 0.5));

        // 2. Desktop width (> AppSizes.pageContentWide): preserves centered 840 px maxWidth alignment and inline spacing.
        tester.view.physicalSize = const Size(1280, 900);
        await tester.pumpAndSettle();
        final wideHeadingRect = tester.getRect(
          find.byKey(const Key('nutrition_page_heading')),
        );
        final wideDateCardRect = tester.getRect(
          find.byKey(const Key('daily_meals_date_card')),
        );
        final wideSummaryRect = tester.getRect(
          find.byKey(const Key('daily_meals_date_summary')),
        );
        final wideChooseDateRect = tester.getRect(chooseDateFinder);
        expect(
          wideDateCardRect.width,
          lessThanOrEqualTo(AppSizes.pageContentWide + 0.5),
        );
        expect(wideDateCardRect.left, closeTo(wideHeadingRect.left, 0.5));
        expect(wideDateCardRect.right, closeTo(wideHeadingRect.right, 0.5));
        expect(
          wideChooseDateRect.left - wideSummaryRect.right,
          greaterThanOrEqualTo(AppSpacing.md - 0.5),
        );
        expect(
          wideChooseDateRect.center.dy,
          closeTo(wideSummaryRect.center.dy, 1.5),
        );

        // 3. Past date on narrow 320 px viewport with 2.0x text scale in light & dark themes.
        tester.view.physicalSize = const Size(320, 640);
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
                home: daily_meals.DailyMealsPage(
                  repository: _FakeMeals(),
                  foodRepository: const _SampleFoodsRepository(),
                  date: pastDate,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final displayedPastDate = MaterialLocalizations.of(
            tester.element(find.byType(daily_meals.DailyMealsPage)),
          ).formatMediumDate(pastDate);
          expect(find.text(displayedPastDate), findsOneWidget);
          expect(find.text('Selected date'), findsOneWidget);
          expect(find.text('Today'), findsNothing);
          expect(find.text('Choose date'), findsOneWidget);
          expect(find.text('Nothing logged for this day'), findsOneWidget);
          expect(find.text('0 entries · 0 kcal'), findsNothing);
          expect(
            find.text('Your daily meal groups are ready when you are.'),
            findsNothing,
          );

          final pastHeaderFinder = find.descendant(
            of: find.byKey(const Key('daily_meals_date_summary')),
            matching: find.bySemanticsLabel(displayedPastDate),
          );
          expect(
            tester.getSemantics(pastHeaderFinder).flagsCollection.isHeader,
            isTrue,
          );
          final cardBounds = tester.getRect(
            find.byKey(const Key('daily_meals_date_card')),
          );
          final buttonBounds = tester.getRect(chooseDateFinder);
          expect(cardBounds.left, closeTo(AppSpacing.md, 0.5));
          expect(cardBounds.right, closeTo(320 - AppSpacing.md, 0.5));
          expect(buttonBounds.right, lessThanOrEqualTo(cardBounds.right + 0.5));
          expect(
            buttonBounds.height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(tester.takeException(), isNull);
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'daily meals date picker shares selected date with Overview, bounds lastDate to today, and reloads on repository or refreshVersion updates',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final targetDate = today.day > 1
          ? DateTime(today.year, today.month, 1)
          : DateTime(today.year, today.month, 0);

      final mealsRepoA = _CountingMeals()
        ..entries.add(
          _entry(
            MealType.breakfast,
            date: targetDate,
            foodName: 'Repo A Oatmeal',
          ),
        );
      final mealsRepoB = _CountingMeals()
        ..entries.add(
          _entry(MealType.dinner, date: targetDate, foodName: 'Repo B Lentils'),
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: NutritionPage(
                repository: const _SampleFoodsRepository(),
                mealRepository: mealsRepoA,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Meals, open date picker, verify lastDate == today, and select targetDate.
      await tester.tap(find.byKey(const Key('nutrition_section_meals')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_meals_choose_date')));
      await tester.pumpAndSettle();

      final picker = tester.widget<CalendarDatePicker>(
        find.byType(CalendarDatePicker),
      );
      expect(stepsCalendarDate(picker.lastDate), stepsCalendarDate(today));

      if (today.day == 1) {
        await tester.tap(
          find.descendant(
            of: find.byType(CalendarDatePicker),
            matching: find.byIcon(Icons.chevron_left),
          ),
        );
        await tester.pumpAndSettle();
      }
      final targetDayFinder = find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('${targetDate.day}'),
      );
      await tester.ensureVisible(targetDayFinder);
      await tester.pumpAndSettle();
      await tester.tap(targetDayFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      final formattedTargetDate = MaterialLocalizations.of(
        tester.element(find.byType(daily_meals.DailyMealsPage)),
      ).formatMediumDate(targetDate);
      expect(find.text(formattedTargetDate), findsOneWidget);
      expect(find.text('Repo A Oatmeal'), findsOneWidget);
      expect(find.text('1 meal entry'), findsOneWidget);
      expect(find.text('70 kcal'), findsWidgets);

      // Overview tab immediately reflects the exact same selected date.
      await tester.tap(find.byKey(const Key('nutrition_section_overview')));
      await tester.pumpAndSettle();
      expect(find.text(formattedTargetDate), findsOneWidget);
      expect(find.text('Selected date'), findsOneWidget);

      // Standalone DailyMealsPage reloads on repository swap without refreshVersion change,
      // and reloads on refreshVersion increment.
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            home: daily_meals.DailyMealsPage(
              repository: mealsRepoA,
              foodRepository: const _SampleFoodsRepository(),
              date: targetDate,
              refreshVersion: 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Repo A Oatmeal'), findsOneWidget);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            home: daily_meals.DailyMealsPage(
              repository: mealsRepoB,
              foodRepository: const _SampleFoodsRepository(),
              date: targetDate,
              refreshVersion: 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Repo A Oatmeal'), findsNothing);
      expect(find.text('Repo B Lentils'), findsOneWidget);

      final callsBeforeRefresh = mealsRepoB.listCalls;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            home: daily_meals.DailyMealsPage(
              repository: mealsRepoB,
              foodRepository: const _SampleFoodsRepository(),
              date: targetDate,
              refreshVersion: 1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(mealsRepoB.listCalls, greaterThan(callsBeforeRefresh));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'daily meals loading and unavailable states use standardized FitTrack components and live-region semantics',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final pending = Completer<MealRepositoryResult<List<MealEntry>>>();
        final meals = _FakeMeals()..pendingList = pending;

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: daily_meals.DailyMealsPage(
                repository: meals,
                foodRepository: const _SampleFoodsRepository(),
                date: DateTime(2026, 12, 3),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(AppLoadingIndicator), findsOneWidget);
        expect(find.text('Loading meals…'), findsOneWidget);
        expect(
          tester
              .getSemantics(find.byType(AppLoadingIndicator))
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        expect(find.text('Meals are unavailable'), findsNothing);
        expect(find.text('Nothing logged for this day'), findsNothing);
        expect(find.text('Log a food'), findsNothing);
        for (final meal in MealType.values) {
          expect(
            find.byKey(ValueKey('daily_meals_add_${meal.id}')),
            findsNothing,
          );
          expect(
            find.byKey(ValueKey('daily_meals_card_add_${meal.id}')),
            findsNothing,
          );
        }

        meals.pendingList = null;
        pending.complete(
          const MealRepositoryFailure(MealRepositoryFailureKind.unavailable),
        );
        await tester.pumpAndSettle();

        final unavailableCard = find.byKey(
          const Key('daily_meals_unavailable_card'),
        );
        expect(unavailableCard, findsOneWidget);
        expect(find.text('Log a food'), findsNothing);
        for (final meal in MealType.values) {
          expect(
            find.byKey(ValueKey('daily_meals_add_${meal.id}')),
            findsNothing,
          );
          expect(
            find.byKey(ValueKey('daily_meals_card_add_${meal.id}')),
            findsNothing,
          );
        }
        expect(
          find.ancestor(
            of: find.text('Meals are unavailable'),
            matching: find.byType(AppCard),
          ),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
        expect(find.byIcon(Icons.no_food_outlined), findsNothing);
        final unavailableLiveRegion = find.ancestor(
          of: unavailableCard,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.container &&
                (widget.properties.liveRegion ?? false),
          ),
        );
        expect(unavailableLiveRegion, findsOneWidget);
        final unavailableSemantics = tester.widget<Semantics>(
          unavailableLiveRegion,
        );
        expect(unavailableSemantics.container, isTrue);
        expect(unavailableSemantics.properties.liveRegion, isTrue);
        expect(
          tester
              .getSemantics(unavailableLiveRegion)
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );

        final retryButton = find.text('Retry');
        await tester.ensureVisible(retryButton);
        await tester.pumpAndSettle();
        await tester.tap(retryButton);
        await tester.pumpAndSettle();
        expect(find.text('Nothing logged for this day'), findsOneWidget);
        expect(find.text('Log a food'), findsNothing);
        expect(find.byKey(const Key('daily_meals_log_food')), findsNothing);
        for (final meal in MealType.values) {
          expect(
            find.byKey(ValueKey('daily_meals_add_${meal.id}')),
            findsOneWidget,
          );
          expect(
            find.byKey(ValueKey('daily_meals_card_add_${meal.id}')),
            findsOneWidget,
          );
        }
        expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'daily meals removes Log a food, promotes tonal meal actions across breakpoints, and preserves availability & semantics',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        // 1. Null repository shows unavailable state and hides all meal actions.
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: daily_meals.DailyMealsPage(
                foodRepository: const _SampleFoodsRepository(),
                date: DateTime(2026, 12, 3),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('daily_meals_unavailable_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('daily_meals_log_food')), findsNothing);
        expect(find.text('Log a food'), findsNothing);
        for (final meal in MealType.values) {
          expect(
            find.byKey(ValueKey('daily_meals_add_${meal.id}')),
            findsNothing,
          );
          expect(
            find.byKey(ValueKey('daily_meals_card_add_${meal.id}')),
            findsNothing,
          );
        }
        expect(find.byType(MealEntryFormPage), findsNothing);

        // 2. Loaded empty day at 390 px: no Log a food, updated empty copy, titleMedium heading,
        // 2x2 tonal grid, AppIconSizes.standard icons, and distinct action semantics.
        final targetDate = DateTime(2026, 12, 3);
        final meals = _FakeMeals();
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: const ValueKey('meals_selection_pass1_mobile'),
              theme: AppTheme.light,
              home: daily_meals.DailyMealsPage(
                repository: meals,
                foodRepository: const _SampleFoodsRepository(),
                date: targetDate,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('daily_meals_log_food')), findsNothing);
        expect(find.text('Log a food'), findsNothing);

        final dateCardRect = tester.getRect(
          find.byKey(const Key('daily_meals_date_card')),
        );
        final emptyCardFinder = find.byKey(const Key('daily_meals_empty_card'));
        final iconWellFinder = find.byKey(
          const Key('daily_meals_empty_icon_well'),
        );
        final startHeadingFinder = find.text('Choose a meal to start');
        final emptyRect = tester.getRect(emptyCardFinder);
        final iconWellRect = tester.getRect(iconWellFinder);
        final emptyTitleRect = tester.getRect(
          find.text('Nothing logged for this day'),
        );
        final startHeadingRect = tester.getRect(startHeadingFinder);

        expect(
          emptyRect.top - dateCardRect.bottom,
          closeTo(AppSpacing.md, 0.5),
        );
        expect(
          startHeadingRect.top - emptyRect.bottom,
          closeTo(AppSpacing.md, 0.5),
        );
        expect(iconWellRect.width, AppSizes.compactIconWell);
        expect(iconWellRect.height, AppSizes.compactIconWell);
        expect(
          emptyTitleRect.left - iconWellRect.right,
          closeTo(AppSpacing.md, 0.5),
        );

        final restaurantIcon = tester.widget<FitTrackIcon>(
          find.descendant(
            of: iconWellFinder,
            matching: find.byType(FitTrackIcon),
          ),
        );
        expect(restaurantIcon.icon, Icons.restaurant_outlined);
        expect(restaurantIcon.role, AppIconRole.nutrition);
        expect(restaurantIcon.size, AppIconSizes.standard);
        final renderedIcon = tester.widget<Icon>(
          find.descendant(of: iconWellFinder, matching: find.byType(Icon)),
        );
        expect(renderedIcon.color, AppColors.deepCoral);
        expect(find.text('Pick a meal below to add an entry.'), findsOneWidget);
        expect(
          tester.getSemantics(emptyCardFinder).getSemanticsData().label,
          'Nothing logged for this day. Pick a meal below to add an entry.',
        );
        expect(find.byIcon(Icons.no_food_outlined), findsNothing);
        expect(find.textContaining('Log a food'), findsNothing);

        final headingWidget = tester.widget<Text>(startHeadingFinder);
        expect(
          headingWidget.style?.fontSize,
          AppTheme.light.textTheme.titleMedium?.fontSize,
        );
        expect(
          tester.getSemantics(startHeadingFinder).flagsCollection.isHeader,
          isTrue,
        );

        for (final meal in MealType.values) {
          final buttonFinder = find.byKey(
            ValueKey('daily_meals_add_${meal.id}'),
          );
          expect(buttonFinder, findsOneWidget);
          expect(find.widgetWithText(FilledButton, meal.label), findsOneWidget);
          final rect = tester.getRect(buttonFinder);
          expect(rect.height, greaterThanOrEqualTo(AppSizes.buttonHeight));
          final icon = tester.widget<Icon>(
            find.descendant(of: buttonFinder, matching: find.byType(Icon)),
          );
          expect(icon.size, AppIconSizes.standard);

          final topSemanticButton = find.descendant(
            of: find.byKey(const Key('daily_meals_quick_add_section')),
            matching: find.bySemanticsLabel('Add food to ${meal.label}'),
          );
          expect(topSemanticButton, findsOneWidget);
          final semanticsData = tester
              .getSemantics(topSemanticButton)
              .getSemanticsData();
          expect(semanticsData.flagsCollection.isButton, isTrue);
          expect(semanticsData.hasAction(SemanticsAction.tap), isTrue);

          // Distinguish button semantics from meal-group card header semantics and in-card add button.
          expect(find.bySemanticsLabel(meal.label), findsOneWidget);
          expect(
            tester
                .getSemantics(find.bySemanticsLabel(meal.label))
                .flagsCollection
                .isHeader,
            isTrue,
          );
          final cardAddFinder = find.byKey(
            ValueKey('daily_meals_card_add_${meal.id}'),
          );
          expect(cardAddFinder, findsOneWidget);
          expect(
            tester.widget<IconButton>(cardAddFinder).tooltip,
            'Add food to ${meal.label}',
          );
          final cardAddSemanticButton = find.descendant(
            of: cardAddFinder,
            matching: find.bySemanticsLabel('Add food to ${meal.label}'),
          );
          expect(cardAddSemanticButton, findsOneWidget);
          final cardAddSemantics = tester
              .getSemantics(cardAddSemanticButton)
              .getSemanticsData();
          expect(cardAddSemantics.flagsCollection.isButton, isTrue);
          expect(cardAddSemantics.hasAction(SemanticsAction.tap), isTrue);
          expect(
            find.descendant(
              of: cardAddFinder,
              matching: find.byTooltip('Add food to ${meal.label}'),
            ),
            findsOneWidget,
          );
          expect(find.byTooltip('Add food to ${meal.label}'), findsOneWidget);
          expect(
            find.bySemanticsLabel('Add food to ${meal.label}'),
            findsNWidgets(2),
          );
        }

        // 390 px uses a balanced 2x2 grid.
        final mobileBreakfast = tester.getRect(
          find.byKey(const ValueKey('daily_meals_add_breakfast')),
        );
        final mobileLunch = tester.getRect(
          find.byKey(const ValueKey('daily_meals_add_lunch')),
        );
        final mobileDinner = tester.getRect(
          find.byKey(const ValueKey('daily_meals_add_dinner')),
        );
        final mobileSnacks = tester.getRect(
          find.byKey(const ValueKey('daily_meals_add_snacks')),
        );
        expect(mobileBreakfast.top, closeTo(mobileLunch.top, 0.5));
        expect(mobileDinner.top, closeTo(mobileSnacks.top, 0.5));
        expect(mobileDinner.top, greaterThan(mobileBreakfast.bottom));
        expect(mobileBreakfast.width, closeTo(mobileLunch.width, 0.5));

        // 3. 520 px medium width also stays balanced 2x2 (no 3+1 orphan wrap).
        tester.view.physicalSize = const Size(520, 844);
        await tester.pumpAndSettle();
        final mediumBreakfast = tester.getRect(
          find.byKey(const ValueKey('daily_meals_add_breakfast')),
        );
        final mediumLunch = tester.getRect(
          find.byKey(const ValueKey('daily_meals_add_lunch')),
        );
        final mediumDinner = tester.getRect(
          find.byKey(const ValueKey('daily_meals_add_dinner')),
        );
        final mediumSnacks = tester.getRect(
          find.byKey(const ValueKey('daily_meals_add_snacks')),
        );
        expect(mediumBreakfast.top, closeTo(mediumLunch.top, 0.5));
        expect(mediumDinner.top, closeTo(mediumSnacks.top, 0.5));
        expect(mediumDinner.top, greaterThan(mediumBreakfast.bottom));

        // 4. 1280 px desktop width uses a balanced 4-action single row.
        tester.view.physicalSize = const Size(1280, 900);
        await tester.pumpAndSettle();
        final desktopRects = [
          for (final meal in MealType.values)
            tester.getRect(find.byKey(ValueKey('daily_meals_add_${meal.id}'))),
        ];
        for (final rect in desktopRects) {
          expect(rect.top, closeTo(desktopRects.first.top, 0.5));
          expect(rect.width, closeTo(desktopRects.first.width, 0.5));
        }

        // 5. Each meal action opens MealEntryFormPage with exact initialMealType & selected date.
        for (final meal in MealType.values) {
          final buttonFinder = find.byKey(
            ValueKey('daily_meals_add_${meal.id}'),
          );
          await tester.ensureVisible(buttonFinder);
          await tester.pumpAndSettle();
          await tester.tap(buttonFinder);
          await tester.pumpAndSettle();
          final form = tester.widget<MealEntryFormPage>(
            find.byType(MealEntryFormPage),
          );
          expect(form.initialMealType, meal);
          expect(stepsCalendarDate(form.date), stepsCalendarDate(targetDate));
          expect(find.text('Meal · ${meal.label}'), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
        }

        // 6. Narrow 320 px + 2.0x text scale in dark theme wraps cleanly without overflow.
        tester.view.physicalSize = const Size(320, 640);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: const ValueKey('meals_selection_pass1_narrow_dark'),
              theme: AppTheme.dark,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: daily_meals.DailyMealsPage(
                repository: meals,
                foodRepository: const _SampleFoodsRepository(),
                date: targetDate,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final darkIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const Key('daily_meals_empty_icon_well')),
            matching: find.byType(Icon),
          ),
        );
        expect(darkIcon.color, AppTheme.dark.colorScheme.tertiary);
        for (final meal in MealType.values) {
          final buttonFinder = find.byKey(
            ValueKey('daily_meals_add_${meal.id}'),
          );
          expect(buttonFinder, findsOneWidget);
          expect(tester.getRect(buttonFinder).right, lessThanOrEqualTo(320));
        }
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'meal entry context card shows selected meal immediately, updates on dropdown change, and preserves existing meal type when editing',
    (tester) async {
      final meals = _FakeMeals();
      final targetDate = DateTime(2026, 12, 3);

      // 1. Logging new Lunch entry shows Meal · Lunch immediately, then updates on dropdown change.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MealEntryFormPage(
            date: targetDate,
            repository: const _SampleFoodsRepository(),
            mealRepository: meals,
            initialMealType: MealType.lunch,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final displayedDate = MaterialLocalizations.of(
        tester.element(find.byType(MealEntryFormPage)),
      ).formatMediumDate(targetDate);
      expect(find.text('Meal date · $displayedDate'), findsOneWidget);
      expect(find.byKey(const Key('meal_entry_context_meal')), findsOneWidget);
      expect(find.text('Meal · Lunch'), findsOneWidget);

      final dropdown = find.byType(DropdownButtonFormField<MealType>);
      await tester.scrollUntilVisible(
        dropdown,
        250,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dinner').last);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('meal_entry_context_meal')),
        -250,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(
        find.byKey(const Key('meal_entry_context_meal')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Meal · Dinner'), findsOneWidget);
      expect(find.text('Meal · Lunch'), findsNothing);

      // 2. Editing an existing entry uses existing.mealType authoritatively in context card.
      final existingDinner = _entry(
        MealType.dinner,
        date: targetDate,
        foodName: 'Grilled salmon',
      );
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('meal_entry_edit_context'),
          theme: AppTheme.dark,
          home: MealEntryFormPage(
            date: targetDate,
            repository: const _SampleFoodsRepository(),
            mealRepository: meals,
            existing: existingDinner,
            initialMealType: MealType.breakfast,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Meal · Dinner'), findsOneWidget);
      expect(find.text('Meal · Breakfast'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'daily meals populated summary and meal groups format thousands, apply tabular figures, and merge semantics',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final now = DateTime.now().toUtc();
        final highEnergyEntry = MealEntry(
          id: '123e4567-e89b-42d3-a456-426614174095',
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
          foodId: 'banana',
          foodName: 'High energy platter',
          mealType: MealType.lunch,
          calendarDate: DateTime(2026, 12, 3),
          quantityGrams: 500,
          nutrition: FoodNutrition(
            caloriesKcal: 12345,
            proteinG: 120,
            carbohydratesG: 600,
            fatG: 80,
          ),
          createdAt: now,
          updatedAt: now,
        );
        final meals = _FakeMeals()..entries.add(highEnergyEntry);

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: daily_meals.DailyMealsPage(
                repository: meals,
                foodRepository: const _SampleFoodsRepository(),
                date: DateTime(2026, 12, 3),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final summaryCardFinder = find.byKey(
          const Key('daily_meals_summary_card'),
        );
        expect(summaryCardFinder, findsOneWidget);
        expect(find.text('1 meal entry'), findsOneWidget);
        expect(find.text('12,345 kcal'), findsAtLeastNWidgets(1));
        expect(find.text('1 · 12,345 kcal'), findsOneWidget);
        expect(find.text('Add food to a meal'), findsOneWidget);
        expect(
          tester.getSemantics(summaryCardFinder).getSemanticsData().label,
          '1 meal entry, 12,345 kcal logged',
        );
        expect(
          find.bySemanticsLabel('Lunch, 1 entry, 12,345 kcal'),
          findsOneWidget,
        );

        final summaryCaloriesText = tester.widget<Text>(
          find.descendant(
            of: summaryCardFinder,
            matching: find.text('12,345 kcal'),
          ),
        );
        expect(
          summaryCaloriesText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        final groupCaloriesText = tester.widget<Text>(
          find.text('1 · 12,345 kcal'),
        );
        expect(
          groupCaloriesText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Populated Lunch header avoids overlap at 390 px and uses AppIconRole.nutrition.
        final lunchCardFinder = find.byKey(
          const ValueKey('daily_meals_group_lunch'),
        );
        final lunchTitleRect = tester.getRect(
          find.descendant(of: lunchCardFinder, matching: find.text('Lunch')),
        );
        final lunchSummaryRect = tester.getRect(find.text('1 · 12,345 kcal'));
        if (lunchSummaryRect.left >= lunchTitleRect.right) {
          expect(
            lunchSummaryRect.center.dy,
            closeTo(lunchTitleRect.center.dy, 4),
          );
        } else {
          expect(
            lunchSummaryRect.top,
            greaterThanOrEqualTo(lunchTitleRect.bottom),
          );
        }
        final lunchCardIcon = tester.widget<FitTrackIcon>(
          find.descendant(
            of: lunchCardFinder,
            matching: find.byType(FitTrackIcon),
          ),
        );
        expect(lunchCardIcon.role, AppIconRole.nutrition);
        expect(lunchCardIcon.size, AppIconSizes.navigation);

        // Single-row populated header fits cleanly at 480 px / 1.0x even with Ahem metrics and 12,345 kcal.
        tester.view.physicalSize = const Size(480, 844);
        await tester.pumpAndSettle();
        final inlineLunchTitleRect = tester.getRect(
          find.descendant(of: lunchCardFinder, matching: find.text('Lunch')),
        );
        final inlineLunchSummaryRect = tester.getRect(
          find.text('1 · 12,345 kcal'),
        );
        expect(
          inlineLunchSummaryRect.left,
          greaterThan(inlineLunchTitleRect.right),
        );
        expect(
          inlineLunchSummaryRect.center.dy,
          closeTo(inlineLunchTitleRect.center.dy, 4),
        );
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();

        // Empty cards keep compact raised surface and zero trailing margin on Snacks.
        final emptyBreakfastCard = tester.widget<Card>(
          find.descendant(
            of: find.byKey(const ValueKey('daily_meals_group_breakfast')),
            matching: find.byType(Card),
          ),
        );
        expect(
          emptyBreakfastCard.color,
          AppTheme.light.extension<AppSurfaceColors>()!.raised,
        );
        final snacksCardFinder = find.descendant(
          of: find.byKey(const ValueKey('daily_meals_group_snacks')),
          matching: find.byType(Card),
        );
        expect(snacksCardFinder, findsOneWidget);
        final snacksCard = tester.widget<Card>(snacksCardFinder);
        final effectiveSnacksMargin =
            snacksCard.margin ??
            CardTheme.of(tester.element(snacksCardFinder)).margin;
        expect(effectiveSnacksMargin, EdgeInsets.zero);
        expect(
          tester.getRect(
            find
                .descendant(
                  of: snacksCardFinder,
                  matching: find.byType(Material),
                )
                .first,
          ),
          tester.getRect(snacksCardFinder),
        );
        expect(find.text('No foods logged for this meal.'), findsNWidgets(3));

        // Entry tile uses tabular _formatKcal and food-specific Edit/Delete semantics.
        final entryCaloriesText = tester.widget<Text>(
          find.descendant(
            of: lunchCardFinder,
            matching: find.text('12,345 kcal'),
          ),
        );
        expect(
          entryCaloriesText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
        final editSemantics = tester
            .getSemantics(find.bySemanticsLabel('Edit High energy platter'))
            .getSemanticsData();
        final deleteSemantics = tester
            .getSemantics(find.bySemanticsLabel('Delete High energy platter'))
            .getSemanticsData();
        expect(editSemantics.flagsCollection.isButton, isTrue);
        expect(editSemantics.hasAction(SemanticsAction.tap), isTrue);
        expect(deleteSemantics.flagsCollection.isButton, isTrue);
        expect(deleteSemantics.hasAction(SemanticsAction.tap), isTrue);

        // Desktop 1280 px keeps >= 48 px Edit and Delete tap targets.
        tester.view.physicalSize = const Size(1280, 900);
        await tester.pumpAndSettle();
        expect(
          tester
              .getRect(find.bySemanticsLabel('Edit High energy platter'))
              .height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          tester
              .getRect(find.bySemanticsLabel('Delete High energy platter'))
              .height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );

        // 430 px + 2.0x text scale stacks populated meal header cleanly without overflow.
        tester.view.physicalSize = const Size(430, 844);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: const ValueKey('meals_pass2_populated_430_2x'),
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: daily_meals.DailyMealsPage(
                repository: meals,
                foodRepository: const _SampleFoodsRepository(),
                date: DateTime(2026, 12, 3),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final stacked430Title = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey('daily_meals_group_lunch')),
            matching: find.text('Lunch'),
          ),
        );
        final stacked430Summary = tester.getRect(find.text('1 · 12,345 kcal'));
        expect(
          stacked430Summary.top,
          greaterThanOrEqualTo(stacked430Title.bottom),
        );
        expect(tester.takeException(), isNull);

        // Narrow 320 px + 2.0x text scale stacks populated meal header cleanly without overflow.
        tester.view.physicalSize = const Size(320, 640);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: const ValueKey('meals_pass2_populated_narrow'),
              theme: AppTheme.dark,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: daily_meals.DailyMealsPage(
                repository: meals,
                foodRepository: const _SampleFoodsRepository(),
                date: DateTime(2026, 12, 3),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final stacked320Title = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey('daily_meals_group_lunch')),
            matching: find.text('Lunch'),
          ),
        );
        final stacked320Summary = tester.getRect(find.text('1 · 12,345 kcal'));
        expect(
          stacked320Summary.top,
          greaterThanOrEqualTo(stacked320Title.bottom),
        );
        expect(find.text('1 meal entry'), findsOneWidget);
        expect(find.text('12,345 kcal'), findsAtLeastNWidgets(1));
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'daily meals in-card add actions open exact meal/date and delete dialog uses destructive styling',
    (tester) async {
      final targetDate = DateTime(2026, 12, 3);
      final meals = _FakeMeals()
        ..entries.add(
          _entry(
            MealType.breakfast,
            date: targetDate,
            foodName: 'Morning oats',
          ),
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: daily_meals.DailyMealsPage(
                repository: meals,
                foodRepository: const _SampleFoodsRepository(),
                date: targetDate,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // In-card add button for each meal opens MealEntryFormPage with exact MealType & date.
      for (final meal in MealType.values) {
        final addButton = find.byKey(
          ValueKey('daily_meals_card_add_${meal.id}'),
        );
        await tester.ensureVisible(addButton);
        await tester.pumpAndSettle();
        await tester.tap(addButton);
        await tester.pumpAndSettle();
        final form = tester.widget<MealEntryFormPage>(
          find.byType(MealEntryFormPage),
        );
        expect(form.initialMealType, meal);
        expect(stepsCalendarDate(form.date), stepsCalendarDate(targetDate));
        expect(find.text('Meal · ${meal.label}'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }

      // Delete confirmation uses colorScheme.error / onError and handles Cancel vs Confirm.
      final deleteButton = find.byKey(
        ValueKey('daily_meals_delete_${meals.entries.single.id}'),
      );
      await tester.ensureVisible(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();

      expect(find.text('Delete meal entry?'), findsOneWidget);
      final confirmDeleteButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Delete'),
      );
      expect(
        confirmDeleteButton.style?.backgroundColor?.resolve(const {}),
        AppTheme.light.colorScheme.error,
      );
      expect(
        confirmDeleteButton.style?.foregroundColor?.resolve(const {}),
        AppTheme.light.colorScheme.onError,
      );

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(meals.deleteCalls, 0);
      expect(find.text('Morning oats'), findsOneWidget);

      await tester.ensureVisible(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(meals.deleteCalls, 1);
      expect(find.text('Morning oats'), findsNothing);
      expect(find.text('Meal entry deleted.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Nutrition Overview refreshes after add, edit, and delete from Meals, and ignores canceled form navigation',
    (tester) async {
      final meals = _CountingMeals();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: NutritionPage(
                repository: const _SampleFoodsRepository(),
                mealRepository: meals,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Overview initially shows 0 logged entries.
      await tester.scrollUntilVisible(
        find.text('No meals logged for this date'),
        250,
        scrollable: _verticalScrollable(),
      );
      await tester.pumpAndSettle();
      expect(find.text('No meals logged for this date'), findsOneWidget);

      // 1. Add a 100 g Banana via Meals Dinner quick-add action.
      await tester.tap(find.byKey(const Key('nutrition_section_meals')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('daily_meals_add_dinner')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Banana'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Banana'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save meal'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save meal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save meal'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nutrition_section_overview')));
      await tester.pumpAndSettle();
      expect(find.text('No meals logged for this date'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('nutrition_calories_value')),
        -250,
        scrollable: _verticalScrollable(),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nutrition_calories_value')),
          matching: find.text('89 kcal', findRichText: true),
        ),
        findsOneWidget,
      );

      // 2. Canceling Edit from Meals leaves Overview unchanged without spurious reload.
      await tester.tap(find.byKey(const Key('nutrition_section_meals')));
      await tester.pumpAndSettle();
      final listCallsBeforeCancel = meals.listCalls;
      final editFinder = find.byKey(
        ValueKey('daily_meals_edit_${meals.entries.single.id}'),
      );
      await tester.ensureVisible(editFinder);
      await tester.pumpAndSettle();
      await tester.tap(editFinder);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      // Only DailyMealsPage refreshes locally; Overview's refreshVersion stays unchanged.
      expect(meals.listCalls, listCallsBeforeCancel + 1);

      // 3. Editing quantity to 200 g in Meals updates Overview calories to 178 kcal.
      await tester.ensureVisible(editFinder);
      await tester.pumpAndSettle();
      await tester.tap(editFinder);
      await tester.pumpAndSettle();
      final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
      await tester.scrollUntilVisible(
        quantity,
        250,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(quantity);
      await tester.pumpAndSettle();
      await tester.enterText(quantity, '200');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save changes'),
        250,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nutrition_section_overview')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nutrition_calories_value')),
          matching: find.text('178 kcal', findRichText: true),
        ),
        findsOneWidget,
      );

      // 4. Deleting entry in Meals returns Overview to empty-day state.
      await tester.tap(find.byKey(const Key('nutrition_section_meals')));
      await tester.pumpAndSettle();
      final deleteFinder = find.byKey(
        ValueKey('daily_meals_delete_${meals.entries.single.id}'),
      );
      await tester.ensureVisible(deleteFinder);
      await tester.pumpAndSettle();
      await tester.tap(deleteFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nutrition_section_overview')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('No meals logged for this date'),
        250,
        scrollable: _verticalScrollable(),
      );
      await tester.pumpAndSettle();
      expect(find.text('No meals logged for this date'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail aligns responsive horizontal gutters at 360, 390, 599, 600, 720, and 1024 px and stays usable at 320 px scaled',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const cases = <(Size, double, double)>[
        (Size(360, 800), AppSpacing.md, 328),
        (Size(390, 844), AppSpacing.md, 358),
        (Size(599, 800), AppSpacing.md, 567),
        (Size(600, 800), AppSpacing.lg, 552),
        (Size(720, 800), AppSpacing.lg, 672),
        (Size(1024, 800), 152, AppSizes.pageContentReading),
      ];

      for (final (size, expectedLeft, expectedWidth) in cases) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: ValueKey('food_detail_gutter_${size.width.toInt()}'),
              theme: AppTheme.light,
              home: FoodDetailPage(
                foodId: _sampleBanana.id,
                repository: const _SampleFoodsRepository(),
                mealRepository: _FakeMeals(),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final headerRect = tester.getRect(
          find.byKey(const Key('food_detail_header_motion_backdrop')),
        );
        expect(
          headerRect.left,
          closeTo(expectedLeft, 0.5),
          reason: 'header left at width=${size.width}',
        );
        expect(
          headerRect.right,
          closeTo(size.width - expectedLeft, 0.5),
          reason: 'header right at width=${size.width}',
        );
        expect(
          headerRect.width,
          closeTo(expectedWidth, 0.5),
          reason: 'header width at width=${size.width}',
        );

        final nutritionCard = find.byType(Card).first;
        await tester.ensureVisible(nutritionCard);
        await _pumpSettleSafe(tester);
        final cardRect = tester.getRect(nutritionCard);
        expect(
          cardRect.left,
          closeTo(expectedLeft, 0.5),
          reason: 'card left at width=${size.width}',
        );
        expect(
          cardRect.right,
          closeTo(size.width - expectedLeft, 0.5),
          reason: 'card right at width=${size.width}',
        );
        expect(
          cardRect.width,
          closeTo(expectedWidth, 0.5),
          reason: 'card width at width=${size.width}',
        );
        expect(tester.takeException(), isNull);
      }

      // Not-found message state also follows 16 px (< 600) / 24 px (>= 600) inside its 560 px maxWidth container.
      for (final (size, expectedLeft, expectedWidth)
          in const <(Size, double, double)>[
            (Size(360, 800), AppSpacing.md, 328),
            (Size(600, 800), 44, 512),
          ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: ValueKey('food_detail_missing_gutter_${size.width.toInt()}'),
              theme: AppTheme.light,
              home: const FoodDetailPage(
                foodId: 'missing-id',
                repository: _SampleFoodsRepository(),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        final cardRect = tester.getRect(find.byType(Card).first);
        expect(cardRect.left, closeTo(expectedLeft, 0.5));
        expect(cardRect.right, closeTo(size.width - expectedLeft, 0.5));
        expect(cardRect.width, closeTo(expectedWidth, 0.5));
        expect(tester.takeException(), isNull);
      }

      // Narrowest viewport at 2.0x text scale in dark theme keeps actions and nutrition reachable without overflow.
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('food_detail_gutter_320_scaled'),
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: FoodDetailPage(
              foodId: _sampleBanana.id,
              repository: const _SampleFoodsRepository(),
              mealRepository: _FakeMeals(),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      final scaledHeaderRect = tester.getRect(
        find.byKey(const Key('food_detail_header_motion_backdrop')),
      );
      expect(scaledHeaderRect.left, closeTo(AppSpacing.md, 0.5));
      expect(scaledHeaderRect.right, closeTo(320 - AppSpacing.md, 0.5));

      final logButton = find.widgetWithText(FilledButton, 'Log this food');
      await tester.scrollUntilVisible(
        logButton,
        200,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(logButton);
      await _pumpSettleSafe(tester);
      expect(tester.widget<FilledButton>(logButton).onPressed, isNotNull);

      final energyValue = find.text('89.0 kcal');
      await tester.scrollUntilVisible(
        energyValue,
        200,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(energyValue);
      await _pumpSettleSafe(tester);
      expect(energyValue, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom food form aligns responsive horizontal gutters at 360, 390, 599, 600, 720, and 1024 px and stays usable at 320 px scaled',
    (tester) async {
      final repository = _FakeCustomFoods();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const cases = <(Size, double, double)>[
        (Size(360, 800), AppSpacing.md, 328),
        (Size(390, 844), AppSpacing.md, 358),
        (Size(599, 800), AppSpacing.md, 567),
        (Size(600, 800), AppSpacing.lg, 552),
        (Size(720, 800), AppSpacing.lg, 672),
        (Size(1024, 800), 152, AppSizes.pageContentReading),
      ];

      for (final (size, expectedLeft, expectedWidth) in cases) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('custom_food_gutter_${size.width.toInt()}'),
            theme: AppTheme.light,
            home: CustomFoodFormPage(repository: repository),
          ),
        );
        await tester.pumpAndSettle();

        final firstCardRect = tester.getRect(find.byType(Card).first);
        expect(
          firstCardRect.left,
          closeTo(expectedLeft, 0.5),
          reason: 'card left at width=${size.width}',
        );
        expect(
          firstCardRect.right,
          closeTo(size.width - expectedLeft, 0.5),
          reason: 'card right at width=${size.width}',
        );
        expect(
          firstCardRect.width,
          closeTo(expectedWidth, 0.5),
          reason: 'card width at width=${size.width}',
        );

        final saveButton = find.widgetWithText(FilledButton, 'Save food');
        await tester.scrollUntilVisible(
          saveButton,
          250,
          scrollable: _verticalScrollable(),
        );
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        final saveRect = tester.getRect(saveButton);
        expect(
          saveRect.left,
          closeTo(expectedLeft, 0.5),
          reason: 'save left at width=${size.width}',
        );
        expect(
          saveRect.right,
          closeTo(size.width - expectedLeft, 0.5),
          reason: 'save right at width=${size.width}',
        );
        expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
        expect(tester.takeException(), isNull);
      }

      // Unavailable state also applies 16 px (< 600) / 24 px (>= 600) outside its 560 px maxWidth container.
      for (final (size, expectedLeft, expectedWidth)
          in const <(Size, double, double)>[
            (Size(360, 800), AppSpacing.md, 328),
            (Size(600, 800), AppSpacing.lg, 552),
          ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(
              'custom_food_unavailable_gutter_${size.width.toInt()}',
            ),
            theme: AppTheme.light,
            home: const CustomFoodFormPage(),
          ),
        );
        await tester.pumpAndSettle();
        final cardRect = tester.getRect(find.byType(Card).first);
        expect(cardRect.left, closeTo(expectedLeft, 0.5));
        expect(cardRect.right, closeTo(size.width - expectedLeft, 0.5));
        expect(cardRect.width, closeTo(expectedWidth, 0.5));
        expect(tester.takeException(), isNull);
      }

      // Narrowest viewport at 2.0x text scale in dark theme keeps form and submit reachable without overflow.
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('custom_food_gutter_320_scaled'),
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      final scaledCardRect = tester.getRect(find.byType(Card).first);
      expect(scaledCardRect.left, closeTo(AppSpacing.md, 0.5));
      expect(scaledCardRect.right, closeTo(320 - AppSpacing.md, 0.5));

      final scaledSaveButton = find.widgetWithText(FilledButton, 'Save food');
      await tester.scrollUntilVisible(
        scaledSaveButton,
        250,
        scrollable: _verticalScrollable(),
      );
      await tester.ensureVisible(scaledSaveButton);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(scaledSaveButton).onPressed,
        isNotNull,
      );
      await tester.tap(scaledSaveButton);
      await tester.pumpAndSettle();
      expect(find.text('Review the highlighted fields above.'), findsOneWidget);
      expect(repository.created, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'meal form uses custom-only food selection, supports search submit, splits empty states, and maps lookup failures with retry',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        // 1. Custom-only picker cards omit source labels/badges, expose category semantics, and submit search immediately.
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: MealEntryFormPage(
              date: DateTime(2026, 12, 3),
              repository: const _SampleFoodsRepository(),
              mealRepository: _FakeMeals(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.text('All Foods'), findsNothing);
        expect(find.text('Custom Foods'), findsNothing);
        expect(find.text('Built-in fruit'), findsNothing);
        expect(find.text('Custom'), findsNothing);
        expect(
          find.text('Search and select a saved food to add to this meal.'),
          findsOneWidget,
        );
        final bananaCardSemantics = find.bySemanticsLabel(
          'Banana, Fruits, Per 100 g, 89.0 kcal',
        );
        expect(bananaCardSemantics, findsOneWidget);
        expect(
          tester
              .getSemantics(bananaCardSemantics)
              .getSemanticsData()
              .flagsCollection
              .isButton,
          isTrue,
        );

        final searchField = find.widgetWithText(TextField, 'Search foods');
        await tester.enterText(searchField, 'seb');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.text('Apple'), findsOneWidget);
        expect(find.text('Banana'), findsNothing);

        // Non-empty query with no matches shows the empty-search state.
        await tester.enterText(searchField, 'no-such-food');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.text('No matching foods'), findsOneWidget);
        expect(find.text('Try another search term.'), findsOneWidget);
        expect(find.text('No custom foods yet'), findsNothing);

        // 2. Empty custom library shows the distinct empty-library state.
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('meal_entry_empty_library'),
            theme: AppTheme.light,
            home: MealEntryFormPage(
              date: DateTime(2026, 12, 3),
              repository: const _StaticFoodsRepository([]),
              mealRepository: _FakeMeals(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('No custom foods yet'), findsOneWidget);
        expect(
          find.text('Create a custom food in the Foods tab to log it here.'),
          findsOneWidget,
        );
        expect(find.text('No matching foods'), findsNothing);

        // 3. Each FoodLookupFailureKind shows tailored copy and recovers on Retry.
        const failureCases = <(FoodLookupFailureKind, String)>[
          (
            FoodLookupFailureKind.serviceUnavailable,
            'Food service is unavailable',
          ),
          (FoodLookupFailureKind.unauthenticated, 'Sign in required'),
          (FoodLookupFailureKind.permissionDenied, 'Access unavailable'),
          (FoodLookupFailureKind.unavailable, 'Foods could not be loaded'),
        ];
        for (final (kind, expectedTitle) in failureCases) {
          final failingRepo = _FailingBrowseFoodRepository(
            FoodLookupException(kind),
          );
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('meal_entry_failure_${kind.name}'),
              theme: AppTheme.dark,
              home: MealEntryFormPage(
                date: DateTime(2026, 12, 3),
                repository: failingRepo,
                mealRepository: _FakeMeals(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(expectedTitle), findsOneWidget);
          expect(find.text('No custom foods yet'), findsNothing);

          failingRepo.nextError = null;
          final retry = find.widgetWithText(FilledButton, 'Retry');
          await tester.ensureVisible(retry);
          await tester.pumpAndSettle();
          await tester.tap(retry);
          await tester.pumpAndSettle();
          expect(find.text('Banana'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'compact meal entry tile renders two inline rows, handles edge cases, '
    'and preserves independent 48x48 Edit/Delete actions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        final now = DateTime.utc(2026, 12, 3, 12);
        final compactEntry = MealEntry(
          id: '123e4567-e89b-42d3-a456-4266141740a1',
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
          foodId: 'chicken-bowl',
          foodName: 'Grilled chicken bowl',
          mealType: MealType.lunch,
          calendarDate: DateTime(2026, 12, 3),
          quantityGrams: 12.5,
          nutrition: FoodNutrition(
            caloriesKcal: 420,
            proteinG: 32,
            carbohydratesG: 41.5,
            fatG: 12.3,
          ),
          createdAt: now,
          updatedAt: now,
        );

        // Standard phone width: 2 compact rows + trailing 48x48 icon actions.
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: daily_meals.DailyMealsPage(
                repository: _FakeMeals()..entries.add(compactEntry),
                foodRepository: const _SampleFoodsRepository(),
                date: DateTime(2026, 12, 3),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final nameFinder = find.text('Grilled chicken bowl');
        final servingFinder = find.text('12.5 g');
        final proteinFinder = find.text('P 32 g');
        final carbsFinder = find.text('C 41.5 g');
        final fatFinder = find.text('F 12.3 g');
        final editKeyFinder = find.byKey(
          ValueKey('daily_meals_edit_${compactEntry.id}'),
        );
        final deleteKeyFinder = find.byKey(
          ValueKey('daily_meals_delete_${compactEntry.id}'),
        );
        final lunchCard = find
            .ancestor(of: editKeyFinder, matching: find.byType(AppCard))
            .first;
        final kcalFinder = find.descendant(
          of: lunchCard,
          matching: find.text('420 kcal'),
        );
        await tester.ensureVisible(nameFinder);
        await tester.pumpAndSettle();

        expect(find.text('12.5 g consumed'), findsNothing);
        expect(find.text('Edit'), findsNothing);
        expect(find.text('Delete'), findsNothing);
        expect(servingFinder, findsOneWidget);
        expect(proteinFinder, findsOneWidget);
        expect(carbsFinder, findsOneWidget);
        expect(fatFinder, findsOneWidget);
        expect(find.bySemanticsLabel('Protein 32 g'), findsOneWidget);
        expect(find.bySemanticsLabel('Carbohydrates 41.5 g'), findsOneWidget);
        expect(find.bySemanticsLabel('Fat 12.3 g'), findsOneWidget);

        // Verify tabular figures on metadata and calories.
        expect(
          tester.widget<Text>(servingFinder).style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
        expect(
          tester.widget<Text>(kcalFinder).style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Verify no boxed macro chips remain inside the Lunch card.
        final chipBoxes = tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: lunchCard,
                matching: find.byType(DecoratedBox),
              ),
            )
            .where((box) {
              final decoration = box.decoration;
              return decoration is BoxDecoration &&
                  decoration.color ==
                      AppTheme.light.colorScheme.surfaceContainerHighest;
            });
        expect(chipBoxes, isEmpty);

        // Verify 2-row geometry and trailing icon buttons >= 48x48.
        final nameRect = tester.getRect(nameFinder);
        final kcalRect = tester.getRect(kcalFinder);
        final servingRect = tester.getRect(servingFinder);
        final proteinRect = tester.getRect(proteinFinder);
        final editRect = tester.getRect(editKeyFinder);
        final deleteRect = tester.getRect(deleteKeyFinder);
        expect(nameRect.right, lessThanOrEqualTo(kcalRect.left));
        expect((nameRect.top - kcalRect.top).abs(), lessThan(6));
        expect(servingRect.top, greaterThanOrEqualTo(nameRect.bottom - 2));
        expect(
          (servingRect.center.dy - proteinRect.center.dy).abs(),
          lessThan(6),
        );
        expect(editRect.left, greaterThanOrEqualTo(kcalRect.right - 2));
        expect((editRect.center.dy - deleteRect.center.dy).abs(), lessThan(2));
        expect(editRect.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
        expect(
          editRect.height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          deleteRect.width,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          deleteRect.height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );

        // Verify independent tooltips, error styling, and semantics.
        final editWidget = tester.widget<IconButton>(editKeyFinder);
        final deleteWidget = tester.widget<IconButton>(deleteKeyFinder);
        expect(editWidget.tooltip, 'Edit Grilled chicken bowl');
        expect(deleteWidget.tooltip, 'Delete Grilled chicken bowl');
        expect(
          deleteWidget.style?.foregroundColor?.resolve(const {}),
          AppTheme.light.colorScheme.error,
        );
        final editSemantics = tester
            .getSemantics(find.bySemanticsLabel('Edit Grilled chicken bowl'))
            .getSemanticsData();
        final deleteSemantics = tester
            .getSemantics(find.bySemanticsLabel('Delete Grilled chicken bowl'))
            .getSemanticsData();
        expect(editSemantics.flagsCollection.isButton, isTrue);
        expect(editSemantics.hasAction(SemanticsAction.tap), isTrue);
        expect(deleteSemantics.flagsCollection.isButton, isTrue);
        expect(deleteSemantics.hasAction(SemanticsAction.tap), isTrue);
        expect(tester.takeException(), isNull);

        // Edge case: 118-char name, fractional grams, large kcal/macros,
        // 320 px width at 2.0x text scale in both light and dark themes.
        const longName =
            'Spiced chickpea and roasted vegetable bowl with herbed yogurt '
            'dressing, sesame seeds, crisp onions, and toasted millet';
        final edgeEntry = MealEntry(
          id: '123e4567-e89b-42d3-a456-4266141740a2',
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
          foodId: 'spiced-bowl',
          foodName: longName,
          mealType: MealType.dinner,
          calendarDate: DateTime(2026, 12, 3),
          quantityGrams: 33.333,
          nutrition: FoodNutrition(
            caloriesKcal: 12345,
            proteinG: 124.5,
            carbohydratesG: 1200,
            fatG: 88.2,
          ),
          createdAt: now,
          updatedAt: now,
        );

        tester.view.physicalSize = const Size(320, 640);
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                key: ValueKey('compact_edge_${theme.brightness.name}'),
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
                home: daily_meals.DailyMealsPage(
                  repository: _FakeMeals()..entries.add(edgeEntry),
                  foodRepository: const _SampleFoodsRepository(),
                  date: DateTime(2026, 12, 3),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final edgeEdit = find.byKey(
            ValueKey('daily_meals_edit_${edgeEntry.id}'),
          );
          final edgeDelete = find.byKey(
            ValueKey('daily_meals_delete_${edgeEntry.id}'),
          );
          await tester.scrollUntilVisible(
            edgeDelete,
            250,
            scrollable: _verticalScrollable(),
          );
          await tester.pumpAndSettle();

          final dinnerCard = find.byKey(
            ValueKey('daily_meals_group_${edgeEntry.mealType.id}'),
          );
          final edgeKcal = find.descendant(
            of: dinnerCard,
            matching: find.text('12,345 kcal'),
          );

          expect(find.text(longName), findsOneWidget);
          expect(edgeKcal, findsOneWidget);
          expect(find.text('33.333 g'), findsOneWidget);
          expect(find.text('P 124.5 g'), findsOneWidget);
          expect(find.text('C 1200 g'), findsOneWidget);
          expect(find.text('F 88.2 g'), findsOneWidget);
          expect(
            tester.getRect(edgeEdit).width,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            tester.getRect(edgeEdit).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            tester.getRect(edgeDelete).width,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            tester.getRect(edgeDelete).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            tester
                .widget<IconButton>(edgeDelete)
                .style
                ?.foregroundColor
                ?.resolve(const {}),
            theme.colorScheme.error,
          );
          expect(tester.takeException(), isNull);
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'empty meal groups use a compact horizontal layout consistently across '
    'all meals, 320 px at 2.0x text scale, and both themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        // Standard 390 px layout: compact horizontal row across all 4 meals.
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: daily_meals.DailyMealsPage(
                repository: _FakeMeals(),
                foodRepository: const _SampleFoodsRepository(),
                date: DateTime(2026, 12, 3),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final heights = <double>[];
        final addRects = <Rect>[];
        for (final meal in MealType.values) {
          final groupFinder = find.byKey(
            ValueKey('daily_meals_group_${meal.id}'),
          );
          final addFinder = find.byKey(
            ValueKey('daily_meals_card_add_${meal.id}'),
          );
          await tester.ensureVisible(groupFinder);
          await tester.pumpAndSettle();

          final groupRect = tester.getRect(groupFinder);
          final addRect = tester.getRect(addFinder);
          final titleFinder = find.descendant(
            of: groupFinder,
            matching: find.text(meal.label),
          );
          final descFinder = find.descendant(
            of: groupFinder,
            matching: find.text('No foods logged for this meal.'),
          );
          final titleRect = tester.getRect(titleFinder);
          final descRect = tester.getRect(descFinder);
          final iconFinder = find.descendant(
            of: groupFinder,
            matching: find.byIcon(switch (meal) {
              MealType.breakfast => Icons.wb_sunny_outlined,
              MealType.lunch => Icons.lunch_dining_outlined,
              MealType.dinner => Icons.dinner_dining_outlined,
              MealType.snacks => Icons.cookie_outlined,
            }),
          );
          expect(titleFinder, findsOneWidget);
          expect(descFinder, findsOneWidget);
          expect(groupRect.height, lessThanOrEqualTo(72));
          expect(descRect.top, greaterThanOrEqualTo(titleRect.bottom - 1));
          expect(descRect.right, lessThanOrEqualTo(addRect.left));
          if (iconFinder.evaluate().isNotEmpty) {
            expect(
              tester.getRect(iconFinder.first).right,
              lessThanOrEqualTo(descRect.left),
            );
          }
          expect(
            addRect.width,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            addRect.height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );

          final addButton = tester.widget<IconButton>(addFinder);
          expect(addButton.tooltip, 'Add food to ${meal.label}');
          expect(
            addButton.style?.foregroundColor?.resolve(const {}),
            AppTheme.light.colorScheme.onSurfaceVariant,
          );
          final addSemantics = tester
              .getSemantics(
                find.descendant(
                  of: addFinder,
                  matching: find.bySemanticsLabel('Add food to ${meal.label}'),
                ),
              )
              .getSemanticsData();
          expect(addSemantics.flagsCollection.isButton, isTrue);
          expect(addSemantics.hasAction(SemanticsAction.tap), isTrue);

          expect(
            tester
                .getSemantics(
                  find.descendant(
                    of: groupFinder,
                    matching: find.bySemanticsLabel(meal.label),
                  ),
                )
                .flagsCollection
                .isHeader,
            isTrue,
          );
          expect(
            find.descendant(
              of: groupFinder,
              matching: find.bySemanticsLabel('No foods logged for this meal.'),
            ),
            findsOneWidget,
          );

          heights.add(groupRect.height);
          addRects.add(addRect);
        }

        // Consistent heights across all four empty meal groups.
        for (final height in heights) {
          expect((height - heights.first).abs(), lessThan(1));
        }
        // Independent non-overlapping add targets.
        for (var i = 0; i < addRects.length; i++) {
          for (var j = i + 1; j < addRects.length; j++) {
            expect(addRects[i].overlaps(addRects[j]), isFalse);
          }
        }
        expect(tester.takeException(), isNull);

        // 320 px + 2.0x text scale in both light and dark themes.
        tester.view.physicalSize = const Size(320, 640);
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                key: ValueKey('compact_empty_${theme.brightness.name}'),
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
                home: daily_meals.DailyMealsPage(
                  repository: _FakeMeals(),
                  foodRepository: const _SampleFoodsRepository(),
                  date: DateTime(2026, 12, 3),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final meal in MealType.values) {
            final groupFinder = find.byKey(
              ValueKey('daily_meals_group_${meal.id}'),
            );
            final addFinder = find.byKey(
              ValueKey('daily_meals_card_add_${meal.id}'),
            );
            await tester.scrollUntilVisible(
              groupFinder,
              200,
              scrollable: _verticalScrollable(),
            );
            await tester.pumpAndSettle();

            final descFinder = find.descendant(
              of: groupFinder,
              matching: find.text('No foods logged for this meal.'),
            );
            final descText = tester.widget<Text>(descFinder);
            expect(descText.softWrap, isNot(isFalse));
            expect(descText.maxLines, isNull);
            expect(descFinder, findsOneWidget);
            expect(
              find.descendant(of: groupFinder, matching: find.text(meal.label)),
              findsOneWidget,
            );
            final addRect = tester.getRect(addFinder);
            expect(
              addRect.width,
              greaterThanOrEqualTo(AppSizes.minimumTapTarget),
            );
            expect(
              addRect.height,
              greaterThanOrEqualTo(AppSizes.minimumTapTarget),
            );
            expect(
              tester
                  .widget<IconButton>(addFinder)
                  .style
                  ?.foregroundColor
                  ?.resolve(const {}),
              theme.colorScheme.onSurfaceVariant,
            );
          }
          expect(tester.takeException(), isNull);
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'quick-add section uses restrained secondary styling and 16 px vertical '
    'gaps on empty and populated days in both themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final surfaces = theme.extension<AppSurfaceColors>()!;
        final colors = theme.colorScheme;
        for (final populated in [false, true]) {
          final repo = _FakeMeals();
          if (populated) {
            repo.entries.add(
              _entry(MealType.lunch, date: DateTime(2026, 12, 3)),
            );
          }
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                key: ValueKey('quick_add_${theme.brightness.name}_$populated'),
                theme: theme,
                home: daily_meals.DailyMealsPage(
                  repository: repo,
                  foodRepository: const _SampleFoodsRepository(),
                  date: DateTime(2026, 12, 3),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final summaryFinder = find.byKey(
            Key(
              populated ? 'daily_meals_summary_card' : 'daily_meals_empty_card',
            ),
          );
          final headingFinder = find.text(
            populated ? 'Add food to a meal' : 'Choose a meal to start',
          );
          final quickAddFinder = find.byKey(
            const Key('daily_meals_quick_add_section'),
          );
          final breakfastCardFinder = find.byKey(
            const ValueKey('daily_meals_group_breakfast'),
          );
          expect(
            tester.getRect(headingFinder).top -
                tester.getRect(summaryFinder).bottom,
            closeTo(AppSpacing.md, 0.5),
          );
          expect(
            tester.getRect(breakfastCardFinder).top -
                tester.getRect(quickAddFinder).bottom,
            closeTo(AppSpacing.md, 0.5),
          );

          for (final meal in MealType.values) {
            final buttonFinder = find.byKey(
              ValueKey('daily_meals_add_${meal.id}'),
            );
            final cardAddFinder = find.byKey(
              ValueKey('daily_meals_card_add_${meal.id}'),
            );
            expect(buttonFinder, findsOneWidget);
            expect(cardAddFinder, findsOneWidget);

            final rect = tester.getRect(buttonFinder);
            expect(rect.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
            expect(rect.height, greaterThanOrEqualTo(AppSizes.buttonHeight));

            final button = tester.widget<FilledButton>(buttonFinder);
            final style = button.style!;
            final restingBg = style.backgroundColor?.resolve(const {});
            expect(restingBg, surfaces.interactive);
            expect(restingBg, isNot(colors.primary));
            expect(
              style.backgroundColor?.resolve(const {WidgetState.disabled}),
              surfaces.disabled,
            );
            expect(style.foregroundColor?.resolve(const {}), colors.onSurface);
            expect(
              style.foregroundColor?.resolve(const {WidgetState.disabled}),
              surfaces.disabledContent,
            );
            expect(style.iconColor?.resolve(const {}), colors.onSurfaceVariant);
            expect(style.side?.resolve(const {})?.color, colors.outlineVariant);
            expect(
              style.side?.resolve(const {WidgetState.focused})?.color,
              colors.primary,
            );
          }
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'populated day summary aggregates snapshot macros, preserves summary '
    'semantics, and adapts across widths and themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        final now = DateTime.utc(2026, 12, 3, 12);
        final targetDate = DateTime(2026, 12, 3);
        final entries = [
          MealEntry(
            id: '123e4567-e89b-42d3-a456-4266141740b1',
            ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
            foodId: 'lunch-bowl',
            foodName: 'Chicken rice bowl',
            mealType: MealType.lunch,
            calendarDate: targetDate,
            quantityGrams: 250,
            nutrition: FoodNutrition(
              caloriesKcal: 1100,
              proteinG: 80,
              carbohydratesG: 120.5,
              fatG: 34,
            ),
            createdAt: now,
            updatedAt: now,
          ),
          MealEntry(
            id: '123e4567-e89b-42d3-a456-4266141740b2',
            ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
            foodId: 'dinner-plate',
            foodName: 'Salmon plate',
            mealType: MealType.dinner,
            calendarDate: targetDate,
            quantityGrams: 180,
            nutrition: FoodNutrition(
              caloriesKcal: 750,
              proteinG: 45,
              carbohydratesG: 90,
              fatG: 28,
            ),
            createdAt: now,
            updatedAt: now,
          ),
          // Entry from a different date must not pollute the selected day.
          MealEntry(
            id: '123e4567-e89b-42d3-a456-4266141740b3',
            ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
            foodId: 'prev-day',
            foodName: 'Yesterday oats',
            mealType: MealType.breakfast,
            calendarDate: DateTime(2026, 12, 2),
            quantityGrams: 100,
            nutrition: FoodNutrition(
              caloriesKcal: 500,
              proteinG: 20,
              carbohydratesG: 60,
              fatG: 15,
            ),
            createdAt: now,
            updatedAt: now,
          ),
        ];

        // 390 px light theme: exact aggregate values & semantic contract.
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: daily_meals.DailyMealsPage(
                repository: _FakeMeals()..entries.addAll(entries),
                foodRepository: const _SampleFoodsRepository(),
                date: targetDate,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final summaryFinder = find.byKey(const Key('daily_meals_summary_card'));
        final macrosFinder = find.byKey(
          const Key('daily_meals_summary_macros'),
        );
        expect(summaryFinder, findsOneWidget);
        expect(macrosFinder, findsOneWidget);
        expect(
          tester.getSemantics(summaryFinder).getSemanticsData().label,
          '2 meal entries, 1850 kcal logged',
        );
        expect(
          find.descendant(of: macrosFinder, matching: find.text('Protein')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: macrosFinder, matching: find.text('Carbs')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: macrosFinder, matching: find.text('Fat')),
          findsOneWidget,
        );
        for (final val in ['125 g', '210.5 g', '62 g']) {
          final valFinder = find.descendant(
            of: macrosFinder,
            matching: find.text(val),
          );
          expect(valFinder, findsOneWidget);
          expect(
            tester.widget<Text>(valFinder).style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
        }
        expect(find.bySemanticsLabel('Protein 125 g'), findsOneWidget);
        expect(find.bySemanticsLabel('Carbohydrates 210.5 g'), findsOneWidget);
        expect(find.bySemanticsLabel('Fat 62 g'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Large values at 320 px + 2.0x text scale in light and dark themes.
        final largeEntry = MealEntry(
          id: '123e4567-e89b-42d3-a456-4266141740b4',
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
          foodId: 'feast',
          foodName: 'Celebration feast',
          mealType: MealType.dinner,
          calendarDate: targetDate,
          quantityGrams: 1500,
          nutrition: FoodNutrition(
            caloriesKcal: 12345,
            proteinG: 1234.5,
            carbohydratesG: 9876,
            fatG: 543.2,
          ),
          createdAt: now,
          updatedAt: now,
        );
        tester.view.physicalSize = const Size(320, 640);
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                key: ValueKey('summary_macros_${theme.brightness.name}'),
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
                home: daily_meals.DailyMealsPage(
                  repository: _FakeMeals()..entries.add(largeEntry),
                  foodRepository: const _SampleFoodsRepository(),
                  date: targetDate,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.bySemanticsLabel('Protein 1234.5 g'), findsOneWidget);
          expect(find.bySemanticsLabel('Carbohydrates 9876 g'), findsOneWidget);
          expect(find.bySemanticsLabel('Fat 543.2 g'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        // Empty-day summary keeps macro totals absent.
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: daily_meals.DailyMealsPage(
                repository: _FakeMeals(),
                foodRepository: const _SampleFoodsRepository(),
                date: targetDate,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('daily_meals_empty_card')), findsOneWidget);
        expect(
          find.byKey(const Key('daily_meals_summary_macros')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'meals date card provides bounded previous/next controls synchronized '
    'with Overview and accessible at 320 px scaled',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        final clockDate = DateTime(2026, 12, 5);
        final repo = _CountingMeals();
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: daily_meals.DailyMealsPage(
                repository: repo,
                foodRepository: const _SampleFoodsRepository(),
                clock: () => clockDate,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final prevFinder = find.byKey(const Key('daily_meals_previous_day'));
        final nextFinder = find.byKey(const Key('daily_meals_next_day'));
        expect(prevFinder, findsOneWidget);
        expect(nextFinder, findsOneWidget);
        expect(
          tester.getRect(prevFinder).width,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          tester.getRect(prevFinder).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          tester.getRect(nextFinder).width,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          tester.getRect(nextFinder).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(tester.widget<IconButton>(prevFinder).onPressed, isNotNull);
        expect(tester.widget<IconButton>(nextFinder).onPressed, isNull);
        expect(tester.widget<IconButton>(prevFinder).tooltip, 'Previous day');
        expect(tester.widget<IconButton>(nextFinder).tooltip, 'Next day');
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Previous day'))
              .flagsCollection
              .isButton,
          isTrue,
        );
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Next day'))
              .flagsCollection
              .isButton,
          isTrue,
        );

        final callsBeforePrev = repo.listCalls;
        await tester.tap(prevFinder);
        await tester.pumpAndSettle();
        expect(repo.listCalls, greaterThan(callsBeforePrev));
        expect(tester.widget<IconButton>(nextFinder).onPressed, isNotNull);
        final yesterdayLabel = MaterialLocalizations.of(
          tester.element(find.byType(daily_meals.DailyMealsPage)),
        ).formatMediumDate(DateTime(2026, 12, 4));
        expect(find.text(yesterdayLabel), findsOneWidget);
        expect(find.text('Selected date'), findsOneWidget);

        await tester.tap(nextFinder);
        await tester.pumpAndSettle();
        expect(find.text('Today'), findsOneWidget);
        expect(tester.widget<IconButton>(nextFinder).onPressed, isNull);

        // Lower bound (1900-01-01) disables previous day button.
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: const ValueKey('meals_earliest_bound'),
              theme: AppTheme.dark,
              home: daily_meals.DailyMealsPage(
                repository: _FakeMeals(),
                foodRepository: const _SampleFoodsRepository(),
                date: DateTime(1900, 1, 1),
                clock: () => clockDate,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<IconButton>(prevFinder).onPressed, isNull);
        expect(tester.widget<IconButton>(nextFinder).onPressed, isNotNull);
        expect(tester.takeException(), isNull);

        // Narrow 320 px + 2.0x text scale in both themes.
        tester.view.physicalSize = const Size(320, 640);
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                key: ValueKey('meals_date_narrow_${theme.brightness.name}'),
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
                home: daily_meals.DailyMealsPage(
                  repository: _FakeMeals(),
                  foodRepository: const _SampleFoodsRepository(),
                  clock: () => clockDate,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final prevRect = tester.getRect(prevFinder);
          final nextRect = tester.getRect(nextFinder);
          expect(prevRect.overlaps(nextRect), isFalse);
          expect(
            prevRect.height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            nextRect.height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(tester.takeException(), isNull);
        }

        // Synchronization with NutritionPage Overview date state.
        tester.view.physicalSize = const Size(390, 844);
        final sharedMeals = _FakeMeals();
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: const ValueKey('meals_overview_date_sync'),
              theme: AppTheme.light,
              home: NutritionPage(
                repository: const _SampleFoodsRepository(),
                mealRepository: sharedMeals,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final today = stepsCalendarDate(DateTime.now());
        final yesterday = DateTime.utc(today.year, today.month, today.day - 1);
        await tester.tap(find.byKey(const Key('nutrition_section_meals')));
        await tester.pumpAndSettle();
        await tester.tap(prevFinder);
        await tester.pumpAndSettle();
        final expectedYesterday = MaterialLocalizations.of(
          tester.element(find.byType(NutritionPage)),
        ).formatMediumDate(yesterday);
        expect(find.text(expectedYesterday), findsOneWidget);

        await tester.tap(find.byKey(const Key('nutrition_section_overview')));
        await tester.pumpAndSettle();
        expect(find.text(expectedYesterday), findsOneWidget);

        await tester.tap(find.byKey(const Key('daily_nutrition_next_day')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nutrition_section_meals')));
        await tester.pumpAndSettle();
        expect(find.text('Today'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}

FoodItem _detailFoodWithServing(FoodItem base) => FoodItem(
  id: base.id,
  englishName: base.englishName,
  localName: base.localName,
  category: base.category,
  description: base.description,
  nutrition: base.nutrition,
  servings: [FoodServing(id: 'serving-1', label: '1 bowl', weightGrams: 50)],
  isBuiltIn: base.isBuiltIn,
  ownerUserId: base.ownerUserId,
  aliases: base.aliases,
  provenance: base.provenance,
  createdAt: base.createdAt,
  updatedAt: base.updatedAt,
);

Finder _verticalScrollable() => find
    .byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    )
    .hitTestable()
    .first;

Future<void> _enterForm(WidgetTester tester, String label, String value) async {
  final field = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, value);
  await tester.pump();
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

class _FakeCustomFoods implements CustomFoodRepository {
  final created = <FoodItem>[];
  bool throwNextCreate = false;
  CustomFoodFailureKind? nextCreateFailure;
  Completer<CustomFoodResult<FoodItem>>? pendingCreate;
  @override
  String? get authenticatedUserId => '123e4567-e89b-42d3-a456-426614174000';
  @override
  bool canManage(FoodItem f) => f.ownerUserId == authenticatedUserId;
  @override
  Future<CustomFoodResult<List<FoodItem>>> searchCustom({
    String query = '',
  }) async => CustomFoodSuccess(created);
  @override
  Future<CustomFoodResult<FoodItem?>> getCustomById(String id) async =>
      CustomFoodSuccess(created.where((f) => f.id == id).firstOrNull);
  @override
  Future<CustomFoodResult<FoodItem>> createCustom(CustomFoodDraft d) async {
    if (pendingCreate != null) {
      return pendingCreate!.future;
    }
    if (throwNextCreate) {
      throwNextCreate = false;
      throw StateError('custom food write failed');
    }
    if (nextCreateFailure != null) {
      final kind = nextCreateFailure!;
      nextCreateFailure = null;
      return CustomFoodFailure(kind);
    }
    final now = DateTime.now().toUtc();
    final item = FoodItem(
      id: '123e4567-e89b-42d3-a456-426614174099',
      englishName: d.name,
      localName: d.localName,
      category: d.category,
      description: d.description.isEmpty
          ? 'Custom food added by you.'
          : d.description,
      nutrition: d.nutrition,
      servings: d.servings,
      isBuiltIn: false,
      ownerUserId: authenticatedUserId,
      aliases: d.aliases,
      provenance: FoodProvenance(
        sourceName: 'User provided',
        sourceReference: 'Custom food entry',
        quality: FoodDataQuality.userProvided,
        notes: 'Not independently verified.',
      ),
      createdAt: now,
      updatedAt: now,
    );
    created.add(item);
    return CustomFoodSuccess(item);
  }

  @override
  Future<CustomFoodResult<FoodItem>> updateCustom(
    FoodItem f,
    CustomFoodDraft d, {
    DateTime? expectedUpdatedAt,
  }) async {
    final updated = FoodItem(
      id: f.id,
      englishName: d.name.trim(),
      localName: d.localName,
      category: d.category,
      description: d.description,
      nutrition: d.nutrition,
      servings: d.servings,
      isBuiltIn: false,
      ownerUserId: authenticatedUserId,
      aliases: d.aliases,
      provenance: f.provenance,
      createdAt: f.createdAt,
      updatedAt: DateTime.utc(2026, 12, 19),
    );
    return CustomFoodSuccess(updated);
  }

  @override
  Future<CustomFoodResult<void>> deleteCustom(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async => const CustomFoodSuccess(null);
}

class _FakeMeals implements MealRepository {
  final entries = <MealEntry>[];
  int deleteCalls = 0;
  bool failAdd = false;
  bool throwNextAdd = false;
  bool failList = false;
  Completer<MealRepositoryResult<List<MealEntry>>>? pendingList;
  @override
  String? get currentUserId => '123e4567-e89b-42d3-a456-426614174000';
  @override
  Future<MealRepositoryResult<MealEntry>> add(MealEntryDraft d) async {
    if (throwNextAdd) {
      throwNextAdd = false;
      throw StateError('meal write failed');
    }
    if (failAdd) {
      return const MealRepositoryFailure(MealRepositoryFailureKind.unavailable);
    }
    final now = DateTime.now().toUtc();
    final e = MealEntry(
      id: '123e4567-e89b-42d3-a456-426614174099',
      ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
      foodId: d.foodId,
      foodName: d.foodName,
      mealType: d.mealType,
      calendarDate: d.calendarDate,
      quantityGrams: d.quantityGrams,
      nutrition: d.nutrition,
      createdAt: now,
      updatedAt: now,
    );
    entries.add(e);
    return MealRepositorySuccess(e);
  }

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listForDate(
    DateTime date, {
    MealType? mealType,
    int limit = 100,
  }) async {
    if (pendingList != null) {
      return pendingList!.future;
    }
    return failList
        ? const MealRepositoryFailure(MealRepositoryFailureKind.unavailable)
        : MealRepositorySuccess(
            entries
                .where(
                  (e) =>
                      e.calendarDate.year == date.year &&
                      e.calendarDate.month == date.month &&
                      e.calendarDate.day == date.day &&
                      (mealType == null || e.mealType == mealType),
                )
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
  }) async => MealRepositorySuccess(entries);
  @override
  Future<MealRepositoryResult<MealEntry>> update(
    String id,
    MealEntryDraft d, {
    DateTime? expectedUpdatedAt,
  }) async {
    final index = entries.indexWhere((entry) => entry.id == id);
    if (index < 0) {
      return MealRepositoryFailure(MealRepositoryFailureKind.notFound);
    }
    final old = entries[index];
    final updated = MealEntry(
      id: old.id,
      ownerUserId: old.ownerUserId,
      foodId: d.foodId,
      foodName: d.foodName,
      mealType: d.mealType,
      calendarDate: d.calendarDate,
      quantityGrams: d.quantityGrams,
      nutrition: d.nutrition,
      createdAt: old.createdAt,
      updatedAt: DateTime.now().toUtc(),
    );
    entries[index] = updated;
    return MealRepositorySuccess(updated);
  }

  @override
  Future<MealRepositoryResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    deleteCalls++;
    entries.removeWhere((entry) => entry.id == id);
    return const MealRepositorySuccess(null);
  }
}

MealEntry _entry(MealType type, {DateTime? date, String? foodName}) {
  final now = DateTime.now().toUtc();
  return MealEntry(
    id: '123e4567-e89b-42d3-a456-426614174099',
    ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
    foodId: 'banana',
    foodName: foodName ?? 'Banana (saved name)',
    mealType: type,
    calendarDate: date ?? DateTime.now(),
    quantityGrams: 100,
    nutrition: FoodNutrition(
      caloriesKcal: 70,
      proteinG: 0.9,
      carbohydratesG: 18,
      fatG: 0.2,
    ),
    createdAt: now,
    updatedAt: now,
  );
}

MealEntry _savedEntry({String foodId = 'banana'}) {
  final now = DateTime.now().toUtc();
  return MealEntry(
    id: '123e4567-e89b-42d3-a456-426614174088',
    ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
    foodId: foodId,
    foodName: 'Saved meal name',
    mealType: MealType.lunch,
    calendarDate: DateTime(2026, 12, 1),
    quantityGrams: 100,
    nutrition: FoodNutrition(
      caloriesKcal: 70,
      proteinG: 0.9,
      carbohydratesG: 18,
      fatG: 0.2,
    ),
    createdAt: now,
    updatedAt: now,
  );
}

class _UnavailableOriginalFoodRepository implements FoodRepository {
  @override
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  }) => const _SampleFoodsRepository().browse(
    query: query,
    offset: offset,
    limit: limit,
  );

  @override
  Future<FoodItem?> getById(String id) async => null;
}

class _FailingOriginalFoodRepository
    extends _UnavailableOriginalFoodRepository {
  @override
  Future<FoodItem?> getById(String id) async => throw StateError('temporary');
}

class _PagedFoodRepository implements FoodRepository {
  late final List<FoodItem> foods = List.generate(115, (index) {
    final timestamp = DateTime.now().toUtc().toIso8601String();
    return FoodItem.fromJson({
      ..._sampleBanana.toJson(),
      'id': '123e4567-e89b-42d3-a456-${index.toString().padLeft(12, '0')}',
      'english_name': 'Custom food ${index.toString().padLeft(3, '0')}',
      'food_category': 'ingredients',
      'is_built_in': false,
      'owner_user_id': '123e4567-e89b-42d3-a456-426614174000',
      'created_at': timestamp,
      'updated_at': timestamp,
    });
  });

  @override
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  }) async {
    final term = query.trim().toLowerCase();
    final matching = foods
        .where(
          (food) =>
              term.isEmpty || food.englishName.toLowerCase().contains(term),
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
      foods.where((food) => food.id == id).firstOrNull;
}

class _CountingFoodRepository implements FoodRepository {
  final _SampleFoodsRepository _repo = const _SampleFoodsRepository();
  int browseCalls = 0;

  @override
  Future<FoodPage> browse({String query = '', int offset = 0, int limit = 30}) {
    browseCalls++;
    return _repo.browse(query: query, offset: offset, limit: limit);
  }

  @override
  Future<FoodItem?> getById(String id) => _repo.getById(id);
}

class _DetailCustomRepository implements FoodRepository, CustomFoodRepository {
  _DetailCustomRepository() {
    final now = DateTime.utc(2026, 12, 18);
    food = FoodItem(
      id: '123e4567-e89b-42d3-a456-426614174050',
      englishName: 'Custom detail sample',
      category: FoodCategory.ingredients,
      description: 'Editable custom food.',
      nutrition: FoodNutrition(
        caloriesKcal: 120,
        proteinG: 6,
        carbohydratesG: 14,
        fatG: 3,
      ),
      servings: const [],
      isBuiltIn: false,
      ownerUserId: _owner,
      aliases: const [],
      provenance: FoodProvenance(
        sourceName: 'User provided',
        sourceReference: 'Custom food entry',
        quality: FoodDataQuality.userProvided,
        notes: 'Not independently verified.',
      ),
      createdAt: now,
      updatedAt: now,
    );
  }

  static const _owner = '123e4567-e89b-42d3-a456-426614174000';
  late FoodItem food;
  int deleteCalls = 0;
  int getByIdCalls = 0;
  bool throwNextDelete = false;
  bool throwNextGetById = false;
  CustomFoodFailureKind? nextDeleteFailure;
  Completer<FoodItem?>? pendingGetById;
  Completer<CustomFoodResult<void>>? pendingDelete;

  @override
  String? get authenticatedUserId => _owner;

  @override
  bool canManage(FoodItem item) =>
      !item.isBuiltIn && item.ownerUserId == _owner;

  @override
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  }) async => FoodPage(foods: [food], totalCount: 1, offset: offset);

  @override
  Future<FoodItem?> getById(String id) async {
    getByIdCalls++;
    if (pendingGetById != null) return pendingGetById!.future;
    if (throwNextGetById) {
      throwNextGetById = false;
      throw StateError('food detail fetch failed');
    }
    return food.id == id ? food : null;
  }

  @override
  Future<CustomFoodResult<List<FoodItem>>> searchCustom({
    String query = '',
  }) async => CustomFoodSuccess([food]);

  @override
  Future<CustomFoodResult<FoodItem?>> getCustomById(String id) async =>
      CustomFoodSuccess(food.id == id ? food : null);

  @override
  Future<CustomFoodResult<FoodItem>> createCustom(
    CustomFoodDraft draft,
  ) async => const CustomFoodFailure(CustomFoodFailureKind.unavailable);

  @override
  Future<CustomFoodResult<FoodItem>> updateCustom(
    FoodItem existing,
    CustomFoodDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async {
    food = FoodItem(
      id: existing.id,
      englishName: draft.name.trim(),
      localName: draft.localName,
      category: draft.category,
      description: draft.description,
      nutrition: draft.nutrition,
      servings: draft.servings,
      isBuiltIn: false,
      ownerUserId: _owner,
      aliases: draft.aliases,
      provenance: existing.provenance,
      createdAt: existing.createdAt,
      updatedAt: DateTime.utc(2026, 12, 19),
    );
    return CustomFoodSuccess(food);
  }

  @override
  Future<CustomFoodResult<void>> deleteCustom(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    deleteCalls++;
    if (throwNextDelete) {
      throwNextDelete = false;
      throw StateError('custom food delete failed');
    }
    if (nextDeleteFailure != null) {
      final kind = nextDeleteFailure!;
      nextDeleteFailure = null;
      return CustomFoodFailure(kind);
    }
    if (pendingDelete != null) return pendingDelete!.future;
    return const CustomFoodSuccess(null);
  }
}

class _CountingMeals extends _FakeMeals {
  int listCalls = 0;

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listForDate(
    DateTime date, {
    MealType? mealType,
    int limit = 100,
  }) {
    listCalls++;
    return super.listForDate(date, mealType: mealType, limit: limit);
  }
}

class _StaticFoodsRepository implements FoodRepository {
  const _StaticFoodsRepository(this.foods);
  final List<FoodItem> foods;

  @override
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  }) async => FoodPage(
    foods: foods.skip(offset).take(limit).toList(),
    totalCount: foods.length,
    offset: offset,
  );

  @override
  Future<FoodItem?> getById(String id) async =>
      foods.where((food) => food.id == id).firstOrNull;
}

const _sampleOwner = '123e4567-e89b-42d3-a456-426614174000';

final _sampleBanana = FoodItem(
  id: '123e4567-e89b-42d3-a456-426614174102',
  englishName: 'Banana',
  localName: 'کیلا',
  category: FoodCategory.fruits,
  description: 'Sweet saved fruit.',
  nutrition: FoodNutrition(
    caloriesKcal: 89,
    proteinG: 1.1,
    carbohydratesG: 22.8,
    fatG: 0.3,
    fiberG: 2.6,
    sugarG: 12.2,
  ),
  servings: [
    FoodServing(
      id: 'serving-banana',
      label: '1 serving (118 g)',
      weightGrams: 118,
    ),
  ],
  isBuiltIn: false,
  ownerUserId: _sampleOwner,
  aliases: const ['kela'],
  provenance: FoodProvenance(
    sourceName: 'User provided',
    sourceReference: 'Custom food entry',
    quality: FoodDataQuality.userProvided,
    notes: 'Not independently verified.',
  ),
  createdAt: DateTime.utc(2026, 12, 18),
  updatedAt: DateTime.utc(2026, 12, 18),
);

final _sampleApple = FoodItem(
  id: '123e4567-e89b-42d3-a456-426614174103',
  englishName: 'Apple',
  localName: 'سیب',
  category: FoodCategory.fruits,
  description: 'Crisp saved fruit.',
  nutrition: FoodNutrition(
    caloriesKcal: 52,
    proteinG: 0.3,
    carbohydratesG: 13.8,
    fatG: 0.2,
  ),
  servings: [
    FoodServing(
      id: 'serving-apple',
      label: '1 serving (182 g)',
      weightGrams: 182,
    ),
  ],
  isBuiltIn: false,
  ownerUserId: _sampleOwner,
  aliases: const ['seb'],
  provenance: FoodProvenance(
    sourceName: 'User provided',
    sourceReference: 'Custom food entry',
    quality: FoodDataQuality.userProvided,
    notes: 'Not independently verified.',
  ),
  createdAt: DateTime.utc(2026, 12, 18),
  updatedAt: DateTime.utc(2026, 12, 18),
);

final _sampleMango = FoodItem(
  id: '123e4567-e89b-42d3-a456-426614174104',
  englishName: 'Mango',
  localName: 'آم',
  category: FoodCategory.fruits,
  description: 'Ripe saved fruit.',
  nutrition: FoodNutrition(
    caloriesKcal: 60,
    proteinG: 0.8,
    carbohydratesG: 15,
    fatG: 0.4,
  ),
  servings: const [],
  isBuiltIn: false,
  ownerUserId: _sampleOwner,
  aliases: const ['aam'],
  provenance: FoodProvenance(
    sourceName: 'User provided',
    sourceReference: 'Custom food entry',
    quality: FoodDataQuality.userProvided,
    notes: 'Not independently verified.',
  ),
  createdAt: DateTime.utc(2026, 12, 18),
  updatedAt: DateTime.utc(2026, 12, 18),
);

class _SampleFoodsRepository implements FoodRepository {
  const _SampleFoodsRepository();

  static final List<FoodItem> _foods = [
    _sampleBanana,
    _sampleApple,
    _sampleMango,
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
              (food.localName?.toLowerCase().contains(term) ?? false) ||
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

class _FailingBrowseFoodRepository implements FoodRepository {
  _FailingBrowseFoodRepository(this.nextError);

  Object? nextError;

  @override
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  }) async {
    if (nextError != null) {
      throw nextError!;
    }
    return const _SampleFoodsRepository().browse(
      query: query,
      offset: offset,
      limit: limit,
    );
  }

  @override
  Future<FoodItem?> getById(String id) =>
      const _SampleFoodsRepository().getById(id);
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
