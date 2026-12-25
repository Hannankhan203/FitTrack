import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../steps/presentation/step_formatters.dart';
import '../../weight/domain/weight_goal.dart';
import '../../weight/domain/weight_goal_baseline.dart';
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
    this.visible = true,
    this.now,
    this.dateRange,
    super.key,
  });

  final ProgressAnalyticsRange range;
  final DailyGoalSourceSnapshot nutrition;
  final DailyGoalSourceSnapshot hydration;
  final DailyGoalSourceSnapshot steps;
  final WeightGoalSourceSnapshot weight;
  final bool visible;
  final DateTime? now;
  final ({DateTime from, DateTime through})? dateRange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final semanticColors = theme.extension<AppSemanticColors>();
    final isDark = theme.brightness == Brightness.dark;
    final effectiveNow = now ?? DateTime.now();
    final bounds = dateRange ?? range.calendarBounds(now: effectiveNow);
    final groupDividerColor = colors.outlineVariant.withValues(alpha: 0.55);
    final dailyContainerColor = isDark
        ? (surfaces?.raised ?? colors.surfaceContainer).withValues(alpha: 0.65)
        : colors.surfaceContainerLow;
    final weightContainerColor = colors.primaryContainer.withValues(
      alpha: isDark ? 0.38 : 0.45,
    );
    final weightAchieved =
        !weight.loading &&
        !weight.historyUnavailable &&
        !weight.goalUnavailable &&
        weight.goalConfigured &&
        !weight.analytics.baselineUnavailable &&
        weight.analytics.targetReached;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        key: const Key('progress_goal_completion'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AmbientMotionHost(
              key: const Key('goal_completion_motion_host'),
              visible: visible,
              duration: FitTrackMotion.ambientDrift,
              isolateRepaint: false,
              builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
                key: const Key('goal_completion_motion_backdrop'),
                progress: sharedProgress,
                primaryStyle: FitTrackAmbientStyle.animatedGradient,
                secondaryStyle: weightAchieved
                    ? FitTrackAmbientStyle.energyPulse
                    : null,
                accentColor: weightAchieved
                    ? (semanticColors?.success ?? colors.primary)
                    : colors.primary,
                intensity: weightAchieved ? 0.44 : 0.34,
                opacity: isDark ? 0.14 : 0.08,
                borderRadius: BorderRadius.circular(AppRadii.control),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                visible: visible,
                child: SectionHeader(
                  title: 'Goal completion',
                  subtitle:
                      '${range.label} vs current targets · Weight goal since target date',
                  semanticHeader: true,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Container(
              key: const Key('goal_completion_daily_group'),
              padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
              decoration: BoxDecoration(
                color: dailyContainerColor,
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(
                  color: colors.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _DailyGoalGroup(
                    range: range,
                    source: nutrition,
                    now: effectiveNow,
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
                    range: range,
                    source: hydration,
                    now: effectiveNow,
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
                    range: range,
                    source: steps,
                    now: effectiveNow,
                    from: bounds.from,
                    through: bounds.through,
                    metrics: const [DailyProgressGoalMetric.steps],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Container(
              key: const Key('goal_completion_weight_group'),
              padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
              decoration: BoxDecoration(
                color: weightContainerColor,
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(
                  color: colors.primary.withValues(alpha: isDark ? 0.35 : 0.25),
                ),
              ),
              child: _WeightGoalGroup(snapshot: weight),
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyGoalGroup extends StatelessWidget {
  const _DailyGoalGroup({
    required this.range,
    required this.source,
    required this.now,
    required this.from,
    required this.through,
    required this.metrics,
  });

  final ProgressAnalyticsRange range;
  final DailyGoalSourceSnapshot source;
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

    final summaries = <DailyProgressGoalMetric, DailyGoalCompletionAnalytics>{
      if (!source.loading && !source.unavailable)
        for (final metric in metrics)
          metric: DailyGoalCompletionAnalytics.calculate(
            metric: metric,
            target: source.targets[metric],
            observations: source.days[metric] ?? const <DailyGoalObservation>[],
            from: from,
            through: through,
            now: now,
            isPartial: source.partial,
          ),
    };
    final hasConfiguredUpperBoundTarget =
        !source.targetUnavailable &&
        metrics.any(
          (metric) =>
              metric.isAtOrBelowTarget &&
              _isValidTarget(source.targets[metric]),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeader(
          title: source.title,
          action: !source.loading && manageAction != null
              ? _GoalActionButton(
                  icon: Icons.tune,
                  label: source.manageLabel,
                  onPressed: manageAction,
                )
              : null,
        ),
        const SizedBox(height: AppSpacing.xs),
        if (source.loading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Semantics(
              liveRegion: true,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.pill),
                child: const LinearProgressIndicator(
                  key: Key('goal_completion_source_loading'),
                  minHeight: 6,
                  semanticsLabel: 'Loading goal completion data',
                ),
              ),
            ),
          )
        else if (source.unavailable) ...[
          _GoalNotice(
            icon: Icons.cloud_off_outlined,
            iconColor:
                semanticColors?.onWarningContainer ??
                colors.onTertiaryContainer,
            backgroundColor:
                semanticColors?.warningContainer ?? colors.tertiaryContainer,
            foregroundColor:
                semanticColors?.onWarningContainer ??
                colors.onTertiaryContainer,
            liveRegion: true,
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
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          if (retryAction != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _GoalActionButton(
                icon: Icons.refresh,
                label: 'Retry',
                onPressed: retryAction,
              ),
            ),
          ],
        ] else ...[
          if (source.targetUnavailable) ...[
            _GoalNotice(
              icon: Icons.cloud_off_outlined,
              iconColor:
                  semanticColors?.onWarningContainer ??
                  colors.onTertiaryContainer,
              backgroundColor:
                  semanticColors?.warningContainer ?? colors.tertiaryContainer,
              foregroundColor:
                  semanticColors?.onWarningContainer ??
                  colors.onTertiaryContainer,
              liveRegion: true,
              text: 'Target unavailable; completion is not assessed.',
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          for (var index = 0; index < metrics.length; index++) ...[
            if (index > 0)
              Divider(height: 1, thickness: 1, color: rowDividerColor),
            _DailyGoalRow(
              range: range,
              source: source,
              metric: metrics[index],
              summary: summaries[metrics[index]]!,
              targetUnavailable: source.targetUnavailable,
            ),
          ],
          if (hasConfiguredUpperBoundTarget) ...[
            const SizedBox(height: AppSpacing.xs),
            _GoalNotice(
              key: const Key('goal_completion_threshold_notice'),
              icon: Icons.info_outline,
              iconColor: colors.onSurfaceVariant,
              text:
                  'Calories, carbs, and fat count as met when positive and at or below target. Protein, hydration, and steps count when at or above target.',
            ),
          ],
        ],
      ],
    );
  }
}

class _DailyGoalRow extends StatelessWidget {
  const _DailyGoalRow({
    required this.range,
    required this.source,
    required this.metric,
    required this.summary,
    required this.targetUnavailable,
  });

  final ProgressAnalyticsRange range;
  final DailyGoalSourceSnapshot source;
  final DailyProgressGoalMetric metric;
  final DailyGoalCompletionAnalytics summary;
  final bool targetUnavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticColors = theme.extension<AppSemanticColors>();
    final localizations = MaterialLocalizations.of(context);
    final rawTarget = source.targets[metric];
    final hasValidTarget = !targetUnavailable && _isValidTarget(rawTarget);
    final target = hasValidTarget ? rawTarget : null;
    final latest = summary.latest;
    final isFixedWindow = range.dayCount != null;
    final isUpperBound = metric.isAtOrBelowTarget;
    final completionRate = hasValidTarget ? summary.completionRate : null;
    final adherencePercent = completionRate == null
        ? null
        : (completionRate * 100).round();
    final isFullAdherence = completionRate != null && completionRate >= 1.0;
    final hasEmptyClippedWindow = summary.windowDays == 0;
    final latestDateText = latest == null
        ? null
        : localizations.formatMediumDate(latest.date);
    final latestMet =
        hasValidTarget &&
        target != null &&
        latest != null &&
        metric.isMet(actual: latest.actual, target: target);
    final latestOverUpperBound =
        hasValidTarget &&
        isUpperBound &&
        target != null &&
        latest != null &&
        latest.actual > target;
    final latestZeroUpperBound =
        hasValidTarget && isUpperBound && latest != null && latest.actual == 0;
    final formattedTarget = target == null
        ? null
        : _formatMetricValue(metric, target);
    final targetRuleText = formattedTarget == null
        ? null
        : 'Target: ${isUpperBound ? '≤' : '≥'} $formattedTarget';
    final targetRuleSemantic = formattedTarget == null
        ? null
        : 'target ${isUpperBound ? 'at or below' : 'at least'} $formattedTarget';

    final String primaryValueText;
    if (targetUnavailable) {
      primaryValueText = 'Target unavailable';
    } else if (!hasValidTarget) {
      primaryValueText = 'Not configured';
    } else if (adherencePercent != null) {
      primaryValueText = '$adherencePercent%';
    } else if (source.partial && summary.eligibleDays > 0) {
      primaryValueText = 'Partial';
    } else {
      primaryValueText = '—';
    }

    final comparisonPhrase = isUpperBound ? 'within target' : 'on target';
    final String? adherenceCountText;
    if (!hasValidTarget || target == null) {
      adherenceCountText = null;
    } else if (hasEmptyClippedWindow) {
      adherenceCountText = null;
    } else if (summary.eligibleDays == 0) {
      adherenceCountText = source.partial
          ? 'No confirmed days · partial history'
          : 'No recorded days';
    } else {
      final dayWord = summary.eligibleDays == 1 ? 'day' : 'days';
      adherenceCountText = source.partial
          ? 'At least ${summary.completedDays} of ${summary.eligibleDays} recorded $dayWord $comparisonPhrase · partial history'
          : '${summary.completedDays} of ${summary.eligibleDays} recorded $dayWord $comparisonPhrase';
    }

    final String? coverageText;
    if (!hasValidTarget && summary.eligibleDays == 0) {
      coverageText = null;
    } else if (hasEmptyClippedWindow) {
      coverageText = 'No eligible days in this range';
    } else if (isFixedWindow) {
      coverageText = source.partial
          ? 'At least ${summary.eligibleDays} of ${summary.windowDays} days logged · partial history'
          : '${summary.eligibleDays} of ${summary.windowDays} days logged';
    } else if (summary.eligibleDays > 0) {
      coverageText = source.partial
          ? 'At least ${_daysLabel(summary.eligibleDays)} logged · partial history'
          : '${_daysLabel(summary.eligibleDays)} logged';
    } else {
      coverageText = source.partial
          ? 'No confirmed days logged · partial history'
          : null;
    }

    final currentStreak = summary.currentStreak;
    final bestStreak = summary.bestStreak;
    final streakText =
        !source.partial &&
            hasValidTarget &&
            summary.eligibleDays > 0 &&
            bestStreak != null
        ? (currentStreak == null
              ? 'Best streak: ${_daysLabel(bestStreak)}'
              : 'Streak: ${_daysLabel(currentStreak)} · Best: ${_daysLabel(bestStreak)}')
        : null;

    final String? latestText;
    if (latest == null) {
      latestText = null;
    } else if (hasValidTarget && target != null) {
      final base =
          'Latest recorded day ($latestDateText): ${_formatMetricValue(metric, latest.actual)} / $formattedTarget';
      if (latestOverUpperBound) {
        latestText = '$base · Above target';
      } else if (latestZeroUpperBound) {
        latestText = '$base · Zero logged';
      } else if (latestMet) {
        latestText = '$base · Met';
      } else {
        latestText = base;
      }
    } else {
      latestText =
          'Latest recorded day ($latestDateText): ${_formatMetricValue(metric, latest.actual)}';
    }

    final String summarySemanticLabel;
    if (targetUnavailable) {
      summarySemanticLabel =
          '${metric.label} daily goal. Target unavailable.${coverageText != null ? ' $coverageText.' : ''}${latestText != null ? ' $latestText.' : ''}';
    } else if (!hasValidTarget) {
      summarySemanticLabel =
          '${metric.label} daily goal. Not configured.${coverageText != null ? ' $coverageText.' : ''}${latestText != null ? ' $latestText.' : ''}';
    } else if (hasEmptyClippedWindow) {
      summarySemanticLabel =
          '${metric.label} daily goal, $targetRuleSemantic. No eligible days in this range.';
    } else if (summary.eligibleDays == 0) {
      summarySemanticLabel =
          '${metric.label} daily goal, $targetRuleSemantic. ${adherenceCountText ?? 'No recorded days'}.${coverageText != null ? ' $coverageText.' : ''}';
    } else if (source.partial) {
      summarySemanticLabel =
          '${metric.label} daily goal, $targetRuleSemantic. $adherenceCountText.${coverageText != null ? ' $coverageText.' : ''}';
    } else {
      summarySemanticLabel =
          '${metric.label} daily goal, $targetRuleSemantic. $adherencePercent% adherence. $adherenceCountText.${coverageText != null ? ' $coverageText.' : ''}';
    }

    final completedColor = semanticColors?.success ?? colors.primary;
    final warningColor = semanticColors?.warning ?? colors.onSurfaceVariant;
    final primaryValueStyle = adherencePercent != null
        ? AppTypography.metricSmall(theme.brightness).copyWith(
            color: isFullAdherence ? completedColor : colors.onSurface,
          )
        : targetUnavailable || !hasValidTarget
        ? theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)
        : AppTypography.metricSmall(theme.brightness).copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          );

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
                  runSpacing: AppSpacing.xs / 2,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isFullAdherence) ...[
                          ExcludeSemantics(
                            child: Icon(
                              Icons.check_circle_outline,
                              size: AppIconSizes.small,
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
                    Text(
                      primaryValueText,
                      key: adherencePercent != null
                          ? Key('goal_completion_${metric.name}_adherence_rate')
                          : null,
                      style: primaryValueStyle,
                    ),
                  ],
                ),
                if (targetRuleText != null) ...[
                  const SizedBox(height: AppSpacing.xs / 2),
                  Text(
                    targetRuleText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (completionRate != null && adherencePercent != null) ...[
            const SizedBox(height: AppSpacing.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: LinearProgressIndicator(
                key: Key('goal_completion_${metric.name}_indicator'),
                minHeight: 6,
                value: completionRate.clamp(0.0, 1.0).toDouble(),
                backgroundColor: colors.surfaceContainerHighest,
                color: isFullAdherence ? completedColor : null,
                semanticsLabel: '${metric.label} adherence rate',
                semanticsValue: '$adherencePercent%',
              ),
            ),
          ],
          if (adherenceCountText != null) ...[
            const SizedBox(height: AppSpacing.xs),
            if (source.partial && hasValidTarget && summary.eligibleDays > 0)
              _GoalNotice(
                icon: Icons.incomplete_circle,
                iconColor:
                    semanticColors?.onWarningContainer ??
                    colors.onTertiaryContainer,
                backgroundColor:
                    semanticColors?.warningContainer ??
                    colors.tertiaryContainer,
                foregroundColor:
                    semanticColors?.onWarningContainer ??
                    colors.onTertiaryContainer,
                liveRegion: true,
                text: adherenceCountText,
              )
            else
              Text(
                adherenceCountText,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: isFullAdherence
                      ? completedColor
                      : colors.onSurfaceVariant,
                  fontWeight: isFullAdherence ? FontWeight.w600 : null,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
          if (streakText != null) ...[
            const SizedBox(height: AppSpacing.xs / 2),
            Text(
              streakText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (coverageText != null) ...[
            const SizedBox(height: AppSpacing.xs / 2),
            Text(
              coverageText,
              key: Key('goal_completion_${metric.name}_coverage'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (latestText != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (latestOverUpperBound) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: ExcludeSemantics(
                      child: Icon(
                        Icons.info_outline,
                        size: AppIconSizes.small,
                        color: warningColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Expanded(
                  child: Text(
                    latestText,
                    key: Key('goal_completion_${metric.name}_latest'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: latestOverUpperBound
                          ? warningColor
                          : colors.onSurfaceVariant,
                      fontWeight: latestOverUpperBound ? FontWeight.w600 : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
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

class _WeightGoalGroup extends StatelessWidget {
  const _WeightGoalGroup({required this.snapshot});

  final WeightGoalSourceSnapshot snapshot;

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
    final completedColor = semanticColors?.success ?? colors.primary;
    final distinctLatestSinceGoalKg =
        latestKg != null &&
            (latestRecordedKg == null ||
                (latestKg - latestRecordedKg).abs() >= 0.005)
        ? latestKg
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeader(
          title: 'Long-term weight goal',
          subtitle: goalDateLabel == null
              ? 'All loaded history'
              : 'Since $goalDateLabel · all loaded history',
          action: !snapshot.loading && manageAction != null
              ? _GoalActionButton(
                  icon: Icons.tune,
                  label: snapshot.goalConfigured
                      ? 'Edit weight target'
                      : 'Set weight target',
                  onPressed: manageAction,
                )
              : null,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (snapshot.loading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Semantics(
              liveRegion: true,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.pill),
                child: const LinearProgressIndicator(
                  key: Key('goal_completion_weight_loading'),
                  minHeight: 6,
                  semanticsLabel: 'Loading long-term weight goal',
                ),
              ),
            ),
          )
        else ...[
          if (snapshot.historyUnavailable) ...[
            _GoalNotice(
              icon: Icons.cloud_off_outlined,
              iconColor:
                  semanticColors?.onWarningContainer ??
                  colors.onTertiaryContainer,
              backgroundColor:
                  semanticColors?.warningContainer ?? colors.tertiaryContainer,
              foregroundColor:
                  semanticColors?.onWarningContainer ??
                  colors.onTertiaryContainer,
              liveRegion: true,
              text:
                  'Weight history is unavailable; progress cannot be verified.',
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          if (snapshot.goalUnavailable) ...[
            _GoalNotice(
              icon: Icons.cloud_off_outlined,
              iconColor:
                  semanticColors?.onWarningContainer ??
                  colors.onTertiaryContainer,
              backgroundColor:
                  semanticColors?.warningContainer ?? colors.tertiaryContainer,
              foregroundColor:
                  semanticColors?.onWarningContainer ??
                  colors.onTertiaryContainer,
              liveRegion: true,
              text: 'Weight target is unavailable.',
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          if (!snapshot.goalUnavailable && !snapshot.goalConfigured) ...[
            Text(
              'No weight target configured.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (latestRecordedKg != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
                child: Text(
                  'Latest: ${latestRecordedKg.toStringAsFixed(2)} kg',
                  style: AppTypography.metricSmall(theme.brightness)
                      .copyWith(color: colors.onSurface),
                ),
              )
            else if (!snapshot.historyUnavailable)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
                child: Text(
                  'No weight measurements recorded.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
          ] else if (snapshot.goalUnavailable && latestRecordedKg != null) ...[
            Text(
              'Latest: ${latestRecordedKg.toStringAsFixed(2)} kg',
              style: AppTypography.metricSmall(theme.brightness)
                  .copyWith(color: colors.onSurface),
            ),
          ] else if (snapshot.goalUnavailable &&
              !snapshot.historyUnavailable) ...[
            Text(
              'No weight measurements recorded.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ] else if (snapshot.goalConfigured && !snapshot.goalUnavailable) ...[
            if (targetKg != null)
              Text(
                latestRecordedKg != null
                    ? 'Goal: ${targetKg.toStringAsFixed(2)} kg · Latest: ${latestRecordedKg.toStringAsFixed(2)} kg'
                    : snapshot.historyUnavailable
                    ? 'Goal: ${targetKg.toStringAsFixed(2)} kg'
                    : 'Goal: ${targetKg.toStringAsFixed(2)} kg · No measurements',
                style: AppTypography.metricSmall(theme.brightness)
                    .copyWith(color: colors.onSurface),
              ),
            if (!snapshot.historyUnavailable) ...[
              if (progress.isPartial) ...[
                const SizedBox(height: AppSpacing.xs),
                _GoalNotice(
                  key: const Key('goal_completion_weight_partial'),
                  icon: Icons.incomplete_circle,
                  iconColor:
                      semanticColors?.onWarningContainer ??
                      colors.onTertiaryContainer,
                  backgroundColor:
                      semanticColors?.warningContainer ??
                      colors.tertiaryContainer,
                  foregroundColor:
                      semanticColors?.onWarningContainer ??
                      colors.onTertiaryContainer,
                  liveRegion: true,
                  text: 'Weight history is partial; start weight and direction may be unavailable.',
                ),
              ],
              if (progress.baselineUnavailable) ...[
                const SizedBox(height: AppSpacing.xs),
                _GoalNotice(
                  key: const Key('goal_completion_weight_baseline_unavailable'),
                  icon: Icons.info_outline,
                  iconColor:
                      semanticColors?.onInfoContainer ??
                      colors.onSecondaryContainer,
                  backgroundColor:
                      semanticColors?.infoContainer ??
                      colors.secondaryContainer,
                  foregroundColor:
                      semanticColors?.onInfoContainer ??
                      colors.onSecondaryContainer,
                  text: 'Starting weight is unavailable; log a weight or set your current weight in Profile to track progress.',
                ),
              ],
              if (distinctLatestSinceGoalKg != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    'Latest since target date: ${distinctLatestSinceGoalKg.toStringAsFixed(2)} kg',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              if (startingKg != null &&
                  !progress.baselineUnavailable &&
                  !progress.targetReached &&
                  remainingKg != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    'Start: ${startingKg.toStringAsFixed(2)} kg · Remaining: ${remainingKg.toStringAsFixed(2)} kg',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                )
              else ...[
                if (startingKg != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      'Start: ${startingKg.toStringAsFixed(2)} kg',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                if (!progress.baselineUnavailable &&
                    !progress.targetReached &&
                    remainingKg != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      'Remaining: ${remainingKg.toStringAsFixed(2)} kg',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
              if (!progress.baselineUnavailable && progress.targetReached)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.check_circle_outline,
                          size: AppIconSizes.small,
                          color: completedColor,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          'Target reached.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: completedColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (!progress.baselineUnavailable && amountAchievedKg != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
                  child: Text(
                    _weightMovementText(amountAchievedKg),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              if (progressFraction != null) ...[
                const SizedBox(height: AppSpacing.sm),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  child: LinearProgressIndicator(
                    key: const Key('goal_completion_weight_indicator'),
                    minHeight: 6,
                    value: progressFraction,
                    backgroundColor: colors.surfaceContainerHighest,
                    color:
                        !progress.baselineUnavailable && progress.targetReached
                        ? completedColor
                        : null,
                    semanticsLabel: 'Long-term weight goal progress',
                    semanticsValue: '${(progressFraction * 100).round()}%',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    _weightProgressLabel(progressFraction, progress.direction),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color:
                          !progress.baselineUnavailable &&
                              progress.targetReached
                          ? completedColor
                          : colors.onSurfaceVariant,
                      fontWeight:
                          !progress.baselineUnavailable &&
                              progress.targetReached
                          ? FontWeight.w600
                          : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ] else if (progress.direction != WeightGoalDirection.undetermined)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
                  child: Text(
                    'Direction: ${progress.direction == WeightGoalDirection.gain ? 'gain' : 'loss'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              if (!progress.baselineUnavailable && _isProfileBaseline(progress))
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
                  child: Text(
                    'Baseline source: saved profile weight',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              if (!progress.baselineUnavailable &&
                  progress.insufficientMeasurementHistory &&
                  startingKg != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    latestRecordedKg == null
                        ? 'Log a weight measurement to compare progress from your starting weight.'
                        : 'Log another weight measurement to compare progress from your starting weight.',
                    key: const Key('goal_completion_weight_insufficient'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              if (startingKg == null &&
                  !progress.baselineUnavailable &&
                  !progress.isPartial)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    'No measurements recorded since target date.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ],
        ],
        if (retryAction != null &&
            (snapshot.historyUnavailable || snapshot.goalUnavailable)) ...[
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _GoalActionButton(
              buttonKey: const Key('goal_completion_weight_retry'),
              icon: Icons.refresh,
              label: 'Retry weight progress',
              onPressed: retryAction,
            ),
          ),
        ],
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title, this.subtitle, this.action});

  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            _GroupHeading(title: title),
            ?action,
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: AppSpacing.xs / 2),
          Text(
            subtitle!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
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

class _GoalActionButton extends StatelessWidget {
  const _GoalActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.buttonKey,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) => TextButton(
    key: buttonKey,
    style: _goalActionButtonStyle(),
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: Icon(icon, size: AppIconSizes.standard)),
        const SizedBox(width: AppSpacing.xs),
        Flexible(child: Text(label, softWrap: true)),
      ],
    ),
  );
}

class _GoalNotice extends StatelessWidget {
  const _GoalNotice({
    required this.icon,
    required this.iconColor,
    required this.text,
    this.backgroundColor,
    this.foregroundColor,
    this.liveRegion = false,
    super.key,
  });

  final IconData icon;
  final Color iconColor;
  final String text;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: ExcludeSemantics(
            child: Icon(icon, size: AppIconSizes.small, color: iconColor),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            text,
            softWrap: true,
            style: theme.textTheme.bodySmall?.copyWith(
              color: foregroundColor ?? theme.colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
    final content = backgroundColor == null
        ? row
        : Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(AppRadii.compact),
            ),
            child: row,
          );
    return liveRegion ? Semantics(liveRegion: true, child: content) : content;
  }
}

ButtonStyle _goalActionButtonStyle() => TextButton.styleFrom(
  minimumSize: const Size(AppSizes.minimumTapTarget, AppSizes.minimumTapTarget),
  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
  tapTargetSize: MaterialTapTargetSize.padded,
);

String _unavailableMetricText(
  DailyProgressGoalMetric metric,
  DailyGoalSourceSnapshot source,
) {
  if (source.targetUnavailable) {
    return '${metric.label}: target unavailable.';
  }
  final target = source.targets[metric];
  if (target == null || !_isValidTarget(target)) {
    return '${metric.label}: not configured.';
  }
  return '${metric.label}: target ${_formatMetricValue(metric, target)}';
}

bool _isValidTarget(double? value) =>
    value != null && value.isFinite && value > 0;

String _formatMetricValue(DailyProgressGoalMetric metric, double value) {
  if (metric == DailyProgressGoalMetric.hydration) {
    final rounded = value.round();
    return rounded >= 1000
        ? '${(rounded / 1000).toStringAsFixed(rounded % 1000 == 0 ? 0 : 2)} L'
        : '$rounded ml';
  }
  return '${_format(value)} ${metric.unit}';
}

String _daysLabel(int count) => count == 1 ? '1 day' : '$count days';

String _weightMovementText(double amountAchievedKg) {
  if (amountAchievedKg.abs() < 0.005) {
    return 'No change from start (0.00 kg)';
  }
  if (amountAchievedKg > 0) {
    return 'Moved toward target: +${amountAchievedKg.toStringAsFixed(2)} kg';
  }
  return 'Moved away from target: ${amountAchievedKg.toStringAsFixed(2)} kg';
}

String _weightProgressLabel(
  double progressFraction,
  WeightGoalDirection direction,
) {
  final percent = (progressFraction * 100).round();
  return switch (direction) {
    WeightGoalDirection.loss => '$percent% · Loss goal',
    WeightGoalDirection.gain => '$percent% · Gain goal',
    WeightGoalDirection.undetermined => '$percent%',
  };
}

bool _isProfileBaseline(WeightGoalTrackingAnalytics progress) =>
    progress.baselineSource == WeightGoalBaselineSource.profileCurrentWeight ||
    progress.baselineSource ==
        WeightGoalBaselineSource.fitnessTargetsCurrentWeight ||
    progress.snapshotSource ==
        WeightGoalStartingWeightSource.profileCurrentWeight ||
    progress.snapshotSource ==
        WeightGoalStartingWeightSource.fitnessTargetsCurrentWeight;

String _format(double value) => formatStepAverage(value);
