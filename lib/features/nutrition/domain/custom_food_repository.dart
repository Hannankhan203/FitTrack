import 'food_category.dart';
import 'food_item.dart';
import 'food_nutrition.dart';
import 'food_serving.dart';
import 'food_validation_exception.dart';

final class CustomFoodDraft {
  CustomFoodDraft({
    required this.name,
    required this.category,
    required this.caloriesKcal,
    required this.proteinG,
    required this.carbohydratesG,
    required this.fatG,
    this.localName,
    this.description = '',
    this.fiberG,
    this.sugarG,
    this.saturatedFatG,
    List<String> aliases = const [],
    List<FoodServing> servings = const [],
  }) : aliases = List.unmodifiable(aliases),
       servings = List.unmodifiable(servings) {
    if (name.trim().isEmpty || name.trim().length > 120) {
      throw const FoodValidationException('english_name');
    }
    if (localName != null && localName!.trim().length > 120) {
      throw const FoodValidationException('local_name');
    }
    if (description.trim().length > 600) {
      throw const FoodValidationException('description');
    }
    _nutrition = FoodNutrition(
      caloriesKcal: caloriesKcal,
      proteinG: proteinG,
      carbohydratesG: carbohydratesG,
      fatG: fatG,
      fiberG: fiberG,
      sugarG: sugarG,
      saturatedFatG: saturatedFatG,
    );
    if (_nutrition.caloriesKcal == null ||
        _nutrition.proteinG == null ||
        _nutrition.carbohydratesG == null ||
        _nutrition.fatG == null) {
      throw const FoodValidationException('required_nutrients');
    }
    if (this.aliases.length > 20 ||
        this.aliases.any(
          (value) => value.trim().isEmpty || value.length > 80,
        ) ||
        this.aliases
                .map((value) => value.trim().toLowerCase())
                .toSet()
                .length !=
            this.aliases.length) {
      throw const FoodValidationException('aliases');
    }
    if (this.servings.map((item) => item.id).toSet().length !=
        this.servings.length) {
      throw const FoodValidationException('servings');
    }
  }

  final String name;
  final String? localName;
  final FoodCategory category;
  final String description;
  final double? caloriesKcal;
  final double? proteinG;
  final double? carbohydratesG;
  final double? fatG;
  final double? fiberG;
  final double? sugarG;
  final double? saturatedFatG;
  final List<String> aliases;
  final List<FoodServing> servings;
  late final FoodNutrition _nutrition;
  FoodNutrition get nutrition => _nutrition;
}

abstract interface class CustomFoodRepository {
  String? get authenticatedUserId;
  bool canManage(FoodItem food);
  Future<CustomFoodResult<List<FoodItem>>> searchCustom({
    String query = '',
    FoodCategory? category,
  });
  Future<CustomFoodResult<FoodItem?>> getCustomById(String id);
  Future<CustomFoodResult<FoodItem>> createCustom(CustomFoodDraft draft);
  Future<CustomFoodResult<FoodItem>> updateCustom(
    FoodItem food,
    CustomFoodDraft draft, {
    DateTime? expectedUpdatedAt,
  });
  Future<CustomFoodResult<void>> deleteCustom(
    String id, {
    DateTime? expectedUpdatedAt,
  });
}

sealed class CustomFoodResult<T> {
  const CustomFoodResult();
}

final class CustomFoodSuccess<T> extends CustomFoodResult<T> {
  const CustomFoodSuccess(this.value);
  final T value;
}

final class CustomFoodFailure<T> extends CustomFoodResult<T> {
  const CustomFoodFailure(this.kind);
  final CustomFoodFailureKind kind;
}

enum CustomFoodFailureKind {
  unauthenticated,
  permissionDenied,
  ownershipMismatch,
  invalidData,
  notFound,
  conflict,
  unavailable,
  unexpected,
}
