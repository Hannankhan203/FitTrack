import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/constants/safe_integer.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../workouts/domain/workout_models.dart';
import '../../workout_reminders/presentation/workout_reminder_scope.dart';
import '../domain/cardio_activity.dart';
import '../domain/cardio_activity_repository.dart';
import 'cardio_repository_scope.dart';

/// Manual create/edit form. All values are validated again by the domain model.
class CardioActivityFormPage extends StatefulWidget {
  const CardioActivityFormPage({
    this.repository,
    this.activityId,
    this.clock,
    super.key,
  });

  final CardioActivityRepository? repository;
  final String? activityId;
  final DateTime Function()? clock;

  @override
  State<CardioActivityFormPage> createState() => _CardioActivityFormPageState();
}

class _CardioActivityFormPageState extends State<CardioActivityFormPage> {
  static const _maxCalories = 2147483647;

  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _hours = TextEditingController(text: '0');
  final _minutes = TextEditingController(text: '0');
  final _seconds = TextEditingController(text: '0');
  final _distance = TextEditingController();
  final _calories = TextEditingController();
  final _notes = TextEditingController();

  CardioActivityRepository? _repository;
  CardioActivityType _activityType = CardioActivityType.running;
  WorkoutExerciseReference? _exerciseReference;
  String? _exerciseNameSnapshot;
  late DateTime _activityAt;
  bool _started = false;
  bool _loading = false;
  bool _saving = false;
  bool _notFound = false;
  String? _pageError;
  String? _durationError;
  String? _activityAtError;

  DateTime _now() => (widget.clock?.call() ?? DateTime.now()).toLocal();

  @override
  void initState() {
    super.initState();
    _activityAt = _now();
    _loading = widget.activityId != null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _repository = widget.repository ?? CardioRepositoryScope.maybeOf(context);
      if (widget.activityId != null && _repository != null) {
        _loadExisting();
      } else {
        setState(() => _loading = false);
      }
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _hours.dispose();
    _minutes.dispose();
    _seconds.dispose();
    _distance.dispose();
    _calories.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadExisting() async {
    final repository = _repository;
    final id = widget.activityId;
    if (repository == null || id == null) return;
    CardioResult<CardioActivity?> result;
    try {
      result = await repository.get(id);
    } on Object {
      result = const CardioFailure(CardioFailureKind.unexpected);
    }
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<CardioActivity?>(:final value):
        if (value == null) {
          setState(() {
            _loading = false;
            _notFound = true;
            _pageError = 'This cardio activity is no longer available.';
          });
          return;
        }
        _activityType = value.activityType;
        _exerciseReference = value.exerciseReference;
        _exerciseNameSnapshot = value.exerciseNameSnapshot;
        _activityAt = value.activityAt.toLocal();
        _title.text = value.title ?? '';
        _hours.text = '${value.durationSeconds ~/ 3600}';
        _minutes.text = '${(value.durationSeconds % 3600) ~/ 60}';
        _seconds.text = '${value.durationSeconds % 60}';
        _distance.text = value.distanceKm?.toString() ?? '';
        _calories.text = value.caloriesBurnedKcal?.toString() ?? '';
        _notes.text = value.notes ?? '';
        setState(() => _loading = false);
      case CardioFailure<CardioActivity?>(:final kind):
        setState(() {
          _loading = false;
          _notFound = kind == CardioFailureKind.notFound;
          _pageError = _failureMessage(kind);
        });
    }
  }

  String _failureMessage(CardioFailureKind kind) => switch (kind) {
    CardioFailureKind.unauthenticated =>
      'Sign in again before saving cardio activities.',
    CardioFailureKind.permissionDenied || CardioFailureKind.ownershipMismatch =>
      'Your account changed. Reopen Cardio to continue.',
    CardioFailureKind.notFound =>
      'This cardio activity is no longer available.',
    CardioFailureKind.invalidData =>
      'The saved activity contains invalid data and cannot be edited.',
    CardioFailureKind.conflict =>
      'This activity changed elsewhere. Reopen it before trying again.',
    CardioFailureKind.unavailable || CardioFailureKind.unexpected =>
      'Cardio activities are temporarily unavailable. Please try again.',
  };

