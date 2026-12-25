import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_ambient_backdrop.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';

import '../../../shared/widgets/section_header.dart';
import '../../cardio/domain/cardio_activity.dart';
import '../../cardio/domain/cardio_analytics.dart';
import '../../hydration/domain/hydration_goal.dart';
import '../../hydration/domain/hydration_values.dart';
import '../../nutrition/domain/daily_nutrition_summary.dart';
import '../../nutrition/domain/meal_entry.dart';
import '../../nutrition/domain/nutrition_goals.dart';
import '../../progress/domain/goal_completion_analytics.dart';
import '../../steps/domain/daily_step_record.dart';
import '../../steps/domain/step_goal.dart';
import '../../steps/domain/step_goal_progress.dart';
import '../domain/home_dashboard.dart';

AppSurfaceColors _dashboardSurfaces(ThemeData theme) =>
    theme.extension<AppSurfaceColors>() ??
    (theme.brightness == Brightness.dark
        ? AppSurfaceColors.dark
        : AppSurfaceColors.light);

AppSemanticColors _dashboardSemantics(ThemeData theme) =>
    theme.extension<AppSemanticColors>() ??
    (theme.brightness == Brightness.dark
        ? AppSemanticColors.dark
        : AppSemanticColors.light);

/// Daily snapshot presentation. Values and availability come only from the
/// aggregate summary; this widget does not load or calculate feature data.
class HomeDashboardContent extends StatelessWidget {
  const HomeDashboardContent({
    required this.summary,
    required this.onOpenWorkouts,
    required this.onOpenNutrition,
    required this.onOpenHydration,
    required this.onOpenSteps,
    required this.onOpenWeight,
    required this.onLogWeight,
    this.onOpenProgress,
    this.onManageNutritionGoals,
    this.onManageStepsGoal,
    super.key,
  });

