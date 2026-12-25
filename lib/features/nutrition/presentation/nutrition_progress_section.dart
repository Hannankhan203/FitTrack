import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../progress/domain/calendar_timeline_series.dart';
import '../../progress/domain/goal_completion_analytics.dart';
import '../../progress/domain/progress_analytics_range.dart';
import '../../progress/presentation/progress_timeline_chart.dart';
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
    var maximum = target != null && target.isFinite && target > 0
        ? target
        : 0.0;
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
    this.range,
    super.key,
  });

  final bool loading;
  final String rangeLabel;
  final String? error;
  final NutritionRangeAnalytics? analytics;
  final bool partial;
  final bool goalsUnavailable;
  final VoidCallback onRetry;
  final ProgressAnalyticsRange? range;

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
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: 'Loading nutrition trends',
                  child: const Center(
                    child: CircularProgressIndicator(
                      key: Key('progress_nutrition_loading'),
                    ),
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
                  child: Builder(
                    builder: (context) {
                      final semantic = _nutritionSemantics(theme);
                      return _NutritionNoticePanel(
                        icon: Icons.info_outline,
                        backgroundColor: semantic.warningContainer,
                        foregroundColor: semantic.onWarningContainer,
                        borderColor: semantic.warning.withValues(alpha: 0.35),
                        liveRegion: true,
                        child: Text(
                          'Showing partial nutrition history. Some saved meal pages could not be read safely; totals and averages reflect loaded meals only and do not represent the full reporting period.',
                          key: const Key('progress_nutrition_partial'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: semantic.onWarningContainer,
                          ),
                        ),
                      );
                    },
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
                _InteractiveNutritionTrendCard(
                  analytics: data,
                  range: range ?? _inferRangeFromLabel(rangeLabel),
                  rangeLabel: rangeLabel,
                  isPartial: effectivePartial,
                ),
                const SizedBox(height: AppSpacing.md),
                _NutritionGoalSummary(
                  analytics: data,
                  goalsUnavailable: goalsUnavailable,
                  isPartial: effectivePartial,
                ),
                const SizedBox(height: AppSpacing.md),
                _MealDistribution(analytics: data, isPartial: effectivePartial),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _NutritionNoticePanel extends StatelessWidget {
  const _NutritionNoticePanel({
    required this.icon,
    required this.child,
    this.backgroundColor,
    this.foregroundColor,
    this.borderColor,
    this.liveRegion = false,
  });

  final IconData icon;
  final Widget child;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? borderColor;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final panel = Container(
      padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
      decoration: BoxDecoration(
        color:
            backgroundColor ?? surfaces?.raised ?? colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: borderColor ?? colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Icon(
              icon,
              size: AppIconSizes.standard,
              color: foregroundColor ?? colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: child),
        ],
      ),
    );
    if (!liveRegion) return panel;
    return Semantics(container: true, liveRegion: true, child: panel);
  }
}

