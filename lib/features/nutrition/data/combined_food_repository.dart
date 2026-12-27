import '../domain/custom_food_repository.dart';
import '../domain/food_item.dart';
import '../domain/food_page.dart';
import '../domain/food_repository.dart';
import '../domain/food_source_view.dart';

/// Combines the immutable offline catalog with the authenticated user's rows.
class CombinedFoodRepository implements FoodRepository, CustomFoodRepository {
  const CombinedFoodRepository({required this._builtIn, required this._custom});
  final FoodRepository _builtIn;
  final CustomFoodRepository _custom;

  @override
  String? get authenticatedUserId => _custom.authenticatedUserId;
  @override
  bool canManage(FoodItem food) => _custom.canManage(food);

  static const int _builtInPageSize = 100;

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
    final builtInItems = sourceView == FoodSourceView.customFoods
        ? const <FoodItem>[]
        : await _loadAllBuiltIn(query: query, sourceView: sourceView);
    final customResult = sourceView == FoodSourceView.fruits
        ? null
        : await _custom.searchCustom(query: query);
    final customFoods = switch (customResult) {
      CustomFoodSuccess<List<FoodItem>>(:final value) => value,
      _ => <FoodItem>[],
    };
    final unique = <String, FoodItem>{
      for (final item in builtInItems) item.id: item,
      for (final item in customFoods) item.id: item,
    }.values.toList()..sort(compareFoodItems);
    final page = offset >= unique.length
        ? <FoodItem>[]
        : unique.skip(offset).take(limit).toList();
    return FoodPage(
      foods: page,
      totalCount: unique.length,
      offset: offset,
      customUnavailable: customResult is CustomFoodFailure<List<FoodItem>>,
    );
  }

  Future<List<FoodItem>> _loadAllBuiltIn({
    required String query,
    required FoodSourceView sourceView,
  }) async {
    final items = <FoodItem>[];
    var builtInOffset = 0;
    while (true) {
      final page = await _builtIn.browse(
        query: query,
        sourceView: sourceView,
        offset: builtInOffset,
        limit: _builtInPageSize,
      );
      if (page.foods.isEmpty) break;
      items.addAll(page.foods);
      if (!page.hasMore) break;
      final nextOffset = page.offset + page.foods.length;
      if (nextOffset <= builtInOffset) break;
      builtInOffset = nextOffset;
    }
    return items;
  }

  @override
  Future<FoodItem?> getById(String id) async {
    final builtIn = await _builtIn.getById(id);
    if (builtIn != null) return builtIn;
    final result = await _custom.getCustomById(id);
    return switch (result) {
      CustomFoodSuccess<FoodItem?>(:final value) => value,
      CustomFoodFailure<FoodItem?>(:final kind) => throw FoodLookupException(
        switch (kind) {
          CustomFoodFailureKind.unauthenticated =>
            FoodLookupFailureKind.unauthenticated,
          CustomFoodFailureKind.permissionDenied ||
          CustomFoodFailureKind.ownershipMismatch =>
            FoodLookupFailureKind.permissionDenied,
          _ => FoodLookupFailureKind.unavailable,
        },
      ),
    };
  }

  @override
  Future<CustomFoodResult<List<FoodItem>>> searchCustom({String query = ''}) =>
      _custom.searchCustom(query: query);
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
