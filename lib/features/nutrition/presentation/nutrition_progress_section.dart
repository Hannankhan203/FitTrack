import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/daily_nutrition_summary.dart';
import '../domain/meal_entry.dart';
import '../domain/nutrition_analytics.dart';

/// Nice, duplicate-free Y-axis bounds and tick labels for nutrition charts.
/// Small macro values retain decimal precision so distinct values never
/// collapse onto identical integer tick labels.
final class NutritionChartAxis {
  const NutritionChartAxis._({
    required this.max,
    required this.step,
    required this.divisions,
    required this.ticks,
    required this.labels,
  });

  factory NutritionChartAxis.fromMaximum(double maximum) {
    final safeMax = !maximum.isFinite || maximum < 0 ? 0.0 : maximum;
    if (safeMax == 0) {
      return const NutritionChartAxis._(
        max: 1.0,
        step: 0.25,
        divisions: 4,
        ticks: [1.0, 0.75, 0.5, 0.25, 0.0],
        labels: ['1', '0.75', '0.5', '0.25', '0'],
      );
    }

    const baseDivisions = 4;
    const multipliers = <double>[1, 2, 2.5, 5, 10];
    final desiredMax = safeMax * 1.05;
    final rawStep = desiredMax / baseDivisions;
    final exponent = (math.log(rawStep) / math.ln10).floor();
    final magnitude = math.pow(10, exponent).toDouble();
    final normalized = rawStep / magnitude;

    var chosenMultiplier = multipliers.last;
    for (final multiplier in multipliers) {
      if (normalized <= multiplier + 1e-12) {
        chosenMultiplier = multiplier;
        break;
      }
    }

    final step = chosenMultiplier * magnitude;
    final divisions = 3 * step >= desiredMax ? 3 : baseDivisions;
    final top = step * divisions;
    final decimals = _tickDecimals(step);

    final ticks = List<double>.unmodifiable([
      for (var index = 0; index <= divisions; index++)
        index == divisions ? 0.0 : step * (divisions - index),
    ]);
    final labels = List<String>.unmodifiable([
      for (final tick in ticks) _formatTick(tick, decimals),
    ]);

    return NutritionChartAxis._(
      max: top,
      step: step,
      divisions: divisions,
      ticks: ticks,
      labels: labels,
    );
  }

  factory NutritionChartAxis.forSeries({
    required Iterable<double> values,
    double? target,
  }) {
    var maximum = target != null && target.isFinite && target > 0 ? target : 0.0;
    for (final value in values) {
      if (value.isFinite && value > maximum) {
        maximum = value;
      }
    }
    return NutritionChartAxis.fromMaximum(maximum);
  }

  final double max;
  final double step;
  final int divisions;
  final List<double> ticks;
  final List<String> labels;
}

int _tickDecimals(double step) {
  for (var decimals = 0; decimals <= 8; decimals++) {
    final scaled = step * math.pow(10, decimals);
    if ((scaled - scaled.roundToDouble()).abs() < 1e-6) {
      return decimals;
    }
  }
  return 6;
}

String _formatTick(double value, int decimals) {
  if (value.abs() < 1e-12) return '0';
  if (decimals <= 6) {
    final fixed = value.toStringAsFixed(decimals);
    return fixed.contains('.')
        ? fixed.replaceFirst(RegExp(r'\.?0+$'), '')
        : fixed;
  }
  return value.toStringAsPrecision(2);
}

class NutritionProgressSection extends StatelessWidget {
  const NutritionProgressSection({
    required this.loading,
    required this.rangeLabel,
    required this.error,
    required this.analytics,
    required this.partial,
    required this.goalsUnavailable,
    required this.onRetry,
    super.key,
  });

