import 'package:flutter/widgets.dart';

import '../domain/food_repository.dart';

class FoodRepositoryScope extends InheritedWidget {
  const FoodRepositoryScope({
    required this.repository,
    required super.child,
    super.key,
  });
  final FoodRepository repository;

  static FoodRepository of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FoodRepositoryScope>()!
      .repository;

  @override
  bool updateShouldNotify(FoodRepositoryScope oldWidget) =>
      repository != oldWidget.repository;
}
