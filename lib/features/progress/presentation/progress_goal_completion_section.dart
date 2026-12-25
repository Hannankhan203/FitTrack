import 'dart:math' as math;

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

/// Read-only historical adherence summary; goal edits stay in feature screens.
class ProgressGoalCompletionSection extends StatelessWidget {
  const ProgressGoalCompletionSection({
    this.range = GoalCompletionRange.sevenDays,
    required this.nutrition,
    required this.hydration,
    required this.steps,
    this.onRangeChanged,
    this.visible = true,
    this.highlightAchievement = false,
    this.now,
    this.dateRange,
    super.key,
  });

  final GoalCompletionRange range;
  final DailyGoalSourceSnapshot nutrition;
  final DailyGoalSourceSnapshot hydration;
  final DailyGoalSourceSnapshot steps;
  final ValueChanged<GoalCompletionRange>? onRangeChanged;
  final bool visible;
  final bool highlightAchievement;
  final DateTime? now;
  final ({DateTime from, DateTime through})? dateRange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticColors = theme.extension<AppSemanticColors>();
    final isDark = theme.brightness == Brightness.dark;
    final effectiveNow = now ?? DateTime.now();
    final ({DateTime from, DateTime through}) bounds = () {
      if (dateRange == null) {
        return range.calendarBounds(now: effectiveNow);
      }
      final requestedFrom = _calendarDate(dateRange!.from);
      final requestedThrough = _calendarDate(dateRange!.through);
      final maxAllowedFrom = requestedThrough.subtract(
        const Duration(days: GoalCompletionRange.maxDays - 1),
      );
      return (
        from: requestedFrom.isBefore(maxAllowedFrom)
            ? maxAllowedFrom
            : requestedFrom,
        through: requestedThrough,
      );
    }();
    final groupDividerColor = colors.outlineVariant.withValues(alpha: 0.45);
    const showWindowLegend = true;

    final legendFlags = _collectUpperBoundLegendFlags(
      source: nutrition,
      from: bounds.from,
      through: bounds.through,
      now: effectiveNow,
    );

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
              'Recorded-day adherence reflects logged days only; unrecorded days are shown separately.',
              key: const Key('goal_completion_overview_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            _GoalCompletionRangeSelector(
              selected: range,
              onSelected: onRangeChanged,
            ),
            const SizedBox(height: AppSpacing.sm),
            _StatusLegend(
              key: const Key('goal_completion_legend'),
              includeWithinLimit: legendFlags.hasWithinLimit,
              includeExceeded: legendFlags.hasExceeded,
              includeUnrecorded: showWindowLegend,
            ),
            const SizedBox(height: AppSpacing.md),
            Column(
              key: const Key('goal_completion_daily_group'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DailyGoalGroup(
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
                  source: steps,
                  now: effectiveNow,
                  from: bounds.from,
                  through: bounds.through,
                  metrics: const [DailyProgressGoalMetric.steps],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalCompletionRangeSelector extends StatelessWidget {
  const _GoalCompletionRangeSelector({
    required this.selected,
    required this.onSelected,
  });

  final GoalCompletionRange selected;
  final ValueChanged<GoalCompletionRange>? onSelected;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const Key('goal_completion_range_selector'),
      container: true,
      label: 'Goal completion date range',
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: [
          for (final option in GoalCompletionRange.values)
            ChoiceChip(
              key: Key('goal_completion_range_${option.name}'),
              label: Text(option.label),
              selected: selected == option,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (_) => onSelected?.call(option),
            ),
        ],
      ),
    );
  }
}

class _StatusLegend extends StatelessWidget {
  const _StatusLegend({
    required this.includeWithinLimit,
    required this.includeExceeded,
    required this.includeUnrecorded,
    super.key,
  });

