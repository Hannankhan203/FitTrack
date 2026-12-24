import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../home/domain/home_dashboard.dart';
import '../domain/weekly_progress_analytics.dart';

class WeeklyProgressSection extends StatelessWidget {
  const WeeklyProgressSection({
    required this.analytics,
    required this.selectedDate,
    required this.currentWeekStart,
    required this.loading,
    required this.error,
    required this.onPrevious,
    required this.onNext,
    required this.onRetry,
    this.visible = true,
    super.key,
  });

  final WeeklyProgressAnalytics? analytics;
  final DateTime selectedDate;
  final DateTime currentWeekStart;
  final bool loading;
  final String? error;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onRetry;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final isDark = theme.brightness == Brightness.dark;
    final data = analytics;
    final comparisonSummary = data?.previous;
    final comparisonDayCount = data?.comparisonDayCount ?? 0;
    final comparisonThrough =
        comparisonSummary == null || comparisonDayCount == 0
        ? null
        : _addCalendarDays(comparisonSummary.from, comparisonDayCount - 1);
    final bounds = WeeklyProgressAnalytics.bounds(selectedDate);
    final selectedWeekDate = _calendarDate(bounds.from);
    final currentWeekDate = _calendarDate(currentWeekStart);
    final canNext = selectedWeekDate.isBefore(currentWeekDate);
    final isCurrentWeekClipped = bounds.through.isBefore(
      _addCalendarDays(bounds.from, 6),
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AmbientMotionHost(
            key: const Key('weekly_progress_header_motion_host'),
            visible: visible,
            duration: FitTrackMotion.ambientDrift,
            isolateRepaint: false,
            builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
              key: const Key('weekly_progress_header_motion_backdrop'),
              progress: sharedProgress,
              primaryStyle: FitTrackAmbientStyle.animatedGradient,
              accentColor: colors.primary,
              intensity: 0.36,
              opacity: isDark ? 0.13 : 0.08,
              borderRadius: BorderRadius.circular(AppRadii.control),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              visible: visible,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      Semantics(
                        container: true,
                        header: true,
                        label: 'Weekly progress',
                        child: ExcludeSemantics(
                          child: Text(
                            'Weekly progress',
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                      ),
                      if (isCurrentWeekClipped)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: surfaces?.raised ?? colors.surfaceContainer,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                              vertical: AppSpacing.xs,
                            ),
                            child: Text(
                              'Current week · through today',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Previous week',
                        constraints: const BoxConstraints(
                          minWidth: AppSizes.minimumTapTarget,
                          minHeight: AppSizes.minimumTapTarget,
                        ),
                        onPressed: onPrevious,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            '${_localizedDate(context, bounds.from)} – ${_localizedDate(context, bounds.through)}',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next week',
                        constraints: const BoxConstraints(
                          minWidth: AppSizes.minimumTapTarget,
                          minHeight: AppSizes.minimumTapTarget,
                        ),
                        onPressed: canNext ? onNext : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (data == null && loading) ...[
            const SizedBox(height: AppSpacing.xs),
            Semantics(
              liveRegion: true,
              child: LinearProgressIndicator(
                key: Key('weekly_progress_loading'),
                semanticsLabel: 'Loading weekly progress',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            const _WeeklyLoadingPlaceholder(),
          ] else if (data == null && error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _WeeklyErrorBanner(message: error!, onRetry: onRetry),
          ] else if (data == null) ...[
            const SizedBox(height: AppSpacing.sm),
            _WeeklyEmptyNotice(
              icon: Icons.calendar_today_outlined,
              message: 'No weekly data is available yet.',
            ),
          ] else ...[
            if (loading) ...[
              const SizedBox(height: AppSpacing.xs),
              const LinearProgressIndicator(
                semanticsLabel: 'Refreshing weekly progress',
              ),
            ],
            if (data.current.partial) ...[
              const SizedBox(height: AppSpacing.sm),
              const _PartialNoticeBanner(
                key: Key('weekly_progress_partial'),
                message: 'Some weekly sources are partial. Comparisons are withheld for incomplete sources.',
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            _TrainingGroup(analytics: data),
            const _GroupDivider(),
            _NutritionGroup(analytics: data),
            const _GroupDivider(),
            _DailyActivityGroup(analytics: data),
            const _GroupDivider(),
            _WeightGroup(analytics: data),
            const SizedBox(height: AppSpacing.lg),
            DecoratedBox(
              decoration: BoxDecoration(
                color: surfaces?.raised ?? colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      comparisonSummary == null || comparisonThrough == null
                          ? 'Previous-week comparison period is unavailable.'
                          : 'Comparison period (same weekdays): '
                                '${_localizedDate(context, comparisonSummary.from)} – '
                                '${_localizedDate(context, comparisonThrough)}.',
                      key: const Key('weekly_comparison_context'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Comparisons use the same weekdays from the preceding week. '
                      'Nutrition history uses saved meal snapshots; historical goal values are not available.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GroupDivider extends StatelessWidget {
  const _GroupDivider();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
    child: Divider(
      height: 1,
      thickness: 1,
      color: Theme.of(context).colorScheme.outlineVariant
          .withValues(alpha: 0.55),
    ),
  );
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.title,
    required this.icon,
    required this.accentColor,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final Color accentColor;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ExcludeSemantics(
          child: Container(
            width: AppSpacing.xl,
            height: AppSpacing.xl,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppRadii.compact),
            ),
            child: Icon(icon, size: AppIconSizes.standard, color: accentColor),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            label: title,
            child: ExcludeSemantics(
              child: Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              trailing!,
              textAlign: TextAlign.end,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _TrainingGroup extends StatelessWidget {
  const _TrainingGroup({required this.analytics});

  final WeeklyProgressAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final accent = _accentColor(context, AppIconRole.workout);
    final summary = analytics.current;

    final strengthWorkouts = analytics.metric(
      WeeklyProgressMetricKind.strengthWorkouts,
    );
    final cardioSessions = analytics.metric(
      WeeklyProgressMetricKind.cardioSessions,
    );
    final strengthDuration = analytics.metric(
      WeeklyProgressMetricKind.strengthDuration,
    );
    final cardioDuration = analytics.metric(
      WeeklyProgressMetricKind.cardioDuration,
    );
    final cardioDistance = analytics.metric(
      WeeklyProgressMetricKind.cardioDistance,
    );

    final bothSourcesAvailable =
        summary.workoutsAvailable && summary.cardioAvailable;
    final totalDurationSeconds = summary.workoutDurationSeconds;
    final activeDays = summary.activeDays;
    final activeDaysDisplay = !bothSourcesAvailable && activeDays == null
        ? _StatDisplay.unavailable()
        : activeDays == null
        ? _StatDisplay.missing(
            partial: summary.workoutsPartial || summary.cardioPartial,
          )
        : _StatDisplay.value(
            '${_groupInteger(activeDays)} / ${summary.days.length} days',
          );

    final totalDurationDisplay = totalDurationSeconds == null
        ? (!bothSourcesAvailable
              ? _StatDisplay.unavailable()
              : _StatDisplay.missing(
                  partial: summary.workoutsPartial || summary.cardioPartial,
                ))
        : _StatDisplay.value(_formatDurationSeconds(totalDurationSeconds));
    final totalDurationSupport =
        totalDurationSeconds != null &&
            (summary.workoutsPartial || summary.cardioPartial)
        ? 'Partial combined duration'
        : (!bothSourcesAvailable && totalDurationSeconds != null)
        ? 'One workout source unavailable'
        : 'Strength + cardio';

    final workoutSeries = _buildWorkoutSeries(summary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeader(
          title: 'Training',
          icon: Icons.fitness_center_outlined,
          accentColor: accent,
        ),
        const SizedBox(height: AppSpacing.md),
        _ResponsiveColumns(
          minColumnWidth: 160,
          maxColumns: 2,
          children: [
            _StatBlock(
              label: 'Active days',
              display: activeDaysDisplay,
              prominent: true,
              supportingText: bothSourcesAvailable
                  ? 'Days with strength or cardio'
                  : 'Limited by unavailable source',
            ),
            _StatBlock(
              label: 'Total duration',
              display: totalDurationDisplay,
              prominent: true,
              supportingText: totalDurationSupport,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _ResponsiveColumns(
          minColumnWidth: 145,
          maxColumns: 2,
          children: [
            _StatBlock(
              label: 'Strength workouts',
              display: _countDisplay(strengthWorkouts, 'workout', 'workouts'),
              supportingText: _comparisonText(
                strengthWorkouts,
                'workout',
                pluralUnit: 'workouts',
                integer: true,
              ),
              partial: strengthWorkouts.partial,
            ),
            _StatBlock(
              label: 'Cardio sessions',
              display: _countDisplay(cardioSessions, 'session', 'sessions'),
              supportingText: _comparisonText(
                cardioSessions,
                'session',
                pluralUnit: 'sessions',
                integer: true,
              ),
              partial: cardioSessions.partial,
            ),
            _StatBlock(
              label: 'Strength duration',
              display: _durationDisplay(strengthDuration),
              supportingText: _durationComparisonText(strengthDuration),
              partial: strengthDuration.partial,
            ),
            _StatBlock(
              label: 'Cardio duration',
              display: _durationDisplay(cardioDuration),
              supportingText: _durationComparisonText(cardioDuration),
              partial: cardioDuration.partial,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Builder(
          builder: (context) {
            final distanceComparison = _comparisonText(cardioDistance, 'km');
            final distanceDetailParts = <String>[
              if (cardioDistance.currentRecordedDays > 0)
                '${_groupInteger(cardioDistance.currentRecordedDays)} distance ${cardioDistance.currentRecordedDays == 1 ? 'day' : 'days'}',
              ?distanceComparison,
            ];
            return _InlineSupportingRow(
              icon: Icons.route_outlined,
              label: 'Cardio distance',
              display: _distanceDisplay(cardioDistance),
              detail: distanceDetailParts.isEmpty
                  ? null
                  : distanceDetailParts.join(' · '),
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        _WeeklyMiniBars(
          title: 'Daily activity sessions',
          unitLabel: workoutSeries.unitLabel,
          seriesColor: accent,
          startDate: summary.from,
          periodEndDate: summary.through,
          values: workoutSeries.values,
          missingLabel: workoutSeries.missingLabel,
          partialNotice: workoutSeries.partialNotice,
        ),
      ],
    );
  }
}

class _NutritionGroup extends StatelessWidget {
  const _NutritionGroup({required this.analytics});

  final WeeklyProgressAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final accent = _accentColor(context, AppIconRole.nutrition);
    final summary = analytics.current;

    final calories = analytics.metric(WeeklyProgressMetricKind.calories);
    final protein = analytics.metric(WeeklyProgressMetricKind.protein);
    final carbs = analytics.metric(WeeklyProgressMetricKind.carbohydrates);
    final fat = analytics.metric(WeeklyProgressMetricKind.fat);

    final recordedDays = summary.nutritionRecordedDays;
    final coverageText = !summary.nutritionAvailable
        ? 'Unavailable'
        : '$recordedDays nutrition ${recordedDays == 1 ? 'day' : 'days'} recorded${summary.nutritionPartial ? ' · partial' : ''}';

    final caloriesAvg = _averagePerRecordedDay(calories);
    final caloriesDisplay = !calories.available
        ? _StatDisplay.unavailable()
        : caloriesAvg == null
        ? _StatDisplay.missing(partial: calories.partial)
        : _StatDisplay.value(
            '${_groupInteger(caloriesAvg.round())} kcal / day',
          );

    final macroTotalsAvailable =
        summary.nutritionAvailable &&
        !summary.nutritionPartial &&
        summary.proteinG != null &&
        summary.carbohydratesG != null &&
        summary.fatG != null;
    final macroCaloriesTotal = macroTotalsAvailable
        ? (summary.proteinG! * 4) +
              (summary.carbohydratesG! * 4) +
              (summary.fatG! * 9)
        : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeader(
          title: 'Nutrition',
          icon: Icons.restaurant_outlined,
          accentColor: accent,
          trailing: coverageText,
        ),
        const SizedBox(height: AppSpacing.md),
        _StatBlock(
          label: 'Average daily calories',
          display: caloriesDisplay,
          prominent: true,
          supportingText: () {
            final comparison = _comparisonText(calories, 'kcal', integer: true);
            if (calories.currentTotal == null) return comparison;
            return [
              'Total ${_groupInteger(calories.currentTotal!.round())} kcal',
              ?comparison,
            ].join(' · ');
          }(),
          partial: calories.partial,
        ),
        const SizedBox(height: AppSpacing.sm),
        _ResponsiveColumns(
          minColumnWidth: 140,
          maxColumns: 3,
          children: [
            _macroTile('Protein', protein),
            _macroTile('Carbohydrates', carbs),
            _macroTile('Fat', fat),
          ],
        ),
        if (macroTotalsAvailable && macroCaloriesTotal > 0) ...[
          const SizedBox(height: AppSpacing.sm),
          _MacroSplitBar(
            proteinKcal: summary.proteinG! * 4,
            carbsKcal: summary.carbohydratesG! * 4,
            fatKcal: summary.fatG! * 9,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        _WeeklyMiniBars(
          title: 'Daily calories',
          unitLabel: 'kcal',
          seriesColor: accent,
          startDate: summary.from,
          periodEndDate: summary.through,
          values: summary.days
              .map((day) => day.consumedCaloriesKcal?.round())
              .toList(),
          missingLabel: summary.nutritionAvailable
              ? (summary.nutritionPartial
                    ? 'not fully loaded'
                    : 'no meals recorded')
              : 'unavailable',
          partialNotice: summary.nutritionAvailable && summary.nutritionPartial
              ? 'Nutrition data is partial for this week.'
              : null,
        ),
      ],
    );
  }

  Widget _macroTile(String label, WeeklyProgressMetric metric) {
    final avg = _averagePerRecordedDay(metric);
    final display = !metric.available
        ? _StatDisplay.unavailable()
        : avg == null
        ? _StatDisplay.missing(partial: metric.partial)
        : _StatDisplay.value('${_formatDecimal(avg)} g/day');
    final comparison = _comparisonText(metric, 'g');
    final support = metric.currentTotal == null
        ? comparison
        : [
            'Total ${_formatDecimal(metric.currentTotal!.toDouble())} g',
            ?comparison,
          ].join(' · ');
    return _StatBlock(
      label: label,
      display: display,
      supportingText: support,
      partial: metric.partial,
    );
  }
}

class _DailyActivityGroup extends StatelessWidget {
  const _DailyActivityGroup({required this.analytics});

  final WeeklyProgressAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final stepsAccent = _accentColor(context, AppIconRole.progress);
    final hydrationAccent = _accentColor(context, AppIconRole.activity);
    final summary = analytics.current;

    final steps = analytics.metric(WeeklyProgressMetricKind.steps);
    final hydration = analytics.metric(WeeklyProgressMetricKind.hydration);

    final stepsAvg = _averagePerRecordedDay(steps);
    final hydrationAvg = _averagePerRecordedDay(hydration);

    final stepsDisplay = !steps.available
        ? _StatDisplay.unavailable()
        : steps.currentTotal == null
        ? _StatDisplay.missing(partial: steps.partial)
        : _StatDisplay.value(
            '${_groupInteger(steps.currentTotal!.round())} steps',
          );
    final hydrationDisplay = !hydration.available
        ? _StatDisplay.unavailable()
        : hydration.currentTotal == null
        ? _StatDisplay.missing(partial: hydration.partial)
        : _StatDisplay.value(_water(hydration.currentTotal!.round()));

    final stepsGoalLabel =
        summary.stepsGoalAvailable && summary.stepsGoal != null
        ? 'Goal hit: ${summary.stepsGoalAchievedDays}/${summary.stepsGoalEvaluableDays} days'
        : null;
    final hydrationGoalLabel =
        summary.hydrationGoalAvailable && summary.hydrationGoalMl != null
        ? 'Goal hit: ${summary.hydrationGoalAchievedDays}/${summary.hydrationGoalEvaluableDays} days'
        : null;

    final bestStepsLabel =
        summary.bestSteps != null && summary.bestStepsDay != null
        ? 'Best: ${_groupInteger(summary.bestSteps!)} steps (${_localizedShortDate(context, summary.bestStepsDay!)})'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeader(
          title: 'Daily activity',
          icon: Icons.directions_walk_outlined,
          accentColor: hydrationAccent,
        ),
        const SizedBox(height: AppSpacing.md),
        _ResponsiveColumns(
          minColumnWidth: 250,
          maxColumns: 2,
          children: [
            _ActivityPanel(
              title: 'Steps',
              icon: Icons.directions_walk_rounded,
              accentColor: stepsAccent,
              surfaceColor: surfaces?.raised ?? colors.surfaceContainer,
              display: stepsDisplay,
              averageText: stepsAvg == null
                  ? null
                  : 'Avg ${_groupInteger(stepsAvg.round())} / recorded day',
              coverageText: !summary.stepsAvailable
                  ? null
                  : '${summary.stepsRecordedDays} step ${summary.stepsRecordedDays == 1 ? 'day' : 'days'} recorded',
              comparisonText: _comparisonText(
                steps,
                'step',
                pluralUnit: 'steps',
                integer: true,
              ),
              goalText: stepsGoalLabel,
              bestText: bestStepsLabel,
              partial: steps.partial,
              bars: _WeeklyMiniBars(
                title: 'Daily steps',
                unitLabel: 'steps',
                seriesColor: stepsAccent,
                startDate: summary.from,
                periodEndDate: summary.through,
                values: summary.days.map((day) => day.steps).toList(),
                missingLabel: summary.stepsAvailable
                    ? (summary.stepsPartial
                          ? 'not fully loaded'
                          : 'not recorded')
                    : 'unavailable',
                partialNotice: summary.stepsAvailable && summary.stepsPartial
                    ? 'Steps data is partial for this week.'
                    : null,
              ),
            ),
            _ActivityPanel(
              title: 'Hydration',
              icon: Icons.water_drop_outlined,
              accentColor: hydrationAccent,
              surfaceColor: surfaces?.raised ?? colors.surfaceContainer,
              display: hydrationDisplay,
              averageText: hydrationAvg == null
                  ? null
                  : 'Avg ${_water(hydrationAvg.round())} / recorded day',
              coverageText: !summary.hydrationAvailable
                  ? null
                  : '${summary.hydrationRecordedDays} water ${summary.hydrationRecordedDays == 1 ? 'day' : 'days'} recorded',
              comparisonText: _hydrationComparisonText(hydration),
              goalText: hydrationGoalLabel,
              bestText: null,
              partial: hydration.partial,
              bars: _WeeklyMiniBars(
                title: 'Daily hydration',
                unitLabel: 'ml',
                seriesColor: hydrationAccent,
                startDate: summary.from,
                periodEndDate: summary.through,
                values: summary.days.map((day) => day.hydrationMl).toList(),
                missingLabel: summary.hydrationAvailable
                    ? (summary.hydrationPartial
                          ? 'not fully loaded'
                          : 'not recorded')
                    : 'unavailable',
                partialNotice:
                    summary.hydrationAvailable && summary.hydrationPartial
                    ? 'Hydration data is partial for this week.'
                    : null,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ActivityPanel extends StatelessWidget {
  const _ActivityPanel({
    required this.title,
    required this.icon,
    required this.accentColor,
    required this.surfaceColor,
    required this.display,
    required this.averageText,
    required this.coverageText,
    required this.comparisonText,
    required this.goalText,
    required this.bestText,
    required this.partial,
    required this.bars,
  });

  final String title;
  final IconData icon;
  final Color accentColor;
  final Color surfaceColor;
  final _StatDisplay display;
  final String? averageText;
  final String? coverageText;
  final String? comparisonText;
  final String? goalText;
  final String? bestText;
  final bool partial;
  final Widget bars;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticLabel = [
      title,
      display.text,
      ?averageText,
      ?coverageText,
      ?goalText,
      ?bestText,
      ?comparisonText,
      if (partial) 'Partial subtotal',
    ].join(', ');

    return DecoratedBox(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              label: semanticLabel,
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          icon,
                          size: AppIconSizes.standard,
                          color: accentColor,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(title, style: theme.textTheme.labelLarge),
                        ),
                        if (goalText != null)
                          Flexible(
                            child: Text(
                              goalText!,
                              textAlign: TextAlign.end,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: accentColor,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    _ValueText(display: display, prominent: true),
                    if (averageText != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        averageText!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ],
                    if (coverageText != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        coverageText!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (bestText != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        bestText!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (comparisonText != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        comparisonText!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (partial) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Partial subtotal',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color:
                              theme
                                  .extension<AppSemanticColors>()
                                  ?.onWarningContainer ??
                              colors.onTertiaryContainer,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            bars,
          ],
        ),
      ),
    );
  }
}

class _WeightGroup extends StatelessWidget {
  const _WeightGroup({required this.analytics});

  final WeeklyProgressAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final accent = _accentColor(context, AppIconRole.progress);
    final summary = analytics.current;

    final count = summary.weightMeasurements;
    final trailingCount = !summary.weightAvailable
        ? 'Unavailable'
        : count == null
        ? 'Not recorded'
        : count == 0
        ? '0 weigh-ins'
        : '${_groupInteger(count)} ${count == 1 ? 'weigh-in' : 'weigh-ins'}';

    final first = summary.firstWeightKg;
    final latest = summary.latestWeightKg;
    final minKg = summary.minimumWeightKg;
    final maxKg = summary.maximumWeightKg;
    final netChange = summary.netWeightChangeKg;

    final progressionDisplay = !summary.weightAvailable
        ? _StatDisplay.unavailable()
        : (count == null || count == 0 || first == null || latest == null)
        ? _StatDisplay.missing(
            partial: summary.weightPartial,
            emptyLabel: 'No weight measurements recorded this week',
          )
        : _StatDisplay.value(
            count == 1
                ? '${latest.toStringAsFixed(1)} kg'
                : '${first.toStringAsFixed(1)} kg → ${latest.toStringAsFixed(1)} kg',
          );

    final netChangeLabel = (count != null && count >= 2 && netChange != null)
        ? (netChange.abs() < 0.05
              ? 'Change: 0 kg'
              : 'Change: ${netChange > 0 ? '+' : '-'}${netChange.abs().toStringAsFixed(1)} kg')
        : null;

    final rangeLabel = (minKg != null && maxKg != null)
        ? ((maxKg - minKg).abs() < 0.05
              ? 'Range: ${minKg.toStringAsFixed(1)} kg'
              : 'Range: ${minKg.toStringAsFixed(1)}–${maxKg.toStringAsFixed(1)} kg')
        : null;

    final semanticLabel = [
      'Weight',
      trailingCount,
      progressionDisplay.text,
      ?netChangeLabel,
      ?rangeLabel,
    ].join(', ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeader(
          title: 'Weight',
          icon: Icons.monitor_weight_outlined,
          accentColor: accent,
          trailing: trailingCount,
        ),
        const SizedBox(height: AppSpacing.md),
        DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces?.raised ?? colors.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  container: true,
                  label: semanticLabel,
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _ValueText(
                              display: progressionDisplay,
                              prominent: true,
                            ),
                            if (netChangeLabel != null)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.pill,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.sm,
                                    vertical: AppSpacing.xs / 2,
                                  ),
                                  child: Text(
                                    netChangeLabel,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSurface,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (rangeLabel != null) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            rangeLabel,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                _WeeklyWeightPointStrip(
                  startDate: summary.from,
                  periodEndDate: summary.through,
                  values: summary.days
                      .map((day) => day.latestWeightKg)
                      .toList(),
                  available: summary.weightAvailable,
                  partial: summary.weightPartial,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _WeeklyMiniBars extends StatelessWidget {
  const _WeeklyMiniBars({
    required this.title,
    required this.unitLabel,
    required this.seriesColor,
    required this.startDate,
    required this.periodEndDate,
    required this.values,
    required this.missingLabel,
    this.partialNotice,
  });

  final String title;
  final String unitLabel;
  final Color seriesColor;
  final DateTime startDate;
  final DateTime periodEndDate;
  final List<num?> values;
  final String missingLabel;
  final String? partialNotice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final maxValue = values.whereType<num>().fold<num>(
      0,
      (max, value) => value > max ? value : max,
    );
    final hasAnyRecorded = values.any((value) => value != null);
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 2.0)
        .toDouble();
    final barTrackHeight = 40.0 * textScale;

    final semanticParts = <String>[
      title,
      ?partialNotice,
      for (var i = 0; i < values.length; i++)
        '${_fullWeekday(_addCalendarDays(_calendarDate(startDate), i).weekday - 1)}: '
            '${values[i] == null ? missingLabel : '${_exactChartValue(values[i]!)} $unitLabel'}',
    ];

    return Semantics(
      container: true,
      label: semanticParts.join(', '),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  unitLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (partialNotice != null) ...[
              const SizedBox(height: 2),
              Text(
                partialNotice!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color:
                      theme
                          .extension<AppSemanticColors>()
                          ?.onWarningContainer ??
                      colors.onTertiaryContainer,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xs),
            if (!hasAnyRecorded)
              Text(
                _emptyChartMessage(missingLabel),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < values.length; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: _MiniBarDayCell(
                          date: _addCalendarDays(_calendarDate(startDate), i),
                          value: values[i],
                          maxValue: maxValue,
                          barTrackHeight: barTrackHeight,
                          isPeriodEnd: _isSameDay(
                            _addCalendarDays(_calendarDate(startDate), i),
                            periodEndDate,
                          ),
                          seriesColor: seriesColor,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _MiniBarDayCell extends StatelessWidget {
  const _MiniBarDayCell({
    required this.date,
    required this.value,
    required this.maxValue,
    required this.barTrackHeight,
    required this.isPeriodEnd,
    required this.seriesColor,
  });

  final DateTime date;
  final num? value;
  final num maxValue;
  final double barTrackHeight;
  final bool isPeriodEnd;
  final Color seriesColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final barHeight = value == null
        ? 0.0
        : maxValue == 0
        ? 3.0
        : (value! / maxValue * barTrackHeight)
              .clamp(3.0, barTrackHeight)
              .toDouble();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: barTrackHeight,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: value == null
                ? Container(
                    width: 10,
                    height: 2,
                    decoration: BoxDecoration(
                      color: colors.outline.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                  )
                : Container(
                    width: 14,
                    height: barHeight,
                    decoration: BoxDecoration(
                      color: seriesColor,
                      borderRadius: BorderRadius.circular(AppRadii.compact),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _weekdayShort(date.weekday - 1),
            maxLines: 1,
            softWrap: false,
            style: theme.textTheme.labelSmall?.copyWith(
              color: isPeriodEnd ? colors.primary : colors.onSurfaceVariant,
              fontWeight: isPeriodEnd ? FontWeight.w700 : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _WeeklyWeightPointStrip extends StatelessWidget {
  const _WeeklyWeightPointStrip({
    required this.startDate,
    required this.periodEndDate,
    required this.values,
    required this.available,
    required this.partial,
  });

  final DateTime startDate;
  final DateTime periodEndDate;
  final List<double?> values;
  final bool available;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final recorded = values.whereType<double>().toList();

    final semanticParts = <String>[
      'Daily recorded weight',
      if (!available) 'unavailable',
      if (partial) 'partial data',
      for (var i = 0; i < values.length; i++)
        '${_fullWeekday(_addCalendarDays(_calendarDate(startDate), i).weekday - 1)}: '
            '${values[i] == null ? (available ? 'not measured' : 'unavailable') : '${values[i]!.toStringAsFixed(1)} kg'}',
    ];

    if (recorded.isEmpty) {
      return Semantics(
        container: true,
        label: semanticParts.join(', '),
        child: ExcludeSemantics(
          child: Text(
            !available
                ? 'Daily weight values are unavailable.'
                : partial
                ? 'Daily weight values are not fully available.'
                : 'No daily weight points recorded this week.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final minVal = recorded.reduce(math.min);
    final maxVal = recorded.reduce(math.max);
    final span = maxVal - minVal;
    const plotHeight = 44.0;

    return Semantics(
      container: true,
      label: semanticParts.join(', '),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Daily recorded points (gaps are not interpolated)',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                for (var i = 0; i < values.length; i++)
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: plotHeight,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final value = values[i];
                              if (value == null) {
                                return Center(
                                  child: Container(
                                    width: 8,
                                    height: 2,
                                    decoration: BoxDecoration(
                                      color: colors.outline.withValues(
                                        alpha: 0.72,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        AppRadii.pill,
                                      ),
                                    ),
                                  ),
                                );
                              }
                              final normalized = span == 0
                                  ? 0.5
                                  : (value - minVal) / span;
                              const dotSize = 10.0;
                              final availableH = math.max(
                                0.0,
                                constraints.maxHeight - dotSize,
                              );
                              final top = availableH * (1 - normalized);
                              final surfaces = theme
                                  .extension<AppSurfaceColors>();
                              return Stack(
                                children: [
                                  Positioned(
                                    top: top,
                                    left: (constraints.maxWidth - dotSize) / 2,
                                    child: Container(
                                      width: dotSize,
                                      height: dotSize,
                                      decoration: BoxDecoration(
                                        color: colors.secondary,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color:
                                              surfaces?.base ?? colors.surface,
                                          width: 1.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _weekdayShort(
                              _addCalendarDays(
                                    _calendarDate(startDate),
                                    i,
                                  ).weekday -
                                  1,
                            ),
                            maxLines: 1,
                            softWrap: false,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color:
                                  _isSameDay(
                                    _addCalendarDays(
                                      _calendarDate(startDate),
                                      i,
                                    ),
                                    periodEndDate,
                                  )
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                              fontWeight:
                                  _isSameDay(
                                    _addCalendarDays(
                                      _calendarDate(startDate),
                                      i,
                                    ),
                                    periodEndDate,
                                  )
                                  ? FontWeight.w700
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MacroSplitBar extends StatelessWidget {
  const _MacroSplitBar({
    required this.proteinKcal,
    required this.carbsKcal,
    required this.fatKcal,
  });

  final double proteinKcal;
  final double carbsKcal;
  final double fatKcal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final total = proteinKcal + carbsKcal + fatKcal;
    if (total <= 0) return const SizedBox.shrink();

    final pPct = (proteinKcal / total * 100).round();
    final cPct = (carbsKcal / total * 100).round();
    final fPct = (100 - pPct - cPct).clamp(0, 100);

    final pColor = colors.primary;
    final cColor = colors.secondary;
    final fColor = colors.tertiary;

    return Semantics(
      container: true,
      label:
          'Logged macro distribution by estimated calories: Protein $pPct%, Carbohydrates $cPct%, Fat $fPct%',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: [
                    if (proteinKcal > 0)
                      Expanded(
                        flex: math.max(1, (proteinKcal * 10).round()),
                        child: ColoredBox(color: pColor),
                      ),
                    if (carbsKcal > 0)
                      Expanded(
                        flex: math.max(1, (carbsKcal * 10).round()),
                        child: ColoredBox(color: cColor),
                      ),
                    if (fatKcal > 0)
                      Expanded(
                        flex: math.max(1, (fatKcal * 10).round()),
                        child: ColoredBox(color: fColor),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs / 2,
              children: [
                _LegendDot(color: pColor, label: 'Protein $pPct%'),
                _LegendDot(color: cColor, label: 'Carbs $cPct%'),
                _LegendDot(color: fColor, label: 'Fat $fPct%'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: AppSpacing.xs),
      Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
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

enum _StatKind { value, missing, unavailable }

class _StatDisplay {
  const _StatDisplay._(this.text, this.kind);

  factory _StatDisplay.value(String text) =>
      _StatDisplay._(text, _StatKind.value);

  factory _StatDisplay.missing({
    required bool partial,
    String emptyLabel = 'Not recorded',
  }) => _StatDisplay._(
    partial ? 'No confirmed records' : emptyLabel,
    _StatKind.missing,
  );

  factory _StatDisplay.unavailable() =>
      const _StatDisplay._('Unavailable', _StatKind.unavailable);

  final String text;
  final _StatKind kind;
}

class _ValueText extends StatelessWidget {
  const _ValueText({required this.display, this.prominent = false});

  final _StatDisplay display;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (display.kind == _StatKind.value) {
      return Text(
        display.text,
        style: prominent
            ? AppTypography.metricMedium(theme.brightness)
            : AppTypography.metricCompact(theme.brightness),
      );
    }
    return Text(
      display.text,
      style:
          (prominent ? theme.textTheme.titleMedium : theme.textTheme.titleSmall)
              ?.copyWith(color: colors.onSurfaceVariant),
    );
  }
}

class _StatBlock extends StatelessWidget {
  const _StatBlock({
    required this.label,
    required this.display,
    this.supportingText,
    this.prominent = false,
    this.partial = false,
  });

  final String label;
  final _StatDisplay display;
  final String? supportingText;
  final bool prominent;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final semanticLabel = [
      label,
      display.text,
      ?supportingText,
      if (partial) 'Partial subtotal',
    ].join(', ');

    return Semantics(
      container: true,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces?.raised ?? colors.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Padding(
            padding: EdgeInsets.all(
              prominent ? AppSpacing.md : AppSpacing.sm + AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                _ValueText(display: display, prominent: prominent),
                if (supportingText != null) ...[
                  const SizedBox(height: AppSpacing.xs / 2),
                  Text(
                    supportingText!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (partial) ...[
                  const SizedBox(height: AppSpacing.xs / 2),
                  Text(
                    'Partial subtotal',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color:
                          theme
                              .extension<AppSemanticColors>()
                              ?.onWarningContainer ??
                          colors.onTertiaryContainer,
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

class _InlineSupportingRow extends StatelessWidget {
  const _InlineSupportingRow({
    required this.icon,
    required this.label,
    required this.display,
    this.detail,
  });

  final IconData icon;
  final String label;
  final _StatDisplay display;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    return Semantics(
      container: true,
      label: [label, display.text, ?detail].join(', '),
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaces?.raised ?? colors.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + AppSpacing.xs,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  icon,
                  size: AppIconSizes.standard,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs / 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            label,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          _ValueText(display: display),
                        ],
                      ),
                      if (detail != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          detail!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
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

class _PartialNoticeBanner extends StatelessWidget {
  const _PartialNoticeBanner({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final bg = semantic?.warningContainer ?? colors.tertiaryContainer;
    final fg = semantic?.onWarningContainer ?? colors.onTertiaryContainer;

    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.info_outline_rounded,
                  size: AppIconSizes.standard,
                  color: fg,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeeklyErrorBanner extends StatelessWidget {
  const _WeeklyErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final displayMessage = message.trim().isEmpty
        ? 'Weekly progress is unavailable.'
        : message.trim();

    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.error_outline_rounded,
                      size: AppIconSizes.standard,
                      color: colors.onErrorContainer,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      displayMessage,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              TextButton.icon(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  foregroundColor: colors.onErrorContainer,
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.minimumTapTarget,
                  ),
                ),
                icon: const ExcludeSemantics(
                  child: Icon(
                    Icons.refresh_rounded,
                    size: AppIconSizes.standard,
                  ),
                ),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeeklyEmptyNotice extends StatelessWidget {
  const _WeeklyEmptyNotice({required this.icon, required this.message});

  final IconData icon;
  final String message;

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
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                icon,
                size: AppIconSizes.standard,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodyMedium?.copyWith(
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

class _WeeklyLoadingPlaceholder extends StatelessWidget {
  const _WeeklyLoadingPlaceholder();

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
          for (final height in const [84.0, 96.0, 84.0]) ...[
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

final class _WorkoutSeries {
  const _WorkoutSeries({
    required this.values,
    required this.unitLabel,
    required this.missingLabel,
    required this.partialNotice,
  });

  final List<int?> values;
  final String unitLabel;
  final String missingLabel;
  final String? partialNotice;
}

_WorkoutSeries _buildWorkoutSeries(HomeDashboardWeeklySummary data) {
  final strengthOk = data.workoutsAvailable;
  final cardioOk = data.cardioAvailable;
  if (!strengthOk && !cardioOk) {
    return _WorkoutSeries(
      values: List<int?>.filled(data.days.length, null),
      unitLabel: 'sessions',
      missingLabel: 'unavailable',
      partialNotice: null,
    );
  }
  if (strengthOk && !cardioOk) {
    return _WorkoutSeries(
      values: data.days.map((d) => d.completedStrengthWorkouts).toList(),
      unitLabel: 'strength',
      missingLabel: data.workoutsPartial
          ? 'not fully loaded'
          : 'no strength workouts recorded',
      partialNotice: 'Showing strength only; cardio data is unavailable.',
    );
  }
  if (!strengthOk && cardioOk) {
    return _WorkoutSeries(
      values: data.days.map((d) => d.cardioActivities).toList(),
      unitLabel: 'cardio',
      missingLabel: data.cardioPartial
          ? 'not fully loaded'
          : 'no cardio sessions recorded',
      partialNotice: 'Showing cardio only; strength data is unavailable.',
    );
  }
  var hadMixedDay = false;
  final values = data.days.map((d) {
    final s = d.completedStrengthWorkouts;
    final c = d.cardioActivities;
    if (s == null && c == null) return null;
    if (s == null || c == null) {
      hadMixedDay = true;
      return (s ?? 0) + (c ?? 0);
    }
    return s + c;
  }).toList();
  final String? notice;
  if (data.workoutsPartial && data.cardioPartial) {
    notice = 'Strength and cardio data are partial for this week.';
  } else if (data.workoutsPartial) {
    notice = 'Strength data is partial for this week.';
  } else if (data.cardioPartial) {
    notice = 'Cardio data is partial for this week.';
  } else if (hadMixedDay) {
    notice = 'Some days are missing one workout source.';
  } else {
    notice = null;
  }
  return _WorkoutSeries(
    values: values,
    unitLabel: 'sessions',
    missingLabel: (data.workoutsPartial || data.cardioPartial)
        ? 'not fully loaded'
        : 'no workouts recorded',
    partialNotice: notice,
  );
}

Color _accentColor(BuildContext context, AppIconRole role) {
  final theme = Theme.of(context);
  final hasExtensions =
      theme.extension<AppSemanticColors>() != null &&
      theme.extension<AppSurfaceColors>() != null;
  if (hasExtensions) {
    return AppIconStyle.colorFor(context, role);
  }
  final colors = theme.colorScheme;
  return switch (role) {
    AppIconRole.nutrition => colors.tertiary,
    AppIconRole.progress => colors.secondary,
    AppIconRole.activity ||
    AppIconRole.workout => AppColors.dataBlueOf(theme.brightness),
    _ => colors.primary,
  };
}

_StatDisplay _countDisplay(
  WeeklyProgressMetric metric,
  String singular,
  String plural,
) {
  if (!metric.available) return _StatDisplay.unavailable();
  if (metric.currentTotal == null) {
    return _StatDisplay.missing(partial: metric.partial);
  }
  final count = metric.currentTotal!.round();
  return _StatDisplay.value(
    '${_groupInteger(count)} ${count == 1 ? singular : plural}',
  );
}

_StatDisplay _durationDisplay(WeeklyProgressMetric metric) {
  if (!metric.available) return _StatDisplay.unavailable();
  if (metric.currentTotal == null) {
    return _StatDisplay.missing(partial: metric.partial);
  }
  return _StatDisplay.value(
    _formatDurationSeconds(metric.currentTotal!.round()),
  );
}

_StatDisplay _distanceDisplay(WeeklyProgressMetric metric) {
  if (!metric.available) return _StatDisplay.unavailable();
  if (metric.currentTotal == null) {
    return _StatDisplay.missing(partial: metric.partial);
  }
  return _StatDisplay.value(
    '${_formatDecimal(metric.currentTotal!.toDouble(), maxDecimals: 2)} km',
  );
}

double? _averagePerRecordedDay(WeeklyProgressMetric metric) {
  if (!metric.available ||
      metric.currentTotal == null ||
      metric.currentRecordedDays <= 0) {
    return null;
  }
  return metric.currentTotal!.toDouble() / metric.currentRecordedDays;
}

String? _comparisonText(
  WeeklyProgressMetric value,
  String singularUnit, {
  String? pluralUnit,
  bool integer = false,
}) {
  final delta = value.delta;
  if (delta == null) return null;
  final roundedDelta = delta.round();
  final formattedDelta = integer
      ? _groupInteger(roundedDelta)
      : _formatDecimal(delta.toDouble());
  final resolvedUnit = integer && pluralUnit != null
      ? (roundedDelta.abs() == 1 ? singularUnit : pluralUnit)
      : singularUnit;
  final sign = delta > 0 && formattedDelta != '0' ? '+' : '';
  final deltaText = '$sign$formattedDelta $resolvedUnit';
  final percent = value.percentChange;
  if (percent == null) return '$deltaText vs last wk';
  final roundedPercent = percent.round();
  final percentSign = roundedPercent > 0 ? '+' : '';
  return '$deltaText vs last wk ($percentSign$roundedPercent%)';
}

String? _durationComparisonText(WeeklyProgressMetric value) {
  final delta = value.delta;
  if (delta == null) return null;
  final seconds = delta.round();
  final sign = seconds > 0 ? '+' : (seconds < 0 ? '-' : '');
  final deltaText = '$sign${_formatDurationSeconds(seconds.abs())}';
  final percent = value.percentChange;
  if (percent == null) return '$deltaText vs last wk';
  final roundedPercent = percent.round();
  final percentSign = roundedPercent > 0 ? '+' : '';
  return '$deltaText vs last wk ($percentSign$roundedPercent%)';
}

String? _hydrationComparisonText(WeeklyProgressMetric value) {
  final delta = value.delta;
  if (delta == null) return null;
  final milliliters = delta.round();
  final sign = milliliters > 0 ? '+' : (milliliters < 0 ? '-' : '');
  final deltaText = '$sign${_water(milliliters.abs())}';
  final percent = value.percentChange;
  if (percent == null) return '$deltaText vs last wk';
  final roundedPercent = percent.round();
  final percentSign = roundedPercent > 0 ? '+' : '';
  return '$deltaText vs last wk ($percentSign$roundedPercent%)';
}

String _formatDurationSeconds(int seconds) {
  if (seconds <= 0) return '0 min';
  if (seconds < 60) return '${seconds}s';
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remSeconds = seconds % 60;
  if (hours > 0) {
    return minutes == 0 ? '${hours}h' : '${hours}h ${minutes}m';
  }
  return remSeconds == 0 ? '$minutes min' : '${minutes}m ${remSeconds}s';
}

String _emptyChartMessage(String missingLabel) => switch (missingLabel) {
  'unavailable' => 'Daily values are unavailable for this week.',
  'not fully loaded' => 'Daily values are not fully available.',
  'no meals recorded' => 'No meals recorded this week.',
  'no strength workouts recorded' => 'No strength workouts recorded this week.',
  'no cardio sessions recorded' => 'No cardio sessions recorded this week.',
  _ => 'No daily values recorded this week.',
};

String _exactChartValue(num value) => value is int
    ? _groupInteger(value)
    : _formatDecimal(value.toDouble(), maxDecimals: 2);

String _groupInteger(int value) {
  final digits = value.abs().toString();
  final result = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) result.write(',');
    result.write(digits[index]);
  }
  return value < 0 ? '-$result' : result.toString();
}

String _formatDecimal(double value, {int maxDecimals = 1}) {
  final rounded = value.toStringAsFixed(maxDecimals);
  final parts = rounded.split('.');
  final whole = int.parse(parts[0]);
  final groupedWhole = _groupInteger(whole.abs());
  final negative =
      value < 0 &&
      (whole != 0 || (parts.length > 1 && int.parse(parts[1]) != 0));
  final prefix = negative ? '-' : '';
  if (parts.length == 1) return '$prefix$groupedWhole';
  var fraction = parts[1];
  while (fraction.endsWith('0')) {
    fraction = fraction.substring(0, fraction.length - 1);
  }
  return fraction.isEmpty
      ? '$prefix$groupedWhole'
      : '$prefix$groupedWhole.$fraction';
}

String _water(int milliliters) => milliliters >= 1000
    ? '${_formatDecimal(milliliters / 1000, maxDecimals: 2)} L'
    : '${_groupInteger(milliliters)} ml';

DateTime _calendarDate(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime _addCalendarDays(DateTime value, int days) => value.isUtc
    ? DateTime.utc(value.year, value.month, value.day + days)
    : DateTime(value.year, value.month, value.day + days);

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _localizedDate(BuildContext context, DateTime value) =>
    MaterialLocalizations.of(context).formatMediumDate(_calendarDate(value));

String _localizedShortDate(BuildContext context, DateTime value) =>
    MaterialLocalizations.of(context).formatShortDate(_calendarDate(value));

String _weekdayShort(int index) =>
    const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'][index];

String _fullWeekday(int index) => const [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
][index];