  final HomeDashboardDailySummary summary;
  final VoidCallback onOpenWorkouts;
  final VoidCallback onOpenNutrition;
  final VoidCallback onOpenHydration;
  final VoidCallback onOpenSteps;
  final VoidCallback onOpenWeight;
  final VoidCallback onLogWeight;
  final VoidCallback? onOpenProgress;
  final VoidCallback? onManageNutritionGoals;
  final VoidCallback? onManageStepsGoal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = _dashboardSemantics(theme);
    return LayoutBuilder(
      builder: (context, rootConstraints) {
        if (rootConstraints.maxWidth < AppSpacing.sm) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader(
              title: 'Daily overview',
              subtitle: 'Today at a glance',
              prominent: true,
            ),
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final secondaryColumns = constraints.maxWidth >= 520 ? 4 : 2;
                final secondaryWidth =
                    math.max(
                      0.0,
                      constraints.maxWidth -
                          AppSpacing.sm * (secondaryColumns - 1),
                    ) /
                    secondaryColumns;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _OverviewMetric(
                      width: math.max(0.0, constraints.maxWidth),
                      icon: Icons.fitness_center_outlined,
                      label: 'Workouts',
                      value: _workoutOverview(summary.workouts),
                      featured: true,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _OverviewMetric(
                          width: secondaryWidth,
                          icon: Icons.local_fire_department_outlined,
                          label: 'Calories',
                          value: _calorieOverview(summary.nutrition),
                        ),
                        _OverviewMetric(
                          width: secondaryWidth,
                          icon: Icons.water_drop_outlined,
                          label: 'Water',
                          value: _hydrationOverview(summary.hydration),
                        ),
                        _OverviewMetric(
                          width: secondaryWidth,
                          icon: Icons.directions_walk_outlined,
                          label: 'Steps',
                          value: _stepsOverview(summary.steps),
                        ),
                        _OverviewMetric(
                          width: secondaryWidth,
                          icon: Icons.monitor_weight_outlined,
                          label: 'Latest weight',
                          value: _weightOverview(summary.weight),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
            if (summary.isPartial) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Card(
                  color: semantic.warningContainer,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    side: BorderSide(
                      color: semantic.warning.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(
                          child: Icon(
                            Icons.info_outline,
                            size: AppIconSizes.standard,
                            color: semantic.onWarningContainer,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            'Some dashboard information is unavailable. Other loaded sections are still shown.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: semantic.onWarningContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            _dailyGoalsCard(context),
            const SizedBox(height: AppSpacing.lg),
            const SectionHeader(
              title: 'Quick actions',
              subtitle: 'Open a feature to review or add today’s activity.',
            ),
            const SizedBox(height: AppSpacing.sm),
            _quickActions(context),
            const SizedBox(height: AppSpacing.xl),
            const SectionHeader(
              title: 'Today’s activity',
              subtitle: 'Details from the information recorded today.',
            ),
            const SizedBox(height: AppSpacing.md),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 720;
                final columns = wide ? 2 : 1;
                final width = wide
                    ? math.max(0.0, constraints.maxWidth - AppSpacing.md) /
                          columns
                    : math.max(0.0, constraints.maxWidth);
                return Wrap(
                  key: Key(
                    wide
                        ? 'home_activity_sections_wide'
                        : 'home_activity_sections_compact',
                  ),
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.md,
                  children: [
                    SizedBox(width: width, child: _workoutCard(context)),
                    SizedBox(width: width, child: _nutritionCard(context)),
                    SizedBox(
                      key: const Key('home_weight_activity_slot'),
                      width: math.max(0.0, constraints.maxWidth),
                      child: _weightCard(context),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.xl),
            _ProgressSnapshotCard(onOpenProgress: onOpenProgress),
          ],
        );
      },
    );
  }

  Widget _quickActions(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 760
          ? 3
          : constraints.maxWidth >= 480
          ? 2
          : 1;
      final width =
          math.max(0.0, constraints.maxWidth - AppSpacing.sm * (columns - 1)) /
          columns;
      final actions =
          <({String label, IconData icon, Key key, VoidCallback callback})>[
            (
              label: 'Open Workouts',
              icon: Icons.fitness_center_outlined,
              key: const Key('home_open_workouts'),
              callback: onOpenWorkouts,
            ),
            (
              label: 'Open Nutrition',
              icon: Icons.restaurant_outlined,
              key: const Key('home_open_nutrition'),
              callback: onOpenNutrition,
            ),
            (
              label: 'Open Hydration',
              icon: Icons.water_drop_outlined,
              key: const Key('home_open_hydration'),
              callback: onOpenHydration,
            ),
            (
              label: 'Open Daily Steps',
              icon: Icons.directions_walk_outlined,
              key: const Key('home_open_daily_steps'),
              callback: onOpenSteps,
            ),
            (
              label: 'Open Weight Management',
              icon: Icons.monitor_weight_outlined,
              key: const Key('home_open_weight_management'),
              callback: onOpenWeight,
            ),
          ];
      return Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final action in actions)
            SizedBox(
              width: width,
              child: OutlinedButton.icon(
                key: action.key,
                onPressed: action.callback,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.buttonHeight,
                  ),
                  overlayColor: Theme.of(context).colorScheme.primary
                      .withValues(alpha: 0.12),
                ),
                icon: ExcludeSemantics(
                  child: Icon(action.icon, size: AppIconSizes.standard),
                ),
                label: Text(action.label, textAlign: TextAlign.center),
              ),
            ),
        ],
      );
    },
  );

  Widget _dailyGoalsCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final completion = summary.dailyGoalCompletion;
    final nutritionChildren = <Widget>[
      _NutritionGoalsSection(section: summary.nutrition),
    ];
    final hydrationChildren = _hydrationGoalRows(context);
    final stepsChildren = _stepsGoalRows(context);
    final goalsContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const _SectionIcon(icon: Icons.track_changes_outlined),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text('Daily goals', style: theme.textTheme.titleLarge),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          _completionLabel(completion),
          key: const Key('home_daily_goal_completion'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (completion.hasUnavailableData) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Some goal or activity data is unavailable. It is excluded from the completion count.',
            key: const Key('home_daily_goals_partial'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        _goalGroup(
          context,
          title: 'Calories and macronutrients',
          icon: Icons.restaurant_outlined,
          children: nutritionChildren,
          onManage: onManageNutritionGoals ?? onOpenNutrition,
          actionLabel: 'Manage nutrition goals',
          actionKey: const Key('home_manage_nutrition_goals'),
        ),
        const Divider(height: AppSpacing.lg),
        _goalGroup(
          context,
          title: 'Hydration',
          icon: Icons.water_drop_outlined,
          children: hydrationChildren,
          onManage: onOpenHydration,
          actionLabel: 'Manage hydration goal',
          actionKey: const Key('home_manage_hydration_goal'),
        ),
        const Divider(height: AppSpacing.lg),
        _goalGroup(
          context,
          title: 'Steps',
          icon: Icons.directions_walk_outlined,
          children: stepsChildren,
          onManage: onManageStepsGoal ?? onOpenSteps,
          actionLabel: 'Manage step goal',
          actionKey: const Key('home_manage_steps_goal'),
        ),
      ],
    );
    final progress = AmbientMotionScope.maybeProgressOf(context);
    return AppCard(
      child: progress == null
          ? goalsContent
          : FitTrackAmbientBackdrop(
              key: const Key('home_daily_goals_motion_backdrop'),
              progress: progress,
              primaryStyle: FitTrackAmbientStyle.animatedGradient,
              intensity: 0.55,
              opacity: theme.brightness == Brightness.dark ? 0.24 : 0.17,
              borderRadius: BorderRadius.circular(AppRadii.control),
              child: goalsContent,
            ),
    );
  }

  List<Widget> _hydrationGoalRows(BuildContext context) {
    final theme = Theme.of(context);
    final mutedStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    switch (summary.hydration) {
      case HomeDashboardUnavailable<HomeDashboardHydrationSummary>(
        :final reason,
      ):
        return [
          Text(
            'Hydration data: ${_unavailableLabel(reason)}',
            style: mutedStyle,
          ),
        ];
      case HomeDashboardAvailable<HomeDashboardHydrationSummary>(
        :final value,
        :final partial,
      ):
        final partialNotice = value.goal is HomeDashboardAvailable && partial
            ? Text(
                'Partial hydration records loaded. Displayed total may be incomplete.',
                key: const Key('home_hydration_partial_notice'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            : null;
        switch (value.goal) {
          case HomeDashboardUnavailable<HydrationGoal?>(:final reason):
            return [
              Text(
                'Hydration goal: ${_unavailableLabel(reason)}',
                style: mutedStyle,
              ),
              if (summary.hydration.isPartial)
                Text(
                  'Partial hydration records loaded. Displayed total may be incomplete.',
                  key: const Key('home_hydration_partial_notice'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ];
          case HomeDashboardAvailable<HydrationGoal?>(value: null):
            return [
              Text('Daily water goal not set.', style: mutedStyle),
              ?partialNotice,
            ];
          case HomeDashboardAvailable<HydrationGoal?>(value: final goal?):
            final progress = HydrationGoalProgress.calculate(
              consumedMl: value.consumedMl,
              targetMl: goal.targetMl,
            );
            final targetMl = goal.targetMl;
            final recorded = value.consumedMl > 0;
            final canEvaluate = !partial && recorded;
            final goalStatus = canEvaluate
                ? DailyProgressGoalMetric.hydration.evaluate(
                    actual: value.consumedMl.toDouble(),
                    target: targetMl.toDouble(),
                  )
                : DailyProgressGoalStatus.unavailable;
            final isMet = canEvaluate && goalStatus.isAchieved;
            final isOverTarget =
                canEvaluate && isMet && (progress.exceededMl ?? 0) > 0;
            final status = partial
                ? 'Partial intake'
                : !recorded
                ? 'No water logged today'
                : isMet
                ? 'Met'
                : 'Not met';
            final statusDetail = !canEvaluate
                ? null
                : isOverTarget
                ? '${_water(progress.exceededMl!)} over target'
                : isMet
                ? null
                : '${_water(progress.remainingMl!)} remaining';
            final statusSemanticsSuffix = !canEvaluate
                ? null
                : isOverTarget
                ? 'met, ${_water(progress.exceededMl!)} over target'
                : isMet
                ? 'met'
                : 'not met, ${_water(progress.remainingMl!)} remaining';
            return [
              _GoalProgressRow(
                key: const Key('home_daily_goal_hydration'),
                label: 'Water',
                actualText: !recorded
                    ? 'Not recorded'
                    : _water(value.consumedMl),
                targetText: _water(targetMl),
                achievedPercent: !canEvaluate
                    ? null
                    : progress.achievedPercent!,
                visualProgress: canEvaluate ? progress.visualProgress : 0,
                progressAvailable: canEvaluate,
                unavailableMessage: partial
                    ? 'Progress unavailable: partial hydration records loaded.'
                    : 'Progress unavailable: no water logged today.',
                status: status,
                statusDetail: statusDetail,
                statusSemanticsSuffix: statusSemanticsSuffix,
                isMet: !canEvaluate ? null : isMet,
                accentColor: AppColors.dataBlueOf(theme.brightness),
                badgeColor: AppColors.dataBlueContainerOf(theme.brightness),
                badgeForeground: AppColors.onDataBlueContainerOf(
                  theme.brightness,
                ),
              ),
              ?partialNotice,
            ];
        }
    }
  }

  List<Widget> _stepsGoalRows(BuildContext context) {
    final mutedStyle = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    switch (summary.steps) {
      case HomeDashboardUnavailable<HomeDashboardStepsSummary>(:final reason):
        return [
          Text('Steps data: ${_unavailableLabel(reason)}', style: mutedStyle),
        ];
      case HomeDashboardAvailable<HomeDashboardStepsSummary>(:final value):
        final sourceLabel = _stepSourceLabel(value.record?.source);
        final sourceNotice = sourceLabel == null
            ? null
            : Text(
                sourceLabel,
                key: const Key('home_steps_source_label'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              );
        final partialNotice = summary.steps.isPartial
            ? Text(
                'Partial step records loaded. Displayed count may be incomplete.',
                key: const Key('home_steps_partial_notice'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              )
            : null;
        switch (value.goal) {
          case HomeDashboardUnavailable<StepGoal?>(:final reason):
            return [
              Text(
                'Steps goal: ${_unavailableLabel(reason)}',
                style: mutedStyle,
              ),
              ?sourceNotice,
              ?partialNotice,
            ];
          case HomeDashboardAvailable<StepGoal?>(value: null):
            return [
              Text('Daily steps goal not set.', style: mutedStyle),
              ?sourceNotice,
              ?partialNotice,
            ];
          case HomeDashboardAvailable<StepGoal?>(value: final goal?):
            final recordedSteps = value.record?.stepCount;
            if (recordedSteps == null) {
              return [
                _DataLine(
                  label: 'Steps',
                  value:
                      '${_groupInteger(goal.dailyTarget)} step goal · Today’s steps not recorded',
                ),
                ?partialNotice,
              ];
            }
            final progress = StepGoalProgress.calculate(
              recordedSteps: recordedSteps,
              goal: goal.dailyTarget,
            );
            final remaining = progress.remainingSteps!;
            final status = progress.goalReached
                ? recordedSteps == goal.dailyTarget
                      ? 'Goal reached'
                      : '${_groupInteger(recordedSteps - goal.dailyTarget)} steps over goal'
                : '${_groupInteger(remaining)} steps remaining';
            return [
              _GoalProgressRow(
                key: const Key('home_daily_goal_steps'),
                label: 'Steps',
                actualText: '${_groupInteger(recordedSteps)} steps',
                targetText: '${_groupInteger(goal.dailyTarget)} steps',
                achievedPercent: progress.achievedPercent!,
                visualProgress: progress.visualProgress,
                status: status,
              ),
              ?sourceNotice,
              ?partialNotice,
            ];
        }
    }
  }

  Widget _goalGroup(
    BuildContext context, {
    required String title,
    required IconData icon,
    required List<Widget> children,
    required VoidCallback onManage,
    required String actionLabel,
    required Key actionKey,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          ExcludeSemantics(
            child: Icon(
              icon,
              color: Theme.of(context).colorScheme.primary,
              size: AppIconSizes.standard,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.xs),
      for (var i = 0; i < children.length; i++) ...[
        children[i],
        if (i != children.length - 1) const SizedBox(height: AppSpacing.md),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: actionKey,
          onPressed: onManage,
          style: TextButton.styleFrom(
            minimumSize: const Size(
              AppSizes.minimumTapTarget,
              AppSizes.minimumTapTarget,
            ),
          ),
          icon: const ExcludeSemantics(
            child: Icon(Icons.tune, size: AppIconSizes.standard),
          ),
          label: Text(actionLabel),
        ),
      ),
    ],
  );

  Widget _workoutCard(BuildContext context) {
    final section = summary.workouts;
    if (section case HomeDashboardUnavailable<HomeDashboardWorkoutSummary>(
      :final reason,
    )) {
      return _UnavailableCard(
        icon: Icons.fitness_center_outlined,
        title: 'Workout activity',
        message: _unavailableLabel(reason),
      );
    }

    final workout =
        (section as HomeDashboardAvailable<HomeDashboardWorkoutSummary>).value;
    return _FeatureCard(
      icon: Icons.fitness_center_outlined,
      title: 'Workout activity',
      subtitle: 'Your strength and cardio sessions today.',
      children: [
        _WorkoutActivityBody(workout: workout, partial: section.isPartial),
      ],
    );
  }

  Widget _nutritionCard(BuildContext context) {
    final section = summary.nutrition;
    if (section case HomeDashboardUnavailable<HomeDashboardNutritionSummary>(
      :final reason,
    )) {
      return _UnavailableCard(
        icon: Icons.restaurant_outlined,
        title: 'Nutrition',
        message: _unavailableLabel(reason),
      );
    }
    final nutrition =
        (section as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
            .value;
    return _FeatureCard(
      icon: Icons.restaurant_outlined,
      title: 'Nutrition',
      subtitle: 'Meals recorded today.',
      children: [
        _NutritionActivityBody(
          intake: nutrition.intake,
          partial: section.isPartial,
        ),
      ],
    );
  }

  Widget _weightCard(BuildContext context) {
    final section = summary.weight;
    if (section case HomeDashboardUnavailable<HomeDashboardWeightSummary>(
      :final reason,
    )) {
      return _UnavailableCard(
        icon: Icons.monitor_weight_outlined,
        title: 'Weight management',
        message: _unavailableLabel(reason),
      );
    }
    final weight =
        (section as HomeDashboardAvailable<HomeDashboardWeightSummary>).value;
    return _FeatureCard(
      icon: Icons.monitor_weight_outlined,
      title: 'Weight management',
      subtitle: 'Your latest recorded measurement.',
      children: [
        _WeightActivityBody(
          weight: weight,
          referenceDate: summary.date,
          partial: section.isPartial,
          onLogWeight: onLogWeight,
        ),
      ],
    );
  }
}

/// Keeps the first-load scroll extent close to the populated dashboard while
/// repository requests complete. These are layout placeholders only; no
/// values or profile details are inferred.
class HomeDashboardLoadingContent extends StatelessWidget {
  const HomeDashboardLoadingContent({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading today’s activity',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LinearProgressIndicator(semanticsLabel: 'Loading dashboard'),
        const SizedBox(height: AppSpacing.md),
        const SectionHeader(
          title: 'Daily overview',
          subtitle: 'Today at a glance',
          prominent: true,
        ),
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 520 ? 4 : 2;
            final width =
                math.max(
                  0.0,
                  constraints.maxWidth - AppSpacing.sm * (columns - 1),
                ) /
                columns;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _LoadingBlock(width: double.infinity, height: 124),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  key: const Key('home_loading_overview_metrics'),
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: List.generate(
                    4,
                    (_) => _LoadingBlock(width: width, height: 96),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        const _LoadingSection(title: 'Daily goals', blocks: 3),
        const SizedBox(height: AppSpacing.lg),
        const SectionHeader(
          title: 'Quick actions',
          subtitle: 'Open a feature to review or add today’s activity.',
        ),
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 760
                ? 3
                : constraints.maxWidth >= 480
                ? 2
                : 1;
            final width =
                math.max(
                  0.0,
                  constraints.maxWidth - AppSpacing.sm * (columns - 1),
                ) /
                columns;
            return Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: List.generate(
                5,
                (_) => _LoadingBlock(width: width, height: 48, rounded: true),
              ),
            );
          },
        ),
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader(
          title: 'Today’s activity',
          subtitle: 'Details from the information recorded today.',
        ),
        const SizedBox(height: AppSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 720;
            final columns = wide ? 2 : 1;
            final width = wide
                ? math.max(0.0, constraints.maxWidth - AppSpacing.md) / columns
                : constraints.maxWidth;
            return Wrap(
              key: Key(
                wide
                    ? 'home_loading_activity_sections_wide'
                    : 'home_loading_activity_sections_compact',
              ),
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.md,
              children: [
                for (final title in ['Workout activity', 'Nutrition'])
                  SizedBox(
                    width: width,
                    child: _LoadingSection(
                      title: title,
                      blocks: 3,
                      featureCard: true,
                    ),
                  ),
                SizedBox(
                  key: const Key('home_loading_weight_activity_slot'),
                  width: constraints.maxWidth,
                  child: const _LoadingSection(
                    title: 'Weight management',
                    blocks: 3,
                    featureCard: true,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.xl),
        const _LoadingSection(title: 'Progress & weekly trends', blocks: 2),
      ],
    ),
  );
}

class _LoadingBlock extends StatelessWidget {
  const _LoadingBlock({
    required this.width,
    required this.height,
    this.rounded = false,
  });

  final double width;
  final double height;
  final bool rounded;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(
          rounded ? AppRadii.pill : AppRadii.control,
        ),
      ),
    ),
  );
}

class _LoadingSection extends StatelessWidget {
  const _LoadingSection({
    required this.title,
    required this.blocks,
    this.featureCard = false,
  });

  final String title;
  final int blocks;
  final bool featureCard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: featureCard
                ? theme.textTheme.titleMedium
                : theme.textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < blocks; i++) ...[
            SizedBox(
              height: title == 'Daily goals' ? 72 : 34,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppRadii.compact),
                ),
              ),
            ),
            if (i != blocks - 1) const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}

class _NutritionGoalsSection extends StatelessWidget {
  const _NutritionGoalsSection({required this.section});

  final HomeDashboardSection<HomeDashboardNutritionSummary> section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final mutedStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    switch (section) {
      case HomeDashboardUnavailable<HomeDashboardNutritionSummary>(
        :final reason,
      ):
        return Text(
          'Nutrition data: ${_unavailableLabel(reason)}',
          style: mutedStyle,
        );
      case HomeDashboardAvailable<HomeDashboardNutritionSummary>(
        :final value,
        :final partial,
      ):
        switch (value.goals) {
          case HomeDashboardUnavailable<NutritionGoals?>(:final reason):
            return Text(
              'Nutrition goals: ${_unavailableLabel(reason)}',
              style: mutedStyle,
            );
          case HomeDashboardAvailable<NutritionGoals?>(value: null):
            return Text('No nutrition targets set.', style: mutedStyle);
          case HomeDashboardAvailable<NutritionGoals?>(value: final goals?):
            final caloriesTarget = goals.dailyCaloriesKcal;
            final macros = <_NutritionMacroGoalData>[
              if (goals.dailyProteinG != null)
                _NutritionMacroGoalData(
                  keyName: 'protein',
                  metric: DailyProgressGoalMetric.protein,
                  displayLabel: 'Protein',
                  semanticsLabel: 'Protein',
                  actual: value.intake.proteinG,
                  target: goals.dailyProteinG!,
                  color: AppColors.dataBlueOf(theme.brightness),
                ),
              if (goals.dailyCarbohydratesG != null)
                _NutritionMacroGoalData(
                  keyName: 'carbohydrates',
                  metric: DailyProgressGoalMetric.carbohydrates,
                  displayLabel: 'Carbs',
                  semanticsLabel: 'Carbohydrates',
                  actual: value.intake.carbohydratesG,
                  target: goals.dailyCarbohydratesG!,
                  color: isDark
                      ? AppColors.darkSecondary
                      : AppColors.deepViolet,
                ),
              if (goals.dailyFatG != null)
                _NutritionMacroGoalData(
                  keyName: 'fat',
                  metric: DailyProgressGoalMetric.fat,
                  displayLabel: 'Fat',
                  semanticsLabel: 'Fat',
                  actual: value.intake.fatG,
                  target: goals.dailyFatG!,
                  color: theme.colorScheme.tertiary,
                ),
            ];
            if (caloriesTarget == null && macros.isEmpty) {
              return Text('No nutrition targets set.', style: mutedStyle);
            }
            final recorded = value.intake.entryCount > 0;
            final sharedNotice = partial
                ? 'Partial intake · progress unavailable.'
                : !recorded
                ? 'No meals logged today.'
                : null;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (caloriesTarget != null)
                  _NutritionCaloriesGoalBlock(
                    key: const Key('home_daily_goal_calories'),
                    actual: value.intake.caloriesKcal,
                    target: caloriesTarget,
                    recorded: recorded,
                    partial: partial,
                  ),
                if (caloriesTarget != null && macros.isNotEmpty)
                  const SizedBox(height: AppSpacing.sm),
                if (macros.isNotEmpty)
                  _NutritionMacroGoalsGrid(
                    macros: macros,
                    recorded: recorded,
                    partial: partial,
                  ),
                if (sharedNotice != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    sharedNotice,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            );
        }
    }
  }
}