  final bool loading;
  final String rangeLabel;
  final String? error;
  final NutritionRangeAnalytics? analytics;
  final bool partial;
  final bool goalsUnavailable;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final data = analytics;
    final effectivePartial = partial || (data?.isPartial ?? false);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        key: const Key('progress_nutrition_section'),
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: 'Nutrition trends',
              subtitle: '$rangeLabel · saved meal snapshots',
              metadata: effectivePartial
                  ? 'Partial history loaded · totals reflect loaded meals only.'
                  : 'Averages use recorded nutrition days only · missing dates are omitted.',
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: Center(
                  child: CircularProgressIndicator(
                    key: Key('progress_nutrition_loading'),
                  ),
                ),
              )
            else if (error != null)
              _NutritionLoadError(message: error!, onRetry: onRetry)
            else if (data == null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: Text(
                  'Nutrition history is unavailable.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else ...[
              if (effectivePartial)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: _NutritionNoticePanel(
                    icon: Icons.info_outline,
                    child: Text(
                      'Showing partial nutrition history. Some saved meal pages could not be read safely; totals and averages reflect loaded meals only and do not represent the full reporting period.',
                      key: const Key('progress_nutrition_partial'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                ),
              if (data.recordedDays == 0) ...[
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: _NutritionNoticePanel(
                    icon: Icons.restaurant_menu_outlined,
                    child: Text(
                      'No meal entries were recorded in this range. Missing dates are not counted as zero-intake days.',
                      key: const Key('progress_nutrition_empty'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                _NutritionGoalSummary(
                  analytics: data,
                  goalsUnavailable: goalsUnavailable,
                  isPartial: effectivePartial,
                ),
              ] else ...[
                const SizedBox(height: AppSpacing.md),
                _NutritionMetricGrid(
                  analytics: data,
                  isPartial: effectivePartial,
                ),
                const SizedBox(height: AppSpacing.md),
                _NutritionChartCard(
                  title: 'Daily calories',
                  subtitle:
                      'kcal on recorded days · dates without meals are omitted',
                  days: data.days,
                  value: (day) => day.caloriesKcal,
                  unit: 'kcal',
                  color: _nutritionSeriesColor(
                    context,
                    NutritionMetric.calories,
                  ),
                  target: data.goals[NutritionMetric.calories]?.target,
                ),
                _NutritionChartCard(
                  title: 'Daily protein',
                  subtitle: 'grams on recorded days · gaps are not filled',
                  days: data.days,
                  value: (day) => day.proteinG,
                  unit: 'g',
                  color: _nutritionSeriesColor(
                    context,
                    NutritionMetric.protein,
                  ),
                  target: data.goals[NutritionMetric.protein]?.target,
                ),
                _NutritionChartCard(
                  title: 'Daily carbohydrates',
                  subtitle: 'grams on recorded days · gaps are not filled',
                  days: data.days,
                  value: (day) => day.carbohydratesG,
                  unit: 'g',
                  color: _nutritionSeriesColor(
                    context,
                    NutritionMetric.carbohydrates,
                  ),
                  target: data.goals[NutritionMetric.carbohydrates]?.target,
                ),
                _NutritionChartCard(
                  title: 'Daily fat',
                  subtitle: 'grams on recorded days · gaps are not filled',
                  days: data.days,
                  value: (day) => day.fatG,
                  unit: 'g',
                  color: _nutritionSeriesColor(context, NutritionMetric.fat),
                  target: data.goals[NutritionMetric.fat]?.target,
                ),
                const SizedBox(height: AppSpacing.md),
                _NutritionGoalSummary(
                  analytics: data,
                  goalsUnavailable: goalsUnavailable,
                  isPartial: effectivePartial,
                ),
                const SizedBox(height: AppSpacing.md),
                _MealDistribution(
                  analytics: data,
                  isPartial: effectivePartial,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _NutritionNoticePanel extends StatelessWidget {
  const _NutritionNoticePanel({required this.icon, required this.child});

  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
      decoration: BoxDecoration(
        color: surfaces?.raised ?? colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colors.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _NutritionLoadError extends StatelessWidget {
  const _NutritionLoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: _NutritionNoticePanel(
        icon: Icons.error_outline,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              key: const Key('progress_nutrition_error'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry nutrition history'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NutritionMetricGrid extends StatelessWidget {
  const _NutritionMetricGrid({
    required this.analytics,
    required this.isPartial,
  });

  final NutritionRangeAnalytics analytics;
  final bool isPartial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final tileColor = surfaces?.raised ?? colors.surfaceContainerLow;
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final items = <(String, String, String)>[
      (
        'calories_total',
        isPartial ? 'Loaded calories (partial)' : 'Recorded calories',
        '${_number(analytics.totalCaloriesKcal)} kcal',
      ),
      (
        'calories_avg',
        isPartial ? 'Avg loaded kcal/day' : 'Avg per recorded day',
        '${_optional(analytics.averageCaloriesKcal)} kcal/day',
      ),
      (
        'protein_total',
        isPartial ? 'Loaded protein (partial)' : 'Recorded protein',
        '${_number(analytics.totalProteinG)} g',
      ),
      (
        'protein_avg',
        isPartial ? 'Avg loaded protein/day' : 'Avg protein per recorded day',
        '${_optional(analytics.averageProteinG)} g/day',
      ),
      (
        'carbs_total',
        isPartial ? 'Loaded carbs (partial)' : 'Recorded carbohydrates',
        '${_number(analytics.totalCarbohydratesG)} g',
      ),
      (
        'carbs_avg',
        isPartial
            ? 'Avg loaded carbs/day'
            : 'Avg carbohydrates per recorded day',
        '${_optional(analytics.averageCarbohydratesG)} g/day',
      ),
      (
        'fat_total',
        isPartial ? 'Loaded fat (partial)' : 'Recorded fat',
        '${_number(analytics.totalFatG)} g',
      ),
      (
        'fat_avg',
        isPartial ? 'Avg loaded fat/day' : 'Avg fat per recorded day',
        '${_optional(analytics.averageFatG)} g/day',
      ),
      (
        'recorded_days',
        isPartial ? 'Loaded days (partial)' : 'Recorded days',
        '${analytics.recordedDays}',
      ),
      (
        'meal_entries',
        isPartial ? 'Loaded entries (partial)' : 'Meal entries',
        '${analytics.entryCount}',
      ),
    ];

    return LayoutBuilder(
      key: const Key('progress_nutrition_kpi_grid'),
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 600
            ? 3
            : (constraints.maxWidth < 300 ||
                  (constraints.maxWidth < 360 && textScale >= 1.6))
            ? 1
            : 2;
        final itemWidth =
            (constraints.maxWidth - (columns - 1) * AppSpacing.sm) / columns;
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final item in items)
              SizedBox(
                width: itemWidth,
                child: Semantics(
                  container: true,
                  label: '${item.$2}: ${item.$3}',
                  child: ExcludeSemantics(
                    child: Container(
                      key: Key('progress_nutrition_kpi_${item.$1}'),
                      padding: const EdgeInsets.all(
                        AppSpacing.sm + AppSpacing.xs,
                      ),
                      decoration: BoxDecoration(
                        color: tileColor,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$2,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            item.$3,
                            style: AppTypography.metricCompact(
                              theme.brightness,
                            ).copyWith(color: colors.onSurface),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _NutritionGoalSummary extends StatelessWidget {
  const _NutritionGoalSummary({
    required this.analytics,
    required this.goalsUnavailable,
    required this.isPartial,
  });

  final NutritionRangeAnalytics analytics;
  final bool goalsUnavailable;
  final bool isPartial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final targets = analytics.goals;
    final effectivePartial = isPartial || analytics.isPartial;

    return Container(
      key: const Key('progress_nutrition_goals_section'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: surfaces?.raised ?? colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('Nutrition goals', style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: AppSpacing.xs),
          if (goalsUnavailable)
            Text(
              'Configured targets could not be loaded. Intake trends remain available.',
              key: const Key('progress_nutrition_goals_unavailable'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else if (targets.isEmpty)
            Text(
              'No daily nutrition targets are configured. Set them in Nutrition.',
              key: const Key('progress_nutrition_goals_unset'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else ...[
            for (final metric in NutritionMetric.values)
              if (targets[metric] case final target?) ...[
                const SizedBox(height: AppSpacing.sm),
                _NutritionGoalRow(
                  metric: metric,
                  target: target,
                  color: _nutritionSeriesColor(context, metric),
                ),
              ],
            const SizedBox(height: AppSpacing.sm),
            Text(
              effectivePartial
                  ? 'Comparisons use your current targets; averages reflect loaded meals only, and day counts are unavailable for partial history.'
                  : 'Historical comparisons use your current targets; past target settings were not saved. Only exact target matches count as on target; under and over days are counted separately.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NutritionGoalRow extends StatelessWidget {
  const _NutritionGoalRow({
    required this.metric,
    required this.target,
    required this.color,
  });

  final NutritionMetric metric;
  final NutritionTargetSummary target;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final label = switch (metric) {
      NutritionMetric.calories => 'Calories',
      NutritionMetric.protein => 'Protein',
      NutritionMetric.carbohydrates => 'Carbohydrates',
      NutritionMetric.fat => 'Fat',
    };
    final unit = metric == NutritionMetric.calories ? 'kcal' : 'g';
    final average = target.averageIntake;
    final percent = target.averagePercent;
    final onTargetDays = target.achievedDays;
    final underDays = target.underTargetDays;
    final overDays = target.overTargetDays;
    final totalDays = target.totalComparedDays;

    final completion =
        onTargetDays == null ||
            underDays == null ||
            overDays == null ||
            totalDays == null
        ? 'day counts unavailable'
        : _formatTargetDayCounts(
            onTargetDays: onTargetDays,
            underDays: underDays,
            overDays: overDays,
            totalDays: totalDays,
          );

    final summaryText = average == null
        ? '$label target: ${_number(target.target)} $unit · no recorded days to compare'
        : '$label avg ${_number(average)} / ${_number(target.target)} $unit (${percent!.toStringAsFixed(0)}%) · $completion';

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
      decoration: BoxDecoration(
        color: surfaces?.base ?? colors.surface,
        borderRadius: BorderRadius.circular(AppRadii.compact),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              summaryText,
              key: Key('progress_nutrition_goal_${metric.name}'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatTargetDayCounts({
  required int onTargetDays,
  required int underDays,
  required int overDays,
  required int totalDays,
}) {
  final parts = <String>['$onTargetDays/$totalDays on target'];
  if (underDays > 0) parts.add('$underDays under');
  if (overDays > 0) parts.add('$overDays over');
  return parts.join(' · ');
}

class _MealDistribution extends StatelessWidget {
  const _MealDistribution({required this.analytics, required this.isPartial});

  final NutritionRangeAnalytics analytics;
  final bool isPartial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final totalCalories = analytics.totalCaloriesKcal;
    final effectivePartial = isPartial || analytics.isPartial;

    return Container(
      key: const Key('progress_meal_distribution_section'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: surfaces?.raised ?? colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Meal distribution',
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (var i = 0; i < MealType.values.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.sm),
            _MealDistributionRow(
              meal: MealType.values[i],
              calories: analytics.mealCalories[MealType.values[i]] ?? 0,
              entryCount: analytics.mealCounts[MealType.values[i]] ?? 0,
              totalCalories: totalCalories,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(
            effectivePartial
                ? 'Meal types use the categories recorded when meals were logged. Shares and counts reflect loaded meals only.'
                : 'Meal types use the categories recorded when meals were logged.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _MealDistributionRow extends StatelessWidget {
  const _MealDistributionRow({
    required this.meal,
    required this.calories,
    required this.entryCount,
    required this.totalCalories,
  });

  final MealType meal;
  final double calories;
  final int entryCount;
  final double totalCalories;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final share = totalCalories > 0
        ? (calories / totalCalories).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final sharePercent = totalCalories > 0
        ? '${(share * 100).round()}%'
        : null;
    final entryLabel = entryCount == 1 ? '1 entry' : '$entryCount entries';
    final calorieLabel = '${_number(calories)} kcal';
    final detailLabel = sharePercent == null
        ? calorieLabel
        : '$calorieLabel · $sharePercent';

    return Semantics(
      container: true,
      label: '${meal.label}: $detailLabel, $entryLabel',
      child: ExcludeSemantics(
        child: Container(
          key: Key('progress_meal_distribution_${meal.id}'),
          padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
          decoration: BoxDecoration(
            color: surfaces?.base ?? colors.surface,
            borderRadius: BorderRadius.circular(AppRadii.compact),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  Text(
                    meal.label,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  Text(
                    detailLabel,
                    style: AppTypography.metricSmall(
                      theme.brightness,
                    ).copyWith(color: colors.onSurface),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.pill),
                child: LinearProgressIndicator(
                  minHeight: 6,
                  value: share,
                  backgroundColor: colors.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    AppColors.electricBlue,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                entryLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NutritionChartCard extends StatelessWidget {
  const _NutritionChartCard({
    required this.title,
    required this.subtitle,
    required this.days,
    required this.value,
    required this.unit,
    required this.color,
    this.target,
  });

  final String title, subtitle, unit;
  final List<DailyNutritionSummary> days;
  final double Function(DailyNutritionSummary) value;
  final Color color;
  final double? target;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final slug = title.toLowerCase().replaceAll(' ', '_');

    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: surfaces?.raised ?? colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            key: Key('progress_nutrition_legend_$slug'),
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              _NutritionLegendItem(
                color: color,
                label: 'Recorded intake · $unit',
              ),
              if (target != null)
                _NutritionLegendItem(
                  color: color,
                  label: 'Current target · ${_number(target!)} $unit',
                  dashed: true,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          _NutritionTrendChart(
            title: title,
            days: days,
            value: value,
            unit: unit,
            color: color,
            target: target,
          ),
        ],
      ),
    );
  }
}

class _NutritionLegendItem extends StatelessWidget {
  const _NutritionLegendItem({
    required this.color,
    required this.label,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: ExcludeSemantics(
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.xs,
        children: [
          SizedBox(
            width: 22,
            height: 12,
            child: CustomPaint(
              painter: _LegendMarkPainter(color: color, dashed: dashed),
            ),
          ),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    ),
  );
}

class _LegendMarkPainter extends CustomPainter {
  const _LegendMarkPainter({required this.color, required this.dashed});
  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final centerY = size.height / 2;
    if (dashed) {
      canvas.drawLine(Offset(0, centerY), Offset(5, centerY), paint);
      canvas.drawLine(Offset(9, centerY), Offset(14, centerY), paint);
      canvas.drawLine(Offset(18, centerY), Offset(size.width, centerY), paint);
    } else {
      canvas.drawCircle(Offset(size.width / 2, centerY), 3.5, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _LegendMarkPainter oldDelegate) =>
      color != oldDelegate.color || dashed != oldDelegate.dashed;
}

class _NutritionTrendChart extends StatelessWidget {
  const _NutritionTrendChart({
    required this.title,
    required this.days,
    required this.value,
    required this.unit,
    required this.color,
    this.target,
  });

  final String title;
  final List<DailyNutritionSummary> days;
  final double Function(DailyNutritionSummary) value;
  final String unit;
  final Color color;
  final double? target;

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) {
      return const SizedBox(
        height: 80,
        child: Center(child: Text('No recorded meal days for this chart.')),
      );
    }
    final localizations = MaterialLocalizations.of(context);
    final points = days
        .map(
          (day) =>
              '${localizations.formatMediumDate(day.date)}: ${_number(value(day))} $unit',
        )
        .join('; ');
    final slug = title.toLowerCase().replaceAll(' ', '_');
    return Semantics(
      key: Key('progress_nutrition_chart_$slug'),
      label:
          '$title chart. Recorded values: $points.'
          '${target == null ? '' : ' Dashed reference is the current target, ${_number(target!)} $unit.'}',
      child: SizedBox(
        height: _chartHeight(MediaQuery.textScalerOf(context)),
        width: double.infinity,
        child: CustomPaint(
          painter: _NutritionTrendPainter(
            days: days,
            value: value,
            color: color,
            labelColor: Theme.of(context).colorScheme.onSurfaceVariant,
            target: target,
            unit: unit,
            dateLabels: [
              for (final day in days) localizations.formatShortDate(day.date),
            ],
            labelFontSize: _chartLabelFontSize(
              MediaQuery.textScalerOf(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _NutritionTrendPainter extends CustomPainter {
  _NutritionTrendPainter({
    required this.days,
    required this.value,
    required this.color,
    required this.labelColor,
    required this.target,
    required this.unit,
    required this.dateLabels,
    required this.labelFontSize,
  });

  final List<DailyNutritionSummary> days;
  final double Function(DailyNutritionSummary) value;
  final Color color, labelColor;
  final double? target;
  final String unit;
  final List<String> dateLabels;
  final double labelFontSize;

  @override
  void paint(Canvas canvas, Size size) {
    final axis = NutritionChartAxis.forSeries(
      values: days.map(value),
      target: target,
    );
    final textStyle = AppTypography.chartLabel(
      color: labelColor,
      fontSize: labelFontSize,
    );
    final yPainters = <TextPainter>[
      for (final tickLabel in axis.labels)
        TextPainter(
          text: TextSpan(text: tickLabel, style: textStyle),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];
    final widestLabel = yPainters.fold<double>(
      0,
      (maxWidth, painter) => math.max(maxWidth, painter.width),
    );
    final left = math.max(40.0, widestLabel + 8.0);
    const right = 8.0, top = 12.0;
    final bottom = labelFontSize * 2 + 12;
    final width = math.max(1.0, size.width - left - right);
    final height = math.max(1.0, size.height - top - bottom);
    final scale = axis.max;
    final grid = Paint()
      ..color = labelColor.withValues(alpha: .2)
      ..strokeWidth = 1;

    for (var index = 0; index <= axis.divisions; index++) {
      final y = top + height * index / axis.divisions;
      canvas.drawLine(Offset(left, y), Offset(left + width, y), grid);
      final label = yPainters[index];
      label.paint(
        canvas,
        Offset(left - 6 - label.width, y - label.height / 2),
      );
    }
    if (target != null && target! >= 0) {
      final y = (top + height - target! / scale * height).clamp(
        top,
        top + height,
      );
      final dash = Paint()
        ..color = color.withValues(alpha: .75)
        ..strokeWidth = 1.5;
      for (var x = left; x < left + width; x += 9) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 5, left + width), y),
          dash,
        );
      }
    }
    final first = days.first.date;
    final last = days.last.date;
    final span = last.difference(first).inDays;
    for (final day in days) {
      final x = span == 0
          ? left + width / 2
          : left + width * day.date.difference(first).inDays / span;
      final y = (top + height - value(day) / scale * height).clamp(
        top,
        top + height,
      );
      canvas.drawCircle(Offset(x, y), 4, Paint()..color = color);
    }
    if (span == 0) {
      final label = TextPainter(
        text: TextSpan(text: dateLabels.first, style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width);
      label.paint(
        canvas,
        Offset(left + (width - label.width) / 2, top + height + 6),
      );
      return;
    }
    final maxLabels = (width / (labelFontSize * 7)).floor().clamp(2, 5);
    final selectedIndices = <int>{
      for (var index = 0; index < maxLabels; index++)
        (index * (days.length - 1) / (maxLabels - 1)).round(),
    }.toList()..sort();
    final rowRightEdges = <double>[
      double.negativeInfinity,
      double.negativeInfinity,
    ];
    for (final index in selectedIndices) {
      final label = TextPainter(
        text: TextSpan(text: dateLabels[index], style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width);
      final dateOffset = days[index].date.difference(first).inDays;
      final pointX = left + width * dateOffset / span;
      final labelX = index == 0
          ? left
          : index == days.length - 1
          ? left + width - label.width
          : (pointX - label.width / 2)
                .clamp(left, left + width - label.width)
                .toDouble();
      final row = rowRightEdges.indexWhere(
        (rightEdge) => labelX >= rightEdge + 6,
      );
      if (row < 0) continue;
      label.paint(
        canvas,
        Offset(labelX, top + height + 6 + row * (labelFontSize + 2)),
      );
      rowRightEdges[row] = labelX + label.width;
    }
  }

  @override
  bool shouldRepaint(covariant _NutritionTrendPainter oldDelegate) =>
      oldDelegate.days != days ||
      oldDelegate.color != color ||
      oldDelegate.labelColor != labelColor ||
      oldDelegate.target != target ||
      oldDelegate.unit != unit ||
      oldDelegate.labelFontSize != labelFontSize ||
      oldDelegate.dateLabels != dateLabels ||
      oldDelegate.value != value;
}

double _chartLabelFontSize(TextScaler textScaler) =>
    textScaler.scale(10).clamp(10.0, 18.0).toDouble();

double _chartHeight(TextScaler textScaler) =>
    190 + (_chartLabelFontSize(textScaler) - 10) * 2;

Color _nutritionSeriesColor(BuildContext context, NutritionMetric metric) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (metric) {
    NutritionMetric.calories => AppColors.electricBlue,
    NutritionMetric.protein => dark ? AppColors.darkPrimary : AppColors.primary,
    NutritionMetric.carbohydrates =>
      dark ? AppColors.darkSecondary : AppColors.deepViolet,
    NutritionMetric.fat => dark ? AppColors.coral : AppColors.deepCoral,
  };
}

String _number(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

String _optional(double? value) => value == null ? '—' : _number(value);
