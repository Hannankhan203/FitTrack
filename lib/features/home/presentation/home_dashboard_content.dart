import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_ambient_backdrop.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';

import '../../../shared/widgets/section_header.dart';
import '../../hydration/domain/hydration_goal.dart';
import '../../hydration/domain/hydration_values.dart';
import '../../nutrition/domain/daily_nutrition_summary.dart';
import '../../nutrition/domain/nutrition_goals.dart';
import '../../profile/domain/profile_values.dart';
import '../../progress/domain/goal_completion_analytics.dart';
import '../../steps/domain/daily_step_record.dart';
import '../../steps/domain/step_goal.dart';
import '../../steps/domain/step_goal_progress.dart';
import '../../steps/domain/step_metrics_estimator.dart';
import '../../steps/presentation/step_formatters.dart';
import '../../weight/presentation/weight_formatters.dart';
import '../domain/home_dashboard.dart';
import 'home_motion_widgets.dart';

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
    this.weightUnit = WeightUnit.kg,
    this.measurementUnit = MeasurementSystem.metric,
    this.stepEstimate,
    super.key,
  });

  final HomeDashboardDailySummary summary;
  final VoidCallback onOpenWorkouts;
  final VoidCallback onOpenNutrition;
  final VoidCallback onOpenHydration;
  final VoidCallback onOpenSteps;
  final VoidCallback onOpenWeight;
  final WeightUnit weightUnit;
  final MeasurementSystem measurementUnit;
  final StepMetricsEstimate? stepEstimate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = _dashboardSemantics(theme);
    return HomeEntranceHost(
      child: LayoutBuilder(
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
                        actionKey: const Key('home_overview_workouts'),
                        width: math.max(0.0, constraints.maxWidth),
                        icon: Icons.fitness_center_outlined,
                        label: 'Workouts',
                        value: _workoutOverview(summary.workouts),
                        detail: _workoutOverviewDetail(summary.workouts),
                        detailKey: const Key(
                          'home_overview_workouts_breakdown',
                        ),
                        destinationHint: 'Opens Workouts',
                        onTap: onOpenWorkouts,
                        featured: true,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          HomeEntranceItem(
                            begin: 0.00,
                            end: 0.52,
                            offsetY: 8.0,
                            child: _OverviewMetric(
                              actionKey: const Key('home_overview_calories'),
                              width: secondaryWidth,
                              icon: Icons.local_fire_department_outlined,
                              label: 'Calories',
                              value: _calorieOverview(summary.nutrition),
                              destinationHint: 'Opens Nutrition',
                              onTap: onOpenNutrition,
                            ),
                          ),
                          HomeEntranceItem(
                            begin: 0.08,
                            end: 0.60,
                            offsetY: 8.0,
                            child: _OverviewMetric(
                              actionKey: const Key('home_overview_water'),
                              width: secondaryWidth,
                              icon: Icons.water_drop_outlined,
                              label: 'Water',
                              value: _hydrationOverview(summary.hydration),
                              destinationHint: 'Opens Hydration',
                              onTap: onOpenHydration,
                            ),
                          ),
                          HomeEntranceItem(
                            begin: 0.16,
                            end: 0.68,
                            offsetY: 8.0,
                            child: Builder(
                              builder: (context) {
                                final stepsEstimateDisplay =
                                    _stepsOverviewEstimate(
                                      stepEstimate,
                                      unit: measurementUnit,
                                    );
                                return _OverviewMetric(
                                  actionKey: const Key('home_overview_steps'),
                                  width: secondaryWidth,
                                  icon: Icons.directions_walk_outlined,
                                  label: 'Steps',
                                  value: _stepsOverview(summary.steps),
                                  detail: stepsEstimateDisplay?.text,
                                  detailKey: const Key(
                                    'home_overview_steps_estimate',
                                  ),
                                  detailSemanticsValue:
                                      stepsEstimateDisplay?.semanticsValue,
                                  destinationHint: 'Opens Daily Steps',
                                  onTap: onOpenSteps,
                                );
                              },
                            ),
                          ),
                          HomeEntranceItem(
                            begin: 0.24,
                            end: 0.76,
                            offsetY: 8.0,
                            child: _OverviewMetric(
                              actionKey: const Key('home_overview_weight'),
                              width: secondaryWidth,
                              icon: Icons.monitor_weight_outlined,
                              label: 'Latest weight',
                              value: _weightOverview(
                                summary.weight,
                                weightUnit: weightUnit,
                              ),
                              destinationHint: 'Opens Weight Management',
                              onTap: onOpenWeight,
                            ),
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
            ],
          );
        },
      ),
    );
  }

  Widget _dailyGoalsCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final completion = summary.dailyGoalCompletion;
    final completionSummary = _completionSummary(completion);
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
          completionSummary.primary,
          key: const Key('home_daily_goal_completion'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (completionSummary.secondary != null) ...[
          const SizedBox(height: 2),
          Text(
            completionSummary.secondary!,
            key: const Key('home_daily_goal_unlogged'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
        if (completion.hasUnavailableData) ...[
          const SizedBox(height: 2),
          Text(
            'Some goal or activity data is unavailable. It is excluded from the completion count.',
            key: const Key('home_daily_goals_partial'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sm + 4),
        _goalGroup(
          context,
          title: 'Calories and macronutrients',
          icon: Icons.restaurant_outlined,
          children: nutritionChildren,
        ),
        const Divider(height: AppSpacing.md),
        _goalGroup(
          context,
          title: 'Hydration',
          icon: Icons.water_drop_outlined,
          children: hydrationChildren,
        ),
        const Divider(height: AppSpacing.md),
        _goalGroup(
          context,
          title: 'Steps',
          icon: Icons.directions_walk_outlined,
          children: stepsChildren,
        ),
      ],
    );
    final progress = AmbientMotionScope.maybeProgressOf(context);
    return HomeEntranceItem(
      begin: 0.30,
      end: 0.86,
      offsetY: 10.0,
      child: AppCard(
        key: const Key('home_daily_goals_card'),
        padding: progress == null ? null : EdgeInsets.zero,
        child: progress == null
            ? goalsContent
            : FitTrackAmbientBackdrop(
                key: const Key('home_daily_goals_motion_backdrop'),
                progress: progress,
                primaryStyle: FitTrackAmbientStyle.animatedGradient,
                intensity: 0.55,
                opacity: theme.brightness == Brightness.dark ? 0.24 : 0.17,
                borderRadius: BorderRadius.circular(AppRadii.card),
                padding: const EdgeInsets.all(AppSpacing.card),
                child: goalsContent,
              ),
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
                _GoalProgressRow(
                  key: const Key('home_daily_goal_steps'),
                  label: 'Steps',
                  actualText: 'Not recorded',
                  targetText: '${_groupInteger(goal.dailyTarget)} steps',
                  achievedPercent: null,
                  visualProgress: 0,
                  progressAvailable: false,
                  unavailableMessage:
                      'Progress unavailable: no steps logged today.',
                  status: 'No steps logged today',
                ),
                ?partialNotice,
              ];
            }
            final progress = StepGoalProgress.calculate(
              recordedSteps: recordedSteps,
              goal: goal.dailyTarget,
            );
            final remaining = progress.remainingSteps!;
            final isMet = progress.goalReached;
            final isOverTarget = isMet && recordedSteps > goal.dailyTarget;
            final status = isMet ? 'Met' : 'Not met';
            final statusDetail = isOverTarget
                ? '${_groupInteger(recordedSteps - goal.dailyTarget)} steps over goal'
                : isMet
                ? null
                : '${_groupInteger(remaining)} steps remaining';
            final statusSemanticsSuffix = isOverTarget
                ? 'met, ${_groupInteger(recordedSteps - goal.dailyTarget)} steps over goal'
                : isMet
                ? 'met'
                : 'not met, ${_groupInteger(remaining)} steps remaining';
            return [
              _GoalProgressRow(
                key: const Key('home_daily_goal_steps'),
                label: 'Steps',
                actualText: '${_groupInteger(recordedSteps)} steps',
                targetText: '${_groupInteger(goal.dailyTarget)} steps',
                achievedPercent: progress.achievedPercent!,
                visualProgress: progress.visualProgress,
                status: status,
                statusDetail: statusDetail,
                statusSemanticsSuffix: statusSemanticsSuffix,
                isMet: isMet,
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
        if (i != children.length - 1) const SizedBox(height: AppSpacing.xs + 2),
      ],
    ],
  );
}

/// Keeps the first-load scroll extent close to the populated dashboard while
/// repository requests complete. These are layout placeholders only; no
/// values or profile details are inferred.
class HomeDashboardLoadingContent extends StatelessWidget {
  const HomeDashboardLoadingContent({super.key});

  @override
  Widget build(BuildContext context) {
    final reducedMotion = FitTrackMotion.isReducedMotion(context);
    return Semantics(
      label: 'Loading today’s activity',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(
            value: reducedMotion ? 0.35 : null,
            semanticsLabel: 'Loading dashboard',
          ),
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
                  const _LoadingBlock(width: double.infinity, height: 72),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    key: const Key('home_loading_overview_metrics'),
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: List.generate(
                      4,
                      (_) => _LoadingBlock(width: width, height: 68),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          const _LoadingSection(title: 'Daily goals', blocks: 3),
        ],
      ),
    );
  }
}

class _LoadingBlock extends StatelessWidget {
  const _LoadingBlock({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
    ),
  );
}

class _LoadingSection extends StatelessWidget {
  const _LoadingSection({required this.title, required this.blocks});

  final String title;
  final int blocks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < blocks; i++) ...[
            SizedBox(
              height: 72,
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
                  const SizedBox(height: AppSpacing.xs + 2),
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

    final actualAndTarget = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.xs,
      runSpacing: 2,
      children: [
        Text(
          recorded ? _number(actual) : 'Not recorded',
          style: recorded
              ? AppTypography.metricCompact(theme.brightness)
              : theme.textTheme.titleSmall,
        ),
        Text(
          '/ $targetText',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );

    return Semantics(
      container: true,
      label: semantics,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surfaces.raised,
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm + 2,
            vertical: AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: 2,
                children: [
                  Text('Calories', style: theme.textTheme.titleSmall),
                  if (progressAvailable)
                    actualAndTarget
                  else
                    Text(
                      'Not available',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                ],
              ),
              if (!progressAvailable) ...[
                const SizedBox(height: 2),
                actualAndTarget,
              ],
              if (progressAvailable) ...[
                const SizedBox(height: AppSpacing.xs + 2),
                HomeGoalProgressIndicator(
                  indicatorKey: const Key('home_daily_goal_progress_calories'),
                  value: progress.visualProgress,
                  minHeight: 6,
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
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: 2,
                  children: [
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
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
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
                    if (statusDetail != null)
                      Text(
                        statusDetail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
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
      final maxColumns = effectiveWidth >= 285
          ? 3
          : effectiveWidth >= 210
          ? 2
          : 1;
      final columns = math.min(macros.length, maxColumns);
      const spacing = AppSpacing.xs + 2;
      final itemWidth =
          math.max(0.0, constraints.maxWidth - spacing * (columns - 1)) /
          columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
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
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs + 2,
          ),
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
                HomeGoalProgressIndicator(
                  indicatorKey: Key('home_daily_goal_progress_${data.keyName}'),
                  value: progress.visualProgress,
                  minHeight: 5,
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
    final surfaces = _dashboardSurfaces(theme);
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
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surfaces.raised,
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm + 2,
            vertical: AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: 2,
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
                        vertical: 2,
                      ),
                      child: Text(
                        percent == null
                            ? 'Not available'
                            : '$formattedPercent%',
                        style: theme.textTheme.labelMedium?.copyWith(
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
              const SizedBox(height: 2),
              Text(
                '$actualText of $targetText',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: AppSpacing.xs + 2),
              if (progressAvailable)
                HomeGoalProgressIndicator(
                  indicatorKey: Key(
                    'home_daily_goal_progress_${label.toLowerCase().replaceAll(' ', '_')}',
                  ),
                  value: visualProgress,
                  minHeight: 6,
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
                      : _goalPercentage(
                          visualProgress * 100,
                          isMet: isAchieved,
                        ),
                )
              else
                Text(
                  unavailableMessage,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: 2,
                children: [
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
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      status,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isAchieved
                            ? semantic.success
                            : colors.onSurfaceVariant,
                        fontWeight: isAchieved
                            ? FontWeight.w600
                            : FontWeight.w400,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  if (statusDetail != null)
                    Text(
                      statusDetail!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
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
    this.detail,
    this.detailKey,
    this.detailSemanticsValue,
    this.actionKey,
    this.destinationHint,
    this.onTap,
    this.featured = false,
  });

  final double width;
  final IconData icon;
  final String label;
  final String value;
  final String? detail;
  final Key? detailKey;
  final String? detailSemanticsValue;
  final Key? actionKey;
  final String? destinationHint;
  final VoidCallback? onTap;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brand = context.brandColors;
    final isDark = theme.brightness == Brightness.dark;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final stackSecondaryHeader = textScale >= 1.5;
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
    final borderRadius = BorderRadius.circular(
      featured ? AppRadii.hero : AppRadii.control,
    );
    final splashColor = featured
        ? brand.electricLime.withValues(alpha: 0.14)
        : foreground.withValues(alpha: 0.08);
    final highlightColor = featured
        ? brand.electricLime.withValues(alpha: 0.08)
        : foreground.withValues(alpha: 0.05);

    final Widget metricBody;
    if (featured) {
      metricBody = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: detail == null ? AppSpacing.sm + 4 : AppSpacing.sm + 2,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox.square(
                dimension: AppSizes.compactIconWell,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: iconWellColor,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                  ),
                  child: Icon(
                    icon,
                    size: AppIconSizes.standard,
                    color: iconColor,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: foreground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: AppTypography.metricMedium(theme.brightness)
                          .copyWith(color: foreground),
                    ),
                    if (detail != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        detail!,
                        key: detailKey,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: foreground.withValues(alpha: 0.86),
                          height: 1.3,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: AppSpacing.sm),
                Icon(
                  Icons.chevron_right_rounded,
                  size: AppIconSizes.standard,
                  color: brand.electricLime.withValues(alpha: 0.9),
                ),
              ],
            ],
          ),
        ),
      );
    } else {
      final iconWell = SizedBox.square(
        dimension: 28,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: iconWellColor,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Icon(icon, size: AppIconSizes.small, color: iconColor),
        ),
      );
      final chevron = onTap == null
          ? null
          : Icon(
              Icons.chevron_right_rounded,
              size: AppIconSizes.small,
              color: foreground.withValues(alpha: 0.68),
            );
      metricBody = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm + 2,
            vertical: AppSpacing.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (stackSecondaryHeader) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    iconWell,
                    if (chevron != null) ...[const Spacer(), chevron],
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: foreground,
                  ),
                ),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    iconWell,
                    const SizedBox(width: AppSpacing.xs + 2),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: foreground,
                        ),
                      ),
                    ),
                    if (chevron != null) ...[const SizedBox(width: 2), chevron],
                  ],
                ),
              const SizedBox(height: AppSpacing.xs + 2),
              Text(
                value,
                style: AppTypography.metricCompact(theme.brightness)
                    .copyWith(color: foreground),
              ),
              if (detail != null) ...[
                const SizedBox(height: 2),
                Text(
                  detail!,
                  key: detailKey,
                  softWrap: true,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground.withValues(alpha: 0.78),
                    height: 1.25,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final interactiveBody = Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: actionKey,
        borderRadius: borderRadius,
        splashColor: splashColor,
        highlightColor: highlightColor,
        onTap: onTap,
        child: metricBody,
      ),
    );

    return Semantics(
      container: true,
      button: onTap != null,
      label: '$label: $value',
      value: detailSemanticsValue ?? detail,
      hint: onTap != null ? destinationHint : null,
      onTap: onTap,
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: borderRadius,
              border: featured
                  ? Border.all(
                      color: isDark
                          ? brand.electricLime.withValues(alpha: 0.35)
                          : colors.outlineVariant.withValues(alpha: 0.25),
                    )
                  : null,
            ),
            child: ClipRRect(
              borderRadius: borderRadius,
              child: featured
                  ? Stack(
                      children: [
                        PositionedDirectional(
                          top: -8,
                          bottom: -8,
                          end: AppSpacing.xs,
                          width: 104,
                          child: IgnorePointer(
                            child: ExcludeSemantics(
                              child: AmbientMotionHost(
                                key: const Key(
                                  'home_featured_workout_rings_motion_host',
                                ),
                                duration: FitTrackMotion.ambientPulse,
                                builder: (context, sharedProgress) =>
                                    FitTrackHeartRateRings(
                                      key: const Key(
                                        'home_featured_workout_rings',
                                      ),
                                      progress: sharedProgress,
                                      color: brand.electricLime,
                                      ringCount: 3,
                                      maxRadius: 40,
                                      intensity: 0.62,
                                      opacity: 0.24,
                                      strokeWidth: 1.5,
                                      showCenterAccent: true,
                                      alignment: Alignment.center,
                                      size: Size.zero,
                                      isolateRepaint: false,
                                    ),
                              ),
                            ),
                          ),
                        ),
                        interactiveBody,
                      ],
                    )
                  : interactiveBody,
            ),
          ),
        ),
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

