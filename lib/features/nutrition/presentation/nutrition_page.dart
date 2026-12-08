import 'package:flutter/material.dart';

import '../domain/food_category.dart';
import '../domain/food_item.dart';
import '../domain/food_page.dart';
import '../domain/food_repository.dart';
import 'food_detail_page.dart';
import 'food_repository_scope.dart';

class NutritionPage extends StatefulWidget {
  const NutritionPage({super.key, this.repository});
  final FoodRepository? repository;

  @override
  State<NutritionPage> createState() => _NutritionPageState();
}

class _NutritionPageState extends State<NutritionPage> {
  final _search = TextEditingController();
  FoodCategory? _category;
  int _limit = 30;
  late Future<FoodPage> _results;

  FoodRepository get _repository =>
      widget.repository ?? FoodRepositoryScope.of(context);

  @override
  void initState() {
    super.initState();
    _results = Future.value(FoodPage(foods: [], totalCount: 0));
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    final results = _repository.browse(
      query: _search.text,
      category: _category,
      limit: _limit,
    );
    setState(() {
      _results = results;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Nutrition')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            'Food Library',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          Text(
            'Browse Pakistani foods and their available nutrition references per 100 g.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _search,
            onChanged: (_) {
              _limit = 30;
              _refresh();
            },
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: 'Search foods',
              hintText: 'Try “chapati”, “daal” or a local name',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _search.clear();
                        _limit = 30;
                        _refresh();
                      },
                    ),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('All foods'),
                    selected: _category == null,
                    onSelected: (_) {
                      _category = null;
                      _limit = 30;
                      _refresh();
                    },
                  ),
                ),
                for (final category in FoodCategory.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(category.label),
                      selected: _category == category,
                      onSelected: (_) {
                        _category = category;
                        _limit = 30;
                        _refresh();
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          FutureBuilder<FoodPage>(
            future: _results,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return _MessageState(
                  icon: Icons.cloud_off_outlined,
                  title: 'Foods could not be loaded',
                  message: 'Please try again.',
                  action: FilledButton.tonal(
                    onPressed: _refresh,
                    child: const Text('Retry'),
                  ),
                );
              }
              final page = snapshot.data!;
              if (page.foods.isEmpty) {
                return const _MessageState(
                  icon: Icons.search_off,
                  title: 'No foods found',
                  message: 'Try a different name or category.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '${page.totalCount} foods',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  for (final food in page.foods)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _FoodCard(
                        food: food,
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => FoodDetailPage(
                              foodId: food.id,
                              repository: _repository,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (page.hasMore)
                    OutlinedButton.icon(
                      onPressed: () {
                        _limit += 30;
                        _refresh();
                      },
                      icon: const Icon(Icons.expand_more),
                      label: const Text('Load more'),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}

class _FoodCard extends StatelessWidget {
  const _FoodCard({required this.food, required this.onTap});
  final FoodItem food;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    food.englishName,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
            if (food.localName != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  food.localName!,
                  textDirection: TextDirection.rtl,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            const SizedBox(height: 8),
            Text(
              food.nutrition == null
                  ? '${food.category.label} · Nutrition not reported'
                  : '${food.category.label} · Per 100 g',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            if (food.nutrition case final n?) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  _metric('Energy', n.caloriesKcal, 'kcal'),
                  _metric('Protein', n.proteinG, 'g'),
                  _metric('Carbs', n.carbohydratesG, 'g'),
                  _metric('Fat', n.fatG, 'g'),
                ],
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

Widget _metric(String label, double? value, String unit) =>
    Text('$label ${value == null ? '—' : '${value.toStringAsFixed(1)} $unit'}');

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 42),
    child: Column(
      children: [
        Icon(icon, size: 38, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 12),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(message, textAlign: TextAlign.center),
        if (action != null) ...[const SizedBox(height: 12), action!],
      ],
    ),
  );
}