  final bool includeWithinLimit;
  final bool includeExceeded;
  final bool includeUnrecorded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticColors = theme.extension<AppSemanticColors>();
    final surfaces = theme.extension<AppSurfaceColors>();
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return ExcludeSemantics(
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _LegendItem(
            swatch: _DayStatusSwatch.met(
              colors: colors,
              semanticColors: semanticColors,
              size: 14,
              iconSize: 10,
            ),
            label: 'Met',
            style: labelStyle,
          ),
          if (includeWithinLimit)
            _LegendItem(
              swatch: _DayStatusSwatch.withinLimit(
                colors: colors,
                surfaces: surfaces,
                size: 14,
                iconSize: 10,
              ),
              label: 'Within limit',
              style: labelStyle,
            ),
          _LegendItem(
            swatch: _DayStatusSwatch.notMet(
              colors: colors,
              size: 14,
              iconSize: 10,
            ),
            label: 'Not met',
            style: labelStyle,
          ),
          if (includeExceeded)
            _LegendItem(
              swatch: _DayStatusSwatch.exceeded(
                colors: colors,
                size: 14,
                iconSize: 10,
              ),
              label: 'Exceeded',
              style: labelStyle,
            ),
          if (includeUnrecorded)
            _LegendItem(
              swatch: _DayStatusSwatch.unrecorded(
                colors: colors,
                surfaces: surfaces,
                size: 14,
              ),
              label: 'Unrecorded',
              style: labelStyle,
            ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.swatch,
    required this.label,
    required this.style,
  });

  final Widget swatch;
  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      swatch,
      const SizedBox(width: AppSpacing.xs),
      Flexible(child: Text(label, style: style)),
    ],
  );
}

class _DailyGoalGroup extends StatelessWidget {
  const _DailyGoalGroup({
    required this.source,
    required this.now,
    required this.from,
    required this.through,
    required this.metrics,
  });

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
    final rowDividerColor = colors.outlineVariant.withValues(alpha: 0.35);
    final retryAction = source.unauthenticated ? null : source.onRetry;
    final manageAction = source.unauthenticated ? null : source.onManage;

    final summaries = <DailyProgressGoalMetric, DailyGoalCompletionAnalytics>{
      if (!source.loading && !source.unauthenticated && !source.unavailable)
        for (final metric in metrics)
          metric: DailyGoalCompletionAnalytics.calculate(
            metric: metric,
            target: source.targets[metric],
            observations:
                source.days[metric] ?? const <DailyGoalObservation>[],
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
              metric.isAtOrBelowTarget && _isValidTarget(source.targets[metric]),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeader(
          title: source.title,
          action:
              !source.loading && !source.unauthenticated && manageAction != null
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
              source: source,
              metric: metrics[index],
              summary: summaries[metrics[index]]!,
              from: from,
              through: through,
              now: now,
              targetUnavailable: source.targetUnavailable,
            ),
          ],
          if (hasConfiguredUpperBoundTarget) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Calories, carbs, and fat: positive intake below limit is within limit (not achieved); exact match reaches the limit. Protein, hydration, and steps: ≥ target.',
              key: const Key('goal_completion_threshold_notice'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ],
    );
  }
}

enum _DayGoalStatus {
  met('Met'),
  withinLimit('Within limit'),
  notMet('Not met'),
  exceeded('Exceeded'),
  unrecorded('Unrecorded');

  const _DayGoalStatus(this.label);

  final String label;
}

class _DailyGoalRow extends StatelessWidget {
  const _DailyGoalRow({
    required this.source,
    required this.metric,
    required this.summary,
    required this.from,
    required this.through,
    required this.now,
    required this.targetUnavailable,
  });

  final DailyGoalSourceSnapshot source;
  final DailyProgressGoalMetric metric;
  final DailyGoalCompletionAnalytics summary;
  final DateTime? from;
  final DateTime through;
  final DateTime now;
  final bool targetUnavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rawTarget = source.targets[metric];
    final hasValidTarget = !targetUnavailable && _isValidTarget(rawTarget);
    final target = hasValidTarget ? rawTarget : null;

