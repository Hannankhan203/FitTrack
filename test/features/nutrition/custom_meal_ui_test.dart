import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/data/pakistani_food_catalog.dart';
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
import 'package:fittrack/features/nutrition/presentation/meal_entry_form_page.dart';
import 'package:fittrack/features/nutrition/presentation/food_detail_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/core/theme/app_theme.dart';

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
    expect(find.text('Category'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('meal form previews scaled values and saves selected meal type', (
    tester,
  ) async {
    final repository = _FakeMeals();
    final food = pakistaniFoodCatalog.firstWhere((f) => f.id == 'banana');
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
          initialFood: pakistaniFoodCatalog.firstWhere((f) => f.id == 'banana'),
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
}

Future<void> _enterForm(WidgetTester tester, String label, String value) async {
  final field = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
}

class _FakeCustomFoods implements CustomFoodRepository {
  final created = <FoodItem>[];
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
  }) async => CustomFoodFailure(CustomFoodFailureKind.unavailable);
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
  bool failList = false;
  @override
  String? get currentUserId => '123e4567-e89b-42d3-a456-426614174000';
  @override
  Future<MealRepositoryResult<MealEntry>> add(MealEntryDraft d) async {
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
    final banana = pakistaniFoodCatalog.firstWhere(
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
