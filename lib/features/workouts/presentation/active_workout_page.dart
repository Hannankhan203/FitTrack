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
import 'active_rest_timer_controller.dart';
import 'exercise_details_page.dart';
import 'exercise_repository_scope.dart';
import 'searchable_exercise_picker.dart';
import 'workout_load_formatting.dart';
import 'workout_load_input.dart';

class ActiveWorkoutPage extends StatefulWidget {
  const ActiveWorkoutPage({
    required this.session,
    required this.sessionRepository,
    required this.setRepository,
    required this.exerciseRepository,
    this.visible = true,
    this.nowUtc,
    this.restTimerStore,
    super.key,
  });
  final WorkoutSession session;
  final WorkoutSessionRepository sessionRepository;
  final WorkoutSetRepository setRepository;
  final ExerciseRepository exerciseRepository;
  final bool visible;
  final DateTime Function()? nowUtc;
  final LocalActiveRestTimerStore? restTimerStore;

  @override
  State<ActiveWorkoutPage> createState() => _ActiveWorkoutPageState();
}

class _ActiveWorkoutPageState extends State<ActiveWorkoutPage>
    with WidgetsBindingObserver {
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
  late final ActiveRestTimerController _restTimer;
  final Set<String> _togglingSetIds = <String>{};
  int _setCompletionEpoch = 0;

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
    WidgetsBinding.instance.addObserver(this);
    _restTimer = ActiveRestTimerController(
      ownerUserId: widget.session.ownerId,
      sessionId: widget.session.id,
      nowUtc: widget.nowUtc,
      store:
          widget.restTimerStore ??
          LocalActiveRestTimerStore(nowUtc: widget.nowUtc),
    )..addListener(_onRestTimerChanged);
    if (_active) {
      unawaited(_restTimer.restore());
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _active) setState(() {});
    });
    _load();
  }

  void _onRestTimerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _restTimer.reconcileNow();
      if (mounted && _active) {
        setState(() {});
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _restTimer.removeListener(_onRestTimerChanged);
    _restTimer.dispose();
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
          if (!_active) {
            unawaited(_restTimer.clearForSessionEnd());
          } else if (_restTimer.state.sessionExerciseId
              case final activeRestExerciseId?) {
            if (!value.any((item) => item.id == activeRestExerciseId)) {
              _restTimer.handleExerciseRemoved(activeRestExerciseId);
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
    final selectedKeys = {
      for (final item in _exercises)
        '${item.exercise.isCustom ? 'custom' : 'builtIn'}:${item.exercise.exerciseId}',
    };
    final picked = await showSearchableExercisePicker(
      context: context,
      exerciseRepository: widget.exerciseRepository,
      selectedKeys: selectedKeys,
      excludeCardio: true,
      title: 'Add exercise',
      keyPrefix: 'active',
      itemKeyPrefix: 'active_pick',
    );
    if (picked == null || !mounted) return;
    if (picked.type == ExerciseType.cardio) return;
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

  Future<void> _openExerciseDetails(Exercise exercise) async {
    final hasScope = ExerciseRepositoryScope.maybeOf(context) != null;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) {
          final page = ExerciseDetailsPage(exerciseId: exercise.id);
          if (hasScope) return page;
          return ExerciseRepositoryScope(
            repository: widget.exerciseRepository,
            child: page,
          );
        },
      ),
    );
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
        _restTimer.handleExerciseRemoved(item.id);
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

  void _startRestForCompletedSet(
    WorkoutSessionExercise sessionExercise,
    WorkoutSet savedSet,
  ) {
    if (!_active || !savedSet.isCompleted) return;
    final key =
        '${sessionExercise.exercise.isCustom ? 'custom' : 'builtIn'}:${sessionExercise.exercise.exerciseId}';
    final catalogExercise = _exerciseCatalog[key];
    final exerciseName =
        _exerciseNames[key] ??
        (sessionExercise.exercise.isCustom
            ? 'Custom exercise'
            : sessionExercise.exercise.exerciseId);
    final eventKey =
        '${savedSet.id}:${savedSet.updatedAt.toUtc().microsecondsSinceEpoch}:$_setCompletionEpoch';
    _restTimer.startForCompletedSet(
      sessionExercise: sessionExercise,
      catalogExercise: catalogExercise,
      exerciseName: exerciseName,
      setEventKey: eventKey,
    );
  }

  Future<void> _editSet(
    WorkoutSessionExercise exercise, [
    WorkoutSet? set,
  ]) async {
    final key =
        '${exercise.exercise.isCustom ? 'custom' : 'builtIn'}:${exercise.exercise.exerciseId}';
    final saved = await showDialog<WorkoutSet?>(
      context: context,
      builder: (context) => _WorkoutSetDialog(
        set: set,
        exercise: exercise,
        catalogExercise: _exerciseCatalog[key],
        repository: widget.setRepository,
      ),
    );
    if (saved == null || !mounted) return;
    final becameCompleted =
        saved.isCompleted && (set == null || !set.isCompleted);
    final becameUncompleted = !saved.isCompleted && (set?.isCompleted ?? false);
    await _load();
    if (!mounted || !_active) return;
    if (becameCompleted) {
      final latestExercise =
          _exercises.where((item) => item.id == exercise.id).firstOrNull ??
          exercise;
      _startRestForCompletedSet(latestExercise, saved);
    } else if (becameUncompleted) {
      _setCompletionEpoch++;
    }
  }

  Future<void> _toggleSet(WorkoutSet set) async {
    if (_togglingSetIds.contains(set.id)) return;
    if (set.loadBasis == WorkoutLoadBasis.legacyUnspecified) {
      _message(
        'Edit set ${set.setNumber} to select Total or Per hand before updating it.',
      );
      return;
    }
    final becomingCompleted = !set.isCompleted;
    final priorExercise = _exercises
        .where((item) => item.id == set.sessionExerciseId)
        .firstOrNull;
    _togglingSetIds.add(set.id);
    WorkoutResult<WorkoutSet> result;
    try {
      result = await widget.setRepository.saveSet(
        set.sessionExerciseId,
        WorkoutSetDraft(
          id: set.id,
          repetitions: set.repetitions,
          weightKg: set.weightKg,
          loadType: set.loadType,
          loadValue: set.loadValue,
          loadUnit: set.loadUnit,
          loadBasis: set.loadBasis,
          isCompleted: becomingCompleted,
          notes: set.notes,
        ),
      );
    } finally {
      _togglingSetIds.remove(set.id);
    }
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<WorkoutSet>(:final value):
        await _load();
        if (!mounted || !_active) return;
        if (becomingCompleted && value.isCompleted) {
          final latestExercise =
              _exercises
                  .where((item) => item.id == set.sessionExerciseId)
                  .firstOrNull ??
              priorExercise;
          if (latestExercise != null) {
            _startRestForCompletedSet(latestExercise, value);
          }
        } else if (!becomingCompleted) {
          _setCompletionEpoch++;
        }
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
        await _restTimer.clearForSessionEnd();
        if (!mounted) return;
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
                    if (_active && _restTimer.state.isVisible) ...[
                      const SizedBox(height: AppSpacing.md),
                      _ActiveRestTimerCard(
                        state: _restTimer.state,
                        onPauseResume: () {
                          if (_restTimer.state.status ==
                              ActiveRestTimerStatus.running) {
                            _restTimer.pause();
                          } else if (_restTimer.state.status ==
                              ActiveRestTimerStatus.paused) {
                            _restTimer.resume();
                          }
                        },
                        onReset: _restTimer.reset,
                        onSkip: _restTimer.skip,
                        onAdjustSeconds: _restTimer.adjustSeconds,
                      ),
                    ],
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
    final catalogExercise = _exerciseCatalog[key];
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
    final headerActions = <Widget>[
      if (catalogExercise != null)
        IconButton(
          key: Key('active_exercise_details_${item.id}'),
          tooltip: 'Inspect exercise details',
          onPressed: () => _openExerciseDetails(catalogExercise),
          icon: const Icon(Icons.info_outline),
        ),
      if (_active) ...[
        IconButton(
          tooltip: 'Move up',
          onPressed: index == 0 ? null : () => _moveExercise(index, -1),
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
    ];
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
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                final title = Text(
                  '${index + 1}. $label',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                );
                if (headerActions.isEmpty) return title;
                if (constraints.maxWidth >= 420 && textScale < 1.3) {
                  return Row(
                    children: [
                      Expanded(child: title),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: headerActions,
                      ),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(spacing: AppSpacing.xs, children: headerActions),
                  ],
                );
              },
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
              _planLabel(item, catalogExercise: catalogExercise),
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
        case WorkoutSuccess<WorkoutSet>(:final value):
          Navigator.pop(context, value);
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
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Save set'),
      ),
    ],
  );
}

