import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/food_item.dart';
import '../domain/food_page.dart';
import '../domain/food_repository.dart';
import '../domain/food_nutrition.dart';
import '../domain/food_serving.dart';
import '../domain/meal_entry.dart';
import '../domain/meal_repository.dart';
import 'food_repository_scope.dart';

class MealEntryFormPage extends StatefulWidget {
  const MealEntryFormPage({
    super.key,
    required this.date,
    this.repository,
    this.mealRepository,
    this.existing,
    this.initialFood,
  });
  final DateTime date;
  final FoodRepository? repository;
  final MealRepository? mealRepository;
  final MealEntry? existing;
  final FoodItem? initialFood;
  @override
  State<MealEntryFormPage> createState() => _MealEntryFormPageState();
}

class _MealEntryFormPageState extends State<MealEntryFormPage> {
  late final TextEditingController _search = TextEditingController();
  late final TextEditingController _grams = TextEditingController(
    text: widget.existing?.quantityGrams.toStringAsFixed(0) ?? '100',
  );
  late MealRepository? _mealRepository;
  FoodItem? _selected;
  MealType _mealType = MealType.breakfast;
  late Future<FoodPage> _foods;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _mealType = widget.existing?.mealType ?? MealType.breakfast;
    _selected = widget.initialFood;
    _foods = Future.value(FoodPage(foods: [], totalCount: 0));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _mealRepository =
          widget.mealRepository ?? FoodRepositoryScope.mealOf(context);
      _searchFoods();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _grams.dispose();
    super.dispose();
  }

  void _searchFoods() {
    final repo = widget.repository ?? FoodRepositoryScope.of(context);
    final result = repo.browse(query: _search.text, limit: 100);
    setState(() {
      _foods = result;
    });
  }

  double? get _weight => double.tryParse(_grams.text.trim());
  FoodNutritionPreview? get _preview {
    final food = _selected, weight = _weight;
    if (food == null ||
        weight == null ||
        !weight.isFinite ||
        weight <= 0 ||
        food.nutrition == null) {
      return null;
    }
    try {
      return FoodNutritionPreview(
        food.nutrition!.forServing(
          FoodServing(id: 'preview', label: 'Preview', weightGrams: weight),
        ),
      );
    } on Exception {
      return null;
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final food = _selected, weight = _weight, meals = _mealRepository;
    if (food == null) {
      setState(() => _error = 'Choose a food with nutrition available.');
      return;
    }
    if (meals == null) {
      setState(
        () => _error = 'Meal logging is unavailable until the authenticated data service is ready.',
      );
      return;
    }
    if (weight == null || !weight.isFinite || weight <= 0 || weight > 20000) {
      setState(
        () => _error =
            'Enter a quantity greater than 0 g and no more than 20,000 g.',
      );
      return;
    }
    late MealEntryDraft draft;
    try {
      draft = MealEntryDraft(
        food: food,
        mealType: _mealType,
        calendarDate: widget.date,
        quantityGrams: weight,
      );
    } on Exception {
      setState(
        () => _error = 'This food does not have all required nutrition values and cannot be logged.',
      );
      return;
    }
    setState(() => _saving = true);
    final result = widget.existing == null
        ? await meals.add(draft)
        : await meals.update(
            widget.existing!.id,
            draft,
            expectedUpdatedAt: widget.existing!.updatedAt,
          );
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case MealRepositorySuccess<MealEntry>(:final value):
        Navigator.of(context).pop(value);
      case MealRepositoryFailure<MealEntry>(:final kind):
        setState(() => _error = _mealError(kind));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.existing == null ? 'Log food' : 'Edit meal entry'),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _search,
          onChanged: (_) => _searchFoods(),
          decoration: const InputDecoration(
            labelText: 'Search foods',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 10),
        FutureBuilder<FoodPage>(
          future: _foods,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return const Text('Foods could not be loaded.');
            }
            final foods = snapshot.data?.foods ?? const <FoodItem>[];
            if (_selected == null &&
                widget.existing == null &&
                foods.isNotEmpty) {
              _selected = foods.first;
            }
            final selectedId = foods.any((f) => f.id == _selected?.id)
                ? _selected!.id
                : null;
            return DropdownButtonFormField<String>(
              key: ValueKey(selectedId),
              initialValue: selectedId,
              decoration: const InputDecoration(labelText: 'Food'),
              items: [
                for (final food in foods)
                  DropdownMenuItem(
                    value: food.id,
                    child: Text(
                      '${food.englishName}${food.nutrition == null ? ' · nutrition unavailable' : ''}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => setState(
                () => _selected = foods
                    .where((food) => food.id == id)
                    .firstOrNull,
              ),
            );
          },
        ),
        if (_selected?.nutrition == null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'This food is missing required nutrition values and cannot be logged.',
            ),
          ),
        const SizedBox(height: 14),
        DropdownButtonFormField<MealType>(
          initialValue: _mealType,
          decoration: const InputDecoration(labelText: 'Meal'),
          items: [
            for (final meal in MealType.values)
              DropdownMenuItem(value: meal, child: Text(meal.label)),
          ],
          onChanged: (value) =>
              value == null ? null : setState(() => _mealType = value),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _grams,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Consumed quantity (g)',
            helperText: 'Enter grams or choose a defined serving below.',
          ),
        ),
        if (_selected?.servings.isNotEmpty == true)
          Wrap(
            spacing: 8,
            children: [
              for (final serving in _selected!.servings)
                ActionChip(
                  label: Text(serving.label),
                  onPressed: () => setState(
                    () => _grams.text = serving.weightGrams.toStringAsFixed(0),
                  ),
                ),
            ],
          ),
        if (_preview != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Nutrition preview · ${_weight!.toStringAsFixed(0)} g',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Calories ${_fmt(_preview!.value.caloriesKcal)} kcal · Protein ${_fmt(_preview!.value.proteinG)} g',
                  ),
                  Text(
                    'Carbohydrates ${_fmt(_preview!.value.carbohydratesG)} g · Fat ${_fmt(_preview!.value.fatG)} g',
                  ),
                ],
              ),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(widget.existing == null ? 'Save meal' : 'Save changes'),
        ),
      ],
    ),
  );
}

final class FoodNutritionPreview {
  const FoodNutritionPreview(this.value);
  final FoodNutrition value;
}

String _fmt(double? value) =>
    value == null ? 'Not reported' : value.toStringAsFixed(1);
String _mealError(MealRepositoryFailureKind kind) => switch (kind) {
  MealRepositoryFailureKind.conflict =>
    'This meal changed elsewhere. Reload the latest entry before saving.',
  MealRepositoryFailureKind.notFound => 'This meal entry no longer exists.',
  MealRepositoryFailureKind.unauthenticated => 'Sign in to log meals.',
  MealRepositoryFailureKind.permissionDenied ||
  MealRepositoryFailureKind.ownershipMismatch =>
    'You do not have access to this meal entry.',
  MealRepositoryFailureKind.invalidData =>
    'The meal entry is invalid. Review the values and try again.',
  MealRepositoryFailureKind.unavailable ||
  MealRepositoryFailureKind.unexpected =>
    'Meal could not be saved. Your changes are still here; try again.',
};