    if (targetUnavailable || !hasValidTarget) {
      final statusLabel = targetUnavailable
          ? 'Target unavailable'
          : 'Not configured';
      return Semantics(
        key: Key('goal_completion_${metric.name}'),
        container: true,
        excludeSemantics: true,
        label: '${metric.label} daily goal. $statusLabel.',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs / 2,
            children: [
              Text(metric.label, style: theme.textTheme.titleSmall),
              Text(
                statusLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isUpperBound = metric.isAtOrBelowTarget;
    final formattedTarget = _formatMetricValue(metric, target!);
    final targetRuleText = 'Target: ${isUpperBound ? '≤' : '≥'} $formattedTarget';
    final targetRuleSemantic =
        'target ${isUpperBound ? 'at or below' : 'at least'} $formattedTarget';

    final windowDays = summary.windowDays;
    final isFixedWindow = windowDays != null;
    final hasEmptyClippedWindow = windowDays == 0;
    final eligibleDays = summary.eligibleDays;
    final metDays = summary.completedDays ?? 0;
    final withinLimitDays = summary.withinLimitDays ?? 0;
    final exceededDays = summary.exceededDays ?? 0;
    final notMetDays = math.max(
      0,
      eligibleDays - metDays - withinLimitDays - exceededDays,
    );
    final unrecordedDays = summary.unrecordedDays ?? 0;
    final completionRate = summary.completionRate;
    final adherencePercent = completionRate == null
        ? null
        : (completionRate * 100).round();
    final dayWord = eligibleDays == 1 ? 'day' : 'days';
    final breakdownSummary = _formatGoalStatusBreakdown(
      metDays: metDays,
      withinLimitDays: withinLimitDays,
      notMetDays: notMetDays,
      exceededDays: exceededDays,
      separator: ' · ',
    );

    final String rightTitle;
    final String? rightSubtitle;
    if (hasEmptyClippedWindow) {
      rightTitle = 'No eligible days';
      rightSubtitle = null;
    } else if (source.partial) {
      rightTitle = 'Partial history';
      rightSubtitle = eligibleDays == 0
          ? 'No confirmed days'
          : 'At least $metDays of $eligibleDays $dayWord met';
    } else if (eligibleDays == 0) {
      rightTitle = 'No recorded days';
      rightSubtitle = null;
    } else {
      rightTitle = '$metDays of $eligibleDays $dayWord met';
      rightSubtitle = '$adherencePercent% of recorded days';
    }

    final String? coverageText;
    if (hasEmptyClippedWindow) {
      coverageText = 'No eligible days in this range';
    } else if (isFixedWindow) {
      if (source.partial) {
        coverageText =
            'At least $eligibleDays of $windowDays days recorded · partial history';
      } else {
        final coveragePercent = summary.loggingCoverage == null
            ? 0
            : (summary.loggingCoverage! * 100).round();
        coverageText =
            '$breakdownSummary · $unrecordedDays unrecorded ($coveragePercent% of $windowDays days)';
      }
    } else {
      if (source.partial) {
        coverageText = eligibleDays == 0
            ? 'No confirmed days recorded · partial history'
            : 'At least ${_daysLabel(eligibleDays)} recorded · partial history';
      } else if (eligibleDays == 0) {
        coverageText = '0 recorded days';
      } else {
        coverageText = '$breakdownSummary · ${_daysLabel(eligibleDays)} recorded';
      }
    }

    final currentStreak = summary.currentStreak;
    final bestStreak = summary.bestStreak;
    final String? streakText;
    if (!source.partial &&
        eligibleDays > 0 &&
        bestStreak != null &&
        bestStreak >= 2) {
      streakText = currentStreak == null
          ? 'Best streak: ${_daysLabel(bestStreak)}'
          : 'Current streak: ${_daysLabel(currentStreak)} · Best: ${_daysLabel(bestStreak)}';
    } else {
      streakText = null;
    }

    final dayEntries =
        (!source.partial &&
            !hasEmptyClippedWindow &&
            isFixedWindow &&
            windowDays > 0)
        ? _buildWindowDays(
            metric: metric,
            target: target,
            observations:
                source.days[metric] ?? const <DailyGoalObservation>[],
            from: from!,
            through: through,
            now: now,
          )
        : const <({DateTime date, _DayGoalStatus status})>[];

    final String headerSemanticLabel;
    if (hasEmptyClippedWindow) {
      headerSemanticLabel =
          '${metric.label} daily goal, $targetRuleSemantic. No eligible days in this range.';
    } else if (source.partial) {
      headerSemanticLabel =
          '${metric.label} daily goal, $targetRuleSemantic. $rightSubtitle. $coverageText.';
    } else if (eligibleDays == 0) {
      headerSemanticLabel =
          '${metric.label} daily goal, $targetRuleSemantic. No recorded days. $coverageText.';
    } else {
      headerSemanticLabel =
          '${metric.label} daily goal, $targetRuleSemantic. $metDays of $eligibleDays recorded $dayWord met, $adherencePercent% of recorded days. $coverageText.';
    }

    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final rightTitleStyle =
        (eligibleDays == 0 || source.partial || hasEmptyClippedWindow)
        ? theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)
        : AppTypography.metricSmall(theme.brightness);

    return Padding(
      key: Key('goal_completion_${metric.name}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            excludeSemantics: true,
            label: headerSemanticLabel,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stackHeader =
                    constraints.maxWidth < 280 || textScale >= 1.5;
                final leftBlock = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      metric.label,
                      softWrap: true,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      targetRuleText,
                      softWrap: true,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                );
                final rightBlock = Column(
                  crossAxisAlignment: stackHeader
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      rightTitle,
                      softWrap: true,
                      style: rightTitleStyle,
                    ),
                    if (rightSubtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        rightSubtitle,
                        key: adherencePercent != null
                            ? Key('goal_completion_${metric.name}_adherence_rate')
                            : null,
                        softWrap: true,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                );
                if (stackHeader) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      leftBlock,
                      const SizedBox(height: AppSpacing.xs),
                      rightBlock,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: leftBlock),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(child: rightBlock),
                  ],
                );
              },
            ),
          ),
          if (dayEntries.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            if (dayEntries.length <= 7)
              _DayIndicatorsStrip(
                key: Key('goal_completion_${metric.name}_day_indicators'),
                metricLabel: metric.label,
                entries: dayEntries,
              )
            else
              _WindowBreakdownBar(
                key: Key('goal_completion_${metric.name}_window_bar'),
                metric: metric,
                metricLabel: metric.label,
                windowDays: dayEntries.length,
                metDays: metDays,
                withinLimitDays: withinLimitDays,
                notMetDays: notMetDays,
                exceededDays: exceededDays,
                unrecordedDays: unrecordedDays,
              ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            coverageText,
            key: Key('goal_completion_${metric.name}_coverage'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (streakText != null) ...[
            const SizedBox(height: AppSpacing.xs / 2),
            Text(
              streakText,
              key: Key('goal_completion_${metric.name}_streak'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DayIndicatorsStrip extends StatelessWidget {
  const _DayIndicatorsStrip({
    required this.metricLabel,
    required this.entries,
    super.key,
  });

  final String metricLabel;
  final List<({DateTime date, _DayGoalStatus status})> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticColors = theme.extension<AppSemanticColors>();
    final surfaces = theme.extension<AppSurfaceColors>();
    final localizations = MaterialLocalizations.of(context);

    return Row(
      children: [
        for (var index = 0; index < entries.length; index++) ...[
          if (index > 0) const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Builder(
              builder: (context) {
                final entry = entries[index];
                final localDate = DateTime(
                  entry.date.year,
                  entry.date.month,
                  entry.date.day,
                );
                final shortDate = localizations.formatShortMonthDay(localDate);
                final fullDate = localizations.formatMediumDate(localDate);
                final semantic =
                    '$metricLabel, $shortDate: ${entry.status.label}';
                final swatch = switch (entry.status) {
                  _DayGoalStatus.met => _DayStatusSwatch.met(
                    colors: colors,
                    semanticColors: semanticColors,
                    height: 22,
                    iconSize: 13,
                  ),
                  _DayGoalStatus.withinLimit => _DayStatusSwatch.withinLimit(
                    colors: colors,
                    surfaces: surfaces,
                    height: 22,
                    iconSize: 13,
                  ),
                  _DayGoalStatus.notMet => _DayStatusSwatch.notMet(
                    colors: colors,
                    height: 22,
                    iconSize: 13,
                  ),
                  _DayGoalStatus.exceeded => _DayStatusSwatch.exceeded(
                    colors: colors,
                    height: 22,
                    iconSize: 13,
                  ),
                  _DayGoalStatus.unrecorded => _DayStatusSwatch.unrecorded(
                    colors: colors,
                    surfaces: surfaces,
                    height: 22,
                  ),
                };
                return Semantics(
                  container: true,
                  excludeSemantics: true,
                  label: semantic,
                  child: Tooltip(
                    message: '$fullDate · ${entry.status.label}',
                    child: swatch,
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _DayStatusSwatch extends StatelessWidget {
  const _DayStatusSwatch({
    required this.backgroundColor,
    required this.borderColor,
    required this.child,
    this.size,
    this.height,
  });

  factory _DayStatusSwatch.met({
    required ColorScheme colors,
    required AppSemanticColors? semanticColors,
    double? size,
    double? height,
    required double iconSize,
  }) => _DayStatusSwatch(
    size: size,
    height: height,
    backgroundColor:
        semanticColors?.successContainer ?? colors.secondaryContainer,
    borderColor: semanticColors?.success ?? colors.primary,
    child: Icon(
      Icons.check_rounded,
      size: iconSize,
      color: semanticColors?.onSuccessContainer ?? colors.onSecondaryContainer,
    ),
  );

  factory _DayStatusSwatch.withinLimit({
    required ColorScheme colors,
    required AppSurfaceColors? surfaces,
    double? size,
    double? height,
    required double iconSize,
  }) => _DayStatusSwatch(
    size: size,
    height: height,
    backgroundColor: surfaces?.raised ?? colors.surfaceContainerHighest,
    borderColor: colors.outline,
    child: Icon(
      Icons.horizontal_rule_rounded,
      size: iconSize,
      color: colors.onSurfaceVariant,
    ),
  );

  factory _DayStatusSwatch.notMet({
    required ColorScheme colors,
    double? size,
    double? height,
    required double iconSize,
  }) => _DayStatusSwatch(
    size: size,
    height: height,
    backgroundColor: colors.tertiaryContainer,
    borderColor: colors.tertiary,
    child: Icon(
      Icons.close_rounded,
      size: iconSize,
      color: colors.onTertiaryContainer,
    ),
  );

  factory _DayStatusSwatch.exceeded({
    required ColorScheme colors,
    double? size,
    double? height,
    required double iconSize,
  }) => _DayStatusSwatch(
    size: size,
    height: height,
    backgroundColor: colors.errorContainer,
    borderColor: colors.error,
    child: Icon(
      Icons.arrow_upward_rounded,
      size: iconSize,
      color: colors.onErrorContainer,
    ),
  );

  factory _DayStatusSwatch.unrecorded({
    required ColorScheme colors,
    required AppSurfaceColors? surfaces,
    double? size,
    double? height,
  }) => _DayStatusSwatch(
    size: size,
    height: height,
    backgroundColor: (surfaces?.raised ?? colors.surfaceContainerHighest)
        .withValues(alpha: 0.45),
    borderColor: colors.outlineVariant.withValues(alpha: 0.8),
    child: Container(
      width: 4,
      height: 4,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.onSurfaceVariant.withValues(alpha: 0.35),
      ),
    ),
  );

  final Color backgroundColor;
  final Color borderColor;
  final Widget child;
  final double? size;
  final double? height;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size ?? height,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(size != null ? 4 : 6),
      border: Border.all(color: borderColor, width: 1.1),
    ),
    child: child,
  );
}

class _WindowBreakdownBar extends StatelessWidget {
  const _WindowBreakdownBar({
    required this.metric,
    required this.metricLabel,
    required this.windowDays,
    required this.metDays,
    required this.withinLimitDays,
    required this.notMetDays,
    required this.exceededDays,
    required this.unrecordedDays,
    super.key,
  });

  final DailyProgressGoalMetric metric;
  final String metricLabel;
  final int windowDays;
  final int metDays;
  final int withinLimitDays;
  final int notMetDays;
  final int exceededDays;
  final int unrecordedDays;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticColors = theme.extension<AppSemanticColors>();
    final surfaces = theme.extension<AppSurfaceColors>();
    final safeMetDays = math.max(0, metDays);
    final safeWithinLimitDays = math.max(0, withinLimitDays);
    final safeNotMetDays = math.max(0, notMetDays);
    final safeExceededDays = math.max(0, exceededDays);
    final safeUnrecordedDays = math.max(0, unrecordedDays);
    final totalDays =
        safeMetDays +
        safeWithinLimitDays +
        safeNotMetDays +
        safeExceededDays +
        safeUnrecordedDays;
    final breakdownLabel = _formatGoalStatusBreakdown(
      metDays: safeMetDays,
      withinLimitDays: safeWithinLimitDays,
      notMetDays: safeNotMetDays,
      exceededDays: safeExceededDays,
      separator: ', ',
    );
    final keyPrefix = 'goal_completion_${metric.name}_window';
    final metColor = semanticColors?.success ?? colors.primary;
    final withinLimitFillColor =
        surfaces?.raised ?? colors.surfaceContainerHighest;
    final unrecordedFillColor =
        (surfaces?.raised ?? colors.surfaceContainerHighest).withValues(
          alpha: 0.45,
        );

    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          '$metricLabel, $windowDays-day window: $breakdownLabel, $safeUnrecordedDays unrecorded.',
      child: Container(
        height: 12,
        width: double.infinity,
        padding: const EdgeInsets.all(1),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(3),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.8),
            width: 1.0,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: totalDays <= 0
              ? DecoratedBox(
                  decoration: BoxDecoration(color: unrecordedFillColor),
                )
              : Row(
                  key: Key('${keyPrefix}_track'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (safeMetDays > 0)
                      Expanded(
                        flex: safeMetDays,
                        child: DecoratedBox(
                          key: Key('${keyPrefix}_met'),
                          decoration: BoxDecoration(color: metColor),
                        ),
                      ),
                    if (safeWithinLimitDays > 0)
                      Expanded(
                        flex: safeWithinLimitDays,
                        child: CustomPaint(
                          key: Key('${keyPrefix}_within_limit'),
                          painter: _WithinLimitSegmentPainter(
                            fillColor: withinLimitFillColor,
                            stripeColor: colors.outline,
                          ),
                        ),
                      ),
                    if (safeNotMetDays > 0)
                      Expanded(
                        flex: safeNotMetDays,
                        child: CustomPaint(
                          key: Key('${keyPrefix}_not_met'),
                          painter: _MissedSegmentHatchPainter(
                            fillColor: colors.tertiaryContainer,
                            strokeColor: colors.tertiary,
                          ),
                        ),
                      ),
                    if (safeExceededDays > 0)
                      Expanded(
                        flex: safeExceededDays,
                        child: CustomPaint(
                          key: Key('${keyPrefix}_exceeded'),
                          painter: _ExceededSegmentCrossHatchPainter(
                            fillColor: colors.errorContainer,
                            strokeColor: colors.error,
                          ),
                        ),
                      ),
                    if (safeUnrecordedDays > 0)
                      Expanded(
                        flex: safeUnrecordedDays,
                        child: DecoratedBox(
                          key: Key('${keyPrefix}_unrecorded'),
                          decoration: BoxDecoration(color: unrecordedFillColor),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _WithinLimitSegmentPainter extends CustomPainter {
  const _WithinLimitSegmentPainter({
    required this.fillColor,
    required this.stripeColor,
  });

  final Color fillColor;
  final Color stripeColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(rect, Paint()..color = fillColor);
    final midY = size.height / 2;
    canvas.drawLine(
      Offset(0, midY),
      Offset(size.width, midY),
      Paint()
        ..color = stripeColor
        ..strokeWidth = 2.0,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WithinLimitSegmentPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.stripeColor != stripeColor;
}

class _MissedSegmentHatchPainter extends CustomPainter {
  const _MissedSegmentHatchPainter({
    required this.fillColor,
    required this.strokeColor,
  });

  final Color fillColor;
  final Color strokeColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(rect, Paint()..color = fillColor);
    final hatchPaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 1.4;
    for (var x = -size.height; x < size.width + size.height; x += 4.0) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        hatchPaint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MissedSegmentHatchPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.strokeColor != strokeColor;
}

class _ExceededSegmentCrossHatchPainter extends CustomPainter {
  const _ExceededSegmentCrossHatchPainter({
    required this.fillColor,
    required this.strokeColor,
  });

  final Color fillColor;
  final Color strokeColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(rect, Paint()..color = fillColor);
    final hatchPaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 1.4;
    for (var x = -size.height; x < size.width + size.height; x += 4.5) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        hatchPaint,
      );
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        hatchPaint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ExceededSegmentCrossHatchPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.strokeColor != strokeColor;
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [_GroupHeading(title: title), ?action],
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

List<({DateTime date, _DayGoalStatus status})> _buildWindowDays({
  required DailyProgressGoalMetric metric,
  required double target,
  required List<DailyGoalObservation> observations,
  required DateTime from,
  required DateTime through,
  required DateTime now,
}) {
  final start = _calendarDate(from);
  final today = _calendarDate(now);
  final requestedEnd = _calendarDate(through);
  final end = requestedEnd.isAfter(today) ? today : requestedEnd;
  if (end.isBefore(start)) return const [];

  final byDate = <DateTime, DailyGoalObservation>{};
  for (final observation in observations) {
    if (observation.date.isBefore(start) || observation.date.isAfter(end)) {
      continue;
    }
    byDate.putIfAbsent(observation.date, () => observation);
  }

  final windowDays = end.difference(start).inDays + 1;
  return [
    for (var offset = 0; offset < windowDays; offset++)
      () {
        final date = start.add(Duration(days: offset));
        final observation = byDate[date];
        final status = observation == null
            ? _DayGoalStatus.unrecorded
            : switch (metric.evaluate(
                actual: observation.actual,
                target: target,
              )) {
                DailyProgressGoalStatus.met ||
                DailyProgressGoalStatus.limitReached => _DayGoalStatus.met,
                DailyProgressGoalStatus.withinLimit =>
                  _DayGoalStatus.withinLimit,
                DailyProgressGoalStatus.exceeded => _DayGoalStatus.exceeded,
                DailyProgressGoalStatus.notAchieved ||
                DailyProgressGoalStatus.notMet => _DayGoalStatus.notMet,
                DailyProgressGoalStatus.unavailable =>
                  _DayGoalStatus.unrecorded,
              };
        return (date: date, status: status);
      }(),
  ];
}

({bool hasWithinLimit, bool hasExceeded}) _collectUpperBoundLegendFlags({
  required DailyGoalSourceSnapshot source,
  required DateTime? from,
  required DateTime through,
  required DateTime now,
}) {
  if (source.loading ||
      source.unauthenticated ||
      source.unavailable ||
      source.targetUnavailable) {
    return (hasWithinLimit: false, hasExceeded: false);
  }
  final start = from == null ? null : _calendarDate(from);
  final today = _calendarDate(now);
  final requestedEnd = _calendarDate(through);
  final end = requestedEnd.isAfter(today) ? today : requestedEnd;
  if (start != null && end.isBefore(start)) {
    return (hasWithinLimit: false, hasExceeded: false);
  }

  var hasWithinLimit = false;
  var hasExceeded = false;
  const upperBoundMetrics = [
    DailyProgressGoalMetric.calories,
    DailyProgressGoalMetric.carbohydrates,
    DailyProgressGoalMetric.fat,
  ];
  for (final metric in upperBoundMetrics) {
    final target = source.targets[metric];
    if (!_isValidTarget(target)) continue;
    final observations =
        source.days[metric] ?? const <DailyGoalObservation>[];
    for (final observation in observations) {
      if ((start != null && observation.date.isBefore(start)) ||
          observation.date.isAfter(end)) {
        continue;
      }
      final evaluated = metric.evaluate(
        actual: observation.actual,
        target: target,
      );
      if (evaluated == DailyProgressGoalStatus.withinLimit) {
        hasWithinLimit = true;
      } else if (evaluated == DailyProgressGoalStatus.exceeded) {
        hasExceeded = true;
      }
      if (hasWithinLimit && hasExceeded) {
        return (hasWithinLimit: true, hasExceeded: true);
      }
    }
  }
  return (hasWithinLimit: hasWithinLimit, hasExceeded: hasExceeded);
}

String _formatGoalStatusBreakdown({
  required int metDays,
  required int withinLimitDays,
  required int notMetDays,
  required int exceededDays,
  required String separator,
}) => <String>[
  '$metDays met',
  if (withinLimitDays > 0) '$withinLimitDays within limit',
  if (notMetDays > 0 || (withinLimitDays == 0 && exceededDays == 0))
    '$notMetDays not met',
  if (exceededDays > 0) '$exceededDays exceeded',
].join(separator);

DateTime _calendarDate(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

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
    return '${_format(value)} ml';
  }
  return '${_format(value)} ${metric.unit}';
}

String _daysLabel(int count) => count == 1 ? '1 day' : '$count days';

String _format(double value) => formatStepAverage(value);
