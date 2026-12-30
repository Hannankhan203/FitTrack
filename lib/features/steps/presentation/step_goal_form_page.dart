import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import '../domain/step_goal.dart';
import '../domain/step_goal_history_entry.dart';
import 'step_formatters.dart';
import 'step_notification_coordinator_scope.dart';

class StepGoalFormPage extends StatefulWidget {
  const StepGoalFormPage({required this.repository, super.key});
  final DailyStepsRepository repository;

  @override
  State<StepGoalFormPage> createState() => _StepGoalFormPageState();
}

class _StepGoalFormPageState extends State<StepGoalFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _targetController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _loadFailed = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_saving) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    final DailyStepsResult<StepGoal?> result;
    try {
      result = await widget.repository.getGoal();
    } on Object {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = _loadFailureMessage(DailyStepsFailureKind.unexpected);
        _loadFailed = true;
      });
      return;
    }
    if (!mounted || request != _request) return;
    switch (result) {
      case DailyStepsSuccess<StepGoal?>(:final value):
        _targetController.text = value?.dailyTarget.toString() ?? '';
        setState(() {
          _loading = false;
          _error = null;
          _loadFailed = false;
        });
      case DailyStepsFailure<StepGoal?>(:final kind):
        setState(() {
          _loading = false;
          _error = _loadFailureMessage(kind);
          _loadFailed = true;
        });
    }
  }

  String? _validateTarget(String? raw) {
    final input = raw?.trim() ?? '';
    final value = RegExp(r'^\d+$').hasMatch(input) ? int.tryParse(input) : null;
    if (value == null) return 'Enter a whole-number daily goal.';
    if (value < 1) return 'Your daily goal must be at least 1 step.';
    if (value > maxDailyStepGoal) {
      return 'The maximum daily goal is ${formatStepCount(maxDailyStepGoal)} steps.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving ||
        _loading ||
        _loadFailed ||
        !(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final target = int.parse(_targetController.text.trim());
    setState(() {
      _saving = true;
      _error = null;
    });
    final DailyStepsResult<StepGoal> result;
    try {
      result = await widget.repository.saveGoal(
        StepGoalDraft(dailyTarget: target),
      );
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _saveFailureMessage(DailyStepsFailureKind.unexpected);
      });
      return;
    }
    if (!mounted) return;
    switch (result) {
      case DailyStepsSuccess<StepGoal>():
        final repo = widget.repository;
        if (repo is StepGoalHistoryRepository) {
          final now = DateTime.now();
          final localToday = DateTime(now.year, now.month, now.day);
          final DailyStepsResult<StepGoalHistoryEntry> historyResult;
          try {
            historyResult = await repo.saveGoalHistory(
              StepGoalHistoryDraft(
                effectiveDate: localToday,
                dailyTarget: target,
              ),
            );
          } on Object {
            if (!mounted) return;
            setState(() {
              _saving = false;
              _error =
                  'Your current goal saved, but goal history could not be updated. Retry saving when connected.';
            });
            return;
          }
          if (!mounted) return;
          if (historyResult
              case DailyStepsFailure<StepGoalHistoryEntry>(:final kind)) {
            setState(() {
              _saving = false;
              _error =
                  'Your current goal saved, but goal history could not be updated. ${_saveFailureMessage(kind)}';
            });
            return;
          }
        }
        StepNotificationCoordinatorScope.refreshMetricsIfPresent(context);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Daily step goal saved.')),
          );
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(true);
        } else {
          setState(() => _saving = false);
        }
      case DailyStepsFailure<StepGoal>(:final kind):
        // Preserve the user's entered value and keep _loadFailed false so
        // they can retry saving directly without overwriting their input.
        setState(() {
          _saving = false;
          _error = _saveFailureMessage(kind);
        });
    }
  }

  String _loadFailureMessage(DailyStepsFailureKind kind) => switch (kind) {
    DailyStepsFailureKind.unauthenticated =>
      'Sign in again to load your daily step goal.',
    DailyStepsFailureKind.permissionDenied ||
    DailyStepsFailureKind.ownershipMismatch =>
      'Your account changed. Reopen goal management to load your goal.',
    DailyStepsFailureKind.notFound =>
      'Your saved goal could not be found. Retry loading to try again.',
    DailyStepsFailureKind.invalidData =>
      'Your saved goal could not be read. Retry loading to try again.',
    DailyStepsFailureKind.conflict =>
      'Your goal changed while loading. Retry loading to try again.',
    DailyStepsFailureKind.unavailable || DailyStepsFailureKind.unexpected =>
      'Your current goal could not be loaded. Retry loading when ready.',
  };

  String _saveFailureMessage(DailyStepsFailureKind kind) => switch (kind) {
    DailyStepsFailureKind.unauthenticated => 'Sign in again before saving your goal. Your entered value is still here.',
    DailyStepsFailureKind.permissionDenied ||
    DailyStepsFailureKind.ownershipMismatch => 'Your account changed. Reopen goal management to continue. Your entered value is still here.',
    DailyStepsFailureKind.invalidData =>
      'Enter a whole-number goal from 1 to ${formatStepCount(maxDailyStepGoal)} steps.',
    DailyStepsFailureKind.notFound => 'The goal could not be updated because it is no longer available. Your entered value is still here; retry when ready.',
    DailyStepsFailureKind.conflict => 'The goal changed elsewhere. Your entered value is still here; retry when ready.',
    DailyStepsFailureKind.unavailable || DailyStepsFailureKind.unexpected => 'The goal could not be saved. Your entered value is still here; retry when ready.',
  };

  @override
  void dispose() {
    _request++;
    _targetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final formattedMax = formatStepCount(maxDailyStepGoal);
    final formattedExample = formatStepCount(maxDailyStepGoal ~/ 2);
    return Scaffold(
      appBar: AppBar(title: const Text('Daily step goal')),
      body: SafeArea(
        child: SingleChildScrollView(
          key: const Key('step_goal_scroll'),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.pageContentCompact,
              ),
              child: Form(
                key: _formKey,
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionHeader(
                        title: 'Set your daily target',
                        subtitle: 'Choose a target that works for you. No goal is selected automatically.',
                        leading: ExcludeSemantics(
                          child: Icon(
                            Icons.flag_outlined,
                            color: colors.primary,
                            size: AppIconSizes.standard,
                          ),
                        ),
                      ),
                      if (_loading) ...[
                        const SizedBox(height: AppSpacing.md),
                        const AppLoadingIndicator(
                          key: Key('step_goal_loading'),
                          presentation: LoadingPresentation.inline,
                          message: 'Loading current goal…',
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        key: const Key('step_goal_field'),
                        controller: _targetController,
                        enabled: !_saving && !_loading && !_loadFailed,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: false,
                          signed: false,
                        ),
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _save(),
                        onChanged: (_) {
                          if (_error != null && !_loadFailed) {
                            setState(() => _error = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Steps per day',
                          hintText: 'For example, $formattedExample',
                          helperText:
                              'Enter 1–$formattedMax steps. The hint is an example, not a preset.',
                          helperMaxLines: 3,
                          errorMaxLines: 3,
                        ),
                        validator: _validateTarget,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        _StepGoalErrorBanner(
                          message: _error!,
                          onRetry: _loadFailed && !_loading ? _load : null,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      AppActionButton(
                        key: const Key('save_step_goal'),
                        label: _saving ? 'Saving…' : 'Save goal',
                        leadingIcon: Icons.flag_outlined,
                        isLoading: _saving,
                        expand: true,
                        onPressed: _saving || _loading || _loadFailed
                            ? null
                            : _save,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepGoalErrorBanner extends StatelessWidget {
  const _StepGoalErrorBanner({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.error_outline,
                      size: AppIconSizes.standard,
                      color: colors.onErrorContainer,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      message,
                      key: const Key('step_goal_error'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
              if (onRetry != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: AppActionButton(
                    key: const Key('retry_load_step_goal'),
                    label: 'Retry loading',
                    leadingIcon: Icons.refresh,
                    variant: AppButtonVariant.secondary,
                    onPressed: onRetry,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
