import '../domain/custom_food_repository.dart';
import '../domain/food_item.dart';
import '../domain/food_page.dart';
import '../domain/food_repository.dart';

/// Custom-food-only [FoodRepository] adapter backed by an owner-scoped
/// [CustomFoodRepository].
class CustomFoodCatalogRepository
    implements FoodRepository, CustomFoodRepository {
  const CustomFoodCatalogRepository(this._custom);

  final CustomFoodRepository _custom;

  @override
  String? get authenticatedUserId => _custom.authenticatedUserId;

  @override
  bool canManage(FoodItem food) => _custom.canManage(food);

  @override
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  }) async {
    if (offset < 0 || limit < 1 || limit > 100) {
      throw ArgumentError('Invalid food page bounds.');
    }
    final result = await _custom.searchCustom(query: query);
    return switch (result) {
      CustomFoodSuccess<List<FoodItem>>(:final value) => _pageFrom(
        value,
        offset: offset,
        limit: limit,
      ),
      CustomFoodFailure<List<FoodItem>>(:final kind) =>
        throw FoodLookupException(_lookupFailureKind(kind)),
    };
  }

  @override
  Future<FoodItem?> getById(String id) async {
    final result = await _custom.getCustomById(id);
    return switch (result) {
      CustomFoodSuccess<FoodItem?>(:final value) => value,
      CustomFoodFailure<FoodItem?>(:final kind) => throw FoodLookupException(
        _lookupFailureKind(kind),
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

  static FoodPage _pageFrom(
    List<FoodItem> items, {
    required int offset,
    required int limit,
  }) {
    final unique = <String, FoodItem>{
      for (final item in items) item.id: item,
    }.values.toList()..sort(compareFoodItems);
    final page = offset >= unique.length
        ? <FoodItem>[]
        : unique.skip(offset).take(limit).toList();
    return FoodPage(foods: page, totalCount: unique.length, offset: offset);
  }

  static FoodLookupFailureKind _lookupFailureKind(CustomFoodFailureKind kind) =>
      switch (kind) {
        CustomFoodFailureKind.unauthenticated =>
          FoodLookupFailureKind.unauthenticated,
        CustomFoodFailureKind.permissionDenied ||
        CustomFoodFailureKind.ownershipMismatch =>
          FoodLookupFailureKind.permissionDenied,
        _ => FoodLookupFailureKind.unavailable,
      };
}
