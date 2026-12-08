import 'food_serving.dart';
import 'food_validation_exception.dart';

/// Nutrient values on a 100 g edible-portion basis unless explicitly scaled.
final class FoodNutrition {
  FoodNutrition({
    this.caloriesKcal,
    this.proteinG,
    this.carbohydratesG,
    this.fatG,
    this.fiberG,
    this.sugarG,
    this.saturatedFatG,
  }) {
    _validate(caloriesKcal, 'calories_kcal');
    _validate(proteinG, 'protein_g');
    _validate(carbohydratesG, 'carbohydrates_g');
    _validate(fatG, 'fat_g');
    _validate(fiberG, 'fiber_g');
    _validate(sugarG, 'sugar_g');
    _validate(saturatedFatG, 'saturated_fat_g');
    if (caloriesKcal == null &&
        proteinG == null &&
        carbohydratesG == null &&
        fatG == null &&
        fiberG == null &&
        sugarG == null &&
        saturatedFatG == null) {
      throw const FoodValidationException('nutrition');
    }
    if (saturatedFatG != null && fatG != null && saturatedFatG! > fatG!) {
      throw const FoodValidationException('saturated_fat_g');
    }
    if (fiberG != null && carbohydratesG != null && fiberG! > carbohydratesG!) {
      throw const FoodValidationException('fiber_g');
    }
  }

  final double? caloriesKcal;
  final double? proteinG;
  final double? carbohydratesG;
  final double? fatG;
  final double? fiberG;
  final double? sugarG;
  final double? saturatedFatG;

  FoodNutrition forServing(FoodServing serving) {
    final factor = serving.weightGrams / 100;
    return FoodNutrition(
      caloriesKcal: _scaled(caloriesKcal, factor),
      proteinG: _scaled(proteinG, factor),
      carbohydratesG: _scaled(carbohydratesG, factor),
      fatG: _scaled(fatG, factor),
      fiberG: _scaled(fiberG, factor),
      sugarG: _scaled(sugarG, factor),
      saturatedFatG: _scaled(saturatedFatG, factor),
    );
  }

  Map<String, Object?> toJson() => {
    'calories_kcal': caloriesKcal,
    'protein_g': proteinG,
    'carbohydrates_g': carbohydratesG,
    'fat_g': fatG,
    'fiber_g': fiberG,
    'sugar_g': sugarG,
    'saturated_fat_g': saturatedFatG,
  };

  factory FoodNutrition.fromJson(Map<String, dynamic> json) => FoodNutrition(
    caloriesKcal: _jsonNumber(json, 'calories_kcal'),
    proteinG: _jsonNumber(json, 'protein_g'),
    carbohydratesG: _jsonNumber(json, 'carbohydrates_g'),
    fatG: _jsonNumber(json, 'fat_g'),
    fiberG: _jsonNumber(json, 'fiber_g'),
    sugarG: _jsonNumber(json, 'sugar_g'),
    saturatedFatG: _jsonNumber(json, 'saturated_fat_g'),
  );

  static double? _scaled(double? value, double factor) =>
      value == null ? null : value * factor;

  static void _validate(double? value, String field) {
    if (value != null && (!value.isFinite || value < 0)) {
      throw FoodValidationException(field);
    }
  }

  static double? _jsonNumber(Map<String, dynamic> json, String field) {
    final value = json[field];
    if (value == null) return null;
    if (value is num) return value.toDouble();
    throw FoodValidationException(field);
  }
}
