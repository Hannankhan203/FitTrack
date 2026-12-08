import '../domain/custom_food_repository.dart';
import '../domain/food_category.dart';
import '../domain/food_item.dart';
import '../domain/food_page.dart';
import '../domain/food_repository.dart';

/// Combines the immutable offline catalog with the authenticated user's rows.
class CombinedFoodRepository implements FoodRepository, CustomFoodRepository {
  const CombinedFoodRepository({required this._builtIn, required this._custom});
  final FoodRepository _builtIn;
  final CustomFoodRepository _custom;

  @override
  String? get authenticatedUserId => _custom.authenticatedUserId;
  @override
  bool canManage(FoodItem food) => _custom.canManage(food);

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodCategory? category,
    int offset = 0,
    int limit = 30,
  }) async {
    if (offset < 0 || limit < 1 || limit > 100) {
      throw ArgumentError('Invalid food page bounds.');
    }
    final builtIn = await _builtIn.browse(
      query: query,
      category: category,
      limit: 100,
    );
    final customResult = await _custom.searchCustom(
      query: query,
      category: category,
    );
    final customFoods = switch (customResult) {
      CustomFoodSuccess<List<FoodItem>>(:final value) => value,
      CustomFoodFailure<List<FoodItem>>() => <FoodItem>[],
    };
    final unique =
        <String, FoodItem>{
          for (final item in builtIn.foods) item.id: item,
          for (final item in customFoods) item.id: item,
        }.values.toList()..sort((a, b) {
          final n = a.englishName.toLowerCase().compareTo(
            b.englishName.toLowerCase(),
          );
          return n == 0 ? a.id.compareTo(b.id) : n;
        });
    final page = offset >= unique.length
        ? <FoodItem>[]
        : unique.skip(offset).take(limit).toList();
    return FoodPage(
      foods: page,
      totalCount: unique.length,
      offset: offset,
      customUnavailable:
          customResult is CustomFoodFailure<List<FoodItem>> &&
          customResult.kind != CustomFoodFailureKind.unauthenticated,
    );
  }

  @override
  Future<FoodItem?> getById(String id) async {
    final builtIn = await _builtIn.getById(id);
    if (builtIn != null) return builtIn;
    final result = await _custom.getCustomById(id);
    return switch (result) {
      CustomFoodSuccess<FoodItem?>(:final value) => value,
      CustomFoodFailure<FoodItem?>() => null,
    };
  }

  @override
  Future<CustomFoodResult<List<FoodItem>>> searchCustom({
    String query = '',
    FoodCategory? category,
  }) => _custom.searchCustom(query: query, category: category);
  @override
  Future<CustomFoodResult<FoodItem?>> getCustomById(String id) =>
      _custom.getCustomById(id);
  @override
  Future<CustomFoodResult<FoodItem>> createCustom(CustomFoodDraft draft) =>
      _custom.createCustom(draft);
  @override
  Future<CustomFoodResult<FoodItem>> updateCustom(
    FoodItem food,
    CustomFoodDraft draft, {
    DateTime? expectedUpdatedAt,
  }) => _custom.updateCustom(food, draft, expectedUpdatedAt: expectedUpdatedAt);
  @override
  Future<CustomFoodResult<void>> deleteCustom(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => _custom.deleteCustom(id, expectedUpdatedAt: expectedUpdatedAt);
}
