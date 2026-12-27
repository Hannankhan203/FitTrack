import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../steps/domain/daily_steps_values.dart';
import '../domain/meal_entry.dart';
import '../domain/meal_repository.dart';
import '../domain/food_item.dart';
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
    this.onMealsChanged,
    this.sectionSwitcher,
    this.pageHeading,
    this.visible = true,
    this.clock,
  });
  final int refreshVersion;
  final MealRepository? repository;
  final FoodRepository? foodRepository;
  final DateTime? date;
  final ValueChanged<DateTime>? onDateChanged;
  final VoidCallback? onMealsChanged;
  final Widget? sectionSwitcher;
  final Widget? pageHeading;
  final bool visible;
  final DateTime Function()? clock;
  @override
  State<DailyMealsPage> createState() => _DailyMealsPageState();
}

class _DailyMealsPageState extends State<DailyMealsPage> {
  static final DateTime _earliestDate = DateTime.utc(1900);

  late DateTime _localDate = _today();
  DateTime get _date => stepsCalendarDate(widget.date ?? _localDate);
  late Future<MealRepositoryResult<List<MealEntry>>> _entries;
  bool _editing = false;
  final Set<String> _deletingEntryIds = {};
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void didUpdateWidget(DailyMealsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldDate = oldWidget.date == null
        ? null
        : stepsCalendarDate(oldWidget.date!);
    final newDate = widget.date == null
        ? null
        : stepsCalendarDate(widget.date!);
    final dateChanged = oldDate != newDate;
    final repositoryChanged = oldWidget.repository != widget.repository;
    final refreshChanged = oldWidget.refreshVersion != widget.refreshVersion;
    if (dateChanged || repositoryChanged || refreshChanged) {
      _entries = _loadFor(_date);
    }
  }

  DateTime _today() => stepsCalendarDate((widget.clock ?? DateTime.now)());

  void _refresh() {
    final future = _loadFor(_date);
    setState(() {
      _entries = future;
    });
  }

  Future<MealRepositoryResult<List<MealEntry>>> _loadFor(DateTime date) async {
    final repo = _repository;
    if (repo == null) {
      return const MealRepositoryFailure<List<MealEntry>>(
        MealRepositoryFailureKind.unavailable,
      );
    }
    try {
      return await repo.listForDate(date);
    } on Object {
      return const MealRepositoryFailure<List<MealEntry>>(
        MealRepositoryFailureKind.unexpected,
      );
    }
  }

  Future<void> _chooseDate() async {
    final today = _today();
    final initialCarrier = _date.isBefore(_earliestDate)
        ? _earliestDate
        : (_date.isAfter(today) ? today : _date);
    final selected = await showDatePicker(
      context: context,
      initialDate: localCalendarDate(initialCarrier),
      firstDate: localCalendarDate(_earliestDate),
      lastDate: localCalendarDate(today),
    );
    if (selected == null || !mounted) return;
    final next = stepsCalendarDate(selected);
    if (next.isBefore(_earliestDate) || next.isAfter(today)) return;
    if (widget.date == null) {
      setState(() {
        _localDate = next;
        _entries = _loadFor(next);
      });
    } else if (widget.onDateChanged == null) {
      _refresh();
    }
    widget.onDateChanged?.call(next);
  }

  Future<void> _add(MealType mealType) async {
    final repo = _repository;
    if (repo == null) return;
    final saved = await Navigator.of(context).push<MealEntry>(
      MaterialPageRoute(
        builder: (_) => MealEntryFormPage(
          date: _date,
          repository: _foods,
          mealRepository: repo,
          initialMealType: mealType,
        ),
      ),
    );
    if (!mounted) return;
    _refresh();
    if (saved != null) {
      widget.onMealsChanged?.call();
    }
  }

