import 'package:flutter/material.dart';

import '../../steps/domain/daily_steps_values.dart';
import '../domain/daily_nutrition_summary.dart';
import '../domain/meal_entry.dart';
import '../domain/meal_repository.dart';
import '../domain/nutrition_goals.dart';
import '../domain/nutrition_goals_repository.dart';
import 'nutrition_goals_page.dart';

class DailyNutritionDashboardPage extends StatefulWidget {
  const DailyNutritionDashboardPage({
    required this.date,
    required this.onDateChanged,
    required this.mealRepository,
    required this.goalsRepository,
    required this.onViewMeals,
    this.refreshVersion = 0,
    super.key,
  });
  final DateTime date;
  final ValueChanged<DateTime> onDateChanged;
  final MealRepository? mealRepository;
  final NutritionGoalsRepository? goalsRepository;
  final VoidCallback onViewMeals;
  final int refreshVersion;

  @override
  State<DailyNutritionDashboardPage> createState() =>
      _DailyNutritionDashboardPageState();
}

class _NutritionDashboardData {
  const _NutritionDashboardData(this.meals, this.goals);
  final MealRepositoryResult<List<MealEntry>>? meals;
  final NutritionGoalsResult<NutritionGoals?>? goals;
}

class _DailyNutritionDashboardPageState
    extends State<DailyNutritionDashboardPage> {
  late DateTime _date = stepsCalendarDate(widget.date);
  int _generation = 0;
  late Future<_NutritionDashboardData> _data;

  static DateTime _today() {
    final now = DateTime.now();
    return stepsCalendarDate(now);
  }

  @override
  void initState() {
    super.initState();
    _data = _load(_date);
  }

  @override
  void didUpdateWidget(DailyNutritionDashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.date != widget.date) {
      _date = stepsCalendarDate(widget.date);
      _data = _load(_date);
    } else if (oldWidget.refreshVersion != widget.refreshVersion) {
      _refresh();
    }
  }

  Future<_NutritionDashboardData> _load(DateTime date) async {
    final generation = ++_generation;
    final mealFuture = _loadAllMeals(date);
    final goalsFuture =
        widget.goalsRepository?.loadCurrent() ??
        Future.value(
          const NutritionGoalsFailure<NutritionGoals?>(
            NutritionGoalsFailureKind.unauthenticated,
          ),
        );
    final results = await Future.wait<Object>([mealFuture, goalsFuture]);
    // FutureBuilder also guards inactive futures; this generation documents
    // and enforces that a stale date load is never adopted by this State.
    if (!mounted || generation != _generation) {
      return const _NutritionDashboardData(null, null);
    }
    return _NutritionDashboardData(
      results[0] as MealRepositoryResult<List<MealEntry>>,
      results[1] as NutritionGoalsResult<NutritionGoals?>,
    );
  }

  Future<MealRepositoryResult<List<MealEntry>>> _loadAllMeals(
    DateTime date,
  ) async {
    final repository = widget.mealRepository;
    if (repository == null) {
      return const MealRepositoryFailure(MealRepositoryFailureKind.unavailable);
    }
    final all = <MealEntry>[];
    MealEntry? before;
    // Each request is bounded. The ceiling protects memory if an account has
    // an unusually high number of rows for one day.
    for (var pageIndex = 0; pageIndex < 1000; pageIndex++) {
      final result = await repository.listHistory(
        from: date,
        through: date,
        before: before,
        limit: 100,
      );
      if (result is MealRepositoryFailure<List<MealEntry>>) return result;
      final page = (result as MealRepositorySuccess<List<MealEntry>>).value;
      all.addAll(page);
      if (page.length < 100) return MealRepositorySuccess(all);
      if (page.last.id == before?.id) {
        return const MealRepositoryFailure(
          MealRepositoryFailureKind.unexpected,
        );
      }
      before = page.last;
    }
    return const MealRepositoryFailure(MealRepositoryFailureKind.invalidData);
  }

  void _setDate(DateTime date) {
    final today = _today();
    final next = stepsCalendarDate(date);
    if (next.isAfter(today)) return;
    widget.onDateChanged(next);
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.utc(1900),
      lastDate: _today(),
    );
    if (date != null && mounted) _setDate(date);
  }

  Future<void> _editGoals() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NutritionGoalsPage(repository: widget.goalsRepository),
      ),
    );
    if (mounted) _refresh();
  }

  void _refresh() {
    final future = _load(_date);
    setState(() {
      _data = future;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_NutritionDashboardData>(
    future: _data,
    builder: (context, snapshot) {
      final data = snapshot.data;
      final meals = data?.meals;
      final goalsResult = data?.goals;
      final entries = meals is MealRepositorySuccess<List<MealEntry>>
          ? meals.value
          : const <MealEntry>[];
      final summary = DailyNutritionSummary.calculate(_date, entries);
      final goals = goalsResult is NutritionGoalsSuccess<NutritionGoals?>
          ? goalsResult.value
          : null;
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _dateSelector(context),
          if (snapshot.connectionState != ConnectionState.done)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (meals is MealRepositoryFailure<List<MealEntry>>)
              _errorCard(
                'Meal data is unavailable',
                'The dashboard could not load meals for this date.',
                _refresh,
              ),
            if (goalsResult is NutritionGoalsFailure<NutritionGoals?>)
              _errorCard(
                'Daily goals could not be loaded',
                'Consumed totals are still shown. Retry to load your saved targets.',
                _refresh,
              ),
            if (meals is MealRepositoryFailure<List<MealEntry>>)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'Daily totals and meal breakdown are unavailable until meal data loads.',
                  ),
                ),
              )
            else ...[
              _sectionTitle(
                context,
                'Daily calories',
                Icons.local_fire_department,
              ),
              _ProgressCard(
                title: 'Calories',
                consumed: summary.caloriesKcal,
                target: goals?.dailyCaloriesKcal,
                unit: 'kcal',
                color: Theme.of(context).colorScheme.primary,
              ),
              _sectionTitle(context, 'Macronutrients', Icons.pie_chart_outline),
              _ProgressCard(
                title: 'Protein',
                consumed: summary.proteinG,
                target: goals?.dailyProteinG,
                unit: 'g',
                color: Theme.of(context).colorScheme.tertiary,
              ),
              _ProgressCard(
                title: 'Carbohydrates',
                consumed: summary.carbohydratesG,
                target: goals?.dailyCarbohydratesG,
                unit: 'g',
                color: Theme.of(context).colorScheme.secondary,
              ),
              _ProgressCard(
                title: 'Fat',
                consumed: summary.fatG,
                target: goals?.dailyFatG,
                unit: 'g',
                color: Theme.of(context).colorScheme.error,
              ),
              OutlinedButton.icon(
                onPressed: _editGoals,
                icon: const Icon(Icons.tune),
                label: Text(
                  goals == null ? 'Set daily goals' : 'Edit daily goals',
                ),
              ),
              const SizedBox(height: 8),
              _sectionTitle(
                context,
                'Meals · ${summary.entryCount} entries',
                Icons.restaurant,
              ),
              for (final type in MealType.values)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.restaurant_menu),
                    title: Text(type.label),
                    subtitle: Text(
                      '${summary.mealCounts[type]} ${summary.mealCounts[type] == 1 ? 'entry' : 'entries'}',
                    ),
                    trailing: Text(
                      '${summary.mealCalories[type]!.toStringAsFixed(0)} kcal',
                    ),
                    onTap: widget.onViewMeals,
                  ),
                ),
              FilledButton.tonalIcon(
                onPressed: widget.onViewMeals,
                icon: const Icon(Icons.add),
                label: const Text('View meals and log food'),
              ),
            ],
          ],
        ],
      );
    },
  );

  Widget _dateSelector(BuildContext context) {
    final today = _today();
    final isToday =
        _date.year == today.year &&
        _date.month == today.month &&
        _date.day == today.day;
    final earliest = _date.year <= 1900 && _date.month == 1 && _date.day == 1;
    final label = isToday
        ? 'Today'
        : '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous day',
          onPressed: earliest
              ? null
              : () => _setDate(_date.subtract(const Duration(days: 1))),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: TextButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_month),
            label: Text(label, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        IconButton(
          tooltip: 'Next day',
          onPressed: isToday
              ? null
              : () => _setDate(_date.add(const Duration(days: 1))),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.title,
    required this.consumed,
    required this.target,
    required this.unit,
    required this.color,
  });
  final String title;
  final double consumed;
  final double? target;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final progress = NutritionProgress(consumed: consumed, target: target);
    final digits = unit == 'kcal' ? 0 : 1;
    final amount = consumed.toStringAsFixed(digits);
    final targetAmount = target?.toStringAsFixed(digits);
    final secondary = target == null
        ? 'Goal not set'
        : '${progress.remaining!.toStringAsFixed(digits)} $unit remaining · ${progress.percentage!.toStringAsFixed(0)}%'
              '${progress.isOverTarget
                  ? ' · Over target'
                  : progress.isComplete
                  ? ' · Goal reached'
                  : ''}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  target == null
                      ? '$amount $unit'
                      : '$amount / $targetAmount $unit',
                ),
              ],
            ),
            const SizedBox(height: 8),
            Semantics(
              label: target == null
                  ? '$title consumed $amount $unit. Goal not set.'
                  : '$title $amount of $targetAmount $unit, ${progress.percentage!.toStringAsFixed(0)} percent.',
              child: LinearProgressIndicator(
                value: progress.visualProgress,
                color: color,
                minHeight: 8,
              ),
            ),
            const SizedBox(height: 6),
            Text(secondary, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

Widget _sectionTitle(BuildContext context, String title, IconData icon) =>
    Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 4),
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ],
      ),
    );

Widget _errorCard(String title, String message, VoidCallback retry) => Card(
  child: ListTile(
    leading: const Icon(Icons.cloud_off),
    title: Text(title),
    subtitle: Text(message),
    trailing: IconButton(
      tooltip: 'Retry loading nutrition data',
      onPressed: retry,
      icon: const Icon(Icons.refresh),
    ),
  ),
);
