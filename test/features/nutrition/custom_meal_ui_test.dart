import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/data/pakistani_food_catalog.dart';
import 'package:fittrack/features/nutrition/domain/custom_food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/presentation/custom_food_form_page.dart';
import 'package:fittrack/features/nutrition/presentation/daily_meals_page.dart';
import 'package:fittrack/features/nutrition/presentation/meal_entry_form_page.dart';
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

  testWidgets('meal form previews scaled values and saves selected meal type', (
    tester,
  ) async {
    final repository = _FakeMeals();
    final food = pakistaniFoodCatalog.firstWhere((f) => f.id == 'roti-chapati');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: MealEntryFormPage(
          date: DateTime.now(),
          repository: const BuiltInFoodRepository(),
          mealRepository: repository,
          initialFood: food,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Consumed quantity (g)'),
      '50',
    );
    await tester.pump();
    expect(find.textContaining('141.0 kcal'), findsOneWidget);
    await tester.tap(find.text('Save meal'));
    await tester.pumpAndSettle();
    expect(repository.entries.single.quantityGrams, 50);
    expect(repository.entries.single.mealType, MealType.breakfast);
  });

  testWidgets('food with missing core values cannot be logged', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MealEntryFormPage(
          date: DateTime.now(),
          repository: const BuiltInFoodRepository(),
          mealRepository: _FakeMeals(),
          initialFood: pakistaniFoodCatalog.firstWhere(
            (f) => f.id == 'chicken-tikka',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save meal'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('does not have all required nutrition'),
      findsOneWidget,
    );
  });

  testWidgets(
    'daily meals groups entries and shows explicit empty sections in a narrow layout',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _FakeMeals()..entries.add(_entry(MealType.lunch));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: DailyMealsPage(
            repository: repository,
            foodRepository: const BuiltInFoodRepository(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Breakfast'), findsOneWidget);
      expect(find.text('Lunch'), findsOneWidget);
      expect(find.text('Dinner'), findsOneWidget);
      expect(find.text('Snacks'), findsOneWidget);
      expect(find.text('No foods logged for this meal.'), findsNWidgets(3));
      expect(find.text('Roti / Chapati'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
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
    FoodCategory? category,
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
  @override
  String? get currentUserId => '123e4567-e89b-42d3-a456-426614174000';
  @override
  Future<MealRepositoryResult<MealEntry>> add(MealEntryDraft d) async {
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
  }) async => MealRepositorySuccess(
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
  }) async => MealRepositoryFailure(MealRepositoryFailureKind.unavailable);
  @override
  Future<MealRepositoryResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async => const MealRepositorySuccess(null);
}

MealEntry _entry(MealType type) {
  final now = DateTime.now().toUtc();
  return MealEntry(
    id: '123e4567-e89b-42d3-a456-426614174099',
    ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
    foodId: 'roti-chapati',
    foodName: 'Roti / Chapati',
    mealType: type,
    calendarDate: DateTime.now(),
    quantityGrams: 100,
    nutrition: FoodNutrition(
      caloriesKcal: 282,
      proteinG: 9.7,
      carbohydratesG: 54.7,
      fatG: 2,
    ),
    createdAt: now,
    updatedAt: now,
  );
}
