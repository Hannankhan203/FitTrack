import 'package:flutter/material.dart';

import '../../../core/theme/app_typography.dart';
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
          _dateAndGoalsCard(context, goals),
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
                'Daily energy',
                Icons.local_fire_department,
              ),
              _CaloriesProgressCard(
                title: 'Calories',
                consumed: summary.caloriesKcal,
                target: goals?.dailyCaloriesKcal,
                unit: 'kcal',
                color: Theme.of(context).colorScheme.primary,
              ),
              _sectionTitle(
                context,
                'Macros',
                Icons.pie_chart_outline,
                subtitle: 'Consumed · daily target · remaining',
              ),
              _MacroSummaryCard(
                values: [
                  _MacroValue(
                    title: 'Protein',
                    consumed: summary.proteinG,
                    target: goals?.dailyProteinG,
                    color: Theme.of(context).colorScheme.tertiary,
                  ),
                  _MacroValue(
                    title: 'Carbohydrates',
                    consumed: summary.carbohydratesG,
                    target: goals?.dailyCarbohydratesG,
                    color: Theme.of(context).colorScheme.secondary,
                  ),
                  _MacroValue(
                    title: 'Fat',
                    consumed: summary.fatG,
                    target: goals?.dailyFatG,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ],
              ),
              if (summary.entryCount == 0)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.restaurant_outlined),
                    title: const Text('No meals logged for this date'),
                    subtitle: const Text(
                      'Daily totals are zero for the selected date. Add a meal whenever you are ready.',
                    ),
                    trailing: IconButton(
                      tooltip: 'Open meals to log food',
                      onPressed: widget.onViewMeals,
                      icon: const Icon(Icons.add),
                    ),
                  ),
                ),
              _sectionTitle(
                context,
                'Meal breakdown',
                Icons.restaurant,
                subtitle: '${summary.entryCount} entries total',
              ),
              _MealBreakdownCard(
                counts: summary.mealCounts,
                calories: summary.mealCalories,
                onTap: widget.onViewMeals,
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

  Widget _dateAndGoalsCard(BuildContext context, NutritionGoals? goals) {
    final today = _today();
    final isToday =
        _date.year == today.year &&
        _date.month == today.month &&
        _date.day == today.day;
    final earliest = _date.year <= 1900 && _date.month == 1 && _date.day == 1;
    final label = isToday
        ? 'Today'
        : MaterialLocalizations.of(context).formatMediumDate(_date);
    final colors = Theme.of(context).colorScheme;
    final goalAction = OutlinedButton.icon(
      onPressed: _editGoals,
      icon: const Icon(Icons.tune),
      label: Text(goals == null ? 'Set daily goals' : 'Edit daily goals'),
    );
    return Card(
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final heading = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Daily nutrition',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(label, style: Theme.of(context).textTheme.titleMedium),
                  ],
                );
                if (constraints.maxWidth < 460) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      heading,
                      const SizedBox(height: 6),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: goalAction,
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: heading),
                    goalAction,
                  ],
                );
              },
            ),
            const SizedBox(height: 4),
            LayoutBuilder(
              builder: (context, constraints) {
                final previous = IconButton(
                  tooltip: 'Previous day',
                  onPressed: earliest
                      ? null
                      : () => _setDate(_date.subtract(const Duration(days: 1))),
                  icon: const Icon(Icons.chevron_left),
                );
                final next = IconButton(
                  tooltip: 'Next day',
                  onPressed: isToday
                      ? null
                      : () => _setDate(_date.add(const Duration(days: 1))),
                  icon: const Icon(Icons.chevron_right),
                );
                if (constraints.maxWidth < 360) {
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      previous,
                      IconButton(
                        tooltip: 'Choose date',
                        onPressed: _pickDate,
                        icon: const Icon(Icons.calendar_month),
                      ),
                      next,
                    ],
                  );
                }
                return Row(
                  children: [
                    previous,
                    Expanded(
                      child: TextButton.icon(
                        onPressed: _pickDate,
                        icon: const Icon(Icons.calendar_month),
                        label: const Text('Choose date'),
                      ),
                    ),
                    next,
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _CaloriesProgressCard extends StatelessWidget {
  const _CaloriesProgressCard({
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
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final label = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      'Consumed today',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                );
                final amountText = Text.rich(
                  TextSpan(
                    style: Theme.of(context).textTheme.titleLarge,
                    children: [
                      TextSpan(text: amount),
                      TextSpan(
                        text: target == null
                            ? ' $unit'
                            : ' / $targetAmount $unit',
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                );
                if (constraints.maxWidth < 360) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [label, const SizedBox(height: 8), amountText],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: label),
                    amountText,
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            Semantics(
              label: target == null
                  ? '$title consumed $amount $unit. Goal not set.'
                  : '$title $amount of $targetAmount $unit, ${progress.percentage!.toStringAsFixed(0)} percent.',
              child: LinearProgressIndicator(
                value: progress.visualProgress,
                color: color,
                minHeight: 12,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _ValuePill(
                  label: target == null ? 'Daily goal' : 'Daily goal',
                  value: targetAmount == null
                      ? 'Not set'
                      : '$targetAmount $unit',
                ),
                _ValuePill(
                  label: target == null
                      ? 'Progress'
                      : (progress.isOverTarget ? 'Over goal' : 'Remaining'),
                  value: target == null
                      ? 'Add a goal to track progress'
                      : (progress.isOverTarget
                            ? '${(consumed - target!).toStringAsFixed(digits)} $unit'
                            : '${progress.remaining!.toStringAsFixed(digits)} $unit'),
                ),
                if (target != null)
                  _ValuePill(
                    label: 'Complete',
                    value: '${progress.percentage!.toStringAsFixed(0)}%',
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(secondary, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _MacroValue {
  const _MacroValue({
    required this.title,
    required this.consumed,
    required this.target,
    required this.color,
  });
  final String title;
  final double consumed;
  final double? target;
  final Color color;
}

class _MacroSummaryCard extends StatelessWidget {
  const _MacroSummaryCard({required this.values});
  final List<_MacroValue> values;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          for (var index = 0; index < values.length; index++) ...[
            if (index > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            _MacroRow(value: values[index]),
          ],
        ],
      ),
    );
  }
}

class _MacroRow extends StatelessWidget {
  const _MacroRow({required this.value});
  final _MacroValue value;

  @override
  Widget build(BuildContext context) {
    final progress = NutritionProgress(
      consumed: value.consumed,
      target: value.target,
    );
    final consumed = value.consumed.toStringAsFixed(1);
    final target = value.target?.toStringAsFixed(1);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: value.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value.title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              style: Theme.of(context).textTheme.bodyLarge,
              children: [
                TextSpan(
                  text: consumed,
                  style: AppTypography.metricCompact(
                    Theme.of(context).brightness,
                  ),
                ),
                TextSpan(
                  text: target == null ? ' g consumed' : ' / $target g',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Semantics(
            label: value.target == null
                ? '${value.title} consumed $consumed grams. Goal not set.'
                : '${value.title} $consumed of $target grams. ${progress.percentage!.toStringAsFixed(0)} percent.',
            child: LinearProgressIndicator(
              value: progress.visualProgress,
              color: value.color,
              minHeight: 7,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value.target == null
                ? 'Goal not set'
                : progress.isOverTarget
                ? '${(value.consumed - value.target!).toStringAsFixed(1)} g over target'
                : '${progress.remaining!.toStringAsFixed(1)} g remaining',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _MealBreakdownCard extends StatelessWidget {
  const _MealBreakdownCard({
    required this.counts,
    required this.calories,
    required this.onTap,
  });
  final Map<MealType, int> counts;
  final Map<MealType, double> calories;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          for (var index = 0; index < MealType.values.length; index++) ...[
            if (index > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            ListTile(
              leading: const Icon(Icons.restaurant_menu),
              title: Text(MealType.values[index].label),
              subtitle: Text(
                '${counts[MealType.values[index]]} ${counts[MealType.values[index]] == 1 ? 'entry' : 'entries'}',
              ),
              trailing: Text(
                '${calories[MealType.values[index]]!.toStringAsFixed(0)} kcal',
              ),
              onTap: onTap,
            ),
          ],
        ],
      ),
    );
  }
}

class _ValuePill extends StatelessWidget {
  const _ValuePill({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label  ',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _sectionTitle(
  BuildContext context,
  String title,
  IconData icon, {
  String? subtitle,
}) => Padding(
  padding: const EdgeInsets.fromLTRB(0, 16, 0, 4),
  child: Row(
    children: [
      Icon(icon),
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (subtitle != null)
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          ],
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
