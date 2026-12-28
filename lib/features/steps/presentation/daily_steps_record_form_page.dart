import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import 'automatic_step_tracker_controller.dart';
import 'automatic_step_tracker_scope.dart';

class DailyStepsRecordFormPage extends StatefulWidget {
  const DailyStepsRecordFormPage({
    required this.repository,
    required this.initialDate,
    this.requireExistingRecord = false,
    this.trackingController,
    super.key,
  });

  final DailyStepsRepository repository;
  final DateTime initialDate;
  final bool requireExistingRecord;
  final AutomaticStepTrackerController? trackingController;

  @override
  State<DailyStepsRecordFormPage> createState() =>
      _DailyStepsRecordFormPageState();
}

class _DailyStepsRecordFormPageState extends State<DailyStepsRecordFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _countController = TextEditingController();
  late DateTime _selectedDate;
  String? _recordId;
  DateTime? _recordUpdatedAt;
  String? _error;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  bool _loadFailed = false;
  int _loadRequest = 0;
  AutomaticStepTrackerController? _trackingController;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void initState() {
    super.initState();
    _selectedDate = _localDate(widget.initialDate);
    _loadSelectedDate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _trackingController =
        widget.trackingController ?? AutomaticStepTrackerScope.maybeOf(context);
  }

  DateTime _localDate(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  Future<void> _loadSelectedDate() async {
    final request = ++_loadRequest;
    setState(() {
      _loading = true;
      _error = null;
    });
    final DailyStepsResult<DailyStepRecord?> result;
    try {
      result = await widget.repository.getForDate(_selectedDate);
    } on Object {
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _loading = false;
        _error = _failureMessage(DailyStepsFailureKind.unexpected);
        _loadFailed = true;
      });
      return;
    }
    if (!mounted || request != _loadRequest) return;
    switch (result) {
      case DailyStepsSuccess<DailyStepRecord?>(:final value):
        if (value == null && widget.requireExistingRecord) {
          setState(() {
            _loading = false;
            _error = 'This saved record was removed. Reload the date or return to history.';
            _loadFailed = true;
          });
          return;
        }
        _recordId = value?.id;
        _recordUpdatedAt = value?.updatedAt;
        _countController.text = value?.stepCount.toString() ?? '';
        setState(() {
          _loading = false;
          _error = null;
          _dirty = false;
          _loadFailed = false;
        });
      case DailyStepsFailure<DailyStepRecord?>(:final kind):
        setState(() {
          _loading = false;
          _error = _failureMessage(kind);
          _loadFailed = true;
        });
    }
  }

  Future<void> _selectDate() async {
    if (_saving || _loading) return;
    final firstDate = DateTime(1900);
    final initialDate = _selectedDate.isBefore(firstDate)
        ? firstDate
        : _selectedDate.isAfter(_today)
        ? _today
        : _selectedDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: _today,
      helpText: 'Select step record date',
    );
    if (picked == null || !mounted) return;
    final next = _localDate(picked);
    if (next == _selectedDate) return;
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.lg,
          ),
          title: const Text('Change record date?'),
          content: const Text(
            'Changing the date reloads the saved count for that day and discards your current edits.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Change date'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    setState(() {
      _selectedDate = next;
      _recordId = null;
      _recordUpdatedAt = null;
      _dirty = false;
      _loadFailed = false;
    });
    await _loadSelectedDate();
  }

  String? _validateCount(String? raw) {
    final input = raw?.trim() ?? '';
    if (input.startsWith('-') && int.tryParse(input) != null) {
      return 'Step count cannot be negative.';
    }
    final value = RegExp(r'^\d+$').hasMatch(input) ? int.tryParse(input) : null;
    if (value == null) return 'Enter a whole-number step count.';
    if (value < 0) return 'Step count cannot be negative.';
    if (value > maxStepCount) return 'Step count is above the supported limit.';
    return null;
  }

  Future<void> _save() async {
    if (_saving ||
        _loading ||
        _loadFailed ||
        !_formKey.currentState!.validate()) {
      return;
    }
    final count = int.parse(_countController.text.trim());
    late final DailyStepRecordDraft draft;
    try {
      draft = DailyStepRecordDraft(
        calendarDate: _selectedDate,
        stepCount: count,
        source: StepRecordingSource.manual,
      );
    } on DailyStepsValidationException catch (error) {
      setState(
        () => _error = error.field == 'record_date'
            ? 'Future dates cannot be recorded.'
            : 'Check the entered step count.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final DailyStepsResult<DailyStepRecord> result;
    try {
      result = await widget.repository.saveForDate(
        draft,
        updateRecordId: _recordId,
        expectedUpdatedAt: _recordUpdatedAt,
      );
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _failureMessage(DailyStepsFailureKind.unexpected);
      });
      return;
    }
    if (!mounted) return;
    switch (result) {
      case DailyStepsSuccess<DailyStepRecord>(:final value):
        final tracker = _trackingController;
        if (tracker != null) {
          await tracker.notifyManualSaveSucceeded(value);
          if (!mounted) return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _recordId == null ? 'Step count saved.' : 'Step count updated.',
            ),
          ),
        );
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(true);
        } else {
          setState(() => _saving = false);
        }
      case DailyStepsFailure<DailyStepRecord>(:final kind):
        setState(() {
          _saving = false;
          _error = _failureMessage(kind);
        });
    }
  }

  String _failureMessage(DailyStepsFailureKind kind) => switch (kind) {
    DailyStepsFailureKind.unauthenticated =>
      'Sign in again before saving steps.',
    DailyStepsFailureKind.permissionDenied ||
    DailyStepsFailureKind.ownershipMismatch =>
      'Your account changed. Reopen this form to continue.',
    DailyStepsFailureKind.notFound =>
      'The saved record changed or was removed. Reload the date and try again.',
    DailyStepsFailureKind.invalidData =>
      'Check the date and whole-number step count.',
    DailyStepsFailureKind.conflict => 'A record for this date changed elsewhere. Reload the date before updating it.',
    DailyStepsFailureKind.unavailable || DailyStepsFailureKind.unexpected => 'Steps could not be saved right now. Your entry is still here; retry when ready.',
  };

  @override
  void dispose() {
    _countController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isEditing = widget.requireExistingRecord || _recordId != null;
    final dateLabel = MaterialLocalizations.of(context)
        .formatMediumDate(_selectedDate);
    return Scaffold(
      appBar: AppBar(title: Text(isEditing ? 'Update steps' : 'Record steps')),
      body: SafeArea(
        child: SingleChildScrollView(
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
                        title: isEditing
                            ? 'Update step record'
                            : 'Record daily steps',
                        subtitle: 'Enter a whole-number step count for today or a past date.',
                        leading: ExcludeSemantics(
                          child: Icon(
                            Icons.directions_walk_outlined,
                            color: colors.primary,
                            size: AppIconSizes.standard,
                          ),
                        ),
                      ),
                      if (_loading) ...[
                        const SizedBox(height: AppSpacing.md),
                        Semantics(
                          container: true,
                          liveRegion: true,
                          label: 'Loading step record',
                          child: const ExcludeSemantics(
                            child: LinearProgressIndicator(
                              key: Key('step_record_loading'),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      OutlinedButton.icon(
                        key: const Key('step_record_date'),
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
                        onPressed:
                            _saving || _loading || widget.requireExistingRecord
                            ? null
                            : _selectDate,
                        icon: const ExcludeSemantics(
                          child: Icon(
                            Icons.calendar_today_outlined,
                            size: AppIconSizes.standard,
                          ),
                        ),
                        label: Text(
                          'Date · $dateLabel',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        key: const Key('step_count_field'),
                        controller: _countController,
                        enabled: !_saving && !_loading,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: false,
                          signed: false,
                        ),
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(
                          labelText: 'Step count',
                          hintText: 'Enter today’s recorded steps',
                          helperText: 'Use a whole number. Zero is allowed.',
                          helperMaxLines: 3,
                          errorMaxLines: 3,
                        ),
                        validator: _validateCount,
                        onChanged: (_) => setState(() => _dirty = true),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      DropdownButtonFormField<StepRecordingSource>(
                        key: const Key('step_record_source'),
                        initialValue: StepRecordingSource.manual,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Recording source',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: StepRecordingSource.manual,
                            child: Text('Manual'),
                          ),
                        ],
                        onChanged: _saving || _loading ? null : (_) {},
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.errorContainer,
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                          _error!,
                                          key: const Key('step_record_error'),
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                color: colors.onErrorContainer,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (_error!.contains('Reload the date') ||
                                      _loadFailed) ...[
                                    const SizedBox(height: AppSpacing.sm),
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: AppActionButton(
                                        label:
                                            _error!.contains('Reload the date')
                                            ? 'Reload date'
                                            : 'Retry loading',
                                        leadingIcon: Icons.refresh,
                                        variant: AppButtonVariant.secondary,
                                        onPressed: _loading || _saving
                                            ? null
                                            : _loadSelectedDate,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      Semantics(
                        liveRegion: _saving,
                        label: _saving ? 'Saving step count' : null,
                        child: FilledButton.icon(
                          key: const Key('save_step_record'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(
                              AppSizes.minimumTapTarget,
                              AppSizes.buttonHeight,
                            ),
                          ),
                          onPressed: _saving || _loading || _loadFailed
                              ? null
                              : _save,
                          icon: _saving
                              ? const SizedBox.square(
                                  dimension: AppIconSizes.small,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const ExcludeSemantics(
                                  child: Icon(
                                    Icons.save_outlined,
                                    size: AppIconSizes.standard,
                                  ),
                                ),
                          label: Text(_saving ? 'Saving…' : 'Save steps'),
                        ),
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
