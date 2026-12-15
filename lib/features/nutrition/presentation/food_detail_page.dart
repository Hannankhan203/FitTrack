import 'package:flutter/material.dart';

import '../../steps/domain/daily_steps_values.dart';
import '../domain/food_item.dart';
import '../domain/food_nutrition.dart';
import '../domain/meal_repository.dart';
import '../domain/food_repository.dart';
import '../domain/food_serving.dart';
import '../domain/custom_food_repository.dart';
import '../domain/meal_entry.dart';
import 'custom_food_form_page.dart';
import 'food_repository_scope.dart';
import 'meal_entry_form_page.dart';

class FoodDetailPage extends StatefulWidget {
  const FoodDetailPage({
    required this.foodId,
    required this.repository,
    this.date,
    this.mealRepository,
    super.key,
  });
  final String foodId;
  final FoodRepository repository;
  final DateTime? date;
  final MealRepository? mealRepository;
  @override
  State<FoodDetailPage> createState() => _FoodDetailPageState();
}

class _FoodDetailPageState extends State<FoodDetailPage> {
  late Future<FoodItem?> _food;
  double _weight = 100;
  String _selection = '100';

  @override
  void initState() {
    super.initState();
    _food = _loadFood();
  }

  Future<FoodItem?> _loadFood() => widget.repository.getById(widget.foodId);

  void _select(String id, double grams) => setState(() {
    _selection = id;
    _weight = grams;
  });

  Future<void> _edit(FoodItem food) async {
    final CustomFoodRepository? repository =
        widget.repository is CustomFoodRepository
        ? widget.repository as CustomFoodRepository
        : null;
    if (repository == null || !repository.canManage(food)) return;
    await Navigator.of(context).push<FoodItem>(
      MaterialPageRoute(
        builder: (_) =>
            CustomFoodFormPage(repository: repository, existing: food),
      ),
    );
    if (mounted) {
      setState(() => _food = widget.repository.getById(widget.foodId));
    }
  }

  Future<void> _delete(FoodItem food) async {
    final CustomFoodRepository? repository =
        widget.repository is CustomFoodRepository
        ? widget.repository as CustomFoodRepository
        : null;
    if (repository == null || !repository.canManage(food)) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete custom food?'),
        content: Text(
          'Delete ${food.englishName}? Existing meal entries remain in your history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    final result = await repository.deleteCustom(
      food.id,
      expectedUpdatedAt: food.updatedAt,
    );
    if (!mounted) return;
    if (result is CustomFoodSuccess<void>) {
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Food could not be deleted. Refresh and try again.'),
        ),
      );
    }
  }

  Future<void> _log(FoodItem food) async {
    final repository =
        widget.mealRepository ?? FoodRepositoryScope.mealOf(context);
    if (repository == null) return;
    await Navigator.of(context).push<MealEntry>(
      MaterialPageRoute(
        builder: (_) => MealEntryFormPage(
          date: stepsCalendarDate(widget.date ?? DateTime.now()),
          repository: widget.repository,
          mealRepository: repository,
          initialFood: food,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Food details'),
      leading: BackButton(onPressed: () => Navigator.of(context).maybePop()),
    ),
    body: FutureBuilder<FoodItem?>(
      future: _food,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _detailMessage(
            context,
            'Food details could not be loaded',
            'Check your connection or sign-in, then retry.',
            FilledButton.tonal(
              onPressed: () => setState(() => _food = _loadFood()),
              child: const Text('Retry'),
            ),
          );
        }
        final food = snapshot.data;
        if (food == null) {
          return _detailMessage(
            context,
            'Food not found',
            'This food may have been removed from the catalog.',
          );
        }
        final nutrition = food.nutrition?.forServing(_displayServing(_weight));
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Text(
              food.englishName,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (!food.isBuiltIn)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Chip(label: Text('Custom · user provided')),
              ),
            if (food.localName != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  food.localName!,
                  textDirection: TextDirection.rtl,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            const SizedBox(height: 8),
            Chip(
              avatar: const Icon(Icons.restaurant_menu, size: 18),
              label: Text(food.category.label),
            ),
            const SizedBox(height: 8),
            Text(
              food.description,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            if (widget.repository case final CustomFoodRepository custom
                when custom.canManage(food))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _edit(food),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit custom food'),
                    ),
                    TextButton.icon(
                      onPressed: () => _delete(food),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete'),
                    ),
                  ],
                ),
              ),
            if ((widget.mealRepository ??
                    FoodRepositoryScope.mealOf(context)) !=
                null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton.icon(
                  onPressed: () => _log(food),
                  icon: const Icon(Icons.add),
                  label: const Text('Log this food'),
                ),
              ),
            const SizedBox(height: 20),
            _sectionTitle(context, 'Nutrition'),
            Text(
              food.nutrition == null
                  ? 'Nutrition values are not reported for this food.'
                  : 'Values are calculated from the canonical per 100 g reference.',
            ),
            if (food.nutrition != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ChoiceChip(
                    label: const Text('100 g'),
                    selected: _selection == '100',
                    onSelected: (_) => _select('100', 100),
                  ),
                  ChoiceChip(
                    label: const Text('150 g'),
                    selected: _selection == '150',
                    onSelected: (_) => _select('150', 150),
                  ),
                  for (final serving in food.servings)
                    ChoiceChip(
                      label: Text(serving.label),
                      selected: _selection == serving.id,
                      onSelected: (_) =>
                          _select(serving.id, serving.weightGrams),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${_weight.toStringAsFixed(0)} g serving',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              _nutritionCard(context, nutrition!),
            ],
            const SizedBox(height: 20),
            _sectionTitle(context, 'Data source'),
            Text(
              food.provenance.sourceName,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(food.provenance.notes),
            const SizedBox(height: 8),
            SelectableText(
              food.provenance.sourceReference,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
      },
    ),
  );
}

FoodServing _displayServing(double grams) =>
    FoodServing(id: 'display', label: 'Selected portion', weightGrams: grams);

Widget _nutritionCard(BuildContext context, FoodNutrition n) => Card(
  child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      children: [
        _nutrientRow(context, 'Energy', n.caloriesKcal, 'kcal'),
        _nutrientRow(context, 'Protein', n.proteinG, 'g'),
        _nutrientRow(context, 'Carbohydrates', n.carbohydratesG, 'g'),
        _nutrientRow(context, 'Fat', n.fatG, 'g'),
        _nutrientRow(context, 'Fiber', n.fiberG, 'g'),
        _nutrientRow(context, 'Sugar', n.sugarG, 'g'),
        _nutrientRow(context, 'Saturated fat', n.saturatedFatG, 'g'),
      ],
    ),
  ),
);

Widget _nutrientRow(
  BuildContext context,
  String label,
  double? value,
  String unit,
) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: Row(
    children: [
      Expanded(child: Text(label)),
      Text(
        value == null ? 'Not reported' : '${value.toStringAsFixed(1)} $unit',
        style: Theme.of(context).textTheme.labelLarge,
      ),
    ],
  ),
);
Widget _sectionTitle(BuildContext context, String title) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Text(title, style: Theme.of(context).textTheme.titleLarge),
);
Widget _detailMessage(
  BuildContext context,
  String title,
  String message, [
  Widget? action,
]) => Center(
  child: Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.no_food_outlined,
          size: 42,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 12),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(message, textAlign: TextAlign.center),
        if (action != null) ...[const SizedBox(height: 12), action],
      ],
    ),
  ),
);
