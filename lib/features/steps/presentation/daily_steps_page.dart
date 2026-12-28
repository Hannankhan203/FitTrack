import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/fit_track_animated_progress.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import '../domain/step_goal.dart';
import '../domain/step_goal_progress.dart';
import '../domain/step_notification_service.dart';
import '../domain/step_tracking_models.dart';
import 'automatic_step_tracker_controller.dart';
import 'automatic_step_tracker_scope.dart';
import 'daily_steps_history_page.dart';
import 'daily_steps_record_form_page.dart';
import 'daily_steps_repository_scope.dart';
import 'step_formatters.dart';
import 'step_goal_form_page.dart';
import 'step_notification_coordinator.dart';
import 'step_notification_coordinator_scope.dart';

class DailyStepsPage extends StatefulWidget {
  const DailyStepsPage({
    this.repository,
    this.trackingController,
    this.notificationCoordinator,
    this.visible = true,
    super.key,
  });

  final DailyStepsRepository? repository;
  final AutomaticStepTrackerController? trackingController;
  final StepNotificationCoordinator? notificationCoordinator;
  final bool visible;

  @override
  State<DailyStepsPage> createState() => _DailyStepsPageState();
}

class _DailyStepsPageState extends State<DailyStepsPage> {
  DailyStepsRepository? _repository;
  AutomaticStepTrackerController? _trackingController;
  StepNotificationCoordinator? _notificationCoordinator;
  DailyStepRecord? _record;
  StepGoal? _goal;
  bool _loading = true;
  String? _error;
  int _request = 0;

  DateTime? _renderedDate;
  double? _renderedSteps;
  double? _renderedVisualProgress;
  double? _renderedAchievedPercent;
  double? _renderedRemainingSteps;
  Color? _renderedProgressColor;
  bool? _renderedHasGoal;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  void _clearMotionBaselines() {
    _renderedDate = null;
    _renderedSteps = null;
    _renderedVisualProgress = null;
    _renderedAchievedPercent = null;
    _renderedRemainingSteps = null;
    _renderedProgressColor = null;
    _renderedHasGoal = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _repository ??=
        widget.repository ?? DailyStepsRepositoryScope.maybeOf(context);
    final nextTracker =
        widget.trackingController ?? AutomaticStepTrackerScope.maybeOf(context);
    if (!identical(_trackingController, nextTracker)) {
      _trackingController?.removeListener(_handleTrackingChanged);
      _trackingController = nextTracker;
      _trackingController?.addListener(_handleTrackingChanged);
    }
    final nextNotificationCoordinator =
        widget.notificationCoordinator ??
        StepNotificationCoordinatorScope.maybeOf(context);
    if (!identical(_notificationCoordinator, nextNotificationCoordinator)) {
      _notificationCoordinator?.removeListener(_handleTrackingChanged);
      _notificationCoordinator = nextNotificationCoordinator;
      _notificationCoordinator?.addListener(_handleTrackingChanged);
    }
    if (_request == 0) _load();
  }