  Future<void> _edit(MealEntry entry) async {
    if (_editing) return;
    _editing = true;
    FoodItem? existingFood;
    try {
      try {
        existingFood = await _foods.getById(entry.foodId);
      } on Object {
        existingFood = null;
      }
      if (!mounted) return;
      final saved = await Navigator.of(context).push<MealEntry>(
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
      if (!mounted) return;
      _refresh();
      if (saved != null) {
        widget.onMealsChanged?.call();
      }
    } finally {
      _editing = false;
    }
  }

  Future<void> _delete(MealEntry entry) async {
    if (_deletingEntryIds.contains(entry.id)) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Delete meal entry?'),
          content: Text(
            'Remove ${entry.foodName} from ${entry.mealType.label}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirm != true || !mounted || _deletingEntryIds.contains(entry.id)) {
      return;
    }
    final repo = _repository;
    if (repo == null) return;
    _deletingEntryIds.add(entry.id);
    MealRepositoryResult<void> result;
    try {
      result = await repo.delete(entry.id, expectedUpdatedAt: entry.updatedAt);
    } on Object {
      result = const MealRepositoryFailure(
        MealRepositoryFailureKind.unexpected,
      );
    } finally {
      _deletingEntryIds.remove(entry.id);
    }
    if (!mounted) return;
    if (result is MealRepositorySuccess<void>) {
      _refresh();
      widget.onMealsChanged?.call();
      if (Scaffold.maybeOf(context) != null) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(const SnackBar(content: Text('Meal entry deleted.')));
      }
    } else if (Scaffold.maybeOf(context) != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Meal could not be deleted. Refresh and try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = _today();
    final isToday =
        _date.year == today.year &&
        _date.month == today.month &&
        _date.day == today.day;
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = constraints.maxWidth < 600
            ? AppSpacing.md
            : AppSpacing.lg;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            widget.sectionSwitcher == null ? AppSpacing.sm : AppSpacing.md,
            horizontalPadding,
            AppSpacing.lg,
          ),
          children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.pageContentWide,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.sectionSwitcher != null) ...[
                  widget.sectionSwitcher!,
                  const SizedBox(height: AppSpacing.md),
                ],
                if (widget.pageHeading != null) ...[
                  widget.pageHeading!,
                  const SizedBox(height: AppSpacing.md),
                ],
                _MealsDateCard(
                  date: _date,
                  isToday: isToday,
                  onChooseDate: _chooseDate,
                ),
                const SizedBox(height: AppSpacing.md),
                FutureBuilder<MealRepositoryResult<List<MealEntry>>>(
                  future: _entries,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                        child: Center(
                          child: AppLoadingIndicator(
                            message: 'Loading meals…',
                            presentation: LoadingPresentation.section,
                          ),
                        ),
                      );
                    }
                    if (_repository == null ||
                        !snapshot.hasData ||
                        snapshot.data
                            is MealRepositoryFailure<List<MealEntry>>) {
                      return _MealsUnavailableCard(
                        title: 'Meals are unavailable',
                        message: 'Your saved entries are unchanged. Check your connection and retry.',
                        action: FilledButton.tonalIcon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Retry'),
                        ),
                      );
                    }
                    final entries =
                        (snapshot.data
                                as MealRepositorySuccess<List<MealEntry>>)
                            .value;
                    final totalCalories = entries.fold<double>(
                      0,
                      (total, entry) => total + entry.nutrition.caloriesKcal!,
                    );
                    final mealSectionHeading = entries.isEmpty
                        ? 'Choose a meal to start'
                        : 'Add food to a meal';
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (entries.isEmpty)
                          _EmptyDaySummaryCard(visible: widget.visible)
                        else
                          _PopulatedDaySummaryCard(
                            entryCount: entries.length,
                            totalCalories: totalCalories,
                            visible: widget.visible,
                          ),
                        const SizedBox(height: AppSpacing.lg),
                        Semantics(
                          container: true,
                          header: true,
                          label: mealSectionHeading,
                          child: ExcludeSemantics(
                            child: Text(
                              mealSectionHeading,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _MealQuickAddSection(onSelectMeal: _add),
                        const SizedBox(height: AppSpacing.lg),
                        for (
                          var index = 0;
                          index < MealType.values.length;
                          index++
                        ) ...[
                          if (index > 0) const SizedBox(height: AppSpacing.sm),
                          _MealGroupCard(
                            meal: MealType.values[index],
                            entries: entries
                                .where(
                                  (item) =>
                                      item.mealType == MealType.values[index],
                                )
                                .toList(),
                            onAdd: () => _add(MealType.values[index]),
                            onEdit: _edit,
                            onDelete: _delete,
                          ),
                        ],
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
      },
    );
  }
}

IconData _mealIcon(MealType meal) => switch (meal) {
  MealType.breakfast => Icons.wb_sunny_outlined,
  MealType.lunch => Icons.lunch_dining_outlined,
  MealType.dinner => Icons.dinner_dining_outlined,
  MealType.snacks => Icons.cookie_outlined,
};

