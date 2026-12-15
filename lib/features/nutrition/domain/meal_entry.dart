import '../../steps/domain/daily_steps_values.dart';
import 'food_item.dart';
import 'food_nutrition.dart';
import 'food_serving.dart';
import 'food_validation_exception.dart';

enum MealType {
  breakfast('breakfast', 'Breakfast'),
  lunch('lunch', 'Lunch'),
  dinner('dinner', 'Dinner'),
  snacks('snacks', 'Snacks');

  const MealType(this.id, this.label);
  final String id;
  final String label;

  static MealType fromId(String id) => MealType.values.firstWhere(
    (meal) => meal.id == id,
    orElse: () => throw const FoodValidationException('meal_type'),
  );
}

/// User-selected meal input. Its nutrient snapshot is calculated once here.
final class MealEntryDraft {
  MealEntryDraft({
    required FoodItem food,
    required this.mealType,
    required DateTime calendarDate,
    required this.quantityGrams,
  }) : foodId = food.id,
       foodName = food.englishName,
       calendarDate = _validateDate(calendarDate),
       nutrition = _snapshot(food, quantityGrams) {
    if (!quantityGrams.isFinite ||
        quantityGrams <= 0 ||
        quantityGrams > 20000) {
      throw const FoodValidationException('quantity_grams');
    }
    _validateFoodId(foodId);
  }

  factory MealEntryDraft.fromExistingSnapshot({
    required MealEntry existing,
    required MealType mealType,
    required DateTime calendarDate,
    required double quantityGrams,
  }) {
    if (!quantityGrams.isFinite ||
        quantityGrams <= 0 ||
        quantityGrams > 20000) {
      throw const FoodValidationException('quantity_grams');
    }
    final factor = quantityGrams / existing.quantityGrams;
    final source = existing.nutrition;
    double? scale(double? value) => value == null ? null : value * factor;
    final scaled = FoodNutrition(
      caloriesKcal: scale(source.caloriesKcal),
      proteinG: scale(source.proteinG),
      carbohydratesG: scale(source.carbohydratesG),
      fatG: scale(source.fatG),
      fiberG: scale(source.fiberG),
      sugarG: scale(source.sugarG),
      saturatedFatG: scale(source.saturatedFatG),
    );
    return MealEntryDraft._(
      foodId: existing.foodId,
      foodName: existing.foodName,
      mealType: mealType,
      calendarDate: _validateDate(calendarDate),
      quantityGrams: quantityGrams,
      nutrition: scaled,
    );
  }

  MealEntryDraft._({
    required this.foodId,
    required this.foodName,
    required this.mealType,
    required this.calendarDate,
    required this.quantityGrams,
    required this.nutrition,
  }) {
    _validateFoodId(foodId);
    if (foodName.trim().isEmpty || foodName.length > 120) {
      throw const FoodValidationException('food_name_snapshot');
    }
  }

  final String foodId;
  final String foodName;
  final MealType mealType;
  final DateTime calendarDate;
  final double quantityGrams;
  final FoodNutrition nutrition;

  static FoodNutrition _snapshot(FoodItem food, double weight) {
    final source = food.nutrition;
    if (source == null ||
        source.caloriesKcal == null ||
        source.proteinG == null ||
        source.carbohydratesG == null ||
        source.fatG == null) {
      throw const FoodValidationException('core_nutrients_unavailable');
    }
    return source.forServing(
      FoodServing(id: 'meal-snapshot', label: 'Consumed', weightGrams: weight),
    );
  }
}

