import 'food_category.dart';
import 'food_item.dart';
import 'food_page.dart';

abstract interface class FoodRepository {
  Future<FoodPage> browse({
    String query = '',
    FoodCategory? category,
    int offset = 0,
    int limit = 30,
  });

  Future<FoodItem?> getById(String id);
}
