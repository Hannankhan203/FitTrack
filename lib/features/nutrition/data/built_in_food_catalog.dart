import '../domain/food_category.dart';
import '../domain/food_item.dart';
import '../domain/food_nutrition.dart';
import '../domain/food_page.dart';
import '../domain/food_provenance.dart';
import '../domain/food_repository.dart';
import '../domain/food_serving.dart';
import '../domain/food_source_view.dart';

const _referenceTable =
    'Food Composition Table for Pakistan (FAO/INFOODS, 1985; reprint 1990)';
const _referenceUrl =
    'https://www.fao.org/fileadmin/templates/food_composition/documents/regional/Book_Food_Composition_Table_for_Pakistan_.pdf';

FoodItem _fruit({
  required String id,
  required String name,
  required String local,
  required List<String> aliases,
  required double kcal,
  required double protein,
  required double carbs,
  required double fat,
  required double fiber,
  required double sugar,
  required double serving,
}) => FoodItem(
  id: id,
  englishName: name,
  localName: local,
  category: FoodCategory.fruits,
  description: 'Nutrition values are reported per 100 g edible portion.',
  nutrition: FoodNutrition(
    caloriesKcal: kcal,
    proteinG: protein,
    carbohydratesG: carbs,
    fatG: fat,
    fiberG: fiber,
    sugarG: sugar,
  ),
  servings: [
    FoodServing(
      id: 'serving',
      label: '1 serving (${serving.toStringAsFixed(0)} g)',
      weightGrams: serving,
    ),
  ],
  isBuiltIn: true,
  aliases: aliases,
  provenance: FoodProvenance(
    sourceName: _referenceTable,
    sourceReference: _referenceUrl,
    quality: FoodDataQuality.reference,
    notes: 'Values are reported per 100 g edible portion. Prepared dishes vary by recipe and cooking method; values are reference data, not a guarantee for every serving.',
  ),
);

/// Built-in offline food catalog. Historical meal entries retain their own
/// food-name and nutrient snapshots independently of this current catalog.
final List<FoodItem> builtInFoodCatalog = List.unmodifiable([
  _fruit(
    id: 'banana',
    name: 'Banana',
    local: 'کیلا',
    aliases: ['kela'],
    kcal: 89,
    protein: 1.1,
    carbs: 22.8,
    fat: 0.3,
    fiber: 2.6,
    sugar: 12.2,
    serving: 118,
  ),
  _fruit(
    id: 'apple',
    name: 'Apple',
    local: 'سیب',
    aliases: ['seb'],
    kcal: 52,
    protein: 0.3,
    carbs: 13.8,
    fat: 0.2,
    fiber: 2.4,
    sugar: 10.4,
    serving: 182,
  ),
  _fruit(
    id: 'mango',
    name: 'Mango',
    local: 'آم',
    aliases: ['aam'],
    kcal: 60,
    protein: 0.8,
    carbs: 15,
    fat: 0.4,
    fiber: 1.6,
    sugar: 13.7,
    serving: 165,
  ),
]);

final class BuiltInFoodRepository implements FoodRepository {
  const BuiltInFoodRepository();

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) async {
    if (offset < 0 || limit < 1 || limit > 100) {
      throw ArgumentError('Invalid food page bounds.');
    }
    if (sourceView == FoodSourceView.customFoods) {
      return FoodPage(foods: const [], totalCount: 0, offset: offset);
    }
    final term = query.trim().toLowerCase();
    final matches = builtInFoodCatalog.where((food) {
      final textMatches =
          term.isEmpty ||
          [
            food.englishName,
            food.localName ?? '',
            ...food.aliases,
          ].any((value) => value.toLowerCase().contains(term));
      return textMatches;
    }).toList()..sort(compareFoodItems);
    final page = offset >= matches.length
        ? <FoodItem>[]
        : matches.skip(offset).take(limit).toList();
    return FoodPage(foods: page, totalCount: matches.length, offset: offset);
  }

  @override
  Future<FoodItem?> getById(String id) async {
    for (final food in builtInFoodCatalog) {
      if (food.id == id) return food;
    }
    return null;
  }
}