  String? _wholeNumber(String? value, String label, {int? max}) {
    if (value == null || value.trim().isEmpty) return null;
    final parsed = int.tryParse(value.trim());
    if (parsed == null) return 'Enter whole-number $label.';
    if (parsed < 0 || (max != null && parsed > max)) {
      return '$label must be between 0 and ${max ?? maxSafeJavaScriptInteger}.';
    }
    return null;
  }

  int? _readDurationSeconds() {
    final hours = int.tryParse(
      _hours.text.trim().isEmpty ? '0' : _hours.text.trim(),
    );
    final minutes = int.tryParse(
      _minutes.text.trim().isEmpty ? '0' : _minutes.text.trim(),
    );
    final seconds = int.tryParse(
      _seconds.text.trim().isEmpty ? '0' : _seconds.text.trim(),
    );
    if (hours == null ||
        minutes == null ||
        seconds == null ||
        minutes < 0 ||
        minutes > 59 ||
        seconds < 0 ||
        seconds > 59 ||
        hours < 0) {
      return null;
    }
    if (hours > (maxSafeJavaScriptInteger - minutes * 60 - seconds) ~/ 3600) {
      return null;
    }
    return hours * 3600 + minutes * 60 + seconds;
  }

  String? _componentValidator(String? value, String field) {
    final parsed = int.tryParse(
      value?.trim().isEmpty == true ? '0' : value?.trim() ?? '0',
    );
    if (parsed == null) return 'Enter whole-number $field.';
    if (parsed < 0) return '$field cannot be negative.';
    if (field == 'minutes' && parsed > 59) return 'Use 0 to 59 minutes.';
    if (field == 'seconds' && parsed > 59) return 'Use 0 to 59 seconds.';
    if (field == 'hours' && parsed > maxSafeJavaScriptInteger ~/ 3600) {
      return 'Hours value is too large.';
    }
    return null;
  }

  Future<void> _chooseDate() async {
    final today = _now();
    final selected = _activityAt;
    final selectedDay = DateTime(selected.year, selected.month, selected.day);
    final todayDay = DateTime(today.year, today.month, today.day);
    final lastAllowed = selectedDay.isAfter(todayDay) ? selectedDay : todayDay;
    final date = await showDatePicker(
      context: context,
      initialDate: selectedDay,
      firstDate: DateTime(1900),
      lastDate: lastAllowed,
    );
    if (date == null || !mounted) return;
    setState(() {
      _activityAt = DateTime(
        date.year,
        date.month,
        date.day,
        selected.hour,
        selected.minute,
        selected.second,
      );
      _activityAtError = null;
    });
  }

