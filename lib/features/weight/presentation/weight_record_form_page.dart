import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../profile/domain/profile_values.dart';
import '../../steps/presentation/step_notification_coordinator_scope.dart';
import '../domain/weight_record.dart';
import '../domain/weight_repository.dart';
import '../domain/weight_values.dart';
import 'weight_formatters.dart';

class WeightRecordFormPage extends StatefulWidget {
  const WeightRecordFormPage({
    required this.repository,
    this.record,
    this.weightUnit = WeightUnit.kg,
    super.key,
  });

  final WeightRecordRepository repository;
  final WeightRecord? record;
  final WeightUnit weightUnit;

  @override
  State<WeightRecordFormPage> createState() => _WeightRecordFormPageState();
}

class _WeightRecordFormPageState extends State<WeightRecordFormPage> {
  late final String _initialWeightText = widget.record == null
      ? ''
      : formatWeightInputInUnit(widget.record!.weightKg, widget.weightUnit);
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
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.lg,
      ),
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
    final firstDate = DateTime(1900);
    final initialDate = _date.isBefore(firstDate)
        ? firstDate
        : _date.isAfter(_today)
        ? _today
        : _date;
    final selected = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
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
    final unit = widget.weightUnit;
    final unitSuffix = weightUnitSuffix(unit);
    final unitName = weightUnitName(unit);
    final minAllowed = minWeightForUnit(unit);
    final maxAllowed = maxWeightForUnit(unit);
    final parsed = double.tryParse(_weight.text.trim());
    String? weightError;
    double? weightKg;
    if (parsed == null || !parsed.isFinite) {
      weightError = 'Enter a valid weight in $unitName.';
    } else if (parsed < minAllowed || parsed > maxAllowed) {
      weightError =
          'Weight must be from ${formatWeightValue(minAllowed)} to ${formatWeightValue(maxAllowed)} $unitSuffix.';
    } else if (!hasAtMostTwoWeightDecimals(parsed)) {
      weightError = 'Use no more than two decimal places.';
    } else {
      try {
        weightKg = validateWeightKg(
          weightKgFromInput(parsed, unit),
          'weight_kg',
        );
      } on FormatException {
        weightError = 'Enter a valid weight in $unitName.';
      } on WeightValidationException {
        weightError =
            'Weight must be from ${formatWeightValue(minAllowed)} to ${formatWeightValue(maxAllowed)} $unitSuffix.';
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
      draft = WeightRecordDraft(weightKg: weightKg!, measuredOn: _date);
    } on WeightValidationException {
      setState(() => _weightError = 'Enter a valid weight in $unitName.');
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final record = widget.record;
    final WeightResult<WeightRecord> result;
    try {
      result = record == null
          ? await widget.repository.create(draft)
          : await widget.repository.update(
              record.id,
              draft,
              expectedUpdatedAt: record.updatedAt,
            );
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = _message(WeightFailureKind.unexpected);
      });
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (result is WeightFailure<WeightRecord>) {
      final message = _message(result.kind);
      setState(() => _saveError = message);
      return;
    }
    StepNotificationCoordinatorScope.refreshMetricsIfPresent(context);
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isEditing = widget.record != null;
    final canDismiss = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final dateLabel = MaterialLocalizations.of(context).formatMediumDate(_date);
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentCompact,
                ),
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionHeader(
                        title: 'Record a measurement',
                        subtitle: widget.weightUnit == WeightUnit.lb
                            ? 'Enter your weight in pounds. Values are stored in kilograms. Enter today or a past date.'
                            : 'Measurements are stored in kilograms. Enter today or a past date.',
                        leading: ExcludeSemantics(
                          child: Icon(
                            Icons.monitor_weight_outlined,
                            color: colors.primary,
                            size: AppIconSizes.standard,
                          ),
                        ),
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
                        decoration: InputDecoration(
                          labelText: 'Weight',
                          suffixText: weightUnitSuffix(widget.weightUnit),
                          helperText: widget.weightUnit == WeightUnit.lb
                              ? 'Enter ${formatWeightValue(minWeightForUnit(widget.weightUnit))}–${formatWeightValue(maxWeightForUnit(widget.weightUnit))} lb (up to two decimal places).'
                              : 'Enter up to two decimal places.',
                          helperMaxLines: 3,
                          errorText: _weightError,
                          errorMaxLines: 3,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      OutlinedButton(
                        key: const Key('weight_record_choose_date'),
                        onPressed: _saving ? null : _chooseDate,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(
                            AppSizes.minimumTapTarget,
                            AppSizes.buttonHeight,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          alignment: AlignmentDirectional.centerStart,
                        ),
                        child: Row(
                          children: [
                            const ExcludeSemantics(
                              child: Icon(
                                Icons.calendar_today_outlined,
                                size: AppIconSizes.standard,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Measurement date',
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    dateLabel,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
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
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.error,
                            ),
                          ),
                        ),
                      ],
                      if (_saveError != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        _WeightRecordErrorBanner(message: _saveError!),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      AppActionButton(
                        key: const Key('weight_record_save'),
                        label: _saving
                            ? 'Saving…'
                            : (isEditing ? 'Save changes' : 'Save measurement'),
                        isLoading: _saving,
                        expand: true,
                        onPressed: _saving ? null : _save,
                      ),
                      const SizedBox(height: AppSpacing.xs),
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
        ),
      ),
    );
  }
}

class _WeightRecordErrorBanner extends StatelessWidget {
  const _WeightRecordErrorBanner({required this.message});

  final String message;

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
          child: Row(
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
                  key: const Key('weight_record_save_error'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onErrorContainer,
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