class _ActiveRestTimerCard extends StatelessWidget {
  const _ActiveRestTimerCard({
    required this.state,
    required this.onPauseResume,
    required this.onReset,
    required this.onSkip,
    required this.onAdjustSeconds,
  });

  final ActiveRestTimerState state;
  final VoidCallback onPauseResume;
  final VoidCallback onReset;
  final VoidCallback onSkip;
  final ValueChanged<int> onAdjustSeconds;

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
    final isRunning = state.status == ActiveRestTimerStatus.running;
    final isPaused = state.status == ActiveRestTimerStatus.paused;
    final isCompleted = state.status == ActiveRestTimerStatus.completed;

    final accentColor = isCompleted
        ? semantic.success
        : isPaused
        ? colors.secondary
        : brand.electricLime;
    final statusText = isCompleted
        ? 'Rest complete'
        : isPaused
        ? 'Rest paused'
        : 'Resting';
    final statusIcon = isCompleted
        ? Icons.check_circle_outline
        : isPaused
        ? Icons.pause_circle_outline
        : Icons.timer_outlined;

    final sourceLabel = state.durationSource == RestDurationSource.templateOverride
        ? 'Template rest'
        : 'Default rest';
    final configuredCompact = formatRestDurationCompact(
      state.configuredDurationSeconds,
    );
    final detailCaption = state.isTemporarilyAdjusted
        ? 'Adjusted for this rest · $sourceLabel stays $configuredCompact'
        : '$sourceLabel · $configuredCompact';