class _MealGroupCard extends StatelessWidget {
  const _MealGroupCard({
    required this.meal,
    required this.entries,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });

  final MealType meal;
  final List<MealEntry> entries;
  final VoidCallback onAdd;
  final ValueChanged<MealEntry> onEdit;
  final ValueChanged<MealEntry> onDelete;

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
    final surfaces = theme.extension<AppSurfaceColors>();
    final hasExtensions =
        surfaces != null && theme.extension<AppSemanticColors>() != null;
    final nutritionAccent = hasExtensions
        ? AppIconStyle.colorFor(context, AppIconRole.nutrition)
        : (theme.brightness == Brightness.light
              ? AppColors.deepCoral
              : colors.tertiary);
    final isEmpty = entries.isEmpty;
    final calories = entries.fold<double>(
      0,
      (total, entry) => total + entry.nutrition.caloriesKcal!,
    );
    final groupCaloriesText = _formatKcal(calories);
    final summaryText = '${entries.length} · $groupCaloriesText';
    final groupSemanticLabel = isEmpty
        ? meal.label
        : '${meal.label}, ${entries.length} ${entries.length == 1 ? 'entry' : 'entries'}, $groupCaloriesText';
    final titleStyle =
        theme.textTheme.titleMedium ??
        AppTypography.textTheme(theme.brightness).titleMedium!;
    final summaryStyle = AppTypography.metricSmall(theme.brightness);
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);

    final mealIcon = hasExtensions
        ? FitTrackIcon(
            icon: _mealIcon(meal),
            role: AppIconRole.nutrition,
            size: AppIconSizes.navigation,
          )
        : Icon(
            _mealIcon(meal),
            color: nutritionAccent,
            size: AppIconSizes.navigation,
          );

    return AppCard(
      key: ValueKey('daily_meals_group_${meal.id}'),
      color: isEmpty ? (surfaces?.raised ?? colors.surfaceContainerLow) : null,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.md,
              isEmpty ? AppSpacing.sm : AppSpacing.md,
              AppSpacing.sm,
              isEmpty ? AppSpacing.xs : AppSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: isEmpty
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    container: true,
                    header: true,
                    label: groupSemanticLabel,
                    child: ExcludeSemantics(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final heading = Row(
                            children: [
                              mealIcon,
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(meal.label, style: titleStyle),
                              ),
                            ],
                          );
                          if (isEmpty) {
                            return heading;
                          }
                          final summary = Text(
                            summaryText,
                            style: summaryStyle,
                          );
                          final titleWidth = _measureWidth(
                            meal.label,
                            titleStyle,
                            textDirection,
                            textScaler,
                          );
                          final summaryWidth = _measureWidth(
                            summaryText,
                            summaryStyle,
                            textDirection,
                            textScaler,
                          );
                          final requiredInlineWidth =
                              AppIconSizes.navigation +
                              AppSpacing.sm +
                              titleWidth +
                              AppSpacing.sm +
                              summaryWidth;
                          if (requiredInlineWidth > constraints.maxWidth) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                heading,
                                const SizedBox(height: AppSpacing.xs),
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    start:
                                        AppIconSizes.navigation + AppSpacing.sm,
                                  ),
                                  child: summary,
                                ),
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(child: heading),
                              const SizedBox(width: AppSpacing.sm),
                              summary,
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                IconButton(
                  key: ValueKey('daily_meals_card_add_${meal.id}'),
                  onPressed: onAdd,
                  tooltip: 'Add food to ${meal.label}',
                  icon: Icon(
                    Icons.add,
                    size: AppIconSizes.standard,
                    semanticLabel: 'Add food to ${meal.label}',
                  ),
                ),
              ],
            ),
          ),
          if (isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: Text(
                'No foods logged for this meal.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          for (final entry in entries) ...[
            if (entries.first != entry)
              const Divider(
                height: 1,
                indent: AppSpacing.md,
                endIndent: AppSpacing.md,
              ),
            _MealEntryTile(
              entry: entry,
              onEdit: () => onEdit(entry),
              onDelete: () => onDelete(entry),
            ),
          ],
        ],
      ),
    );
  }
}

