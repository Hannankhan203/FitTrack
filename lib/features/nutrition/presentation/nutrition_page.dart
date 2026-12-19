import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/section_switcher.dart';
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
  static const _sections = <SectionSwitcherItem>[
    SectionSwitcherItem(
      value: 0,
      label: 'Overview',
      key: Key('nutrition_section_overview'),
    ),
    SectionSwitcherItem(
      value: 1,
      label: 'Foods',
      key: Key('nutrition_section_foods'),
    ),
    SectionSwitcherItem(
      value: 2,
      label: 'Meals',
      key: Key('nutrition_section_meals'),
    ),
  ];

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

  void _selectDate(DateTime date) {
    final normalized = stepsCalendarDate(date);
    if (normalized == _selectedDate) return;
    setState(() => _selectedDate = normalized);
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.pageContentWide,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionSwitcher(
                    key: const Key('nutrition_section_switcher'),
                    items: _sections,
                    selectedValue: _section,
                    onSelected: (value) => setState(() => _section = value),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Nutrition',
                    key: const Key('nutrition_page_heading'),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ],
              ),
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
                onDateChanged: _selectDate,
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
                onDateChanged: _selectDate,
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
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSizes.pageContentWide),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Food Library',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 6),
              Text(
                'Browse the offline fruit catalog and your custom foods. Reference values are shown per 100 g.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (_custom != null) ...[
                const SizedBox(height: AppSpacing.sm),
                FilledButton.tonalIcon(
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  label: const Text('Create custom food'),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Text(
                'Food source',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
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
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Search foods',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              TextField(
                controller: _search,
                onChanged: _onSearchChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: 'Food name',
                  hintText: 'Try “chapati”, “daal” or a local name',
                  prefixIcon: const Icon(Icons.search),
                  helperText: 'Matches food names, local names, and aliases.',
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
              const SizedBox(height: AppSpacing.sm),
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
                        _search.text.trim().isNotEmpty
                            ? 'No matching foods'
                            : _sourceView == FoodSourceView.customFoods
                            ? 'No custom foods yet'
                            : 'No foods available',
                        _search.text.trim().isNotEmpty
                            ? 'Try another name or choose a different food source.'
                            : _sourceView == FoodSourceView.customFoods
                            ? 'Create a custom food to add it to your library.'
                            : 'Choose another food source or try again later.',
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
                      '$_totalCount ${_totalCount == 1 ? 'food' : 'foods'} found',
                      key: const Key('food_library_result_count'),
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
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.expand_more),
                        label: Text(_loadingMore ? 'Loading…' : 'Load more'),
                      ),
                  ],
                ),
            ],
          ),
        ),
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nutrition = food.nutrition;
    return Card(
      key: Key('food_result_${food.id}'),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      food.englishName,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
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
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: 6,
                runSpacing: AppSpacing.xs,
                children: [
                  _FoodTag(
                    icon: food.isBuiltIn
                        ? Icons.eco_outlined
                        : Icons.person_outline,
                    label: food.isBuiltIn ? 'Built-in fruit' : 'Custom food',
                  ),
                  _FoodTag(label: food.category.label),
                ],
              ),
              if (food.localName != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    food.localName!,
                    textDirection: TextDirection.rtl,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (food.description.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    food.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                nutrition == null
                    ? 'Nutrition not reported'
                    : 'Per 100 g reference',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              if (nutrition == null)
                Text(
                  'Nutrition values are unavailable for this food.',
                  style: theme.textTheme.bodyMedium,
                )
              else ...[
                _FoodEnergySummary(food: food),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.sm,
                  children: [
                    _macroMetric(context, 'Protein', nutrition.proteinG, 'g'),
                    _macroMetric(
                      context,
                      'Carbohydrates',
                      nutrition.carbohydratesG,
                      'g',
                    ),
                    _macroMetric(context, 'Fat', nutrition.fatG, 'g'),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FoodTag extends StatelessWidget {
  const _FoodTag({this.icon, required this.label});
  final IconData? icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.xs,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: colors.onSecondaryContainer),
          ],
          Text(
            label,
            softWrap: true,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: colors.onSecondaryContainer),
          ),
        ],
      ),
    );
  }
}

class _FoodEnergySummary extends StatelessWidget {
  const _FoodEnergySummary({required this.food});
  final FoodItem food;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final calories = food.nutrition!.caloriesKcal;
    final display = calories == null
        ? 'Not reported'
        : '${calories.toStringAsFixed(1)} kcal';
    return Container(
      key: Key('food_result_energy_${food.id}'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Row(
        children: [
          Icon(
            Icons.local_fire_department_outlined,
            color: colors.onPrimaryContainer,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Energy',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                  ),
                ),
                Text(
                  display,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget _macroMetric(
  BuildContext context,
  String label,
  double? value,
  String unit,
) => Semantics(
  label:
      '$label, ${value == null ? 'not reported' : '${value.toStringAsFixed(1)} $unit'}',
  child: ExcludeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        Text(
          value == null ? 'Not reported' : '${value.toStringAsFixed(1)} $unit',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    ),
  ),
);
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
