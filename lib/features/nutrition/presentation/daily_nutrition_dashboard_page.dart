import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/feature_surface.dart';
import '../../../shared/widgets/section_header.dart';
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
  NutritionGoalsResult<NutritionGoals?>? _lastGoalsResult;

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
    if (oldWidget.goalsRepository != widget.goalsRepository) {
      _lastGoalsResult = null;
    }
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
    final goalsResult = results[1] as NutritionGoalsResult<NutritionGoals?>;
    _lastGoalsResult = goalsResult;
    return _NutritionDashboardData(
      results[0] as MealRepositoryResult<List<MealEntry>>,
      goalsResult,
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
      final isLoading = snapshot.connectionState != ConnectionState.done;
      final data = snapshot.data;
      final meals = data?.meals;
      final goalsResult = data?.goals;
      final effectiveGoalsResult = isLoading
          ? _lastGoalsResult
          : (goalsResult ?? _lastGoalsResult);
      final entries = meals is MealRepositorySuccess<List<MealEntry>>
          ? meals.value
          : const <MealEntry>[];
      final summary = DailyNutritionSummary.calculate(_date, entries);
      final goals = goalsResult is NutritionGoalsSuccess<NutritionGoals?>
          ? goalsResult.value
          : null;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final today = _today();
      final isToday =
          _date.year == today.year &&
          _date.month == today.month &&
          _date.day == today.day;
      final isEarliest =
          _date.year <= 1900 && _date.month == 1 && _date.day == 1;
      final goalsActionLabel = switch (effectiveGoalsResult) {
        null => 'Daily goals',
        NutritionGoalsFailure<NutritionGoals?>() => 'Manage daily goals',
        NutritionGoalsSuccess<NutritionGoals?>(:final value) =>
          value == null ? 'Set daily goals' : 'Edit daily goals',
      };

      return ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        children: [
          _constrainDashboardWidth(
            _DailyNutritionDateCard(
              date: _date,
              isToday: isToday,
              isEarliest: isEarliest,
              goalsActionLabel: goalsActionLabel,
              onPreviousDay: () =>
                  _setDate(_date.subtract(const Duration(days: 1))),
              onNextDay: () => _setDate(_date.add(const Duration(days: 1))),
              onPickDate: _pickDate,
              onEditGoals: _editGoals,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (isLoading)
            _constrainDashboardWidth(
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: AppSpacing.md),
                      Text('Loading daily nutrition…'),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            if (meals is MealRepositoryFailure<List<MealEntry>>) ...[
              _constrainDashboardWidth(
                _errorCard(
                  'Meal data is unavailable',
                  'The dashboard could not load meals for this date.',
                  _refresh,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (goalsResult is NutritionGoalsFailure<NutritionGoals?>) ...[
              _constrainDashboardWidth(
                _errorCard(
                  'Daily goals could not be loaded',
                  'Consumed totals are still shown. Retry to load your saved targets.',
                  _refresh,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            if (meals is MealRepositoryFailure<List<MealEntry>>)
              _constrainDashboardWidth(
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(AppSpacing.card),
                    child: Text(
                      'Daily totals and meal breakdown are unavailable until meal data loads.',
                    ),
                  ),
                ),
              )
            else ...[
              _constrainDashboardWidth(
                SectionHeader(
                  title: 'Daily energy',
                  subtitle: 'Your logged intake compared with your daily goal.',
                  leading: const FitTrackIcon(
                    icon: Icons.local_fire_department_outlined,
                    role: AppIconRole.nutrition,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              _constrainDashboardWidth(
                _CaloriesProgressCard(
                  consumed: summary.caloriesKcal,
                  target: goals?.dailyCaloriesKcal,
                  targetAvailable:
                      goalsResult is NutritionGoalsSuccess<NutritionGoals?>,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              _constrainDashboardWidth(
                SectionHeader(
                  title: 'Macronutrients',
                  subtitle:
                      'Daily intake and configured targets, shown separately.',
                  leading: const FitTrackIcon(
                    icon: Icons.donut_large_outlined,
                    role: AppIconRole.progress,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              _constrainDashboardWidth(
                _MacroSummaryCard(
                  values: [
                    _MacroValue(
                      title: 'Protein',
                      icon: Icons.bolt_outlined,
                      consumed: summary.proteinG,
                      target: goals?.dailyProteinG,
                      targetAvailable:
                          goalsResult is NutritionGoalsSuccess<NutritionGoals?>,
                      color: isDark ? AppColors.darkPrimary : AppColors.primary,
                    ),
                    _MacroValue(
                      title: 'Carbohydrates',
                      icon: Icons.grain_outlined,
                      consumed: summary.carbohydratesG,
                      target: goals?.dailyCarbohydratesG,
                      targetAvailable:
                          goalsResult is NutritionGoalsSuccess<NutritionGoals?>,
                      color: isDark
                          ? AppColors.darkSecondary
                          : AppColors.deepViolet,
                    ),
                    _MacroValue(
                      title: 'Fat',
                      icon: Icons.water_drop_outlined,
                      consumed: summary.fatG,
                      target: goals?.dailyFatG,
                      targetAvailable:
                          goalsResult is NutritionGoalsSuccess<NutritionGoals?>,
                      color: isDark ? AppColors.coral : AppColors.deepCoral,
                    ),
                  ],
                ),
              ),
              if (summary.entryCount == 0) ...[
                const SizedBox(height: AppSpacing.md),
                _constrainDashboardWidth(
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
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              _constrainDashboardWidth(
                SectionHeader(
                  title: 'Meal breakdown',
                  subtitle: '${summary.entryCount} entries across your day',
                  leading: const FitTrackIcon(
                    icon: Icons.restaurant_outlined,
                    role: AppIconRole.nutrition,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              _constrainDashboardWidth(
                _MealBreakdownCard(
                  counts: summary.mealCounts,
                  calories: summary.mealCalories,
                  onTap: widget.onViewMeals,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _constrainDashboardWidth(
                FilledButton.tonalIcon(
                  onPressed: widget.onViewMeals,
                  icon: const Icon(Icons.add),
                  label: const Text('View meals and log food'),
                ),
              ),
            ],
          ],
        ],
      );
    },
  );
}

class _DailyNutritionDateCard extends StatelessWidget {
  const _DailyNutritionDateCard({
    required this.date,
    required this.isToday,
    required this.isEarliest,
    required this.goalsActionLabel,
    required this.onPreviousDay,
    required this.onNextDay,
    required this.onPickDate,
    required this.onEditGoals,
  });

  final DateTime date;
  final bool isToday;
  final bool isEarliest;
  final String goalsActionLabel;
  final VoidCallback onPreviousDay;
  final VoidCallback onNextDay;
  final VoidCallback onPickDate;
  final VoidCallback onEditGoals;

  static double _measureWidth(
    String text,
    TextStyle style,
    TextDirection textDirection,
    TextScaler textScaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final formattedDate = MaterialLocalizations.of(context)
        .formatMediumDate(date);
    final primaryLabel = isToday ? 'Today' : formattedDate;
    final subtitleLabel = isToday ? formattedDate : 'Selected date';
    final titleStyle =
        theme.textTheme.titleLarge ??
        const TextStyle(fontSize: 20, fontWeight: FontWeight.w700);
    final subtitleStyle =
        (isToday ? theme.textTheme.bodyMedium : theme.textTheme.bodySmall)
            ?.copyWith(color: colors.onSurfaceVariant) ??
        TextStyle(fontSize: 14, color: colors.onSurfaceVariant);
    final buttonLabelStyle =
        theme.textTheme.labelLarge ??
        const TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

    final dateSummary = Column(
      key: const Key('daily_nutrition_date_summary'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(primaryLabel, style: titleStyle),
        const SizedBox(height: AppSpacing.xs),
        Text(
          subtitleLabel,
          key: const Key('daily_nutrition_date_subtitle'),
          style: subtitleStyle,
        ),
      ],
    );

    final goalAction = OutlinedButton.icon(
      key: const Key('daily_nutrition_goals_action'),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.onSurface,
        side: BorderSide(color: colors.outlineVariant),
        minimumSize: const Size(AppSizes.minimumTapTarget, 40),
        padding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: AppSpacing.sm,
        ),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
      ),
      onPressed: onEditGoals,
      icon: const Icon(Icons.tune, size: 18),
      label: Text(goalsActionLabel),
    );

    final previousButton = IconButton(
      key: const Key('daily_nutrition_previous_day'),
      tooltip: 'Previous day',
      onPressed: isEarliest ? null : onPreviousDay,
      icon: const Icon(Icons.chevron_left),
    );

    final nextButton = IconButton(
      key: const Key('daily_nutrition_next_day'),
      tooltip: 'Next day',
      onPressed: isToday ? null : onNextDay,
      icon: const Icon(Icons.chevron_right),
    );

    final chooseDateButton = TextButton.icon(
      key: const Key('daily_nutrition_choose_date'),
      style: TextButton.styleFrom(
        foregroundColor: colors.primary,
        minimumSize: const Size(
          AppSizes.minimumTapTarget,
          AppSizes.minimumTapTarget,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
      ),
      onPressed: onPickDate,
      icon: const Icon(Icons.calendar_month_outlined, size: 18),
      label: const Text('Choose date', textAlign: TextAlign.center),
    );

    final dateWidth = math.max(
      _measureWidth(primaryLabel, titleStyle, textDirection, textScaler),
      _measureWidth(subtitleLabel, subtitleStyle, textDirection, textScaler),
    );
    final estimatedGoalButtonWidth = math.max(
      _measureWidth(
            goalsActionLabel,
            buttonLabelStyle,
            textDirection,
            textScaler,
          ) +
          18 +
          AppSpacing.sm +
          24 +
          8,
      AppSizes.minimumTapTarget,
    );
    final estimatedChooseButtonWidth = math.max(
      _measureWidth(
            'Choose date',
            buttonLabelStyle,
            textDirection,
            textScaler,
          ) +
          18 +
          AppSpacing.sm +
          AppSpacing.sm * 2 +
          8,
      AppSizes.minimumTapTarget,
    );

    return Card(
      key: const Key('daily_nutrition_date_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final fitsInline =
                    textScaler.scale(1) < 1.6 &&
                    dateWidth + AppSpacing.md + estimatedGoalButtonWidth <=
                        constraints.maxWidth;
                if (fitsInline) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: dateSummary),
                      const SizedBox(width: AppSpacing.md),
                      goalAction,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    dateSummary,
                    const SizedBox(height: AppSpacing.sm),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: goalAction,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Divider(
              height: 1,
              thickness: 1,
              color: colors.outlineVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              key: const Key('daily_nutrition_date_controls'),
              decoration: BoxDecoration(
                color: theme.brightness == Brightness.dark
                    ? colors.surfaceContainer
                    : colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final minInlineWidth =
                        AppSizes.iconButton * 2 +
                        AppSpacing.xs * 2 +
                        estimatedChooseButtonWidth;
                    if (minInlineWidth <= constraints.maxWidth) {
                      return Row(
                        children: [
                          previousButton,
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(child: Center(child: chooseDateButton)),
                          const SizedBox(width: AppSpacing.xs),
                          nextButton,
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(child: chooseDateButton),
                        const SizedBox(height: AppSpacing.xs),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [previousButton, nextButton],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CaloriesProgressCard extends StatelessWidget {
  const _CaloriesProgressCard({
    required this.consumed,
    required this.target,
    required this.targetAvailable,
  });
  final double consumed;
  final double? target;
  final bool targetAvailable;

  @override
  Widget build(BuildContext context) {
    final progress = NutritionProgress(consumed: consumed, target: target);
    final amount = consumed.toStringAsFixed(0);
    final targetAmount = target?.toStringAsFixed(0);
    final targetLabel = !targetAvailable
        ? 'Daily goal unavailable'
        : target == null
        ? 'No daily goal set'
        : '$targetAmount kcal daily goal';
    final status = !targetAvailable
        ? 'Goal information could not be loaded'
        : target == null
        ? 'Set a daily goal to see your remaining calories.'
        : progress.isOverTarget
        ? '${(consumed - target!).toStringAsFixed(0)} kcal over goal'
        : progress.isComplete
        ? 'Daily goal reached'
        : '${progress.remaining!.toStringAsFixed(0)} kcal remaining';
    final theme = Theme.of(context);
    return FeatureSurface(
      key: const ValueKey('nutrition_calorie_hero'),
      accentColor: theme.colorScheme.primary,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final title = Row(
                children: [
                  Icon(
                    Icons.local_fire_department_rounded,
                    color: theme.colorScheme.primary,
                    size: AppIconSizes.feature,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Calories consumed',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              );
              final badge = target != null && targetAvailable
                  ? _NutritionBadge(
                      label:
                          '${progress.percentage!.toStringAsFixed(0)}% of goal',
                      color: progress.isOverTarget
                          ? theme.colorScheme.tertiaryContainer
                          : theme.colorScheme.primaryContainer,
                      foreground: progress.isOverTarget
                          ? theme.colorScheme.onTertiaryContainer
                          : theme.colorScheme.onPrimaryContainer,
                    )
                  : null;
              if (badge == null) return title;
              if (constraints.maxWidth < 440) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    const SizedBox(height: AppSpacing.sm),
                    badge,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: AppSpacing.sm),
                  badge,
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final metric = Text.rich(
                TextSpan(
                  style: AppTypography.metricLarge(theme.brightness),
                  children: [
                    TextSpan(text: amount),
                    TextSpan(
                      text: target != null && targetAvailable
                          ? ' / $targetAmount kcal'
                          : ' kcal',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                key: const ValueKey('nutrition_calories_value'),
              );
              final goalStatus = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(targetLabel, style: theme.textTheme.labelLarge),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    status,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              );
              final stackMetricAndStatus =
                  constraints.maxWidth < 520 ||
                  MediaQuery.textScalerOf(context).scale(1) >= 1.4;
              if (stackMetricAndStatus) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    metric,
                    const SizedBox(height: AppSpacing.sm),
                    goalStatus,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: metric),
                  const SizedBox(width: AppSpacing.md),
                  Flexible(child: goalStatus),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
          if (!targetAvailable || target == null)
            Container(
              height: 10,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
            )
          else
            Semantics(
              label:
                  'Calories consumed $amount of $targetAmount kilocalories, ${progress.percentage!.toStringAsFixed(0)} percent${progress.isOverTarget ? ', over target' : ''}.',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.pill),
                child: LinearProgressIndicator(
                  value: progress.visualProgress,
                  minHeight: 10,
                  color: progress.isOverTarget
                      ? (theme.brightness == Brightness.dark
                            ? theme.colorScheme.tertiary
                            : AppColors.deepCoral)
                      : theme.colorScheme.primary,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MacroValue {
  const _MacroValue({
    required this.title,
    required this.icon,
    required this.consumed,
    required this.target,
    required this.targetAvailable,
    required this.color,
  });
  final String title;
  final IconData icon;
  final double consumed;
  final double? target;
  final bool targetAvailable;
  final Color color;
}

class _MacroSummaryCard extends StatelessWidget {
  const _MacroSummaryCard({required this.values});
  final List<_MacroValue> values;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = AppSpacing.sm;
        final columns = constraints.maxWidth >= 760
            ? 3
            : constraints.maxWidth >= 500
            ? 2
            : 1;
        final width = columns == 1
            ? constraints.maxWidth
            : (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final value in values)
              SizedBox(
                width: width,
                child: _MacroTile(value: value),
              ),
          ],
        );
      },
    );
  }
}

class _MacroTile extends StatelessWidget {
  const _MacroTile({required this.value});
  final _MacroValue value;

  @override
  Widget build(BuildContext context) {
    final progress = NutritionProgress(
      consumed: value.consumed,
      target: value.target,
    );
    final consumed = value.consumed.toStringAsFixed(1);
    final target = value.target?.toStringAsFixed(1);
    final theme = Theme.of(context);
    final hasTarget = value.targetAvailable && value.target != null;
    final status = !value.targetAvailable
        ? 'Target unavailable'
        : value.target == null
        ? 'Target not set'
        : progress.isOverTarget
        ? '${(value.consumed - value.target!).toStringAsFixed(1)} g over target'
        : '${progress.remaining!.toStringAsFixed(1)} g remaining';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 4, child: ColoredBox(color: value.color)),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: AppSizes.compactIconWell,
                      height: AppSizes.compactIconWell,
                      decoration: BoxDecoration(
                        color: value.color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Icon(value.icon, color: value.color),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        value.title,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text('Consumed', style: theme.textTheme.labelMedium),
                const SizedBox(height: AppSpacing.xs),
                Text.rich(
                  TextSpan(
                    style: theme.textTheme.bodyLarge,
                    children: [
                      TextSpan(
                        text: consumed,
                        style: AppTypography.metricMedium(theme.brightness),
                      ),
                      TextSpan(
                        text: hasTarget ? ' / $target g' : ' g',
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  label: !value.targetAvailable
                      ? '${value.title} consumed $consumed grams. Target unavailable.'
                      : hasTarget
                      ? '${value.title} $consumed of $target grams. ${progress.percentage!.toStringAsFixed(0)} percent.'
                      : '${value.title} consumed $consumed grams. Target not set.',
                  child: hasTarget
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          child: LinearProgressIndicator(
                            value: progress.visualProgress,
                            color: value.color,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
                            minHeight: 8,
                          ),
                        )
                      : Container(
                          height: 8,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                        ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(status, style: theme.textTheme.bodySmall),
                if (hasTarget) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Daily target: $target g',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NutritionBadge extends StatelessWidget {
  const _NutritionBadge({
    required this.label,
    required this.color,
    required this.foreground,
  });

  final String label;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: AppSpacing.xs,
    ),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(AppRadii.pill),
    ),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: foreground),
    ),
  );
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

Widget _constrainDashboardWidth(Widget child) => Center(
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: AppSizes.pageContentWide),
    child: SizedBox(width: double.infinity, child: child),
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