class _NutritionCaloriesGoalBlock extends StatelessWidget {
  const _NutritionCaloriesGoalBlock({
    required this.actual,
    required this.target,
    required this.recorded,
    required this.partial,
    super.key,
  });

  final double actual;
  final double target;
  final bool recorded;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    final semantic = _dashboardSemantics(theme);
    const metric = DailyProgressGoalMetric.calories;
    final progress = NutritionProgress(
      consumed: actual,
      target: target,
      metric: metric,
    );
    final goalStatus = !partial && recorded
        ? (progress.status ?? DailyProgressGoalStatus.unavailable)
        : DailyProgressGoalStatus.unavailable;
    final progressAvailable = goalStatus != DailyProgressGoalStatus.unavailable;
    final actualText = recorded ? '${_number(actual)} kcal' : 'Not recorded';
    final targetText = '${_number(target)} kcal';
    final isMet = progressAvailable && goalStatus.isAchieved;
    final isOverTarget = progressAvailable && isMet && progress.isOverTarget;
    final isZeroLogged = progressAvailable && actual == 0;
    final percentageText = progressAvailable
        ? _goalPercentage(progress.percentage!, isMet: isMet)
        : null;
    final excessText = isOverTarget
        ? _goalDelta(actual - target, 'kcal')
        : null;
    final remainingText = progressAvailable && !isMet
        ? _goalDelta(progress.remaining ?? target, 'kcal')
        : null;
    final statusSuffix = !progressAvailable
        ? ''
        : isOverTarget
        ? ', met, $excessText over target'
        : isMet
        ? ', met'
        : isZeroLogged
        ? ', zero logged, not met, $remainingText remaining'
        : ', not met, $remainingText remaining';
    final semantics = progressAvailable
        ? 'Calories: $actualText of $targetText, $percentageText percent$statusSuffix'
        : 'Calories: $actualText of $targetText; progress unavailable';
    final statusLabel = !progressAvailable
        ? null
        : isMet
        ? 'Met'
        : 'Not met';
    final statusDetail = !progressAvailable
        ? null
        : isOverTarget
        ? '$excessText over target'
        : isMet
        ? null
        : isZeroLogged
        ? '0 logged · $remainingText remaining'
        : '$remainingText remaining';

