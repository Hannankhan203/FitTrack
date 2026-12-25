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
    this.unauthenticated = false,
  }) : targets = Map.unmodifiable(targets),
       days = Map.unmodifiable({
         for (final entry in days.entries)
           entry.key: List<DailyGoalObservation>.unmodifiable(entry.value),
       });

  final String title;
  final String manageLabel;
  final bool loading;
  final bool unauthenticated;
  final bool unavailable;
  final bool targetUnavailable;
  final bool partial;
  final Map<DailyProgressGoalMetric, double?> targets;
  final Map<DailyProgressGoalMetric, List<DailyGoalObservation>> days;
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
    this.visible = true,
    this.highlightAchievement = false,
    this.now,
    this.dateRange,
    super.key,
  });

  final ProgressAnalyticsRange range;
  final DailyGoalSourceSnapshot nutrition;
  final DailyGoalSourceSnapshot hydration;
  final DailyGoalSourceSnapshot steps;
  final bool visible;
  final bool highlightAchievement;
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
    final ({DateTime? from, DateTime through}) bounds = dateRange != null
        ? (from: dateRange!.from, through: dateRange!.through)
        : range.analyticsBounds(now: effectiveNow);
    final groupDividerColor = colors.outlineVariant.withValues(alpha: 0.55);
    final dailyContainerColor = isDark
        ? (surfaces?.raised ?? colors.surfaceContainer).withValues(alpha: 0.65)
        : colors.surfaceContainerLow;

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
                secondaryStyle: highlightAchievement
                    ? FitTrackAmbientStyle.energyPulse
                    : null,
                accentColor: highlightAchievement
                    ? (semanticColors?.success ?? colors.primary)
                    : colors.primary,
                intensity: highlightAchievement ? 0.44 : 0.34,
                opacity: isDark ? 0.14 : 0.08,
                borderRadius: BorderRadius.circular(AppRadii.control),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                visible: visible,
                child: SectionHeader(
                  title: 'Goal completion',
                  subtitle: '${range.label} vs current targets',
                  semanticHeader: true,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Adherence measures how often recorded days met their goals. Days without recorded data are excluded.',
              key: const Key('goal_completion_overview_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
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
  final DateTime? from;
  final DateTime through;
  final List<DailyProgressGoalMetric> metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticColors = theme.extension<AppSemanticColors>();
    final rowDividerColor = colors.outlineVariant.withValues(alpha: 0.45);
    final retryAction = source.unauthenticated ? null : source.onRetry;
    final manageAction = source.unauthenticated ? null : source.onManage;

    final summaries = <DailyProgressGoalMetric, DailyGoalCompletionAnalytics>{
      if (!source.loading && !source.unauthenticated && !source.unavailable)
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
          action: !source.loading && !source.unauthenticated && manageAction != null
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
        else if (source.unauthenticated)
          _GoalNotice(
            key: Key('goal_completion_unauthenticated_${metrics.first.name}'),
            icon: Icons.person_outline,
            iconColor: colors.onSurfaceVariant,
            backgroundColor: colors.surfaceContainerHighest,
            foregroundColor: colors.onSurfaceVariant,
            liveRegion: true,
            text: 'Sign in to view goal completion.',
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
    final surfaces = theme.extension<AppSurfaceColors>();
    final localizations = MaterialLocalizations.of(context);
    final rawTarget = source.targets[metric];
    final hasValidTarget = !targetUnavailable && _isValidTarget(rawTarget);
    final target = hasValidTarget ? rawTarget : null;
    final latest = summary.latest;
    final isFixedWindow = summary.windowDays != null;
    final isUpperBound = metric.isAtOrBelowTarget;
    final completionRate = hasValidTarget ? summary.completionRate : null;
    final adherencePercent = completionRate == null
        ? null
        : (completionRate * 100).round();
    final isFullAdherence = completionRate != null && completionRate >= 1.0;
    final isSingleDaySample = summary.eligibleDays == 1;
    final hasMultiDaySuccess = isFullAdherence && summary.eligibleDays > 1;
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
    } else if (isFixedWindow && summary.windowDays != null) {
      final windowDays = summary.windowDays!;
      final unrecordedDays = summary.unrecordedDays ?? 0;
      if (source.partial) {
        coverageText =
            'Logging coverage: at least ${summary.eligibleDays} of $windowDays days recorded · partial history';
      } else {
        final coveragePercent = summary.loggingCoverage == null
            ? null
            : (summary.loggingCoverage! * 100).round();
        final coverageBase = coveragePercent == null
            ? 'Logging coverage: ${summary.eligibleDays} of $windowDays days'
            : 'Logging coverage: ${summary.eligibleDays} of $windowDays days ($coveragePercent%)';
        coverageText = unrecordedDays > 0
            ? '$coverageBase · $unrecordedDays unrecorded (excluded)'
            : coverageBase;
      }
    } else if (summary.eligibleDays > 0) {
      coverageText = source.partial
          ? 'Logging coverage: at least ${_daysLabel(summary.eligibleDays)} recorded · partial history'
          : 'Logging coverage: ${_daysLabel(summary.eligibleDays)} recorded';
    } else {
      coverageText = source.partial
          ? 'Logging coverage: no confirmed days recorded · partial history'
          : 'Logging coverage: 0 recorded days';
    }

    final currentStreak = summary.currentStreak;
    final bestStreak = summary.bestStreak;
    final String? streakText;
    if (!source.partial &&
        hasValidTarget &&
        summary.eligibleDays > 0 &&
        bestStreak != null) {
      final sampleContext = isSingleDaySample
          ? ' (1 recorded day so far; consecutive qualifying days)'
          : ' (consecutive qualifying days)';
      streakText = currentStreak == null
          ? 'Best streak: ${_daysLabel(bestStreak)}$sampleContext'
          : 'Current streak: ${_daysLabel(currentStreak)} · Best streak: ${_daysLabel(bestStreak)}$sampleContext';
    } else {
      streakText = null;
    }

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
        latestText =
            '$base · ${isUpperBound ? 'Within target' : 'Goal reached'}';
      } else {
        latestText = '$base · Below target';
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
          '${metric.label} daily goal, $targetRuleSemantic. $adherencePercent% of recorded days (recorded-day adherence). $adherenceCountText.${coverageText != null ? ' $coverageText.' : ''}';
    }

    final completedColor = semanticColors?.success ?? colors.primary;
    final warningColor = semanticColors?.warning ?? colors.onSurfaceVariant;
    final primaryValueStyle = adherencePercent != null
        ? AppTypography.metricSmall(theme.brightness).copyWith(
            color: hasMultiDaySuccess ? completedColor : colors.onSurface,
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
                        if (hasMultiDaySuccess) ...[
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
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs / 2,
                      children: [
                        Text(
                          primaryValueText,
                          key: adherencePercent != null
                              ? Key('goal_completion_${metric.name}_adherence_rate')
                              : null,
                          style: primaryValueStyle,
                        ),
                        if (adherencePercent != null)
                          Text(
                            'of recorded days',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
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
            Container(
              key: Key('goal_completion_${metric.name}_adherence_panel'),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: surfaces?.base ?? colors.surface,
                borderRadius: BorderRadius.circular(AppRadii.compact),
                border: Border.all(
                  color: colors.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs / 2,
                    children: [
                      Text(
                        'Recorded-day adherence',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (isSingleDaySample)
                        Text(
                          '1-day sample',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    child: LinearProgressIndicator(
                      key: Key('goal_completion_${metric.name}_indicator'),
                      minHeight: 6,
                      value: completionRate.clamp(0.0, 1.0).toDouble(),
                      backgroundColor: colors.surfaceContainerHighest,
                      color: hasMultiDaySuccess ? completedColor : null,
                      semanticsLabel: '${metric.label} recorded-day adherence',
                      semanticsValue: '$adherencePercent%',
                    ),
                  ),
                  if (adherenceCountText != null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      adherenceCountText,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: hasMultiDaySuccess
                            ? completedColor
                            : colors.onSurfaceVariant,
                        fontWeight: hasMultiDaySuccess ? FontWeight.w600 : null,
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
                ],
              ),
            ),
          ] else ...[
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
          ],
          if (streakText != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              streakText,
              key: Key('goal_completion_${metric.name}_streak'),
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

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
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
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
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

String _format(double value) => formatStepAverage(value);
