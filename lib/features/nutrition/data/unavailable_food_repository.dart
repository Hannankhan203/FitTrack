import '../domain/food_item.dart';
import '../domain/food_page.dart';
import '../domain/food_repository.dart';

/// Explicit [FoodRepository] used when the food service is unavailable
/// (for example, when Supabase failed to initialize).
///
/// Intentionally does not implement [CustomFoodRepository] and never returns
/// empty success pages or fabricated food items.
final class UnavailableFoodRepository implements FoodRepository {
  const UnavailableFoodRepository();

  @override
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  }) {
    if (offset < 0 || limit < 1 || limit > 100) {
      return Future.error(ArgumentError('Invalid food page bounds.'));
    }
    return Future.error(
      const FoodLookupException(FoodLookupFailureKind.serviceUnavailable),
    );
  }

  @override
  Future<FoodItem?> getById(String id) => Future.error(
    const FoodLookupException(FoodLookupFailureKind.serviceUnavailable),
  );
}
