import 'package:flutter/material.dart';

import '../domain/custom_food_repository.dart';
import '../domain/food_category.dart';
import '../domain/food_item.dart';
import '../domain/food_repository.dart';
import '../domain/meal_repository.dart';
import '../domain/nutrition_goals_repository.dart';
import 'daily_nutrition_dashboard_page.dart';
import 'custom_food_form_page.dart';
import 'daily_meals_page.dart';
import 'food_detail_page.dart';
import 'food_repository_scope.dart';

class NutritionPage extends StatefulWidget {
  const NutritionPage({
    super.key,
    this.refreshVersion = 0,
    this.repository,
    this.mealRepository,
    this.nutritionGoalsRepository,
  });
  final int refreshVersion;
  final FoodRepository? repository;
  final MealRepository? mealRepository;
  final NutritionGoalsRepository? nutritionGoalsRepository;
  @override
  State<NutritionPage> createState() => _NutritionPageState();
}

class _NutritionPageState extends State<NutritionPage> {
  int _section = 0;
  late DateTime _selectedDate = _today();
  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  FoodRepository get _repository =>
      widget.repository ?? FoodRepositoryScope.of(context);
  MealRepository? get _mealRepository =>
      widget.mealRepository ?? FoodRepositoryScope.mealOf(context);
  NutritionGoalsRepository? get _goalsRepository =>
      widget.nutritionGoalsRepository ?? FoodRepositoryScope.goalsOf(context);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Nutrition')),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                    value: 0,
                    label: Text('Overview'),
                    icon: Icon(Icons.insights),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text('Foods'),
                    icon: Icon(Icons.restaurant_menu),
                  ),
                  ButtonSegment(
                    value: 2,
                    label: Text('Meals'),
                    icon: Icon(Icons.event_note),
                  ),
                ],
                selected: {_section},
                onSelectionChanged: (selected) =>
                    setState(() => _section = selected.first),
              ),
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _section,
              children: [
                DailyNutritionDashboardPage(
                  refreshVersion: widget.refreshVersion,
                  date: _selectedDate,
                  onDateChanged: (date) {
                    setState(() => _selectedDate = date);
                  },
                  mealRepository: _mealRepository,
                  goalsRepository: _goalsRepository,
                  onViewMeals: () => setState(() => _section = 2),
                ),
                _FoodLibraryView(
                  repository: _repository,
                  refreshVersion: widget.refreshVersion,
                ),
                DailyMealsPage(
                  refreshVersion: widget.refreshVersion,
                  date: _selectedDate,
                  onDateChanged: (date) {
                    setState(() => _selectedDate = date);
                  },
                  repository: _mealRepository,
                  foodRepository: _repository,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _FoodLibraryView extends StatefulWidget {
  const _FoodLibraryView({required this.repository, this.refreshVersion = 0});
  final FoodRepository repository;
  final int refreshVersion;
  @override
  State<_FoodLibraryView> createState() => _FoodLibraryViewState();
}

class _FoodLibraryViewState extends State<_FoodLibraryView> {
  final _search = TextEditingController();
  FoodCategory? _category;
  static const _pageSize = 30;
  List<FoodItem> _foods = [];
  int _totalCount = 0;
  int _requestGeneration = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _customUnavailable = false;
  Object? _loadError;
  CustomFoodRepository? get _custom => widget.repository is CustomFoodRepository
      ? widget.repository as CustomFoodRepository
      : null;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void didUpdateWidget(covariant _FoodLibraryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion) {
      _refresh(preserveResults: true);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool preserveResults = false}) async {
    if (!mounted) return;
    final generation = ++_requestGeneration;
    setState(() {
      _loading = true;
      _loadError = null;
      if (!preserveResults) {
        _foods = [];
        _totalCount = 0;
      }
    });
    try {
      final page = await widget.repository.browse(
        query: _search.text,
        category: _category,
        limit: _pageSize,
      );
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _foods = page.foods;
        _totalCount = page.totalCount;
        _customUnavailable = page.customUnavailable;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _loadError = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || _foods.length >= _totalCount) return;
    final generation = _requestGeneration;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.repository.browse(
        query: _search.text,
        category: _category,
        offset: _foods.length,
        limit: _pageSize,
      );
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _foods = [..._foods, ...page.foods];
        _totalCount = page.totalCount;
        _customUnavailable = page.customUnavailable;
        _loadingMore = false;
      });
    } on Object {
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('More foods could not be loaded. Try again.'),
        ),
      );
    }
  }

  Future<void> _create() async {
    final custom = _custom;
    if (custom == null) return;
    await Navigator.of(context).push<FoodItem>(
      MaterialPageRoute(builder: (_) => CustomFoodFormPage(repository: custom)),
    );
    if (mounted) _refresh();
  }

  Future<void> _open(FoodItem food) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            FoodDetailPage(foodId: food.id, repository: widget.repository),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _edit(FoodItem food) async {
    final custom = _custom;
    if (custom == null || !custom.canManage(food)) return;
    await Navigator.of(context).push<FoodItem>(
      MaterialPageRoute(
        builder: (_) => CustomFoodFormPage(repository: custom, existing: food),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _delete(FoodItem food) async {
    final custom = _custom;
    if (custom == null || !custom.canManage(food)) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete custom food?'),
        content: Text(
          'Delete ${food.englishName}? Existing meal entries will remain in your history.',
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
    final result = await custom.deleteCustom(
      food.id,
      expectedUpdatedAt: food.updatedAt,
    );
    if (!mounted) return;
    if (result is CustomFoodSuccess<void>) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Custom food deleted.')));
      _refresh();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Food could not be deleted. Refresh and try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
    children: [
      Text('Food Library', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 6),
      Text(
        'Browse Pakistani foods and nutrition references per 100 g.',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      if (_custom != null) ...[
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: _create,
          icon: const Icon(Icons.add),
          label: const Text('Create custom food'),
        ),
      ],
      const SizedBox(height: 14),
      TextField(
        controller: _search,
        onChanged: (_) {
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
                    _refresh();
                  },
                ),
        ),
      ),
      const SizedBox(height: 10),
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
                    _refresh();
                  },
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      if (_loading && _foods.isEmpty)
        const Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (_loadError != null && _foods.isEmpty)
        _message(
          context,
          'Foods could not be loaded',
          'Please try again.',
          FilledButton.tonal(
            onPressed: () => _refresh(),
            child: const Text('Retry'),
          ),
        )
      else if (_foods.isEmpty)
        _message(context, 'No foods found', 'Try a different name or category.')
      else
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_loadError != null)
              _message(
                context,
                'Could not refresh foods',
                'Showing the previously loaded list. Check your connection and retry.',
                FilledButton.tonal(
                  onPressed: () => _refresh(preserveResults: true),
                  child: const Text('Retry'),
                ),
              ),
            Text(
              '$_totalCount foods',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            if (_customUnavailable)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Custom foods could not be loaded. Built-in foods remain available.',
                ),
              ),
            for (final food in _foods)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _FoodCard(
                  food: food,
                  onTap: () => _open(food),
                  onEdit: food.isBuiltIn ? null : () => _edit(food),
                  onDelete: food.isBuiltIn ? null : () => _delete(food),
                ),
              ),
            if (_foods.length < _totalCount)
              OutlinedButton.icon(
                onPressed: _loadingMore ? null : _loadMore,
                icon: _loadingMore
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.expand_more),
                label: Text(_loadingMore ? 'Loading…' : 'Load more'),
              ),
          ],
        ),
    ],
  );
}

class _FoodCard extends StatelessWidget {
  const _FoodCard({
    required this.food,
    required this.onTap,
    this.onEdit,
    this.onDelete,
  });
  final FoodItem food;
  final VoidCallback onTap;
  final VoidCallback? onEdit, onDelete;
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
                if (!food.isBuiltIn) const Chip(label: Text('Custom')),
                if (onEdit != null)
                  PopupMenuButton<String>(
                    tooltip: 'Custom food actions',
                    onSelected: (value) =>
                        value == 'edit' ? onEdit!() : onDelete!(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  )
                else
                  const Icon(Icons.chevron_right),
              ],
            ),
            if (food.localName != null)
              Text(food.localName!, textDirection: TextDirection.rtl),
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
Widget _message(
  BuildContext context,
  String title,
  String message, [
  Widget? action,
]) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 42),
  child: Column(
    children: [
      Icon(
        Icons.search_off,
        size: 38,
        color: Theme.of(context).colorScheme.primary,
      ),
      const SizedBox(height: 12),
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      Text(message, textAlign: TextAlign.center),
      if (action != null) ...[const SizedBox(height: 10), action],
    ],
  ),
);