final class MealEntry {
  MealEntry({
    required this.id,
    required this.ownerUserId,
    required this.foodId,
    required this.foodName,
    required this.mealType,
    required DateTime calendarDate,
    required this.quantityGrams,
    required this.nutrition,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : calendarDate = stepsCalendarDate(calendarDate),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    _validateUuid(id, 'id');
    _validateUuid(ownerUserId, 'owner_user_id');
    _validateFoodId(foodId);
    if (foodName.trim().isEmpty || foodName.length > 120) {
      throw const FoodValidationException('food_name_snapshot');
    }
    if (!quantityGrams.isFinite ||
        quantityGrams <= 0 ||
        quantityGrams > 20000) {
      throw const FoodValidationException('quantity_grams');
    }
    _validateMealNutrition(nutrition);
    if (this.calendarDate.isAfter(_today())) {
      throw const FoodValidationException('calendar_date');
    }
    if (this.updatedAt.isBefore(this.createdAt)) {
      throw const FoodValidationException('timestamps');
    }
  }

  final String id;
  final String ownerUserId;
  final String foodId;
  final String foodName;
  final MealType mealType;
  final DateTime calendarDate;
  final double quantityGrams;

  /// Nutrients for the consumed quantity, not per 100 g.
  final FoodNutrition nutrition;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toDatabaseJson() => {
    'id': id,
    'owner_user_id': ownerUserId,
    'food_id': foodId,
    'food_name_snapshot': foodName,
    'meal_type': mealType.id,
    'calendar_date': formatStepsDate(calendarDate),
    'quantity_grams': quantityGrams,
    'calories_kcal': nutrition.caloriesKcal,
    'protein_g': nutrition.proteinG,
    'carbohydrates_g': nutrition.carbohydratesG,
    'fat_g': nutrition.fatG,
    'fiber_g': nutrition.fiberG,
    'sugar_g': nutrition.sugarG,
    'saturated_fat_g': nutrition.saturatedFatG,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory MealEntry.fromJson(Map<String, dynamic> json) => MealEntry(
    id: _requiredString(json, 'id'),
    ownerUserId: _requiredString(json, 'owner_user_id'),
    foodId: _requiredString(json, 'food_id'),
    foodName: _requiredString(json, 'food_name_snapshot'),
    mealType: MealType.fromId(_requiredString(json, 'meal_type')),
    calendarDate: parseStepsDate(json['calendar_date']),
    quantityGrams: _number(json, 'quantity_grams'),
    nutrition: FoodNutrition(
      caloriesKcal: _number(json, 'calories_kcal'),
      proteinG: _number(json, 'protein_g'),
      carbohydratesG: _number(json, 'carbohydrates_g'),
      fatG: _number(json, 'fat_g'),
      fiberG: _optionalNumber(json, 'fiber_g'),
      sugarG: _optionalNumber(json, 'sugar_g'),
      saturatedFatG: _optionalNumber(json, 'saturated_fat_g'),
    ),
    createdAt: _timestamp(json, 'created_at'),
    updatedAt: _timestamp(json, 'updated_at'),
  );
}

DateTime _validateDate(DateTime value) {
  final date = stepsCalendarDate(value);
  if (date.isAfter(_today())) {
    throw const FoodValidationException('calendar_date');
  }
  return date;
}

DateTime _today() {
  final now = DateTime.now();
  return stepsCalendarDate(now);
}

void _validateMealNutrition(FoodNutrition nutrition) {
  if (nutrition.caloriesKcal == null ||
      nutrition.proteinG == null ||
      nutrition.carbohydratesG == null ||
      nutrition.fatG == null) {
    throw const FoodValidationException('nutrition_snapshot');
  }
}

void _validateFoodId(String value) {
  if (!RegExp(
    r'^(?:[a-z0-9]+(?:-[a-z0-9]+)*|[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12})$',
  ).hasMatch(value)) {
    throw const FoodValidationException('food_id');
  }
}

void _validateUuid(String value, String field) {
  if (!RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(value)) {
    throw FoodValidationException(field);
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FoodValidationException(key);
  }
  return value;
}

double _number(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! num) throw FoodValidationException(key);
  return value.toDouble();
}

double? _optionalNumber(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! num) throw FoodValidationException(key);
  return value.toDouble();
}

DateTime _timestamp(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) throw FoodValidationException(key);
  try {
    return DateTime.parse(value).toUtc();
  } on FormatException {
    throw FoodValidationException(key);
  }
}
