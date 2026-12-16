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
            for (var i = 0; i < 4; i++) ...[
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                height: 76,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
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
              title: 'Steps by day',
              startDate: data.from,
              missingLabel: data.stepsAvailable
                  ? (data.stepsPartial ? 'not fully loaded' : 'not recorded')
                  : 'unavailable',
              values: data.days.map((day) => day.steps).toList(),
            ),
            const SizedBox(height: AppSpacing.md),
            _WeekBars(
              title: 'Water by day (ml)',
              startDate: data.from,
              missingLabel: data.hydrationAvailable
                  ? (data.hydrationPartial
                        ? 'not fully loaded'
                        : 'not recorded')
                  : 'unavailable',
              values: data.days.map((day) => day.hydrationMl).toList(),
            ),
            const SizedBox(height: AppSpacing.md),
            _WeekBars(
              title: 'Calories by day',
              startDate: data.from,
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
              title: 'Workouts by day',
              startDate: data.from,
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
                title: 'Recorded values only · no interpolation',
                startDate: data.from,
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
    required this.title,
    required this.values,
    required this.missingLabel,
    required this.startDate,
  });

  final String title;
  final List<num?> values;
  final String missingLabel;
  final DateTime startDate;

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
    final chartHeight = 76 * textScale;
    final maxBarHeight = 52 * textScale;
    return Semantics(
      container: true,
      label:
          '$title: ${values.asMap().entries.map((entry) => '${_date(startDate.add(Duration(days: entry.key)))} ${entry.value ?? missingLabel}').join(', ')}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          SizedBox(
            height: chartHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < values.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Tooltip(
                        message:
                            '${_fullWeekday(i)} · ${values[i] ?? missingLabel}',
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: values[i] == null
                                    ? const Text('—')
                                    : Container(
                                        height: maxValue == 0
                                            ? 2
                                            : (values[i]! /
                                                      maxValue *
                                                      maxBarHeight)
                                                  .clamp(2, maxBarHeight)
                                                  .toDouble(),
                                        decoration: BoxDecoration(
                                          color: colors.primary,
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                            Text(
                              _weekday(i),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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
