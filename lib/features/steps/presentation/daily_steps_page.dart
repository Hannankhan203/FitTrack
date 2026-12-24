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

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/step_goal.dart';
import '../domain/step_goal_progress.dart';
import 'daily_steps_history_page.dart';
import 'daily_steps_record_form_page.dart';
import 'daily_steps_repository_scope.dart';
import 'step_formatters.dart';
import 'step_goal_form_page.dart';

class DailyStepsPage extends StatefulWidget {
  const DailyStepsPage({this.repository, this.visible = true, super.key});

  final DailyStepsRepository? repository;
  final bool visible;

  @override
  State<DailyStepsPage> createState() => _DailyStepsPageState();
}

class _DailyStepsPageState extends State<DailyStepsPage> {
  DailyStepsRepository? _repository;
  DailyStepRecord? _record;
  StepGoal? _goal;
  bool _loading = true;
  String? _error;
  int _request = 0;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _repository ??=
        widget.repository ?? DailyStepsRepositoryScope.maybeOf(context);
    if (_request == 0) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final repository = _repository;
    if (repository == null) {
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
      setState(() {
        _loading = false;
        _error = _failureMessage(kind);
      });
      return;
    }
    if (goalResult case DailyStepsFailure<StepGoal?>(:final kind)) {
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
        builder: (_) => DailyStepsHistoryPage(repository: repository),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final repository = _repository;
    final progress = StepGoalProgress.calculate(
      recordedSteps: _record?.stepCount,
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
                            _SummaryCard(
                              record: _record,
                              goal: _goal,
                              progress: progress,
                              visible: widget.visible,
                            ),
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
    required this.record,
    required this.goal,
    required this.progress,
    required this.visible,
  });

  final DailyStepRecord? record;
  final StepGoal? goal;
  final StepGoalProgress progress;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final isDark = theme.brightness == Brightness.dark;
    final achievedColor = semantic?.success ?? colors.primary;
    final hasRecord = record != null;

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
          Text(
            hasRecord ? formatStepCount(record!.stepCount) : 'Not recorded',
            key: const Key('daily_steps_count'),
            style: hasRecord
                ? AppTypography.metricLarge(theme.brightness)
                      .copyWith(color: colors.primary)
                : theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onSurfaceVariant,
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
              child: LinearProgressIndicator(
                key: const Key('daily_steps_progress_indicator'),
                value: progress.visualProgress,
                minHeight: 10,
                backgroundColor: colors.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(
                  progress.goalReached ? achievedColor : colors.primary,
                ),
                borderRadius: BorderRadius.circular(AppRadii.compact),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (!progress.hasRecord)
              Text(
                'Progress will appear after recording today’s steps.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else if (progress.goalReached)
              Row(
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
                    child: Text(
                      'Daily goal reached · ${progress.achievedPercent!.toStringAsFixed(0)}% achieved',
                      key: const Key('daily_steps_goal_complete'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: achievedColor,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              )
            else
              Text(
                '${formatStepCount(progress.remainingSteps!)} steps remaining · ${progress.achievedPercent!.toStringAsFixed(0)}% achieved',
                key: const Key('daily_steps_remaining'),
                style: theme.textTheme.bodyMedium?.copyWith(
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

String _formatDate(BuildContext context, DateTime localDate) =>
    MaterialLocalizations.of(context).formatFullDate(localDate);
