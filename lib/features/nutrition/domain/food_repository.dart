import 'food_item.dart';
import 'food_page.dart';
import 'food_source_view.dart';

enum FoodLookupFailureKind { unavailable, unauthenticated, permissionDenied }

class FoodLookupException implements Exception {
  const FoodLookupException(this.kind);

  final FoodLookupFailureKind kind;
}

abstract interface class FoodRepository {
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  });

  Future<FoodItem?> getById(String id);
}
