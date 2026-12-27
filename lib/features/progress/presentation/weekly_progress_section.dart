import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_entrance.dart';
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
    this.trackingScheduleLoading = false,
    this.trackingScheduleError,
    this.onRetryTrackingSchedules,
    this.onOpenTrackingPreferences,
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
  final bool trackingScheduleLoading;
  final String? trackingScheduleError;
  final VoidCallback? onRetryTrackingSchedules;
  final VoidCallback? onOpenTrackingPreferences;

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
    final showComparisonFooter =
        comparisonSummary != null && comparisonThrough != null;
    final hasCaloriesComparison =
        data != null &&
        _averagePerRecordedDay(
              data.metric(WeeklyProgressMetricKind.calories),
            ) !=
            null &&
        _comparisonText(
              data.metric(WeeklyProgressMetricKind.calories),
              'kcal',
              integer: true,
            ) !=
            null;
    final bounds = WeeklyProgressAnalytics.bounds(selectedDate);
    final selectedWeekDate = _calendarDate(bounds.from);
    final currentWeekDate = _calendarDate(currentWeekStart);
    final canNext = selectedWeekDate.isBefore(currentWeekDate);
    final isCurrentWeekClipped = bounds.through.isBefore(
      _addCalendarDays(bounds.from, 6),
    );
    final isLoadingInitial = data == null && loading;
    final ready = !isLoadingInitial;

    Widget wrapBodyContent(Widget bodyChild, {required bool animateBodyOnly}) {
      if (!animateBodyOnly || !ready) {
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
                                color:
                                    surfaces?.raised ?? colors.surfaceContainer,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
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
              if (isLoadingInitial) ...[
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
              ] else if (data == null && error != null)
                wrapBodyContent(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: AppSpacing.sm),
                      _WeeklyErrorBanner(message: error!, onRetry: onRetry),
                    ],
                  ),
                  animateBodyOnly: animateBodyOnly,
                )
              else if (data == null)
                wrapBodyContent(
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(height: AppSpacing.sm),
                      _WeeklyEmptyNotice(
                        icon: Icons.calendar_today_outlined,
                        message: 'No weekly data is available yet.',
                      ),
                    ],
                  ),
                  animateBodyOnly: animateBodyOnly,
                )
              else
                wrapBodyContent(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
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
                          message:
                              'Some weekly sources are partial. Comparisons are withheld for incomplete sources.',
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      _WeeklyConsistencyScorecard(
                        analytics: data,
                        trackingScheduleLoading: trackingScheduleLoading,
                        trackingScheduleError: trackingScheduleError,
                        onRetryTrackingSchedules: onRetryTrackingSchedules,
                        onOpenTrackingPreferences: onOpenTrackingPreferences,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      _WeeklySnapshotGrid(analytics: data),
                      if ((data.current.estimatedStrengthDurationSeconds ?? 0) >
                          0) ...[
                        const SizedBox(height: AppSpacing.sm),
                        _WeeklyTrainingDurationChart(summary: data.current),
                      ],
                      if (showComparisonFooter) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                          child: Text(
                            hasCaloriesComparison
                                ? 'Compared to '
                                      '${_localizedDate(context, comparisonSummary.from)} – '
                                      '${_localizedDate(context, comparisonThrough)} '
                                      '(same weekdays). '
                                      'Calorie deltas compare matching-day totals.'
                                : 'Compared to '
                                      '${_localizedDate(context, comparisonSummary.from)} – '
                                      '${_localizedDate(context, comparisonThrough)} '
                                      '(same weekdays).',
                            key: const Key('weekly_comparison_context'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  animateBodyOnly: animateBodyOnly,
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
}

class _WeeklySnapshotGrid extends StatelessWidget {
  const _WeeklySnapshotGrid({required this.analytics});

  final WeeklyProgressAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final summary = analytics.current;
    final trainingAccent = _accentColor(context, AppIconRole.workout);
    final nutritionAccent = _accentColor(context, AppIconRole.nutrition);
    final stepsAccent = _accentColor(context, AppIconRole.progress);
    final hydrationAccent = _accentColor(context, AppIconRole.activity);

    final strengthDuration = analytics.metric(
      WeeklyProgressMetricKind.strengthDuration,
    );
    final cardioDuration = analytics.metric(
      WeeklyProgressMetricKind.cardioDuration,
    );
    final bothTrainingSourcesAvailable =
        summary.workoutsAvailable && summary.cardioAvailable;
    final trainingPartial = summary.workoutsPartial || summary.cardioPartial;
    final totalDurationSeconds = summary.workoutDurationSeconds;
    final estimatedStrengthSeconds = summary.estimatedStrengthDurationSeconds;
    final hasEstimatedStrength =
        estimatedStrengthSeconds != null && estimatedStrengthSeconds > 0;
    final durationDisplay = totalDurationSeconds == null
        ? (!bothTrainingSourcesAvailable
              ? _StatDisplay.unavailable()
              : hasEstimatedStrength
              ? _StatDisplay.estimatedOnly()
              : _StatDisplay.missing(partial: trainingPartial))
        : _StatDisplay.value(_formatDurationSeconds(totalDurationSeconds));
    final activeDays = summary.activeDays;
    final activeDaysText = activeDays != null
        ? '${_groupInteger(activeDays)} / ${summary.days.length} active days'
        : !bothTrainingSourcesAvailable
        ? 'Active days unavailable'
        : trainingPartial
        ? 'No confirmed active days'
        : 'No active days recorded';
    final durationComparisonMetric = _trainingDurationComparisonMetric(
      analytics,
      strengthDuration,
      cardioDuration,
    );
    final trainingComparisonText = durationComparisonMetric == null
        ? null
        : _durationComparisonText(durationComparisonMetric);
    final baseSupportText =
        totalDurationSeconds != null && !bothTrainingSourcesAvailable
        ? '$activeDaysText · One source unavailable'
        : activeDaysText;
    final trainingSupportText = hasEstimatedStrength
        ? '$baseSupportText · ~${_formatDurationSeconds(estimatedStrengthSeconds)} est. strength excluded'
        : baseSupportText;
    final trainingSemanticSupportingText = hasEstimatedStrength
        ? (totalDurationSeconds == null && bothTrainingSourcesAvailable
              ? '$baseSupportText, no recorded duration; estimated strength ~${_formatDurationSeconds(estimatedStrengthSeconds)} excluded from recorded total'
              : '$baseSupportText, estimated strength ~${_formatDurationSeconds(estimatedStrengthSeconds)} excluded from recorded total')
        : trainingSupportText;

    final calories = analytics.metric(WeeklyProgressMetricKind.calories);
    final caloriesAvg = _averagePerRecordedDay(calories);
    final caloriesDisplay = !calories.available
        ? _StatDisplay.unavailable()
        : caloriesAvg == null
        ? _StatDisplay.missing(partial: calories.partial)
        : _StatDisplay.value(
            '${_groupInteger(caloriesAvg.round())} kcal / day',
          );
    final caloriesComparisonText = _comparisonText(
      calories,
      'kcal',
      integer: true,
    );

    final steps = analytics.metric(WeeklyProgressMetricKind.steps);
    final stepsDisplay = !steps.available
        ? _StatDisplay.unavailable()
        : steps.currentTotal == null
        ? _StatDisplay.missing(partial: steps.partial)
        : _StatDisplay.value(
            '${_groupInteger(steps.currentTotal!.round())} steps',
          );
    final stepsComparisonText = _comparisonText(
      steps,
      'step',
      pluralUnit: 'steps',
      integer: true,
    );

    final hydration = analytics.metric(WeeklyProgressMetricKind.hydration);
    final hydrationDisplay = !hydration.available
        ? _StatDisplay.unavailable()
        : hydration.currentTotal == null
        ? _StatDisplay.missing(partial: hydration.partial)
        : _StatDisplay.value(_water(hydration.currentTotal!.round()));
    final hydrationComparisonText = _hydrationComparisonText(hydration);

    final tiles = <Widget>[
      _WeeklySnapshotTile(
        key: const Key('weekly_snapshot_training'),
        label: 'Training',
        icon: Icons.fitness_center_outlined,
        accentColor: trainingAccent,
        display: durationDisplay,
        supportingText: trainingSupportText,
        semanticSupportingText: trainingSemanticSupportingText,
        comparisonText: trainingComparisonText,
        partial: trainingPartial,
      ),
      _WeeklySnapshotTile(
        key: const Key('weekly_snapshot_nutrition'),
        label: 'Nutrition',
        icon: Icons.restaurant_outlined,
        accentColor: nutritionAccent,
        display: caloriesDisplay,
        comparisonText: caloriesComparisonText,
        partial: calories.partial,
      ),
      _WeeklySnapshotTile(
        key: const Key('weekly_snapshot_steps'),
        label: 'Steps',
        icon: Icons.directions_walk_rounded,
        accentColor: stepsAccent,
        display: stepsDisplay,
        comparisonText: stepsComparisonText,
        partial: steps.partial,
      ),
      _WeeklySnapshotTile(
        key: const Key('weekly_snapshot_hydration'),
        label: 'Hydration',
        icon: Icons.water_drop_outlined,
        accentColor: hydrationAccent,
        display: hydrationDisplay,
        comparisonText: hydrationComparisonText,
        partial: hydration.partial,
      ),
    ];

    return LayoutBuilder(
      key: const Key('weekly_snapshot_grid'),
      builder: (context, constraints) {
        const gap = AppSpacing.sm;
        final textScale = MediaQuery.textScalerOf(context)
            .scale(1)
            .clamp(1.0, 2.0);
        final effectiveMin = 132.0 * (textScale >= 1.4 ? 1.45 : 1.0);
        final minTwoColWidth = effectiveMin * 2 + gap;
        final columns = (constraints.maxWidth >= 600 && textScale <= 1.25)
            ? 4
            : (constraints.maxWidth >= minTwoColWidth ? 2 : 1);
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tile in tiles) SizedBox(width: width, child: tile),
          ],
        );
      },
    );
  }
}

