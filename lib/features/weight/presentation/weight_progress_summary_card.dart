import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/weight_goal.dart';
import '../domain/weight_history_analytics.dart';

enum WeightGoalContextStatus { toward, away, unchanged, neutral, unavailable }

class WeightProgressSummaryCard extends StatelessWidget {
  const WeightProgressSummaryCard({
    required this.rangeLabel,
    required this.analytics,
    required this.latestWeightKg,
    required this.latestMeasuredOn,
    required this.latestOutsideRange,
    required this.latestUnavailable,
    required this.goal,
    required this.goalContextStatus,
    required this.goalContextLabel,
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
  final DateTime? latestMeasuredOn;
  final bool latestOutsideRange;
  final bool latestUnavailable;
  final WeightGoal? goal;
  final WeightGoalContextStatus goalContextStatus;
  final String goalContextLabel;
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
          SectionHeader(
            title: 'Weight progress',
            subtitle: 'Current snapshot and your selected $rangeLabel period',
          ),
          const SizedBox(height: AppSpacing.md),
          if (loading)
            const Center(child: CircularProgressIndicator())
          else if (error != null) ...[
            _MessagePanel(
              icon: Icons.cloud_off_outlined,
              message: error!,
              color: theme.colorScheme.errorContainer,
              foreground: theme.colorScheme.onErrorContainer,
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry weight progress'),
              ),
            ),
          ] else ...[
            _latestSnapshot(context),
            const SizedBox(height: AppSpacing.md),
            _goalSection(context, progress),
            const SizedBox(height: AppSpacing.md),
            _periodSection(context),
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

  Widget _latestSnapshot(BuildContext context) {
    final theme = Theme.of(context);
    final date = latestMeasuredOn == null
        ? null
        : MaterialLocalizations.of(context).formatMediumDate(latestMeasuredOn!);
    final value = latestUnavailable
        ? 'Unavailable'
        : latestWeightKg == null
        ? 'Not recorded'
        : '${latestWeightKg!.toStringAsFixed(2)} kg';
    return Container(
      key: const Key('progress_weight_snapshot'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Latest saved measurement',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            value,
            key: const Key('progress_weight_latest'),
            style: theme.textTheme.headlineMedium?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (date != null)
            Text(
              'Recorded $date',
              key: const Key('progress_weight_latest_date'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            )
          else if (latestWeightKg != null)
            Text(
              'Measurement date unavailable',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          if (latestOutsideRange) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'This latest measurement is outside the selected $rangeLabel period.',
              key: const Key('progress_weight_latest_outside_range'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _goalSection(BuildContext context, WeightGoalProgress? progress) {
    final theme = Theme.of(context);
    final semantic = theme.extension<AppSemanticColors>();
    final (foreground, background, icon) = switch (goalContextStatus) {
      WeightGoalContextStatus.toward => (
        semantic?.success ?? theme.colorScheme.primary,
        semantic?.successContainer ?? theme.colorScheme.primaryContainer,
        Icons.trending_up,
      ),
      WeightGoalContextStatus.away => (
        semantic?.warning ?? theme.colorScheme.error,
        semantic?.warningContainer ?? theme.colorScheme.errorContainer,
        Icons.trending_down,
      ),
      WeightGoalContextStatus.unchanged ||
      WeightGoalContextStatus.neutral ||
      WeightGoalContextStatus.unavailable => (
        theme.colorScheme.onSurfaceVariant,
        theme.colorScheme.surfaceContainerHighest,
        Icons.remove,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Your weight target',
          subtitle: 'A target chosen and managed by you',
          action: onManageGoal == null
              ? null
              : TextButton(
                  onPressed: goalUnavailable ? null : onManageGoal,
                  child: Text(
                    goal == null ? 'Set a weight target' : 'Edit weight target',
                  ),
                ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (goalUnavailable) ...[
          const Text(
            'Weight goal is unavailable. Your saved target could not be checked.',
            key: Key('progress_weight_goal_unavailable'),
          ),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry goal'),
          ),
        ] else if (goal == null)
          const Text(
            'Weight target: Not set',
            key: Key('progress_weight_target'),
          )
        else ...[
          Text(
            'Chosen target: ${goal!.targetWeightKg.toStringAsFixed(2)} kg',
            key: const Key('progress_weight_target'),
            style: theme.textTheme.titleMedium,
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
              Text(
                'Based on the latest saved measurement. This is a tracking status, not a health assessment.',
                style: theme.textTheme.bodySmall,
              ),
            if (progress.fraction != null && !progress.isComplete) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                label:
                    'Progress from the first saved measurement in the selected period toward the chosen weight target: ${(progress.fraction! * 100).round()} percent.',
                child: LinearProgressIndicator(
                  key: const Key('progress_weight_goal_indicator'),
                  value: progress.fraction,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Progress from the first saved measurement in the selected period.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ] else
            Text(
              latestWeightKg == null
                  ? 'Target progress is unavailable until a saved measurement exists.'
                  : 'Latest weight is available, but progress for this period cannot be calculated.',
              key: const Key('progress_weight_goal_progress_unavailable'),
              style: theme.textTheme.bodySmall,
            ),
        ],
        const SizedBox(height: AppSpacing.sm),
        Container(
          key: const Key('progress_weight_goal_context'),
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: foreground, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  goalContextLabel,
                  style: theme.textTheme.bodySmall?.copyWith(color: foreground),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _periodSection(BuildContext context) {
    final theme = Theme.of(context);
    final value = analytics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Selected period',
          subtitle: '$rangeLabel · saved measurements only',
        ),
        const SizedBox(height: AppSpacing.sm),
        if (value == null || value.measurementCount == 0)
          Text('No measurements in this period.')
        else ...[
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              _PeriodMetric(
                label: 'Change',
                value: _changeText(value),
                key: const Key('progress_weight_change'),
              ),
              _PeriodMetric(
                label: 'Range',
                value:
                    '${value.lowestWeightKg!.toStringAsFixed(2)}–${value.highestWeightKg!.toStringAsFixed(2)} kg',
              ),
              _PeriodMetric(
                label: 'Average',
                value: '${value.averageWeightKg!.toStringAsFixed(2)} kg',
              ),
              _PeriodMetric(
                label: 'Measurements',
                value: '${value.measurementCount}',
              ),
            ],
          ),
          if (value.isPartial) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'These period metrics are partial. More saved measurements exist beyond the current history safety limit.',
              key: const Key('progress_weight_partial'),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ],
    );
  }

  String _changeText(WeightHistoryAnalytics value) {
    final change = value.changeKg;
    final percent = value.changePercent;
    if (change == null) return 'Unavailable';
    return '${change > 0 ? '+' : ''}${change.toStringAsFixed(2)} kg'
        '${percent == null ? '' : ' · ${percent > 0 ? '+' : ''}${percent.toStringAsFixed(1)}%'}';
  }
}

class _PeriodMetric extends StatelessWidget {
  const _PeriodMetric({required this.label, required this.value, super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 118, maxWidth: 220),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: theme.textTheme.labelSmall),
          Text(value, style: theme.textTheme.titleSmall),
        ],
      ),
    );
  }
}

class _MessagePanel extends StatelessWidget {
  const _MessagePanel({
    required this.icon,
    required this.message,
    required this.color,
    required this.foreground,
  });

  final IconData icon;
  final String message;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: foreground),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(message, style: TextStyle(color: foreground)),
        ),
      ],
    ),
  );
}