String _formatMealGrams(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
}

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
    final colors = theme.colorScheme;
    final actionStyle = TextButton.styleFrom(
      minimumSize: const Size(
        AppSizes.minimumTapTarget,
        AppSizes.minimumTapTarget,
      ),
      tapTargetSize: MaterialTapTargetSize.padded,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            entry.foodName,
            style: theme.textTheme.titleSmall,
            softWrap: true,
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${_formatMealGrams(entry.quantityGrams)} g consumed',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                _formatKcal(entry.nutrition.caloriesKcal!),
                style: AppTypography.metricSmall(theme.brightness)
                    .copyWith(color: colors.primary),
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
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              TextButton.icon(
                key: ValueKey('daily_meals_edit_${entry.id}'),
                style: actionStyle,
                onPressed: onEdit,
                icon: const ExcludeSemantics(
                  child: Icon(Icons.edit_outlined, size: AppIconSizes.standard),
                ),
                label: Semantics(
                  label: 'Edit ${entry.foodName}',
                  child: const ExcludeSemantics(child: Text('Edit')),
                ),
              ),
              TextButton.icon(
                key: ValueKey('daily_meals_delete_${entry.id}'),
                style: actionStyle,
                onPressed: onDelete,
                icon: ExcludeSemantics(
                  child: Icon(
                    Icons.delete_outline,
                    color: colors.error,
                    size: AppIconSizes.standard,
                  ),
                ),
                label: Semantics(
                  label: 'Delete ${entry.foodName}',
                  child: ExcludeSemantics(
                    child: Text(
                      'Delete',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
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
            child: Text(
              '$label · $text',
              style: theme.textTheme.labelSmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MealsDateCard extends StatelessWidget {
  const _MealsDateCard({
    required this.date,
    required this.isToday,
    required this.onChooseDate,
  });

  final DateTime date;
  final bool isToday;
  final VoidCallback onChooseDate;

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
    final fallbackTextTheme = AppTypography.textTheme(theme.brightness);
    final titleStyle =
        theme.textTheme.titleLarge ?? fallbackTextTheme.titleLarge!;
    final subtitleStyle =
        (isToday ? theme.textTheme.bodyMedium : theme.textTheme.bodySmall)
            ?.copyWith(color: colors.onSurfaceVariant) ??
        fallbackTextTheme.bodyMedium!.copyWith(color: colors.onSurfaceVariant);
    final buttonLabelStyle =
        theme.textTheme.labelLarge ?? fallbackTextTheme.labelLarge!;

    final dateSummary = Column(
      key: const Key('daily_meals_date_summary'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          header: true,
          label: primaryLabel,
          child: ExcludeSemantics(child: Text(primaryLabel, style: titleStyle)),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          subtitleLabel,
          key: const Key('daily_meals_date_subtitle'),
          style: subtitleStyle,
        ),
      ],
    );

    final chooseDateButton = OutlinedButton.icon(
      key: const Key('daily_meals_choose_date'),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.primary,
        side: BorderSide(color: colors.outlineVariant),
        minimumSize: const Size(
          AppSizes.minimumTapTarget,
          AppSizes.minimumTapTarget,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
      ),
      onPressed: onChooseDate,
      icon: const Icon(
        Icons.calendar_month_outlined,
        size: AppIconSizes.standard,
      ),
      label: const Text('Choose date'),
    );

    final dateWidth = math.max(
      _measureWidth(primaryLabel, titleStyle, textDirection, textScaler),
      _measureWidth(subtitleLabel, subtitleStyle, textDirection, textScaler),
    );
    final estimatedChooseButtonWidth = math.max(
      _measureWidth(
            'Choose date',
            buttonLabelStyle,
            textDirection,
            textScaler,
          ) +
          AppIconSizes.standard +
          AppSpacing.sm +
          AppSpacing.md * 2 +
          AppSpacing.sm,
      AppSizes.minimumTapTarget,
    );

    return AppCard(
      key: const Key('daily_meals_date_card'),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fitsInline =
              textScaler.scale(1) < 1.6 &&
              dateWidth + AppSpacing.md + estimatedChooseButtonWidth <=
                  constraints.maxWidth;
          if (fitsInline) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: dateSummary),
                const SizedBox(width: AppSpacing.md),
                chooseDateButton,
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
                child: chooseDateButton,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MealsUnavailableCard extends StatelessWidget {
  const _MealsUnavailableCard({
    required this.title,
    required this.message,
    required this.action,
  });

  final String title;
  final String message;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final hasExtensions =
        surfaces != null && theme.extension<AppSemanticColors>() != null;
    return Semantics(
      container: true,
      liveRegion: true,
      child: AppCard(
        key: const Key('daily_meals_unavailable_card'),
        color: surfaces?.raised ?? colors.surfaceContainerLow,
        padding: const EdgeInsets.all(AppSpacing.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: AppSizes.compactIconWell,
                    height: AppSizes.compactIconWell,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: hasExtensions
                        ? const FitTrackIcon(
                            icon: Icons.cloud_off_outlined,
                            role: AppIconRole.error,
                            size: AppIconSizes.standard,
                          )
                        : Icon(
                            Icons.cloud_off_outlined,
                            color: colors.error,
                            size: AppIconSizes.standard,
                          ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        message,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Align(alignment: AlignmentDirectional.centerEnd, child: action),
          ],
        ),
      ),
    );
  }
}

String _groupLargeIntegerDigits(String wholeDigits) {
  if (wholeDigits.startsWith('-')) {
    return '-${_groupLargeIntegerDigits(wholeDigits.substring(1))}';
  }
  if (wholeDigits.length < 5) return wholeDigits;
  final buffer = StringBuffer();
  final firstGroupLength = wholeDigits.length % 3;
  var index = 0;
  if (firstGroupLength > 0) {
    buffer.write(wholeDigits.substring(0, firstGroupLength));
    index = firstGroupLength;
  }
  while (index < wholeDigits.length) {
    if (buffer.isNotEmpty) buffer.write(',');
    buffer.write(wholeDigits.substring(index, index + 3));
    index += 3;
  }
  return buffer.toString();
}

String _formatKcal(double calories) =>
    '${_groupLargeIntegerDigits(calories.toStringAsFixed(0))} kcal';

class _MealQuickAddSection extends StatelessWidget {
  const _MealQuickAddSection({required this.onSelectMeal});

  final ValueChanged<MealType> onSelectMeal;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final buttonStyle = FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
    );

    Widget buildButton(MealType meal) => FilledButton.tonalIcon(
      key: ValueKey('daily_meals_add_${meal.id}'),
      style: buttonStyle,
      onPressed: () => onSelectMeal(meal),
      icon: ExcludeSemantics(
        child: Icon(_mealIcon(meal), size: AppIconSizes.standard),
      ),
      label: Semantics(
        label: 'Add food to ${meal.label}',
        child: ExcludeSemantics(child: Text(meal.label, softWrap: true)),
      ),
    );

    return LayoutBuilder(
      key: const Key('daily_meals_quick_add_section'),
      builder: (context, constraints) {
        final minButtonWidth = 128 * textScale;
        final canFitFourRow =
            textScale <= 1.35 &&
            (constraints.maxWidth - AppSpacing.sm * 3) / 4 >= minButtonWidth;
        final canFitTwoByTwo =
            constraints.maxWidth >= 320 &&
            textScale <= 1.4 &&
            (constraints.maxWidth - AppSpacing.sm) / 2 >= minButtonWidth;
        if (canFitFourRow) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (
                  var index = 0;
                  index < MealType.values.length;
                  index++
                ) ...[
                  if (index > 0) const SizedBox(width: AppSpacing.sm),
                  Expanded(child: buildButton(MealType.values[index])),
                ],
              ],
            ),
          );
        }
        if (canFitTwoByTwo) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: buildButton(MealType.breakfast)),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: buildButton(MealType.lunch)),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: buildButton(MealType.dinner)),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: buildButton(MealType.snacks)),
                  ],
                ),
              ),
            ],
          );
        }
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [for (final meal in MealType.values) buildButton(meal)],
        );
      },
    );
  }
}

