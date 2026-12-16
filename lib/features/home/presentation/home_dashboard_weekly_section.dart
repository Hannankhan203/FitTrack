import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/home_dashboard.dart';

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
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox.square(
                dimension: 40,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.calendar_view_week_outlined,
                    color: theme.colorScheme.onPrimaryContainer,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Weekly activity', style: theme.textTheme.titleLarge),
                    Text(
                      'Week-to-date overview',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (data == null && loading) ...[
            const LinearProgressIndicator(
              semanticsLabel: 'Loading weekly activity',
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: List.generate(
                18,
                (_) => SizedBox(
                  width: 145,
                  height: 42,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ),
            for (final chart in [
              ('steps', 'Steps by day'),
              ('hydration', 'Water by day'),
              ('calories', 'Calories by day'),
              ('workouts', 'Workouts by day'),
            ]) ...[
              const SizedBox(height: AppSpacing.md),
              _WeeklyChartLoadingPlaceholder(
                chartId: chart.$1,
                title: chart.$2,
              ),
            ],
          ] else if (data == null)
            Row(
              children: [
                const Expanded(
                  child: Text('Weekly activity is unavailable right now.'),
                ),
                TextButton.icon(
                  key: const Key('home_weekly_retry'),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry'),
                ),
              ],
            )
          else ...[
            Text(
              '${_date(data.from)} – ${_date(data.through)} · Week to date · ongoing',
            ),
            if (data.partial)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'Some sources are unavailable or reached their query limit.',
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MetricGroup(
                  title: 'Training',
                  children: [
                    _Metric(
                      label: 'Strength',
                      value: _count(data.completedStrengthWorkouts, 'workouts'),
                    ),
                    _Metric(
                      label: 'Cardio',
                      value: _count(data.cardioActivities, 'sessions'),
                    ),
                    _Metric(
                      label: 'Active days',
                      value: data.activeDays?.toString() ?? 'Unavailable',
                    ),
                    _Metric(
                      label: 'Consistency',
                      value: data.activeDays == null
                          ? 'Unavailable'
                          : '${data.activeDays}/${data.days.length} active days',
                    ),
                    _Metric(
                      label: 'Recorded strength + cardio',
                      value: data.workoutDurationSeconds == null
                          ? 'Unavailable'
                          : _duration(data.workoutDurationSeconds!),
                    ),
                  ],
                ),
                _MetricGroup(
                  title: 'Nutrition',
                  children: [
                    _Metric(
                      label: data.nutritionPartial
                          ? 'Calories subtotal'
                          : 'Calories total',
                      value: !data.nutritionAvailable
                          ? 'Unavailable'
                          : data.consumedCaloriesKcal == null
                          ? 'Not recorded'
                          : '${data.consumedCaloriesKcal!.round()} kcal · avg ${data.averageCaloriesOnAvailableDays!.round()}',
                    ),
                    _Metric(
                      label: 'Nutrition days',
                      value: '${data.nutritionRecordedDays} recorded',
                    ),
                    _Metric(
                      label: data.nutritionPartial
                          ? 'Protein subtotal'
                          : 'Protein total',
                      value: _grams(data.proteinG),
                    ),
                    _Metric(
                      label: data.nutritionPartial
                          ? 'Carbs subtotal'
                          : 'Carbs total',
                      value: _grams(data.carbohydratesG),
                    ),
                    _Metric(
                      label: data.nutritionPartial
                          ? 'Fat subtotal'
                          : 'Fat total',
                      value: _grams(data.fatG),
                    ),
                  ],
                ),
                _MetricGroup(
                  title: 'Hydration',
                  children: [
                    _Metric(
                      label: data.hydrationPartial
                          ? 'Water subtotal'
                          : 'Water total',
                      value: data.hydrationMl == null
                          ? (data.hydrationAvailable
                                ? 'Not recorded'
                                : 'Unavailable')
                          : '${data.hydrationMl} ml · avg ${data.averageHydrationOnRecordedDays!.round()} ml',
                    ),
                    _Metric(
                      label: 'Water days',
                      value:
                          '${data.hydrationRecordedDays} recorded${!data.hydrationGoalAvailable
                              ? ' · goal unavailable'
                              : data.hydrationGoalMl == null
                              ? ' · no goal set'
                              : ' · ${data.hydrationGoalAchievedDays}/${data.hydrationGoalEvaluableDays} reached'}',
                    ),
                  ],
                ),
                _MetricGroup(
                  title: 'Steps',
                  children: [
                    _Metric(
                      label: 'Steps total',
                      value: data.steps == null
                          ? (data.stepsAvailable
                                ? 'Not recorded'
                                : 'Unavailable')
                          : '${data.steps} · avg ${data.averageStepsOnRecordedDays!.round()}',
                    ),
                    _Metric(
                      label: 'Step days',
                      value:
                          '${data.stepsRecordedDays} recorded${!data.stepsGoalAvailable
                              ? ' · goal unavailable'
                              : data.stepsGoal == null
                              ? ' · no goal set'
                              : ' · ${data.stepsGoalAchievedDays}/${data.stepsGoalEvaluableDays} reached'}',
                    ),
                    _Metric(
                      label: 'Best step day',
                      value: data.bestSteps == null
                          ? 'Not recorded'
                          : '${data.bestSteps} steps · ${_date(data.bestStepsDay!)}',
                    ),
                  ],
                ),
                _MetricGroup(
                  title: 'Weight',
                  children: [
                    _Metric(
                      label: 'Weight change',
                      value: data.netWeightChangeKg == null
                          ? 'Not enough records'
                          : '${data.netWeightChangeKg! >= 0 ? '+' : ''}${data.netWeightChangeKg!.toStringAsFixed(1)} kg',
                    ),
                    _Metric(
                      label: 'Weight range',
                      value: data.minimumWeightKg == null
                          ? 'Not recorded'
                          : '${data.minimumWeightKg!.toStringAsFixed(1)}–${data.maximumWeightKg!.toStringAsFixed(1)} kg',
                    ),
                    _Metric(
                      label: 'Weight first → latest',
                      value: data.firstWeightKg == null
                          ? 'Not recorded'
                          : '${data.firstWeightKg!.toStringAsFixed(1)} → ${data.latestWeightKg!.toStringAsFixed(1)} kg',
                    ),
                    _Metric(
                      label: 'Weight',
                      value: data.weightMeasurements == null
                          ? (data.weightAvailable
                                ? 'Not recorded'
                                : 'Unavailable')
                          : '${data.weightMeasurements} measurements',
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            _WeekBars(
              chartId: 'steps',
              title: 'Steps by day',
              unitLabel: 'steps',
              seriesColor: theme.colorScheme.secondary,
              startDate: data.from,
              periodEndDate: data.through,
              missingLabel: data.stepsAvailable
                  ? (data.stepsPartial ? 'not fully loaded' : 'not recorded')
                  : 'unavailable',
              values: data.days.map((day) => day.steps).toList(),
            ),
            const SizedBox(height: AppSpacing.md),
            _WeekBars(
              chartId: 'hydration',
              title: 'Water by day (ml)',
              unitLabel: 'ml',
              seriesColor: theme.colorScheme.primary,
              startDate: data.from,
              periodEndDate: data.through,
              missingLabel: data.hydrationAvailable
                  ? (data.hydrationPartial
                        ? 'not fully loaded'
                        : 'not recorded')
                  : 'unavailable',
              values: data.days.map((day) => day.hydrationMl).toList(),
            ),
            const SizedBox(height: AppSpacing.md),
            _WeekBars(
              chartId: 'calories',
              title: 'Calories by day',
              unitLabel: 'kcal',
              seriesColor: theme.colorScheme.tertiary,
              startDate: data.from,
              periodEndDate: data.through,
              missingLabel: data.nutritionAvailable
                  ? (data.nutritionPartial
                        ? 'not fully loaded'
                        : 'no meals recorded')
                  : 'unavailable',
              values: data.days
                  .map((day) => day.consumedCaloriesKcal?.round())
                  .toList(),
            ),
            const SizedBox(height: AppSpacing.md),
            _WeekBars(
              chartId: 'workouts',
              title: 'Workouts by day',
              unitLabel: 'sessions',
              seriesColor: theme.colorScheme.primary,
              startDate: data.from,
              periodEndDate: data.through,
              missingLabel: data.workoutsAvailable && data.cardioAvailable
                  ? (data.workoutsPartial || data.cardioPartial
                        ? 'not fully loaded'
                        : 'no workouts recorded')
                  : 'unavailable',
              values: List.generate(data.days.length, (index) {
                final d = data.days[index];
                return d.completedStrengthWorkouts == null ||
                        d.cardioActivities == null
                    ? null
                    : d.completedStrengthWorkouts! + d.cardioActivities!;
              }),
            ),
            if (data.weightMeasurements != null &&
                data.weightMeasurements! > 0) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                'Recorded weight measurements (kg)',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              _WeekBars(
                chartId: 'weight',
                title: 'Recorded values only · no interpolation',
                unitLabel: 'kg',
                seriesColor: theme.colorScheme.onSurfaceVariant,
                startDate: data.from,
                periodEndDate: data.through,
                missingLabel: data.weightAvailable
                    ? (data.weightPartial ? 'not fully loaded' : 'not measured')
                    : 'unavailable',
                values: data.days.map((day) => day.latestWeightKg).toList(),
              ),
              Text(
                'Measurements are user-recorded values, not continuous monitoring.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (loading)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.sm),
                child: LinearProgressIndicator(
                  semanticsLabel: 'Refreshing weekly activity',
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '$label: $value',
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: AppTypography.metricSmall(Theme.of(context).brightness),
            ),
          ],
        ),
      ),
    ),
  );
}

class _MetricGroup extends StatelessWidget {
  const _MetricGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          key: ValueKey('weekly_metric_group_${title.toLowerCase()}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(_groupIcon(title), size: 20),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = switch (constraints.maxWidth) {
                  < 400 => 1,
                  < 650 => 2,
                  < 900 => 3,
                  _ => 4,
                };
                final width =
                    (constraints.maxWidth - AppSpacing.sm * (columns - 1)) /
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
          ],
        ),
      ),
    ),
  );

  IconData _groupIcon(String value) => switch (value) {
    'Training' => Icons.fitness_center_outlined,
    'Nutrition' => Icons.restaurant_outlined,
    'Hydration' => Icons.water_drop_outlined,
    'Steps' => Icons.directions_walk_outlined,
    'Weight' => Icons.monitor_weight_outlined,
    _ => Icons.insights_outlined,
  };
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
  });

  final String chartId;
  final String title;
  final String unitLabel;
  final Color seriesColor;
  final List<num?> values;
  final String missingLabel;
  final DateTime startDate;
  final DateTime periodEndDate;

  @override
  Widget build(BuildContext context) {
    final maxValue = values.whereType<num>().fold<num>(
      0,
      (max, value) => value > max ? value : max,
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1, 2)
        .toDouble();
    final chartHeight = 132 * textScale;
    final maxBarHeight = 74 * textScale;
    final hasValues = values.any((value) => value != null);
    return Semantics(
      container: true,
      key: ValueKey('weekly_chart_$chartId'),
      label:
          '$title: ${values.asMap().entries.map((entry) {
            final date = startDate.add(Duration(days: entry.key));
            final dayStatus = _isPeriodEnd(date) ? 'Today · ' : '';
            final value = entry.value == null ? missingLabel : '${_chartValue(entry.value!)} $unitLabel';
            return '${_date(date)} $dayStatus$value';
          }).join(', ')}',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title, style: theme.textTheme.titleSmall),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: seriesColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xs,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.circle, size: 9, color: seriesColor),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            unitLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Daily values · bars compare days within this chart',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (!hasValues) ...[
                const SizedBox(height: AppSpacing.sm),
                _EmptyChartNotice(message: _emptyChartMessage(missingLabel)),
              ],
              const SizedBox(height: AppSpacing.sm),
              SizedBox(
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
                            date: startDate.add(Duration(days: i)),
                            value: values[i],
                            missingLabel: missingLabel,
                            unitLabel: unitLabel,
                            isPeriodEnd: _isPeriodEnd(
                              startDate.add(Duration(days: i)),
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
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isPeriodEnd(DateTime date) =>
      date.year == periodEndDate.year &&
      date.month == periodEndDate.month &&
      date.day == periodEndDate.day;
}

class _WeekBarDay extends StatelessWidget {
  const _WeekBarDay({
    required this.chartId,
    required this.index,
    required this.date,
    required this.value,
    required this.missingLabel,
    required this.unitLabel,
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
    final valueText = value == null ? '—' : _chartValue(value!);
    final unitText = value == null ? missingLabel : '$valueText $unitLabel';
    final tooltip = [
      if (isPeriodEnd) 'Today',
      _fullWeekday(date.weekday - 1),
      _date(date),
      unitText,
    ].join(' · ');

    return Tooltip(
      message: tooltip,
      child: Semantics(
        container: true,
        label: tooltip,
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
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: value == null
                              ? colors.onSurfaceVariant
                              : colors.onSurface,
                          fontWeight: FontWeight.w600,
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
                            key: ValueKey('weekly_chart_${chartId}_bar_$index'),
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
                Text(
                  _weekday(date.weekday - 1),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: isPeriodEnd
                        ? colors.onPrimaryContainer
                        : colors.onSurfaceVariant,
                    fontWeight: isPeriodEnd ? FontWeight.w700 : null,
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
    );
  }
}

class _EmptyChartNotice extends StatelessWidget {
  const _EmptyChartNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 18, color: colors.onSurfaceVariant),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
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
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      key: ValueKey('weekly_chart_loading_$chartId'),
      label: 'Loading $title chart',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 145,
                  height: 16,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(AppRadii.compact),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: SizedBox(
                            height: 48,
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
        ),
      ),
    );
  }
}

String _emptyChartMessage(String missingLabel) => switch (missingLabel) {
  'unavailable' => 'This metric is unavailable for this period.',
  'not fully loaded' => 'Values are not fully available for this period.',
  'no meals recorded' => 'No meals were recorded in this period.',
  'not measured' => 'No weight was measured in this period.',
  _ => 'No daily values were recorded in this period.',
};

String _chartValue(num value) {
  if (value is! int) return value.toString();
  final digits = value.abs().toString();
  final grouped = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) grouped.write(',');
    grouped.write(digits[index]);
  }
  return value < 0 ? '-$grouped' : grouped.toString();
}

String _date(DateTime value) => '${value.month}/${value.day}/${value.year}';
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
String _count(int? value, String unit) =>
    value == null ? 'Unavailable' : '$value $unit';
String _grams(double? value) =>
    value == null ? 'Not recorded' : '${value.round()} g';
String _duration(int seconds) =>
    '${seconds ~/ 3600}h ${(seconds % 3600) ~/ 60}m';
