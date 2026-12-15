/// The source of foods shown in a library browse request.
///
/// This is deliberately separate from [FoodCategory]: a source describes
/// where a food comes from, while a category describes what kind of food it is.
enum FoodSourceView {
  allFoods('All Foods'),
  fruits('Fruits'),
  customFoods('Custom Foods');

  const FoodSourceView(this.label);

  final String label;
}
