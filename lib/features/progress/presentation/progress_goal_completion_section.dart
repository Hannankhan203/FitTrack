import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../domain/goal_completion_analytics.dart';
import '../domain/progress_analytics_range.dart';

final class DailyGoalSourceSnapshot {
  DailyGoalSourceSnapshot({
    required this.title,
    required this.manageLabel,
    required this.loading,
    required this.unavailable,
    required this.targetUnavailable,
    required this.partial,
    required Map<DailyProgressGoalMetric, double?> targets,
    required Map<DailyProgressGoalMetric, Iterable<DailyGoalObservation>> days,
    required this.onRetry,
    required this.onManage,
  }) : targets = Map.unmodifiable(targets),
       days = Map.unmodifiable({
         for (final entry in days.entries)
           entry.key: List<DailyGoalObservation>.unmodifiable(entry.value),
       });

  final String title;
  final String manageLabel;
  final bool loading;
  final bool unavailable;
  final bool targetUnavailable;
  final bool partial;
  final Map<DailyProgressGoalMetric, double?> targets;
  final Map<DailyProgressGoalMetric, List<DailyGoalObservation>> days;
  final VoidCallback? onRetry;
  final VoidCallback? onManage;
}

final class WeightGoalSourceSnapshot {
  const WeightGoalSourceSnapshot({
    required this.loading,
    required this.historyUnavailable,
    required this.goalUnavailable,
    required this.goalConfigured,
    required this.latestRecordedKg,
    required this.analytics,
    required this.onRetry,
    required this.onManage,
    this.goalCreatedOn,
  });

  final bool loading;
  final bool historyUnavailable;
  final bool goalUnavailable;
  final WeightGoalTrackingAnalytics analytics;
  final bool goalConfigured;
  final double? latestRecordedKg;
  final DateTime? goalCreatedOn;
  final VoidCallback? onRetry;
  final VoidCallback? onManage;
}

/// Read-only summary view; goal edits stay in their existing feature screens.
class ProgressGoalCompletionSection extends StatelessWidget {
  const ProgressGoalCompletionSection({
    required this.range,
    required this.nutrition,
    required this.hydration,
    required this.steps,
    required this.weight,
    super.key,
  });

  final ProgressAnalyticsRange range;
  final DailyGoalSourceSnapshot nutrition;
  final DailyGoalSourceSnapshot hydration;
  final DailyGoalSourceSnapshot steps;
  final WeightGoalSourceSnapshot weight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final bounds = range.calendarBounds(now: now);
    return Card(
      key: const Key('progress_goal_completion'),
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Goal completion', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Daily goals · ${range.label}. Historical comparisons use current configured targets; past target changes are not stored. Long-term weight goal tracks from your target date across loaded history.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            _DailyGoalGroup(
              source: nutrition,
              range: range,
              now: now,
              from: bounds.from,
              through: bounds.through,
              metrics: const [
                DailyProgressGoalMetric.calories,
                DailyProgressGoalMetric.protein,
                DailyProgressGoalMetric.carbohydrates,
                DailyProgressGoalMetric.fat,
              ],
            ),
            _DailyGoalGroup(
              source: hydration,
              range: range,
              now: now,
              from: bounds.from,
              through: bounds.through,
              metrics: const [DailyProgressGoalMetric.hydration],
            ),
            _DailyGoalGroup(
              source: steps,
              range: range,
              now: now,
              from: bounds.from,
              through: bounds.through,
              metrics: const [DailyProgressGoalMetric.steps],
            ),
            _WeightGoalGroup(snapshot: weight, range: range),
          ],
        ),
      ),
    );
  }
}

class _DailyGoalGroup extends StatelessWidget {
  const _DailyGoalGroup({
    required this.source,
    required this.range,
    required this.now,
    required this.from,
    required this.through,
    required this.metrics,
  });
  final DailyGoalSourceSnapshot source;
  final ProgressAnalyticsRange range;
  final DateTime now;
  final DateTime from;
  final DateTime through;
  final List<DailyProgressGoalMetric> metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(source.title, style: theme.textTheme.titleMedium),
          if (source.loading)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.sm),
              child: LinearProgressIndicator(
                key: Key('goal_completion_source_loading'),
              ),
            )
          else if (source.unavailable) ...[
            const Text(
              'History is unavailable; completion cannot be verified.',
            ),
            for (final metric in metrics)
              Text(
                source.targetUnavailable
                    ? '${metric.label} target is unavailable.'
                    : source.targets[metric] == null
                    ? '${metric.label} goal is not configured; history is unavailable.'
                    : '${metric.label} target: ${_format(source.targets[metric]!)} ${metric.unit}; history is unavailable.',
              ),
            if (source.onRetry != null)
              TextButton.icon(
                onPressed: source.onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
          ] else ...[
            if (source.targetUnavailable)
              const Text(
                'Configured target could not be loaded. Completion is not assessed.',
              ),
            for (final metric in metrics)
              _DailyGoalRow(
                source: source,
                range: range,
                now: now,
                from: from,
                through: through,
                metric: metric,
                targetUnavailable: source.targetUnavailable,
              ),
          ],
          if (!source.loading && source.onManage != null)
            TextButton.icon(
              onPressed: source.onManage,
              icon: const Icon(Icons.tune),
              label: Text(source.manageLabel),
            ),
        ],
      ),
    );
  }
}

