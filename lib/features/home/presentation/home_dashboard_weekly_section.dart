import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/home_dashboard.dart';

AppSurfaceColors _weeklySurfaces(ThemeData theme) =>
    theme.extension<AppSurfaceColors>() ??
    (theme.brightness == Brightness.dark
        ? AppSurfaceColors.dark
        : AppSurfaceColors.light);

AppSemanticColors _weeklySemantics(ThemeData theme) =>
    theme.extension<AppSemanticColors>() ??
    (theme.brightness == Brightness.dark
        ? AppSemanticColors.dark
        : AppSemanticColors.light);

/// Compact week-to-date view. A null day is rendered as a gap; saved zero is
/// rendered as a baseline mark, so missing data is never drawn as zero.
class HomeDashboardWeeklySection extends StatelessWidget {
  const HomeDashboardWeeklySection({
    required this.summary,
    required this.loading,
    required this.onRetry,
    super.key,
  });

  final HomeDashboardWeeklySummary? summary;
  final bool loading;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final data = summary;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = _weeklySemantics(theme);
    final subtitle = data == null
        ? 'Week-to-date overview'
        : '${_localizedDate(context, data.from)} – ${_localizedDate(context, data.through)} · Week to date';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: 'Weekly activity', subtitle: subtitle),
        const SizedBox(height: AppSpacing.md),
        if (data == null && loading) ...[
          const LinearProgressIndicator(
            semanticsLabel: 'Loading weekly activity',
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 720;
              final width = wide
                  ? math.max(0.0, constraints.maxWidth - AppSpacing.md) / 2
                  : constraints.maxWidth;
              return Wrap(
                key: Key(
                  wide
                      ? 'home_weekly_loading_groups_wide'
                      : 'home_weekly_loading_groups_compact',
                ),
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.md,
                children: [
                  for (final group in const [
                    ('training', 7, 'workouts', 'Workouts by day'),
                    ('nutrition', 5, 'calories', 'Calories by day'),
                    ('hydration', 2, 'hydration', 'Water by day'),
                    ('steps', 3, 'steps', 'Steps by day'),
                  ])
                    SizedBox(
                      width: width,
                      child: _MetricGroupLoadingPlaceholder(
                        key: ValueKey(
                          'weekly_metric_group_loading_${group.$1}',
                        ),
                        rows: group.$2,
                        chartId: group.$3,
                        chartTitle: group.$4,
                      ),
                    ),
                  SizedBox(
                    key: const Key('home_weekly_loading_weight_group_slot'),
                    width: constraints.maxWidth,
                    child: const _MetricGroupLoadingPlaceholder(
                      key: ValueKey('weekly_metric_group_loading_weight'),
                      rows: 4,
                      chartId: 'weight',
                      chartTitle: 'Weight by day',
                    ),
                  ),
                ],
              );
            },
          ),
        ] else if (data == null)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: SizedBox.square(
                        dimension: AppSizes.compactIconWell,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.errorContainer,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                          ),
                          child: Icon(
                            Icons.cloud_off_outlined,
                            size: AppIconSizes.standard,
                            color: colors.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Weekly summary unavailable',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Weekly activity is unavailable right now.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                TextButton.icon(
                  key: const Key('home_weekly_retry'),
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(
                      AppSizes.minimumTapTarget,
                      AppSizes.minimumTapTarget,
                    ),
                  ),
                  icon: const ExcludeSemantics(
                    child: Icon(
                      Icons.refresh_rounded,
                      size: AppIconSizes.standard,
                    ),
                  ),
                  label: const Text('Retry'),
                ),
              ],
            ),
          )
        else ...[
          if (data.partial) ...[
            Semantics(
              liveRegion: true,
              child: DecoratedBox(
                key: const Key('home_weekly_partial_notice'),
                decoration: BoxDecoration(
                  color: semantic.warningContainer,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  border: Border.all(
                    color: semantic.warning.withValues(alpha: 0.3),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.info_outline,
                          size: AppIconSizes.standard,
                          color: semantic.onWarningContainer,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Some sources are unavailable or reached their query limit.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: semantic.onWarningContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 720;
              final width = wide
                  ? math.max(0.0, constraints.maxWidth - AppSpacing.md) / 2
                  : constraints.maxWidth;
              final workoutSeries = _buildWorkoutChartSeries(data);
              return Wrap(
                key: Key(
                  wide
                      ? 'home_weekly_groups_wide'
                      : 'home_weekly_groups_compact',
                ),
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.md,
                children: [
                  SizedBox(
                    width: width,
                    child: _MetricGroup(
                      title: 'Training',
                      footer: _WeekBars(
                        chartId: 'workouts',
                        title: 'Workouts by day',
                        unitLabel: workoutSeries.unitLabel,
                        seriesColor: colors.primary,
                        startDate: data.from,
                        periodEndDate: data.through,
                        missingLabel: workoutSeries.missingLabel,
                        partialNotice: workoutSeries.partialNotice,
                        values: workoutSeries.values,
                      ),
                      children: [
                        _Metric(
                          label: 'Strength',
                          value: _count(
                            data.completedStrengthWorkouts,
                            'workout',
                            'workouts',
                          ),
                        ),
                        _Metric(
                          label: 'Cardio',
                          value: _count(
                            data.cardioActivities,
                            'session',
                            'sessions',
                          ),
                        ),
                        _Metric(
                          label: 'Active days',
                          value: data.activeDays == null
                              ? 'Unavailable'
                              : '${_groupInteger(data.activeDays!)} of ${_groupInteger(data.days.length)} days',
                        ),
                        _Metric(
                          label: 'Recorded strength + cardio',
                          value: data.workoutDurationSeconds == null
                              ? (!data.workoutsAvailable ||
                                        !data.cardioAvailable
                                    ? 'Unavailable'
                                    : 'Not recorded')
                              : _duration(data.workoutDurationSeconds!),
                        ),
                        _Metric(
                          label: 'Strength duration',
                          value: data.strengthDurationSeconds == null
                              ? (data.workoutsAvailable
                                    ? 'Not recorded'
                                    : 'Unavailable')
                              : _duration(data.strengthDurationSeconds!),
                        ),
                        _Metric(
                          label: 'Cardio duration',
                          value: data.cardioDurationSeconds == null
                              ? (data.cardioAvailable
                                    ? 'Not recorded'
                                    : 'Unavailable')
                              : _duration(data.cardioDurationSeconds!),
                        ),
                        _Metric(
                          label: 'Cardio distance',
                          value: _cardioDistanceLabel(data),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _MetricGroup(
                      title: 'Nutrition',
                      footer: _WeekBars(
                        chartId: 'calories',
                        title: 'Calories by day',
                        unitLabel: 'kcal',
                        seriesColor: colors.tertiary,
                        startDate: data.from,
                        periodEndDate: data.through,
                        missingLabel: data.nutritionAvailable
                            ? (data.nutritionPartial
                                  ? 'not fully loaded'
                                  : 'no meals recorded')
                            : 'unavailable',
                        partialNotice:
                            data.nutritionAvailable && data.nutritionPartial
                            ? 'Nutrition data is not fully loaded for this period.'
                            : null,
                        values: data.days
                            .map((day) => day.consumedCaloriesKcal?.round())
                            .toList(),
                      ),
                      children: [
                        _Metric(
                          label: data.nutritionPartial
                              ? 'Calories subtotal'
                              : 'Calories total',
                          value: !data.nutritionAvailable
                              ? 'Unavailable'
                              : data.consumedCaloriesKcal == null
                              ? 'Not recorded'
                              : '${_groupInteger(data.consumedCaloriesKcal!.round())} kcal · avg ${_groupInteger(data.averageCaloriesOnAvailableDays!.round())}',
                        ),
                        _Metric(
                          label: 'Nutrition days',
                          value:
                              '${_groupInteger(data.nutritionRecordedDays)} recorded',
                        ),
                        _Metric(
                          label: data.nutritionPartial
                              ? 'Protein subtotal'
                              : 'Protein total',
                          value: _grams(
                            data.proteinG,
                            available: data.nutritionAvailable,
                          ),
                        ),
                        _Metric(
                          label: data.nutritionPartial
                              ? 'Carbs subtotal'
                              : 'Carbs total',
                          value: _grams(
                            data.carbohydratesG,
                            available: data.nutritionAvailable,
                          ),
                        ),
                        _Metric(
                          label: data.nutritionPartial
                              ? 'Fat subtotal'
                              : 'Fat total',
                          value: _grams(
                            data.fatG,
                            available: data.nutritionAvailable,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _MetricGroup(
                      title: 'Hydration',
                      footer: _WeekBars(
                        chartId: 'hydration',
                        title: 'Water by day (ml)',
                        unitLabel: 'ml',
                        seriesColor: AppColors.dataBlueOf(theme.brightness),
                        startDate: data.from,
                        periodEndDate: data.through,
                        missingLabel: data.hydrationAvailable
                            ? (data.hydrationPartial
                                  ? 'not fully loaded'
                                  : 'not recorded')
                            : 'unavailable',
                        partialNotice:
                            data.hydrationAvailable && data.hydrationPartial
                            ? 'Water data is not fully loaded for this period.'
                            : null,
                        values: data.days
                            .map((day) => day.hydrationMl)
                            .toList(),
                      ),
                      children: [
                        _Metric(
                          label: data.hydrationPartial
                              ? 'Water subtotal'
                              : 'Water total',
                          value: data.hydrationMl == null
                              ? (data.hydrationAvailable
                                    ? 'Not recorded'
                                    : 'Unavailable')
                              : '${_water(data.hydrationMl!)} · avg ${_water(data.averageHydrationOnRecordedDays!.round())}',
                        ),
                        _Metric(
                          label: 'Water days',
                          value:
                              '${_groupInteger(data.hydrationRecordedDays)} recorded${!data.hydrationGoalAvailable
                                  ? ' · goal unavailable'
                                  : data.hydrationGoalMl == null
                                  ? ' · no goal set'
                                  : ' · ${data.hydrationGoalAchievedDays}/${data.hydrationGoalEvaluableDays} reached'}',
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _MetricGroup(
                      title: 'Steps',
                      footer: _WeekBars(
                        chartId: 'steps',
                        title: 'Steps by day',
                        unitLabel: 'steps',
                        seriesColor: colors.secondary,
                        startDate: data.from,
                        periodEndDate: data.through,
                        missingLabel: data.stepsAvailable
                            ? (data.stepsPartial
                                  ? 'not fully loaded'
                                  : 'not recorded')
                            : 'unavailable',
                        partialNotice: data.stepsAvailable && data.stepsPartial
                            ? 'Steps data is not fully loaded for this period.'
                            : null,
                        values: data.days.map((day) => day.steps).toList(),
                      ),
                      children: [
                        _Metric(
                          label: 'Steps total',
                          value: data.steps == null
                              ? (data.stepsAvailable
                                    ? 'Not recorded'
                                    : 'Unavailable')
                              : '${_groupInteger(data.steps!)} · avg ${_groupInteger(data.averageStepsOnRecordedDays!.round())}',
                        ),
                        _Metric(
                          label: 'Step days',
                          value:
                              '${_groupInteger(data.stepsRecordedDays)} recorded${!data.stepsGoalAvailable
                                  ? ' · goal unavailable'
                                  : data.stepsGoal == null
                                  ? ' · no goal set'
                                  : ' · ${data.stepsGoalAchievedDays}/${data.stepsGoalEvaluableDays} reached'}',
                        ),
                        _Metric(
                          label: 'Best step day',
                          value: data.bestSteps == null
                              ? (data.stepsAvailable
                                    ? 'Not recorded'
                                    : 'Unavailable')
                              : '${_groupInteger(data.bestSteps!)} steps · ${_localizedShortDate(context, data.bestStepsDay!)}',
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    key: const Key('home_weekly_weight_group_slot'),
                    width: constraints.maxWidth,
                    child: _MetricGroup(
                      title: 'Weight',
                      footer: _WeeklyWeightChart(
                        startDate: data.from,
                        periodEndDate: data.through,
                        values: data.days
                            .map((day) => day.latestWeightKg)
                            .toList(),
                        available: data.weightAvailable,
                        partialNotice:
                            data.weightAvailable && data.weightPartial
                            ? 'Weight measurements are not fully loaded for this period.'
                            : null,
                      ),
                      children: [
                        _Metric(
                          label: 'Weight change',
                          value: _weightChangeLabel(data),
                        ),
                        _Metric(
                          label: 'Weight range',
                          value: data.minimumWeightKg == null
                              ? (data.weightAvailable
                                    ? 'Not recorded'
                                    : 'Unavailable')
                              : _weightRangeLabel(
                                  data.minimumWeightKg!,
                                  data.maximumWeightKg!,
                                ),
                        ),
                        _Metric(
                          label: 'Weight first → latest',
                          value: data.firstWeightKg == null
                              ? (data.weightAvailable
                                    ? 'Not recorded'
                                    : 'Unavailable')
                              : '${_formatDecimal(data.firstWeightKg!)} → ${_formatDecimal(data.latestWeightKg!)} kg',
                        ),
                        _Metric(
                          label: 'Weight',
                          value: data.weightMeasurements == null
                              ? (data.weightAvailable
                                    ? 'Not recorded'
                                    : 'Unavailable')
                              : _count(
                                  data.weightMeasurements,
                                  'measurement',
                                  'measurements',
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          if (loading)
            const Padding(
              padding: EdgeInsets.only(top: AppSpacing.sm),
              child: LinearProgressIndicator(
                semanticsLabel: 'Refreshing weekly activity',
              ),
            ),
        ],
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces = _weeklySurfaces(theme);
    return Semantics(
      container: true,
      label: '$label: $value',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces.raised,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(value, style: AppTypography.metricSmall(theme.brightness)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricGroup extends StatelessWidget {
  const _MetricGroup({
    required this.title,
    required this.children,
    this.footer,
  });

  final String title;
  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppCard(
      child: Column(
        key: ValueKey('weekly_metric_group_${title.toLowerCase()}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: SizedBox.square(
                  dimension: AppSizes.compactIconWell,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: Icon(
                      _groupIcon(title),
                      size: AppIconSizes.standard,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = switch (constraints.maxWidth) {
                < 400 => 1,
                < 650 => 2,
                < 900 => 3,
                _ => 4,
              };
              final width =
                  math.max(
                    0.0,
                    constraints.maxWidth - AppSpacing.sm * (columns - 1),
                  ) /
                  columns;
              return Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final child in children)
                    SizedBox(width: width, child: child),
                ],
              );
            },
          ),
          if (footer != null) ...[
            const SizedBox(height: AppSpacing.md),
            Divider(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: AppSpacing.md),
            footer!,
          ],
        ],
      ),
    );
  }

  IconData _groupIcon(String value) => switch (value) {
    'Training' => Icons.fitness_center_outlined,
    'Nutrition' => Icons.restaurant_outlined,
    'Hydration' => Icons.water_drop_outlined,
    'Steps' => Icons.directions_walk_outlined,
    'Weight' => Icons.monitor_weight_outlined,
    _ => Icons.insights_outlined,
  };
}

class _ChartHeader extends StatelessWidget {
  const _ChartHeader({
    required this.title,
    required this.subtitle,
    required this.unitLabel,
    required this.seriesColor,
  });

  final String title;
  final String subtitle;
  final String unitLabel;
  final Color seriesColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
            const SizedBox(width: AppSpacing.sm),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: seriesColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  unitLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ChartPartialNotice extends StatelessWidget {
  const _ChartPartialNotice({required this.chartId, required this.message});

  final String chartId;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = _weeklySemantics(theme);
    return Semantics(
      container: true,
      child: DecoratedBox(
        key: ValueKey('weekly_chart_partial_$chartId'),
        decoration: BoxDecoration(
          color: semantic.warningContainer.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(AppRadii.compact),
          border: Border.all(color: semantic.warning.withValues(alpha: 0.28)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: 6,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.info_outline,
                  size: AppIconSizes.small,
                  color: semantic.onWarningContainer,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: semantic.onWarningContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeekBars extends StatelessWidget {
  const _WeekBars({
    required this.chartId,
    required this.title,
    required this.unitLabel,
    required this.seriesColor,
    required this.values,
    required this.missingLabel,
    required this.startDate,
    required this.periodEndDate,
    this.partialNotice,
  });

  final String chartId;
  final String title;
  final String unitLabel;
  final Color seriesColor;
  final List<num?> values;
  final String missingLabel;
  final DateTime startDate;
  final DateTime periodEndDate;
  final String? partialNotice;

  @override
  Widget build(BuildContext context) {
    final maxValue = values.whereType<num>().fold<num>(
      0,
      (max, value) => value > max ? value : max,
    );
    final colors = Theme.of(context).colorScheme;
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1, 2)
        .toDouble();
    final chartHeight = 138 * textScale;
    final maxBarHeight = 72 * textScale;
    final hasValues = values.any((value) => value != null);
    final semanticsBuffer = StringBuffer('$title: ');
    if (partialNotice != null) {
      semanticsBuffer.write('$partialNotice ');
    }
    semanticsBuffer.write(
      values
          .asMap()
          .entries
          .map((entry) {
            final date = _calendarDate(startDate)
                .add(Duration(days: entry.key));
            final dayStatus = _isPeriodEnd(date, periodEndDate)
                ? 'Today · '
                : '';
            final value = entry.value == null
                ? missingLabel
                : '${_exactChartValue(entry.value!)} $unitLabel';
            return '${_localizedShortDate(context, date)} $dayStatus$value';
          })
          .join(', '),
    );
    return Semantics(
      container: true,
      key: ValueKey('weekly_chart_$chartId'),
      label: semanticsBuffer.toString(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ChartHeader(
            title: title,
            subtitle: 'Daily values · bars compare days within this chart',
            unitLabel: unitLabel,
            seriesColor: seriesColor,
          ),
          if (partialNotice != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _ChartPartialNotice(chartId: chartId, message: partialNotice!),
          ],
          if (!hasValues) ...[
            const SizedBox(height: AppSpacing.sm),
            _EmptyChartNotice(message: _emptyChartMessage(missingLabel)),
          ] else ...[
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final slotWidth = values.isEmpty
                    ? constraints.maxWidth
                    : constraints.maxWidth / values.length;
                final compactLabels = slotWidth < 52;
                return SizedBox(
                  height: chartHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < values.length; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1),
                            child: _WeekBarDay(
                              chartId: chartId,
                              index: i,
                              date: _calendarDate(startDate)
                                  .add(Duration(days: i)),
                              value: values[i],
                              missingLabel: missingLabel,
                              unitLabel: unitLabel,
                              compactLabels: compactLabels,
                              isPeriodEnd: _isPeriodEnd(
                                _calendarDate(startDate).add(Duration(days: i)),
                                periodEndDate,
                              ),
                              maxValue: maxValue,
                              maxBarHeight: maxBarHeight,
                              textScale: textScale,
                              seriesColor: seriesColor,
                              colors: colors,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _WeekBarDay extends StatelessWidget {
  const _WeekBarDay({
    required this.chartId,
    required this.index,
    required this.date,
    required this.value,
    required this.missingLabel,
    required this.unitLabel,
    required this.compactLabels,
    required this.isPeriodEnd,
    required this.maxValue,
    required this.maxBarHeight,
    required this.textScale,
    required this.seriesColor,
    required this.colors,
  });

  final String chartId;
  final int index;
  final DateTime date;
  final num? value;
  final String missingLabel;
  final String unitLabel;
  final bool compactLabels;
  final bool isPeriodEnd;
  final num maxValue;
  final double maxBarHeight;
  final double textScale;
  final Color seriesColor;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    final barHeight = value == null
        ? 0.0
        : maxValue == 0
        ? 3.0
        : (value! / maxValue * maxBarHeight).clamp(3, maxBarHeight).toDouble();
    final valueText = value == null
        ? '—'
        : (compactLabels || value!.abs() >= 10000)
        ? _compactChartValue(value!)
        : _exactChartValue(value!);
    final exactText = value == null
        ? missingLabel
        : '${_exactChartValue(value!)} $unitLabel';
    final tooltip = _dayTooltip(
      context,
      date: date,
      isPeriodEnd: isPeriodEnd,
      detail: exactText,
    );

    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        label: tooltip,
        child: ExcludeSemantics(
          child: DecoratedBox(
            key: ValueKey('weekly_chart_${chartId}_day_$index'),
            decoration: BoxDecoration(
              color: isPeriodEnd ? colors.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadii.compact),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 1,
                vertical: AppSpacing.xs,
              ),
              child: Column(
                children: [
                  SizedBox(
                    height: 18 * textScale,
                    child: Align(
                      alignment: Alignment.center,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          valueText,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: value == null
                                    ? colors.onSurfaceVariant
                                    : colors.onSurface,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: value == null
                          ? const SizedBox.shrink()
                          : Container(
                              key: ValueKey(
                                'weekly_chart_${chartId}_bar_$index',
                              ),
                              height: barHeight,
                              width: 13,
                              decoration: BoxDecoration(
                                color: seriesColor,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.compact,
                                ),
                              ),
                            ),
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _weekday(date.weekday - 1),
                      maxLines: 1,
                      softWrap: false,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: isPeriodEnd
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVariant,
                        fontWeight: isPeriodEnd ? FontWeight.w700 : null,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 13 * textScale,
                    child: isPeriodEnd
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Today',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: colors.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WeeklyWeightChart extends StatelessWidget {
  const _WeeklyWeightChart({
    required this.startDate,
    required this.periodEndDate,
    required this.values,
    required this.available,
    this.partialNotice,
  });

  final DateTime startDate;
  final DateTime periodEndDate;
  final List<double?> values;
  final bool available;
  final String? partialNotice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final missingLabel = available
        ? (partialNotice != null ? 'not fully loaded' : 'not measured')
        : 'unavailable';
    final recorded = values.whereType<double>().toList();
    final hasValues = recorded.isNotEmpty;
    final scale = hasValues ? _computeWeightScale(recorded) : null;
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1, 2)
        .toDouble();
    final axisWidth = (54 * textScale).clamp(54.0, 96.0).toDouble();
    final plotHeight = 112 * textScale;
    const plotTop = 10.0;
    const plotBottom = 10.0;

    final semanticsBuffer = StringBuffer('Weight by day: ');
    if (partialNotice != null) {
      semanticsBuffer.write('$partialNotice ');
    }
    if (scale != null) {
      semanticsBuffer.write(
        'Focused scale ${_formatDecimal(scale.low)} to ${_formatDecimal(scale.high)} kg. ',
      );
    }
    semanticsBuffer.write(
      values
          .asMap()
          .entries
          .map((entry) {
            final date = _calendarDate(startDate)
                .add(Duration(days: entry.key));
            final dayStatus = _isPeriodEnd(date, periodEndDate)
                ? 'Today · '
                : '';
            final value = entry.value == null
                ? missingLabel
                : '${_formatDecimal(entry.value!, maxDecimals: 2)} kg';
            return '${_localizedShortDate(context, date)} $dayStatus$value';
          })
          .join(', '),
    );

    return Semantics(
      container: true,
      key: const Key('weekly_chart_weight'),
      label: semanticsBuffer.toString(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ChartHeader(
            title: 'Weight by day',
            subtitle: hasValues
                ? 'Recorded values only · focused scale · no interpolation'
                : 'Recorded values only · no interpolation',
            unitLabel: 'kg',
            seriesColor: colors.primary,
          ),
          if (partialNotice != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _ChartPartialNotice(chartId: 'weight', message: partialNotice!),
          ],
          if (!hasValues) ...[
            const SizedBox(height: AppSpacing.sm),
            _EmptyChartNotice(message: _emptyChartMessage(missingLabel)),
          ] else ...[
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final maxAxisWidth = constraints.maxWidth * 0.36;
                final resolvedAxisWidth = math.min(
                  axisWidth,
                  math.max(36.0, maxAxisWidth),
                );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: resolvedAxisWidth,
                      height: plotHeight,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final tick in [
                            scale!.high,
                            scale.mid,
                            scale.low,
                          ])
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                '${_formatDecimal(tick)} kg',
                                maxLines: 1,
                                softWrap: false,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: plotHeight,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: CustomPaint(
                                    painter: _WeightRangePainter(
                                      values: values,
                                      low: scale.low,
                                      high: scale.high,
                                      plotTop: plotTop,
                                      plotBottom: plotBottom,
                                      pointColor: colors.primary,
                                      gridColor: colors.outlineVariant,
                                      surfaceColor: colors.surface,
                                    ),
                                  ),
                                ),
                                Positioned.fill(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (var i = 0; i < values.length; i++)
                                        Expanded(
                                          child: _WeightDaySlot(
                                            index: i,
                                            date: _calendarDate(startDate)
                                                .add(Duration(days: i)),
                                            value: values[i],
                                            missingLabel: missingLabel,
                                            isPeriodEnd: _isPeriodEnd(
                                              _calendarDate(startDate)
                                                  .add(Duration(days: i)),
                                              periodEndDate,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Row(
                            children: [
                              for (var i = 0; i < values.length; i++)
                                Expanded(
                                  child: _WeightDayLabel(
                                    date: _calendarDate(startDate)
                                        .add(Duration(days: i)),
                                    isPeriodEnd: _isPeriodEnd(
                                      _calendarDate(startDate)
                                          .add(Duration(days: i)),
                                      periodEndDate,
                                    ),
                                    textScale: textScale,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                if (scale != null)
                  Text(
                    'Displayed range: ${_formatDecimal(scale.low)}–${_formatDecimal(scale.high)} kg',
                    key: const Key('weekly_weight_chart_range'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                Text(
                  recorded.length == 1
                      ? 'One measurement recorded. Add another to track change.'
                      : 'User-recorded values; gaps have no fabricated entries.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _WeightDaySlot extends StatelessWidget {
  const _WeightDaySlot({
    required this.index,
    required this.date,
    required this.value,
    required this.missingLabel,
    required this.isPeriodEnd,
  });

  final int index;
  final DateTime date;
  final double? value;
  final String missingLabel;
  final bool isPeriodEnd;

  @override
  Widget build(BuildContext context) {
    final exactText = value == null
        ? missingLabel
        : '${_formatDecimal(value!, maxDecimals: 2)} kg';
    final tooltip = _dayTooltip(
      context,
      date: date,
      isPeriodEnd: isPeriodEnd,
      detail: exactText,
    );
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        key: ValueKey('weekly_chart_weight_day_$index'),
        label: tooltip,
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _WeightDayLabel extends StatelessWidget {
  const _WeightDayLabel({
    required this.date,
    required this.isPeriodEnd,
    required this.textScale,
  });

  final DateTime date;
  final bool isPeriodEnd;
  final double textScale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isPeriodEnd ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadii.compact),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _weekday(date.weekday - 1),
                maxLines: 1,
                softWrap: false,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isPeriodEnd
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                  fontWeight: isPeriodEnd ? FontWeight.w700 : null,
                ),
              ),
            ),
            SizedBox(
              height: 13 * textScale,
              child: isPeriodEnd
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Today',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _WeightRangePainter extends CustomPainter {
  const _WeightRangePainter({
    required this.values,
    required this.low,
    required this.high,
    required this.plotTop,
    required this.plotBottom,
    required this.pointColor,
    required this.gridColor,
    required this.surfaceColor,
  });

  final List<double?> values;
  final double low;
  final double high;
  final double plotTop;
  final double plotBottom;
  final Color pointColor;
  final Color gridColor;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;
    final usableHeight = math.max(1.0, size.height - plotTop - plotBottom);
    final span = math.max(0.0001, high - low);

    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (var line = 0; line < 3; line++) {
      final y = plotTop + usableHeight * line / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final slotWidth = size.width / values.length;
    final tickPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (var i = 0; i < values.length; i++) {
      final x = slotWidth * (i + 0.5);
      canvas.drawLine(
        Offset(x, plotTop),
        Offset(x, size.height - plotBottom),
        tickPaint,
      );
    }

    final linkPaint = Paint()
      ..color = pointColor.withValues(alpha: 0.55)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    // Draw connecting segments only between adjacent recorded days so missing
    // days are never visually interpolated.
    Offset? previousPoint;
    int? previousIndex;
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) {
        previousPoint = null;
        previousIndex = null;
        continue;
      }
      final x = slotWidth * (i + 0.5);
      final normalized = ((v - low) / span).clamp(0.0, 1.0);
      final y = size.height - plotBottom - normalized * usableHeight;
      final point = Offset(x, y);
      if (previousPoint != null && previousIndex == i - 1) {
        canvas.drawLine(previousPoint, point, linkPaint);
      }
      points.add(point);
      previousPoint = point;
      previousIndex = i;
    }

    final ringPaint = Paint()
      ..color = surfaceColor
      ..style = PaintingStyle.fill;
    final dotPaint = Paint()
      ..color = pointColor
      ..style = PaintingStyle.fill;
    for (final point in points) {
      canvas.drawCircle(point, 6, ringPaint);
      canvas.drawCircle(point, 4.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _WeightRangePainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.low != low ||
      oldDelegate.high != high ||
      oldDelegate.plotTop != plotTop ||
      oldDelegate.plotBottom != plotBottom ||
      oldDelegate.pointColor != pointColor ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.surfaceColor != surfaceColor;
}

class _EmptyChartNotice extends StatelessWidget {
  const _EmptyChartNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _weeklySurfaces(theme);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surfaces.raised,
        borderRadius: BorderRadius.circular(AppRadii.compact),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.info_outline,
                size: AppIconSizes.small,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricGroupLoadingPlaceholder extends StatelessWidget {
  const _MetricGroupLoadingPlaceholder({
    required this.rows,
    required this.chartId,
    required this.chartTitle,
    super.key,
  });

  final int rows;
  final String chartId;
  final String chartTitle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox.square(
                      dimension: AppSizes.compactIconWell,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(AppRadii.control),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: 0.45,
                          child: SizedBox(
                            height: 16,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.compact,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                for (var i = 0; i < rows; i++) ...[
                  SizedBox(
                    height: 44,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                    ),
                  ),
                  if (i != rows - 1) const SizedBox(height: AppSpacing.sm),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(
            height: 1,
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: AppSpacing.md),
          _WeeklyChartLoadingPlaceholder(chartId: chartId, title: chartTitle),
        ],
      ),
    );
  }
}

class _WeeklyChartLoadingPlaceholder extends StatelessWidget {
  const _WeeklyChartLoadingPlaceholder({
    required this.chartId,
    required this.title,
  });

  final String chartId;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      key: ValueKey('weekly_chart_loading_$chartId'),
      label: 'Loading $title chart',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: SizedBox(
                        height: 40,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(
                              AppRadii.compact,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

final class _WorkoutChartSeries {
  const _WorkoutChartSeries({
    required this.values,
    required this.unitLabel,
    required this.missingLabel,
    required this.partialNotice,
  });

  final List<int?> values;
  final String unitLabel;
  final String missingLabel;
  final String? partialNotice;
}

_WorkoutChartSeries _buildWorkoutChartSeries(HomeDashboardWeeklySummary data) {
  final strengthOk = data.workoutsAvailable;
  final cardioOk = data.cardioAvailable;
  if (!strengthOk && !cardioOk) {
    return _WorkoutChartSeries(
      values: List<int?>.filled(data.days.length, null),
      unitLabel: 'sessions',
      missingLabel: 'unavailable',
      partialNotice: null,
    );
  }
  if (strengthOk && !cardioOk) {
    return _WorkoutChartSeries(
      values: data.days.map((d) => d.completedStrengthWorkouts).toList(),
      unitLabel: 'strength',
      missingLabel: data.workoutsPartial
          ? 'not fully loaded'
          : 'no strength workouts recorded',
      partialNotice: data.workoutsPartial
          ? 'Showing strength only (incomplete); cardio data is unavailable.'
          : 'Showing strength only; cardio data is unavailable.',
    );
  }
  if (!strengthOk && cardioOk) {
    return _WorkoutChartSeries(
      values: data.days.map((d) => d.cardioActivities).toList(),
      unitLabel: 'cardio',
      missingLabel: data.cardioPartial
          ? 'not fully loaded'
          : 'no cardio sessions recorded',
      partialNotice: data.cardioPartial
          ? 'Showing cardio only (incomplete); strength data is unavailable.'
          : 'Showing cardio only; strength data is unavailable.',
    );
  }
  var hadMixedDay = false;
  final values = data.days.map((d) {
    final s = d.completedStrengthWorkouts;
    final c = d.cardioActivities;
    if (s == null && c == null) return null;
    if (s == null || c == null) {
      hadMixedDay = true;
      return (s ?? 0) + (c ?? 0);
    }
    return s + c;
  }).toList();
  final String? notice;
  if (data.workoutsPartial && data.cardioPartial) {
    notice = 'Strength and cardio data are not fully loaded for this period.';
  } else if (data.workoutsPartial) {
    notice = 'Strength data is not fully loaded for this period.';
  } else if (data.cardioPartial) {
    notice = 'Cardio data is not fully loaded for this period.';
  } else if (hadMixedDay) {
    notice = 'Some days are missing one workout source.';
  } else {
    notice = null;
  }
  return _WorkoutChartSeries(
    values: values,
    unitLabel: 'sessions',
    missingLabel: (data.workoutsPartial || data.cardioPartial)
        ? 'not fully loaded'
        : 'no workouts recorded',
    partialNotice: notice,
  );
}

final class _WeightScale {
  const _WeightScale({
    required this.low,
    required this.mid,
    required this.high,
  });

  final double low;
  final double mid;
  final double high;
}

_WeightScale _computeWeightScale(List<double> recorded) {
  final minVal = recorded.reduce(math.min);
  final maxVal = recorded.reduce(math.max);
  final span = maxVal - minVal;
  final padding = span == 0 ? 0.5 : math.max(0.5, span * 0.2);
  final low = minVal - padding;
  final high = maxVal + padding;
  return _WeightScale(low: low, mid: (low + high) / 2, high: high);
}

String _emptyChartMessage(String missingLabel) => switch (missingLabel) {
  'unavailable' => 'This metric is unavailable for this period.',
  'not fully loaded' => 'Values are not fully available for this period.',
  'no meals recorded' => 'No meals were recorded in this period.',
  'no strength workouts recorded' =>
    'No strength workouts were recorded in this period.',
  'no cardio sessions recorded' =>
    'No cardio sessions were recorded in this period.',
  'not measured' => 'No weight was measured in this period.',
  _ => 'No daily values were recorded in this period.',
};

String _exactChartValue(num value) => value is int
    ? _groupInteger(value)
    : _formatDecimal(value.toDouble(), maxDecimals: 2);

String _compactChartValue(num value) {
  final abs = value.abs();
  if (abs >= 1000000) {
    return '${_formatDecimal(value / 1000000, maxDecimals: 1)}M';
  }
  if (abs >= 1000) {
    return '${_formatDecimal(value / 1000, maxDecimals: 1)}k';
  }
  return _exactChartValue(value);
}

bool _isPeriodEnd(DateTime date, DateTime periodEndDate) =>
    date.year == periodEndDate.year &&
    date.month == periodEndDate.month &&
    date.day == periodEndDate.day;

DateTime _calendarDate(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String _localizedDate(BuildContext context, DateTime value) =>
    MaterialLocalizations.of(context).formatMediumDate(_calendarDate(value));

String _localizedShortDate(BuildContext context, DateTime value) =>
    MaterialLocalizations.of(context).formatShortDate(_calendarDate(value));

String _dayTooltip(
  BuildContext context, {
  required DateTime date,
  required bool isPeriodEnd,
  required String detail,
}) => [
  if (isPeriodEnd) 'Today',
  _fullWeekday(date.weekday - 1),
  _localizedShortDate(context, date),
  detail,
].join(' · ');
String _weekday(int index) =>
    const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'][index];
String _fullWeekday(int index) => const [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
][index];
String _count(int? value, String singular, String plural) => value == null
    ? 'Unavailable'
    : '${_groupInteger(value)} ${value == 1 ? singular : plural}';
String _grams(double? value, {bool available = true}) => value == null
    ? (available ? 'Not recorded' : 'Unavailable')
    : '${_groupInteger(value.round())} g';
String _duration(int seconds) =>
    '${_groupInteger(seconds ~/ 3600)}h ${(seconds % 3600) ~/ 60}m';

String _groupInteger(int value) {
  final digits = value.abs().toString();
  final result = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) result.write(',');
    result.write(digits[index]);
  }
  return value < 0 ? '-$result' : result.toString();
}

String _formatDecimal(double value, {int maxDecimals = 1}) {
  final rounded = value.toStringAsFixed(maxDecimals);
  final parts = rounded.split('.');
  final whole = int.parse(parts[0]);
  final groupedWhole = _groupInteger(whole.abs());
  final negative =
      value < 0 &&
      (whole != 0 || (parts.length > 1 && int.parse(parts[1]) != 0));
  final prefix = negative ? '-' : '';
  if (parts.length == 1) return '$prefix$groupedWhole';
  var fraction = parts[1];
  while (fraction.endsWith('0')) {
    fraction = fraction.substring(0, fraction.length - 1);
  }
  return fraction.isEmpty
      ? '$prefix$groupedWhole'
      : '$prefix$groupedWhole.$fraction';
}

String _water(int milliliters) => milliliters >= 1000
    ? '${_formatDecimal(milliliters / 1000, maxDecimals: 2)} L'
    : '${_groupInteger(milliliters)} ml';

String _cardioDistanceLabel(HomeDashboardWeeklySummary data) {
  final distance = data.cardioDistanceKm;
  if (distance == null) {
    return data.cardioAvailable ? 'Not recorded' : 'Unavailable';
  }
  final base = '${_formatDecimal(distance, maxDecimals: 2)} km';
  final total = data.cardioActivities;
  final recorded = data.cardioDistanceRecordedActivities;
  if (total != null && recorded > 0 && recorded < total) {
    return '$base (${_groupInteger(recorded)} of ${_groupInteger(total)} recorded)';
  }
  return base;
}

String _weightChangeLabel(HomeDashboardWeeklySummary data) {
  final count = data.weightMeasurements;
  if (count == null) {
    return data.weightAvailable ? 'Not enough records' : 'Unavailable';
  }
  if (count < 2 || data.netWeightChangeKg == null) {
    return 'Not enough records';
  }
  final change = data.netWeightChangeKg!;
  if (change.abs() < 0.05) return '0 kg';
  final sign = change > 0 ? '+' : '-';
  return '$sign${_formatDecimal(change.abs(), maxDecimals: 1)} kg';
}

String _weightRangeLabel(double minKg, double maxKg) {
  if ((maxKg - minKg).abs() < 0.05) {
    return '${_formatDecimal(minKg)} kg';
  }
  return '${_formatDecimal(minKg)}–${_formatDecimal(maxKg)} kg';
}
