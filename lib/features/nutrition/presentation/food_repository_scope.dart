import 'package:flutter/widgets.dart';

import '../domain/food_repository.dart';
import '../domain/meal_repository.dart';

class FoodRepositoryScope extends InheritedWidget {
  const FoodRepositoryScope({
    required this.repository,
    this.mealRepository,
    required super.child,
    super.key,
  });
  final FoodRepository repository;
  final MealRepository? mealRepository;

  static FoodRepository of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FoodRepositoryScope>()!
      .repository;

  static MealRepository? mealOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FoodRepositoryScope>()
      ?.mealRepository;

  @override
  bool updateShouldNotify(FoodRepositoryScope oldWidget) =>
      repository != oldWidget.repository ||
      mealRepository != oldWidget.mealRepository;
}
