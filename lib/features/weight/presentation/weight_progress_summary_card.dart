import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/fit_track_entrance.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/fit_track_animated_progress.dart';
import '../../../shared/widgets/section_header.dart';
import '../../profile/domain/profile_values.dart';
import '../domain/weight_goal.dart';
import '../domain/weight_goal_baseline.dart';
import '../domain/weight_history_analytics.dart';
import 'weight_formatters.dart';
import 'weight_progress_chart.dart';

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
    this.visible = true,
    this.goalBaselineKg,
    this.goalBaselineSource,
    this.goalSnapshotSource,
    this.goalBaselineRecordDate,
    this.goalBaselineUnavailable = false,
    this.goalInsufficientHistory = false,
    this.goalIsGain,
    this.goalAmountAchievedKg,
    this.goalRemainingKg,
    this.goalProgressFraction,
    this.goalTargetReached,
    this.goalIsPartial = false,
    this.goalHistoryUnavailable = false,
    this.unit = WeightUnit.kg,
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
  final bool visible;
  final double? goalBaselineKg;
  final WeightGoalBaselineSource? goalBaselineSource;
  final WeightGoalStartingWeightSource? goalSnapshotSource;
  final DateTime? goalBaselineRecordDate;
  final bool goalBaselineUnavailable;
  final bool goalInsufficientHistory;
  final bool? goalIsGain;
  final double? goalAmountAchievedKg;
  final double? goalRemainingKg;
  final double? goalProgressFraction;
  final bool? goalTargetReached;
  final bool goalIsPartial;
  final bool goalHistoryUnavailable;
  final WeightUnit unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ready = !loading;

    Widget wrapResolvedBody(Widget bodyChild, {required bool animateBodyOnly}) {
      if (!animateBodyOnly || loading) {
        return bodyChild;
      }
      return FitTrackEntranceItem(
        offsetY: 10.0,
        child: bodyChild,
      );
    }

    return FitTrackViewportEntranceHost(
      visible: visible,
      ready: ready,
      builder: (context, animateBodyOnly) {
        final card = AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: 'Weight progress',
                subtitle: 'Current snapshot and your selected $rangeLabel period',
                leading: ExcludeSemantics(
                  child: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.secondary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppRadii.compact),
                    ),
                    child: Icon(
                      Icons.monitor_weight_outlined,
                      size: AppIconSizes.standard,
                      color: colors.secondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (loading) ...[
                Semantics(
                  key: const Key('progress_weight_loading'),
                  container: true,
                  label: 'Loading weight progress',
                  child: const ExcludeSemantics(
                    child: LinearProgressIndicator(),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                const _WeightLoadingPlaceholder(),
              ] else if (error != null &&
                  latestWeightKg == null &&
                  goal == null)
                wrapResolvedBody(
                  _errorRetryPanel(context, error!),
                  animateBodyOnly: animateBodyOnly,
                )
              else
                wrapResolvedBody(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _latestSnapshot(context),
                      const _SectionDivider(),
                      _goalSection(context),
                      const _SectionDivider(),
                      _periodSection(context),
                    ],
                  ),
                  animateBodyOnly: animateBodyOnly,
                ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                key: const Key('progress_open_weight_history'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.minimumTapTarget,
                  ),
                ),
                onPressed: onOpenHistory,
                icon: const Icon(Icons.show_chart),
                label: const Text('Open weight history'),
              ),
            ],
          ),
        );
        if (animateBodyOnly) {
          return card;
        }
        return FitTrackEntranceItem(
          offsetY: 10.0,
          child: card,
        );
      },
    );
  }

  Widget _latestSnapshot(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final date = latestMeasuredOn == null
        ? null
        : MaterialLocalizations.of(context).formatMediumDate(latestMeasuredOn!);
    final isNumeric = !latestUnavailable && latestWeightKg != null;
    final value = latestUnavailable
        ? 'Unavailable'
        : latestWeightKg == null
        ? 'Not recorded'
        : _formatWeightDisplay(latestWeightKg!);
    return Container(
      key: const Key('progress_weight_snapshot'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: surfaces?.raised ?? colors.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Latest saved measurement',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            value,
            key: const Key('progress_weight_latest'),
            style: isNumeric
                ? AppTypography.metricMedium(theme.brightness)
                : theme.textTheme.titleMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
          ),
          if (date != null) ...[
            const SizedBox(height: AppSpacing.xs / 2),
            Text(
              'Recorded $date',
              key: const Key('progress_weight_latest_date'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ] else if (latestWeightKg != null) ...[
            const SizedBox(height: AppSpacing.xs / 2),
            Text(
              'Measurement date unavailable',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          if (latestOutsideRange) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'This latest measurement is outside the selected $rangeLabel period.',
              key: const Key('progress_weight_latest_outside_range'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _goalSection(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final (foreground, background, icon) = switch (goalContextStatus) {
      WeightGoalContextStatus.toward => (
        semantic?.success ?? colors.primary,
        semantic?.successContainer ?? colors.primaryContainer,
        Icons.trending_up,
      ),
      WeightGoalContextStatus.away => (
        semantic?.warning ?? colors.onTertiaryContainer,
        semantic?.warningContainer ?? colors.tertiaryContainer,
        Icons.trending_down,
      ),
      WeightGoalContextStatus.unchanged ||
      WeightGoalContextStatus.neutral ||
      WeightGoalContextStatus.unavailable => (
        colors.onSurfaceVariant,
        colors.surfaceContainerHighest,
        Icons.remove,
      ),
    };
    final action = onManageGoal == null
        ? null
        : goal == null
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(
                AppSizes.minimumTapTarget,
                AppSizes.minimumTapTarget,
              ),
            ),
            onPressed: goalUnavailable ? null : onManageGoal,
            child: const Text('Set a weight target'),
          )
        : TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppSizes.minimumTapTarget,
                AppSizes.minimumTapTarget,
              ),
            ),
            onPressed: goalUnavailable ? null : onManageGoal,
            child: const Text('Edit weight target'),
          );

    final localizations = MaterialLocalizations.of(context);
    final goalDateLabel = goal == null
        ? null
        : localizations.formatMediumDate(goal!.goalCreatedOn);
    final completedColor = semantic?.success ?? colors.primary;
    final hasTargetAndLatest =
        goal != null && latestWeightKg != null && latestWeightKg!.isFinite;
    final canAssessProgress =
        hasTargetAndLatest &&
        !goalHistoryUnavailable &&
        !goalBaselineUnavailable &&
        !goalInsufficientHistory;
    final effectiveStartKg = goalBaselineKg;
    final differenceKg = hasTargetAndLatest
        ? latestWeightKg! - goal!.targetWeightKg
        : null;
    final effectiveIsGain =
        goalIsGain ??
        (goal != null &&
                effectiveStartKg != null &&
                (goal!.targetWeightKg - effectiveStartKg).abs() >= 0.005
            ? goal!.targetWeightKg > effectiveStartKg
            : null);
    final isComplete =
        canAssessProgress &&
        (goalTargetReached ??
            (differenceKg != null &&
                (differenceKg.abs() < 0.005 ||
                    (effectiveIsGain == true && differenceKg > 0) ||
                    (effectiveIsGain == false && differenceKg < 0))));
    final effectiveRemainingKg = !canAssessProgress || differenceKg == null
        ? null
        : isComplete
        ? 0.0
        : (goalRemainingKg ?? differenceKg.abs());
    final effectiveFraction = canAssessProgress ? goalProgressFraction : null;
    final effectiveAchievedKg = canAssessProgress
        ? (goalAmountAchievedKg ??
              (effectiveStartKg != null &&
                      latestWeightKg != null &&
                      effectiveIsGain != null
                  ? (latestWeightKg! - effectiveStartKg) *
                        (effectiveIsGain ? 1 : -1)
                  : null))
        : null;
    final provenanceLabel = goal == null
        ? null
        : _baselineProvenanceLabel(context, goal!);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SubsectionHeader(
          title: 'Your weight target',
          subtitle: goalDateLabel == null
              ? 'A target chosen and managed by you'
              : 'Since $goalDateLabel · all loaded history',
          action: action,
        ),
        const SizedBox(height: AppSpacing.xs),
        if (goalUnavailable) ...[
          Text(
            'Weight goal is unavailable. Your saved target could not be checked.',
            key: const Key('progress_weight_goal_unavailable'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                minimumSize: const Size(
                  AppSizes.minimumTapTarget,
                  AppSizes.minimumTapTarget,
                ),
              ),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry goal'),
            ),
          ),
        ] else if (goal == null)
          Text(
            'Weight target: Not set',
            key: const Key('progress_weight_target'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          )
        else ...[
          Text(
            'Chosen target: ${_formatWeightDisplay(goal!.targetWeightKg)}',
            key: const Key('progress_weight_target'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (goalHistoryUnavailable) ...[
            const SizedBox(height: AppSpacing.xs),
            _MessagePanel(
              key: const Key('progress_weight_goal_history_unavailable'),
              icon: Icons.cloud_off_outlined,
              message: 'Saved weight history is unavailable; goal progress cannot be verified.',
              color: semantic?.warningContainer ?? colors.tertiaryContainer,
              foreground:
                  semantic?.onWarningContainer ?? colors.onTertiaryContainer,
            ),
            if (error == null) ...[
              const SizedBox(height: AppSpacing.xs),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const Key('progress_weight_goal_history_retry'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(
                      AppSizes.minimumTapTarget,
                      AppSizes.minimumTapTarget,
                    ),
                  ),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry weight history'),
                ),
              ),
            ],
          ] else ...[
            if (goalIsPartial) ...[
              const SizedBox(height: AppSpacing.xs),
              _MessagePanel(
                key: const Key('progress_weight_goal_partial'),
                icon: Icons.incomplete_circle,
                message: 'Weight history is partial; start weight and direction may be unavailable.',
                color: semantic?.warningContainer ?? colors.tertiaryContainer,
                foreground:
                    semantic?.onWarningContainer ?? colors.onTertiaryContainer,
              ),
            ],
            if (!goalBaselineUnavailable && effectiveStartKg != null) ...[
              const SizedBox(height: AppSpacing.xs / 2),
              Text(
                'Start: ${_formatWeightDisplay(effectiveStartKg)}',
                key: const Key('progress_weight_goal_start'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
            if (canAssessProgress) ...[
              const SizedBox(height: AppSpacing.xs),
              if (isComplete) ...[
                Row(
                  key: const Key('progress_weight_goal_difference'),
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
                        'Target reached',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: completedColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs / 2),
                Text(
                  'Based on the latest saved measurement. This is a tracking status, not a health assessment.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ] else if (effectiveRemainingKg != null && differenceKg != null)
                Text(
                  '${_formatWeightDisplay(effectiveRemainingKg)} ${differenceKg > 0 ? 'above' : 'below'} your target',
                  key: const Key('progress_weight_goal_difference'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              if (effectiveAchievedKg != null) ...[
                const SizedBox(height: AppSpacing.xs / 2),
                Text(
                  _weightMovementText(effectiveAchievedKg),
                  key: const Key('progress_weight_goal_movement'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
              if (effectiveFraction != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  label: _goalProgressSemanticsLabel(
                    startKg: effectiveStartKg,
                    percent: (effectiveFraction * 100).round(),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    child: FitTrackAnimatedLinearProgress(
                      indicatorKey: const Key('progress_weight_goal_indicator'),
                      minHeight: 6,
                      value: effectiveFraction,
                      resetKey: goal?.id,
                      backgroundColor: colors.surfaceContainerHighest,
                      color: isComplete ? completedColor : null,
                      useValueColor: false,
                      semanticsLabel: 'Weight goal progress',
                      semanticsValue: '${(effectiveFraction * 100).round()}%',
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _progressLabelWithDirection(
                    effectiveFraction,
                    effectiveIsGain,
                  ),
                  key: const Key('progress_weight_goal_progress_label'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isComplete
                        ? completedColor
                        : colors.onSurfaceVariant,
                    fontWeight: isComplete ? FontWeight.w600 : null,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ] else if (effectiveIsGain != null) ...[
                const SizedBox(height: AppSpacing.xs / 2),
                Text(
                  effectiveIsGain ? 'Gain goal' : 'Loss goal',
                  key: const Key('progress_weight_goal_direction'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ] else ...[
              if (!goalBaselineUnavailable && effectiveIsGain != null) ...[
                const SizedBox(height: AppSpacing.xs / 2),
                Text(
                  effectiveIsGain ? 'Gain goal' : 'Loss goal',
                  key: const Key('progress_weight_goal_direction'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.xs / 2),
              Text(
                goalBaselineUnavailable
                    ? 'Starting weight is unavailable; log a weight or set your current weight in Profile to track progress.'
                    : latestWeightKg == null
                    ? 'Log a weight measurement to compare progress from your starting weight.'
                    : 'Log another weight measurement to compare progress from your starting weight.',
                key: const Key('progress_weight_goal_progress_unavailable'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            if (!goalBaselineUnavailable && provenanceLabel != null) ...[
              const SizedBox(height: AppSpacing.xs / 2),
              Text(
                provenanceLabel,
                key: const Key('progress_weight_goal_baseline_source'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ],
        const SizedBox(height: AppSpacing.sm),
        Container(
          key: const Key('progress_weight_goal_context'),
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(
                  icon,
                  color: foreground,
                  size: AppIconSizes.standard,
                ),
              ),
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
    final colors = theme.colorScheme;
    final value = analytics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SubsectionHeader(
          title: 'Selected period',
          subtitle: '$rangeLabel · saved measurements only',
        ),
        const SizedBox(height: AppSpacing.sm),
        if (error != null)
          _errorRetryPanel(context, error!)
        else if (value == null || value.measurementCount == 0)
          Text(
            'No measurements in this period.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          )
        else ...[
          WeightProgressChart(
            key: const Key('progress_weight_inline_chart'),
            records: value.recordsChronological,
            unit: unit,
            targetWeightKg: goal?.targetWeightKg,
            baselineWeightKg: goalHistoryUnavailable || goalBaselineUnavailable
                ? null
                : goalBaselineKg,
            baselineLabel: _baselineLegendLabel(),
            chartHeight: 172,
          ),
          const SizedBox(height: AppSpacing.md),
          _ResponsiveColumns(
            minColumnWidth: 132,
            maxColumns: 2,
            children: [
              _PeriodMetric(
                label: 'Change',
                value: _changeText(value),
                unavailable: value.changeKg == null,
                key: const Key('progress_weight_change'),
              ),
              _PeriodMetric(
                label: 'Range',
                value:
                    '${_formatWeightNumeric(value.lowestWeightKg!)}–${_formatWeightDisplay(value.highestWeightKg!)}',
              ),
              _PeriodMetric(
                label: 'Average',
                value: _formatWeightDisplay(value.averageWeightKg!),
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
              style: theme.textTheme.bodySmall?.copyWith(
                color:
                    theme.extension<AppSemanticColors>()?.onWarningContainer ??
                    colors.onTertiaryContainer,
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _errorRetryPanel(BuildContext context, String message) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MessagePanel(
          icon: Icons.cloud_off_outlined,
          message: message,
          color: colors.errorContainer,
          foreground: colors.onErrorContainer,
        ),
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppSizes.minimumTapTarget,
                AppSizes.minimumTapTarget,
              ),
            ),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry weight progress'),
          ),
        ),
      ],
    );
  }

  bool _isProfileBaseline() =>
      goalBaselineSource == WeightGoalBaselineSource.profileCurrentWeight ||
      goalBaselineSource ==
          WeightGoalBaselineSource.fitnessTargetsCurrentWeight ||
      goalSnapshotSource ==
          WeightGoalStartingWeightSource.profileCurrentWeight ||
      goalSnapshotSource ==
          WeightGoalStartingWeightSource.fitnessTargetsCurrentWeight;

  String? _baselineProvenanceLabel(BuildContext context, WeightGoal goal) {
    final localizations = MaterialLocalizations.of(context);
    if (_isProfileBaseline()) {
      return 'Baseline source: saved profile weight';
    }
    if (goalBaselineSource == WeightGoalBaselineSource.weightRecord) {
      if (goalBaselineRecordDate != null) {
        final recordDate = DateTime.utc(
          goalBaselineRecordDate!.year,
          goalBaselineRecordDate!.month,
          goalBaselineRecordDate!.day,
        );
        final goalDate = DateTime.utc(
          goal.goalCreatedOn.year,
          goal.goalCreatedOn.month,
          goal.goalCreatedOn.day,
        );
        final formatted = localizations.formatMediumDate(recordDate);
        return recordDate.isBefore(goalDate)
            ? 'Baseline source: measurement on $formatted (before goal date)'
            : 'Baseline source: measurement on $formatted';
      }
      return 'Baseline source: saved measurement';
    }
    if (goalBaselineSource == WeightGoalBaselineSource.goalSnapshot) {
      return 'Baseline source: saved goal starting weight';
    }
    return null;
  }

  String _formatWeightNumeric(double weightKg) =>
      weightValueInUnit(weightKg, unit).toStringAsFixed(2);

  String _formatWeightDisplay(double weightKg) =>
      '${_formatWeightNumeric(weightKg)} ${weightUnitSuffix(unit)}';

  String _weightMovementText(double amountAchievedKg) {
    final suffix = weightUnitSuffix(unit);
    if (amountAchievedKg.abs() < 0.005) {
      return 'No change from start (0.00 $suffix)';
    }
    final converted = weightValueInUnit(amountAchievedKg, unit);
    if (amountAchievedKg > 0) {
      return 'Moved toward target: +${converted.toStringAsFixed(2)} $suffix';
    }
    return 'Moved away from target: ${converted.toStringAsFixed(2)} $suffix';
  }

  String _progressLabelWithDirection(double fraction, bool? isGain) {
    final percent = (fraction * 100).round();
    if (isGain == null) return '$percent%';
    return '$percent% · ${isGain ? 'Gain goal' : 'Loss goal'}';
  }

  String _goalProgressSemanticsLabel({
    required double? startKg,
    required int percent,
  }) {
    if (startKg == null) {
      return 'Progress toward your chosen weight target: $percent percent.';
    }
    return 'Progress from starting weight ${_formatWeightDisplay(startKg)}: $percent percent.';
  }

  String _baselineLegendLabel() => _isProfileBaseline()
      ? 'Starting baseline (profile)'
      : 'Starting baseline';

  String _changeText(WeightHistoryAnalytics value) {
    final change = value.changeKg;
    final percent = value.changePercent;
    if (change == null) {
      return value.measurementCount == 1 ? 'Needs 2+ entries' : 'Unavailable';
    }
    final converted = weightValueInUnit(change, unit);
    final suffix = weightUnitSuffix(unit);
    return '${converted > 0 ? '+' : ''}${converted.toStringAsFixed(2)} $suffix'
        '${percent == null ? '' : ' · ${percent > 0 ? '+' : ''}${percent.toStringAsFixed(1)}%'}';
  }
}

class _SectionDivider extends StatelessWidget {
  const _SectionDivider();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
    child: Divider(
      height: 1,
      thickness: 1,
      color: Theme.of(context).colorScheme.outlineVariant
          .withValues(alpha: 0.55),
    ),
  );
}

class _SubsectionHeader extends StatelessWidget {
  const _SubsectionHeader({
    required this.title,
    required this.subtitle,
    this.action,
  });

  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs / 2),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );

    if (action == null) return heading;

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        if (constraints.maxWidth < 420 || textScale >= 1.4) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading,
              const SizedBox(height: AppSpacing.sm),
              action!,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: heading),
            const SizedBox(width: AppSpacing.sm),
            Flexible(child: action!),
          ],
        );
      },
    );
  }
}

class _ResponsiveColumns extends StatelessWidget {
  const _ResponsiveColumns({
    required this.minColumnWidth,
    required this.maxColumns,
    required this.children,
  });

  final double minColumnWidth;
  final int maxColumns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = AppSpacing.sm;
      final textScale = MediaQuery.textScalerOf(context)
          .scale(1)
          .clamp(1.0, 2.0);
      final effectiveMin = minColumnWidth * (textScale >= 1.4 ? 1.35 : 1.0);
      final columns = (constraints.maxWidth / effectiveMin).floor().clamp(
        1,
        math.min(maxColumns, children.length),
      );
      final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

class _PeriodMetric extends StatelessWidget {
  const _PeriodMetric({
    required this.label,
    required this.value,
    this.unavailable = false,
    super.key,
  });

  final String label;
  final String value;
  final bool unavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surfaces?.raised ?? colors.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs / 2),
            Text(
              value,
              style: unavailable
                  ? theme.textTheme.titleSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    )
                  : AppTypography.metricCompact(theme.brightness),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeightLoadingPlaceholder extends StatelessWidget {
  const _WeightLoadingPlaceholder();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final surfaces = Theme.of(context).extension<AppSurfaceColors>();
    final blockColor = (surfaces?.raised ?? colors.surfaceContainer).withValues(
      alpha: 0.75,
    );
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final height in const [88.0, 96.0]) ...[
            Container(
              height: height,
              decoration: BoxDecoration(
                color: blockColor,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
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
    super.key,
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
      borderRadius: BorderRadius.circular(AppRadii.control),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: Icon(icon, color: foreground)),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            message,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: foreground),
          ),
        ),
      ],
    ),
  );
}