    return Semantics(
      container: true,
      label: semantics,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surfaces.raised,
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  Text('Calories', style: theme.textTheme.titleSmall),
                  if (!progressAvailable)
                    Text(
                      'Not available',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.xs,
                runSpacing: 2,
                children: [
                  Text(
                    recorded ? _number(actual) : 'Not recorded',
                    style: recorded
                        ? AppTypography.metricMedium(theme.brightness)
                        : theme.textTheme.titleMedium,
                  ),
                  Text(
                    '/ $targetText',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              if (progressAvailable) ...[
                const SizedBox(height: AppSpacing.sm),
                LinearProgressIndicator(
                  key: const Key('home_daily_goal_progress_calories'),
                  value: progress.visualProgress,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  color: isMet ? semantic.success : colors.primary,
                  backgroundColor: colors.surfaceContainerHighest,
                  semanticsLabel: 'Calories progress',
                  // Flutter's progress semantics value is numeric and bounded
                  // to the indicator range; the unclamped percentage and actual
                  // amount are available in the parent semantics label.
                  semanticsValue: _goalPercentage(
                    progress.visualProgress * 100,
                    isMet: isMet,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                if (isMet)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.check_circle_outline,
                          size: AppIconSizes.small,
                          color: semantic.success,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          '$percentageText% · $statusLabel',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: semantic.success,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  Text(
                    '$percentageText% · $statusLabel',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w400,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (statusDetail != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    statusDetail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _NutritionMacroGoalData {
  const _NutritionMacroGoalData({
    required this.keyName,
    required this.metric,
    required this.displayLabel,
    required this.semanticsLabel,
    required this.actual,
    required this.target,
    required this.color,
  });

  final String keyName;
  final DailyProgressGoalMetric metric;
  final String displayLabel;
  final String semanticsLabel;
  final double actual;
  final double target;
  final Color color;
}

class _NutritionMacroGoalsGrid extends StatelessWidget {
  const _NutritionMacroGoalsGrid({
    required this.macros,
    required this.recorded,
    required this.partial,
  });

  final List<_NutritionMacroGoalData> macros;
  final bool recorded;
  final bool partial;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
        1.0,
        3.0,
      );
      final effectiveWidth = constraints.maxWidth / textScale;
      final maxColumns = effectiveWidth >= 350
          ? 3
          : effectiveWidth >= 240
          ? 2
          : 1;
      final columns = math.min(macros.length, maxColumns);
      final itemWidth =
          math.max(0.0, constraints.maxWidth - AppSpacing.sm * (columns - 1)) /
          columns;
      return Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final macro in macros)
            SizedBox(
              width: itemWidth,
              child: _NutritionMacroGoalItem(
                key: Key('home_daily_goal_${macro.keyName}'),
                data: macro,
                recorded: recorded,
                partial: partial,
              ),
            ),
        ],
      );
    },
  );
}

class _NutritionMacroGoalItem extends StatelessWidget {
  const _NutritionMacroGoalItem({
    required this.data,
    required this.recorded,
    required this.partial,
    super.key,
  });

  final _NutritionMacroGoalData data;
  final bool recorded;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    final semantic = _dashboardSemantics(theme);
    final progress = NutritionProgress(
      consumed: data.actual,
      target: data.target,
      metric: data.metric,
    );
    final goalStatus = !partial && recorded
        ? (progress.status ?? DailyProgressGoalStatus.unavailable)
        : DailyProgressGoalStatus.unavailable;
    final progressAvailable = goalStatus != DailyProgressGoalStatus.unavailable;
    final isMet = progressAvailable && goalStatus.isAchieved;
    final isOverTarget = progressAvailable && isMet && progress.isOverTarget;
    final isZeroLogged = progressAvailable && data.actual == 0;
    final actualText = recorded ? '${_number(data.actual)} g' : 'Not recorded';
    final targetText = '${_number(data.target)} g';
    final percentageText = progressAvailable
        ? _goalPercentage(progress.percentage!, isMet: isMet)
        : null;
    final excessText = isOverTarget
        ? _goalDelta(data.actual - data.target, 'g')
        : null;
    final remainingText = progressAvailable && !isMet
        ? _goalDelta(progress.remaining ?? data.target, 'g')
        : null;
    final statusSuffix = !progressAvailable
        ? ''
        : isOverTarget
        ? ', met, $excessText over target'
        : isMet
        ? ', met'
        : isZeroLogged
        ? ', zero logged, not met, $remainingText remaining'
        : ', not met, $remainingText remaining';
    final semantics = progressAvailable
        ? '${data.semanticsLabel}: $actualText of $targetText, $percentageText percent$statusSuffix'
        : '${data.semanticsLabel}: $actualText of $targetText; progress unavailable';
    final statusLabel = !progressAvailable
        ? null
        : isMet
        ? 'Met'
        : 'Not met';
    final statusDetail = !progressAvailable
        ? null
        : isOverTarget
        ? '$excessText over target'
        : isMet
        ? null
        : isZeroLogged
        ? '0 logged · $remainingText remaining'
        : '$remainingText remaining';

    return Semantics(
      container: true,
      label: semantics,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surfaces.raised,
          borderRadius: BorderRadius.circular(AppRadii.compact),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                data.displayLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                actualText,
                style: recorded
                    ? AppTypography.metricSmall(theme.brightness)
                    : theme.textTheme.titleSmall,
              ),
              Text(
                'of $targetText',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (progressAvailable) ...[
                const SizedBox(height: AppSpacing.xs),
                LinearProgressIndicator(
                  key: Key('home_daily_goal_progress_${data.keyName}'),
                  value: progress.visualProgress,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  color: isMet ? semantic.success : data.color,
                  backgroundColor: colors.surfaceContainerHighest,
                  semanticsLabel: '${data.semanticsLabel} progress',
                  // Flutter's progress semantics value is numeric and bounded
                  // to the indicator range; the unclamped percentage and actual
                  // amount are available in the parent semantics label.
                  semanticsValue: _goalPercentage(
                    progress.visualProgress * 100,
                    isMet: isMet,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                if (isMet)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.check_circle_outline,
                          size: AppIconSizes.small,
                          color: semantic.success,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          statusLabel!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: semantic.success,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  Text(
                    statusLabel!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w400,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (statusDetail != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    statusDetail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GoalProgressRow extends StatelessWidget {
  const _GoalProgressRow({
    required this.label,
    required this.actualText,
    required this.targetText,
    required this.achievedPercent,
    required this.visualProgress,
    required this.status,
    this.statusDetail,
    this.statusSemanticsSuffix,
    this.isMet,
    this.progressAvailable = true,
    this.unavailableMessage =
        'Progress unavailable: intake data is incomplete.',
    this.accentColor,
    this.badgeColor,
    this.badgeForeground,
    super.key,
  });

  final String label;
  final String actualText;
  final String targetText;
  final double? achievedPercent;
  final double visualProgress;
  final String status;
  final String? statusDetail;
  final String? statusSemanticsSuffix;
  final bool? isMet;
  final bool progressAvailable;
  final String unavailableMessage;
  final Color? accentColor;
  final Color? badgeColor;
  final Color? badgeForeground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = _dashboardSemantics(theme);
    final percent = achievedPercent;
    final isAchieved = isMet ?? (percent != null && percent >= 100);
    final formattedPercent = percent == null
        ? null
        : isMet == null
        ? _percentage(percent)
        : _goalPercentage(percent, isMet: isAchieved);
    final semantics = percent == null
        ? '$label: $actualText of $targetText; progress unavailable'
        : statusSemanticsSuffix == null
        ? '$label: $actualText of $targetText, $formattedPercent percent'
        : '$label: $actualText of $targetText, $formattedPercent percent, $statusSemanticsSuffix';
    final useUnifiedStatus = isMet != null;
    return Semantics(
      container: true,
      label: semantics,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              Text(label, style: theme.textTheme.titleSmall),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: percent == null
                      ? colors.surfaceContainerHighest
                      : isAchieved
                      ? semantic.successContainer
                      : (badgeColor ?? colors.primaryContainer),
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  child: Text(
                    percent == null ? 'Not available' : '$formattedPercent%',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: percent == null
                          ? colors.onSurface
                          : isAchieved
                          ? semantic.onSuccessContainer
                          : (badgeForeground ?? colors.onPrimaryContainer),
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '$actualText of $targetText',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          if (progressAvailable)
            LinearProgressIndicator(
              key: Key(
                'home_daily_goal_progress_${label.toLowerCase().replaceAll(' ', '_')}',
              ),
              value: visualProgress,
              minHeight: 8,
              borderRadius: BorderRadius.circular(AppRadii.pill),
              color: isAchieved
                  ? semantic.success
                  : (accentColor ?? colors.primary),
              backgroundColor: colors.surfaceContainerHighest,
              semanticsLabel: '$label progress',
              // Flutter's progress semantics value is numeric and bounded
              // to the indicator range; the unclamped percentage and actual
              // amount are available in the parent semantics label.
              semanticsValue: isMet == null
                  ? _percentage(visualProgress * 100)
                  : _goalPercentage(visualProgress * 100, isMet: isAchieved),
            )
          else
            Text(
              unavailableMessage,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: AppSpacing.xs),
          if (useUnifiedStatus && isAchieved)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.check_circle_outline,
                    size: AppIconSizes.small,
                    color: semantic.success,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(
                    status,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: semantic.success,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            )
          else
            Text(
              status,
              style: theme.textTheme.bodySmall?.copyWith(
                color: isAchieved ? semantic.success : colors.onSurfaceVariant,
                fontWeight: isAchieved ? FontWeight.w600 : FontWeight.w400,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          if (statusDetail != null) ...[
            const SizedBox(height: 2),
            Text(
              statusDetail!,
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

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
    this.featured = false,
  });

  final double width;
  final IconData icon;
  final String label;
  final String value;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brand = context.brandColors;
    final isDark = theme.brightness == Brightness.dark;
    final (surface, foreground, iconWellColor, iconColor) = featured
        ? (
            brand.surface,
            brand.onSurface,
            Colors.white.withValues(alpha: 0.12),
            brand.electricLime,
          )
        : switch (label) {
            'Calories' => (
              colors.tertiaryContainer,
              colors.onTertiaryContainer,
              colors.surface.withValues(alpha: 0.72),
              colors.onTertiaryContainer,
            ),
            'Steps' => (
              colors.secondaryContainer,
              colors.onSecondaryContainer,
              colors.surface.withValues(alpha: 0.72),
              colors.onSecondaryContainer,
            ),
            'Water' => (
              AppColors.dataBlueContainerOf(theme.brightness),
              AppColors.onDataBlueContainerOf(theme.brightness),
              colors.surface.withValues(alpha: 0.72),
              AppColors.onDataBlueContainerOf(theme.brightness),
            ),
            _ => (
              colors.surfaceContainerHighest,
              colors.onSurface,
              colors.surface.withValues(alpha: 0.72),
              colors.onSurface,
            ),
          };
    final metricBody = Padding(
      padding: EdgeInsets.all(featured ? AppSpacing.md : AppSpacing.sm),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: featured ? 124 : 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox.square(
              dimension: AppSizes.compactIconWell,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: iconWellColor,
                  borderRadius: BorderRadius.circular(
                    featured ? AppRadii.control : AppRadii.compact,
                  ),
                ),
                child: Icon(
                  icon,
                  size: AppIconSizes.standard,
                  color: iconColor,
                ),
              ),
            ),
            SizedBox(height: featured ? AppSpacing.sm : AppSpacing.xs),
            Text(
              label,
              style:
                  (featured
                          ? theme.textTheme.titleSmall
                          : theme.textTheme.labelLarge)
                      ?.copyWith(color: foreground),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style:
                  (featured
                          ? AppTypography.metricMedium(theme.brightness)
                          : AppTypography.metricCompact(theme.brightness))
                      .copyWith(color: foreground),
            ),
          ],
        ),
      ),
    );

    return Semantics(
      container: true,
      label: '$label: $value',
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(
                featured ? AppRadii.hero : AppRadii.control,
              ),
              border: featured
                  ? Border.all(
                      color: isDark
                          ? brand.electricLime.withValues(alpha: 0.35)
                          : colors.outlineVariant.withValues(alpha: 0.25),
                    )
                  : null,
            ),
            child: featured
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadii.hero),
                    child: Stack(
                      children: [
                        PositionedDirectional(
                          top: -8,
                          bottom: -8,
                          end: AppSpacing.xs,
                          width: 116,
                          child: IgnorePointer(
                            child: ExcludeSemantics(
                              child: FitTrackHeartRateRings(
                                key: const Key('home_featured_workout_rings'),
                                color: brand.electricLime,
                                ringCount: 3,
                                maxRadius: 46,
                                intensity: 0.62,
                                opacity: 0.24,
                                strokeWidth: 1.5,
                                showCenterAccent: true,
                                alignment: Alignment.center,
                                size: Size.zero,
                              ),
                            ),
                          ),
                        ),
                        metricBody,
                      ],
                    ),
                  )
                : metricBody,
          ),
        ),
      ),
    );
  }
}

class _NutritionActivityBody extends StatelessWidget {
  const _NutritionActivityBody({required this.intake, required this.partial});

  final DailyNutritionSummary intake;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final recordedMeals = <({MealType meal, int count, double? calories})>[
      for (final meal in MealType.values)
        if ((intake.mealCounts[meal] ?? 0) > 0)
          (
            meal: meal,
            count: intake.mealCounts[meal]!,
            calories: _validMealCalories(intake.mealCalories[meal]),
          ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recordedMeals.isNotEmpty)
          Column(
            key: const Key('home_nutrition_meal_list'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < recordedMeals.length; index++) ...[
                _NutritionMealRow(
                  key: Key(
                    'home_nutrition_meal_${recordedMeals[index].meal.id}',
                  ),
                  meal: recordedMeals[index].meal,
                  count: recordedMeals[index].count,
                  calories: recordedMeals[index].calories,
                ),
                if (index != recordedMeals.length - 1)
                  const SizedBox(height: AppSpacing.xs),
              ],
            ],
          )
        else if (intake.entryCount > 0)
          _NutritionFallbackRow(
            key: const Key('home_nutrition_meal_fallback'),
            entryCount: intake.entryCount,
          )
        else
          const _NutritionEmptyState(
            key: Key('home_nutrition_empty_state'),
            message: 'No meals logged today.',
          ),
        if (partial) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Partial meal records loaded. Displayed meal details may be incomplete.',
            key: const Key('home_nutrition_partial_notice'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _NutritionMealRow extends StatelessWidget {
  const _NutritionMealRow({
    required this.meal,
    required this.count,
    this.calories,
    super.key,
  });

  final MealType meal;
  final int count;
  final double? calories;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    final isDark = theme.brightness == Brightness.dark;
    final accentColor = isDark ? colors.tertiary : AppColors.deepCoral;
    final countText = '$count ${count == 1 ? 'entry' : 'entries'}';
    final caloriesText = calories == null ? null : '${_number(calories!)} kcal';
    final semantics = ['${meal.label}: $countText', ?caloriesText].join(', ');

    return Semantics(
      container: true,
      label: semantics,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces.raised,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + AppSpacing.xs,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    _mealTypeIcon(meal),
                    size: AppIconSizes.standard,
                    color: accentColor,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.sm,
                        runSpacing: 2,
                        children: [
                          Text(meal.label, style: theme.textTheme.titleSmall),
                          if (caloriesText != null)
                            Text(
                              caloriesText,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        countText,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NutritionFallbackRow extends StatelessWidget {
  const _NutritionFallbackRow({required this.entryCount, super.key});

  final int entryCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    final countText = '$entryCount ${entryCount == 1 ? 'entry' : 'entries'}';
    final semantics = 'Recorded meals: $countText, Meal breakdown unavailable.';

    return Semantics(
      container: true,
      label: semantics,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces.raised,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + AppSpacing.xs,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.restaurant_outlined,
                    size: AppIconSizes.standard,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Recorded meals', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        '$countText · Meal breakdown unavailable.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NutritionEmptyState extends StatelessWidget {
  const _NutritionEmptyState({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surfaces.raised,
        borderRadius: BorderRadius.circular(AppRadii.compact),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm + AppSpacing.xs,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.restaurant_outlined,
                  size: AppIconSizes.small,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _mealTypeIcon(MealType meal) => switch (meal) {
  MealType.breakfast => Icons.wb_sunny_outlined,
  MealType.lunch => Icons.lunch_dining_outlined,
  MealType.dinner => Icons.dinner_dining_outlined,
  MealType.snacks => Icons.cookie_outlined,
};

double? _validMealCalories(double? value) =>
    value != null && value.isFinite && value >= 0 ? value : null;

class _ProgressSnapshotCard extends StatelessWidget {
  const _ProgressSnapshotCard({required this.onOpenProgress});

  final VoidCallback? onOpenProgress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppCard(
      key: const Key('home_progress_snapshot_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _SectionIcon(icon: Icons.insights_outlined),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Progress & weekly trends',
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Weekly consistency, multi-domain charts, goal adherence, and activity history live in Progress.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              key: const Key('home_open_progress'),
              onPressed: onOpenProgress,
              style: FilledButton.styleFrom(
                minimumSize: const Size(
                  AppSizes.minimumTapTarget,
                  AppSizes.minimumTapTarget,
                ),
              ),
              icon: const ExcludeSemantics(
                child: Icon(
                  Icons.insights_outlined,
                  size: AppIconSizes.standard,
                ),
              ),
              label: const Text('Open Progress'),
            ),
          ),
        ],
      ),
    );
  }
}

String? _stepSourceLabel(StepRecordingSource? source) => switch (source) {
  StepRecordingSource.manual => 'Manual entry',
  StepRecordingSource.device => 'Device recorded',
  StepRecordingSource.healthIntegration => 'Health integration',
  null => null,
};

class _WeightActivityBody extends StatelessWidget {
  const _WeightActivityBody({
    required this.weight,
    required this.referenceDate,
    required this.partial,
    required this.onLogWeight,
  });

  final HomeDashboardWeightSummary weight;
  final DateTime referenceDate;
  final bool partial;
  final VoidCallback onLogWeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final latest = weight.latest;
    final goalState = weight.goal;
    final goal = switch (goalState) {
      HomeDashboardAvailable(value: final value) => value,
      _ => null,
    };
    final latestLabel = latest == null
        ? 'No measurement recorded'
        : '${latest.weightKg.toStringAsFixed(2)} kg';
    final recencyLabel = latest == null
        ? null
        : _weightRecencyLabel(
            context,
            measuredOn: latest.measuredOn,
            referenceDate: referenceDate,
          );
    final isMeasuredToday =
        latest != null && _isSameCalendarDate(latest.measuredOn, referenceDate);
    final goalLabel = switch (goalState) {
      HomeDashboardAvailable(value: final value) =>
        value == null
            ? 'Not set'
            : '${value.targetWeightKg.toStringAsFixed(2)} kg',
      HomeDashboardUnavailable(:final reason) => _unavailableLabel(reason),
    };
    final goalAvailable = goal != null;
    final hasDifference = latest != null && goal != null;
    final differenceLabel = hasDifference
        ? _weightDifference(latest.weightKg, goal.targetWeightKg)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WeightLatestTile(
          key: const Key('home_weight_latest_metric'),
          value: latestLabel,
          hasMeasurement: latest != null,
          recencyLabel: recencyLabel,
          isMeasuredToday: isMeasuredToday,
        ),
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14)
                .clamp(1.0, 3.0);
            final effectiveWidth = constraints.maxWidth / textScale;
            final columns = hasDifference && effectiveWidth >= 280 ? 2 : 1;
            final itemWidth =
                math.max(
                  0.0,
                  constraints.maxWidth - AppSpacing.sm * (columns - 1),
                ) /
                columns;
            return Wrap(
              key: const Key('home_weight_goal_grid'),
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                SizedBox(
                  width: itemWidth,
                  child: _WeightSummaryBlock(
                    key: const Key('home_weight_goal_metric'),
                    label: 'Weight goal',
                    value: goalLabel,
                    available: goalAvailable,
                  ),
                ),
                if (hasDifference)
                  SizedBox(
                    width: itemWidth,
                    child: _WeightSummaryBlock(
                      key: const Key('home_weight_difference_metric'),
                      label: 'Difference',
                      value: differenceLabel!,
                      available: true,
                    ),
                  ),
              ],
            );
          },
        ),
        if (partial) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Partial weight records loaded. Displayed details may be incomplete.',
            key: const Key('home_weight_partial_notice'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        const Divider(height: AppSpacing.lg),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('home_log_weight'),
            onPressed: onLogWeight,
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppSizes.minimumTapTarget,
                AppSizes.minimumTapTarget,
              ),
            ),
            icon: const ExcludeSemantics(
              child: Icon(Icons.add, size: AppIconSizes.standard),
            ),
            label: const Text('Log a measurement'),
          ),
        ),
      ],
    );
  }
}

