import 'food_item.dart';
import 'food_page.dart';

enum FoodLookupFailureKind {
  serviceUnavailable,
  unavailable,
  unauthenticated,
  permissionDenied,
}

class FoodLookupException implements Exception {
  const FoodLookupException(this.kind);

  final FoodLookupFailureKind kind;
}

abstract interface class FoodRepository {
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  });

  Future<FoodItem?> getById(String id);
}