  Future<void> _chooseTime() async {
    final selected = _activityAt;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(selected),
    );
    if (time == null || !mounted) return;
    setState(() {
      _activityAt = DateTime(
        selected.year,
        selected.month,
        selected.day,
        time.hour,
        time.minute,
      );
      _activityAtError = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    final validForm = _formKey.currentState?.validate() ?? false;
    final duration = _readDurationSeconds();
    final now = _now();
    final futureDate = _activityAt.isAfter(now);
    setState(() {
      _durationError = duration == null || duration <= 0
          ? 'Enter a positive duration.'
          : null;
      _activityAtError = futureDate
          ? 'Activity date and time cannot be in the future.'
          : null;
      _pageError = null;
    });
    if (!validForm || duration == null || duration <= 0 || futureDate) return;
    final repository = _repository;
    if (repository == null) {
      setState(() => _pageError = 'Cardio recording is unavailable.');
      return;
    }

    final distanceText = _distance.text.trim();
    final caloriesText = _calories.text.trim();
    final CardioActivityDraft draft;
    try {
      draft = CardioActivityDraft(
        activityType: _activityType,
        activityAt: _activityAt.toUtc(),
        durationSeconds: duration,
        distanceKm: distanceText.isEmpty ? null : double.parse(distanceText),
        caloriesBurnedKcal: caloriesText.isEmpty
            ? null
            : int.parse(caloriesText),
        title: _title.text,
        notes: _notes.text,
        exerciseReference: _exerciseReference,
        exerciseNameSnapshot: _exerciseNameSnapshot,
      );
    } on Object {
      setState(
        () => _pageError = 'Check the entered cardio values and try again.',
      );
      return;
    }
    setState(() => _saving = true);
    final activityId = widget.activityId;
    CardioResult<CardioActivity?> result;
    try {
      result = activityId == null
          ? await repository.create(draft)
          : await repository.update(activityId, draft);
    } on Object {
      result = const CardioFailure<CardioActivity?>(
        CardioFailureKind.unexpected,
      );
    }
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<CardioActivity?>(:final value):
        if (value != null) {
          if (activityId == null) {
            unawaited(
              WorkoutReminderScope.syncCompletionIfPresent(
                context,
                ownerUserId: value.ownerUserId,
                localDate: value.activityAt.toLocal(),
                knownCompleted: true,
              ),
            );
          } else {
            unawaited(
              WorkoutReminderScope.syncCompletionIfPresent(
                context,
                ownerUserId: value.ownerUserId,
              ),
            );
          }
        }
        setState(() => _saving = false);
        Navigator.of(context).pop(true);
      case CardioFailure<CardioActivity?>(:final kind):
        setState(() {
          _saving = false;
          _pageError = _failureMessage(kind);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final repository = _repository;
    final editing = widget.activityId != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit cardio activity' : 'Log cardio'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.pageContentReading,
            ),
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : repository == null
                ? const _UnavailableFormState(
                    message: 'An available account service is needed to save cardio activities.',
                  )
                : _notFound
                ? _UnavailableFormState(
                    message: _pageError ?? 'Activity not found.',
                  )
                : Form(
                    key: _formKey,
                    child: ListView(
                      key: const Key('cardio_activity_form_scroll'),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      children: [
                        const SectionHeader(title: 'Activity details'),
                        const SizedBox(height: AppSpacing.md),
                        if (editing &&
                            _exerciseReference != null &&
                            _exerciseNameSnapshot != null) ...[
                          AppCard(
                            key: const Key('cardio_linked_exercise_banner'),
                            color: surfaces?.raised ?? colors.surfaceContainer,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Linked library exercise',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  '$_exerciseNameSnapshot · ${_exerciseReference!.isCustom ? 'Custom' : 'Built-in'}',
                                  style: theme.textTheme.titleMedium,
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  'Saved exercise identity is kept when you edit this activity.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                TextButton.icon(
                                  key: const Key('clear_cardio_exercise_link'),
                                  onPressed: _saving
                                      ? null
                                      : () => setState(() {
                                          _exerciseReference = null;
                                          _exerciseNameSnapshot = null;
                                        }),
                                  icon: const ExcludeSemantics(
                                    child: Icon(
                                      Icons.link_off_outlined,
                                      size: AppIconSizes.standard,
                                    ),
                                  ),
                                  label: const Text('Clear library link'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        DropdownButtonFormField<CardioActivityType>(
                          key: const Key('cardio_activity_type'),
                          initialValue: _activityType,
                          isExpanded: true,
                          itemHeight: null,
                          decoration: const InputDecoration(
                            labelText: 'Activity type',
                          ),
                          items: [
                            for (final type in CardioActivityTypes.all)
                              DropdownMenuItem(
                                value: type,
                                child: Text(type.label),
                              ),
                          ],
                          onChanged: _saving
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() => _activityType = value);
                                  }
                                },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('cardio_title'),
                          controller: _title,
                          textCapitalization: TextCapitalization.sentences,
                          maxLength: 100,
                          decoration: const InputDecoration(
                            labelText: 'Title (optional)',
                            hintText: 'For example, Morning run',
                          ),
                          validator: (value) =>
                              (value?.trim().length ?? 0) > 100
                              ? 'Title must be 100 characters or fewer.'
                              : null,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _sectionLabel(context, 'Date and start time'),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final textScale = MediaQuery.textScalerOf(context)
                                .scale(1);
                            final stacked =
                                constraints.maxWidth < 360 || textScale >= 1.4;
                            final dateButton = OutlinedButton.icon(
                              key: const Key('cardio_choose_date'),
                              onPressed: _saving ? null : _chooseDate,
                              icon: const ExcludeSemantics(
                                child: Icon(
                                  Icons.calendar_today_outlined,
                                  size: AppIconSizes.standard,
                                ),
                              ),
                              label: Text(
                                MaterialLocalizations.of(context)
                                    .formatMediumDate(_activityAt),
                              ),
                            );
                            final timeButton = OutlinedButton.icon(
                              key: const Key('cardio_choose_time'),
                              onPressed: _saving ? null : _chooseTime,
                              icon: const ExcludeSemantics(
                                child: Icon(
                                  Icons.schedule_outlined,
                                  size: AppIconSizes.standard,
                                ),
                              ),
                              label: Text(
                                MaterialLocalizations.of(context)
                                    .formatTimeOfDay(
                                      TimeOfDay.fromDateTime(_activityAt),
                                    ),
                              ),
                            );
                            if (stacked) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  dateButton,
                                  const SizedBox(height: AppSpacing.sm),
                                  timeButton,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: dateButton),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(child: timeButton),
                              ],
                            );
                          },
                        ),
                        if (_activityAtError != null)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _activityAtError!,
                                key: const Key('cardio_activity_at_error'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.error,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: AppSpacing.md),
                        _sectionLabel(context, 'Duration'),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final textScale = MediaQuery.textScalerOf(context)
                                .scale(1);
                            final stacked =
                                constraints.maxWidth < 360 || textScale >= 1.4;
                            final hoursField = _durationField(
                              key: const Key('cardio_duration_hours'),
                              controller: _hours,
                              label: 'Hours',
                              validator: (value) =>
                                  _componentValidator(value, 'hours'),
                            );
                            final minutesField = _durationField(
                              key: const Key('cardio_duration_minutes'),
                              controller: _minutes,
                              label: 'Minutes',
                              validator: (value) =>
                                  _componentValidator(value, 'minutes'),
                            );
                            final secondsField = _durationField(
                              key: const Key('cardio_duration_seconds'),
                              controller: _seconds,
                              label: 'Seconds',
                              validator: (value) =>
                                  _componentValidator(value, 'seconds'),
                            );
                            if (stacked) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  hoursField,
                                  const SizedBox(height: AppSpacing.sm),
                                  minutesField,
                                  const SizedBox(height: AppSpacing.sm),
                                  secondsField,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: hoursField),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(child: minutesField),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(child: secondsField),
                              ],
                            );
                          },
                        ),
                        if (_durationError != null)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _durationError!,
                                key: const Key('cardio_duration_error'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.error,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('cardio_distance_km'),
                          controller: _distance,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Distance (km, optional)',
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return null;
                            }
                            final parsed = double.tryParse(value.trim());
                            if (parsed == null || !parsed.isFinite) {
                              return 'Enter a finite distance in kilometers.';
                            }
                            if (parsed < 0) {
                              return 'Distance cannot be negative.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('cardio_calories'),
                          controller: _calories,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Calories burned (kcal, optional)',
                            helperText:
                                'Enter a value only when manually recorded.',
                          ),
                          validator: (value) => _wholeNumber(
                            value,
                            'calories',
                            max: _maxCalories,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('cardio_notes'),
                          controller: _notes,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: 1000,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Notes (optional)',
                          ),
                          validator: (value) =>
                              (value?.trim().length ?? 0) > 1000
                              ? 'Notes must be 1000 characters or fewer.'
                              : null,
                        ),
                        if (_pageError != null) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Semantics(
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
                                        _pageError!,
                                        key: const Key('cardio_form_error'),
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: colors.onErrorContainer,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        FilledButton.icon(
                          key: const Key('save_cardio_activity'),
                          onPressed: _saving ? null : _save,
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
                          label: Text(_saving ? 'Saving…' : 'Save activity'),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        OutlinedButton(
                          key: const Key('cancel_cardio_activity'),
                          onPressed: _saving
                              ? null
                              : () => Navigator.of(context).pop(false),
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _durationField({
    required Key key,
    required TextEditingController controller,
    required String label,
    required String? Function(String?) validator,
  }) => TextFormField(
    key: key,
    controller: controller,
    keyboardType: TextInputType.number,
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(labelText: label),
    validator: validator,
  );
}

class _UnavailableFormState extends StatelessWidget {
  const _UnavailableFormState({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppSizes.pageContentCompact,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Semantics(
            liveRegion: true,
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
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: const Text('Back to Cardio'),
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
