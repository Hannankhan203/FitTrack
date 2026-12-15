import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/constants/safe_integer.dart';
import '../../cardio/domain/cardio_activity_repository.dart';
import '../../cardio/domain/cardio_analytics.dart';
import '../../cardio/presentation/cardio_section_page.dart';
import '../../home/domain/home_dashboard.dart';
import '../../home/domain/home_dashboard_repository.dart';
import '../../profile/domain/profile_values.dart';
import '../domain/exercise.dart';
import '../domain/exercise_repository.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';

/// Manual strength logging plus read-only activity summaries. Cardio entry
/// reuses the existing cardio feature and repository.
class WorkoutLoggingPage extends StatefulWidget {
  const WorkoutLoggingPage({
    required this.exercises,
    required this.sessions,
    required this.history,
    required this.cardio,
    required this.dashboard,
    this.template,
    required this.onLibraryPressed,
    required this.onTemplatesPressed,
    super.key,
  });

  final ExerciseRepository exercises;
  final WorkoutSessionRepository? sessions;
  final WorkoutHistoryRepository? history;
  final CardioActivityRepository? cardio;
  final HomeDashboardRepository? dashboard;
  final WorkoutTemplate? template;
  final VoidCallback onLibraryPressed;
  final VoidCallback onTemplatesPressed;

  @override
  State<WorkoutLoggingPage> createState() => _WorkoutLoggingPageState();
}

class _WorkoutLoggingPageState extends State<WorkoutLoggingPage> {
  final _formKey = GlobalKey<FormState>();
  final List<_SetControllers> _sets = [
    _SetControllers(),
    _SetControllers(),
    _SetControllers(),
  ];
  final _durationMinutes = TextEditingController();
  final List<_TemplateLogEntry> _templateEntries = [];
  List<Exercise> _availableExercises = const [];
  List<WorkoutSession> _recent = const [];
  String? _categoryId;
  Exercise? _exercise;
  WeightUnit _unit = WeightUnit.kg;
  HomeDashboardDailySummary? _daily;
  HomeDashboardWeeklySummary? _weekly;
  bool _loadingDaily = true;
  bool _loadingWeekly = true;
  bool _loadingExercises = true;
  bool _loadingHistory = false;
  bool _saving = false;
  String? _summaryError;
  String? _historyError;
  String? _templateError;
  int _summaryGeneration = 0;
  int _historyGeneration = 0;

  @override
  void initState() {
    super.initState();
    _availableExercises = widget.exercises
        .getAllBuiltInExercises()
        .where((exercise) => exercise.type != ExerciseType.cardio)
        .toList();
    _loadCustomExercises();
    _refreshSummaries();
    _loadRecent();
  }

  @override
  void dispose() {
    _durationMinutes.dispose();
    for (final set in _sets) {
      set.dispose();
    }
    for (final entry in _templateEntries) {
      entry.dispose();
    }
    super.dispose();
  }

  List<Exercise> get _filteredExercises => _availableExercises
      .where(
        (exercise) => _categoryId == null || exercise.categoryId == _categoryId,
      )
      .toList();

  List<String> get _bodyParts => widget.exercises.categories
      .where(
        (category) => _availableExercises.any(
          (exercise) => exercise.categoryId == category.id,
        ),
      )
      .map((category) => category.id)
      .toList();

  String _categoryLabel(String id) {
    for (final category in widget.exercises.categories) {
      if (category.id == id) return category.displayName;
    }
    return id;
  }

  Future<void> _loadCustomExercises() async {
    final result = await widget.exercises.getCustomExercises();
    if (!mounted) return;
    if (result case ExerciseRepositorySuccess<List<Exercise>>(:final value)) {
      setState(() {
        _availableExercises = [
          ...widget.exercises.getAllBuiltInExercises().where(
            (exercise) => exercise.type != ExerciseType.cardio,
          ),
          ...value.where((exercise) => exercise.type != ExerciseType.cardio),
        ];
        _loadingExercises = false;
      });
    } else {
      setState(() => _loadingExercises = false);
    }
    if (widget.template != null) _prepareTemplateEntries();
  }

