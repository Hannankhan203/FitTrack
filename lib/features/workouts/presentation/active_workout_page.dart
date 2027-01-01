import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/constants/safe_integer.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../domain/exercise.dart';
import '../domain/exercise_repository.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import '../../workout_reminders/presentation/workout_reminder_scope.dart';
import 'workout_load_formatting.dart';
import 'workout_load_input.dart';

class ActiveWorkoutPage extends StatefulWidget {
  const ActiveWorkoutPage({
    required this.session,
    required this.sessionRepository,
    required this.setRepository,
    required this.exerciseRepository,
    this.visible = true,
    super.key,
  });
  final WorkoutSession session;
  final WorkoutSessionRepository sessionRepository;
  final WorkoutSetRepository setRepository;
  final ExerciseRepository exerciseRepository;
  final bool visible;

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
  Map<String, Exercise> _exerciseCatalog = const {};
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
    try {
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
      final result = await widget.sessionRepository.sessionExercises(
        _session.id,
      );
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
          final catalog = <String, Exercise>{
            for (final exercise
                in widget.exerciseRepository.getAllBuiltInExercises())
              '${exercise.source.name}:${exercise.id}': exercise,
          };
          if (value.any((item) => item.exercise.isCustom)) {
            final custom = await widget.exerciseRepository.getCustomExercises();
            if (!mounted) return;
            if (custom case ExerciseRepositorySuccess<List<Exercise>>(
              :final value,
            )) {
              catalog.addAll({
                for (final exercise in value)
                  '${exercise.source.name}:${exercise.id}': exercise,
              });
            }
          }
          setState(() {
            _exercises = value;
            _sets = loaded;
            _exerciseCatalog = catalog;
            _exerciseNames = {
              for (final entry in catalog.entries) entry.key: entry.value.name,
            };
            _loading = false;
          });
      }
    } on Object {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _failureMessage(WorkoutFailureKind.unexpected);
      });
    }
  }

  Future<void> _saveDetails() async {
    if (_saving) return;
    setState(() => _saving = true);
    WorkoutResult<WorkoutSession> result;
    try {
      result = await widget.sessionRepository.updateSession(
        _session.id,
        name: _name.text,
        notes: _notes.text,
      );
    } catch (_) {
      result = const WorkoutFailure(WorkoutFailureKind.unexpected);
    }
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
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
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
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove'),
            ),
          ],
        );
      },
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
    final key =
        '${exercise.exercise.isCustom ? 'custom' : 'builtIn'}:${exercise.exercise.exerciseId}';
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _WorkoutSetDialog(
        set: set,
        exercise: exercise,
        catalogExercise: _exerciseCatalog[key],
        repository: widget.setRepository,
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _toggleSet(WorkoutSet set) async {
    if (set.loadBasis == WorkoutLoadBasis.legacyUnspecified) {
      _message(
        'Edit set ${set.setNumber} to select Total or Per hand before updating it.',
      );
      return;
    }
    final result = await widget.setRepository.saveSet(
      set.sessionExerciseId,
      WorkoutSetDraft(
        id: set.id,
        repetitions: set.repetitions,
        weightKg: set.weightKg,
        loadType: set.loadType,
        loadValue: set.loadValue,
        loadUnit: set.loadUnit,
        loadBasis: set.loadBasis,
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
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
          title: const Text('Delete set?'),
          content: Text('Set ${set.setNumber} will be removed.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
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
    if (_saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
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
              style: complete
                  ? null
                  : FilledButton.styleFrom(
                      backgroundColor: colors.error,
                      foregroundColor: colors.onError,
                    ),
              onPressed: () => Navigator.pop(context, true),
              child: Text(complete ? 'Complete' : 'Abandon'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    final elapsedSeconds = DateTime.now()
        .toUtc()
        .difference(_session.startedAt)
        .inSeconds;
    final hasValidTimer =
        elapsedSeconds > 0 && elapsedSeconds <= maxSafeJavaScriptInteger;
    WorkoutResult<WorkoutSession> result;
    try {
      result = complete
          ? await widget.sessionRepository.completeSession(
              _session.id,
              recordedDurationSeconds: hasValidTimer ? elapsedSeconds : null,
              durationSource: hasValidTimer
                  ? WorkoutDurationSource.activeTimer
                  : WorkoutDurationSource.none,
            )
          : await widget.sessionRepository.abandonSession(_session.id);
    } catch (_) {
      result = const WorkoutFailure(WorkoutFailureKind.unexpected);
    }
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<WorkoutSession>(:final value):
        if (complete && value.status == WorkoutSessionStatus.completed) {
          unawaited(
            WorkoutReminderScope.syncCompletionIfPresent(
              context,
              ownerUserId: value.ownerId,
              localDate: value.startedAt.toLocal(),
              knownCompleted: true,
            ),
          );
        }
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
    final colors = theme.colorScheme;
    final brand = context.brandColors;
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);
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
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentCompact,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Semantics(
                    liveRegion: true,
                    child: AppCard(
                      color: colors.errorContainer,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.error_outline,
                              size: AppIconSizes.emptyState,
                              color: colors.onErrorContainer,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onErrorContainer,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          OutlinedButton.icon(
                            onPressed: _load,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.onErrorContainer,
                              side: BorderSide(
                                color: colors.onErrorContainer.withValues(
                                  alpha: 0.4,
                                ),
                              ),
                            ),
                            icon: const ExcludeSemantics(
                              child: Icon(
                                Icons.refresh,
                                size: AppIconSizes.standard,
                              ),
                            ),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentWide,
                ),
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            key: const Key('active_workout_status_header'),
                            color: _active
                                ? brand.surface
                                : _session.status ==
                                      WorkoutSessionStatus.completed
                                ? semantic.successContainer
                                : colors.surfaceContainerHighest,
                            child: AmbientMotionHost(
                              key: const Key('active_workout_motion_host'),
                              visible: widget.visible,
                              enabled:
                                  _active ||
                                  _session.status ==
                                      WorkoutSessionStatus.completed,
                              duration: FitTrackMotion.ambientPulse,
                              isolateRepaint: false,
                              child: FitTrackAmbientBackdrop(
                                key: const Key(
                                  'active_workout_header_motion_backdrop',
                                ),
                                primaryStyle:
                                    FitTrackAmbientStyle.heartRateRings,
                                secondaryStyle:
                                    FitTrackAmbientStyle.energyPulse,
                                accentColor: _active
                                    ? brand.electricLime
                                    : semantic.success,
                                intensity: _active ? 0.68 : 0.36,
                                opacity: _active ? 0.20 : 0.12,
                                visible: widget.visible,
                                enabled:
                                    _active ||
                                    _session.status ==
                                        WorkoutSessionStatus.completed,
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        ExcludeSemantics(
                                          child: Container(
                                            width: AppSpacing.sm,
                                            height: AppSpacing.sm,
                                            decoration: BoxDecoration(
                                              color: _active
                                                  ? brand.electricLime
                                                  : _session.status ==
                                                        WorkoutSessionStatus
                                                            .completed
                                                  ? semantic.success
                                                  : colors.onSurfaceVariant,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.sm),
                                        Expanded(
                                          child: Text(
                                            _statusLabel,
                                            style: theme.textTheme.titleMedium
                                                ?.copyWith(
                                                  color: _active
                                                      ? brand.electricLime
                                                      : _session.status ==
                                                            WorkoutSessionStatus
                                                                .completed
                                                      ? semantic
                                                            .onSuccessContainer
                                                      : colors.onSurface,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    if (_active)
                                      Text(
                                        'Elapsed $_elapsed',
                                        style: AppTypography.metricMedium(
                                          theme.brightness,
                                        ).copyWith(color: brand.onSurface),
                                      )
                                    else if (_session.status ==
                                        WorkoutSessionStatus.completed)
                                      Text(
                                        formatWorkoutSessionDuration(_session),
                                        style:
                                            AppTypography.metricCompact(
                                              theme.brightness,
                                            ).copyWith(
                                              color:
                                                  semantic.onSuccessContainer,
                                            ),
                                      ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      'Started ${_session.startedAt.toLocal()}',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: _active
                                                ? brand.onSurface.withValues(
                                                    alpha: 0.82,
                                                  )
                                                : _session.status ==
                                                      WorkoutSessionStatus
                                                          .completed
                                                ? semantic.onSuccessContainer
                                                : colors.onSurfaceVariant,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      '$_completedSets of $_totalSets logged sets completed',
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: _active
                                                ? brand.onSurface
                                                : _session.status ==
                                                      WorkoutSessionStatus
                                                          .completed
                                                ? semantic.onSuccessContainer
                                                : colors.onSurface,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (_active || _session.notes?.isNotEmpty == true)
                            Padding(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (_active) ...[
                                    TextField(
                                      controller: _name,
                                      maxLength: 100,
                                      decoration: const InputDecoration(
                                        labelText: 'Workout name',
                                      ),
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    TextField(
                                      controller: _notes,
                                      maxLines: 2,
                                      maxLength: 1000,
                                      decoration: const InputDecoration(
                                        labelText: 'Workout notes (optional)',
                                      ),
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: FilledButton.tonal(
                                        onPressed: _saving
                                            ? null
                                            : _saveDetails,
                                        child: Text(
                                          _saving ? 'Saving…' : 'Save details',
                                        ),
                                      ),
                                    ),
                                  ] else if (_session.notes?.isNotEmpty == true)
                                    Text(
                                      _session.notes!,
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    SectionHeader(
                      title: 'Exercises',
                      metadata:
                          '${_exercises.length} ${_exercises.length == 1 ? 'exercise' : 'exercises'}',
                      action: _active
                          ? FilledButton.icon(
                              key: const Key('active_add_exercise'),
                              onPressed: _addExercise,
                              icon: const ExcludeSemantics(
                                child: Icon(
                                  Icons.add,
                                  size: AppIconSizes.standard,
                                ),
                              ),
                              label: const Text('Add'),
                            )
                          : null,
                    ),
                    if (_exercises.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.md,
                        ),
                        child: Text(
                          'No exercises in this workout yet.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    for (var index = 0; index < _exercises.length; index++)
                      _exerciseCard(index),
                    if (_active) ...[
                      const SizedBox(height: AppSpacing.lg),
                      FilledButton.icon(
                        key: const Key('complete_workout'),
                        onPressed: _saving
                            ? null
                            : () => _finish(complete: true),
                        icon: const ExcludeSemantics(
                          child: Icon(
                            Icons.check_circle_outline,
                            size: AppIconSizes.standard,
                          ),
                        ),
                        label: const Text('Complete workout'),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      OutlinedButton(
                        key: const Key('abandon_workout'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.error,
                          side: BorderSide(
                            color: colors.error.withValues(alpha: 0.5),
                          ),
                        ),
                        onPressed: _saving
                            ? null
                            : () => _finish(complete: false),
                        child: const Text('Abandon workout'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  int? get _currentExerciseIndex {
    if (!_active) return null;
    for (var i = 0; i < _exercises.length; i++) {
      final item = _exercises[i];
      final sets = _sets[item.id] ?? const <WorkoutSet>[];
      final completed = sets.where((set) => set.isCompleted).length;
      if (item.plannedSets <= 0 || completed < item.plannedSets) {
        return i;
      }
    }
    return null;
  }

  Widget _exerciseCard(int index) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);
    final item = _exercises[index];
    final sets = _sets[item.id] ?? const <WorkoutSet>[];
    final completedSets = sets.where((set) => set.isCompleted).length;
    final isDone = item.plannedSets > 0 && completedSets >= item.plannedSets;
    final isCurrent = _active && index == _currentExerciseIndex;
    final key =
        '${item.exercise.isCustom ? 'custom' : 'builtIn'}:${item.exercise.exerciseId}';
    final label =
        _exerciseNames[key] ??
        (item.exercise.isCustom
            ? 'Unavailable custom exercise'
            : item.exercise.exerciseId);
    final statusBadgeLabel = isDone
        ? 'Done'
        : isCurrent
        ? 'Current'
        : null;
    return Card(
      key: Key('active_exercise_${item.id}'),
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      shape: isCurrent
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.card),
              side: BorderSide(color: colors.primary, width: 1.5),
            )
          : null,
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
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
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
                    icon: Icon(Icons.delete_outline, color: colors.error),
                  ),
                ],
              ],
            ),
            if (statusBadgeLabel != null) ...[
              const SizedBox(height: AppSpacing.xs),
              DecoratedBox(
                key: Key('active_exercise_status_${item.id}'),
                decoration: BoxDecoration(
                  color: isDone
                      ? semantic.successContainer
                      : colors.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  child: Text(
                    statusBadgeLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isDone
                          ? semantic.onSuccessContainer
                          : colors.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xs),
            Text(
              _planLabel(item),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              '$completedSets/${item.plannedSets} planned sets complete · ${sets.length} logged',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (item.notes?.isNotEmpty == true) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(item.notes!, style: theme.textTheme.bodySmall),
            ],
            for (final set in sets) ...[
              const SizedBox(height: AppSpacing.xs),
              Material(
                key: Key('active_set_row_${set.id}'),
                color: set.isCompleted
                    ? semantic.successContainer.withValues(alpha: 0.35)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadii.compact),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadii.compact),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                  ),
                  leading: Checkbox(
                    value: set.isCompleted,
                    onChanged: !_active ? null : (_) => _toggleSet(set),
                    semanticLabel: 'Set ${set.setNumber} complete',
                  ),
                  title: Text(
                    'Set ${set.setNumber}: ${formatWorkoutSetLoad(set)} × ${set.repetitions} reps',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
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
                              icon: Icon(
                                Icons.delete_outline,
                                color: colors.error,
                              ),
                            ),
                          ],
                        )
                      : null,
                ),
              ),
            ],
            if (_active) ...[
              const SizedBox(height: AppSpacing.xs),
              OutlinedButton.icon(
                key: Key('log_set_${item.id}'),
                onPressed: () => _editSet(item),
                icon: const ExcludeSemantics(
                  child: Icon(Icons.add, size: AppIconSizes.standard),
                ),
                label: const Text('Log set'),
              ),
            ],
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
    this.catalogExercise,
    this.set,
  });
  final WorkoutSessionExercise exercise;
  final WorkoutSetRepository repository;
  final Exercise? catalogExercise;
  final WorkoutSet? set;

  @override
  State<_WorkoutSetDialog> createState() => _WorkoutSetDialogState();
}

class _WorkoutSetDialogState extends State<_WorkoutSetDialog> {
  late final TextEditingController _loadValue;
  late final TextEditingController _repetitions;
  late final TextEditingController _notes;
  late WorkoutLoadType _loadType;
  late WorkoutLoadUnit _loadUnit;
  WorkoutLoadBasis? _loadBasis;
  bool _isLegacyUnspecified = false;
  bool _completed = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.set;
    if (existing != null) {
      _loadType = existing.loadType;
      _loadUnit = existing.loadUnit;
      if (existing.loadType == WorkoutLoadType.mass &&
          existing.loadBasis == WorkoutLoadBasis.legacyUnspecified) {
        _isLegacyUnspecified = true;
        _loadBasis = null;
      } else {
        _loadBasis = existing.loadBasis;
      }
      _loadValue = TextEditingController(
        text: existing.loadType == WorkoutLoadType.bodyweight
            ? ''
            : formatCompactWorkoutNumber(existing.loadValue),
      );
      _completed = existing.isCompleted;
    } else {
      final targetType = widget.exercise.targetLoadType;
      final catalogDefault = resolveDefaultLoadForExercise(
        widget.catalogExercise,
      );
      if (targetType != null) {
        _loadType = targetType;
        _loadUnit =
            widget.exercise.targetLoadUnit ??
            defaultUnitForLoadType(targetType);
        if (targetType == WorkoutLoadType.mass &&
            widget.exercise.targetLoadBasis ==
                WorkoutLoadBasis.legacyUnspecified) {
          _isLegacyUnspecified = true;
          _loadBasis = null;
        } else {
          _loadBasis = widget.exercise.targetLoadBasis;
        }
        _loadValue = TextEditingController(
          text:
              (targetType == WorkoutLoadType.bodyweight ||
                  widget.exercise.targetLoadValue == null)
              ? ''
              : formatCompactWorkoutNumber(widget.exercise.targetLoadValue!),
        );
      } else if (widget.exercise.targetWeightKg != null) {
        _loadType = WorkoutLoadType.mass;
        _loadUnit = WorkoutLoadUnit.kg;
        _isLegacyUnspecified = true;
        _loadBasis = null;
        _loadValue = TextEditingController(
          text: formatCompactWorkoutNumber(widget.exercise.targetWeightKg!),
        );
      } else if (catalogDefault != null) {
        _loadType = catalogDefault.loadType;
        _loadUnit = catalogDefault.loadUnit;
        _loadBasis = catalogDefault.loadBasis;
        _loadValue = TextEditingController();
      } else {
        _loadType = WorkoutLoadType.mass;
        _loadUnit = WorkoutLoadUnit.kg;
        _loadBasis = null;
        _loadValue = TextEditingController();
      }
      _completed = false;
    }
    _repetitions = TextEditingController(
      text:
          (existing?.repetitions ?? widget.exercise.targetRepetitions)
              ?.toString() ??
          '',
    );
    _notes = TextEditingController(text: existing?.notes ?? '');
  }

  @override
  void dispose() {
    _loadValue.dispose();
    _repetitions.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _onLoadTypeChanged(WorkoutLoadType? next) {
    if (next == null) return;
    setState(() {
      _loadType = next;
      _loadUnit = defaultUnitForLoadType(next, currentMassUnit: _loadUnit);
      _loadBasis = defaultBasisForLoadType(next, currentMassBasis: _loadBasis);
      if (next == WorkoutLoadType.bodyweight) {
        _loadValue.clear();
      }
      _error = null;
    });
  }

  Future<void> _save() async {
    final reps = int.tryParse(_repetitions.text.trim());
    if (reps == null || reps < 1) {
      setState(() => _error = 'Enter positive whole-number repetitions.');
      return;
    }
    final validation = validateAndResolveLoadInput(
      loadType: _loadType,
      rawValue: _loadValue.text,
      loadUnit: _loadUnit,
      loadBasis: _loadBasis,
      optional: false,
    );
    final ResolvedWorkoutLoad resolved;
    switch (validation) {
      case WorkoutLoadInputInvalid(:final message):
        setState(() => _error = message);
        return;
      case WorkoutLoadInputValid(:final load):
        if (load == null) {
          setState(() => _error = 'Check the entered load values.');
          return;
        }
        resolved = load;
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
          weightKg: resolved.weightKg,
          loadType: resolved.loadType,
          loadValue: resolved.loadValue,
          loadUnit: resolved.loadUnit,
          loadBasis: resolved.loadBasis,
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
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Check the entered set values.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Workout service is temporarily unavailable. Please retry.';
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkoutLoadFields(
            keyPrefix: 'active_set_load',
            loadType: _loadType,
            loadUnit: _loadUnit,
            loadBasis: _loadBasis,
            valueController: _loadValue,
            enabled: !_saving,
            isLegacyUnspecified: _isLegacyUnspecified,
            stackMassFields:
                ((MediaQuery.sizeOf(context).width - 80).clamp(280.0, 560.0) -
                    48) <
                340,
            onLoadTypeChanged: _onLoadTypeChanged,
            onLoadUnitChanged: (unit) => setState(() {
              _loadUnit = unit;
              _error = null;
            }),
            onLoadBasisChanged: (basis) => setState(() {
              _loadBasis = basis;
              _error = null;
            }),
            onValueChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _repetitions,
            enabled: !_saving,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Repetitions'),
          ),
          TextField(
            controller: _notes,
            enabled: !_saving,
            maxLength: 1000,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
          ),
          CheckboxListTile(
            value: _completed,
            onChanged: _saving
                ? null
                : (value) => setState(() => _completed = value ?? false),
            title: const Text('Set complete'),
            contentPadding: EdgeInsets.zero,
          ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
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

String _planLabel(WorkoutSessionExercise item) {
  final targetLoad = formatWorkoutTargetLoad(
    targetWeightKg: item.targetWeightKg,
    targetLoadType: item.targetLoadType,
    targetLoadValue: item.targetLoadValue,
    targetLoadUnit: item.targetLoadUnit,
    targetLoadBasis: item.targetLoadBasis,
  );
  return 'Plan: ${item.plannedSets} sets'
      '${item.targetRepetitions == null ? '' : ' · ${item.targetRepetitions} reps'}'
      '${targetLoad == null ? '' : ' · $targetLoad'}';
}

String _failureMessage(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated => 'Sign in again to manage workouts.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'This workout is not available for the current account.',
  WorkoutFailureKind.notFound || WorkoutFailureKind.referenceConflict =>
    'The workout or exercise is no longer available.',
  WorkoutFailureKind.invalidData =>
    'Check the entered workout details and try again.',
  WorkoutFailureKind.conflict =>
    'This workout changed elsewhere. Refresh and retry.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected =>
    'Workout service is temporarily unavailable. Please retry.',
};
