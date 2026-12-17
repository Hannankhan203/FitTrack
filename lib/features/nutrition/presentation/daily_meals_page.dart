import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/meal_entry.dart';
import '../domain/meal_repository.dart';
import '../domain/food_repository.dart';
import 'food_repository_scope.dart';
import 'meal_entry_form_page.dart';

class DailyMealsPage extends StatefulWidget {
  const DailyMealsPage({
    super.key,
    this.refreshVersion = 0,
    this.repository,
    this.foodRepository,
    this.date,
    this.onDateChanged,
  });
  final int refreshVersion;
  final MealRepository? repository;
  final FoodRepository? foodRepository;
  final DateTime? date;
  final ValueChanged<DateTime>? onDateChanged;
  @override
  State<DailyMealsPage> createState() => _DailyMealsPageState();
}

class _DailyMealsPageState extends State<DailyMealsPage> {
  late DateTime _localDate = _today();
  DateTime get _date => widget.date ?? _localDate;
  late Future<MealRepositoryResult<List<MealEntry>>> _entries;
  MealRepository? get _repository =>
      widget.repository ?? FoodRepositoryScope.mealOf(context);
  FoodRepository get _foods =>
      widget.foodRepository ?? FoodRepositoryScope.of(context);
  @override
  void initState() {
    super.initState();
    _entries = Future.value(
      const MealRepositoryFailure(MealRepositoryFailureKind.unavailable),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void didUpdateWidget(DailyMealsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.date != widget.date && widget.date != null) {
      _entries = _loadFor(widget.date!);
    } else if (oldWidget.refreshVersion != widget.refreshVersion) {
      _refresh();
    }
  }

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  void _refresh() {
    final future = _loadFor(_date);
    setState(() {
      _entries = future;
    });
  }

  Future<MealRepositoryResult<List<MealEntry>>> _loadFor(DateTime date) {
    final repo = _repository;
    return repo == null
        ? Future.value(
            const MealRepositoryFailure<List<MealEntry>>(
              MealRepositoryFailureKind.unavailable,
            ),
          )
        : repo.listForDate(date);
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (selected == null || !mounted) return;
    final next = DateTime(selected.year, selected.month, selected.day);
    if (widget.date == null) setState(() => _localDate = next);
    widget.onDateChanged?.call(next);
    _refresh();
  }

  Future<void> _add({MealType? mealType}) async {
    await Navigator.of(context).push<MealEntry>(
      MaterialPageRoute(
        builder: (_) => MealEntryFormPage(
          date: _date,
          repository: _foods,
          mealRepository: _repository,
          initialMealType: mealType,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _edit(MealEntry entry) async {
    final existingFood = await _foods.getById(entry.foodId);
    if (!mounted) return;
    await Navigator.of(context).push<MealEntry>(
      MaterialPageRoute(
        builder: (_) => MealEntryFormPage(
          date: entry.calendarDate,
          repository: _foods,
          mealRepository: _repository,
          existing: entry,
          initialFood: existingFood,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _delete(MealEntry entry) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete meal entry?'),
        content: Text('Remove ${entry.foodName} from ${entry.mealType.label}?'),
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
    if (confirm != true || !mounted) return;
    final repo = _repository;
    if (repo == null) return;
    final result = await repo.delete(
      entry.id,
      expectedUpdatedAt: entry.updatedAt,
    );
    if (!mounted) return;
    if (result is MealRepositorySuccess<void>) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Meal entry deleted.')));
      _refresh();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Meal could not be deleted. Refresh and try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Meals',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              MaterialLocalizations.of(context)
                                  .formatMediumDate(_date),
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Choose meal date',
                        onPressed: _chooseDate,
                        icon: const Icon(Icons.calendar_month),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: const Text('Log a food'),
              ),
              const SizedBox(height: 8),
              FutureBuilder<MealRepositoryResult<List<MealEntry>>>(
                future: _entries,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return Padding(
                      padding: const EdgeInsets.all(36),
                      child: Center(
                        child: Semantics(
                          label: 'Loading meals',
                          liveRegion: true,
                          child: CircularProgressIndicator(),
                        ),
                      ),
                    );
                  }
                  if (!snapshot.hasData ||
                      snapshot.data is MealRepositoryFailure<List<MealEntry>>) {
                    return _state(
                      context,
                      'Meals are unavailable',
                      'Your saved entries are unchanged. Check your connection and retry.',
                      FilledButton.tonalIcon(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry'),
                      ),
                    );
                  }
                  final entries =
                      (snapshot.data as MealRepositorySuccess<List<MealEntry>>)
                          .value;
                  final totalCalories = entries.fold<double>(
                    0,
                    (total, entry) => total + entry.nutrition.caloriesKcal!,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (entries.isEmpty)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.no_food_outlined,
                                  size: 34,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Nothing logged for this day',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Your daily meal groups are ready when you are.',
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '0 entries · 0 kcal',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.analytics_outlined,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    '${entries.length} ${entries.length == 1 ? 'meal entry' : 'meal entries'}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ),
                                Text(
                                  '${totalCalories.toStringAsFixed(0)} kcal',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Text(
                        entries.isEmpty
                            ? 'Choose a meal to start'
                            : 'Add food to a meal',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final meal in MealType.values)
                            OutlinedButton.icon(
                              onPressed: () => _add(mealType: meal),
                              icon: Icon(_mealIcon(meal)),
                              label: Text(meal.label),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ...MealType.values.map((meal) {
                        final group = entries
                            .where((item) => item.mealType == meal)
                            .toList();
                        final calories = group.fold<double>(
                          0,
                          (total, entry) =>
                              total + entry.nutrition.caloriesKcal!,
                        );
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  14,
                                  16,
                                  10,
                                ),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final heading = Row(
                                      children: [
                                        Icon(
                                          _mealIcon(meal),
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            meal.label,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium,
                                          ),
                                        ),
                                      ],
                                    );
                                    final summary = group.isEmpty
                                        ? const SizedBox.shrink()
                                        : Text(
                                            '${group.length} · ${calories.toStringAsFixed(0)} kcal',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelLarge,
                                          );
                                    if (constraints.maxWidth < 340 ||
                                        group.isEmpty) {
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          heading,
                                          const SizedBox(height: 4),
                                          Padding(
                                            padding:
                                                const EdgeInsetsDirectional.only(
                                                  start: 34,
                                                ),
                                            child: summary,
                                          ),
                                        ],
                                      );
                                    }
                                    return Row(
                                      children: [
                                        Expanded(child: heading),
                                        const SizedBox(width: 8),
                                        summary,
                                      ],
                                    );
                                  },
                                ),
                              ),
                              if (group.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    14,
                                  ),
                                  child: Text(
                                    'No foods logged for this meal.',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                ),
                              for (final entry in group) ...[
                                if (group.first != entry)
                                  const Divider(
                                    height: 1,
                                    indent: 16,
                                    endIndent: 16,
                                  ),
                                _MealEntryTile(
                                  entry: entry,
                                  onEdit: () => _edit(entry),
                                  onDelete: () => _delete(entry),
                                ),
                              ],
                            ],
                          ),
                        );
                      }),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

IconData _mealIcon(MealType meal) => switch (meal) {
  MealType.breakfast => Icons.wb_sunny_outlined,
  MealType.lunch => Icons.lunch_dining_outlined,
  MealType.dinner => Icons.dinner_dining_outlined,
  MealType.snacks => Icons.cookie_outlined,
};

class _MealEntryTile extends StatelessWidget {
  const _MealEntryTile({
    required this.entry,
    required this.onEdit,
    required this.onDelete,
  });
  final MealEntry entry;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            entry.foodName,
            style: theme.textTheme.titleSmall,
            softWrap: true,
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${entry.quantityGrams.toStringAsFixed(0)} g consumed'),
              Text(
                '${entry.nutrition.caloriesKcal!.toStringAsFixed(0)} kcal',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              _NutritionValue(
                label: 'Protein',
                value: entry.nutrition.proteinG,
              ),
              _NutritionValue(
                label: 'Carbs',
                value: entry.nutrition.carbohydratesG,
              ),
              _NutritionValue(label: 'Fat', value: entry.nutrition.fatG),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit'),
              ),
              TextButton.icon(
                onPressed: onDelete,
                icon: Icon(
                  Icons.delete_outline,
                  color: theme.colorScheme.error,
                ),
                label: Text(
                  'Delete',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NutritionValue extends StatelessWidget {
  const _NutritionValue({required this.label, required this.value});
  final String label;
  final double? value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = value == null
        ? 'Not reported'
        : '${value!.toStringAsFixed(1)} g';
    return Semantics(
      label: '$label $text',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            child: Text('$label · $text', style: theme.textTheme.labelSmall),
          ),
        ),
      ),
    );
  }
}

Widget _state(
  BuildContext context,
  String title,
  String message,
  Widget action,
) => Padding(
  padding: const EdgeInsets.all(24),
  child: Column(
    children: [
      Icon(
        Icons.no_food_outlined,
        size: 40,
        color: Theme.of(context).colorScheme.primary,
      ),
      const SizedBox(height: 10),
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      Text(message, textAlign: TextAlign.center),
      const SizedBox(height: 10),
      action,
    ],
  ),
);
