import 'dart:async';

import 'package:flutter/material.dart';

import '../../steps/domain/daily_steps_values.dart';
import '../domain/custom_food_repository.dart';
import '../domain/food_item.dart';
import '../domain/food_repository.dart';
import '../domain/food_source_view.dart';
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
  late DateTime _selectedDate = stepsCalendarDate(_today());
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
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'Nutrition',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final item in [
                (0, 'Overview', Icons.insights),
                (1, 'Foods', Icons.restaurant_menu),
                (2, 'Meals', Icons.event_note),
              ])
                ChoiceChip(
                  avatar: Icon(item.$3, size: 18),
                  label: Text(item.$2),
                  selected: _section == item.$1,
                  onSelected: (_) => setState(() => _section = item.$1),
                ),
            ],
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
                date: _selectedDate,
                mealRepository: _mealRepository,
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
  );
}

class _FoodLibraryView extends StatefulWidget {
  const _FoodLibraryView({
    required this.repository,
    required this.date,
    required this.mealRepository,
    this.refreshVersion = 0,
  });
  final FoodRepository repository;
  final DateTime date;
  final MealRepository? mealRepository;
  final int refreshVersion;
  @override
  State<_FoodLibraryView> createState() => _FoodLibraryViewState();
}

class _FoodLibraryViewState extends State<_FoodLibraryView> {
  final _search = TextEditingController();
  FoodSourceView _sourceView = FoodSourceView.allFoods;
  static const _pageSize = 30;
  List<FoodItem> _foods = [];
  int _totalCount = 0;
  int _requestGeneration = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _customUnavailable = false;
  Object? _loadError;
  Timer? _searchDebounce;
  bool _searchBusy = false;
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
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool preserveResults = false}) async {
    if (!mounted) return;
    _searchDebounce?.cancel();
    _searchDebounce = null;
    final generation = ++_requestGeneration;
    setState(() {
      _loading = true;
      _searchBusy = false;
      _loadError = null;
      if (!preserveResults) {
        _foods = [];
        _totalCount = 0;
      }
    });
    try {
      final page = await widget.repository.browse(
        query: _search.text,
        sourceView: _sourceView,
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
        sourceView: _sourceView,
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
        builder: (_) => FoodDetailPage(
          foodId: food.id,
          repository: widget.repository,
          date: widget.date,
          mealRepository: widget.mealRepository,
        ),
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
        'Browse fruit and your custom foods. Nutrition is shown per 100 g.',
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
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final view in FoodSourceView.values)
            ChoiceChip(
              label: Text(view.label),
              selected: _sourceView == view,
              onSelected: (_) {
                if (_sourceView == view) return;
                setState(() {
                  _sourceView = view;
                });
                _refresh();
              },
            ),
        ],
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _search,
        onChanged: _onSearchChanged,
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
                    _onSearchChanged('');
                  },
                ),
        ),
      ),
      const SizedBox(height: 10),
      if (_searchBusy)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: LinearProgressIndicator(),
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
        _customUnavailable
            ? _message(
                context,
                'Custom foods are unavailable',
                'Sign in or check your connection, then retry.',
                FilledButton.tonal(
                  onPressed: () => _refresh(),
                  child: const Text('Retry'),
                ),
              )
            : _message(
                context,
                'No ${_sourceView.label.toLowerCase()} found',
                'Try another search or choose a different food source.',
              )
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
                  'Your custom foods could not be loaded. Fruit entries remain available; retry after checking your connection and sign-in.',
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

  void _onSearchChanged(String _) {
    final generation = ++_requestGeneration;
    _searchDebounce?.cancel();
    setState(() => _searchBusy = true);
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _searchBusy = false);
      _refresh();
    });
  }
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    food.englishName,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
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
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 2,
              children: [
                Chip(label: Text(food.isBuiltIn ? 'Built-in fruit' : 'Custom')),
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