class _NutritionLoadError extends StatelessWidget {
  const _NutritionLoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: _NutritionNoticePanel(
        icon: Icons.error_outline,
        backgroundColor: colors.errorContainer,
        foregroundColor: colors.onErrorContainer,
        borderColor: colors.error.withValues(alpha: 0.3),
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              key: const Key('progress_nutrition_error'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onErrorContainer,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: colors.onErrorContainer,
              ),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: AppIconSizes.standard),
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
                            style: AppTypography.metricCompact(theme.brightness)
                                .copyWith(color: colors.onSurface),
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
                  : 'Historical comparisons use your current targets; past target settings were not saved. All four nutrition metrics count intake at or above target as met and below target (including zero intake) as not met. Over-target days are counted separately as a subset of met days.',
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
            metDays: onTargetDays,
            notMetDays: underDays,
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
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs + 1),
              child: Container(
                width: AppSpacing.sm,
                height: AppSpacing.sm,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              summaryText,
              key: Key('progress_nutrition_goal_${metric.name}'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatTargetDayCounts({
  required int metDays,
  required int notMetDays,
  required int overDays,
  required int totalDays,
}) {
  final parts = <String>['$metDays/$totalDays met'];
  if (notMetDays > 0) parts.add('$notMetDays not met');
  if (overDays > 0) parts.add('$overDays over target');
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
    final sharePercent = totalCalories > 0 ? '${(share * 100).round()}%' : null;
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
                    style: AppTypography.metricSmall(theme.brightness)
                        .copyWith(color: colors.onSurface),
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
                  valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                entryLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InteractiveNutritionTrendCard extends StatefulWidget {
  const _InteractiveNutritionTrendCard({
    required this.analytics,
    required this.range,
    required this.rangeLabel,
    required this.isPartial,
  });

  final NutritionRangeAnalytics analytics;
  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final bool isPartial;

  @override
  State<_InteractiveNutritionTrendCard> createState() =>
      _InteractiveNutritionTrendCardState();
}

class _InteractiveNutritionTrendCardState
    extends State<_InteractiveNutritionTrendCard> {
  NutritionMetric _selectedMetric = NutritionMetric.calories;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final semantic = _nutritionSemantics(theme);
    final chartSurfaceColor = surfaces?.raised ?? colors.surfaceContainerLow;
    final metric = _selectedMetric;
    final title = _metricChartTitle(metric);
    final unit = metric == NutritionMetric.calories ? 'kcal' : 'g';
    final slug = _metricSlug(metric);
    final color = _nutritionSeriesColor(context, metric);
    final goalMetric = metric.goalMetric;
    final rawTarget = widget.analytics.goals[metric]?.target;
    final effectiveTarget =
        rawTarget != null && rawTarget.isFinite && rawTarget > 0
        ? rawTarget
        : null;
    final aggregation = CalendarTimelineSeries.defaultAggregationFor(
      widget.range,
    );
    final series = CalendarTimelineSeries.build(
      observations: [
        for (final day in widget.analytics.days)
          (date: day.date, value: _metricValue(day, metric)),
      ],
      range: widget.range,
      aggregation: aggregation,
      mode: TimelineBucketMode.average,
      isPartial: widget.isPartial,
    );
    final overTargetCount = effectiveTarget == null
        ? 0
        : series.buckets
              .where(
                (b) =>
                    b.hasData &&
                    (b.value! - effectiveTarget) > kGoalComparisonEpsilon,
              )
              .length;
    final subtitle = aggregation == TimelineAggregation.weekly
        ? 'Weekly average on recorded days ($unit) · missing weeks marked'
        : '$unit by calendar date · missing dates marked without zero-fill';

    return Container(
      key: const Key('progress_nutrition_interactive_chart'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: chartSurfaceColor,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xs / 2),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            key: const Key('progress_nutrition_metric_selector'),
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final option in NutritionMetric.values)
                _NutritionMetricToggle(
                  key: Key('progress_nutrition_metric_${option.name}'),
                  label: _metricShortLabel(option),
                  selected: option == metric,
                  accentColor: _nutritionSeriesColor(context, option),
                  onTap: () {
                    if (option == _selectedMetric) return;
                    setState(() => _selectedMetric = option);
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            key: Key('progress_nutrition_legend_daily_$slug'),
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              _NutritionLegendItem(
                color: color,
                label: 'Recorded intake · $unit',
              ),
              if (effectiveTarget != null) ...[
                _NutritionLegendItem(
                  color: semantic.success,
                  label: 'Target met',
                ),
                _NutritionLegendItem(
                  color: color,
                  label: 'Daily target · ${_number(effectiveTarget)} $unit',
                  mark: _LegendMarkKind.dashed,
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (series.isSingleObservation)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Text(
                '1 recorded ${aggregation == TimelineAggregation.weekly ? 'week' : 'day'} in ${widget.rangeLabel}. Log more days to compare trends over time.',
                key: const Key('progress_nutrition_sparse_note'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ProgressTimelineChart(
            semanticsKey: Key('progress_nutrition_chart_daily_$slug'),
            series: series,
            color: color,
            unit: unit,
            seriesLabel: title,
            target: effectiveTarget,
            targetColor: color,
            highlightColor: semantic.success,
            highlightMode: TimelineHighlightMode.atOrAboveTarget,
            goalMetric: goalMetric,
            showOverTargetDetail: true,
            formatValue: _number,
            missingSlotLabel: 'no meals recorded',
            emptyMessage: 'No recorded meal days for this metric.',
            height: 192,
            semanticsLabel: _buildSemantics(
              localizations: MaterialLocalizations.of(context),
              title: title,
              goalMetric: goalMetric,
              series: series,
              unit: unit,
              target: effectiveTarget,
            ),
          ),
          if (overTargetCount > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              _formatOverTargetNote(
                count: overTargetCount,
                aggregation: series.aggregation,
              ),
              key: Key('progress_nutrition_over_target_note_$slug'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatOverTargetNote({
    required int count,
    required TimelineAggregation aggregation,
  }) {
    final unit = aggregation == TimelineAggregation.weekly
        ? (count == 1 ? 'week' : 'weeks')
        : (count == 1 ? 'day' : 'days');
    return '$count $unit over target';
  }

  String _buildSemantics({
    required MaterialLocalizations localizations,
    required String title,
    required DailyProgressGoalMetric goalMetric,
    required CalendarTimelineSeries series,
    required String unit,
    required double? target,
  }) {
    final recorded = series.buckets.where((b) => b.hasData).toList();
    final valuesText = recorded
        .map((b) {
          final dateText = b.isSingleDay
              ? localizations.formatMediumDate(b.start)
              : '${localizations.formatShortDate(b.start)}–${localizations.formatShortDate(b.end)}';
          final valueText = '${_number(b.value!)} $unit';
          if (target == null) return '$dateText: $valueText';
          final status = goalMetric.evaluate(actual: b.value!, target: target);
          if (status == DailyProgressGoalStatus.unavailable) {
            return '$dateText: $valueText';
          }
          final isOver = (b.value! - target) > kGoalComparisonEpsilon;
          final statusText = status.isAchieved
              ? (isOver ? 'met, over target' : 'met')
              : 'not met';
          return '$dateText: $valueText ($statusText)';
        })
        .join('; ');
    final metCount = target == null
        ? 0
        : recorded
              .where(
                (b) => goalMetric
                    .evaluate(actual: b.value!, target: target)
                    .isAchieved,
              )
              .length;
    final overCount = target == null
        ? 0
        : recorded
              .where((b) => (b.value! - target) > kGoalComparisonEpsilon)
              .length;
    final isWeekly = series.aggregation == TimelineAggregation.weekly;
    final missingUnit = isWeekly
        ? (series.missingBucketCount == 1 ? 'week' : 'weeks')
        : (series.missingBucketCount == 1 ? 'day' : 'days');
    final recordedUnit = isWeekly
        ? (recorded.length == 1 ? 'week' : 'weeks')
        : (recorded.length == 1 ? 'day' : 'days');
    final overUnit = isWeekly
        ? (overCount == 1 ? 'week' : 'weeks')
        : (overCount == 1 ? 'day' : 'days');
    final targetText = target == null
        ? ''
        : ' Dashed reference is the daily target, ${_number(target)} $unit.'
              ' $metCount of ${recorded.length} recorded $recordedUnit met.'
              '${overCount > 0 ? ' $overCount $overUnit over target.' : ''}';
    return '$title chart. ${series.recordedBucketCount} recorded, '
        '${series.missingBucketCount} $missingUnit with no meals recorded. '
        'Recorded values: $valuesText.$targetText';
  }
}

class _NutritionMetricToggle extends StatelessWidget {
  const _NutritionMetricToggle({
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = selected
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;
    final background = selected
        ? colors.primaryContainer
        : colors.surfaceContainerHighest.withValues(alpha: 0.45);
    final borderColor = selected ? colors.primary : colors.outlineVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.compact),
          side: BorderSide(color: borderColor, width: selected ? 1.5 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.compact),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.minimumTapTarget,
              minWidth: AppSizes.minimumTapTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm + 2,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: accentColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: foreground,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: AppSpacing.xs / 2),
                    ExcludeSemantics(
                      child: Icon(
                        Icons.check,
                        size: AppIconSizes.small,
                        color: foreground,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _LegendMarkKind { point, dashed }

class _NutritionLegendItem extends StatelessWidget {
  const _NutritionLegendItem({
    required this.color,
    required this.label,
    this.mark = _LegendMarkKind.point,
  });

  final Color color;
  final String label;
  final _LegendMarkKind mark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.xs,
          children: [
            SizedBox(
              width: 22,
              height: 14,
              child: CustomPaint(
                painter: _LegendMarkPainter(color: color, mark: mark),
              ),
            ),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendMarkPainter extends CustomPainter {
  const _LegendMarkPainter({required this.color, required this.mark});
  final Color color;
  final _LegendMarkKind mark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final centerY = size.height / 2;
    switch (mark) {
      case _LegendMarkKind.dashed:
        canvas.drawLine(Offset(0, centerY), Offset(5, centerY), paint);
        canvas.drawLine(Offset(9, centerY), Offset(14, centerY), paint);
        canvas.drawLine(
          Offset(18, centerY),
          Offset(size.width, centerY),
          paint,
        );
      case _LegendMarkKind.point:
        canvas.drawCircle(Offset(size.width / 2, centerY), 3.75, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _LegendMarkPainter oldDelegate) =>
      color != oldDelegate.color || mark != oldDelegate.mark;
}

double _metricValue(DailyNutritionSummary day, NutritionMetric metric) =>
    switch (metric) {
      NutritionMetric.calories => day.caloriesKcal,
      NutritionMetric.protein => day.proteinG,
      NutritionMetric.carbohydrates => day.carbohydratesG,
      NutritionMetric.fat => day.fatG,
    };

String _metricShortLabel(NutritionMetric metric) => switch (metric) {
  NutritionMetric.calories => 'Calories',
  NutritionMetric.protein => 'Protein',
  NutritionMetric.carbohydrates => 'Carbs',
  NutritionMetric.fat => 'Fat',
};

String _metricChartTitle(NutritionMetric metric) => switch (metric) {
  NutritionMetric.calories => 'Daily calories',
  NutritionMetric.protein => 'Daily protein',
  NutritionMetric.carbohydrates => 'Daily carbohydrates',
  NutritionMetric.fat => 'Daily fat',
};

String _metricSlug(NutritionMetric metric) => switch (metric) {
  NutritionMetric.calories => 'calories',
  NutritionMetric.protein => 'protein',
  NutritionMetric.carbohydrates => 'carbohydrates',
  NutritionMetric.fat => 'fat',
};

ProgressAnalyticsRange _inferRangeFromLabel(String rangeLabel) =>
    switch (rangeLabel.trim().toLowerCase()) {
      '7 days' => ProgressAnalyticsRange.sevenDays,
      '90 days' => ProgressAnalyticsRange.ninetyDays,
      'all history' => ProgressAnalyticsRange.allHistory,
      _ => ProgressAnalyticsRange.thirtyDays,
    };

AppSemanticColors _nutritionSemantics(ThemeData theme) =>
    theme.extension<AppSemanticColors>() ??
    (theme.brightness == Brightness.dark
        ? AppSemanticColors.dark
        : AppSemanticColors.light);

Color nutritionSeriesColor(BuildContext context, NutritionMetric metric) =>
    _nutritionSeriesColor(context, metric);

Color _nutritionSeriesColor(BuildContext context, NutritionMetric metric) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final brand = context.brandColors;
  return switch (metric) {
    NutritionMetric.calories => brand.accent,
    NutritionMetric.protein => AppColors.dataBlueOf(theme.brightness),
    NutritionMetric.carbohydrates => colors.secondary,
    NutritionMetric.fat => colors.tertiary,
  };
}

String _number(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

String _optional(double? value) => value == null ? '—' : _number(value);