class _EmptyDaySummaryCard extends StatelessWidget {
  const _EmptyDaySummaryCard({this.visible = true});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final hasExtensions =
        theme.extension<AppSurfaceColors>() != null &&
        theme.extension<AppSemanticColors>() != null;
    final accent = hasExtensions
        ? AppIconStyle.colorFor(context, AppIconRole.nutrition)
        : (theme.brightness == Brightness.light
              ? AppColors.deepCoral
              : colors.tertiary);
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final iconWell = Container(
      key: const Key('daily_meals_empty_icon_well'),
      width: AppSizes.compactIconWell,
      height: AppSizes.compactIconWell,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: hasExtensions
          ? const FitTrackIcon(
              icon: Icons.restaurant_outlined,
              role: AppIconRole.nutrition,
              size: AppIconSizes.standard,
            )
          : Icon(
              Icons.restaurant_outlined,
              color: accent,
              size: AppIconSizes.standard,
            ),
    );

    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Nothing logged for this day', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Pick a meal below to add an entry.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );

    return Semantics(
      container: true,
      label: 'Nothing logged for this day. Pick a meal below to add an entry.',
      child: ExcludeSemantics(
        child: AppCard(
          key: const Key('daily_meals_empty_card'),
          padding: EdgeInsets.zero,
          child: AmbientMotionHost(
            key: const Key('daily_meals_summary_motion_host'),
            visible: visible,
            duration: FitTrackMotion.ambientDrift,
            isolateRepaint: false,
            child: FitTrackAmbientBackdrop(
              key: const Key('daily_meals_summary_motion_backdrop'),
              primaryStyle: FitTrackAmbientStyle.animatedGradient,
              secondaryStyle: FitTrackAmbientStyle.flowingLines,
              accentColor: accent,
              intensity: 0.40,
              opacity: isDark ? 0.14 : 0.09,
              borderRadius: BorderRadius.circular(AppRadii.card),
              padding: const EdgeInsets.all(AppSpacing.md),
              visible: visible,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 260 && textScale >= 1.6) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        iconWell,
                        const SizedBox(height: AppSpacing.sm),
                        copy,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      iconWell,
                      const SizedBox(width: AppSpacing.md),
                      Expanded(child: copy),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PopulatedDaySummaryCard extends StatelessWidget {
  const _PopulatedDaySummaryCard({
    required this.entryCount,
    required this.totalCalories,
    this.visible = true,
  });

  final int entryCount;
  final double totalCalories;
  final bool visible;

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
    final isDark = theme.brightness == Brightness.dark;
    final entryLabel =
        '$entryCount ${entryCount == 1 ? 'meal entry' : 'meal entries'}';
    final caloriesLabel = _formatKcal(totalCalories);
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final countStyle =
        (theme.textTheme.titleMedium ??
                AppTypography.textTheme(theme.brightness).titleMedium!)
            .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final caloriesStyle = AppTypography.metricSmall(theme.brightness)
        .copyWith(color: colors.primary);
    final countText = Text(entryLabel, style: countStyle);
    final caloriesText = Text(caloriesLabel, style: caloriesStyle);

    return Semantics(
      container: true,
      label: '$entryLabel, $caloriesLabel logged',
      child: ExcludeSemantics(
        child: AppCard(
          key: const Key('daily_meals_summary_card'),
          padding: EdgeInsets.zero,
          child: AmbientMotionHost(
            key: const Key('daily_meals_summary_motion_host'),
            visible: visible,
            duration: FitTrackMotion.ambientDrift,
            isolateRepaint: false,
            child: FitTrackAmbientBackdrop(
              key: const Key('daily_meals_summary_motion_backdrop'),
              primaryStyle: FitTrackAmbientStyle.animatedGradient,
              secondaryStyle: FitTrackAmbientStyle.flowingLines,
              accentColor: colors.primary,
              intensity: 0.42,
              opacity: isDark ? 0.14 : 0.09,
              borderRadius: BorderRadius.circular(AppRadii.card),
              padding: const EdgeInsets.all(AppSpacing.md),
              visible: visible,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final icon = Icon(
                    Icons.analytics_outlined,
                    color: colors.primary,
                    size: AppIconSizes.navigation,
                  );
                  final countWidth = _measureWidth(
                    entryLabel,
                    countStyle,
                    textDirection,
                    textScaler,
                  );
                  final caloriesWidth = _measureWidth(
                    caloriesLabel,
                    caloriesStyle,
                    textDirection,
                    textScaler,
                  );
                  final requiredInlineWidth =
                      AppIconSizes.navigation +
                      AppSpacing.sm +
                      AppSpacing.xs +
                      countWidth +
                      AppSpacing.sm +
                      caloriesWidth;
                  if (requiredInlineWidth > constraints.maxWidth) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            icon,
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(child: countText),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: AppIconSizes.navigation + AppSpacing.sm,
                          ),
                          child: caloriesText,
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      icon,
                      const SizedBox(width: AppSpacing.sm + AppSpacing.xs),
                      Expanded(child: countText),
                      const SizedBox(width: AppSpacing.sm),
                      caloriesText,
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
