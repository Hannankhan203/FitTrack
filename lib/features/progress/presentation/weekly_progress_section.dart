import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/weekly_progress_analytics.dart';

class WeeklyProgressSection extends StatelessWidget {
  const WeeklyProgressSection({
    required this.analytics,
    required this.selectedDate,
    required this.currentWeekStart,
    required this.loading,
    required this.error,
    required this.onPrevious,
    required this.onNext,
    required this.onRetry,
    super.key,
  });

  final WeeklyProgressAnalytics? analytics;
  final DateTime selectedDate;
  final DateTime currentWeekStart;
  final bool loading;
  final String? error;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = analytics;
    final comparisonSummary = data?.previous;
    final comparisonDayCount = data?.comparisonDayCount ?? 0;
    final comparisonThrough =
        comparisonSummary == null || comparisonDayCount == 0
        ? null
        : comparisonSummary.from.add(Duration(days: comparisonDayCount - 1));
    final bounds = WeeklyProgressAnalytics.bounds(selectedDate);
    final selectedWeekDate = DateTime(
      bounds.from.year,
      bounds.from.month,
      bounds.from.day,
    );
    final currentWeekDate = DateTime(
      currentWeekStart.year,
      currentWeekStart.month,
      currentWeekStart.day,
    );
    final canNext = selectedWeekDate.isBefore(currentWeekDate);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Weekly progress', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous week',
                onPressed: onPrevious,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    '${_date(bounds.from)} – ${_date(bounds.through)}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next week',
                onPressed: canNext ? onNext : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          if (bounds.through.isBefore(bounds.from.add(const Duration(days: 6))))
            Text(
              'Current week · through today',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          if (data == null && loading)
            const LinearProgressIndicator(
              key: Key('weekly_progress_loading'),
              semanticsLabel: 'Loading weekly progress',
            )
          else if (data == null && error != null)
            Row(
              children: [
                const Expanded(child: Text('Weekly progress is unavailable.')),
                TextButton(onPressed: onRetry, child: const Text('Retry')),
              ],
            )
          else if (data == null)
            const Text('No weekly data is available yet.')
          else ...[
            if (loading)
              const LinearProgressIndicator(
                semanticsLabel: 'Refreshing weekly progress',
              ),
            if (data.current.partial)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'Some weekly sources are partial. Comparisons are withheld for incomplete sources.',
                  key: Key('weekly_progress_partial'),
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            _MetricGroup(
              title: 'Training',
              icon: Icons.fitness_center_outlined,
              metrics: [
                _MetricSpec(
                  'Strength workouts',
                  WeeklyProgressMetricKind.strengthWorkouts,
                  'workouts',
                  integer: true,
                ),
                _MetricSpec(
                  'Cardio sessions',
                  WeeklyProgressMetricKind.cardioSessions,
                  'sessions',
                  integer: true,
                ),
                _MetricSpec(
                  'Strength duration',
                  WeeklyProgressMetricKind.strengthDuration,
                  'min',
                  integer: true,
                  divisor: 60,
                ),
                _MetricSpec(
                  'Cardio duration',
                  WeeklyProgressMetricKind.cardioDuration,
                  'min',
                  integer: true,
                  divisor: 60,
                ),
                _MetricSpec(
                  'Recorded cardio distance',
                  WeeklyProgressMetricKind.cardioDistance,
                  'km',
                  recordedDaysLabel: 'distance days',
                ),
              ],
              analytics: data,
            ),
            _MetricGroup(
              title: 'Nutrition',
              icon: Icons.restaurant_outlined,
              analytics: data,
              metrics: [
                _MetricSpec(
                  'Calories',
                  WeeklyProgressMetricKind.calories,
                  'kcal',
                  recordedDaysLabel: 'nutrition days',
                  showAverage: true,
                ),
                _MetricSpec(
                  'Protein',
                  WeeklyProgressMetricKind.protein,
                  'g',
                  recordedDaysLabel: 'nutrition days',
                  showAverage: true,
                ),
                _MetricSpec(
                  'Carbohydrates',
                  WeeklyProgressMetricKind.carbohydrates,
                  'g',
                  recordedDaysLabel: 'nutrition days',
                  showAverage: true,
                ),
                _MetricSpec(
                  'Fat',
                  WeeklyProgressMetricKind.fat,
                  'g',
                  recordedDaysLabel: 'nutrition days',
                  showAverage: true,
                ),
              ],
            ),
            _MetricGroup(
              title: 'Daily activity',
              icon: Icons.directions_walk_outlined,
              analytics: data,
              metrics: [
                _MetricSpec(
                  'Hydration',
                  WeeklyProgressMetricKind.hydration,
                  'ml',
                  recordedDaysLabel: 'water days',
                  integer: true,
                  showAverage: true,
                ),
                _MetricSpec(
                  'Steps',
                  WeeklyProgressMetricKind.steps,
                  'steps',
                  recordedDaysLabel: 'step days',
                  integer: true,
                  showAverage: true,
                ),
              ],
            ),
            _MetricGroup(
              title: 'Weight',
              icon: Icons.monitor_weight_outlined,
              analytics: data,
              metrics: [
                _MetricSpec(
                  'Weight measurements',
                  WeeklyProgressMetricKind.weightMeasurements,
                  'records',
                  integer: true,
                ),
              ],
              footer: _weightSummary(data),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Comparisons use the same weekdays from the preceding week. '
              'Nutrition history uses saved meal snapshots; historical goal values are not available.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              comparisonSummary == null || comparisonThrough == null
                  ? 'Previous-week comparison period is unavailable.'
                  : 'Comparison period (same weekdays): '
                        '${_date(comparisonSummary.from)} – '
                        '${_date(comparisonThrough)}.',
              key: const Key('weekly_comparison_context'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String? _weightSummary(WeeklyProgressAnalytics analytics) {
  final count = analytics.current.weightMeasurements;
  if (count == null) return null;
  if (count == 0) return 'No weight measurements recorded this week.';
  final first = analytics.current.firstWeightKg;
  final latest = analytics.current.latestWeightKg;
  return first == null || latest == null
      ? '$count measurements recorded.'
      : '$count measurements · ${first.toStringAsFixed(1)} kg first → ${latest.toStringAsFixed(1)} kg latest.';
}

class _MetricSpec {
  const _MetricSpec(
    this.label,
    this.kind,
    this.unit, {
    this.recordedDaysLabel,
    this.integer = false,
    this.divisor = 1,
    this.showAverage = false,
  });
  final String label;
  final WeeklyProgressMetricKind kind;
  final String unit;
  final String? recordedDaysLabel;
  final bool integer, showAverage;
  final int divisor;
}

class _MetricGroup extends StatelessWidget {
  const _MetricGroup({
    required this.title,
    required this.icon,
    required this.analytics,
    required this.metrics,
    this.footer,
  });
  final String title;
  final IconData icon;
  final WeeklyProgressAnalytics analytics;
  final List<_MetricSpec> metrics;
  final String? footer;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = AppSpacing.sm;
            final columns = (constraints.maxWidth / 220).floor().clamp(1, 3);
            final width =
                (constraints.maxWidth - (columns - 1) * gap) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final metric in metrics)
                  SizedBox(width: width, child: _Metric(metric, analytics)),
              ],
            );
          },
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              footer!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric(this.spec, this.analytics);
  final _MetricSpec spec;
  final WeeklyProgressAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final label = spec.label;
    final unit = spec.unit;
    final value = analytics.metric(spec.kind);
    final shown = !value.available
        ? 'Unavailable'
        : value.currentTotal == null
        ? value.partial
              ? 'No confirmed records'
              : 'Not recorded'
        : '${_number(value.currentTotal! / spec.divisor, spec.integer)} $unit';
    final coverage = spec.recordedDaysLabel == null
        ? null
        : '${value.currentRecordedDays} ${spec.recordedDaysLabel!} recorded';
    final comparison = _comparison(value);
    return Semantics(
      label:
          '$label: $shown${coverage == null ? '' : ', $coverage'}, $comparison',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelMedium),
              Text(
                shown,
                style: AppTypography.metricCompact(
                  Theme.of(context).brightness,
                ),
              ),
              if (coverage != null)
                Text(coverage, style: Theme.of(context).textTheme.bodySmall),
              if (spec.showAverage &&
                  value.currentTotal != null &&
                  value.currentRecordedDays > 0)
                Text(
                  'Avg ${_number(value.currentTotal! / value.currentRecordedDays / spec.divisor, spec.integer)} $unit per recorded day',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              Text(
                comparison,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (value.partial)
                Text(
                  'Partial subtotal',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _comparison(WeeklyProgressMetric value) {
    final delta = value.delta;
    if (delta == null) {
      if (!value.available || value.partial) return 'Comparison unavailable';
      if (value.previousTotal == 0) return 'Previous total was 0';
      return 'No complete comparison';
    }
    final deltaText =
        '${delta >= 0 ? '+' : ''}${_number(delta / spec.divisor, spec.integer)} ${spec.unit}';
    final percent = value.percentChange;
    if (percent == null && value.previousTotal == 0) {
      return '$deltaText vs previous week · previous total 0; percentage unavailable';
    }
    return percent == null
        ? '$deltaText vs previous week · % unavailable'
        : '$deltaText vs previous week (${percent >= 0 ? '+' : ''}${percent.toStringAsFixed(0)}%)';
  }

  String _number(num value, bool integer) =>
      integer ? value.round().toString() : value.toStringAsFixed(1);
}

String _date(DateTime date) => '${date.month}/${date.day}/${date.year}';
