import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../steps/presentation/step_formatters.dart';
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
    final colors = theme.colorScheme;
    final now = DateTime.now();
    final bounds = range.calendarBounds(now: now);
    final groupDividerColor = colors.outlineVariant.withValues(alpha: 0.6);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        key: const Key('progress_goal_completion'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: 'Goal completion',
              subtitle:
                  'Daily goals · ${range.label}. Historical comparisons use current configured targets; past target changes are not stored. Long-term weight goal tracks from your target date across loaded history.',
              semanticHeader: true,
            ),
            const SizedBox(height: AppSpacing.md),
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
            Divider(
              height: AppSpacing.lg,
              thickness: 1,
              color: groupDividerColor,
            ),
            _DailyGoalGroup(
              source: hydration,
              range: range,
              now: now,
              from: bounds.from,
              through: bounds.through,
              metrics: const [DailyProgressGoalMetric.hydration],
            ),
            Divider(
              height: AppSpacing.lg,
              thickness: 1,
              color: groupDividerColor,
            ),
            _DailyGoalGroup(
              source: steps,
              range: range,
              now: now,
              from: bounds.from,
              through: bounds.through,
              metrics: const [DailyProgressGoalMetric.steps],
            ),
            const SizedBox(height: AppSpacing.xs),
            Divider(
              height: AppSpacing.lg,
              thickness: 1,
              color: colors.outlineVariant,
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
    final colors = theme.colorScheme;
    final semanticColors = theme.extension<AppSemanticColors>();
    final rowDividerColor = colors.outlineVariant.withValues(alpha: 0.45);
    final retryAction = source.onRetry;
    final manageAction = source.onManage;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeading(title: source.title),
        const SizedBox(height: AppSpacing.xs),
        if (source.loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: LinearProgressIndicator(
              key: Key('goal_completion_source_loading'),
              semanticsLabel: 'Loading goal completion data',
            ),
          )
        else if (source.unavailable) ...[
          _GoalNotice(
            icon: Icons.cloud_off_outlined,
            iconColor: semanticColors?.warning ?? colors.onSurfaceVariant,
            text: 'History is unavailable; completion cannot be verified.',
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final metric in metrics)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
              child: Text(
                _unavailableMetricText(metric, source),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          if (retryAction != null || manageAction != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                if (retryAction != null)
                  TextButton.icon(
                    style: _goalActionButtonStyle(),
                    onPressed: retryAction,
                    icon: const ExcludeSemantics(child: Icon(Icons.refresh)),
                    label: const Text('Retry'),
                  ),
                if (manageAction != null)
                  TextButton.icon(
                    style: _goalActionButtonStyle(),
                    onPressed: manageAction,
                    icon: const ExcludeSemantics(child: Icon(Icons.tune)),
                    label: Text(source.manageLabel),
                  ),
              ],
            ),
          ],
        ] else ...[
          if (source.targetUnavailable) ...[
            _GoalNotice(
              icon: Icons.cloud_off_outlined,
              iconColor: semanticColors?.warning ?? colors.onSurfaceVariant,
              text: 'Configured target could not be loaded. Completion is not assessed.',
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          for (var index = 0; index < metrics.length; index++) ...[
            if (index > 0)
              Divider(height: 1, thickness: 1, color: rowDividerColor),
            _DailyGoalRow(
              source: source,
              range: range,
              now: now,
              from: from,
              through: through,
              metric: metrics[index],
              targetUnavailable: source.targetUnavailable,
            ),
          ],
          if (manageAction != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: _goalActionButtonStyle(),
                onPressed: manageAction,
                icon: const ExcludeSemantics(child: Icon(Icons.tune)),
                label: Text(source.manageLabel),
              ),
            ),
          ],
        ],
      ],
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
    final colors = theme.colorScheme;
    final semanticColors = theme.extension<AppSemanticColors>();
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
    final isGenuineCompletion = completed && !isOverThresholdSensitive;
    final ratio = target == null || latest == null
        ? null
        : (latest.actual / target).clamp(0.0, 1.0).toDouble();
    final latestPercent = target == null || latest == null
        ? null
        : (latest.actual / target * 100).round();
    final semanticPercent = latestPercent?.clamp(0, 100).toInt();
    final formattedTarget = target == null ? null : _format(target);
    final latestDateText = latest == null
        ? null
        : localizations.formatMediumDate(latest.date);
    final actualText = latest == null
        ? 'No eligible recorded days.'
        : 'Latest recorded: ${_format(latest.actual)} ${metric.unit} · $latestDateText';
    final latestBarLabel = latest == null || ratio == null
        ? null
        : 'Latest recorded day ($latestDateText): ${_format(latest.actual)} / $formattedTarget ${metric.unit} ($latestPercent%)'
              '${isOverThresholdSensitive ? ' · Above target' : ''}';
    final comparisonPhrase = thresholdSensitive
        ? 'were at or above the current target'
        : 'met the current target';
    final completionRate = summary.completionRate;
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
        : 'Range summary (${range.label}): ${summary.completedDays} of ${summary.eligibleDays} eligible recorded days $comparisonPhrase (${((completionRate ?? 0) * 100).round()}%).';
    final targetSemanticText = targetUnavailable
        ? 'Target unavailable.'
        : target == null
        ? 'Not configured.'
        : 'Target $formattedTarget ${metric.unit}.';
    final summarySemanticLabel =
        '${metric.label} daily goal. $targetSemanticText $actualText'
        '${latestBarLabel == null ? '' : ' $latestBarLabel'}';
    final completedColor = semanticColors?.success ?? colors.primary;
    final currentStreak = summary.currentStreak;
    final bestStreak = summary.bestStreak;

    return Padding(
      key: Key('goal_completion_${metric.name}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            excludeSemantics: true,
            label: summarySemanticLabel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isGenuineCompletion) ...[
                          ExcludeSemantics(
                            child: Icon(
                              Icons.check_circle_outline,
                              size: 16,
                              color: completedColor,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        Flexible(
                          child: Text(
                            metric.label,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    if (!targetUnavailable && formattedTarget != null)
                      Text(
                        'Target: $formattedTarget ${metric.unit}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    if (!targetUnavailable && target == null)
                      Text(
                        'Not configured',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(actualText, style: theme.textTheme.bodyMedium),
                if (latestBarLabel != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    latestBarLabel,
                    key: Key('goal_completion_${metric.name}_bar_label'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (ratio != null &&
              latestPercent != null &&
              semanticPercent != null) ...[
            const SizedBox(height: AppSpacing.xs),
            LinearProgressIndicator(
              key: Key('goal_completion_${metric.name}_indicator'),
              value: ratio,
              color: isGenuineCompletion ? completedColor : null,
              semanticsLabel: '${metric.label} latest recorded day progress',
              semanticsValue: '$semanticPercent%',
            ),
            if (isOverThresholdSensitive) ...[
              const SizedBox(height: AppSpacing.xs),
              _GoalNotice(
                icon: Icons.info_outline,
                iconColor: semanticColors?.warning ?? colors.onSurfaceVariant,
                text: 'Threshold comparison only: exceeding this target does not confirm an upper limit.',
              ),
            ],
          ],
          const SizedBox(height: AppSpacing.xs),
          if (source.partial && target != null && summary.eligibleDays > 0)
            _GoalNotice(
              icon: Icons.incomplete_circle,
              iconColor: semanticColors?.warning ?? colors.onSurfaceVariant,
              text: statusText,
            )
          else
            Text(
              statusText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          if (!source.partial &&
              target != null &&
              summary.eligibleDays > 0 &&
              bestStreak != null) ...[
            const SizedBox(height: AppSpacing.xs / 2),
            Text(
              currentStreak == null
                  ? 'Current streak is not established from consecutive recorded days; best in range: $bestStreak days.'
                  : 'Current streak: $currentStreak consecutive recorded days · best in range: $bestStreak days.',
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

class _WeightGoalGroup extends StatelessWidget {
  const _WeightGoalGroup({required this.snapshot, required this.range});

  final WeightGoalSourceSnapshot snapshot;
  final ProgressAnalyticsRange range;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticColors = theme.extension<AppSemanticColors>();
    final progress = snapshot.analytics;
    final targetKg = progress.targetKg;
    final latestRecordedKg = snapshot.latestRecordedKg;
    final startingKg = progress.startingKg;
    final latestKg = progress.latestKg;
    final remainingKg = progress.remainingKg;
    final amountAchievedKg = progress.amountAchievedKg;
    final progressFraction = progress.progressFraction;
    final goalCreatedOn = snapshot.goalCreatedOn;
    final goalDateLabel = goalCreatedOn == null
        ? null
        : MaterialLocalizations.of(context).formatMediumDate(goalCreatedOn);
    final manageAction = snapshot.onManage;
    final retryAction = snapshot.onRetry;
    final showRetry =
        retryAction != null &&
        (snapshot.historyUnavailable || snapshot.goalUnavailable);
    final completedColor = semanticColors?.success ?? colors.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeading(title: 'Long-term weight goal'),
        const SizedBox(height: AppSpacing.xs / 2),
        Text(
          goalDateLabel == null
              ? 'Tracked from your target date across all loaded history (independent of the ${range.label} range).'
              : 'Tracked since $goalDateLabel across all loaded history (independent of the ${range.label} range).',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (snapshot.loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: LinearProgressIndicator(
              key: Key('goal_completion_weight_loading'),
              semanticsLabel: 'Loading long-term weight goal',
            ),
          )
        else ...[
          if (snapshot.historyUnavailable) ...[
            _GoalNotice(
              icon: Icons.cloud_off_outlined,
              iconColor: semanticColors?.warning ?? colors.onSurfaceVariant,
              text: 'Weight history is unavailable; long-term progress cannot be verified.',
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          if (snapshot.goalUnavailable) ...[
            _GoalNotice(
              icon: Icons.cloud_off_outlined,
              iconColor: semanticColors?.warning ?? colors.onSurfaceVariant,
              text: 'Weight target is unavailable. Retry to check it.',
            ),
            const SizedBox(height: AppSpacing.xs),
          ] else if (!snapshot.goalConfigured)
            Text(
              'No weight target is configured.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else if (targetKg != null)
            Text(
              'Explicit target: ${targetKg.toStringAsFixed(2)} kg',
              style: theme.textTheme.bodyMedium,
            ),
          if (latestRecordedKg != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
              child: Text(
                'Latest recorded weight: ${latestRecordedKg.toStringAsFixed(2)} kg',
                style: theme.textTheme.bodyMedium,
              ),
            )
          else if (!snapshot.historyUnavailable)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
              child: Text(
                'No weight measurement is recorded.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          if (snapshot.goalConfigured &&
              !snapshot.goalUnavailable &&
              !snapshot.historyUnavailable) ...[
            if (progress.isPartial) ...[
              const SizedBox(height: AppSpacing.xs),
              _GoalNotice(
                key: const Key('goal_completion_weight_partial'),
                icon: Icons.incomplete_circle,
                iconColor: semanticColors?.warning ?? colors.onSurfaceVariant,
                text: 'Weight history is partial. The starting value and direction may be unavailable.',
              ),
            ],
            if (progress.baselineUnavailable) ...[
              const SizedBox(height: AppSpacing.xs),
              _GoalNotice(
                key: const Key('goal_completion_weight_baseline_unavailable'),
                icon: Icons.info_outline,
                iconColor: semanticColors?.info ?? colors.onSurfaceVariant,
                text: 'Starting weight is unavailable within the loaded history. Target completion and remaining distance cannot be verified.',
              ),
            ],
            if (startingKg != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'Starting recorded weight: ${startingKg.toStringAsFixed(2)} kg',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            if (latestKg != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
                child: Text(
                  'Latest measurement since target date: ${latestKg.toStringAsFixed(2)} kg',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            if (progress.direction != WeightGoalDirection.undetermined)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
                child: Text(
                  'Direction from recorded baseline: ${progress.direction == WeightGoalDirection.gain ? 'gain' : 'loss'}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            if (!progress.baselineUnavailable && progress.targetReached)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.check_circle_outline,
                        size: 16,
                        color: completedColor,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Target reached from recorded measurements.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: completedColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (!progress.baselineUnavailable &&
                !progress.targetReached &&
                remainingKg != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
                child: Text(
                  '${remainingKg.toStringAsFixed(2)} kg remaining to target.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (!progress.baselineUnavailable && amountAchievedKg != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
                child: Text(
                  _weightMovementText(amountAchievedKg),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            if (progressFraction != null) ...[
              const SizedBox(height: AppSpacing.sm),
              LinearProgressIndicator(
                key: const Key('goal_completion_weight_indicator'),
                value: progressFraction,
                color: !progress.baselineUnavailable && progress.targetReached
                    ? completedColor
                    : null,
                semanticsLabel: 'Long-term weight goal progress',
                semanticsValue: '${(progressFraction * 100).round()}%',
              ),
            ],
            if (startingKg == null &&
                !progress.baselineUnavailable &&
                !progress.isPartial)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'No weight measurement has been recorded on or after this goal was set.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ],
        if (manageAction != null || showRetry) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              if (manageAction != null)
                TextButton.icon(
                  style: _goalActionButtonStyle(),
                  onPressed: manageAction,
                  icon: const ExcludeSemantics(child: Icon(Icons.tune)),
                  label: Text(
                    snapshot.goalConfigured
                        ? 'Edit weight target'
                        : 'Set weight target',
                  ),
                ),
              if (showRetry)
                TextButton.icon(
                  key: const Key('goal_completion_weight_retry'),
                  style: _goalActionButtonStyle(),
                  onPressed: retryAction,
                  icon: const ExcludeSemantics(child: Icon(Icons.refresh)),
                  label: const Text('Retry weight progress'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _GroupHeading extends StatelessWidget {
  const _GroupHeading({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      header: true,
      label: title,
      child: ExcludeSemantics(
        child: Text(title, style: theme.textTheme.titleMedium),
      ),
    );
  }
}

class _GoalNotice extends StatelessWidget {
  const _GoalNotice({
    required this.icon,
    required this.iconColor,
    required this.text,
    super.key,
  });

  final IconData icon;
  final Color iconColor;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: ExcludeSemantics(
            child: Icon(icon, size: 16, color: iconColor),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            text,
            softWrap: true,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

ButtonStyle _goalActionButtonStyle() => TextButton.styleFrom(
  minimumSize: const Size(AppSizes.minimumTapTarget, AppSizes.minimumTapTarget),
  tapTargetSize: MaterialTapTargetSize.padded,
);

String _unavailableMetricText(
  DailyProgressGoalMetric metric,
  DailyGoalSourceSnapshot source,
) {
  if (source.targetUnavailable) {
    return '${metric.label} target is unavailable.';
  }
  final target = source.targets[metric];
  if (target == null) {
    return '${metric.label} goal is not configured; history is unavailable.';
  }
  return '${metric.label} target: ${_format(target)} ${metric.unit}; history is unavailable.';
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

String _format(double value) => formatStepAverage(value);
