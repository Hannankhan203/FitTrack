import 'food_item.dart';

final class FoodPage {
  FoodPage({
    required List<FoodItem> foods,
    required this.totalCount,
    this.offset = 0,
    this.customUnavailable = false,
  }) : foods = List.unmodifiable(foods) {
    if (offset < 0 || totalCount < offset + foods.length) {
      throw ArgumentError.value(totalCount);
    }
  }

  final List<FoodItem> foods;
  final int totalCount;
  final int offset;
  final bool customUnavailable;
  bool get hasMore => offset + foods.length < totalCount;
}
