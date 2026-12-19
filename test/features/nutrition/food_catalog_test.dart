import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/data/built_in_food_catalog.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_serving.dart';
import 'package:fittrack/features/nutrition/domain/food_source_view.dart';
import 'package:fittrack/features/nutrition/domain/food_validation_exception.dart';

void main() {
  const repository = BuiltInFoodRepository();

  test('nutrients reject negative, infinite and NaN values', () {
    expect(
      () => FoodNutrition(caloriesKcal: -1),
      throwsA(isA<FoodValidationException>()),
    );
    expect(
      () => FoodNutrition(proteinG: double.infinity),
      throwsA(isA<FoodValidationException>()),
    );
    expect(
      () => FoodNutrition(fatG: double.nan),
      throwsA(isA<FoodValidationException>()),
    );
    expect(
      () => FoodServing(id: 'one', label: 'one', weightGrams: 0),
      throwsA(isA<FoodValidationException>()),
    );
  });

  test('food item serializes and validates stable built-in identity', () {
    final original = builtInFoodCatalog.first;
    final decoded = FoodItem.fromJson(original.toJson());
    expect(decoded.id, original.id);
    expect(decoded.nutrition?.caloriesKcal, original.nutrition?.caloriesKcal);
    final databaseSeed = FoodItem.fromJson({
      ...original.toJson(),
      'created_at': '2026-12-09T00:00:00.000Z',
      'updated_at': '2026-12-09T00:00:00.000Z',
    });
    expect(databaseSeed.createdAt, isNotNull);
    expect(
      () => FoodItem.fromJson({...original.toJson(), 'id': 'not a slug'}),
      throwsA(isA<FoodValidationException>()),
    );
  });

  test('portion nutrients scale from canonical 100 gram values', () {
    final food = builtInFoodCatalog.firstWhere((item) => item.id == 'banana');
    final portion = food.nutrition!.forServing(
      FoodServing(id: 'portion', label: '150 g', weightGrams: 150),
    );
    expect(portion.caloriesKcal, closeTo(133.5, 0.001));
    expect(portion.proteinG, closeTo(1.65, 0.001));
  });

  test(
    'bundled catalog contains exactly the fruit entries and works offline',
    () async {
      expect(builtInFoodCatalog.map((food) => food.id).toSet(), {
        'banana',
        'apple',
        'mango',
      });
      expect(builtInFoodCatalog, hasLength(3));
      expect(
        builtInFoodCatalog.map((food) => food.id).toSet().length,
        builtInFoodCatalog.length,
      );
      expect(builtInFoodCatalog.every((food) => food.isBuiltIn), isTrue);
      expect(
        builtInFoodCatalog.every(
          (food) => food.category == FoodCategory.fruits,
        ),
        isTrue,
      );
      expect(await repository.getById('banana'), isNotNull);
      expect(await repository.getById('tomato-raw'), isNull);
      expect(await repository.getById('roti-chapati'), isNull);
      expect(await repository.getById('unknown'), isNull);
    },
  );

  test(
    'fruit values, servings, aliases, and provenance remain stable',
    () async {
      final banana = builtInFoodCatalog.firstWhere(
        (food) => food.id == 'banana',
      );
      expect(banana.englishName, 'Banana');
      expect(banana.aliases, ['kela']);
      expect(banana.nutrition!.toJson(), {
        'calories_kcal': 89,
        'protein_g': 1.1,
        'carbohydrates_g': 22.8,
        'fat_g': 0.3,
        'fiber_g': 2.6,
        'sugar_g': 12.2,
        'saturated_fat_g': null,
      });
      expect(banana.servings.single.weightGrams, 118);
      expect(banana.provenance.quality, FoodDataQuality.reference);
      expect(banana.provenance.sourceReference, contains('fao.org'));
      expect((await repository.browse(query: '  KELA ')).foods, [banana]);
      final apple = builtInFoodCatalog.firstWhere((food) => food.id == 'apple');
      expect(apple.englishName, 'Apple');
      expect(apple.localName, 'سیب');
      expect((await repository.browse(query: 'سیب')).foods, [apple]);
    },
  );

  test('fruit source, search, and pagination remain deterministic', () async {
    final first = await repository.browse(
      sourceView: FoodSourceView.fruits,
      limit: 1,
    );
    final next = await repository.browse(
      sourceView: FoodSourceView.fruits,
      offset: 1,
      limit: 1,
    );
    expect(first.foods, hasLength(1));
    expect(first.hasMore, isTrue);
    expect(
      first.foods
          .map((f) => f.id)
          .toSet()
          .intersection(next.foods.map((f) => f.id).toSet()),
      isEmpty,
    );
    final lastPage = await repository.browse(
      sourceView: FoodSourceView.fruits,
      offset: 2,
      limit: 1,
    );
    expect(lastPage.hasMore, isFalse);
    final filtered = await repository.browse(
      query: 'mango',
      sourceView: FoodSourceView.fruits,
    );
    expect(filtered.foods.map((food) => food.id), ['mango']);
    expect((await repository.browse(query: 'no-such-food')).foods, isEmpty);
    expect(() => repository.browse(offset: -1), throwsArgumentError);
  });

  test('custom source view does not return bundled fruit', () async {
    final page = await repository.browse(
      sourceView: FoodSourceView.customFoods,
    );
    expect(page.foods, isEmpty);
    expect(page.totalCount, 0);
  });
}