    final canDecrease =
        !isCompleted &&
        state.remainingSeconds > ActiveRestTimerController.minAdjustedSeconds;
    final canIncrease =
        !isCompleted &&
        state.remainingSeconds < ActiveRestTimerController.maxAdjustedSeconds;

    return Card(
      key: const Key('active_rest_timer_card'),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: accentColor, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  liveRegion: true,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? semantic.successContainer
                          : isPaused
                          ? colors.secondaryContainer
                          : brand.surface,
                      borderRadius: BorderRadius.circular(AppRadii.compact),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xs,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              statusIcon,
                              size: AppIconSizes.small,
                              color: isCompleted
                                  ? semantic.onSuccessContainer
                                  : isPaused
                                  ? colors.onSecondaryContainer
                                  : brand.electricLime,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            statusText,
                            key: const Key('active_rest_timer_status'),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: isCompleted
                                  ? semantic.onSuccessContainer
                                  : isPaused
                                  ? colors.onSecondaryContainer
                                  : brand.electricLime,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (state.exerciseName != null)
                  Text(
                    state.exerciseName!,
                    key: const Key('active_rest_timer_exercise'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  formatRestCountdown(state.remainingSeconds),
                  key: const Key('active_rest_timer_remaining'),
                  style: AppTypography.metricMedium(theme.brightness).copyWith(
                    color: isCompleted
                        ? semantic.success
                        : colors.onSurface,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    detailCaption,
                    key: const Key('active_rest_timer_caption'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: LinearProgressIndicator(
                key: const Key('active_rest_timer_progress'),
                value: state.progress,
                minHeight: 6,
                backgroundColor: colors.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(accentColor),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                if (!isCompleted) ...[
                  OutlinedButton(
                    key: const Key('rest_timer_minus_15'),
                    onPressed: canDecrease
                        ? () => onAdjustSeconds(
                            -ActiveRestTimerController.defaultStepSeconds,
                          )
                        : null,
                    child: const Text('-15s'),
                  ),
                  OutlinedButton(
                    key: const Key('rest_timer_plus_15'),
                    onPressed: canIncrease
                        ? () => onAdjustSeconds(
                            ActiveRestTimerController.defaultStepSeconds,
                          )
                        : null,
                    child: const Text('+15s'),
                  ),
                  FilledButton.tonalIcon(
                    key: const Key('rest_timer_pause_resume'),
                    onPressed: onPauseResume,
                    icon: ExcludeSemantics(
                      child: Icon(
                        isRunning
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: AppIconSizes.standard,
                      ),
                    ),
                    label: Text(isRunning ? 'Pause' : 'Resume'),
                  ),
                ],
                OutlinedButton.icon(
                  key: const Key('rest_timer_reset'),
                  onPressed: onReset,
                  icon: const ExcludeSemantics(
                    child: Icon(
                      Icons.replay_rounded,
                      size: AppIconSizes.standard,
                    ),
                  ),
                  label: const Text('Reset'),
                ),
                TextButton(
                  key: const Key('rest_timer_skip'),
                  onPressed: onSkip,
                  child: Text(isCompleted ? 'Dismiss' : 'Skip'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _planLabel(
  WorkoutSessionExercise item, {
  Exercise? catalogExercise,
}) {
  final targetLoad = formatWorkoutTargetLoad(
    targetWeightKg: item.targetWeightKg,
    targetLoadType: item.targetLoadType,
    targetLoadValue: item.targetLoadValue,
    targetLoadUnit: item.targetLoadUnit,
    targetLoadBasis: item.targetLoadBasis,
  );
  final resolvedRest = resolveRestDurationForSessionExercise(
    sessionExercise: item,
    catalogExercise: catalogExercise,
  );
  final restLabel = resolvedRest == null
      ? null
      : 'Rest ${formatRestDurationCompact(resolvedRest.seconds)}'
            '${resolvedRest.source == RestDurationSource.templateOverride ? ' (template)' : ''}';
  return 'Plan: ${item.plannedSets} sets'
      '${item.targetRepetitions == null ? '' : ' · ${item.targetRepetitions} reps'}'
      '${targetLoad == null ? '' : ' · $targetLoad'}'
      '${restLabel == null ? '' : ' · $restLabel'}';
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