  void _prepareTemplateEntries() {
    final template = widget.template!;
    final entries = <_TemplateLogEntry>[];
    for (final planned in template.exercises) {
      final exercise = _availableExercises.where((candidate) {
        return candidate.id == planned.exercise.exerciseId &&
            (candidate.source == ExerciseSource.custom) ==
                planned.exercise.isCustom;
      }).firstOrNull;
      if (exercise == null) {
        _templateError ??= 'An exercise in this template is unavailable. The complete template is shown, but cannot be logged until every reference is available.';
      } else if (exercise.type == ExerciseType.cardio) {
        _templateError ??= 'This template includes cardio. Log cardio through the existing cardio workflow; the strength batch cannot silently omit it.';
      }
      entries.add(_TemplateLogEntry(planned, exercise));
    }
    if (template.exercises.isEmpty) {
      _templateError = 'This template has no exercises to log.';
    }
    setState(() {
      _templateEntries
        ..clear()
        ..addAll(entries);
    });
  }

  Future<void> _refreshSummaries() async {
    final generation = ++_summaryGeneration;
    final repository = widget.dashboard;
    if (repository == null) {
      setState(() {
        _daily = null;
        _weekly = null;
        _loadingDaily = false;
        _loadingWeekly = false;
        _summaryError = 'Activity summaries are unavailable.';
      });
      return;
    }
    setState(() {
      _loadingDaily = true;
      _loadingWeekly = true;
      _summaryError = null;
    });
    final today = DateTime.now();
    await Future.wait([
      _loadDailySummary(repository, today, generation),
      _loadWeeklySummary(repository, today, generation),
    ]);
  }

  Future<void> _loadDailySummary(
    HomeDashboardRepository repository,
    DateTime today,
    int generation,
  ) async {
    try {
      final result = await repository.loadDaily(today);
      if (!mounted || generation != _summaryGeneration) return;
      setState(() {
        _daily = result is HomeDashboardLoaded ? result.summary : null;
        _loadingDaily = false;
        if (_daily == null) {
          _summaryError = 'Today’s activity could not be loaded.';
        }
      });
    } catch (_) {
      if (!mounted || generation != _summaryGeneration) return;
      setState(() {
        _daily = null;
        _loadingDaily = false;
        _summaryError = 'Today’s activity could not be loaded.';
      });
    }
  }

  Future<void> _loadWeeklySummary(
    HomeDashboardRepository repository,
    DateTime today,
    int generation,
  ) async {
    try {
      final result = await repository.loadWeekly(today);
      if (!mounted || generation != _summaryGeneration) return;
      setState(() {
        _weekly = result is HomeDashboardWeeklyLoaded ? result.summary : null;
        _loadingWeekly = false;
        if (_weekly == null) {
          _summaryError = 'Weekly activity could not be loaded.';
        }
      });
    } catch (_) {
      if (!mounted || generation != _summaryGeneration) return;
      setState(() {
        _weekly = null;
        _loadingWeekly = false;
        _summaryError = 'Weekly activity could not be loaded.';
      });
    }
  }

  Future<void> _loadRecent() async {
    final history = widget.history;
    if (history == null) {
      setState(() {
        _recent = const [];
        _loadingHistory = false;
      });
      return;
    }
    final generation = ++_historyGeneration;
    setState(() {
      _loadingHistory = true;
      _historyError = null;
    });
    final result = await history.history(
      status: WorkoutSessionStatus.completed,
      limit: 50,
    );
    if (!mounted || generation != _historyGeneration) return;
    switch (result) {
      case WorkoutSuccess<List<WorkoutSession>>(:final value):
        setState(() {
          _recent = value.where((session) => session.isManualLog).toList();
          _loadingHistory = false;
        });
      case WorkoutFailure<List<WorkoutSession>>():
        setState(() {
          _historyError = 'Recent manual exercise logs could not be loaded.';
          _loadingHistory = false;
        });
    }
  }

  void _setCount(int count) {
    setState(() {
      while (_sets.length < count) {
        _sets.add(_SetControllers());
      }
      while (_sets.length > count) {
        _sets.removeLast().dispose();
      }
    });
  }

