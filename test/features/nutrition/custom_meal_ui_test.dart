import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/data/built_in_food_catalog.dart';
import 'package:fittrack/features/nutrition/data/combined_food_repository.dart';
import 'package:fittrack/features/nutrition/domain/custom_food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_page.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_source_view.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/presentation/custom_food_form_page.dart';
import 'package:fittrack/features/nutrition/presentation/daily_meals_page.dart';
import 'package:fittrack/features/nutrition/presentation/daily_nutrition_dashboard_page.dart';
import 'package:fittrack/features/nutrition/presentation/meal_entry_form_page.dart';
import 'package:fittrack/features/nutrition/presentation/food_detail_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/domain/food_serving.dart';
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
    final food = builtInFoodCatalog.firstWhere((f) => f.id == 'banana');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: MealEntryFormPage(
          date: DateTime.now(),
          repository: const BuiltInFoodRepository(),
          mealRepository: repository,
          initialFood: food,
          initialMealType: MealType.dinner,
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final source in ['All Foods', 'Fruits', 'Custom Foods']) {
      expect(find.widgetWithText(ChoiceChip, source), findsOneWidget);
    }
    expect(find.text('All categories'), findsNothing);
    expect(find.text('Breads'), findsNothing);
    final quantityField = find.widgetWithText(
      TextField,
      'Consumed quantity (g)',
    );
    await tester.scrollUntilVisible(
      quantityField,
      250,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.enterText(quantityField, '50');
    await tester.pump();
    await tester.scrollUntilVisible(
      find.textContaining('44.5 kcal'),
      250,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    expect(find.textContaining('44.5 kcal'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Save meal'),
      250,
      scrollable: find.byType(Scrollable).hitTestable().first,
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
          repository: const BuiltInFoodRepository(),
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
        MaterialApp(
          home: FoodDetailPage(
            foodId: 'banana',
            repository: const BuiltInFoodRepository(),
            date: DateTime(2026, 12, 3, 18),
            mealRepository: meals,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log this food'));
      await tester.pumpAndSettle();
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
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          home: NutritionPage(
            repository: const BuiltInFoodRepository(),
            mealRepository: meals,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Foods'));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(ListView).hitTestable().first,
        const Offset(0, -250),
      );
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
          repository: const BuiltInFoodRepository(),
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
      find.textContaining('no longer available in the catalog'),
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
        find.textContaining('no longer available in the catalog'),
        findsNothing,
      );
      expect(repository.entries.single.foodName, 'Saved meal name');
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
    await tester.tap(find.text('Custom Foods'));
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
    await tester.scrollUntilVisible(
      find.text('Save meal'),
      300,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.ensureVisible(find.text('Save meal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save meal'));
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
        MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: DailyMealsPage(
            repository: repository,
            foodRepository: const BuiltInFoodRepository(),
            date: DateTime(2026, 12, 3),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final displayedDate = MaterialLocalizations.of(
        tester.element(find.byType(DailyMealsPage)),
      ).formatMediumDate(DateTime(2026, 12, 3));
      expect(find.text(displayedDate), findsOneWidget);
      expect(find.text('Breakfast'), findsNWidgets(2));
      expect(find.text('Lunch'), findsNWidgets(2));
      expect(find.text('Dinner'), findsNWidgets(2));
      expect(find.text('Snacks'), findsNWidgets(2));
      expect(find.text('No foods logged for this meal.'), findsNWidgets(3));
      for (final meal in MealType.values) {
        expect(find.widgetWithText(OutlinedButton, meal.label), findsOneWidget);
      }
      final addBreakfast = find.widgetWithText(
        OutlinedButton,
        MealType.breakfast.label,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -400));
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
      await tester.drag(find.byType(ListView), const Offset(0, -1000));
      await tester.pumpAndSettle();
      expect(find.text('Banana (saved name)'), findsOneWidget);
      expect(find.text('1 meal entry'), findsOneWidget);
      expect(find.text('1 · 70 kcal'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      await tester.ensureVisible(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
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
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: DailyMealsPage(
          repository: _FakeMeals(),
          foodRepository: const BuiltInFoodRepository(),
          date: DateTime(2026, 12, 3),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nothing logged for this day'), findsOneWidget);
    expect(find.text('Choose a meal to start'), findsOneWidget);
    for (final meal in MealType.values) {
      expect(find.widgetWithText(OutlinedButton, meal.label), findsOneWidget);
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
        MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: DailyMealsPage(
            repository: _FakeMeals()
              ..entries.add(
                _entry(
                  MealType.dinner,
                  date: DateTime(2026, 12, 3),
                  foodName: 'A very long saved food name that should wrap across narrow screens',
                ),
              ),
            foodRepository: const BuiltInFoodRepository(),
            date: DateTime(2026, 12, 3),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('very long saved food name'), findsOneWidget);
      expect(find.text('Protein · 0.9 g'), findsOneWidget);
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
          repository: const BuiltInFoodRepository(),
          mealRepository: meals,
          initialFood: builtInFoodCatalog.firstWhere((f) => f.id == 'banana'),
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
    await tester.enterText(quantity, '175');
    await tester.scrollUntilVisible(
      find.text('Save meal'),
      250,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.ensureVisible(find.text('Save meal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save meal'));
    await tester.pumpAndSettle();
    expect(find.textContaining('changes are still here'), findsOneWidget);
    expect(find.text('Banana'), findsOneWidget);
    expect(tester.widget<TextField>(quantity).controller!.text, '175');
  });

  testWidgets('meal retrieval failure stays distinct and retries', (
    tester,
  ) async {
    final meals = _FakeMeals()..failList = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: DailyMealsPage(
          repository: meals,
          foodRepository: const BuiltInFoodRepository(),
          date: DateTime(2026, 12, 3),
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
        MaterialApp(
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: 'banana',
            repository: const BuiltInFoodRepository(),
            date: DateTime(2026, 12, 3),
            mealRepository: meals,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('150 g'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log this food'));
      await tester.pumpAndSettle();
      final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
      await tester.scrollUntilVisible(
        quantity,
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(quantity);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(quantity).controller!.text, '150');
      await tester.enterText(quantity, '125');
      await tester.scrollUntilVisible(
        find.text('Save meal'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save meal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save meal'));
      await tester.pumpAndSettle();
      expect(meals.entries.single.quantityGrams, 125);

      await tester.tap(find.text('1 serving (118 g)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log this food'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        quantity,
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(quantity);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(quantity).controller!.text, '118');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('meal form defaults quantity to 100 g when no initial weight is given', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MealEntryFormPage(
          date: DateTime(2026, 12, 3),
          repository: const BuiltInFoodRepository(),
          mealRepository: _FakeMeals(),
          initialFood: builtInFoodCatalog.firstWhere((f) => f.id == 'banana'),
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
  });

  testWidgets(
    'logging from food detail shows confirmation and refreshes Overview and Meals without reloading catalog',
    (tester) async {
      final foods = _CountingFoodRepository();
      final meals = _FakeMeals();
      final selectedDate = stepsCalendarDate(
        DateTime.now().subtract(const Duration(days: 1)),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionPage(repository: foods, mealRepository: meals),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
      await tester.tap(find.text('Banana'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log this food'));
      await tester.pumpAndSettle();
      // MealEntryFormPage loads its own food picker once on open.
      final browseCallsAfterPickerLoad = foods.browseCalls;
      expect(browseCallsAfterPickerLoad, browseCallsBeforeLog + 1);
      await tester.scrollUntilVisible(
        find.text('Save meal'),
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(find.text('Save meal'));
      await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(DailyMealsPage),
          matching: find.text('1 meal entry'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(DailyMealsPage),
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
      );
      await tester.tap(find.text('Open detail'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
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
      final logButtonFinder = find.widgetWithText(FilledButton, 'Log this food');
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
      );

      await tester.tap(find.text('Open detail'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(lastResult, isNull);

      await tester.tap(find.text('Open detail'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit custom food'));
      await tester.pumpAndSettle();
      await _enterForm(tester, 'Food name *', 'Updated custom sample');
      // Release focus so caret-reveal cannot pull ListView back to the top.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final saveChanges = find.widgetWithText(FilledButton, 'Save changes');
      await tester.ensureVisible(saveChanges);
      await tester.pumpAndSettle();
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
          builder: (context, version, _) => MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(
              repository: foods,
              mealRepository: meals,
              refreshVersion: version,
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
          of: find.byType(DailyMealsPage),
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
        MaterialApp(
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: repository.food.id,
            repository: repository,
          ),
        ),
      );
      expect(find.byType(AppLoadingIndicator), findsOneWidget);
      await tester.pumpAndSettle();

      final categoryChip = find.widgetWithText(Chip, FoodCategory.ingredients.label);
      expect(tester.getRect(categoryChip).width, lessThan(400));
      expect(find.byType(SectionHeader), findsOneWidget);
      expect(find.text('Data source'), findsNothing);
      expect(find.text('Custom food entry'), findsNothing);

      await tester.tap(find.text('1 spoon (12.5 g)'));
      await tester.pumpAndSettle();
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
            .widget<TextFormField>(find.widgetWithText(TextFormField, 'Fiber (g)'))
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
      final removeButtons = find.byTooltip('Remove serving');
      await tester.ensureVisible(removeButtons.first);
      await tester.tap(removeButtons.first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('serving_row_serving-2')), findsOneWidget);

      // Inline serving-row validation when weight is cleared.
      final weightField = find.descendant(
        of: find.byKey(const ValueKey('serving_row_serving-2')),
        matching: find.widgetWithText(TextFormField, 'Weight (g)'),
      );
      await tester.ensureVisible(weightField);
      await tester.enterText(weightField, '');
      await tester.pump();
      expect(find.text('Enter a weight in grams.'), findsOneWidget);

      await tester.enterText(weightField, '85.5');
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
      expect(savedFood?.servings.single.weightGrams, 85.5);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('custom food form renders unavailable state without repository', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: CustomFoodFormPage()),
    );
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
      );
      await tester.tap(find.text('Open detail'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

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
      await tester.pumpAndSettle();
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
        find.text('Food could not be saved. Your entries are still here; try again.'),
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
            repository: const BuiltInFoodRepository(),
            mealRepository: meals,
            initialFood: builtInFoodCatalog.firstWhere(
              (f) => f.id == 'banana',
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
        matching: find.byTooltip('Remove serving'),
      );
      await tester.ensureVisible(removeRow1);
      await tester.pumpAndSettle();
      await tester.tap(removeRow1);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(row1, findsNothing);
      expect(find.byKey(const ValueKey('serving_row_serving-2')), findsOneWidget);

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
            repository: const BuiltInFoodRepository(),
            mealRepository: _FakeMeals(),
            initialFood: fractionalFood,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fractionalChip = find.widgetWithText(ActionChip, '1 spoon (12.5 g)');
      await tester.scrollUntilVisible(
        fractionalChip,
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.tap(fractionalChip);
      await tester.pumpAndSettle();

      final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
      expect(tester.widget<TextField>(quantity).controller!.text, '12.5');
      expect(find.text('Nutrition preview · 12.5 g'), findsOneWidget);

      await tester.tap(find.widgetWithText(ActionChip, '1 cup (100 g)'));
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
        MaterialApp(
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: repository.food.id,
            repository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(repository.getByIdCalls, 1);
      expect(find.text('Food details could not be loaded'), findsOneWidget);
      final retryButton = find.widgetWithText(FilledButton, 'Retry');
      expect(retryButton, findsOneWidget);

      await tester.tap(retryButton);
      await tester.pumpAndSettle();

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
        MaterialApp(
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: repository.food.id,
            repository: repository,
            mealRepository: meals,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, '1 bowl'));
      await tester.pumpAndSettle();
      expect(find.text('50 g serving'), findsOneWidget);
      expect(find.text('60.0 kcal'), findsOneWidget);

      await tester.tap(find.text('Edit custom food'));
      await tester.pumpAndSettle();
      final row1 = find.byKey(const ValueKey('serving_row_serving-1'));
      final row1Weight = find.descendant(
        of: row1,
        matching: find.widgetWithText(TextFormField, 'Weight (g)'),
      );
      await tester.ensureVisible(row1Weight);
      await tester.pumpAndSettle();
      await tester.enterText(row1Weight, '250');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final saveChanges = find.widgetWithText(FilledButton, 'Save changes');
      await tester.ensureVisible(saveChanges);
      await tester.pumpAndSettle();
      await tester.tap(saveChanges);
      await tester.pumpAndSettle();

      expect(
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '1 bowl')).selected,
        isTrue,
      );
      expect(find.text('250 g serving'), findsOneWidget);
      expect(find.text('300.0 kcal'), findsOneWidget);

      await tester.ensureVisible(find.text('Log this food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log this food'));
      await tester.pumpAndSettle();
      final quantity = find.widgetWithText(TextField, 'Consumed quantity (g)');
      await tester.scrollUntilVisible(
        quantity,
        250,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(quantity);
      await tester.pumpAndSettle();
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
        MaterialApp(
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: repository.food.id,
            repository: repository,
            mealRepository: meals,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, '1 bowl'));
      await tester.pumpAndSettle();
      expect(find.text('50 g serving'), findsOneWidget);
      expect(find.text('60.0 kcal'), findsOneWidget);

      await tester.tap(find.text('Edit custom food'));
      await tester.pumpAndSettle();
      final row1 = find.byKey(const ValueKey('serving_row_serving-1'));
      final removeRow1 = find.descendant(
        of: row1,
        matching: find.byTooltip('Remove serving'),
      );
      await tester.ensureVisible(removeRow1);
      await tester.pumpAndSettle();
      await tester.tap(removeRow1);
      await tester.pumpAndSettle();
      final saveChanges = find.widgetWithText(FilledButton, 'Save changes');
      await tester.ensureVisible(saveChanges);
      await tester.pumpAndSettle();
      await tester.tap(saveChanges);
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ChoiceChip, '1 bowl'), findsNothing);
      expect(
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '100 g')).selected,
        isTrue,
      );
      expect(find.text('100 g serving'), findsOneWidget);
      expect(find.text('120.0 kcal'), findsOneWidget);

      await tester.ensureVisible(find.text('Log this food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log this food'));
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
          );
          await tester.pumpAndSettle();

          final energyValue = find.text('12,345.6 kcal');
          await tester.ensureVisible(energyValue);
          await tester.pumpAndSettle();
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
          await tester.pumpAndSettle();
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
          await tester.pumpAndSettle();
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
      );
      await tester.tap(find.text('Open detail'));
      await tester.pumpAndSettle();

      final logFinder = find.widgetWithText(FilledButton, 'Log this food');
      final editFinder = find.widgetWithText(OutlinedButton, 'Edit custom food');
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
      expect(deleteRect.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));

      // Verify narrow viewport + enlarged text scale does not overflow.
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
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
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open detail'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Edit and Delete remain functional.
      await tester.ensureVisible(editFinder);
      await tester.pumpAndSettle();
      await tester.tap(editFinder);
      await tester.pumpAndSettle();
      expect(find.byType(CustomFoodFormPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.ensureVisible(deleteFinder);
      await tester.pumpAndSettle();
      await tester.tap(deleteFinder);
      await tester.pumpAndSettle();
      expect(find.text('Delete custom food?'), findsOneWidget);
      final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
      await tester.ensureVisible(confirmDelete);
      await tester.pumpAndSettle();
      await tester.tap(confirmDelete);
      await tester.pumpAndSettle();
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
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: repository.food.id,
              repository: repository,
              mealRepository: _FakeMeals(),
            ),
          ),
        );
        await tester.pumpAndSettle();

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
              .getSemantics(find.bySemanticsLabel('Saturated fat, not reported'))
              .getSemanticsData()
              .label,
          'Saturated fat, not reported',
        );
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(360, 800);
        await tester.pumpAndSettle();
        final narrowCardRect = tester.getRect(find.byType(Card).first);
        expect(narrowCardRect.left, closeTo(AppSpacing.lg, 0.5));
        expect(narrowCardRect.right, closeTo(360 - AppSpacing.lg, 0.5));
        expect(narrowCardRect.width, closeTo(360 - (AppSpacing.lg * 2), 0.5));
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
          MaterialApp(
            theme: AppTheme.light,
            home: const FoodDetailPage(
              foodId: 'banana',
              repository: BuiltInFoodRepository(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.widgetWithText(Chip, 'Built-in · reference data'),
          findsOneWidget,
        );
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
            id: 'estimated-sample',
            englishName: 'Estimated built-in sample',
            category: FoodCategory.ingredients,
            description: 'Estimated data quality sample.',
            nutrition: FoodNutrition(
              caloriesKcal: 100,
              proteinG: 5,
              carbohydratesG: 10,
              fatG: 4,
            ),
            servings: const [],
            isBuiltIn: true,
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
          MaterialApp(
            key: const ValueKey('estimated_food_app'),
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: estimatedRepo.food.id,
              repository: estimatedRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(Chip, 'Built-in · estimated'),
          findsOneWidget,
        );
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
        MaterialApp(
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: repository.food.id,
            repository: repository,
            mealRepository: _FakeMeals(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> attemptDelete(CustomFoodFailureKind kind) async {
        repository.nextDeleteFailure = kind;
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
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
        );
        await tester.pumpAndSettle();

        final deleteButton = find.widgetWithText(TextButton, 'Delete');
        await tester.ensureVisible(deleteButton);
        await tester.pumpAndSettle();
        await tester.tap(deleteButton);
        await tester.pumpAndSettle();

        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        expect(dialog.scrollable, isTrue);
        expect(tester.takeException(), isNull);

        final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
        await tester.ensureVisible(confirmDelete);
        await tester.pumpAndSettle();
        await tester.tap(confirmDelete);
        await tester.pump();

        final deletingNode = tester.getSemantics(
          find.bySemanticsLabel('Deleting $longName'),
        );
        expect(deletingNode.flagsCollection.isLiveRegion, isTrue);

        repository.pendingDelete!.complete(
          const CustomFoodFailure(CustomFoodFailureKind.unavailable),
        );
        await tester.pumpAndSettle();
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
        MaterialApp(
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: repository.food.id,
            repository: repository,
            mealRepository: _FakeMeals(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollable = find.byType(Scrollable).first;
      await tester.drag(scrollable, const Offset(0, -180));
      await tester.pumpAndSettle();
      final scrollPosition = tester.state<ScrollableState>(scrollable).position;
      final offsetBeforeEdit = scrollPosition.pixels;
      expect(offsetBeforeEdit, greaterThan(0));

      final editButton = find.widgetWithText(OutlinedButton, 'Edit custom food');
      await tester.ensureVisible(editButton);
      await tester.pumpAndSettle();
      await tester.tap(editButton);
      await tester.pumpAndSettle();

      final nameField = find.widgetWithText(TextFormField, 'Food name *');
      await tester.enterText(nameField, 'Updated without flash');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      final pendingRefresh = Completer<FoodItem?>();
      repository.pendingGetById = pendingRefresh;
      final saveChanges = find.widgetWithText(FilledButton, 'Save changes');
      await tester.ensureVisible(saveChanges);
      await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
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
          MaterialApp(
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: repository.food.id,
              repository: repository,
              mealRepository: _FakeMeals(),
            ),
          ),
        );
        await tester.pumpAndSettle();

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
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '100 g'))
              .selected,
          isTrue,
        );

        await tester.tap(find.widgetWithText(ChoiceChip, 'Pinch (12.345 g)'));
        await tester.pumpAndSettle();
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
          MaterialApp(
            key: const ValueKey('unavailable_food_app'),
            theme: AppTheme.light,
            home: FoodDetailPage(
              foodId: repository.food.id,
              repository: repository,
              mealRepository: _FakeMeals(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(Chip, 'Nutrition unavailable'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Nutrition unavailable; complete values required to save.',
          ),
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
        MaterialApp(
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: repository.food.id,
            repository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final errorIconWell = tester.widget<Container>(
        find
            .ancestor(
              of: find.byIcon(Icons.cloud_off_outlined),
              matching: find.byType(Container),
            )
            .first,
      );
      final errorDecoration = errorIconWell.decoration! as BoxDecoration;
      expect(
        errorDecoration.color,
        AppTheme.light.colorScheme.errorContainer,
      );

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
        MaterialApp(
          key: const ValueKey('direction_app'),
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: 'latin-local',
            repository: multiRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kela (banana)'), findsNothing);
      final categoryIcon = tester.widget<Icon>(find.byIcon(Icons.restaurant_menu));
      expect(categoryIcon.size, AppIconSizes.small);

      // Updating foodId in place triggers didUpdateWidget reload.
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('direction_app'),
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: 'urdu-local',
            repository: multiRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Banana Urdu'), findsOneWidget);
      expect(find.text('کیلا'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food detail shows Apple through CombinedFoodRepository without Urdu text or Data source section',
    (tester) async {
      final combinedRepository = CombinedFoodRepository(
        builtIn: const BuiltInFoodRepository(),
        custom: _FakeCustomFoods(),
      );
      final resolvedApple = await combinedRepository.getById('apple');
      expect(resolvedApple, isNotNull);
      expect(resolvedApple!.id, 'apple');
      expect(resolvedApple.englishName, 'Apple');
      expect(resolvedApple.localName, 'سیب');
      expect(resolvedApple.aliases, ['seb']);
      expect(resolvedApple.nutrition!.caloriesKcal, 52);
      expect(resolvedApple.servings.single.weightGrams, 182);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: 'apple',
            repository: combinedRepository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Apple'), findsOneWidget);
      expect(find.text('Apple with skin'), findsNothing);
      expect(find.text('سیب'), findsNothing);
      expect(
        find.widgetWithText(Chip, 'Built-in · reference data'),
        findsOneWidget,
      );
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
        MaterialApp(
          key: const ValueKey('non_url_source_app'),
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: 'manual-ref-food',
            repository: _StaticFoodsRepository([nonUrlFood]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Manual reference sample'), findsOneWidget);
      expect(find.text('Data source'), findsNothing);
      expect(find.text('Regional Nutrition Handbook'), findsNothing);
      expect(find.text('Print edition 2024'), findsNothing);
      expect(find.text('Not online.'), findsNothing);
      expect(find.text('Copy source link'), findsNothing);

      // Verify Mango remains intact without Data source section.
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('mango_detail_app'),
          theme: AppTheme.light,
          home: FoodDetailPage(
            foodId: 'mango',
            repository: combinedRepository,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mango'), findsOneWidget);
      expect(find.text('آم'), findsNothing);
      expect(find.text('60.0 kcal'), findsOneWidget);
      expect(find.text('Data source'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom food form validates search aliases inline and saves trimmed valid aliases',
    (tester) async {
      final repository = _FakeCustomFoods();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Up to 20 aliases, max 80 characters each (e.g. daal, masoor).',
        ),
        findsOneWidget,
      );

      await _enterForm(tester, 'Food name *', 'Red lentils');
      await _enterForm(tester, 'Calories (kcal) *', '116');
      await _enterForm(tester, 'Protein (g) *', '9');
      await _enterForm(tester, 'Carbohydrates (g) *', '20');
      await _enterForm(tester, 'Fat (g) *', '0.4');

      Future<void> tapSave() async {
        await tester.scrollUntilVisible(
          find.text('Save food'),
          250,
          scrollable: find.byType(Scrollable).hitTestable().first,
        );
        await tester.ensureVisible(find.text('Save food'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save food'));
        await tester.pumpAndSettle();
      }

      // More than 20 aliases fails inline without throwing or saving.
      final tooMany = List.generate(21, (i) => 'alias$i').join(', ');
      await _enterForm(
        tester,
        'Search aliases (comma separated, optional)',
        tooMany,
      );
      await tester.pumpAndSettle();
      await tapSave();
      expect(find.text('Enter 20 search aliases or fewer.'), findsOneWidget);
      expect(repository.created, isEmpty);
      expect(tester.takeException(), isNull);

      // Single alias longer than 80 characters fails inline.
      await _enterForm(
        tester,
        'Search aliases (comma separated, optional)',
        'a' * 81,
      );
      await tester.pumpAndSettle();
      await tapSave();
      expect(
        find.text('Each alias must be 80 characters or fewer.'),
        findsOneWidget,
      );
      expect(repository.created, isEmpty);
      expect(tester.takeException(), isNull);

      // Case-insensitive duplicates fail inline.
      await _enterForm(
        tester,
        'Search aliases (comma separated, optional)',
        'daal, Daal',
      );
      await tester.pumpAndSettle();
      await tapSave();
      expect(find.text('Remove duplicate alias "Daal".'), findsOneWidget);
      expect(repository.created, isEmpty);
      expect(tester.takeException(), isNull);

      // Valid aliases save trimmed with empty segments dropped.
      await _enterForm(
        tester,
        'Search aliases (comma separated, optional)',
        ' daal , masoor , ',
      );
      await tester.pumpAndSettle();
      await tapSave();
      expect(repository.created, hasLength(1));
      expect(repository.created.single.aliases, ['daal', 'masoor']);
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
        find.widgetWithText(DropdownButtonFormField<FoodCategory>, 'Category *'),
        find.widgetWithText(TextField, 'Urdu/local name (optional)'),
        find.widgetWithText(TextFormField, 'Description (optional)'),
        find.widgetWithText(
          TextFormField,
          'Search aliases (comma separated, optional)',
        ),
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
    'food details card standardizes labels, keyboard flow, RTL local name, and expandable description',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: CustomFoodFormPage(repository: _FakeCustomFoods()),
        ),
      );
      await tester.pumpAndSettle();

      // CFD-03: Required legend and consistent labels across all 5 fields.
      expect(find.text('* Required'), findsOneWidget);
      expect(find.text('Food name *'), findsOneWidget);
      expect(find.text('Urdu/local name (optional)'), findsOneWidget);
      expect(find.text('Category *'), findsOneWidget);
      expect(find.text('Description (optional)'), findsOneWidget);
      expect(
        find.text('Search aliases (comma separated, optional)'),
        findsOneWidget,
      );

      // CFD-04: Keyboard actions, capitalization, and example hints.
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

      final aliasesField = find.widgetWithText(
        TextFormField,
        'Search aliases (comma separated, optional)',
      );
      final aliasesTextField = tester.widget<TextField>(
        find.descendant(of: aliasesField, matching: find.byType(TextField)),
      );
      final aliasesEditable = tester.widget<EditableText>(
        find.descendant(
          of: aliasesField,
          matching: find.byType(EditableText),
        ),
      );
      expect(aliasesEditable.textInputAction, TextInputAction.next);
      expect(aliasesTextField.decoration?.hintText, 'e.g. daal, masoor');

      // CFD-05: Local name helper text and dynamic RTL/LTR text direction.
      expect(
        find.text('Supports searching and appears on custom-food cards.'),
        findsOneWidget,
      );
      final localField = find.widgetWithText(
        TextField,
        'Urdu/local name (optional)',
      );
      TextDirection? localDirection() => tester
          .widget<EditableText>(
            find.descendant(
              of: localField,
              matching: find.byType(EditableText),
            ),
          )
          .textDirection;

      expect(localDirection(), TextDirection.ltr);
      await tester.ensureVisible(localField);
      await tester.enterText(localField, 'دال');
      await tester.pump();
      expect(localDirection(), TextDirection.rtl);

      await tester.enterText(localField, 'دال (masoor)');
      await tester.pump();
      expect(localDirection(), TextDirection.rtl);

      await tester.enterText(localField, 'Daal');
      await tester.pump();
      expect(localDirection(), TextDirection.ltr);

      await tester.enterText(localField, 'Daal (دال)');
      await tester.pump();
      expect(localDirection(), TextDirection.ltr);

      // CFD-07: Description expands from 2 to 4 lines and caps at 600 chars.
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
      expect(tester.widget<TextFormField>(descField).controller!.text.length, 600);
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

      // CFD-08: AppBar copy and Food details subtitle.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Create custom food'),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Name, category, and search terms. Your foods remain private to your account.',
        ),
        findsOneWidget,
      );

      // CFD-10: Category helper text and default FoodCategory.ingredients.
      expect(find.text('Organizes and labels this food.'), findsOneWidget);
      final nameFinder = find.widgetWithText(TextFormField, 'Food name *');
      final categoryFinder = find.widgetWithText(
        DropdownButtonFormField<FoodCategory>,
        'Category *',
      );
      final localFinder = find.widgetWithText(
        TextField,
        'Urdu/local name (optional)',
      );
      expect(
        tester
            .widget<DropdownButtonFormField<FoodCategory>>(categoryFinder)
            .initialValue,
        FoodCategory.ingredients,
      );

      // CFD-09: Wide-screen side-by-side identity row, full-width lower fields.
      final wideName = tester.getRect(nameFinder);
      final wideCategory = tester.getRect(categoryFinder);
      final wideLocal = tester.getRect(localFinder);
      expect(wideName.top, closeTo(wideCategory.top, 0.5));
      expect(wideCategory.left - wideName.right, closeTo(AppSpacing.md, 0.5));
      expect(wideName.width, greaterThan(wideCategory.width));
      expect(wideLocal.top, greaterThan(wideName.bottom));
      expect(wideLocal.width, closeTo(wideCategory.right - wideName.left, 0.5));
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
      expect(proteinRect.top - calRect.bottom, greaterThanOrEqualTo(AppSpacing.md));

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
      expect(
        find.text('Saturated fat cannot exceed total fat.'),
        findsNothing,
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
      expect(saved!.nutrition!.carbohydratesG, 15);
      expect(saved!.nutrition!.fatG, 8);
      expect(tester.takeException(), isNull);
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
  servings: [
    FoodServing(id: 'serving-1', label: '1 bowl', weightGrams: 50),
  ],
  isBuiltIn: base.isBuiltIn,
  ownerUserId: base.ownerUserId,
  aliases: base.aliases,
  provenance: base.provenance,
  createdAt: base.createdAt,
  updatedAt: base.updatedAt,
);

Future<void> _enterForm(WidgetTester tester, String label, String value) async {
  final field = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
}

class _FakeCustomFoods implements CustomFoodRepository {
  final created = <FoodItem>[];
  bool throwNextCreate = false;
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
    if (throwNextCreate) {
      throwNextCreate = false;
      throw StateError('custom food write failed');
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
  }) async => failList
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
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) => const BuiltInFoodRepository().browse(
    query: query,
    sourceView: sourceView,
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
    final banana = builtInFoodCatalog.firstWhere(
      (food) => food.id == 'banana',
    );
    final timestamp = DateTime.now().toUtc().toIso8601String();
    return FoodItem.fromJson({
      ...banana.toJson(),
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
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) async {
    final matching = sourceView == FoodSourceView.fruits
        ? <FoodItem>[]
        : foods.where((food) {
            final term = query.trim().toLowerCase();
            return term.isEmpty ||
                food.englishName.toLowerCase().contains(term);
          }).toList();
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
  final BuiltInFoodRepository _builtIn = const BuiltInFoodRepository();
  int browseCalls = 0;

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) {
    browseCalls++;
    return _builtIn.browse(
      query: query,
      sourceView: sourceView,
      offset: offset,
      limit: limit,
    );
  }

  @override
  Future<FoodItem?> getById(String id) => _builtIn.getById(id);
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
    FoodSourceView sourceView = FoodSourceView.allFoods,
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
    FoodSourceView sourceView = FoodSourceView.allFoods,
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
