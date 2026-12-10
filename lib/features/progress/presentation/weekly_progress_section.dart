import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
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
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _Metric(
                  'Strength workouts',
                  data,
                  WeeklyProgressMetricKind.strengthWorkouts,
                  unit: 'workouts',
                  integer: true,
                ),
                _Metric(
                  'Cardio sessions',
                  data,
                  WeeklyProgressMetricKind.cardioSessions,
                  unit: 'sessions',
                  integer: true,
                ),
                _Metric(
                  'Strength duration',
                  data,
                  WeeklyProgressMetricKind.strengthDuration,
                  unit: 'min',
                  integer: true,
                  divisor: 60,
                ),
                _Metric(
                  'Cardio duration',
                  data,
                  WeeklyProgressMetricKind.cardioDuration,
                  unit: 'min',
                  integer: true,
                  divisor: 60,
                ),
                _Metric(
                  'Recorded cardio distance',
                  data,
                  WeeklyProgressMetricKind.cardioDistance,
                  unit: 'km',
                  recordedDaysLabel: 'distance days',
                ),
                _Metric(
                  'Calories',
                  data,
                  WeeklyProgressMetricKind.calories,
                  unit: 'kcal',
                  recordedDaysLabel: 'nutrition days',
                  showAverage: true,
                ),
                _Metric(
                  'Protein',
                  data,
                  WeeklyProgressMetricKind.protein,
                  unit: 'g',
                  recordedDaysLabel: 'nutrition days',
                  showAverage: true,
                ),
                _Metric(
                  'Carbohydrates',
                  data,
                  WeeklyProgressMetricKind.carbohydrates,
                  unit: 'g',
                  recordedDaysLabel: 'nutrition days',
                  showAverage: true,
                ),
                _Metric(
                  'Fat',
                  data,
                  WeeklyProgressMetricKind.fat,
                  unit: 'g',
                  recordedDaysLabel: 'nutrition days',
                  showAverage: true,
                ),
                _Metric(
                  'Hydration',
                  data,
                  WeeklyProgressMetricKind.hydration,
                  unit: 'ml',
                  recordedDaysLabel: 'water days',
                  integer: true,
                  showAverage: true,
                ),
                _Metric(
                  'Steps',
                  data,
                  WeeklyProgressMetricKind.steps,
                  unit: 'steps',
                  recordedDaysLabel: 'step days',
                  integer: true,
                  showAverage: true,
                ),
                _Metric(
                  'Weight measurements',
                  data,
                  WeeklyProgressMetricKind.weightMeasurements,
                  unit: 'records',
                  integer: true,
                ),
              ],
            ),
            if (data.current.weightMeasurements case final count?)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  count == 0
                      ? 'Weight: no measurements recorded this week.'
                      : data.current.firstWeightKg == null
                      ? 'Weight: $count measurements recorded.'
                      : 'Weight: $count measurements · ${data.current.firstWeightKg!.toStringAsFixed(1)} kg first → ${data.current.latestWeightKg!.toStringAsFixed(1)} kg latest.',
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Comparisons use the same weekdays from the preceding week. '
              'Nutrition history uses saved meal snapshots; historical goal values are not available.',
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

class _Metric extends StatelessWidget {
  const _Metric(
    this.label,
    this.analytics,
    this.kind, {
    required this.unit,
    this.recordedDaysLabel,
    this.integer = false,
    this.divisor = 1,
    this.showAverage = false,
  });

  final String label;
  final WeeklyProgressAnalytics analytics;
  final WeeklyProgressMetricKind kind;
  final String unit;
  final String? recordedDaysLabel;
  final bool integer;
  final int divisor;
  final bool showAverage;

  @override
  Widget build(BuildContext context) {
    final value = analytics.metric(kind);
    final shown = !value.available
        ? 'Unavailable'
        : value.currentTotal == null
        ? value.partial
              ? 'No confirmed records'
              : 'Not recorded'
        : '${_number(value.currentTotal! / divisor)} $unit';
    final coverage = recordedDaysLabel == null
        ? null
        : '${value.currentRecordedDays} ${recordedDaysLabel!} recorded';
    final comparison = _comparison(value);
    return Semantics(
      label:
          '$label: $shown${coverage == null ? '' : ', $coverage'}, $comparison',
      child: SizedBox(
        width: 150,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.labelMedium),
            Text(shown, style: Theme.of(context).textTheme.titleSmall),
            if (coverage != null)
              Text(coverage, style: Theme.of(context).textTheme.bodySmall),
            if (showAverage &&
                value.currentTotal != null &&
                value.currentRecordedDays > 0)
              Text(
                'Avg ${_number(value.currentTotal! / value.currentRecordedDays / divisor)} $unit per recorded day',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            Text(comparison, style: Theme.of(context).textTheme.bodySmall),
            if (value.partial)
              Text(
                'Partial subtotal',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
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
        '${delta >= 0 ? '+' : ''}${_number(delta / divisor)} $unit';
    final percent = value.percentChange;
    return percent == null
        ? '$deltaText vs previous week · % unavailable'
        : '$deltaText vs previous week (${percent >= 0 ? '+' : ''}${percent.toStringAsFixed(0)}%)';
  }

  String _number(num value) =>
      integer ? value.round().toString() : value.toStringAsFixed(1);
}

String _date(DateTime date) => '${date.month}/${date.day}/${date.year}';
