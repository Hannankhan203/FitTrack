import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/weight_goal.dart';
import '../domain/weight_repository.dart';
import '../domain/weight_values.dart';

class WeightGoalFormPage extends StatefulWidget {
  const WeightGoalFormPage({required this.repository, this.goal, super.key});

  final WeightGoalRepository repository;
  final WeightGoal? goal;

  @override
  State<WeightGoalFormPage> createState() => _WeightGoalFormPageState();
}

class _WeightGoalFormPageState extends State<WeightGoalFormPage> {
  late final TextEditingController _target = TextEditingController(
    text: widget.goal?.targetWeightKg.toStringAsFixed(2) ?? '',
  );
  late DateTime _goalDate = widget.goal?.goalCreatedOn ?? _today;
  String? _targetError;
  String? _dateError;
  String? _saveError;
  bool _saving = false;

  static DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    _target.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _goalDate,
      firstDate: DateTime(1900),
      lastDate: _today,
      helpText: 'Select goal creation date',
    );
    if (selected != null && mounted) {
      setState(() {
        _goalDate = DateTime(selected.year, selected.month, selected.day);
        _dateError = null;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final parsed = double.tryParse(_target.text.trim());
    String? targetError;
    if (parsed == null || !parsed.isFinite) {
      targetError = 'Enter a valid target weight in kilograms.';
    } else if (parsed < minWeightKg || parsed > maxWeightKg) {
      targetError = 'Target must be from 0.01 to 1,000 kg.';
    } else {
      try {
        validateWeightKg(parsed, 'target_weight_kg');
      } on WeightValidationException {
        targetError = 'Use no more than two decimal places.';
      }
    }
    String? dateError;
    try {
      validateWeightGoalDate(_goalDate);
    } on WeightValidationException {
      dateError = 'Choose today or an earlier goal creation date.';
    }
    if (targetError != null || dateError != null) {
      setState(() {
        _targetError = targetError;
        _dateError = dateError;
        _saveError = null;
      });
      return;
    }

    late final WeightGoalDraft draft;
    try {
      draft = WeightGoalDraft(
        targetWeightKg: parsed!,
        goalCreatedOn: _goalDate,
      );
    } on WeightValidationException {
      setState(() => _targetError = 'Enter a valid target weight.');
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final goal = widget.goal;
    final result = goal == null
        ? await widget.repository.create(draft)
        : await widget.repository.update(
            goal.id,
            draft,
            expectedUpdatedAt: goal.updatedAt,
          );
    if (!mounted) return;
    setState(() => _saving = false);
    if (result is WeightFailure<WeightGoal>) {
      setState(() => _saveError = _message(result.kind));
      return;
    }
    Navigator.of(context).pop(true);
  }

  String _message(WeightFailureKind kind) => switch (kind) {
    WeightFailureKind.unauthenticated => 'Sign in again to save your goal.',
    WeightFailureKind.ownershipMismatch || WeightFailureKind.permissionDenied =>
      'This goal is unavailable for the current account.',
    WeightFailureKind.notFound =>
      'This goal no longer exists. Refresh and try again.',
    WeightFailureKind.invalidData =>
      'The goal data was rejected. Check the target and date.',
    WeightFailureKind.conflict =>
      'This goal changed elsewhere. Close this form, refresh, and edit again.',
    WeightFailureKind.unavailable || WeightFailureKind.unexpected =>
      'Your goal could not be saved. Your entry is still here; please retry.',
  };

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.goal != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Edit weight goal' : 'Set weight goal'),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                Text(
                  'Choose your own target',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                const Text(
                  'Goals can support weight gain or weight loss. FitTrack will not choose a target for you.',
                ),
                const SizedBox(height: AppSpacing.lg),
                TextField(
                  key: const Key('weight_goal_target'),
                  controller: _target,
                  autofocus: !isEditing,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: false,
                  ),
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() => _targetError = null),
                  onSubmitted: (_) => _save(),
                  decoration: const InputDecoration(
                    labelText: 'Target weight',
                    suffixText: 'kg',
                    helperText: 'Enter up to two decimal places.',
                  ).copyWith(errorText: _targetError),
                ),
                const SizedBox(height: AppSpacing.md),
                OutlinedButton.icon(
                  key: const Key('weight_goal_choose_date'),
                  onPressed: _saving ? null : _chooseDate,
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(
                    'Goal creation date: ${MaterialLocalizations.of(context).formatMediumDate(_goalDate)}',
                  ),
                ),
                if (_dateError != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _dateError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                if (_saveError != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _saveError!,
                      key: const Key('weight_goal_save_error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                FilledButton(
                  key: const Key('weight_goal_save'),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(isEditing ? 'Save goal' : 'Set goal'),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