class _DailyGoalRow extends StatelessWidget {
  const _DailyGoalRow({
    required this.source,
    required this.range,
    required this.now,
    required this.from,
    required this.through,
    required this.metric,
    required this.targetUnavailable,
  });
  final DailyGoalSourceSnapshot source;
  final ProgressAnalyticsRange range;
  final DateTime now;
  final DateTime from;
  final DateTime through;
  final DailyProgressGoalMetric metric;
  final bool targetUnavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    final target = source.targets[metric];
    final observations = source.days[metric] ?? const <DailyGoalObservation>[];
    final summary = DailyGoalCompletionAnalytics.calculate(
      target: target,
      observations: observations,
      from: from,
      through: through,
      now: now,
      isPartial: source.partial,
    );
    final latest = summary.latest;
    final completed =
        target != null && latest != null && latest.actual >= target;
    final thresholdSensitive = _isThresholdSensitiveNutritionMetric(metric);
    final isOverThresholdSensitive =
        thresholdSensitive &&
        target != null &&
        latest != null &&
        latest.actual > target;
    final ratio = target == null || latest == null
        ? null
        : (latest.actual / target).clamp(0.0, 1.0).toDouble();
    final latestPercent = target == null || latest == null
        ? null
        : (latest.actual / target * 100).round();
    final number = target == null ? null : _format(target);
    final latestDateText = latest == null
        ? null
        : localizations.formatMediumDate(latest.date);
    final actualText = latest == null
        ? 'No eligible recorded days.'
        : 'Latest recorded: ${_format(latest.actual)} ${metric.unit} · $latestDateText';
    final latestBarLabel = latest == null || ratio == null
        ? null
        : 'Latest recorded day ($latestDateText): ${_format(latest.actual)} / $number ${metric.unit} ($latestPercent%)'
              '${isOverThresholdSensitive ? ' · Above target' : ''}';
    final comparisonPhrase = thresholdSensitive
        ? 'were at or above the current target'
        : 'met the current target';
    final statusText = targetUnavailable
        ? 'Target unavailable.${source.partial ? ' Source history is partial.' : ''}'
        : target == null
        ? 'Goal not configured.${source.partial ? ' Source history is partial.' : ''}'
        : summary.eligibleDays == 0
        ? source.partial
              ? 'No eligible recorded days were confirmed; source history is partial.'
              : 'No eligible recorded days.'
        : source.partial
        ? 'Range summary (${range.label}): At least ${summary.completedDays} of ${summary.eligibleDays} eligible recorded days $comparisonPhrase. History is partial; rate and streak are unavailable.'
        : 'Range summary (${range.label}): ${summary.completedDays} of ${summary.eligibleDays} eligible recorded days $comparisonPhrase (${(summary.completionRate! * 100).round()}%).';
    return Semantics(
      container: true,
      label:
          '${metric.label} daily goal. ${targetUnavailable
              ? 'Target unavailable.'
              : target == null
              ? 'Not configured.'
              : 'Target $number ${metric.unit}.'} $actualText $statusText',
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Card(
          key: Key('goal_completion_${metric.name}'),
          color: theme.colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    Text(metric.label, style: theme.textTheme.titleSmall),
                    if (!targetUnavailable && target != null)
                      Text('Target: $number ${metric.unit}'),
                    if (!targetUnavailable && target == null)
                      const Text('Not configured'),
                  ],
                ),
                const SizedBox(height: 4),
                Text(actualText),
                if (ratio != null && latestBarLabel != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    latestBarLabel,
                    key: Key('goal_completion_${metric.name}_bar_label'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                    key: Key('goal_completion_${metric.name}_indicator'),
                    value: ratio,
                    color: completed && !isOverThresholdSensitive
                        ? (theme.brightness == Brightness.dark
                              ? theme.colorScheme.tertiary
                              : AppColors.deepCoral)
                        : null,
                    semanticsLabel:
                        '${metric.label} latest recorded day progress',
                    semanticsValue: '$latestPercent%',
                  ),
                  if (isOverThresholdSensitive) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Threshold comparison only: exceeding this target does not confirm an upper limit.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 4),
                Text(statusText, style: theme.textTheme.bodySmall),
                if (!source.partial &&
                    target != null &&
                    summary.eligibleDays > 0)
                  Text(
                    summary.currentStreak == null
                        ? 'Current streak is not established from consecutive recorded days; best in range: ${summary.bestStreak} days.'
                        : 'Current streak: ${summary.currentStreak} consecutive recorded days · best in range: ${summary.bestStreak} days.',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WeightGoalGroup extends StatelessWidget {
  const _WeightGoalGroup({required this.snapshot, required this.range});
  final WeightGoalSourceSnapshot snapshot;
  final ProgressAnalyticsRange range;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = snapshot.analytics;
    final targetKg = progress.targetKg;
    final goalCreatedOn = snapshot.goalCreatedOn;
    final goalDateLabel = goalCreatedOn == null
        ? null
        : MaterialLocalizations.of(context).formatMediumDate(goalCreatedOn);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Long-term weight goal', style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            goalDateLabel == null
                ? 'Tracked from your target date across all loaded history (independent of the ${range.label} range).'
                : 'Tracked since $goalDateLabel across all loaded history (independent of the ${range.label} range).',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (snapshot.loading)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.sm),
              child: LinearProgressIndicator(
                key: Key('goal_completion_weight_loading'),
              ),
            )
          else ...[
            if (snapshot.historyUnavailable)
              const Text(
                'Weight history is unavailable; long-term progress cannot be verified.',
              ),
            if (snapshot.goalUnavailable)
              const Text('Weight target is unavailable. Retry to check it.')
            else if (!snapshot.goalConfigured)
              const Text('No weight target is configured.')
            else if (targetKg != null)
              Text('Explicit target: ${targetKg.toStringAsFixed(2)} kg'),
            if (snapshot.latestRecordedKg != null)
              Text(
                'Latest recorded weight: ${snapshot.latestRecordedKg!.toStringAsFixed(2)} kg',
              )
            else if (!snapshot.historyUnavailable)
              const Text('No weight measurement is recorded.'),
            if (snapshot.goalConfigured &&
                !snapshot.goalUnavailable &&
                !snapshot.historyUnavailable) ...[
              if (progress.isPartial)
                const Text(
                  'Weight history is partial. The starting value and direction may be unavailable.',
                  key: Key('goal_completion_weight_partial'),
                ),
              if (progress.baselineUnavailable)
                const Text(
                  'Starting weight is unavailable within the loaded history. Target completion and remaining distance cannot be verified.',
                  key: Key('goal_completion_weight_baseline_unavailable'),
                ),
              if (progress.startingKg != null)
                Text(
                  'Starting recorded weight: ${progress.startingKg!.toStringAsFixed(2)} kg',
                ),
              if (progress.latestKg != null)
                Text(
                  'Latest measurement since target date: ${progress.latestKg!.toStringAsFixed(2)} kg',
                ),
              if (progress.direction != WeightGoalDirection.undetermined)
                Text(
                  'Direction from recorded baseline: ${progress.direction == WeightGoalDirection.gain ? 'gain' : 'loss'}',
                ),
              if (!progress.baselineUnavailable && progress.targetReached)
                const Text('Target reached from recorded measurements.'),
              if (!progress.baselineUnavailable &&
                  !progress.targetReached &&
                  progress.remainingKg != null)
                Text(
                  '${progress.remainingKg!.toStringAsFixed(2)} kg remaining to target.',
                ),
              if (!progress.baselineUnavailable &&
                  progress.amountAchievedKg != null)
                Text(_weightMovementText(progress.amountAchievedKg!)),
              if (progress.progressFraction != null)
                Semantics(
                  label:
                      'Long-term weight goal progress: ${(progress.progressFraction! * 100).round()} percent',
                  child: LinearProgressIndicator(
                    key: const Key('goal_completion_weight_indicator'),
                    value: progress.progressFraction,
                    color: progress.targetReached
                        ? (theme.brightness == Brightness.dark
                              ? theme.colorScheme.tertiary
                              : AppColors.deepCoral)
                        : null,
                  ),
                ),
              if (progress.startingKg == null &&
                  !progress.baselineUnavailable &&
                  !progress.isPartial)
                const Text(
                  'No weight measurement has been recorded on or after this goal was set.',
                ),
            ],
          ],
          const SizedBox(height: AppSpacing.xs),
          if (snapshot.onManage case final manage?)
            TextButton.icon(
              onPressed: manage,
              icon: const Icon(Icons.tune),
              label: Text(
                snapshot.goalConfigured
                    ? 'Edit weight target'
                    : 'Set weight target',
              ),
            ),
          if (snapshot.onRetry != null &&
              (snapshot.historyUnavailable || snapshot.goalUnavailable))
            TextButton.icon(
              key: const Key('goal_completion_weight_retry'),
              onPressed: snapshot.onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry weight progress'),
            ),
        ],
      ),
    );
  }
}

bool _isThresholdSensitiveNutritionMetric(DailyProgressGoalMetric metric) =>
    switch (metric) {
      DailyProgressGoalMetric.calories ||
      DailyProgressGoalMetric.carbohydrates ||
      DailyProgressGoalMetric.fat => true,
      DailyProgressGoalMetric.protein ||
      DailyProgressGoalMetric.hydration ||
      DailyProgressGoalMetric.steps => false,
    };

String _weightMovementText(double amountAchievedKg) {
  if (amountAchievedKg.abs() < 0.005) {
    return 'No measurable change from starting recorded weight (0.00 kg).';
  }
  if (amountAchievedKg > 0) {
    return 'Moved toward target: +${amountAchievedKg.toStringAsFixed(2)} kg';
  }
  return 'Moved away from target: ${amountAchievedKg.toStringAsFixed(2)} kg';
}

String _format(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);