String? _workoutOverviewDetail(
  HomeDashboardSection<HomeDashboardWorkoutSummary> section,
) {
  final summary = _sectionValue(section);
  if (summary == null) return null;
  final strength = _sectionValue(summary.completedStrengthSessions);
  final exercises = _sectionValue(summary.completedStrengthExercises);
  final cardio = _sectionValue(summary.cardio);
  if (strength == null && exercises == null && cardio == null) return null;
  final cardioCount = cardio?.activityCount;
  if (strength == 0 && exercises == 0 && cardioCount == 0) return null;

  final parts = <String>[];
  if (strength == null) {
    parts.add('Workouts unavailable');
  } else if (strength > 0 || (exercises != null && exercises > 0)) {
    parts.add('$strength ${strength == 1 ? 'workout' : 'workouts'}');
  }

  if (exercises == null) {
    if (strength != null) {
      parts.add('Exercises unavailable');
    }
  } else if (strength == null || strength > 0 || exercises > 0) {
    parts.add('$exercises ${exercises == 1 ? 'exercise' : 'exercises'}');
  }

  if (cardioCount == null) {
    parts.add('Cardio unavailable');
  } else if (cardioCount > 0) {
    parts.add('$cardioCount cardio');
  }

  return parts.isEmpty ? null : parts.join(' · ');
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

({String text, String semanticsValue})? _stepsOverviewEstimate(
  StepMetricsEstimate? estimate, {
  required MeasurementSystem unit,
}) {
  if (estimate == null) return null;
  final distance = estimate.distance;
  if (distance is! StepDistanceAvailable) return null;
  final distanceText = formatWalkingDistanceResult(distance, unit: unit);
  final strideSuffix = distance.usedAverageStrideFallback
      ? ' using average stride'
      : '';
  final calories = estimate.activeCalories;
  if (calories is StepActiveCaloriesAvailable) {
    final caloriesText = formatActiveCaloriesResult(calories);
    return (
      text: 'Est. $distanceText · ~$caloriesText',
      semanticsValue:
          'Estimated walking distance $distanceText$strideSuffix, estimated active calories $caloriesText',
    );
  }
  return (
    text: 'Est. $distanceText',
    semanticsValue:
        'Estimated walking distance $distanceText$strideSuffix; add weight to estimate active calories',
  );
}

String _weightOverview(
  HomeDashboardSection<HomeDashboardWeightSummary> section, {
  WeightUnit weightUnit = WeightUnit.kg,
}) {
  final weight = _sectionValue(section);
  if (weight == null) return _sectionUnavailable(section);
  final latest = weight.latest;
  if (latest == null) return 'Not recorded';
  final converted = weightValueInUnit(latest.weightKg, weightUnit);
  return '${converted.toStringAsFixed(2)} ${weightUnitSuffix(weightUnit)}';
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

({String primary, String? secondary}) _completionSummary(
  HomeDailyGoalCompletion completion,
) {
  if (completion.configuredGoals == 0) {
    return (
      primary: completion.hasUnavailableData
          ? 'Daily goal summary unavailable'
          : 'No daily goals set',
      secondary: null,
    );
  }
  final goalNoun = completion.configuredGoals == 1 ? 'goal' : 'goals';
  final scope = completion.hasUnavailableData ? 'loaded daily' : 'daily';
  final primary =
      '${completion.achievedGoals} of ${completion.configuredGoals} $scope $goalNoun met';
  final secondary = completion.awaitingDataGoals > 0
      ? '${completion.awaitingDataGoals} '
            '${completion.awaitingDataGoals == 1 ? 'goal hasn’t' : 'goals haven’t'} '
            'been logged today.'
      : null;
  return (primary: primary, secondary: secondary);
}
