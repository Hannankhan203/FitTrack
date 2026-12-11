import 'package:flutter/material.dart';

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

  Future<void> _add() async {
    await Navigator.of(context).push<MealEntry>(
      MaterialPageRoute(
        builder: (_) => MealEntryFormPage(
          date: _date,
          repository: _foods,
          mealRepository: _repository,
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
    padding: const EdgeInsets.all(16),
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              'Meals for ${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          IconButton(
            tooltip: 'Choose meal date',
            onPressed: _chooseDate,
            icon: const Icon(Icons.calendar_month),
          ),
        ],
      ),
      FilledButton.icon(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Log a food'),
      ),
      const SizedBox(height: 12),
      FutureBuilder<MealRepositoryResult<List<MealEntry>>>(
        future: _entries,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.all(36),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (!snapshot.hasData ||
              snapshot.data is MealRepositoryFailure<List<MealEntry>>) {
            return _state(
              context,
              'Meals are unavailable',
              'Check your connection and try again.',
              FilledButton.tonal(
                onPressed: _refresh,
                child: const Text('Retry'),
              ),
            );
          }
          final entries =
              (snapshot.data as MealRepositorySuccess<List<MealEntry>>).value;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...MealType.values.expand((meal) {
                final group = entries
                    .where((item) => item.mealType == meal)
                    .toList();
                return <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      meal.label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (group.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text('No foods logged for this meal.'),
                    ),
                  for (final entry in group)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(entry.foodName),
                        subtitle: Text(
                          '${entry.quantityGrams.toStringAsFixed(0)} g · ${entry.nutrition.caloriesKcal!.toStringAsFixed(0)} kcal\nProtein ${entry.nutrition.proteinG!.toStringAsFixed(1)} g · Carbs ${entry.nutrition.carbohydratesG!.toStringAsFixed(1)} g · Fat ${entry.nutrition.fatG!.toStringAsFixed(1)} g',
                        ),
                        isThreeLine: true,
                        onTap: () => _edit(entry),
                        trailing: PopupMenuButton<String>(
                          tooltip: 'Meal entry actions',
                          onSelected: (value) =>
                              value == 'edit' ? _edit(entry) : _delete(entry),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('Edit')),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete'),
                            ),
                          ],
                        ),
                      ),
                    ),
                ];
              }),
            ],
          );
        },
      ),
    ],
  );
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
