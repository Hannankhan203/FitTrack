import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/step_goal.dart';
import '../domain/step_goal_progress.dart';
import 'daily_steps_history_page.dart';
import 'daily_steps_record_form_page.dart';
import 'daily_steps_repository_scope.dart';
import 'step_goal_form_page.dart';

class DailyStepsPage extends StatefulWidget {
  const DailyStepsPage({this.repository, super.key});

  final DailyStepsRepository? repository;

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
    final results = await Future.wait<Object>([
      repository.getForDate(_today),
      repository.getGoal(),
    ]);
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
                child: ListView(
                  key: const Key('daily_steps_scroll'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    Text(
                      _formatDate(context, _today),
                      key: const Key('daily_steps_today_date'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_loading)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: CircularProgressIndicator(
                            key: Key('daily_steps_loading'),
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
                      ),
                      const SizedBox(height: AppSpacing.md),
                      FilledButton.icon(
                        key: const Key('record_daily_steps'),
                        onPressed: _recordSteps,
                        icon: const Icon(Icons.edit_note),
                        label: Text(
                          _record == null
                              ? 'Record today’s steps'
                              : 'Update today’s steps',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      OutlinedButton.icon(
                        key: const Key('manage_step_goal'),
                        onPressed: _manageGoal,
                        icon: const Icon(Icons.flag_outlined),
                        label: Text(
                          _goal == null
                              ? 'Set daily goal'
                              : 'Manage daily goal',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextButton.icon(
                        key: const Key('open_step_history'),
                        onPressed: _openHistory,
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: const Text('Step history'),
                      ),
                    ],
                  ],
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
  });
  final DailyStepRecord? record;
  final StepGoal? goal;
  final StepGoalProgress progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Today’s steps', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.md),
            Text(
              record == null ? 'Not recorded' : '${record!.stepCount}',
              key: const Key('daily_steps_count'),
              style: theme.textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.primary,
              ),
            ),
            if (record == null)
              Text(
                'No step count has been recorded for today.',
                key: const Key('daily_steps_unrecorded'),
              ),
            const SizedBox(height: AppSpacing.md),
            if (goal == null)
              Text(
                'Set a daily step goal to see your remaining steps and goal progress.',
                key: const Key('daily_steps_no_goal'),
              )
            else ...[
              Text(
                'Daily goal · ${goal!.dailyTarget} steps',
                key: const Key('daily_steps_goal'),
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
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (!progress.hasRecord)
                const Text(
                  'Progress will appear after recording today’s steps.',
                )
              else if (progress.goalReached)
                Text(
                  'Daily goal reached · ${progress.achievedPercent!.toStringAsFixed(0)}% achieved',
                  key: const Key('daily_steps_goal_complete'),
                  style: TextStyle(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else
                Text(
                  '${progress.remainingSteps} steps remaining · ${progress.achievedPercent!.toStringAsFixed(0)}% achieved',
                  key: const Key('daily_steps_remaining'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        children: [
          Text(message, key: const Key('daily_steps_error')),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.onBack});
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 40),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Daily Steps is unavailable',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.sm),
          const Text('Step storage is not configured for this session.'),
          TextButton(onPressed: onBack, child: const Text('Back')),
        ],
      ),
    ),
  );
}

String _formatDate(BuildContext context, DateTime localDate) =>
    MaterialLocalizations.of(context).formatFullDate(localDate);