class _WeightLatestTile extends StatelessWidget {
  const _WeightLatestTile({
    required this.value,
    required this.hasMeasurement,
    this.recencyLabel,
    this.isMeasuredToday = false,
    super.key,
  });

  final String value;
  final bool hasMeasurement;
  final String? recencyLabel;
  final bool isMeasuredToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    final semantics = ['Latest weight: $value', ?recencyLabel].join(', ');

    return Semantics(
      container: true,
      label: semantics,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces.raised,
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.monitor_weight_outlined,
                      size: AppIconSizes.standard,
                      color: hasMeasurement
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Latest weight',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  value,
                  style: hasMeasurement
                      ? AppTypography.metricLarge(theme.brightness)
                      : theme.textTheme.titleSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                ),
                if (recencyLabel != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      Icon(
                        isMeasuredToday
                            ? Icons.today_outlined
                            : Icons.calendar_today_outlined,
                        size: AppIconSizes.small,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          recencyLabel!,
                          key: const Key('home_weight_recency_label'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WeightSummaryBlock extends StatelessWidget {
  const _WeightSummaryBlock({
    required this.label,
    required this.value,
    required this.available,
    super.key,
  });

  final String label;
  final String value;
  final bool available;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    return Semantics(
      container: true,
      label: '$label: $value',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces.raised,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + AppSpacing.xs,
              vertical: AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: available
                      ? AppTypography.metricSmall(theme.brightness)
                      : theme.textTheme.titleSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

bool _isSameCalendarDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String? _weightRecencyLabel(
  BuildContext context, {
  required DateTime? measuredOn,
  required DateTime referenceDate,
}) {
  if (measuredOn == null || measuredOn.year < 1900 || measuredOn.year > 9999) {
    return null;
  }
  if (_isSameCalendarDate(measuredOn, referenceDate)) {
    return 'Measured today';
  }
  final formatted = MaterialLocalizations.of(context).formatMediumDate(
    DateTime(measuredOn.year, measuredOn.month, measuredOn.day),
  );
  return 'Last recorded $formatted';
}

class _WorkoutActivityBody extends StatelessWidget {
  const _WorkoutActivityBody({required this.workout, required this.partial});

  final HomeDashboardWorkoutSummary workout;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strengthCountSection = workout.completedStrengthSessions;
    final strengthDurationSection = workout.completedStrengthDurationSeconds;
    final recentNameSection = workout.recentStrengthWorkoutName;
    final cardioSection = workout.cardio;

    final strengthCount = _sectionValue(strengthCountSection);
    final cardio = _sectionValue(cardioSection);

    final bothConfirmedEmpty =
        strengthCount == 0 &&
        cardio != null &&
        cardio.activityCount == 0 &&
        strengthDurationSection.isAvailable &&
        recentNameSection.isAvailable;

    final strengthValue = strengthCount == null
        ? _sectionUnavailable(strengthCountSection)
        : '$strengthCount';
    final strengthSubtitle = switch (strengthDurationSection) {
      HomeDashboardUnavailable<int?>(:final reason) =>
        strengthCount == null && _unavailableLabel(reason) == strengthValue
            ? null
            : _unavailableLabel(reason),
      HomeDashboardAvailable<int?>(value: final seconds) =>
        seconds != null
            ? (strengthCount == 0 && seconds == 0
                  ? 'No sessions'
                  : _durationLabel(seconds))
            : strengthCount == 0
            ? 'No sessions'
            : strengthCount == null
            ? null
            : 'Duration not recorded',
    };
    final strengthAvailable = strengthCount != null;

    final cardioValue = cardio == null
        ? _sectionUnavailable(cardioSection)
        : '${cardio.activityCount}';
    final cardioSubtitle = cardio == null
        ? null
        : cardio.activityCount == 0
        ? 'No activities'
        : _durationLabel(cardio.durationSeconds);
    final cardioAvailable = cardio != null;

    final hasRecentRow = !bothConfirmedEmpty;
    final recentValue = switch (recentNameSection) {
      HomeDashboardUnavailable<String?>(:final reason) => _unavailableLabel(
        reason,
      ),
      HomeDashboardAvailable<String?>(value: final name) =>
        name != null && name.isNotEmpty
            ? name
            : strengthCount == 0
            ? 'No strength workout today'
            : 'Name not recorded',
    };
    final recentMuted =
        recentNameSection is HomeDashboardAvailable<String?> &&
        (recentNameSection.value == null || recentNameSection.value!.isEmpty);

    final hasCardioBreakdown =
        cardio != null && cardio.activityCount > 0 && cardio.byType.isNotEmpty;
    final hasAggregateCardioMetrics =
        cardio != null &&
        cardio.activityCount > 0 &&
        cardio.byType.isEmpty &&
        (cardio.distance.hasRecordedValues ||
            cardio.calories.hasRecordedValues);

    final showPartialNotice =
        partial ||
        strengthCountSection.isPartial ||
        strengthDurationSection.isPartial ||
        recentNameSection.isPartial ||
        cardioSection.isPartial;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14)
                .clamp(1.0, 3.0);
            final effectiveWidth = constraints.maxWidth / textScale;
            final columns = effectiveWidth >= 260 ? 2 : 1;
            final tileWidth =
                math.max(
                  0.0,
                  constraints.maxWidth - AppSpacing.sm * (columns - 1),
                ) /
                columns;
            return Wrap(
              key: const Key('home_workout_summary_grid'),
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                SizedBox(
                  width: tileWidth,
                  child: _WorkoutSummaryTile(
                    key: const Key('home_strength_sessions_metric'),
                    icon: Icons.fitness_center_outlined,
                    iconColor: strengthAvailable
                        ? colors.primary
                        : colors.onSurfaceVariant,
                    label: 'Strength sessions',
                    value: strengthValue,
                    supportingText: strengthSubtitle,
                    available: strengthAvailable,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: _WorkoutSummaryTile(
                    key: const Key('home_cardio_activities_metric'),
                    icon: Icons.directions_run_rounded,
                    iconColor: cardioAvailable
                        ? colors.secondary
                        : colors.onSurfaceVariant,
                    label: 'Cardio activities',
                    value: cardioValue,
                    supportingText: cardioSubtitle,
                    available: cardioAvailable,
                  ),
                ),
              ],
            );
          },
        ),
        if (bothConfirmedEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          _WorkoutEmptyState(
            key: const Key('home_workout_empty_state'),
            message: 'No strength or cardio sessions recorded today.',
          ),
        ] else ...[
          if (hasRecentRow) ...[
            const SizedBox(height: AppSpacing.md),
            _WorkoutDetailRow(
              key: const Key('home_recent_workout_row'),
              icon: Icons.history_rounded,
              iconColor: colors.primary,
              label: 'Recent workout',
              value: recentValue,
              mutedValue: recentMuted || !recentNameSection.isAvailable,
            ),
          ],
          if (hasCardioBreakdown) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Cardio breakdown',
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            for (var index = 0; index < cardio.byType.length; index++) ...[
              _WorkoutCardioTypeRow(
                key: Key(
                  'home_cardio_type_${cardio.byType[index].activityType.id}',
                ),
                entry: cardio.byType[index],
              ),
              if (index != cardio.byType.length - 1)
                const SizedBox(height: AppSpacing.xs),
            ],
          ] else if (hasAggregateCardioMetrics) ...[
            const SizedBox(height: AppSpacing.md),
            _WorkoutCardioAggregateMetricsRow(
              key: const Key('home_cardio_aggregate_metrics'),
              analytics: cardio,
            ),
          ],
        ],
        if (showPartialNotice) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Partial workout records loaded. Displayed workout details may be incomplete.',
            key: const Key('home_workout_partial_notice'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _WorkoutSummaryTile extends StatelessWidget {
  const _WorkoutSummaryTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.available,
    this.supportingText,
    super.key,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final String? supportingText;
  final bool available;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    final semantics = ['$label: $value', ?supportingText].join(', ');

    return Semantics(
      container: true,
      label: semantics,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces.raised,
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(icon, size: AppIconSizes.standard, color: iconColor),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  value,
                  style: available
                      ? AppTypography.metricMedium(theme.brightness)
                      : theme.textTheme.titleSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                ),
                if (supportingText != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    supportingText!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkoutDetailRow extends StatelessWidget {
  const _WorkoutDetailRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.mutedValue = false,
    super.key,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final bool mutedValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    return Semantics(
      container: true,
      label: '$label: $value',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces.raised,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + AppSpacing.xs,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    icon,
                    size: AppIconSizes.standard,
                    color: iconColor,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: mutedValue
                              ? colors.onSurfaceVariant
                              : colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkoutCardioTypeRow extends StatelessWidget {
  const _WorkoutCardioTypeRow({required this.entry, super.key});

  final CardioActivityTypeAnalytics entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    final countText =
        '${entry.activityCount} ${entry.activityCount == 1 ? 'session' : 'sessions'}';
    final durationText = _durationLabel(entry.durationSeconds);
    final metadataParts = <String>[
      countText,
      durationText,
      if (entry.distance.hasRecordedValues)
        _cardioDistanceLabel(entry.distance, entry.activityCount),
      if (entry.calories.hasRecordedValues)
        _cardioCaloriesLabel(entry.calories, entry.activityCount),
    ];
    final metadataText = metadataParts.join(' · ');

    return Semantics(
      container: true,
      label: '${entry.activityType.label}: $metadataText',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces.raised,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + AppSpacing.xs,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    _cardioTypeIcon(entry.activityType),
                    size: AppIconSizes.standard,
                    color: colors.secondary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.activityType.label,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        metadataText,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkoutCardioAggregateMetricsRow extends StatelessWidget {
  const _WorkoutCardioAggregateMetricsRow({required this.analytics, super.key});

  final CardioAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    final parts = <String>[
      if (analytics.distance.hasRecordedValues)
        _cardioDistanceLabel(analytics.distance, analytics.activityCount),
      if (analytics.calories.hasRecordedValues)
        _cardioCaloriesLabel(analytics.calories, analytics.activityCount),
    ];
    final text = parts.join(' · ');
    return Semantics(
      container: true,
      label: 'Cardio totals: $text',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces.raised,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + AppSpacing.xs,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.directions_run_rounded,
                    size: AppIconSizes.standard,
                    color: colors.secondary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Cardio totals',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        text,
                        style: AppTypography.metricSmall(theme.brightness),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkoutEmptyState extends StatelessWidget {
  const _WorkoutEmptyState({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = _dashboardSurfaces(theme);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surfaces.raised,
        borderRadius: BorderRadius.circular(AppRadii.compact),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm + AppSpacing.xs,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.event_available_outlined,
                  size: AppIconSizes.small,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _cardioTypeIcon(CardioActivityType type) => switch (type) {
  CardioActivityType.running => Icons.directions_run_rounded,
  CardioActivityType.treadmill => Icons.directions_run_outlined,
  CardioActivityType.walking => Icons.directions_walk_rounded,
  CardioActivityType.outdoorCycling => Icons.pedal_bike_rounded,
  CardioActivityType.stationaryCycling => Icons.directions_bike_rounded,
  CardioActivityType.swimming => Icons.pool_rounded,
  CardioActivityType.elliptical => Icons.fitness_center_rounded,
  CardioActivityType.rowing => Icons.rowing_rounded,
  CardioActivityType.hiking => Icons.hiking_rounded,
  CardioActivityType.stairClimbing => Icons.stairs_rounded,
  CardioActivityType.jumpRope => Icons.sports_gymnastics_rounded,
  CardioActivityType.other => Icons.favorite_outline_rounded,
};

String _cardioDistanceLabel(CardioMetricTotal metric, int activityCount) {
  final base = '${_distanceNumber(metric.value)} km';
  if (metric.isCompleteFor(activityCount)) return base;
  return '$base (${metric.recordedCount} of $activityCount)';
}

String _cardioCaloriesLabel(CardioMetricTotal metric, int activityCount) {
  final base = '${_number(metric.value)} kcal burned';
  if (metric.isCompleteFor(activityCount)) return base;
  return '$base (${metric.recordedCount} of $activityCount)';
}

String _distanceNumber(num value) {
  if (value % 1 == 0) return _groupInteger(value.toInt());
  final parts = value.toStringAsFixed(2).split('.');
  var fraction = parts[1];
  while (fraction.endsWith('0')) {
    fraction = fraction.substring(0, fraction.length - 1);
  }
  final grouped = _groupInteger(int.parse(parts[0]));
  return fraction.isEmpty ? grouped : '$grouped.$fraction';
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _SectionIcon(icon: icon),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          ...children,
        ],
      ),
    );
  }
}

class _SectionIcon extends StatelessWidget {
  const _SectionIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: AppSizes.compactIconWell,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Icon(
            icon,
            size: AppIconSizes.standard,
            color: colors.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

class _UnavailableCard extends StatelessWidget {
  const _UnavailableCard({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => _FeatureCard(
    icon: icon,
    title: title,
    subtitle: message,
    children: const [],
  );
}

class _DataLine extends StatelessWidget {
  const _DataLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

T? _sectionValue<T>(HomeDashboardSection<T> section) => switch (section) {
  HomeDashboardAvailable<T>(:final value) => value,
  HomeDashboardUnavailable<T>() => null,
};

String _sectionUnavailable<T>(HomeDashboardSection<T> section) =>
    switch (section) {
      HomeDashboardUnavailable<T>(:final reason) => _unavailableLabel(reason),
      HomeDashboardAvailable<T>() => 'Unavailable',
    };

String _unavailableLabel(
  HomeDashboardUnavailableReason reason,
) => switch (reason) {
  HomeDashboardUnavailableReason.notConfigured => 'Not available',
  HomeDashboardUnavailableReason.unauthenticated => 'Sign in to view this data',
  HomeDashboardUnavailableReason.permissionDenied => 'Access unavailable',
  HomeDashboardUnavailableReason.ownershipMismatch => 'Data unavailable',
  HomeDashboardUnavailableReason.invalidData => 'Data unavailable',
  HomeDashboardUnavailableReason.conflict => 'Refresh to see the latest data',
  HomeDashboardUnavailableReason.unavailable ||
  HomeDashboardUnavailableReason.unexpected => 'Temporarily unavailable',
};

String _workoutOverview(
  HomeDashboardSection<HomeDashboardWorkoutSummary> section,
) {
  final summary = _sectionValue(section);
  if (summary == null) return _sectionUnavailable(section);
  final strength = _sectionValue(summary.completedStrengthSessions);
  final cardio = _sectionValue(summary.cardio);
  if (strength == null || cardio == null) return 'Partial information';
  final count = strength + cardio.activityCount;
  return count == 0
      ? 'No activity'
      : '$count ${count == 1 ? 'activity' : 'activities'}';
}

String _calorieOverview(
  HomeDashboardSection<HomeDashboardNutritionSummary> section,
) {
  final nutrition = _sectionValue(section);
  if (nutrition == null) return _sectionUnavailable(section);
  if (nutrition.intake.entryCount == 0) return 'No meals logged';
  return '${_number(nutrition.intake.caloriesKcal)} kcal';
}

String _hydrationOverview(
  HomeDashboardSection<HomeDashboardHydrationSummary> section,
) {
  final hydration = _sectionValue(section);
  if (hydration == null) return _sectionUnavailable(section);
  return hydration.consumedMl == 0
      ? 'No water logged'
      : _water(hydration.consumedMl);
}

String _stepsOverview(HomeDashboardSection<HomeDashboardStepsSummary> section) {
  final steps = _sectionValue(section);
  if (steps == null) return _sectionUnavailable(section);
  return steps.record == null
      ? 'Not recorded'
      : '${_groupInteger(steps.record!.stepCount)} steps';
}

String _weightOverview(
  HomeDashboardSection<HomeDashboardWeightSummary> section,
) {
  final weight = _sectionValue(section);
  if (weight == null) return _sectionUnavailable(section);
  final latest = weight.latest;
  return latest == null
      ? 'Not recorded'
      : '${latest.weightKg.toStringAsFixed(2)} kg';
}

String _durationLabel(int seconds) {
  final minutes = seconds ~/ 60;
  final remainingSeconds = seconds % 60;
  if (minutes == 0) return '$remainingSeconds sec';
  if (remainingSeconds == 0) return '$minutes min';
  return '$minutes min $remainingSeconds sec';
}

String _groupInteger(int value) {
  final digits = value.toString();
  final result = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) result.write(',');
    result.write(digits[index]);
  }
  return result.toString();
}

String _water(int milliliters) => milliliters >= 1000
    ? '${(milliliters / 1000).toStringAsFixed(milliliters % 1000 == 0 ? 0 : 2)} L'
    : '$milliliters ml';

String _number(num value) {
  if (value % 1 == 0) return _groupInteger(value.toInt());
  final parts = value.toStringAsFixed(1).split('.');
  return '${_groupInteger(int.parse(parts[0]))}.${parts[1]}';
}

String _goalDelta(double rawDelta, String unit) {
  final formatted = _number(rawDelta);
  if (formatted == '0' || formatted == '0.0') {
    return '<0.1 $unit';
  }
  return '$formatted $unit';
}

String _percentage(double value) {
  if (!value.isFinite) return 'Unavailable';
  if (value >= 1000000000) return value.toStringAsPrecision(3);
  return _number(value);
}

String _goalPercentage(double value, {required bool isMet}) {
  final formatted = _percentage(value);
  if (!isMet && (formatted == '100' || formatted == '100.0')) {
    return '99.9';
  }
  return formatted;
}

String _completionLabel(HomeDailyGoalCompletion completion) {
  final pieces = <String>[];
  if (completion.evaluableGoals > 0) {
    final denominator =
        completion.hasUnavailableData || completion.awaitingDataGoals > 0
        ? '${completion.evaluableGoals} evaluable'
        : '${completion.configuredGoals} configured';
    pieces.add(
      '${completion.achievedGoals} of $denominator daily goals achieved',
    );
  } else if (completion.awaitingDataGoals > 0) {
    pieces.add(
      '${completion.awaitingDataGoals} configured ${completion.awaitingDataGoals == 1 ? 'goal awaits' : 'goals await'} today’s data',
    );
  } else if (!completion.hasUnavailableData) {
    pieces.add('No daily goals configured');
  }
  if (completion.awaitingDataGoals > 0 && completion.evaluableGoals > 0) {
    pieces.add('${completion.awaitingDataGoals} awaiting today’s data');
  }
  if (completion.hasUnavailableData) pieces.add('Some data unavailable');
  return pieces.join(' · ');
}

String _weightDifference(double currentKg, double targetKg) {
  final difference = currentKg - targetKg;
  if (difference.abs() < 0.005) return 'At your target';
  return difference > 0
      ? '${difference.abs().toStringAsFixed(2)} kg above target'
      : '${difference.abs().toStringAsFixed(2)} kg below target';
}
