import 'package:flutter/widgets.dart';

import '../domain/food_repository.dart';
import '../domain/meal_repository.dart';
import '../domain/nutrition_goals_repository.dart';

class FoodRepositoryScope extends InheritedWidget {
  const FoodRepositoryScope({
    required this.repository,
    this.mealRepository,
    this.nutritionGoalsRepository,
    required super.child,
    super.key,
  });
  final FoodRepository repository;
  final MealRepository? mealRepository;
  final NutritionGoalsRepository? nutritionGoalsRepository;

  static FoodRepository of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FoodRepositoryScope>()!
      .repository;

  static FoodRepository? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FoodRepositoryScope>()
      ?.repository;

  static MealRepository? mealOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FoodRepositoryScope>()
      ?.mealRepository;

  static NutritionGoalsRepository? goalsOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FoodRepositoryScope>()
      ?.nutritionGoalsRepository;

  @override
  bool updateShouldNotify(FoodRepositoryScope oldWidget) =>
      repository != oldWidget.repository ||
      mealRepository != oldWidget.mealRepository ||
      nutritionGoalsRepository != oldWidget.nutritionGoalsRepository;
}
