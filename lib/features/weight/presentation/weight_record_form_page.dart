import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../domain/weight_record.dart';
import '../domain/weight_repository.dart';
import '../domain/weight_values.dart';

class WeightRecordFormPage extends StatefulWidget {
  const WeightRecordFormPage({
    required this.repository,
    this.record,
    super.key,
  });

  final WeightRecordRepository repository;
  final WeightRecord? record;

  @override
  State<WeightRecordFormPage> createState() => _WeightRecordFormPageState();
}

class _WeightRecordFormPageState extends State<WeightRecordFormPage> {
  late final TextEditingController _weight = TextEditingController(
    text: widget.record?.weightKg.toStringAsFixed(2) ?? '',
  );
  late DateTime _date = widget.record?.measuredOn ?? _today;
  String? _weightError;
  String? _dateError;
  String? _saveError;
  bool _saving = false;

  static DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    _weight.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1900),
      lastDate: _today,
      helpText: 'Select measurement date',
    );
    if (selected != null && mounted) {
      setState(() {
        _date = DateTime(selected.year, selected.month, selected.day);
        _dateError = null;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final parsed = double.tryParse(_weight.text.trim());
    String? weightError;
    if (parsed == null || !parsed.isFinite) {
      weightError = 'Enter a valid weight in kilograms.';
    } else if (parsed < minWeightKg || parsed > maxWeightKg) {
      weightError = 'Weight must be from 0.01 to 1,000 kg.';
    } else {
      try {
        validateWeightKg(parsed, 'weight_kg');
      } on WeightValidationException {
        weightError = 'Use no more than two decimal places.';
      }
    }
    String? dateError;
    try {
      validateWeightMeasurementDate(_date);
    } on WeightValidationException {
      dateError = 'Choose today or an earlier measurement date.';
    }
    if (weightError != null || dateError != null) {
      setState(() {
        _weightError = weightError;
        _dateError = dateError;
        _saveError = null;
      });
      return;
    }

    late final WeightRecordDraft draft;
    try {
      draft = WeightRecordDraft(weightKg: parsed!, measuredOn: _date);
    } on WeightValidationException {
      setState(() => _weightError = 'Enter a valid weight in kilograms.');
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final record = widget.record;
    final result = record == null
        ? await widget.repository.create(draft)
        : await widget.repository.update(
            record.id,
            draft,
            expectedUpdatedAt: record.updatedAt,
          );
    if (!mounted) return;
    setState(() => _saving = false);
    if (result is WeightFailure<WeightRecord>) {
      setState(() => _saveError = _message(result.kind));
      return;
    }
    Navigator.of(context).pop(true);
  }

  String _message(WeightFailureKind kind) => switch (kind) {
    WeightFailureKind.unauthenticated => 'Sign in again to save weight.',
    WeightFailureKind.ownershipMismatch || WeightFailureKind.permissionDenied =>
      'This weight record is unavailable for the current account.',
    WeightFailureKind.notFound =>
      'This weight record no longer exists. Refresh and try again.',
    WeightFailureKind.invalidData =>
      'The weight data was rejected. Check the value and date.',
    WeightFailureKind.conflict => 'This record changed elsewhere. Close this form, refresh, and edit again.',
    WeightFailureKind.unavailable || WeightFailureKind.unexpected =>
      'Weight could not be saved. Your entry is still here; please retry.',
  };

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.record != null;
    return Scaffold(
      appBar: AppBar(title: Text(isEditing ? 'Edit weight' : 'Log weight')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                Text(
                  'Record a measurement',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Measurements are stored in kilograms. A record can be entered for today or a past date.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextField(
                  key: const Key('weight_record_value'),
                  controller: _weight,
                  enabled: !_saving,
                  autofocus: !isEditing,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: false,
                  ),
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() => _weightError = null),
                  onSubmitted: _saving ? null : (_) => _save(),
                  decoration: const InputDecoration(
                    labelText: 'Weight',
                    suffixText: 'kg',
                    helperText: 'Enter up to two decimal places.',
                  ).copyWith(errorText: _weightError),
                ),
                const SizedBox(height: AppSpacing.md),
                OutlinedButton.icon(
                  key: const Key('weight_record_choose_date'),
                  onPressed: _saving ? null : _chooseDate,
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(
                    'Measurement date: ${MaterialLocalizations.of(context).formatMediumDate(_date)}',
                  ),
                ),
                if (_dateError != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      _dateError!,
                      key: const Key('weight_record_date_error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
                if (_saveError != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      _saveError!,
                      key: const Key('weight_record_save_error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                AppActionButton(
                  key: const Key('weight_record_save'),
                  label: _saving
                      ? 'Saving…'
                      : (isEditing ? 'Save changes' : 'Save measurement'),
                  isLoading: _saving,
                  expand: true,
                  onPressed: _saving ? null : _save,
                ),
                const SizedBox(height: AppSpacing.sm),
                AppActionButton(
                  label: 'Cancel',
                  variant: AppButtonVariant.text,
                  expand: true,
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
