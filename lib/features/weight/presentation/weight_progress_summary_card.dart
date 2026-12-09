import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/weight_goal.dart';
import '../domain/weight_history_analytics.dart';

class WeightProgressSummaryCard extends StatelessWidget {
  const WeightProgressSummaryCard({
    required this.rangeLabel,
    required this.analytics,
    required this.latestWeightKg,
    required this.latestUnavailable,
    required this.goal,
    required this.loading,
    required this.goalUnavailable,
    required this.error,
    required this.onRetry,
    required this.onOpenHistory,
    required this.onManageGoal,
    super.key,
  });

  final String rangeLabel;
  final WeightHistoryAnalytics? analytics;
  final double? latestWeightKg;
  final bool latestUnavailable;
  final WeightGoal? goal;
  final bool loading;
  final bool goalUnavailable;
  final String? error;
  final VoidCallback onRetry;
  final VoidCallback onOpenHistory;
  final VoidCallback? onManageGoal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = WeightGoalProgress.calculate(
      goal: goal,
      analytics: analytics ?? WeightHistoryAnalytics.calculate(const []),
      latestWeightKg: latestWeightKg,
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Weight progress', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.xs),
          Text('Selected period: $rangeLabel'),
          const SizedBox(height: AppSpacing.md),
          if (loading)
            const Center(child: CircularProgressIndicator())
          else if (error != null) ...[
            Text(error!, key: const Key('weight_progress_error')),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry weight progress'),
            ),
          ] else ...[
            Text(
              latestUnavailable
                  ? 'Latest weight: Unavailable'
                  : latestWeightKg == null
                  ? 'Latest weight: Not recorded'
                  : 'Latest weight: ${latestWeightKg!.toStringAsFixed(2)} kg',
              key: const Key('progress_weight_latest'),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (goalUnavailable)
              const Text('Weight goal is unavailable. Retry to check it.')
            else if (goal == null) ...[
              const Text('Weight target: Not set'),
              TextButton(
                onPressed: onManageGoal,
                child: const Text('Set a weight target'),
              ),
            ] else ...[
              Text(
                'Chosen target: ${goal!.targetWeightKg.toStringAsFixed(2)} kg',
                key: const Key('progress_weight_target'),
              ),
              if (progress != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  progress.isComplete
                      ? 'Target reached'
                      : '${progress.differenceKg.abs().toStringAsFixed(2)} kg ${progress.differenceKg > 0 ? 'above' : 'below'} your target',
                  key: const Key('progress_weight_goal_difference'),
                ),
                if (progress.isComplete)
                  const Text('This records your current target status.'),
                if (progress.fraction != null && !progress.isComplete) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Semantics(
                    label:
                        'Progress from the first recorded measurement in this period toward the chosen target: ${(progress.fraction! * 100).round()} percent.',
                    child: LinearProgressIndicator(
                      key: const Key('progress_weight_goal_indicator'),
                      value: progress.fraction,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Progress in this selected period, using its first recorded measurement as the reference.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onManageGoal,
                  child: const Text('Edit weight target'),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (analytics != null && analytics!.measurementCount > 0) ...[
              _MetricSummary(analytics: analytics!),
              if (analytics!.isPartial)
                const Text(
                  'These period metrics are partial. More saved measurements exist beyond the current history safety limit.',
                  key: Key('progress_weight_partial'),
                ),
            ] else
              const Text('No measurements in this period.'),
          ],
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            key: const Key('progress_open_weight_history'),
            onPressed: onOpenHistory,
            icon: const Icon(Icons.show_chart),
            label: const Text('Open weight history'),
          ),
        ],
      ),
    );
  }
}

class _MetricSummary extends StatelessWidget {
  const _MetricSummary({required this.analytics});
  final WeightHistoryAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final change = analytics.changeKg;
    final percent = analytics.changePercent;
    final changeText = change == null
        ? 'Change unavailable'
        : '${change > 0 ? '+' : ''}${change.toStringAsFixed(2)} kg'
              '${percent == null ? '' : ' (${percent > 0 ? '+' : ''}${percent.toStringAsFixed(1)}%)'}';
    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.xs,
      children: [
        Text('Change: $changeText', key: const Key('progress_weight_change')),
        Text(
          'Range: ${analytics.lowestWeightKg!.toStringAsFixed(2)}–${analytics.highestWeightKg!.toStringAsFixed(2)} kg',
        ),
        Text('Average: ${analytics.averageWeightKg!.toStringAsFixed(2)} kg'),
        Text('${analytics.measurementCount} measurements'),
      ],
    );
  }
}
