import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/step_goal_streak.dart';
import 'step_formatters.dart';

/// Focused Material 3 summary card displaying dynamic daily step-goal streaks
/// derived from effective-dated goal history and authoritative daily totals.
class DailyStepsStreakCard extends StatelessWidget {
  const DailyStepsStreakCard({required this.streak, super.key});

  final StepGoalStreakResult streak;

  String _dayCountLabel(int? days) {
    if (days == null) return unavailableStepMetricLabel;
    return days == 1 ? '1 day' : '${formatStepCount(days)} days';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final achievedColor = semantic?.success ?? colors.primary;

    final (statusTitle, statusIcon, statusColor) = switch (streak.status) {
      StepGoalStreakStatus.completedToday => (
        'Today’s goal completed',
        Icons.check_circle_outline,
        achievedColor,
      ),
      StepGoalStreakStatus.inProgressWithActiveStreak => (
        'Streak active · today in progress',
        Icons.local_fire_department_outlined,
        colors.primary,
      ),
      StepGoalStreakStatus.inProgressNoStreak => (
        'Today in progress',
        Icons.directions_walk_outlined,
        colors.onSurfaceVariant,
      ),
      StepGoalStreakStatus.broken => (
        'Streak paused — start a new run today',
        Icons.restart_alt_outlined,
        colors.onSurfaceVariant,
      ),
      StepGoalStreakStatus.noGoal => (
        'Set a daily step goal to track streaks',
        Icons.flag_outlined,
        colors.onSurfaceVariant,
      ),
      StepGoalStreakStatus.unavailable => (
        'Full streak history temporarily unavailable',
        Icons.cloud_off_outlined,
        colors.onSurfaceVariant,
      ),
    };

    final goal = streak.todayGoal;
    final steps = streak.todaySteps;
    final progressFraction = streak.todayProgressFraction;
    final remaining = streak.todayRemainingSteps;

    return AppCard(
      key: const Key('daily_steps_streak_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Goal streak',
            leading: ExcludeSemantics(
              child: Icon(
                Icons.local_fire_department_outlined,
                color: streak.status == StepGoalStreakStatus.completedToday
                    ? achievedColor
                    : colors.primary,
                size: AppIconSizes.standard,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(
                  statusIcon,
                  color: statusColor,
                  size: AppIconSizes.standard,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  statusTitle,
                  key: const Key('daily_steps_streak_status'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (streak.status != StepGoalStreakStatus.noGoal) ...[
            const SizedBox(height: AppSpacing.md),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale =
                    (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
                      1.0,
                      3.0,
                    );
                final stack = constraints.maxWidth < 280 || textScale >= 1.4;
                final currentTile = _StreakMetricTile(
                  label: 'Current streak',
                  value: _dayCountLabel(streak.currentStreak),
                  valueKey: const Key('daily_steps_current_streak'),
                  accentColor:
                      streak.currentStreak != null && streak.currentStreak! > 0
                      ? colors.primary
                      : colors.onSurfaceVariant,
                );
                final longestTile = _StreakMetricTile(
                  label: 'Longest streak',
                  value: _dayCountLabel(streak.longestStreak),
                  valueKey: const Key('daily_steps_longest_streak'),
                  accentColor:
                      streak.longestStreak != null && streak.longestStreak! > 0
                      ? colors.onSurface
                      : colors.onSurfaceVariant,
                );
                if (stack) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      currentTile,
                      const SizedBox(height: AppSpacing.sm),
                      longestTile,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: currentTile),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: longestTile),
                  ],
                );
              },
            ),
            if (goal != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                steps == null
                    ? 'Today’s goal: ${formatStepCount(goal)} steps'
                    : '${formatStepCount(steps)} / ${formatStepCount(goal)} steps'
                          '${remaining != null && remaining > 0 ? ' · ${formatStepCount(remaining)} left' : ''}',
                key: const Key('daily_steps_streak_goal_progress'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (progressFraction != null) ...[
                const SizedBox(height: AppSpacing.xs),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.compact),
                  child: LinearProgressIndicator(
                    key: const Key('daily_steps_streak_progress_bar'),
                    value: progressFraction,
                    minHeight: 6,
                    backgroundColor: colors.surfaceContainerHighest,
                    color: streak.todayCompleted
                        ? achievedColor
                        : colors.primary,
                  ),
                ),
              ],
            ],
            if (streak.hasApproximateGoalBoundary) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Earlier days are not scored retroactively until goal history is recorded.',
                key: const Key('daily_steps_streak_boundary_note'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ] else if (streak.isPartial) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Showing available data; some history could not be loaded.',
                key: const Key('daily_steps_streak_partial_note'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _StreakMetricTile extends StatelessWidget {
  const _StreakMetricTile({
    required this.label,
    required this.value,
    required this.valueKey,
    required this.accentColor,
  });

  final String label;
  final String value;
  final Key valueKey;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      container: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            key: valueKey,
            style: theme.textTheme.titleLarge?.copyWith(
              color: accentColor,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