  @override
  void didUpdateWidget(covariant DailyStepsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.trackingController, widget.trackingController)) {
      final nextTracker =
          widget.trackingController ??
          AutomaticStepTrackerScope.maybeOf(context);
      if (!identical(_trackingController, nextTracker)) {
        _trackingController?.removeListener(_handleTrackingChanged);
        _trackingController = nextTracker;
        _trackingController?.addListener(_handleTrackingChanged);
      }
    }
    if (!identical(
      oldWidget.notificationCoordinator,
      widget.notificationCoordinator,
    )) {
      final nextNotificationCoordinator =
          widget.notificationCoordinator ??
          StepNotificationCoordinatorScope.maybeOf(context);
      if (!identical(_notificationCoordinator, nextNotificationCoordinator)) {
        _notificationCoordinator?.removeListener(_handleTrackingChanged);
        _notificationCoordinator = nextNotificationCoordinator;
        _notificationCoordinator?.addListener(_handleTrackingChanged);
      }
    }
  }

  @override
  void dispose() {
    _notificationCoordinator?.removeListener(_handleTrackingChanged);
    _trackingController?.removeListener(_handleTrackingChanged);
    super.dispose();
  }

  void _handleTrackingChanged() {
    if (!mounted) return;
    setState(() {});
  }

  int? _resolveDisplayedSteps(DateTime today, AutomaticStepTrackingSnapshot? live) {
    final record = _record;
    if (live == null ||
        live.ownerUserId == null ||
        live.activeDate != stepsCalendarDate(today) ||
        live.todaySteps == null) {
      return record?.stepCount;
    }
    if (record == null) {
      return live.isEnabled &&
              live.todaySteps! > 0 &&
              (!live.isManualBaseline || live.lastSyncedUpdatedAt == null)
          ? live.todaySteps
          : null;
    }
    if (record.source == StepRecordingSource.manual) {
      final incrementedAfterManual =
          live.manualBaselineUpdatedAt != null &&
          live.manualBaselineUpdatedAt!.isAtSameMomentAs(record.updatedAt) &&
          live.todaySteps != record.stepCount;
      return incrementedAfterManual ? live.todaySteps : record.stepCount;
    }
    if (record.source == StepRecordingSource.device) {
      final isFresh =
          live.checkpointUpdatedAt != null &&
          !live.checkpointUpdatedAt!.isBefore(record.updatedAt) &&
          (live.lastSyncedUpdatedAt == null ||
              !record.updatedAt.isAfter(live.lastSyncedUpdatedAt!));
      return isFresh ? live.todaySteps : record.stepCount;
    }
    return record.stepCount;
  }

  String? _resolveDisplayedSourceLabel(
    DateTime today,
    AutomaticStepTrackingSnapshot? live,
  ) {
    final record = _record;
    if (record == null) {
      if (live != null &&
          live.ownerUserId != null &&
          live.activeDate == stepsCalendarDate(today) &&
          live.isEnabled &&
          live.todaySteps != null &&
          live.todaySteps! > 0 &&
          (!live.isManualBaseline || live.lastSyncedUpdatedAt == null)) {
        return 'Automatic device tracking';
      }
      return null;
    }
    if (record.source == StepRecordingSource.manual) {
      final incrementedAfterManual =
          live != null &&
          live.ownerUserId != null &&
          live.activeDate == stepsCalendarDate(today) &&
          live.manualBaselineUpdatedAt != null &&
          live.manualBaselineUpdatedAt!.isAtSameMomentAs(record.updatedAt) &&
          live.todaySteps != null &&
          live.todaySteps != record.stepCount;
      return incrementedAfterManual
          ? 'Automatic tracking from manual baseline'
          : 'Manual entry';
    }
    return switch (record.source) {
      StepRecordingSource.device => 'Automatic device tracking',
      StepRecordingSource.healthIntegration => 'Health integration',
      StepRecordingSource.manual => 'Manual entry',
    };
  }

  Future<void> _load() async {
    final request = ++_request;
    final repository = _repository;
    if (repository == null) {
      _clearMotionBaselines();
      setState(() {
        _loading = false;
        _error = null;
        _record = null;
        _goal = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final List<Object> results;
    try {
      results = await Future.wait<Object>([
        repository.getForDate(_today),
        repository.getGoal(),
      ]);
    } on Object {
      if (!mounted || request != _request) return;
      _clearMotionBaselines();
      setState(() {
        _loading = false;
        _error = _failureMessage(DailyStepsFailureKind.unexpected);
      });
      return;
    }
    if (!mounted || request != _request) return;
    final recordResult = results[0] as DailyStepsResult<DailyStepRecord?>;
    final goalResult = results[1] as DailyStepsResult<StepGoal?>;
    if (recordResult case DailyStepsFailure<DailyStepRecord?>(:final kind)) {
      _clearMotionBaselines();
      setState(() {
        _loading = false;
        _error = _failureMessage(kind);
      });
      return;
    }
    if (goalResult case DailyStepsFailure<StepGoal?>(:final kind)) {
      _clearMotionBaselines();
      setState(() {
        _loading = false;
        _error = _failureMessage(kind);
      });
      return;
    }
    setState(() {
      _record = (recordResult as DailyStepsSuccess<DailyStepRecord?>).value;
      _goal = (goalResult as DailyStepsSuccess<StepGoal?>).value;
      _loading = false;
      _error = null;
    });
  }

  String _failureMessage(DailyStepsFailureKind kind) => switch (kind) {
    DailyStepsFailureKind.unauthenticated =>
      'Sign in again to view your daily steps.',
    DailyStepsFailureKind.permissionDenied ||
    DailyStepsFailureKind.ownershipMismatch =>
      'Daily steps are unavailable for the current account.',
    DailyStepsFailureKind.notFound => 'This daily steps record is unavailable.',
    DailyStepsFailureKind.invalidData =>
      'Saved daily steps data could not be read.',
    DailyStepsFailureKind.conflict =>
      'Daily steps changed elsewhere. Retry to refresh.',
    DailyStepsFailureKind.unavailable || DailyStepsFailureKind.unexpected =>
      'Daily Steps is temporarily unavailable. Please retry.',
  };

  Future<void> _recordSteps() async {
    final repository = _repository;
    if (repository == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => DailyStepsRecordFormPage(
          repository: repository,
          initialDate: _today,
          trackingController: _trackingController,
        ),
      ),
    );
    if (mounted && saved == true) await _load();
  }

  Future<void> _manageGoal() async {
    final repository = _repository;
    if (repository == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => StepGoalFormPage(repository: repository),
      ),
    );
    if (mounted && saved == true) await _load();
  }

  Future<void> _openHistory() async {
    final repository = _repository;
    if (repository == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DailyStepsHistoryPage(
          repository: repository,
          trackingController: _trackingController,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final repository = _repository;
    final tracker = _trackingController;
    final liveSnapshot = tracker?.snapshot;
    final today = _today;
    final displayedSteps = _resolveDisplayedSteps(today, liveSnapshot);
    final displayedSourceLabel = _resolveDisplayedSourceLabel(
      today,
      liveSnapshot,
    );
    final progress = StepGoalProgress.calculate(
      recordedSteps: displayedSteps,
      goal: _goal?.dailyTarget,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily Steps'),
        actions: [
          if (repository != null)
            IconButton(
              key: const Key('refresh_daily_steps'),
              tooltip: 'Refresh steps',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: repository == null
            ? _Unavailable(onBack: () => Navigator.maybePop(context))
            : RefreshIndicator(
                onRefresh: _load,
                child: SingleChildScrollView(
                  key: const Key('daily_steps_scroll'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSizes.pageContentCompact,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _formatDate(context, _today),
                            key: const Key('daily_steps_today_date'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          if (_loading)
                            const Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: AppSpacing.xl,
                              ),
                              child: Center(
                                child: AppLoadingIndicator(
                                  key: Key('daily_steps_loading'),
                                  presentation: LoadingPresentation.page,
                                  message: 'Loading daily steps…',
                                ),
                              ),
                            )
                          else if (_error != null)
                            _ErrorCard(message: _error!, onRetry: _load)
                          else ...[
                            Builder(
                              builder: (context) {
                                final today = _today;
                                final hasSameDayBaseline =
                                    _renderedDate == today;
                                if (!hasSameDayBaseline) {
                                  _clearMotionBaselines();
                                }
                                final colors = Theme.of(context).colorScheme;
                                final semantic = Theme.of(context)
                                    .extension<AppSemanticColors>();
                                final achievedColor =
                                    semantic?.success ?? colors.primary;
                                final targetColor = progress.goalReached
                                    ? achievedColor
                                    : colors.primary;
                                final initialSteps =
                                    hasSameDayBaseline && displayedSteps != null
                                    ? _renderedSteps
                                    : null;
                                final initialProgress =
                                    hasSameDayBaseline && _goal != null
                                    ? (_renderedVisualProgress ??
                                          (_renderedHasGoal == false
                                              ? 0.0
                                              : null))
                                    : null;
                                final initialColor =
                                    hasSameDayBaseline && _goal != null
                                    ? (_renderedProgressColor ?? targetColor)
                                    : null;
                                final initialPercent =
                                    hasSameDayBaseline &&
                                        _goal != null &&
                                        progress.hasRecord
                                    ? _renderedAchievedPercent
                                    : null;
                                final initialRemaining =
                                    hasSameDayBaseline &&
                                        _goal != null &&
                                        progress.hasRecord &&
                                        !progress.goalReached
                                    ? _renderedRemainingSteps
                                    : null;

                                _renderedDate = today;
                                _renderedHasGoal = _goal != null;
                                _renderedProgressColor = _goal == null
                                    ? null
                                    : targetColor;
                                if (displayedSteps == null) {
                                  _renderedSteps = null;
                                  _renderedAchievedPercent = null;
                                  _renderedRemainingSteps = null;
                                }
                                if (_goal == null) {
                                  _renderedVisualProgress = null;
                                  _renderedAchievedPercent = null;
                                  _renderedRemainingSteps = null;
                                }

                                return _SummaryCard(
                                  date: today,
                                  displayedSteps: displayedSteps,
                                  sourceLabel: displayedSourceLabel,
                                  goal: _goal,
                                  progress: progress,
                                  visible: widget.visible,
                                  initialSteps: initialSteps,
                                  initialVisualProgress: initialProgress,
                                  initialProgressColor: initialColor,
                                  initialAchievedPercent: initialPercent,
                                  initialRemainingSteps: initialRemaining,
                                  onStepsChanged: (v) => _renderedSteps = v,
                                  onVisualProgressChanged: (v) =>
                                      _renderedVisualProgress = v,
                                  onAchievedPercentChanged: (v) =>
                                      _renderedAchievedPercent = v,
                                  onRemainingStepsChanged: (v) =>
                                      _renderedRemainingSteps = v,
                                );
                              },
                            ),
                            if (tracker != null && liveSnapshot != null) ...[
                              const SizedBox(height: AppSpacing.md),
                              _AutomaticTrackingCard(
                                snapshot: liveSnapshot,
                                notificationPermission:
                                    _notificationCoordinator?.cachedPermission,
                                isRequestingNotificationPermission:
                                    _notificationCoordinator
                                        ?.isRequestingPermission ??
                                    false,
                                onToggle: () => liveSnapshot.isEnabled
                                    ? tracker.disable()
                                    : tracker.enable(),
                                onRequestPermission: tracker.requestPermission,
                                onOpenSettings: tracker.openAppSettings,
                                onRefresh: tracker.refreshCapabilities,
                                onRequestNotificationPermission:
                                    _notificationCoordinator == null
                                    ? null
                                    : () => unawaited(
                                        _notificationCoordinator!
                                            .requestPermission(),
                                      ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            AppActionButton(
                              key: const Key('record_daily_steps'),
                              label: _record == null
                                  ? 'Record today’s steps'
                                  : 'Update today’s steps',
                              leadingIcon: Icons.edit_note,
                              expand: true,
                              onPressed: _recordSteps,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            AppActionButton(
                              key: const Key('manage_step_goal'),
                              label: _goal == null
                                  ? 'Set daily goal'
                                  : 'Manage daily goal',
                              leadingIcon: Icons.flag_outlined,
                              variant: AppButtonVariant.secondary,
                              expand: true,
                              onPressed: _manageGoal,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            AppActionButton(
                              key: const Key('open_step_history'),
                              label: 'Step history',
                              leadingIcon: Icons.calendar_month_outlined,
                              variant: AppButtonVariant.text,
                              expand: true,
                              onPressed: _openHistory,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.date,
    required this.displayedSteps,
    this.sourceLabel,
    required this.goal,
    required this.progress,
    required this.visible,
    this.initialSteps,
    this.initialVisualProgress,
    this.initialProgressColor,
    this.initialAchievedPercent,
    this.initialRemainingSteps,
    this.onStepsChanged,
    this.onVisualProgressChanged,
    this.onAchievedPercentChanged,
    this.onRemainingStepsChanged,
  });

  final DateTime date;
  final int? displayedSteps;
  final String? sourceLabel;
  final StepGoal? goal;
  final StepGoalProgress progress;
  final bool visible;
  final double? initialSteps;
  final double? initialVisualProgress;
  final Color? initialProgressColor;
  final double? initialAchievedPercent;
  final double? initialRemainingSteps;
  final ValueChanged<double>? onStepsChanged;
  final ValueChanged<double>? onVisualProgressChanged;
  final ValueChanged<double>? onAchievedPercentChanged;
  final ValueChanged<double>? onRemainingStepsChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final isDark = theme.brightness == Brightness.dark;
    final achievedColor = semantic?.success ?? colors.primary;
    final hasRecord = displayedSteps != null;
    final barColor = progress.goalReached ? achievedColor : colors.primary;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AmbientMotionHost(
            key: const Key('daily_steps_summary_motion_host'),
            visible: visible,
            duration: FitTrackMotion.ambientDrift,
            isolateRepaint: false,
            builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
              key: const Key('daily_steps_summary_motion_backdrop'),
              progress: sharedProgress,
              primaryStyle: FitTrackAmbientStyle.flowingLines,
              secondaryStyle: progress.goalReached
                  ? FitTrackAmbientStyle.energyPulse
                  : null,
              accentColor: progress.goalReached
                  ? achievedColor
                  : colors.primary,
              intensity: progress.goalReached ? 0.42 : 0.32,
              opacity: isDark ? 0.14 : 0.08,
              borderRadius: BorderRadius.circular(AppRadii.control),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              visible: visible,
              child: SectionHeader(
                title: 'Today’s steps',
                leading: ExcludeSemantics(
                  child: Icon(
                    Icons.directions_walk_outlined,
                    color: colors.primary,
                    size: AppIconSizes.standard,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          !hasRecord
              ? Text(
                  'Not recorded',
                  key: const Key('daily_steps_count'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                )
              : Semantics(
                  container: true,
                  label: formatStepCount(displayedSteps!),
                  excludeSemantics: true,
                  child: FitTrackAnimatedNumber(
                    key: const ValueKey('daily_steps_count_animated'),
                    value: displayedSteps!.toDouble(),
                    initialFromValue: initialSteps,
                    resetKey: date,
                    onValueChanged: onStepsChanged,
                    builder: (context, animatedSteps) => Text(
                      formatStepCount(animatedSteps.round()),
                      key: const Key('daily_steps_count'),
                      style: AppTypography.metricLarge(theme.brightness)
                          .copyWith(color: colors.primary),
                    ),
                  ),
                ),
          if (!hasRecord) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'No step count has been recorded for today.',
              key: const Key('daily_steps_unrecorded'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ] else if (sourceLabel != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              sourceLabel!,
              key: const Key('daily_steps_source_label'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Divider(
            height: 1,
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: AppSpacing.md),
          if (goal == null)
            Text(
              'Set a daily step goal to see your remaining steps and goal progress.',
              key: const Key('daily_steps_no_goal'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else ...[
            Text(
              'Daily goal · ${formatStepCount(goal!.dailyTarget)} steps',
              key: const Key('daily_steps_goal'),
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              label: progress.achievedPercent == null
                  ? 'Goal progress is unavailable until today’s steps are recorded.'
                  : '${progress.achievedPercent!.toStringAsFixed(0)} percent of daily step goal achieved',
              child: FitTrackAnimatedLinearProgress(
                indicatorKey: const Key('daily_steps_progress_indicator'),
                value: progress.visualProgress,
                initialFromValue: initialVisualProgress,
                initialFromColor: initialProgressColor,
                resetKey: date,
                minHeight: 10,
                backgroundColor: colors.surfaceContainerHighest,
                color: barColor,
                useValueColor: true,
                borderRadius: BorderRadius.circular(AppRadii.compact),
                onProgressChanged: onVisualProgressChanged,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            FitTrackAnimatedStateSwitch(
              child: !progress.hasRecord
                  ? Text(
                      'Progress will appear after recording today’s steps.',
                      key: const ValueKey('steps_status_unrecorded'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    )
                  : progress.goalReached
                  ? Row(
                      key: const ValueKey('steps_status_complete'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(
                          child: Icon(
                            Icons.check_circle_outline,
                            size: AppIconSizes.standard,
                            color: achievedColor,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Semantics(
                            label:
                                'Daily goal reached · ${progress.achievedPercent!.toStringAsFixed(0)}% achieved',
                            excludeSemantics: true,
                            child: FitTrackAnimatedNumber(
                              value: progress.achievedPercent!,
                              initialFromValue: initialAchievedPercent,
                              resetKey: date,
                              onValueChanged: onAchievedPercentChanged,
                              builder: (context, animatedPercent) => Text(
                                'Daily goal reached · ${animatedPercent.toStringAsFixed(0)}% achieved',
                                key: const Key('daily_steps_goal_complete'),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: achievedColor,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Semantics(
                      key: const ValueKey('steps_status_remaining'),
                      label:
                          '${formatStepCount(progress.remainingSteps!)} steps remaining · ${progress.achievedPercent!.toStringAsFixed(0)}% achieved',
                      excludeSemantics: true,
                      child: FitTrackAnimatedNumber(
                        value: progress.remainingSteps!.toDouble(),
                        initialFromValue: initialRemainingSteps,
                        resetKey: date,
                        onValueChanged: onRemainingStepsChanged,
                        builder: (context, animatedRemaining) =>
                            FitTrackAnimatedNumber(
                              value: progress.achievedPercent!,
                              initialFromValue: initialAchievedPercent,
                              resetKey: date,
                              onValueChanged: onAchievedPercentChanged,
                              builder: (context, animatedPercent) => Text(
                                '${formatStepCount(animatedRemaining.round())} steps remaining · ${animatedPercent.toStringAsFixed(0)}% achieved',
                                key: const Key('daily_steps_remaining'),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                      ),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppCard(
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.error_outline,
                        color: colors.onErrorContainer,
                        size: AppIconSizes.standard,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        message,
                        key: const Key('daily_steps_error'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AppActionButton(
                key: const Key('retry_daily_steps'),
                label: 'Retry',
                leadingIcon: Icons.refresh,
                variant: AppButtonVariant.secondary,
                onPressed: onRetry,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSizes.pageContentCompact,
          ),
          child: AppCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.cloud_off_outlined,
                    size: AppIconSizes.emptyState,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Semantics(
                  header: true,
                  child: Text(
                    'Daily Steps is unavailable',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Step storage is not configured for this session.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                AppActionButton(
                  label: 'Back',
                  variant: AppButtonVariant.secondary,
                  onPressed: onBack,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AutomaticTrackingCard extends StatelessWidget {
  const _AutomaticTrackingCard({
    required this.snapshot,
    this.notificationPermission,
    this.isRequestingNotificationPermission = false,
    required this.onToggle,
    required this.onRequestPermission,
    required this.onOpenSettings,
    required this.onRefresh,
    this.onRequestNotificationPermission,
  });

  final AutomaticStepTrackingSnapshot snapshot;
  final StepNotificationPermissionResult? notificationPermission;
  final bool isRequestingNotificationPermission;
  final VoidCallback onToggle;
  final VoidCallback onRequestPermission;
  final VoidCallback onOpenSettings;
  final VoidCallback onRefresh;
  final VoidCallback? onRequestNotificationPermission;

  String _statusLabel() {
    if (snapshot.isLoading || !snapshot.initialized) return 'Checking status…';
    if (!snapshot.capabilities.isSupported) return 'Sensor unavailable';
    if (snapshot.permissionState == StepPermissionState.permanentlyDenied) {
      return 'Permission denied';
    }
    if (!snapshot.permissionState.isAllowed && snapshot.isEnabled) {
      return 'Permission needed';
    }
    if (snapshot.isRolloverBlocked) return 'Sync pending';
    if (snapshot.status == StepTrackingStatus.error) return 'Unavailable';
    if (!snapshot.isEnabled) return 'Off';
    if (snapshot.isListening) return 'Active (foreground)';
    return 'Ready';
  }

  String _statusDetail() {
    if (snapshot.isLoading || !snapshot.initialized) {
      return 'Checking hardware step sensor and permission status.';
    }
    if (snapshot.errorMessage != null) return snapshot.errorMessage!;
    if (!snapshot.capabilities.isSupported) {
      return 'This device does not provide a supported step sensor. Manual step entry remains available.';
    }
    if (snapshot.permissionState == StepPermissionState.permanentlyDenied) {
      return 'Activity recognition permission is blocked. Open Settings to allow automatic step tracking.';
    }
    if (!snapshot.permissionState.isAllowed && snapshot.isEnabled) {
      return 'Allow activity recognition permission to count steps automatically while FitTrack is open.';
    }
    if (!snapshot.isEnabled) {
      return 'Automatic tracking is off. Enable it to count steps while FitTrack is open.';
    }
    final sensorName = switch (snapshot.activeSensor) {
      StepSensorKind.stepCounter => 'Step counter',
      StepSensorKind.stepDetector => 'Step detector',
      StepSensorKind.none => 'Step sensor',
    };
    if (snapshot.isListening) {
      return '$sensorName active while FitTrack is open.';
    }
    return '$sensorName ready. Tracking resumes when FitTrack is active.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final showDeviceTotal =
        snapshot.isEnabled &&
        snapshot.todaySteps != null &&
        (!snapshot.isManualBaseline || snapshot.lastSyncedUpdatedAt == null);
    final canRetry =
        snapshot.isRolloverBlocked ||
        snapshot.status == StepTrackingStatus.error ||
        (!snapshot.capabilities.isSupported && snapshot.initialized);

    return AppCard(
      key: const Key('automatic_steps_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Automatic tracking',
            leading: ExcludeSemantics(
              child: Icon(
                snapshot.isListening
                    ? Icons.sensors_rounded
                    : Icons.sensors_off_outlined,
                color: snapshot.isListening
                    ? colors.primary
                    : colors.onSurfaceVariant,
                size: AppIconSizes.standard,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _statusLabel(),
            key: const Key('automatic_steps_status'),
            style: theme.textTheme.titleSmall?.copyWith(
              color: snapshot.isListening
                  ? colors.primary
                  : colors.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _statusDetail(),
            key: const Key('automatic_steps_detail'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (showDeviceTotal) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Device-tracked today · ${formatStepCount(snapshot.todaySteps!)} steps',
              key: const Key('automatic_steps_device_total'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              AppActionButton(
                key: const Key('automatic_steps_toggle'),
                label: snapshot.isEnabled
                    ? 'Disable automatic tracking'
                    : 'Enable automatic tracking',
                variant: snapshot.isEnabled
                    ? AppButtonVariant.secondary
                    : AppButtonVariant.primary,
                isLoading: snapshot.isBusy,
                onPressed: snapshot.isBusy || snapshot.isLoading
                    ? null
                    : onToggle,
              ),
              if (snapshot.needsPermissionRequest && snapshot.isEnabled)
                AppActionButton(
                  key: const Key('automatic_steps_request_permission'),
                  label: 'Allow permission',
                  variant: AppButtonVariant.secondary,
                  onPressed: snapshot.isBusy ? null : onRequestPermission,
                ),
              if (snapshot.canOpenAppSettings)
                AppActionButton(
                  key: const Key('automatic_steps_open_settings'),
                  label: 'Open settings',
                  variant: AppButtonVariant.secondary,
                  onPressed: snapshot.isBusy ? null : onOpenSettings,
                ),
              if (canRetry)
                AppActionButton(
                  key: const Key('automatic_steps_refresh'),
                  label: snapshot.isRolloverBlocked
                      ? 'Retry sync'
                      : 'Refresh status',
                  variant: AppButtonVariant.text,
                  onPressed: snapshot.isBusy ? null : onRefresh,
                ),
            ],
          ),
          if (_shouldShowNotificationHint()) ...[
            const SizedBox(height: AppSpacing.md),
            Divider(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              _notificationPermissionDetail()!,
              key: const Key('automatic_steps_notification_detail'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (_canRequestNotificationRuntimePermission()) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppActionButton(
                  key: const Key('automatic_steps_notification_request'),
                  label: 'Allow notifications',
                  variant: AppButtonVariant.secondary,
                  isLoading: isRequestingNotificationPermission,
                  onPressed:
                      isRequestingNotificationPermission ||
                          onRequestNotificationPermission == null
                      ? null
                      : onRequestNotificationPermission,
                ),
              ),
            ] else if (!snapshot.canOpenAppSettings) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppActionButton(
                  key: const Key('automatic_steps_notification_open_settings'),
                  label: 'Open settings',
                  variant: AppButtonVariant.secondary,
                  onPressed: snapshot.isBusy ? null : onOpenSettings,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  bool _shouldShowNotificationHint() {
    final permission = notificationPermission;
    if (permission == null ||
        !snapshot.capabilities.isSupported ||
        !snapshot.isEnabled ||
        permission.canShowNotification) {
      return false;
    }
    return permission.state == StepNotificationPermissionState.denied ||
        permission.state == StepNotificationPermissionState.permanentlyDenied;
  }

  bool _canRequestNotificationRuntimePermission() {
    final permission = notificationPermission;
    return permission != null &&
        permission.state == StepNotificationPermissionState.denied &&
        permission.notificationsEnabled &&
        onRequestNotificationPermission != null;
  }

  String? _notificationPermissionDetail() {
    final permission = notificationPermission;
    if (permission == null) return null;
    if (permission.state == StepNotificationPermissionState.permanentlyDenied) {
      return 'Notifications are blocked for FitTrack. Enable them in Android app settings to keep a visible status notification while automatic step tracking is active. Step tracking still works without it.';
    }
    if (!permission.notificationsEnabled) {
      return 'Notifications are turned off in Android settings. Turn them on in app settings to keep a visible status notification while automatic step tracking is active. Step tracking still works without it.';
    }
    return 'Notification permission lets FitTrack keep a visible status notification while automatic step tracking is active. Step tracking still works without it.';
  }
}

String _formatDate(BuildContext context, DateTime localDate) =>
    MaterialLocalizations.of(context).formatFullDate(localDate);
