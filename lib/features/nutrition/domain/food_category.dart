import 'food_validation_exception.dart';

enum FoodCategory {
  breads('breads', 'Breads'),
  rice('rice', 'Rice & grains'),
  lentils('lentils', 'Daal & lentils'),
  chicken('chicken', 'Chicken'),
  meat('meat', 'Beef & mutton'),
  seafood('seafood', 'Seafood'),
  eggs('eggs', 'Eggs'),
  vegetables('vegetables', 'Vegetables'),
  legumes('legumes', 'Legumes'),
  fruits('fruits', 'Fruits'),
  dairy('dairy', 'Dairy'),
  snacks('snacks', 'Snacks'),
  breakfast('breakfast', 'Breakfast'),
  ingredients('ingredients', 'Cooking ingredients');

  const FoodCategory(this.id, this.label);

  final String id;
  final String label;

  static FoodCategory fromId(String id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    throw const FoodValidationException('food_category');
  }
}
