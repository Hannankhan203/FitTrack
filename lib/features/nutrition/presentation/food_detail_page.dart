import 'package:flutter/material.dart';

import '../domain/food_item.dart';
import '../domain/food_nutrition.dart';
import '../domain/food_repository.dart';
import '../domain/food_serving.dart';

class FoodDetailPage extends StatefulWidget {
  const FoodDetailPage({
    required this.foodId,
    required this.repository,
    super.key,
  });
  final String foodId;
  final FoodRepository repository;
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
    _food = widget.repository.getById(widget.foodId);
  }

  void _select(String id, double grams) => setState(() {
    _selection = id;
    _weight = grams;
  });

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
            'Food details are unavailable',
            'Please return to the library and try again.',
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
Widget _detailMessage(BuildContext context, String title, String message) =>
    Center(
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
          ],
        ),
      ),
    );
