import 'food_validation_exception.dart';

enum FoodCategory {
  breads('breads', 'Breads'),
  rice('rice', 'Rice & grains'),
  lentils('lentils', 'Daal & lentils'),
  chicken('chicken', 'Chicken'),
  meat('meat', 'Beef & mutton'),
  seafood('seafood', 'Fish & seafood'),
  eggs('eggs', 'Eggs'),
  vegetables('vegetables', 'Vegetables & sabzi'),
  legumes('legumes', 'Beans & legumes'),
  fruits('fruits', 'Fruits'),
  dairy('dairy', 'Dairy'),
  snacks('snacks', 'Snacks & street food'),
  breakfast('breakfast', 'Breakfast'),
  ingredients('ingredients', 'Ingredients & condiments');

  const FoodCategory(this.id, this.label);

  final String id;
  final String label;

  static FoodCategory fromId(String id) => FoodCategory.values.firstWhere(
    (category) => category.id == id,
    orElse: () => throw const FoodValidationException('category'),
  );
}
