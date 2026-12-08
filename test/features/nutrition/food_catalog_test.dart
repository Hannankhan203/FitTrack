import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/data/pakistani_food_catalog.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_serving.dart';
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
    final original = pakistaniFoodCatalog.first;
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
    final food = pakistaniFoodCatalog.firstWhere(
      (item) => item.id == 'roti-chapati',
    );
    final portion = food.nutrition!.forServing(
      FoodServing(id: 'portion', label: '150 g', weightGrams: 150),
    );
    expect(portion.caloriesKcal, closeTo(423, 0.001));
    expect(portion.proteinG, closeTo(14.55, 0.001));
  });

  test(
    'bundled catalog is substantial, stable, and usable without network',
    () async {
      expect(pakistaniFoodCatalog.length, greaterThanOrEqualTo(40));
      expect(
        pakistaniFoodCatalog.map((food) => food.id).toSet().length,
        pakistaniFoodCatalog.length,
      );
      expect(await repository.getById('chicken-biryani'), isNotNull);
      expect(await repository.getById('unknown'), isNull);
    },
  );

  test(
    'search matches local names and aliases after trimming/case folding',
    () async {
      final chapati = await repository.browse(query: '  CHAPPATI ');
      expect(chapati.foods.map((food) => food.id), contains('roti-chapati'));
      final local = await repository.browse(query: 'چاول');
      expect(local.foods.map((food) => food.id), contains('rice-boiled'));
    },
  );

  test(
    'category and query filters combine; pagination is deterministic',
    () async {
      final first = await repository.browse(
        category: FoodCategory.meat,
        limit: 2,
      );
      final next = await repository.browse(
        category: FoodCategory.meat,
        offset: 2,
        limit: 2,
      );
      expect(first.foods, hasLength(2));
      expect(first.hasMore, isTrue);
      expect(
        first.foods
            .map((f) => f.id)
            .toSet()
            .intersection(next.foods.map((f) => f.id).toSet()),
        isEmpty,
      );
      final lastPage = await repository.browse(
        category: FoodCategory.breads,
        offset: 2,
        limit: 2,
      );
      expect(lastPage.hasMore, isFalse);
      final filtered = await repository.browse(
        query: 'karahi',
        category: FoodCategory.chicken,
      );
      expect(filtered.foods.map((food) => food.id), ['chicken-karahi']);
      expect((await repository.browse(query: 'no-such-food')).foods, isEmpty);
      expect(() => repository.browse(offset: -1), throwsArgumentError);
    },
  );
}
