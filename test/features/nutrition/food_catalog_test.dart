import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_serving.dart';
import 'package:fittrack/features/nutrition/domain/food_validation_exception.dart';

const _ownerId = '123e4567-e89b-42d3-a456-426614174000';
const _foodId = '123e4567-e89b-42d3-a456-426614174010';

FoodItem _customFoodFixture({
  String id = _foodId,
  String? ownerUserId = _ownerId,
  bool isBuiltIn = false,
  DateTime? createdAt,
  DateTime? updatedAt,
  FoodDataQuality quality = FoodDataQuality.userProvided,
  FoodNutrition? nutrition,
}) {
  final timestamp = DateTime.utc(2026, 12, 9);
  return FoodItem(
    id: id,
    englishName: 'Sample Custom Food',
    localName: 'نمونہ خوراک',
    category: FoodCategory.fruits,
    description: 'Synthetic custom food fixture for domain validation tests.',
    nutrition:
        nutrition ??
        (quality == FoodDataQuality.unavailable
            ? null
            : FoodNutrition(
                caloriesKcal: 89,
                proteinG: 1.1,
                carbohydratesG: 22.8,
                fatG: 0.3,
                fiberG: 2.6,
                sugarG: 12.2,
              )),
    servings: [
      FoodServing(id: 'serving', label: '1 serving', weightGrams: 118),
    ],
    isBuiltIn: isBuiltIn,
    ownerUserId: ownerUserId,
    aliases: const ['sample'],
    provenance: FoodProvenance(
      sourceName: 'User entry',
      sourceReference: 'custom-food:$id',
      quality: quality,
      notes: 'Synthetic test fixture.',
    ),
    createdAt: isBuiltIn ? createdAt : (createdAt ?? timestamp),
    updatedAt: isBuiltIn ? updatedAt : (updatedAt ?? timestamp),
  );
}

void main() {
  test('nutrients reject negative, infinite, NaN, and inconsistent values', () {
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
    expect(() => FoodNutrition(), throwsA(isA<FoodValidationException>()));
    expect(
      () => FoodNutrition(carbohydratesG: 5, fiberG: 6),
      throwsA(isA<FoodValidationException>()),
    );
    expect(
      () => FoodNutrition(fatG: 2, saturatedFatG: 3),
      throwsA(isA<FoodValidationException>()),
    );
  });

  test('servings reject invalid identifiers, labels, and gram weights', () {
    expect(
      () => FoodServing(id: 'one', label: 'one', weightGrams: 0),
      throwsA(isA<FoodValidationException>()),
    );
    expect(
      () => FoodServing(id: 'one', label: 'one', weightGrams: -5),
      throwsA(isA<FoodValidationException>()),
    );
    expect(
      () => FoodServing(id: 'one', label: 'one', weightGrams: 20001),
      throwsA(isA<FoodValidationException>()),
    );
    expect(
      () => FoodServing(id: 'Invalid ID', label: 'one', weightGrams: 100),
      throwsA(isA<FoodValidationException>()),
    );
    expect(
      () => FoodServing(id: 'one', label: '   ', weightGrams: 100),
      throwsA(isA<FoodValidationException>()),
    );
  });

  test(
    'custom food item serializes and validates UUID identity, owner, and timestamps',
    () {
      final original = _customFoodFixture();
      final decoded = FoodItem.fromJson(original.toJson());
      expect(decoded.id, original.id);
      expect(decoded.isBuiltIn, isFalse);
      expect(decoded.ownerUserId, _ownerId);
      expect(decoded.localName, 'نمونہ خوراک');
      expect(decoded.aliases, ['sample']);
      expect(decoded.nutrition?.caloriesKcal, original.nutrition?.caloriesKcal);
      expect(decoded.provenance.quality, FoodDataQuality.userProvided);
      expect(decoded.createdAt, original.createdAt);
      expect(decoded.updatedAt, original.updatedAt);

      expect(
        () => FoodItem.fromJson({...original.toJson(), 'id': 'not-a-uuid'}),
        throwsA(isA<FoodValidationException>()),
      );
      expect(
        () => FoodItem.fromJson({...original.toJson(), 'owner_user_id': null}),
        throwsA(isA<FoodValidationException>()),
      );
      expect(
        () => FoodItem.fromJson({...original.toJson(), 'created_at': null}),
        throwsA(isA<FoodValidationException>()),
      );
      expect(
        () => FoodItem.fromJson({
          ...original.toJson(),
          'nutrition_per_100g': null,
        }),
        throwsA(isA<FoodValidationException>()),
      );
      expect(
        () => FoodItem.fromJson({
          ...original.toJson(),
          'provenance': {
            ...original.provenance.toJson(),
            'quality': FoodDataQuality.unavailable.name,
          },
        }),
        throwsA(isA<FoodValidationException>()),
      );
    },
  );

  test(
    'food item retains slug ID validation for legacy built-in JSON compatibility',
    () {
      final legacyJson = {
        ..._customFoodFixture().toJson(),
        'id': 'legacy-sample',
        'is_built_in': true,
        'owner_user_id': null,
        'created_at': '2026-12-09T00:00:00.000Z',
        'updated_at': '2026-12-09T00:00:00.000Z',
      };
      final decoded = FoodItem.fromJson(legacyJson);
      expect(decoded.id, 'legacy-sample');
      expect(decoded.isBuiltIn, isTrue);
      expect(decoded.ownerUserId, isNull);
      expect(decoded.createdAt, isNotNull);

      expect(
        () => FoodItem.fromJson({...legacyJson, 'id': 'not a slug'}),
        throwsA(isA<FoodValidationException>()),
      );
    },
  );

  test('portion nutrients scale from canonical 100 gram values', () {
    final food = _customFoodFixture();
    final portion = food.nutrition!.forServing(
      FoodServing(id: 'portion', label: '150 g', weightGrams: 150),
    );
    expect(portion.caloriesKcal, closeTo(133.5, 0.001));
    expect(portion.proteinG, closeTo(1.65, 0.001));
    expect(portion.saturatedFatG, isNull);
  });

  test('food categories retain stable identifiers and labels', () {
    const expectedIds = [
      'breads',
      'rice',
      'lentils',
      'chicken',
      'meat',
      'seafood',
      'eggs',
      'vegetables',
      'legumes',
      'fruits',
      'dairy',
      'snacks',
      'breakfast',
      'ingredients',
    ];
    expect(FoodCategory.values.map((c) => c.id).toList(), expectedIds);
    for (final category in FoodCategory.values) {
      expect(FoodCategory.fromId(category.id), category);
      expect(category.label.trim(), isNotEmpty);
    }
    expect(FoodCategory.fromId('fruits'), FoodCategory.fruits);
    expect(FoodCategory.fruits.label, 'Fruits');
    expect(FoodCategory.fromId('lentils'), FoodCategory.lentils);
    expect(FoodCategory.lentils.label, 'Daal & lentils');
    expect(FoodCategory.fromId('legumes'), FoodCategory.legumes);
    expect(
      () => FoodCategory.fromId('non-existent'),
      throwsA(isA<FoodValidationException>()),
    );
  });
}
