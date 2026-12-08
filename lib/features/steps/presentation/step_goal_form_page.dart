import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import '../domain/step_goal.dart';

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
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await widget.repository.getGoal();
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
          _error = _failureMessage(kind);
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
      return 'The maximum daily goal is $maxDailyStepGoal steps.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving ||
        _loading ||
        _loadFailed ||
        !_formKey.currentState!.validate()) {
      return;
    }
    final target = int.parse(_targetController.text.trim());
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await widget.repository.saveGoal(
      StepGoalDraft(dailyTarget: target),
    );
    if (!mounted) return;
    switch (result) {
      case DailyStepsSuccess<StepGoal>():
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Daily step goal saved.')));
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(true);
        } else {
          setState(() => _saving = false);
        }
      case DailyStepsFailure<StepGoal>(:final kind):
        setState(() {
          _saving = false;
          _error = _failureMessage(kind);
        });
    }
  }

  String _failureMessage(DailyStepsFailureKind kind) => switch (kind) {
    DailyStepsFailureKind.unauthenticated =>
      'Sign in again before saving your goal.',
    DailyStepsFailureKind.permissionDenied ||
    DailyStepsFailureKind.ownershipMismatch =>
      'Your account changed. Reopen goal management to continue.',
    DailyStepsFailureKind.invalidData =>
      'Enter a whole-number goal from 1 to $maxDailyStepGoal.',
    DailyStepsFailureKind.notFound =>
      'The saved goal is no longer available. Reload and try again.',
    DailyStepsFailureKind.conflict =>
      'The goal changed elsewhere. Reload before updating it.',
    DailyStepsFailureKind.unavailable || DailyStepsFailureKind.unexpected => 'The goal could not be saved. Your entered value is still here; retry when ready.',
  };

  @override
  void dispose() {
    _targetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Daily step goal')),
    body: SafeArea(
      child: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            if (_loading)
              const LinearProgressIndicator(key: Key('step_goal_loading')),
            const Text(
              'Choose a target that works for you. No goal is selected automatically.',
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              key: const Key('step_goal_field'),
              controller: _targetController,
              enabled: !_saving && !_loading,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: false,
                signed: false,
              ),
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: 'Steps per day',
                hintText: 'For example, ${maxDailyStepGoal ~/ 2}',
                helperText:
                    'Enter 1–$maxDailyStepGoal steps. The hint is an example, not a preset.',
                border: const OutlineInputBorder(),
              ),
              validator: _validateTarget,
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                _error!,
                key: const Key('step_goal_error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              TextButton(onPressed: _load, child: const Text('Retry loading')),
            ],
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              key: const Key('save_step_goal'),
              onPressed: _saving || _loading || _loadFailed ? null : _save,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.flag_outlined),
              label: Text(_saving ? 'Saving…' : 'Save goal'),
            ),
          ],
        ),
      ),
    ),
  );
}
