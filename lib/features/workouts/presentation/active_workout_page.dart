import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/exercise.dart';
import '../domain/exercise_repository.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';

class ActiveWorkoutPage extends StatefulWidget {
  const ActiveWorkoutPage({
    required this.session,
    required this.sessionRepository,
    required this.setRepository,
    required this.exerciseRepository,
    super.key,
  });
  final WorkoutSession session;
  final WorkoutSessionRepository sessionRepository;
  final WorkoutSetRepository setRepository;
  final ExerciseRepository exerciseRepository;

  @override
  State<ActiveWorkoutPage> createState() => _ActiveWorkoutPageState();
}

class _ActiveWorkoutPageState extends State<ActiveWorkoutPage> {
  late WorkoutSession _session = widget.session;
  late final TextEditingController _name = TextEditingController(
    text: widget.session.name,
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.session.notes ?? '',
  );
  List<WorkoutSessionExercise> _exercises = const [];
  Map<String, List<WorkoutSet>> _sets = const {};
  Map<String, String> _exerciseNames = const {};
  bool _loading = true;
  bool _saving = false;
  String? _error;
  late final Timer _ticker;

  bool get _active => _session.status == WorkoutSessionStatus.unfinished;
  int get _completedSets => _sets.values
      .expand((items) => items)
      .where((set) => set.isCompleted)
      .length;
  int get _totalSets =>
      _sets.values.fold(0, (sum, items) => sum + items.length);

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _active) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _ticker.cancel();
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final current = await widget.sessionRepository.getSession(_session.id);
    if (!mounted) return;
    switch (current) {
      case WorkoutFailure<WorkoutSession?>(:final kind):
        setState(() {
          _loading = false;
          _error = _failureMessage(kind);
        });
        return;
      case WorkoutSuccess<WorkoutSession?>(value: null):
        setState(() {
          _loading = false;
          _error = 'This workout is no longer available.';
        });
        return;
      case WorkoutSuccess<WorkoutSession?>(:final value):
        _session = value!;
    }
    final result = await widget.sessionRepository.sessionExercises(_session.id);
    if (!mounted) return;
    switch (result) {
      case WorkoutFailure<List<WorkoutSessionExercise>>(:final kind):
        setState(() {
          _loading = false;
          _error = _failureMessage(kind);
        });
      case WorkoutSuccess<List<WorkoutSessionExercise>>(:final value):
        final loaded = <String, List<WorkoutSet>>{};
        for (final item in value) {
          final sets = await widget.setRepository.listSets(item.id);
          if (!mounted) return;
          switch (sets) {
            case WorkoutFailure<List<WorkoutSet>>(:final kind):
              setState(() {
                _loading = false;
                _error = _failureMessage(kind);
              });
              return;
            case WorkoutSuccess<List<WorkoutSet>>(:final value):
              loaded[item.id] = value;
          }
        }
        final names = {
          for (final exercise
              in widget.exerciseRepository.getAllBuiltInExercises())
            '${exercise.source.name}:${exercise.id}': exercise.name,
        };
        if (value.any((item) => item.exercise.isCustom)) {
          final custom = await widget.exerciseRepository.getCustomExercises();
          if (!mounted) return;
          if (custom case ExerciseRepositorySuccess<List<Exercise>>(
            :final value,
          )) {
            names.addAll({
              for (final exercise in value)
                '${exercise.source.name}:${exercise.id}': exercise.name,
            });
          }
        }
        setState(() {
          _exercises = value;
          _sets = loaded;
          _exerciseNames = names;
          _loading = false;
        });
    }
  }

  Future<void> _saveDetails() async {
    setState(() => _saving = true);
    final result = await widget.sessionRepository.updateSession(
      _session.id,
      name: _name.text,
      notes: _notes.text,
    );
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<WorkoutSession>(:final value):
        setState(() {
          _session = value;
          _saving = false;
        });
        _message('Workout details saved.');
      case WorkoutFailure<WorkoutSession>(:final kind):
        setState(() => _saving = false);
        _message(_failureMessage(kind));
    }
  }

  Future<void> _addExercise() async {
    final all = widget.exerciseRepository.getAllBuiltInExercises();
    final custom = await widget.exerciseRepository.getCustomExercises();
    if (!mounted) return;
    final choices = [
      ...all,
      if (custom case ExerciseRepositorySuccess<List<Exercise>>(:final value))
        ...value,
    ];
    final picked = await showDialog<Exercise>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Add exercise'),
        children: [
          if (choices.isEmpty)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Text('No exercises are available right now.'),
            ),
          for (final exercise in choices)
            SimpleDialogOption(
              key: Key('active_pick_${exercise.source.name}_${exercise.id}'),
              onPressed: () => Navigator.pop(context, exercise),
              child: Text(exercise.name),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final result = await widget.sessionRepository.addExercise(
      _session.id,
      WorkoutSessionExerciseDraft(
        exercise: WorkoutExerciseReference(
          exerciseId: picked.id,
          isCustom: picked.source == ExerciseSource.custom,
          ownerUserId: picked.source == ExerciseSource.custom
              ? picked.ownerUserId
              : null,
        ),
      ),
    );
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<WorkoutSessionExercise>():
        await _load();
      case WorkoutFailure<WorkoutSessionExercise>(:final kind):
        _message(_failureMessage(kind));
    }
  }

  Future<void> _removeExercise(WorkoutSessionExercise item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove exercise?'),
        content: const Text(
          'Logged sets for this exercise will also be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final result = await widget.sessionRepository.removeExercise(
      _session.id,
      item.id,
    );
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<void>():
        await _load();
      case WorkoutFailure<void>(:final kind):
        _message(_failureMessage(kind));
    }
  }

  Future<void> _moveExercise(int index, int delta) async {
    final target = index + delta;
    if (target < 0 || target >= _exercises.length) return;
    final ids = _exercises.map((item) => item.id).toList();
    final value = ids.removeAt(index);
    ids.insert(target, value);
    final result = await widget.sessionRepository.reorderExercises(
      _session.id,
      ids,
    );
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<List<WorkoutSessionExercise>>(:final value):
        setState(() => _exercises = value);
      case WorkoutFailure<List<WorkoutSessionExercise>>(:final kind):
        _message(_failureMessage(kind));
    }
  }

  Future<void> _editSet(
    WorkoutSessionExercise exercise, [
    WorkoutSet? set,
  ]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _WorkoutSetDialog(
        set: set,
        exercise: exercise,
        repository: widget.setRepository,
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _toggleSet(WorkoutSet set) async {
    final result = await widget.setRepository.saveSet(
      set.sessionExerciseId,
      WorkoutSetDraft(
        id: set.id,
        repetitions: set.repetitions,
        weightKg: set.weightKg,
        loadType: set.loadType,
        loadValue: set.loadValue,
        loadUnit: set.loadUnit,
        loadBasis: set.loadBasis == WorkoutLoadBasis.legacyUnspecified
            ? WorkoutLoadBasis.total
            : set.loadBasis,
        isCompleted: !set.isCompleted,
        notes: set.notes,
      ),
    );
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<WorkoutSet>():
        await _load();
      case WorkoutFailure<WorkoutSet>(:final kind):
        _message(_failureMessage(kind));
    }
  }

  Future<void> _deleteSet(WorkoutSet set) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete set?'),
        content: Text('Set ${set.setNumber} will be removed.'),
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
    if (confirmed != true || !mounted) return;
    final result = await widget.setRepository.deleteSet(set.id);
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<void>():
        await _load();
      case WorkoutFailure<void>(:final kind):
        _message(_failureMessage(kind));
    }
  }

  Future<void> _finish({required bool complete}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${complete ? 'Complete' : 'Abandon'} workout?'),
        content: Text(
          complete
              ? 'Finish this workout and keep all logged sets?'
              : 'Abandon this workout? Logged sets will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep going'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(complete ? 'Complete' : 'Abandon'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    final result = complete
        ? await widget.sessionRepository.completeSession(_session.id)
        : await widget.sessionRepository.abandonSession(_session.id);
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<WorkoutSession>(:final value):
        setState(() {
          _session = value;
          _saving = false;
        });
        _message(
          complete
              ? 'Workout completed.'
              : 'Workout abandoned. Logged sets were kept.',
        );
      case WorkoutFailure<WorkoutSession>(:final kind):
        setState(() => _saving = false);
        _message(_failureMessage(kind));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_session.name),
        actions: [
          if (_active)
            PopupMenuButton<String>(
              tooltip: 'Workout actions',
              onSelected: (value) => _finish(complete: value == 'complete'),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'complete',
                  child: Text('Complete workout'),
                ),
                PopupMenuItem(value: 'abandon', child: Text('Abandon workout')),
              ],
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_statusLabel, style: theme.textTheme.titleMedium),
                        const SizedBox(height: AppSpacing.xs),
                        Text('Started ${_session.startedAt.toLocal()}'),
                        if (_active) Text('Elapsed $_elapsed'),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '$_completedSets of $_totalSets logged sets completed',
                        ),
                        if (_active) ...[
                          const SizedBox(height: AppSpacing.sm),
                          TextField(
                            controller: _name,
                            maxLength: 100,
                            decoration: const InputDecoration(
                              labelText: 'Workout name',
                            ),
                          ),
                          TextField(
                            controller: _notes,
                            maxLines: 2,
                            maxLength: 1000,
                            decoration: const InputDecoration(
                              labelText: 'Workout notes (optional)',
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.tonal(
                              onPressed: _saving ? null : _saveDetails,
                              child: Text(_saving ? 'Saving…' : 'Save details'),
                            ),
                          ),
                        ] else if (_session.notes?.isNotEmpty == true)
                          Text(_session.notes!),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Exercises',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    if (_active)
                      FilledButton.icon(
                        key: const Key('active_add_exercise'),
                        onPressed: _addExercise,
                        icon: const Icon(Icons.add),
                        label: const Text('Add'),
                      ),
                  ],
                ),
                if (_exercises.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: Text('No exercises in this workout yet.'),
                  ),
                for (var index = 0; index < _exercises.length; index++)
                  _exerciseCard(index),
                if (_active) ...[
                  const SizedBox(height: AppSpacing.md),
                  FilledButton.icon(
                    key: const Key('complete_workout'),
                    onPressed: _saving ? null : () => _finish(complete: true),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('Complete workout'),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  OutlinedButton(
                    key: const Key('abandon_workout'),
                    onPressed: _saving ? null : () => _finish(complete: false),
                    child: const Text('Abandon workout'),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _exerciseCard(int index) {
    final item = _exercises[index];
    final sets = _sets[item.id] ?? const <WorkoutSet>[];
    final key =
        '${item.exercise.isCustom ? 'custom' : 'builtIn'}:${item.exercise.exerciseId}';
    final label =
        _exerciseNames[key] ??
        (item.exercise.isCustom
            ? 'Unavailable custom exercise'
            : item.exercise.exerciseId);
    return Card(
      key: Key('active_exercise_${item.id}'),
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${index + 1}. $label',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (_active) ...[
                  IconButton(
                    tooltip: 'Move up',
                    onPressed: index == 0
                        ? null
                        : () => _moveExercise(index, -1),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    tooltip: 'Move down',
                    onPressed: index == _exercises.length - 1
                        ? null
                        : () => _moveExercise(index, 1),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                  IconButton(
                    tooltip: 'Remove exercise',
                    onPressed: () => _removeExercise(item),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ],
            ),
            Text(
              'Plan: ${item.plannedSets} sets${item.targetRepetitions == null ? '' : ' · ${item.targetRepetitions} reps'}${item.targetWeightKg == null ? '' : ' · ${item.targetWeightKg} kg'}',
            ),
            Text(
              '${sets.where((set) => set.isCompleted).length}/${item.plannedSets} planned sets complete · ${sets.length} logged',
            ),
            if (item.notes?.isNotEmpty == true) Text(item.notes!),
            for (final set in sets)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Checkbox(
                  value: set.isCompleted,
                  onChanged: !_active ? null : (_) => _toggleSet(set),
                  semanticLabel: 'Set ${set.setNumber} complete',
                ),
                title: Text(
                  'Set ${set.setNumber}: ${_setLoadLabel(set)} × ${set.repetitions} reps',
                ),
                subtitle: set.notes == null ? null : Text(set.notes!),
                trailing: _active
                    ? Wrap(
                        children: [
                          IconButton(
                            tooltip: 'Edit set ${set.setNumber}',
                            onPressed: () => _editSet(item, set),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            tooltip: 'Delete set ${set.setNumber}',
                            onPressed: () => _deleteSet(set),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      )
                    : null,
              ),
            if (_active)
              OutlinedButton.icon(
                key: Key('log_set_${item.id}'),
                onPressed: () => _editSet(item),
                icon: const Icon(Icons.add),
                label: const Text('Log set'),
              ),
          ],
        ),
      ),
    );
  }

  String get _statusLabel => switch (_session.status) {
    WorkoutSessionStatus.unfinished => 'In progress',
    WorkoutSessionStatus.completed => 'Completed',
    WorkoutSessionStatus.abandoned => 'Abandoned',
  };

  String get _elapsed {
    final duration = DateTime.now().difference(_session.startedAt.toLocal());
    final minutes = duration.inMinutes;
    return '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}m';
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _WorkoutSetDialog extends StatefulWidget {
  const _WorkoutSetDialog({
    required this.exercise,
    required this.repository,
    this.set,
  });
  final WorkoutSessionExercise exercise;
  final WorkoutSetRepository repository;
  final WorkoutSet? set;

  @override
  State<_WorkoutSetDialog> createState() => _WorkoutSetDialogState();
}

class _WorkoutSetDialogState extends State<_WorkoutSetDialog> {
  late final TextEditingController _weight = TextEditingController(
    text:
        (widget.set?.weightKg ?? widget.exercise.targetWeightKg)?.toString() ??
        '',
  );
  late final TextEditingController _repetitions = TextEditingController(
    text:
        (widget.set?.repetitions ?? widget.exercise.targetRepetitions)
            ?.toString() ??
        '',
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.set?.notes ?? '',
  );
  bool _completed = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _completed = widget.set?.isCompleted ?? false;
  }

  @override
  void dispose() {
    _weight.dispose();
    _repetitions.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final reps = int.tryParse(_repetitions.text.trim());
    final weight = double.tryParse(_weight.text.trim());
    if (reps == null ||
        reps < 1 ||
        weight == null ||
        !weight.isFinite ||
        weight < 0) {
      setState(
        () => _error = 'Enter positive whole-number repetitions and a non-negative weight in kg.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await widget.repository.saveSet(
        widget.exercise.id,
        WorkoutSetDraft(
          id: widget.set?.id,
          repetitions: reps,
          weightKg: weight,
          isCompleted: _completed,
          notes: _notes.text,
        ),
      );
      if (!mounted) return;
      switch (result) {
        case WorkoutSuccess<WorkoutSet>():
          Navigator.pop(context, true);
        case WorkoutFailure<WorkoutSet>(:final kind):
          setState(() {
            _saving = false;
            _error = _failureMessage(kind);
          });
      }
    } on WorkoutValidationException {
      setState(() {
        _saving = false;
        _error = 'Check the entered set values.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.set == null ? 'Log set' : 'Edit set ${widget.set!.setNumber}',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _weight,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Weight (kg)',
              suffixText: 'kg',
            ),
          ),
          TextField(
            controller: _repetitions,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Repetitions'),
          ),
          TextField(
            controller: _notes,
            maxLength: 1000,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
          ),
          CheckboxListTile(
            value: _completed,
            onChanged: (value) => setState(() => _completed = value ?? false),
            title: const Text('Set complete'),
            contentPadding: EdgeInsets.zero,
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Save set'),
      ),
    ],
  );
}

String _failureMessage(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated => 'Sign in again to manage workouts.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'This workout is not available for the current account.',
  WorkoutFailureKind.notFound =>
    'The workout or exercise is no longer available.',
  WorkoutFailureKind.invalidData =>
    'Check the entered workout details and try again.',
  WorkoutFailureKind.conflict =>
    'This workout changed elsewhere. Refresh and retry.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected =>
    'Workout service is temporarily unavailable. Please retry.',
};

String _setLoadLabel(WorkoutSet set) => switch (set.loadType) {
  WorkoutLoadType.mass => '${set.weightKg} kg',
  WorkoutLoadType.plateCount =>
    '${_compactNumber(set.loadValue)} ${set.loadValue == 1 ? 'plate' : 'plates'}',
  WorkoutLoadType.resistanceLevel => 'Level ${_compactNumber(set.loadValue)}',
  WorkoutLoadType.bodyweight => 'Bodyweight',
};

String _compactNumber(double value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