class _WeeklySnapshotTile extends StatelessWidget {
  const _WeeklySnapshotTile({
    required this.label,
    required this.icon,
    required this.accentColor,
    required this.display,
    this.supportingText,
    this.semanticSupportingText,
    this.comparisonText,
    this.partial = false,
    super.key,
  });

  final String label;
  final IconData icon;
  final Color accentColor;
  final _StatDisplay display;
  final String? supportingText;
  final String? semanticSupportingText;
  final String? comparisonText;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final effectiveSemanticSupport = semanticSupportingText ?? supportingText;
    final semanticLabel = [
      label,
      display.text,
      ?effectiveSemanticSupport,
      ?comparisonText,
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
            padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: AppIconSizes.small, color: accentColor),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                _ValueText(display: display),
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
                if (comparisonText != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    comparisonText!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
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
      ),
    );
  }
}

class _WeeklyTrainingDurationChart extends StatelessWidget {
  const _WeeklyTrainingDurationChart({required this.summary});

  final HomeDashboardWeeklySummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final accentColor = _accentColor(context, AppIconRole.workout);
    final days = summary.days;
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 2.0)
        .toDouble();

    int recordedForDay(HomeDashboardWeeklyDay day) =>
        (day.strengthDurationSeconds ?? 0) + (day.cardioDurationSeconds ?? 0);

    final maximum = days
        .map(
          (day) =>
              recordedForDay(day) + (day.estimatedStrengthDurationSeconds ?? 0),
        )
        .fold<int>(1, (a, b) => a > b ? a : b);
    final hasStackedDay = days.any(
      (day) =>
          recordedForDay(day) > 0 &&
          (day.estimatedStrengthDurationSeconds ?? 0) > 0,
    );
    final topLabelHeight = (hasStackedDay ? 30.0 : 18.0) * textScale;
    final barAreaHeight = 76.0 * textScale;
    final dayLabelHeight = 16.0 * textScale;

    return DecoratedBox(
      key: const Key('weekly_training_duration_chart'),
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
              header: true,
              label: 'Weekly activity duration, estimated strength excluded from recorded totals',
              child: ExcludeSemantics(
                child: Text(
                  'Weekly activity duration',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              key: const Key('weekly_training_duration_legend'),
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                _DurationLegendItem(color: accentColor, label: 'Recorded'),
                _DurationLegendItem(
                  color: accentColor,
                  label: 'Estimated strength (excluded)',
                  outlined: true,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              key: const Key('weekly_training_duration_bars'),
              height:
                  topLabelHeight +
                  AppSpacing.xs +
                  barAreaHeight +
                  4 +
                  dayLabelHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final day in days)
                    Expanded(
                      child: _WeeklyTrainingDurationBarColumn(
                        key: Key(
                          'weekly_training_duration_day_${day.date.weekday}',
                        ),
                        day: day,
                        workoutsAvailable: summary.workoutsAvailable,
                        cardioAvailable: summary.cardioAvailable,
                        maximum: maximum,
                        accentColor: accentColor,
                        topLabelHeight: topLabelHeight,
                        dayLabelHeight: dayLabelHeight,
                      ),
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

class _WeeklyTrainingDurationBarColumn extends StatelessWidget {
  const _WeeklyTrainingDurationBarColumn({
    required this.day,
    required this.workoutsAvailable,
    required this.cardioAvailable,
    required this.maximum,
    required this.accentColor,
    required this.topLabelHeight,
    required this.dayLabelHeight,
    super.key,
  });

  final HomeDashboardWeeklyDay day;
  final bool workoutsAvailable;
  final bool cardioAvailable;
  final int maximum;
  final Color accentColor;
  final double topLabelHeight;
  final double dayLabelHeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final recorded =
        (day.strengthDurationSeconds ?? 0) + (day.cardioDurationSeconds ?? 0);
    final estimated = day.estimatedStrengthDurationSeconds ?? 0;
    final hasRecorded = recorded > 0;
    final hasEstimated = estimated > 0;
    final hasCounts =
        (day.completedStrengthWorkouts ?? 0) > 0 ||
        (day.cardioActivities ?? 0) > 0;
    final bothSourcesUnavailable = !workoutsAvailable && !cardioAvailable;
    final daySourcesAllNull =
        day.completedStrengthWorkouts == null &&
        day.cardioActivities == null &&
        day.strengthDurationSeconds == null &&
        day.cardioDurationSeconds == null &&
        !hasEstimated;
    final sourceUnavailable = bothSourcesUnavailable || daySourcesAllNull;
    final noActivity =
        !sourceUnavailable && !hasCounts && !hasRecorded && !hasEstimated;

    final dayName = _fullWeekday(day.date.weekday - 1);
    final missingSourceNote = !sourceUnavailable
        ? (!workoutsAvailable
              ? '; strength data unavailable'
              : !cardioAvailable
              ? '; cardio data unavailable'
              : '')
        : '';

    final String semanticsLabel;
    if (sourceUnavailable) {
      semanticsLabel = '$dayName activity: unavailable';
    } else if (hasRecorded && hasEstimated) {
      semanticsLabel =
          '$dayName recorded activity: ${_formatDurationSeconds(recorded)}; estimated strength: ~${_formatDurationSeconds(estimated)} (excluded from recorded total)$missingSourceNote';
    } else if (!hasRecorded && hasEstimated) {
      semanticsLabel =
          '$dayName: no recorded duration; estimated strength: ~${_formatDurationSeconds(estimated)} (excluded from recorded total)$missingSourceNote';
    } else if (hasCounts && !hasRecorded) {
      semanticsLabel =
          '$dayName: activity logged, duration not recorded$missingSourceNote';
    } else if (noActivity) {
      semanticsLabel = '$dayName: no activity$missingSourceNote';
    } else {
      semanticsLabel =
          '$dayName recorded activity: ${_formatDurationSeconds(recorded)}$missingSourceNote';
    }

    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final Widget topLabel;
    if (sourceUnavailable || (hasCounts && !hasRecorded && !hasEstimated)) {
      topLabel = Text(
        '—',
        maxLines: 1,
        style: labelStyle?.copyWith(color: colors.onSurfaceVariant),
      );
    } else if (noActivity) {
      topLabel = const SizedBox.shrink();
    } else if (hasRecorded && hasEstimated) {
      topLabel = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _formatCompactDurationSeconds(recorded),
            maxLines: 1,
            style: labelStyle?.copyWith(color: colors.onSurface),
          ),
          Text(
            '~${_formatCompactDurationSeconds(estimated)}',
            maxLines: 1,
            style: labelStyle?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      );
    } else if (!hasRecorded && hasEstimated) {
      topLabel = Text(
        '~${_formatCompactDurationSeconds(estimated)}',
        maxLines: 1,
        style: labelStyle?.copyWith(color: colors.onSurfaceVariant),
      );
    } else {
      topLabel = Text(
        _formatCompactDurationSeconds(recorded),
        maxLines: 1,
        style: labelStyle?.copyWith(color: colors.onSurface),
      );
    }

    return Semantics(
      container: true,
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              SizedBox(
                height: topLabelHeight,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FittedBox(fit: BoxFit.scaleDown, child: topLabel),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final maxHeight = constraints.maxHeight;
                    final recordedMin = maxHeight < 2.0 ? maxHeight : 2.0;
                    final recordedHeight =
                        sourceUnavailable || !hasRecorded || maxHeight <= 0
                        ? 0.0
                        : (maxHeight * recorded / maximum).clamp(
                            recordedMin,
                            maxHeight,
                          );
                    final remainingHeight = (maxHeight - recordedHeight).clamp(
                      0.0,
                      maxHeight,
                    );
                    final estimatedMin = remainingHeight < 2.0
                        ? remainingHeight
                        : 2.0;
                    final estimatedHeight =
                        sourceUnavailable ||
                            !hasEstimated ||
                            remainingHeight <= 0
                        ? 0.0
                        : (maxHeight * estimated / maximum).clamp(
                            estimatedMin,
                            remainingHeight,
                          );
                    if (recordedHeight == 0 && estimatedHeight == 0) {
                      return Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: 10,
                          height: 2,
                          decoration: BoxDecoration(
                            color: colors.outlineVariant.withValues(
                              alpha: sourceUnavailable ? 0.55 : 0.75,
                            ),
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                        ),
                      );
                    }
                    return Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        widthFactor: 0.62,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (estimatedHeight > 0)
                              Container(
                                height: estimatedHeight,
                                decoration: BoxDecoration(
                                  color: accentColor.withValues(alpha: 0.25),
                                  border: Border.all(
                                    color: accentColor,
                                    width: 1,
                                  ),
                                  borderRadius: BorderRadius.vertical(
                                    top: const Radius.circular(AppSpacing.xs),
                                    bottom: recordedHeight > 0
                                        ? Radius.zero
                                        : const Radius.circular(AppSpacing.xs),
                                  ),
                                ),
                              ),
                            if (recordedHeight > 0)
                              Container(
                                height: recordedHeight,
                                decoration: BoxDecoration(
                                  color: accentColor,
                                  borderRadius: BorderRadius.vertical(
                                    top: estimatedHeight > 0
                                        ? Radius.zero
                                        : const Radius.circular(AppSpacing.xs),
                                    bottom: const Radius.circular(
                                      AppSpacing.xs,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: dayLabelHeight,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _weekdayShort(day.date.weekday - 1),
                      maxLines: 1,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DurationLegendItem extends StatelessWidget {
  const _DurationLegendItem({
    required this.color,
    required this.label,
    this.outlined = false,
  });

  final Color color;
  final String label;
  final bool outlined;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: outlined ? color.withValues(alpha: 0.25) : color,
          border: outlined ? Border.all(color: color, width: 1) : null,
          shape: BoxShape.circle,
        ),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ],
  );
}

WeeklyProgressMetric? _trainingDurationComparisonMetric(
  WeeklyProgressAnalytics analytics,
  WeeklyProgressMetric strength,
  WeeklyProgressMetric cardio,
) {
  final current = analytics.current;
  final previous = analytics.previous;
  if (previous == null) return null;
  final bothSourcesComplete =
      current.workoutsAvailable &&
      !current.workoutsPartial &&
      current.cardioAvailable &&
      !current.cardioPartial &&
      previous.workoutsAvailable &&
      !previous.workoutsPartial &&
      previous.cardioAvailable &&
      !previous.cardioPartial;
  if (!bothSourcesComplete) return null;

  final strengthDelta = strength.delta;
  final cardioDelta = cardio.delta;
  final strengthCurrent = strength.currentTotal;
  final strengthPrevious = strength.previousTotal;
  final cardioCurrent = cardio.currentTotal;
  final cardioPrevious = cardio.previousTotal;
  if (strengthDelta != null &&
      cardioDelta != null &&
      strengthCurrent != null &&
      strengthPrevious != null &&
      cardioCurrent != null &&
      cardioPrevious != null) {
    final currentTotal = strengthCurrent + cardioCurrent;
    final previousTotal = strengthPrevious + cardioPrevious;
    final delta = strengthDelta + cardioDelta;
    return WeeklyProgressMetric(
      currentTotal: currentTotal,
      currentRecordedDays: 0,
      previousTotal: previousTotal,
      previousRecordedDays: 0,
      delta: delta,
      percentChange: previousTotal == 0 ? null : delta / previousTotal * 100,
      available: true,
      partial: false,
    );
  }
  if (strengthDelta != null &&
      cardioCurrent == null &&
      cardioPrevious == null) {
    return strength;
  }
  if (cardioDelta != null &&
      strengthCurrent == null &&
      strengthPrevious == null) {
    return cardio;
  }
  return null;
}

class _WeeklyConsistencyScorecard extends StatelessWidget {
  const _WeeklyConsistencyScorecard({
    required this.analytics,
    this.trackingScheduleLoading = false,
    this.trackingScheduleError,
    this.onRetryTrackingSchedules,
    this.onOpenTrackingPreferences,
  });

  final WeeklyProgressAnalytics analytics;
  final bool trackingScheduleLoading;
  final String? trackingScheduleError;
  final VoidCallback? onRetryTrackingSchedules;
  final VoidCallback? onOpenTrackingPreferences;

  static String _errorBannerText(String error) {
    final trimmed = error.trim();
    if (trimmed.isEmpty) {
      return 'Tracking schedules could not be loaded. Showing unscheduled totals.';
    }
    final separator =
        trimmed.endsWith('.') || trimmed.endsWith('!') || trimmed.endsWith('?')
        ? ' '
        : '. ';
    return '$trimmed${separator}Showing unscheduled totals.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final semantic = theme.extension<AppSemanticColors>();
    final matrix = analytics.consistencyMatrix;
    final periodEnd = matrix.through;
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 2.0)
        .toDouble();
    final partialNotices = <String>[
      for (final row in matrix.rows)
        if (row.partialNotice != null) row.partialNotice!,
    ];

    final successColor = semantic?.success ?? colors.secondary;
    final onSuccessColor = semantic?.onSuccess ?? colors.onSecondary;
    final warningColor = semantic?.warning ?? colors.tertiary;
    final warningTextColor =
        semantic?.onWarningContainer ?? colors.onTertiaryContainer;

    Color rowAccent(WeeklyConsistencyRowKind kind) => switch (kind) {
      WeeklyConsistencyRowKind.training => _accentColor(
        context,
        AppIconRole.workout,
      ),
      WeeklyConsistencyRowKind.nutrition => _accentColor(
        context,
        AppIconRole.nutrition,
      ),
      WeeklyConsistencyRowKind.steps => _accentColor(
        context,
        AppIconRole.progress,
      ),
      WeeklyConsistencyRowKind.hydration => _accentColor(
        context,
        AppIconRole.activity,
      ),
      WeeklyConsistencyRowKind.weight => colors.secondary,
    };

    final errorColor = colors.error;
    final headerSubtitle = matrix.hasFixedScheduleRows
        ? 'Rest days stay neutral'
        : matrix.hasConfiguredSchedule
        ? 'Based on your tracking schedules'
        : 'Unlogged days stay neutral';

    return DecoratedBox(
      key: const Key('weekly_consistency_scorecard'),
      decoration: BoxDecoration(
        color: surfaces?.raised ?? colors.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs / 2,
              children: [
                Semantics(
                  container: true,
                  header: true,
                  label: 'Daily consistency',
                  child: ExcludeSemantics(
                    child: Text(
                      'Daily consistency',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs / 2,
                  children: [
                    Text(
                      headerSubtitle,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (onOpenTrackingPreferences != null)
                      TextButton.icon(
                        key: const Key('daily_consistency_manage_schedules'),
                        onPressed: onOpenTrackingPreferences,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                          minimumSize: const Size(
                            AppSizes.minimumTapTarget,
                            AppSizes.minimumTapTarget,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const ExcludeSemantics(
                          child: Icon(
                            Icons.tune_rounded,
                            size: AppIconSizes.small,
                          ),
                        ),
                        label: const Text('Schedules'),
                      ),
                  ],
                ),
              ],
            ),
            if (trackingScheduleLoading) ...[
              const SizedBox(height: AppSpacing.xs),
              const LinearProgressIndicator(
                key: Key('daily_consistency_schedule_loading'),
                minHeight: 2,
                semanticsLabel: 'Loading tracking schedules',
              ),
            ],
            if (trackingScheduleError != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Semantics(
                container: true,
                liveRegion: true,
                child: DecoratedBox(
                  key: const Key('daily_consistency_schedule_error'),
                  decoration: BoxDecoration(
                    color:
                        semantic?.warningContainer ?? colors.tertiaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs / 2,
                      children: [
                        Text(
                          _errorBannerText(trackingScheduleError!),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: warningTextColor,
                          ),
                        ),
                        if (onRetryTrackingSchedules != null)
                          TextButton(
                            key: const Key('daily_consistency_schedule_retry'),
                            onPressed: onRetryTrackingSchedules,
                            style: TextButton.styleFrom(
                              foregroundColor: warningTextColor,
                              minimumSize: const Size(
                                AppSizes.minimumTapTarget,
                                AppSizes.minimumTapTarget,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text('Retry'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final stacked = constraints.maxWidth < 360 || textScale >= 1.45;
                final labelWidth = stacked ? 0.0 : 94.0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (!stacked) SizedBox(width: labelWidth),
                        for (final date in matrix.dates)
                          Expanded(
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _weekdayShort(date.weekday - 1),
                                  maxLines: 1,
                                  softWrap: false,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: _isSameDay(date, periodEnd)
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                    fontWeight: _isSameDay(date, periodEnd)
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    for (var i = 0; i < matrix.rows.length; i++) ...[
                      if (i > 0) const SizedBox(height: AppSpacing.xs + 2),
                      _ConsistencyMatrixRow(
                        row: matrix.rows[i],
                        trainingDays:
                            matrix.rows[i].kind ==
                                WeeklyConsistencyRowKind.training
                            ? analytics.current.days
                            : null,
                        accentColor: rowAccent(matrix.rows[i].kind),
                        successColor: successColor,
                        onSuccessColor: onSuccessColor,
                        warningColor: warningColor,
                        errorColor: errorColor,
                        stacked: stacked,
                        labelWidth: labelWidth,
                      ),
                    ],
                  ],
                );
              },
            ),
            if (partialNotices.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              for (final notice in partialNotices)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    notice,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: warningTextColor,
                    ),
                  ),
                ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                if (matrix.hasTargetRows || matrix.hasGoalMetCells)
                  _ConsistencyLegendItem(
                    status: WeeklyConsistencyStatus.goalMet,
                    label: 'Goal met',
                    accentColor: colors.primary,
                    successColor: successColor,
                    onSuccessColor: onSuccessColor,
                    warningColor: warningColor,
                    errorColor: errorColor,
                  ),
                _ConsistencyLegendItem(
                  status: WeeklyConsistencyStatus.recorded,
                  label: 'Recorded',
                  accentColor: colors.primary,
                  successColor: successColor,
                  onSuccessColor: onSuccessColor,
                  warningColor: warningColor,
                  errorColor: errorColor,
                ),
                if (matrix.hasTargetRows || matrix.hasBelowTargetCells)
                  _ConsistencyLegendItem(
                    status: WeeklyConsistencyStatus.belowTarget,
                    label: 'Below goal',
                    accentColor: colors.primary,
                    successColor: successColor,
                    onSuccessColor: onSuccessColor,
                    warningColor: warningColor,
                    errorColor: errorColor,
                  ),
                if (matrix.hasBonusCells)
                  _ConsistencyLegendItem(
                    status: WeeklyConsistencyStatus.recorded,
                    label: 'Bonus',
                    accentColor: colors.primary,
                    successColor: successColor,
                    onSuccessColor: onSuccessColor,
                    warningColor: warningColor,
                    errorColor: errorColor,
                    isBonus: true,
                  ),
                if (matrix.hasMissedCells)
                  _ConsistencyLegendItem(
                    status: WeeklyConsistencyStatus.missed,
                    label: 'Missed',
                    accentColor: colors.primary,
                    successColor: successColor,
                    onSuccessColor: onSuccessColor,
                    warningColor: warningColor,
                    errorColor: errorColor,
                  ),
                if (matrix.hasUpcomingCells)
                  _ConsistencyLegendItem(
                    status: WeeklyConsistencyStatus.upcoming,
                    label: 'Upcoming',
                    accentColor: colors.primary,
                    successColor: successColor,
                    onSuccessColor: onSuccessColor,
                    warningColor: warningColor,
                    errorColor: errorColor,
                  ),
                if (matrix.hasNotScheduledCells)
                  _ConsistencyLegendItem(
                    status: WeeklyConsistencyStatus.notScheduled,
                    label: 'Rest day',
                    accentColor: colors.primary,
                    successColor: successColor,
                    onSuccessColor: onSuccessColor,
                    warningColor: warningColor,
                    errorColor: errorColor,
                  ),
                _ConsistencyLegendItem(
                  status: WeeklyConsistencyStatus.notRecorded,
                  label: 'Not recorded',
                  accentColor: colors.primary,
                  successColor: successColor,
                  onSuccessColor: onSuccessColor,
                  warningColor: warningColor,
                  errorColor: errorColor,
                ),
                if (matrix.hasPartialCells)
                  _ConsistencyLegendItem(
                    status: WeeklyConsistencyStatus.partial,
                    label: 'Partial',
                    accentColor: colors.primary,
                    successColor: successColor,
                    onSuccessColor: onSuccessColor,
                    warningColor: warningColor,
                    errorColor: errorColor,
                  ),
                if (matrix.hasUnavailableCells)
                  _ConsistencyLegendItem(
                    status: WeeklyConsistencyStatus.unavailable,
                    label: 'Unavailable',
                    accentColor: colors.primary,
                    successColor: successColor,
                    onSuccessColor: onSuccessColor,
                    warningColor: warningColor,
                    errorColor: errorColor,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ConsistencyMatrixRow extends StatelessWidget {
  const _ConsistencyMatrixRow({
    required this.row,
    this.trainingDays,
    required this.accentColor,
    required this.successColor,
    required this.onSuccessColor,
    required this.warningColor,
    required this.errorColor,
    required this.stacked,
    required this.labelWidth,
  });

  final WeeklyConsistencyRow row;
  final List<HomeDashboardWeeklyDay>? trainingDays;
  final Color accentColor;
  final Color successColor;
  final Color onSuccessColor;
  final Color warningColor;
  final Color errorColor;
  final bool stacked;
  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticParts = <String>[
      row.semanticTitle,
      if (row.available) row.summaryLabel else 'unavailable',
      if (row.partialNotice != null) row.partialNotice!,
      for (var index = 0; index < row.cells.length; index++)
        '${_fullWeekday(row.cells[index].date.weekday - 1)}: '
            '${_consistencyCellSemantic(row, row.cells[index], trainingDay: trainingDays != null && index < trainingDays!.length ? trainingDays![index] : null)}',
    ];

    final cellStrip = Row(
      children: [
        for (final cell in row.cells)
          Expanded(
            child: Center(
              child: _ConsistencyStatusMark(
                status: cell.status,
                size: 26,
                accentColor: accentColor,
                successColor: successColor,
                onSuccessColor: onSuccessColor,
                warningColor: warningColor,
                errorColor: errorColor,
                isBonus: cell.isBonus,
              ),
            ),
          ),
      ],
    );

    return Semantics(
      container: true,
      label: semanticParts.join(', '),
      child: ExcludeSemantics(
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: 2,
                    children: [
                      Text(
                        row.label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        row.summaryLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  cellStrip,
                ],
              )
            : Row(
                children: [
                  SizedBox(
                    width: labelWidth,
                    child: Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xs),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            row.summaryLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(child: cellStrip),
                ],
              ),
      ),
    );
  }
}

class _ConsistencyStatusMark extends StatelessWidget {
  const _ConsistencyStatusMark({
    required this.status,
    required this.size,
    required this.accentColor,
    required this.successColor,
    required this.onSuccessColor,
    required this.warningColor,
    required this.errorColor,
    this.isBonus = false,
  });

  final WeeklyConsistencyStatus status;
  final double size;
  final Color accentColor;
  final Color successColor;
  final Color onSuccessColor;
  final Color warningColor;
  final Color errorColor;
  final bool isBonus;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(size >= 20 ? 7 : 4);
    final iconSize = size >= 20 ? 15.0 : 10.0;

    final baseMark = switch (status) {
      WeeklyConsistencyStatus.goalMet => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: successColor, borderRadius: radius),
        child: Icon(Icons.check_rounded, size: iconSize, color: onSuccessColor),
      ),
      WeeklyConsistencyStatus.recorded => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: 0.2),
          borderRadius: radius,
          border: Border.all(
            color: accentColor.withValues(alpha: 0.85),
            width: 1.5,
          ),
        ),
        child: Container(
          width: size * 0.34,
          height: size * 0.34,
          decoration: BoxDecoration(color: accentColor, shape: BoxShape.circle),
        ),
      ),
      WeeklyConsistencyStatus.belowTarget => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: warningColor.withValues(alpha: 0.14),
          borderRadius: radius,
          border: Border.all(color: warningColor, width: 1.5),
        ),
        child: Icon(Icons.remove_rounded, size: iconSize, color: warningColor),
      ),
      WeeklyConsistencyStatus.notScheduled => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: radius,
        ),
        child: Container(
          width: size * 0.22,
          height: size * 0.22,
          decoration: BoxDecoration(
            color: colors.outline.withValues(alpha: 0.38),
            shape: BoxShape.circle,
          ),
        ),
      ),
      WeeklyConsistencyStatus.missed => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: errorColor.withValues(alpha: 0.1),
          borderRadius: radius,
          border: Border.all(
            color: errorColor.withValues(alpha: 0.72),
            width: 1.3,
          ),
        ),
        child: Icon(
          Icons.close_rounded,
          size: iconSize * 0.9,
          color: errorColor.withValues(alpha: 0.85),
        ),
      ),
      WeeklyConsistencyStatus.upcoming => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.primary.withValues(alpha: 0.06),
          borderRadius: radius,
          border: Border.all(
            color: colors.primary.withValues(alpha: 0.55),
            width: 1.2,
          ),
        ),
        child: Container(
          width: size * 0.26,
          height: size * 0.26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: colors.primary.withValues(alpha: 0.8),
              width: 1.4,
            ),
          ),
        ),
      ),
      WeeklyConsistencyStatus.notRecorded => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.65),
            width: 1,
          ),
        ),
        child: Container(
          width: size * 0.34,
          height: 2,
          decoration: BoxDecoration(
            color: colors.outline.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(AppRadii.pill),
          ),
        ),
      ),
      WeeklyConsistencyStatus.partial => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: radius,
          border: Border.all(
            color: warningColor.withValues(alpha: 0.65),
            width: 1,
          ),
        ),
        child: Icon(
          Icons.more_horiz_rounded,
          size: iconSize,
          color: colors.onSurfaceVariant,
        ),
      ),
      WeeklyConsistencyStatus.unavailable => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.75),
          borderRadius: radius,
        ),
        child: Icon(
          Icons.block_rounded,
          size: iconSize * 0.85,
          color: colors.onSurfaceVariant.withValues(alpha: 0.75),
        ),
      ),
    };

    if (!isBonus) return baseMark;

    final badgeSize = size >= 20 ? 9.0 : 6.0;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          baseMark,
          Positioned(
            top: -badgeSize * 0.25,
            right: -badgeSize * 0.25,
            child: Container(
              width: badgeSize,
              height: badgeSize,
              decoration: BoxDecoration(
                color: colors.secondary,
                shape: BoxShape.circle,
                border: Border.all(color: colors.surfaceContainer, width: 1.2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConsistencyLegendItem extends StatelessWidget {
  const _ConsistencyLegendItem({
    required this.status,
    required this.label,
    required this.accentColor,
    required this.successColor,
    required this.onSuccessColor,
    required this.warningColor,
    required this.errorColor,
    this.isBonus = false,
  });

  final WeeklyConsistencyStatus status;
  final String label;
  final Color accentColor;
  final Color successColor;
  final Color onSuccessColor;
  final Color warningColor;
  final Color errorColor;
  final bool isBonus;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _ConsistencyStatusMark(
        status: status,
        size: 14,
        accentColor: accentColor,
        successColor: successColor,
        onSuccessColor: onSuccessColor,
        warningColor: warningColor,
        errorColor: errorColor,
        isBonus: isBonus,
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ],
  );
}

String _consistencyCellSemantic(
  WeeklyConsistencyRow row,
  WeeklyConsistencyCell cell, {
  HomeDashboardWeeklyDay? trainingDay,
}) {
  final missingText = switch (row.kind) {
    WeeklyConsistencyRowKind.training => 'no workouts recorded',
    WeeklyConsistencyRowKind.nutrition => 'no meals recorded',
    WeeklyConsistencyRowKind.steps => 'not recorded',
    WeeklyConsistencyRowKind.hydration => 'not recorded',
    WeeklyConsistencyRowKind.weight => 'not measured',
  };
  final base = switch (cell.status) {
    WeeklyConsistencyStatus.unavailable => 'unavailable',
    WeeklyConsistencyStatus.partial => 'not fully loaded',
    WeeklyConsistencyStatus.notScheduled => 'rest day',
    WeeklyConsistencyStatus.missed => 'missed, scheduled',
    WeeklyConsistencyStatus.upcoming => 'upcoming, scheduled',
    WeeklyConsistencyStatus.notRecorded => missingText,
    WeeklyConsistencyStatus.recorded =>
      cell.value == null
          ? 'recorded'
          : row.kind == WeeklyConsistencyRowKind.weight
          ? '${cell.value!.toDouble().toStringAsFixed(1)} kg'
          : '${_exactChartValue(cell.value!)} ${row.unitLabel}',
    WeeklyConsistencyStatus.goalMet =>
      cell.value == null
          ? 'goal met'
          : '${_exactChartValue(cell.value!)} ${row.unitLabel}, goal met',
    WeeklyConsistencyStatus.belowTarget =>
      cell.value == null
          ? 'below goal'
          : '${_exactChartValue(cell.value!)} ${row.unitLabel}, below goal',
  };
  final withBonus = cell.isBonus && cell.isRecorded ? '$base, bonus' : base;
  final estimatedStrength = row.kind == WeeklyConsistencyRowKind.training
      ? trainingDay?.estimatedStrengthDurationSeconds
      : null;
  if (estimatedStrength != null && estimatedStrength > 0) {
    return '$withBonus, estimated strength ~${_formatDurationSeconds(estimatedStrength)} excluded from recorded total';
  }
  return withBonus;
}

enum _StatKind { value, missing, unavailable }

class _StatDisplay {
  const _StatDisplay._(this.text, this.kind);

  factory _StatDisplay.value(String text) =>
      _StatDisplay._(text, _StatKind.value);

  factory _StatDisplay.estimatedOnly() =>
      const _StatDisplay._('Estimated only', _StatKind.missing);

  factory _StatDisplay.missing({required bool partial}) => _StatDisplay._(
    partial ? 'No confirmed records' : 'Not recorded',
    _StatKind.missing,
  );

  factory _StatDisplay.unavailable() =>
      const _StatDisplay._('Unavailable', _StatKind.unavailable);

  final String text;
  final _StatKind kind;
}

class _ValueText extends StatelessWidget {
  const _ValueText({required this.display});

  final _StatDisplay display;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (display.kind == _StatKind.value) {
      return Text(
        display.text,
        style: AppTypography.metricCompact(theme.brightness),
      );
    }
    return Text(
      display.text,
      style: theme.textTheme.titleSmall?.copyWith(
        color: colors.onSurfaceVariant,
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

String _formatCompactDurationSeconds(int seconds) {
  if (seconds <= 0) return '0s';
  if (seconds < 60) return '${seconds}s';
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remSeconds = seconds % 60;
  if (hours > 0) {
    return minutes == 0 ? '${hours}h' : '${hours}h ${minutes}m';
  }
  return remSeconds == 0 ? '${minutes}m' : '${minutes}m ${remSeconds}s';
}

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
