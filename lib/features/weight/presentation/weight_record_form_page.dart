import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../domain/weight_record.dart';
import '../domain/weight_repository.dart';
import '../domain/weight_values.dart';
import 'weight_formatters.dart';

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
  late final String _initialWeightText = widget.record == null
      ? ''
      : formatWeightInput(widget.record!.weightKg);
  late final DateTime _initialDate = _normalizeDate(
    widget.record?.measuredOn ?? _today,
  );
  late final TextEditingController _weight = TextEditingController(
    text: _initialWeightText,
  );
  late DateTime _date = _initialDate;
  String? _weightError;
  String? _dateError;
  String? _saveError;
  bool _saving = false;
  bool _allowPop = false;
  bool _handlingPop = false;

  static DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static DateTime _normalizeDate(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool get _hasChanges {
    final weightText = _weight.text.trim();
    if (weightText != _initialWeightText) {
      final parsed = double.tryParse(weightText);
      final initialParsed = double.tryParse(_initialWeightText);
      if (parsed == null || initialParsed == null || !parsed.isFinite) {
        return true;
      }
      if ((parsed - initialParsed).abs() > 1e-6) {
        return true;
      }
    }
    return !_sameDay(_date, _initialDate);
  }

  @override
  void dispose() {
    _weight.dispose();
    super.dispose();
  }

  Future<bool?> _confirmDiscardChanges() => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Discard changes?'),
      content: const Text(
        'Your unsaved weight measurement edits will be lost.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Keep editing'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Discard'),
        ),
      ],
    ),
  );

  Future<void> _handlePop() async {
    if (_saving || _handlingPop || _allowPop) return;
    if (_hasChanges) {
      _handlingPop = true;
      final discard = await _confirmDiscardChanges();
      _handlingPop = false;
      if (discard != true || !mounted) return;
    }
    if (!mounted || !Navigator.of(context).canPop()) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).maybePop();
      if (mounted) setState(() => _allowPop = false);
    });
  }

  Future<void> _chooseDate() async {
    if (_saving) return;
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1900),
      lastDate: _today,
      helpText: 'Select measurement date',
    );
    if (selected != null && mounted) {
      setState(() {
        _date = _normalizeDate(selected);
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
    final canDismiss = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    return PopScope(
      canPop: _allowPop || (!_saving && !_hasChanges),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handlePop();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: canDismiss
              ? BackButton(
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).maybePop(),
                )
              : null,
          title: Text(isEditing ? 'Edit weight' : 'Log weight'),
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
                  onPressed: _saving ? null : _handlePop,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }
}