  void _changeUnit(WeightUnit? value) {
    if (value == null || value == _unit) return;
    setState(() {
      for (final set in _sets) {
        final old = double.tryParse(set.weight.text);
        if (old != null) {
          final kg = _unit == WeightUnit.kg ? old : old / 2.2046226218;
          set.weight.text = (value == WeightUnit.kg ? kg : kg * 2.2046226218)
              .toStringAsFixed(2);
        }
      }
      for (final entry in _templateEntries) {
        for (final set in entry.sets) {
          final old = double.tryParse(set.weight.text);
          if (old != null) {
            final kg = _unit == WeightUnit.kg ? old : old / 2.2046226218;
            set.weight.text = (value == WeightUnit.kg ? kg : kg * 2.2046226218)
                .toStringAsFixed(2);
          }
        }
      }
      _unit = value;
    });
  }

  Widget _durationField({required Key key, required String helper}) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sm),
    child: TextFormField(
      key: key,
      controller: _durationMinutes,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: 'Completed duration (minutes, optional)',
        helperText: helper,
        suffixText: 'min',
      ),
      validator: _optionalDurationMinutes,
    ),
  );

  int? _durationSecondsFromMinutes(String value) {
    final minutes = int.tryParse(value.trim());
    if (minutes == null) return null;
    return minutes * 60;
  }

  Future<void> _save() async {
    final repository = widget.sessions;
    if (_saving || repository == null) return;
    if (!_formKey.currentState!.validate() ||
        _exercise == null ||
        _categoryId == null) {
      if (_exercise == null || _categoryId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Choose an exercise to continue.')),
        );
      }
      return;
    }
    final weightMultiplier = _unit == WeightUnit.kg ? 1.0 : 1 / 2.2046226218;
    final draft = WorkoutManualExerciseDraft(
      exercise: WorkoutExerciseReference(
        exerciseId: _exercise!.id,
        isCustom: _exercise!.source == ExerciseSource.custom,
        ownerUserId: _exercise!.ownerUserId,
      ),
      exerciseName: _exercise!.name,
      recordedDurationSeconds: _durationSecondsFromMinutes(
        _durationMinutes.text,
      ),
      sets: [
        for (final set in _sets)
          WorkoutSetDraft(
            repetitions: int.parse(set.repetitions.text),
            weightKg: _canonicalKg(
              double.parse(set.weight.text) * weightMultiplier,
            ),
            isCompleted: true,
          ),
      ],
    );
    setState(() => _saving = true);
    final result = await repository.logManualExercise(draft);
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case WorkoutSuccess<WorkoutSession>(:final value):
        final durationLabel = _recordedDurationLabel(value);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exercise logged · $durationLabel')),
        );
        _formKey.currentState!.reset();
        setState(() {
          _exercise = null;
          _categoryId = null;
          _durationMinutes.clear();
          for (final set in _sets) {
            set.repetitions.clear();
            set.weight.clear();
          }
        });
        await Future.wait([_refreshSummaries(), _loadRecent()]);
      case WorkoutFailure<WorkoutSession>(:final kind):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_saveError(kind))));
    }
  }

  Future<void> _saveTemplate() async {
    final repository = widget.sessions;
    if (_saving || repository == null || widget.template == null) return;
    if (_templateError != null || _templateEntries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_templateError ?? 'This template cannot be logged.'),
        ),
      );
      return;
    }
    if (_templateEntries.any((entry) => entry.sets.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Add at least one actual completed set for every exercise.',
          ),
        ),
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    final multiplier = _unit == WeightUnit.kg ? 1.0 : 1 / 2.2046226218;
    late final WorkoutManualTemplateDraft draft;
    try {
      draft = WorkoutManualTemplateDraft(
        templateId: widget.template!.id,
        recordedDurationSeconds: _durationSecondsFromMinutes(
          _durationMinutes.text,
        ),
        exercises: [
          for (final entry in _templateEntries)
            WorkoutManualExerciseDraft(
              exercise: entry.planned.exercise,
              exerciseName: entry.exercise!.name,
              sets: [
                for (final set in entry.sets)
                  WorkoutSetDraft(
                    repetitions: int.parse(set.repetitions.text.trim()),
                    weightKg: _canonicalKg(
                      double.parse(set.weight.text.trim()) * multiplier,
                    ),
                    isCompleted: true,
                  ),
              ],
            ),
        ],
      );
    } on WorkoutValidationException {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Review the actual set values and retry.'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final result = await repository.logManualTemplate(draft);
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case WorkoutSuccess<WorkoutSession>(:final value):
        final durationLabel = _recordedDurationLabel(value);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Workout logged · $durationLabel')),
        );
        setState(() {
          _durationMinutes.clear();
          for (final entry in _templateEntries) {
            entry.clearSets();
          }
        });
        await Future.wait([_refreshSummaries(), _loadRecent()]);
      case WorkoutFailure<WorkoutSession>(:final kind):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_saveError(kind))));
    }
  }

  Widget _templateBatchCard(ThemeData theme) {
    final template = widget.template!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Log from Template', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(template.name, style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Planned targets are shown for reference only. Enter the actual completed sets below; no planned reps or weights are copied into your workout.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            DropdownButtonFormField<WeightUnit>(
              key: const Key('template_log_weight_unit'),
              isExpanded: true,
              initialValue: _unit,
              decoration: const InputDecoration(labelText: 'Weight unit'),
              items: const [
                DropdownMenuItem(value: WeightUnit.kg, child: Text('kg')),
                DropdownMenuItem(value: WeightUnit.lb, child: Text('lb')),
              ],
              onChanged: _changeUnit,
            ),
            if (_loadingExercises ||
                _templateEntries.isEmpty && template.exercises.isNotEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: LinearProgressIndicator(),
              ),
            if (_templateError != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Text(
                  _templateError!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            Form(
              key: _formKey,
              child: Column(
                children: [
                  for (var index = 0; index < _templateEntries.length; index++)
                    _templateExerciseCard(index, theme),
                  _durationField(
                    key: const Key('template_actual_duration_minutes'),
                    helper: 'Optional total recorded duration for this completed template workout. Leave blank if unknown.',
                  ),
                ],
              ),
            ),
            if (widget.sessions == null)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  'Workout logging is unavailable until services are configured.',
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              key: const Key('save_template_workout'),
              onPressed:
                  _saving ||
                      widget.sessions == null ||
                      _templateError != null ||
                      _templateEntries.isEmpty
                  ? null
                  : _saveTemplate,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(_saving ? 'Saving…' : 'Save completed workout'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _templateExerciseCard(int index, ThemeData theme) {
    final entry = _templateEntries[index];
    final plan = entry.planned;
    final plannedDetails = [
      '${plan.plannedSets} planned ${plan.plannedSets == 1 ? 'set' : 'sets'}',
      if (plan.targetRepetitions != null)
        '${plan.targetRepetitions} target reps',
      if (plan.targetWeightKg != null)
        '${_displayWeight(plan.targetWeightKg!, _unit).toStringAsFixed(2)} ${_unit.name} target weight',
    ].join(' · ');
    return Card(
      key: Key('template_log_exercise_$index'),
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${index + 1}. ${entry.exercise?.name ?? 'Unavailable exercise (${plan.exercise.exerciseId})'}',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Plan only: $plannedDetails',
              key: Key('template_plan_only_$index'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (var setIndex = 0; setIndex < entry.sets.length; setIndex++)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final set = entry.sets[setIndex];
                    final fields = Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: Key('template_set_reps_${index}_$setIndex'),
                            controller: set.repetitions,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Actual reps',
                              suffixText: 'reps',
                            ),
                            validator: _positiveInteger,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: TextFormField(
                            key: Key('template_set_weight_${index}_$setIndex'),
                            controller: set.weight,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Actual weight',
                              suffixText: _unit.name,
                            ),
                            validator: (value) =>
                                _weightValidator(value, unit: _unit),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove actual set ${setIndex + 1}',
                          onPressed: () =>
                              setState(() => entry.removeSet(setIndex)),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                      ],
                    );
                    if (constraints.maxWidth < 420) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [Text('Actual set ${setIndex + 1}'), fields],
                      );
                    }
                    return Row(
                      children: [
                        SizedBox(
                          width: 86,
                          child: Text('Actual set ${setIndex + 1}'),
                        ),
                        Expanded(child: fields),
                      ],
                    );
                  },
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: Key('template_add_actual_set_$index'),
                onPressed: entry.sets.length >= maxManualWorkoutSetCount
                    ? null
                    : () => setState(entry.addSet),
                icon: const Icon(Icons.add),
                label: const Text('Add actual set'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _delete(WorkoutSession session) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete exercise log?'),
        content: Text('Delete the saved sets for “${session.name}”?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || widget.sessions == null) return;
    final result = await widget.sessions!.deleteManualExercise(session.id);
    if (!mounted) return;
    if (result is WorkoutSuccess<void>) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Exercise log deleted.')));
      await Future.wait([_refreshSummaries(), _loadRecent()]);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The exercise log could not be deleted.')),
      );
    }
  }

  Future<void> _openCardio() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CardioSectionPage(repository: widget.cardio),
      ),
    );
    if (!mounted) return;
    await _refreshSummaries();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomScrollView(
      key: const Key('workout_logging_scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 840),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Log Workout', style: theme.textTheme.headlineSmall),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.sm,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('logging_back_to_library'),
                          onPressed: widget.onLibraryPressed,
                          icon: const Icon(Icons.fitness_center_outlined),
                          label: const Text('Library'),
                        ),
                        OutlinedButton.icon(
                          key: const Key('logging_open_templates'),
                          onPressed: widget.onTemplatesPressed,
                          icon: const Icon(Icons.view_list_outlined),
                          label: const Text('Templates'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Record completed exercise sets manually. You may enter the actual completed strength duration; leave it blank when unknown.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _ActivitySummary(
                      daily: _daily,
                      weekly: _weekly,
                      loadingDaily: _loadingDaily,
                      loadingWeekly: _loadingWeekly,
                      error: _summaryError,
                      onRetry: _refreshSummaries,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (widget.template == null)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Strength exercise',
                                style: theme.textTheme.titleLarge,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              if (_bodyParts.isEmpty)
                                const Text(
                                  'No strength or bodyweight exercises are available.',
                                )
                              else ...[
                                DropdownButtonFormField<String>(
                                  key: const Key('manual_body_part'),
                                  isExpanded: true,
                                  initialValue: _categoryId,
                                  decoration: const InputDecoration(
                                    labelText: 'Body part',
                                  ),
                                  items: [
                                    for (final id in _bodyParts)
                                      DropdownMenuItem(
                                        value: id,
                                        child: Text(_categoryLabel(id)),
                                      ),
                                  ],
                                  onChanged: (value) => setState(() {
                                    _categoryId = value;
                                    _exercise = null;
                                  }),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                DropdownButtonFormField<Exercise>(
                                  key: const Key('manual_exercise'),
                                  isExpanded: true,
                                  initialValue:
                                      _filteredExercises.contains(_exercise)
                                      ? _exercise
                                      : null,
                                  decoration: InputDecoration(
                                    labelText: 'Exercise',
                                    helperText: _loadingExercises
                                        ? 'Loading custom exercises…'
                                        : null,
                                  ),
                                  items: [
                                    for (final exercise in _filteredExercises)
                                      DropdownMenuItem(
                                        value: exercise,
                                        child: Text(
                                          exercise.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (value) =>
                                      setState(() => _exercise = value),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                DropdownButtonFormField<int>(
                                  key: const Key('manual_set_count'),
                                  isExpanded: true,
                                  initialValue: _sets.length,
                                  decoration: const InputDecoration(
                                    labelText: 'Number of sets',
                                  ),
                                  items: [
                                    for (var count = 1; count <= 10; count++)
                                      DropdownMenuItem(
                                        value: count,
                                        child: Text('$count'),
                                      ),
                                  ],
                                  onChanged: (value) =>
                                      value == null ? null : _setCount(value),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                DropdownButtonFormField<WeightUnit>(
                                  isExpanded: true,
                                  initialValue: _unit,
                                  decoration: const InputDecoration(
                                    labelText: 'Weight unit',
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: WeightUnit.kg,
                                      child: Text('kg'),
                                    ),
                                    DropdownMenuItem(
                                      value: WeightUnit.lb,
                                      child: Text('lb'),
                                    ),
                                  ],
                                  onChanged: _changeUnit,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Form(
                                  key: _formKey,
                                  child: Column(
                                    children: [
                                      for (
                                        var index = 0;
                                        index < _sets.length;
                                        index++
                                      )
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: AppSpacing.sm,
                                          ),
                                          child: LayoutBuilder(
                                            builder: (context, constraints) {
                                              final inputs = Row(
                                                children: [
                                                  Expanded(
                                                    child: TextFormField(
                                                      key: Key(
                                                        'manual_set_reps_$index',
                                                      ),
                                                      controller: _sets[index]
                                                          .repetitions,
                                                      keyboardType:
                                                          TextInputType.number,
                                                      decoration:
                                                          const InputDecoration(
                                                            labelText: 'Reps',
                                                            suffixText: 'reps',
                                                          ),
                                                      validator:
                                                          _positiveInteger,
                                                    ),
                                                  ),
                                                  const SizedBox(
                                                    width: AppSpacing.sm,
                                                  ),
                                                  Expanded(
                                                    child: TextFormField(
                                                      key: Key(
                                                        'manual_set_weight_$index',
                                                      ),
                                                      controller:
                                                          _sets[index].weight,
                                                      keyboardType:
                                                          const TextInputType.numberWithOptions(
                                                            decimal: true,
                                                          ),
                                                      decoration:
                                                          InputDecoration(
                                                            labelText: 'Weight',
                                                            suffixText:
                                                                _unit.name,
                                                          ),
                                                      validator: (value) =>
                                                          _weightValidator(
                                                            value,
                                                            unit: _unit,
                                                          ),
                                                    ),
                                                  ),
                                                ],
                                              );
                                              if (constraints.maxWidth < 380) {
                                                return Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text('Set ${index + 1}'),
                                                    inputs,
                                                  ],
                                                );
                                              }
                                              return Row(
                                                children: [
                                                  SizedBox(
                                                    width: 48,
                                                    child: Text(
                                                      'Set ${index + 1}',
                                                    ),
                                                  ),
                                                  const SizedBox(
                                                    width: AppSpacing.xs,
                                                  ),
                                                  Expanded(child: inputs),
                                                ],
                                              );
                                            },
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                _durationField(
                                  key: const Key(
                                    'manual_actual_duration_minutes',
                                  ),
                                  helper: 'Optional actual duration of this completed exercise. Leave blank if unknown.',
                                ),
                                const SizedBox(height: AppSpacing.md),
                                FilledButton.icon(
                                  key: const Key('save_manual_workout'),
                                  onPressed: _saving || widget.sessions == null
                                      ? null
                                      : _save,
                                  icon: _saving
                                      ? const SizedBox.square(
                                          dimension: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.save_outlined),
                                  label: Text(
                                    _saving ? 'Saving…' : 'Save exercise',
                                  ),
                                ),
                                if (widget.sessions == null)
                                  const Padding(
                                    padding: EdgeInsets.only(
                                      top: AppSpacing.sm,
                                    ),
                                    child: Text(
                                      'Workout logging is unavailable until services are configured.',
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      )
                    else
                      _templateBatchCard(theme),
                    const SizedBox(height: AppSpacing.md),
                    Card(
                      child: ListTile(
                        key: const Key('open_cardio_logging'),
                        leading: const Icon(Icons.directions_run_outlined),
                        title: const Text('Log cardio activity'),
                        subtitle: const Text(
                          'Running, walking, cycling, swimming, and more',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openCardio,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Recent manual exercise logs',
                      style: theme.textTheme.titleLarge,
                    ),
                    if (_loadingHistory)
                      const Padding(
                        padding: EdgeInsets.all(AppSpacing.md),
                        child: LinearProgressIndicator(),
                      )
                    else if (_historyError != null)
                      TextButton.icon(
                        onPressed: _loadRecent,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry recent logs'),
                      )
                    else if (_recent.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                        child: Text(
                          'No manual strength exercises recorded yet.',
                        ),
                      )
                    else
                      for (final session in _recent)
                        Card(
                          child: ListTile(
                            title: Text(session.name),
                            subtitle: Text(
                              '${_date(session.startedAt)} · ${_recordedDurationLabel(session)}',
                            ),
                            trailing: IconButton(
                              tooltip: 'Delete ${session.name} log',
                              onPressed: () => _delete(session),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ActivitySummary extends StatelessWidget {
  const _ActivitySummary({
    required this.daily,
    required this.weekly,
    required this.loadingDaily,
    required this.loadingWeekly,
    required this.error,
    required this.onRetry,
  });
  final HomeDashboardDailySummary? daily;
  final HomeDashboardWeeklySummary? weekly;
  final bool loadingDaily, loadingWeekly;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final workout = daily?.workouts;
    int? strengthSeconds;
    int? cardioSeconds;
    var durationUnavailable = workout == null;
    if (workout is HomeDashboardAvailable<HomeDashboardWorkoutSummary>) {
      final strength = workout.value.completedStrengthDurationSeconds;
      if (strength is HomeDashboardAvailable<int?>) {
        strengthSeconds = strength.value;
      } else {
        durationUnavailable = true;
      }
      final cardio = workout.value.cardio;
      if (cardio is HomeDashboardAvailable<CardioAnalytics>) {
        cardioSeconds = cardio.value.activityCount == 0
            ? null
            : cardio.value.durationSeconds;
      } else {
        durationUnavailable = true;
      }
    } else {
      durationUnavailable = true;
    }
    final dailyTotal = strengthSeconds == null && cardioSeconds == null
        ? null
        : (strengthSeconds ?? 0) + (cardioSeconds ?? 0);
    Widget section({required Widget child}) => Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: child,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        section(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Today’s activity',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              IconButton(
                onPressed: onRetry,
                tooltip: 'Refresh activity summaries',
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        section(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Recorded duration', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              if (loadingDaily)
                const LinearProgressIndicator()
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    const spacing = AppSpacing.sm;
                    final columns = constraints.maxWidth >= 620
                        ? 3
                        : constraints.maxWidth >= 360
                        ? 2
                        : 1;
                    final width =
                        (constraints.maxWidth - spacing * (columns - 1)) /
                        columns;
                    return Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: [
                        SizedBox(
                          width: width,
                          child: _SummaryValue(
                            label: 'Strength',
                            value: strengthSeconds == null
                                ? (durationUnavailable
                                      ? 'Unavailable'
                                      : 'Not recorded')
                                : _duration(strengthSeconds),
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: _SummaryValue(
                            label: 'Cardio',
                            value: cardioSeconds == null
                                ? 'No activity'
                                : _duration(cardioSeconds),
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: _SummaryValue(
                            label: 'Combined recorded duration',
                            value: dailyTotal == null
                                ? (durationUnavailable
                                      ? 'Unavailable'
                                      : 'Not recorded')
                                : _duration(dailyTotal),
                          ),
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        section(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Today by activity', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                children: [
                  _Legend(
                    color: theme.colorScheme.primary,
                    label: 'Recorded strength',
                  ),
                  _Legend(
                    color: theme.colorScheme.tertiary,
                    label: 'Recorded cardio',
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              _DailyBars(strength: strengthSeconds, cardio: cardioSeconds),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Only user-entered strength duration and logged cardio duration are included. Unknown strength duration is not inferred from timestamps.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        section(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('This week', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Recorded activity duration by day',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (loadingWeekly)
                const LinearProgressIndicator()
              else if (weekly == null)
                Text(error ?? 'Weekly activity is unavailable.')
              else
                _WeeklyBars(days: weekly!.days),
              if (error != null && !loadingDaily && !loadingWeekly)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry summaries'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DailyBars extends StatelessWidget {
  const _DailyBars({required this.strength, required this.cardio});
  final int? strength, cardio;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final values = [strength, cardio];
    final maxValue = values.whereType<int>().fold<int>(
      1,
      (a, b) => a > b ? a : b,
    );
    return Row(
      children: [
        for (var index = 0; index < values.length; index++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: Semantics(
                label:
                    '${index == 0 ? 'Strength' : 'Cardio'} recorded duration: ${values[index] == null ? 'unavailable' : _duration(values[index]!)}',
                child: ExcludeSemantics(
                  child: Column(
                    children: [
                      Text(
                        values[index] == null
                            ? 'Unavailable'
                            : _duration(values[index]!),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          minHeight: 12,
                          value: values[index] == null
                              ? 0
                              : values[index]! / maxValue,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                          color: index == 0
                              ? theme.colorScheme.primary
                              : theme.colorScheme.tertiary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(index == 0 ? 'Strength' : 'Cardio'),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _WeeklyBars extends StatelessWidget {
  const _WeeklyBars({required this.days});
  final List<HomeDashboardWeeklyDay> days;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maximum = days
        .map(
          (day) =>
              (day.strengthDurationSeconds ?? 0) +
              (day.cardioDurationSeconds ?? 0),
        )
        .fold<int>(1, (a, b) => a > b ? a : b);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return SizedBox(
      height: (112 * scale).toDouble(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final day in days)
            Expanded(
              child: Builder(
                builder: (context) {
                  final unavailable =
                      day.strengthDurationSeconds == null &&
                      day.cardioDurationSeconds == null;
                  final total =
                      (day.strengthDurationSeconds ?? 0) +
                      (day.cardioDurationSeconds ?? 0);
                  return Semantics(
                    label:
                        '${_weekday(day.date)} recorded activity: ${unavailable ? 'unavailable' : _duration(total)}',
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              unavailable ? '—' : _compactDuration(total),
                              style: theme.textTheme.labelSmall,
                            ),
                            const SizedBox(height: 4),
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: FractionallySizedBox(
                                  heightFactor: unavailable
                                      ? 0
                                      : total / maximum,
                                  widthFactor: 0.62,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _weekday(day.date),
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryValue extends StatelessWidget {
  const _SummaryValue({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) {
    final availableWidth = MediaQuery.sizeOf(context).width - 80;
    final width = availableWidth.clamp(160.0, 320.0).toDouble();
    return SizedBox(
      width: width,
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.labelSmall),
          ),
        ],
      ),
    );
  }
}

class _SetControllers {
  final repetitions = TextEditingController();
  final weight = TextEditingController();
  void dispose() {
    repetitions.dispose();
    weight.dispose();
  }
}

class _TemplateLogEntry {
  _TemplateLogEntry(this.planned, this.exercise);

  final WorkoutTemplateExercise planned;
  final Exercise? exercise;
  final List<_SetControllers> sets = [];

  void addSet() => sets.add(_SetControllers());

  void removeSet(int index) => sets.removeAt(index).dispose();

  void clearSets() {
    for (final set in sets) {
      set.dispose();
    }
    sets.clear();
  }

  void dispose() => clearSets();
}

String? _positiveInteger(String? value) {
  final parsed = int.tryParse(value?.trim() ?? '');
  return parsed == null || parsed < 1 ? 'Enter a positive whole number.' : null;
}

String? _weightValidator(String? value, {required WeightUnit unit}) {
  final parsed = double.tryParse(value?.trim() ?? '');
  final kg = parsed == null
      ? null
      : unit == WeightUnit.kg
      ? parsed
      : parsed / 2.2046226218;
  return kg == null || !kg.isFinite || kg < 0 || kg > 999999.999
      ? 'Enter a valid non-negative weight.'
      : null;
}

double _canonicalKg(double value) => (value * 1000).roundToDouble() / 1000;

double _displayWeight(double kg, WeightUnit unit) =>
    unit == WeightUnit.kg ? kg : kg * 2.2046226218;

String _duration(int seconds) {
  final minutes = seconds ~/ 60;
  if (minutes == 0) return '$seconds sec';
  return '${minutes ~/ 60}h ${minutes % 60}m';
}

String _recordedDurationLabel(WorkoutSession session) {
  final seconds = session.recordedDurationSeconds;
  return seconds == null
      ? 'Duration not recorded'
      : 'Recorded ${_duration(seconds)}';
}

String? _optionalDurationMinutes(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return null;
  final minutes = int.tryParse(text);
  if (minutes == null ||
      minutes < 1 ||
      minutes > maxSafeJavaScriptInteger ~/ 60) {
    return 'Enter a positive whole number of minutes.';
  }
  return null;
}

String _compactDuration(int seconds) {
  final minutes = seconds ~/ 60;
  if (minutes == 0) return '${seconds}s';
  if (minutes < 60) return '${minutes}m';
  return '${minutes ~/ 60}h';
}

String _date(DateTime value) =>
    '${value.toLocal().year}-${value.toLocal().month.toString().padLeft(2, '0')}-${value.toLocal().day.toString().padLeft(2, '0')}';
String _weekday(DateTime value) =>
    const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][value.weekday - 1];
String _saveError(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated => 'Sign in to save a workout.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'This exercise is not available to the active account.',
  WorkoutFailureKind.invalidData =>
    'Review the exercise and set values, then try again.',
  WorkoutFailureKind.notFound => 'The selected exercise could not be found.',
  WorkoutFailureKind.conflict =>
    'The exercise could not be saved because it conflicts with existing data.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected => 'The workout could not be saved. Your entries are still here; retry when available.',
};
