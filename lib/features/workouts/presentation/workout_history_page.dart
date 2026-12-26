import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/destination_empty_state.dart';
import '../../../shared/widgets/metric_tile.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/timeline_row.dart';
import '../domain/exercise.dart';
import '../domain/exercise_repository.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'workout_load_formatting.dart';

class WorkoutSessionDetailsResult {
  const WorkoutSessionDetailsResult.updated([this.session]) : deleted = false;
  const WorkoutSessionDetailsResult.deleted([this.session]) : deleted = true;

  final WorkoutSession? session;
  final bool deleted;
}

/// Bounded read-only history. All persistence calls remain behind repositories.
class WorkoutHistoryPage extends StatefulWidget {
  const WorkoutHistoryPage({
    required this.sessions,
    required this.sets,
    required this.exercises,
    this.visible = true,
    super.key,
  });
  final WorkoutSessionRepository sessions;
  final WorkoutSetRepository sets;
  final ExerciseRepository exercises;
  final bool visible;

  @override
  State<WorkoutHistoryPage> createState() => _WorkoutHistoryPageState();
}

class _WorkoutHistoryPageState extends State<WorkoutHistoryPage> {
  static const _pageSize = 20;
  final _items = <_HistoryItem>[];
  WorkoutSessionStatus? _status = WorkoutSessionStatus.completed;
  DateTimeRange? _range;
  bool _loading = true, _moreLoading = false, _hasMore = true;
  String? _error;

  WorkoutHistoryRepository? get _history =>
      widget.sessions is WorkoutHistoryRepository
      ? widget.sessions as WorkoutHistoryRepository
      : null;
  WorkoutSetBatchRepository? get _batchSets =>
      widget.sets is WorkoutSetBatchRepository
      ? widget.sets as WorkoutSetBatchRepository
      : null;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    final history = _history;
    if (history == null) {
      setState(() {
        _loading = false;
        _error =
            'Workout history is unavailable. Please update the app and retry.';
      });
      return;
    }
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _items.clear();
        _hasMore = true;
      });
    } else {
      setState(() {
        _moreLoading = true;
        _error = null;
      });
    }
    final from = _range == null
        ? null
        : DateTime(_range!.start.year, _range!.start.month, _range!.start.day);
    final through = _range == null
        ? null
        : DateTime(
            _range!.end.year,
            _range!.end.month,
            _range!.end.day,
            23,
            59,
            59,
            999,
          );
    final result = await history.history(
      status: _status,
      from: from,
      through: through,
      before: reset || _items.isEmpty ? null : _items.last.session,
      limit: _pageSize,
    );
    if (!mounted) return;
    if (result case WorkoutFailure<List<WorkoutSession>>(:final kind)) {
      setState(() {
        _loading = false;
        _moreLoading = false;
        _error = _historyFailure(kind);
      });
      return;
    }
    final sessions = (result as WorkoutSuccess<List<WorkoutSession>>).value;
    final exerciseResult = await history.exercisesForSessions(
      sessions.map((e) => e.id).toList(),
    );
    if (!mounted) return;
    if (exerciseResult case WorkoutFailure<List<WorkoutSessionExercise>>(
      :final kind,
    )) {
      setState(() {
        _loading = false;
        _moreLoading = false;
        _error = _historyFailure(kind);
      });
      return;
    }
    final exerciseRows =
        (exerciseResult as WorkoutSuccess<List<WorkoutSessionExercise>>).value;
    final batchSets = _batchSets;
    WorkoutResult<List<WorkoutSet>> setResult;
    if (batchSets != null) {
      setResult = await batchSets.setsForExercises(
        exerciseRows.map((e) => e.id).toList(),
      );
    } else {
      final allSets = <WorkoutSet>[];
      WorkoutFailure<List<WorkoutSet>>? failure;
      for (final exercise in exerciseRows) {
        final result = await widget.sets.listSets(exercise.id);
        if (result case WorkoutFailure<List<WorkoutSet>>(:final kind)) {
          failure = WorkoutFailure(kind);
          break;
        }
        allSets.addAll((result as WorkoutSuccess<List<WorkoutSet>>).value);
      }
      setResult = failure ?? WorkoutSuccess(allSets);
    }
    if (!mounted) return;
    if (setResult case WorkoutFailure<List<WorkoutSet>>(:final kind)) {
      setState(() {
        _loading = false;
        _moreLoading = false;
        _error = _historyFailure(kind);
      });
      return;
    }
    final setRows = (setResult as WorkoutSuccess<List<WorkoutSet>>).value;
    final loaded = sessions.map((session) {
      final entries =
          exerciseRows.where((e) => e.sessionId == session.id).toList()
            ..sort((a, b) => a.order.compareTo(b.order));
      final sets = setRows
          .where((s) => entries.any((e) => e.id == s.sessionExerciseId))
          .toList();
      return _HistoryItem(session, entries, sets);
    }).toList();
    setState(() {
      _items.addAll(loaded);
      _hasMore = sessions.length == _pageSize;
      _loading = false;
      _moreLoading = false;
    });
  }

  Future<void> _chooseRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDateRange: _range,
    );
    if (range != null && mounted) {
      setState(() => _range = range);
      await _load(reset: true);
    }
  }

  Future<void> _open(WorkoutSession session) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutSessionDetailsPage(
          sessionId: session.id,
          sessions: widget.sessions,
          sets: widget.sets,
          exercises: widget.exercises,
        ),
      ),
    );
    if (mounted) await _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final brand =
        theme.extension<AppBrandColors>() ??
        (isDark ? AppBrandColors.dark : AppBrandColors.light);
    return Scaffold(
      appBar: AppBar(title: const Text('Workout History')),
      body: RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.pageContentWide,
            ),
            child: ListView(
              key: const Key('workout_history_list'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                AmbientMotionHost(
                  key: const Key('workout_history_header_motion_host'),
                  visible: widget.visible,
                  duration: FitTrackMotion.ambientDrift,
                  isolateRepaint: false,
                  builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
                    key: const Key('workout_history_header_motion_backdrop'),
                    progress: sharedProgress,
                    primaryStyle: FitTrackAmbientStyle.animatedGradient,
                    secondaryStyle: FitTrackAmbientStyle.flowingLines,
                    gradientColors: [
                      theme.colorScheme.primary.withValues(
                        alpha: isDark ? 0.30 : 0.14,
                      ),
                      theme.colorScheme.secondary.withValues(
                        alpha: isDark ? 0.22 : 0.10,
                      ),
                      brand.electricLime.withValues(
                        alpha: isDark ? 0.12 : 0.06,
                      ),
                    ],
                    accentColor: theme.colorScheme.primary,
                    secondaryAccentColor: theme.colorScheme.secondary,
                    intensity: 0.34,
                    opacity: isDark ? 0.13 : 0.08,
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    visible: widget.visible,
                    child: const SectionHeader(
                      title: 'Workout History',
                      prominent: true,
                      subtitle: 'Completed and abandoned workouts, ordered newest first.',
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    ChoiceChip(
                      key: const Key('history_filter_all'),
                      label: const Text('Completed'),
                      selected: _status == WorkoutSessionStatus.completed,
                      onSelected: (_) {
                        setState(
                          () => _status = WorkoutSessionStatus.completed,
                        );
                        _load(reset: true);
                      },
                    ),
                    ChoiceChip(
                      key: const Key('history_filter_abandoned'),
                      label: const Text('Abandoned'),
                      selected: _status == WorkoutSessionStatus.abandoned,
                      onSelected: (_) {
                        setState(
                          () => _status = WorkoutSessionStatus.abandoned,
                        );
                        _load(reset: true);
                      },
                    ),
                    OutlinedButton.icon(
                      key: const Key('history_date_filter'),
                      onPressed: _chooseRange,
                      icon: const ExcludeSemantics(
                        child: Icon(
                          Icons.date_range,
                          size: AppIconSizes.standard,
                        ),
                      ),
                      label: Text(
                        _range == null
                            ? 'Date range'
                            : '${_date(_range!.start)} – ${_date(_range!.end)}',
                      ),
                    ),
                    if (_range != null)
                      TextButton(
                        onPressed: () {
                          setState(() => _range = null);
                          _load(reset: true);
                        },
                        child: const Text('Clear dates'),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: AppLoadingIndicator(
                      key: Key('history_loading'),
                      message: 'Loading workout history…',
                      presentation: LoadingPresentation.section,
                    ),
                  ),
                if (!_loading && _error != null)
                  _ErrorPanel(
                    message: _error!,
                    onRetry: () => _load(reset: _items.isEmpty),
                  ),
                if (!_loading && _error == null && _items.isEmpty)
                  DestinationEmptyState(
                    key: const Key('history_empty'),
                    icon: Icons.history,
                    title: _status == WorkoutSessionStatus.abandoned
                        ? 'No abandoned workouts'
                        : 'No completed workouts',
                    message: _status == WorkoutSessionStatus.abandoned
                        ? 'No abandoned workouts in this range.'
                        : 'No completed workouts in this range.',
                  ),
                if (_items.isNotEmpty) ...[
                  SectionHeader(
                    title: _status == WorkoutSessionStatus.abandoned
                        ? 'Abandoned workouts'
                        : 'Completed workouts',
                    metadata: _range == null
                        ? 'Most recent records first'
                        : '${_date(_range!.start)} – ${_date(_range!.end)}',
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                for (final item in _items)
                  Card(
                    key: Key('history_${item.session.id}'),
                    child: TimelineRow(
                      title: item.session.name,
                      metadata:
                          '${_date(item.session.startedAt)} · ${_historyTiming(item.session)} · ${_statusLabel(item.session.status)}\n${item.exercises.length} ${item.exercises.length == 1 ? 'exercise' : 'exercises'} · ${item.completedSets} completed ${item.completedSets == 1 ? 'set' : 'sets'} · ${item.repetitions} reps · ${_duration(item.session)}',
                      leading: ExcludeSemantics(
                        child: CircleAvatar(
                          backgroundColor:
                              item.session.status ==
                                  WorkoutSessionStatus.completed
                              ? theme.colorScheme.primaryContainer
                              : theme.colorScheme.secondaryContainer,
                          foregroundColor:
                              item.session.status ==
                                  WorkoutSessionStatus.completed
                              ? theme.colorScheme.onPrimaryContainer
                              : theme.colorScheme.onSecondaryContainer,
                          child: Icon(
                            item.session.isManualLog
                                ? Icons.edit_note_outlined
                                : Icons.fitness_center_outlined,
                            size: AppIconSizes.standard,
                          ),
                        ),
                      ),
                      trailing: ExcludeSemantics(
                        child: Icon(
                          Icons.chevron_right,
                          size: AppIconSizes.standard,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      onTap: () => _open(item.session),
                    ),
                  ),
                if (_moreLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (_error == null && _hasMore && !_loading && !_moreLoading)
                  Center(
                    child: TextButton.icon(
                      key: const Key('history_load_more'),
                      onPressed: () => _load(reset: false),
                      icon: const ExcludeSemantics(
                        child: Icon(
                          Icons.expand_more,
                          size: AppIconSizes.standard,
                        ),
                      ),
                      label: const Text('Load older workouts'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class WorkoutSessionDetailsPage extends StatefulWidget {
  const WorkoutSessionDetailsPage({
    required this.sessionId,
    required this.sessions,
    required this.sets,
    required this.exercises,
    this.visible = true,
    super.key,
  });
  final String sessionId;
  final WorkoutSessionRepository sessions;
  final WorkoutSetRepository sets;
  final ExerciseRepository exercises;
  final bool visible;
  @override
  State<WorkoutSessionDetailsPage> createState() =>
      _WorkoutSessionDetailsPageState();
}

class _WorkoutSessionDetailsPageState extends State<WorkoutSessionDetailsPage> {
  bool _loading = true;
  String? _error;
  WorkoutSession? _session;
  List<WorkoutSessionExercise> _entries = const [];
  List<WorkoutSet> _sets = const [];
  Map<String, Exercise> _exerciseDetails = const {};
  Map<String, List<WorkoutSet>> _previousSets = const {};
  Map<String, WorkoutPreviousPerformance> _previous = const {};
  WorkoutHistoryRepository? get _history =>
      widget.sessions is WorkoutHistoryRepository
      ? widget.sessions as WorkoutHistoryRepository
      : null;
  WorkoutSetBatchRepository? get _batchSets =>
      widget.sets is WorkoutSetBatchRepository
      ? widget.sets as WorkoutSetBatchRepository
      : null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final sessionResult = await widget.sessions.getSession(widget.sessionId);
    if (!mounted) return;
    if (sessionResult case WorkoutFailure<WorkoutSession?>(:final kind)) {
      setState(() {
        _loading = false;
        _error = _historyFailure(kind);
      });
      return;
    }
    final session = (sessionResult as WorkoutSuccess<WorkoutSession?>).value;
    if (session == null || session.status == WorkoutSessionStatus.unfinished) {
      setState(() {
        _loading = false;
        _error = 'This historical workout is not available.';
      });
      return;
    }
    final exerciseResult = await widget.sessions.sessionExercises(session.id);
    if (!mounted) return;
    if (exerciseResult case WorkoutFailure<List<WorkoutSessionExercise>>(
      :final kind,
    )) {
      setState(() {
        _loading = false;
        _error = _historyFailure(kind);
      });
      return;
    }
    final entries =
        (exerciseResult as WorkoutSuccess<List<WorkoutSessionExercise>>).value;
    final batch = _batchSets;
    WorkoutResult<List<WorkoutSet>> setResult;
    if (batch != null) {
      setResult = await batch.setsForExercises(
        entries.map((e) => e.id).toList(),
      );
    } else {
      final all = <WorkoutSet>[];
      WorkoutFailure<List<WorkoutSet>>? failure;
      for (final entry in entries) {
        final result = await widget.sets.listSets(entry.id);
        if (result case WorkoutFailure<List<WorkoutSet>>(:final kind)) {
          failure = WorkoutFailure(kind);
          break;
        }
        all.addAll((result as WorkoutSuccess<List<WorkoutSet>>).value);
      }
      setResult = failure ?? WorkoutSuccess(all);
    }
    if (!mounted) return;
    if (setResult case WorkoutFailure<List<WorkoutSet>>(:final kind)) {
      setState(() {
        _loading = false;
        _error = _historyFailure(kind);
      });
      return;
    }
    final sets = (setResult as WorkoutSuccess<List<WorkoutSet>>).value;
    final previousResult = _history == null
        ? null
        : await _history!.previousPerformance(session.id);
    if (!mounted) return;
    if (previousResult is WorkoutFailure<List<WorkoutPreviousPerformance>>) {
      setState(() {
        _loading = false;
        _error = _historyFailure(previousResult.kind);
      });
      return;
    }
    final previous =
        previousResult is WorkoutSuccess<List<WorkoutPreviousPerformance>>
        ? previousResult.value
        : const <WorkoutPreviousPerformance>[];
    final previousEntries = previous
        .map((p) => p.previousExercise)
        .whereType<WorkoutSessionExercise>()
        .toList();
    final priorSetResult = batch == null || previousEntries.isEmpty
        ? const WorkoutSuccess<List<WorkoutSet>>([])
        : await batch.setsForExercises(
            previousEntries.map((e) => e.id).toList(),
          );
    if (!mounted) return;
    if (priorSetResult case WorkoutFailure<List<WorkoutSet>>(:final kind)) {
      setState(() {
        _loading = false;
        _error = _historyFailure(kind);
      });
      return;
    }
    final names = <String, Exercise>{
      for (final item in widget.exercises.getAllBuiltInExercises())
        _key(item): item,
    };
    final customEntries = entries.where((e) => e.exercise.isCustom).toList();
    if (customEntries.isNotEmpty) {
      final custom = await widget.exercises.getCustomExercises();
      if (!mounted) return;
      if (custom case ExerciseRepositorySuccess<List<Exercise>>(:final value)) {
        names.addAll({for (final item in value) _key(item): item});
      }
    }
    setState(() {
      _session = session;
      _entries = entries;
      _sets = sets;
      _exerciseDetails = names;
      _previous = {for (final item in previous) item.currentExerciseId: item};
      _previousSets = {
        for (final e in previousEntries)
          e.id: (priorSetResult as WorkoutSuccess<List<WorkoutSet>>).value
              .where((s) => s.sessionExerciseId == e.id)
              .toList(),
      };
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (isDark ? AppSemanticColors.dark : AppSemanticColors.light);
    final headerAccent = _session?.status == WorkoutSessionStatus.completed
        ? semantic.success
        : theme.colorScheme.primary;
    return Scaffold(
      appBar: AppBar(title: const Text('Workout details')),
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
                  child: _ErrorPanel(message: _error!, onRetry: _load),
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
                    AmbientMotionHost(
                      key: const Key('workout_session_details_motion_host'),
                      visible: widget.visible,
                      duration: FitTrackMotion.ambientDrift,
                      isolateRepaint: false,
                      builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
                        key: const Key(
                          'workout_session_details_motion_backdrop',
                        ),
                        progress: sharedProgress,
                        primaryStyle: FitTrackAmbientStyle.animatedGradient,
                        secondaryStyle: FitTrackAmbientStyle.flowingLines,
                        gradientColors: [
                          headerAccent.withValues(alpha: isDark ? 0.28 : 0.14),
                          theme.colorScheme.primary.withValues(
                            alpha: isDark ? 0.24 : 0.12,
                          ),
                          theme.colorScheme.secondary.withValues(
                            alpha: isDark ? 0.18 : 0.08,
                          ),
                        ],
                        accentColor: headerAccent,
                        secondaryAccentColor: theme.colorScheme.secondary,
                        intensity: 0.36,
                        opacity: isDark ? 0.14 : 0.09,
                        borderRadius: BorderRadius.circular(AppRadii.card),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        visible: widget.visible,
                        child: SectionHeader(
                          title: _session!.name,
                          prominent: true,
                          subtitle:
                              '${_statusLabel(_session!.status)} · ${_date(_session!.startedAt)}',
                          metadata: _historyTiming(_session!),
                          key: const Key('completed_workout_heading'),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        const spacing = AppSpacing.sm;
                        final columns = constraints.maxWidth >= 720
                            ? 4
                            : constraints.maxWidth >= 420
                            ? 2
                            : 1;
                        final width =
                            (constraints.maxWidth - spacing * (columns - 1)) /
                            columns;
                        final completedSets = _sets
                            .where((set) => set.isCompleted)
                            .length;
                        final repetitions = _sets.fold<int>(
                          0,
                          (total, set) => total + set.repetitions,
                        );
                        return Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            SizedBox(
                              width: width,
                              child: MetricTile(
                                label: 'Exercises',
                                value: '${_entries.length}',
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: MetricTile(
                                label: 'Completed sets',
                                value: '$completedSets',
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: MetricTile(
                                label: 'Repetitions',
                                value: '$repetitions',
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: MetricTile(
                                label: formatWorkoutDurationTileLabel(
                                  _session!,
                                ),
                                value:
                                    _session!.recordedDurationSeconds == null ||
                                        _session!.durationSource ==
                                            WorkoutDurationSource.none
                                    ? 'Not recorded'
                                    : formatWorkoutDurationValue(
                                        _session!.recordedDurationSeconds!,
                                      ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    if (_session!.notes != null)
                      _section('Workout notes', Text(_session!.notes!)),
                    const SizedBox(height: AppSpacing.md),
                    const SectionHeader(
                      title: 'Exercises and sets',
                      subtitle: 'Recorded values are shown as saved.',
                    ),
                    for (final entry
                        in (_entries.toList()
                          ..sort((a, b) => a.order.compareTo(b.order))))
                      _exerciseCard(entry, theme),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _exerciseCard(WorkoutSessionExercise entry, ThemeData theme) {
    final exercise =
        _exerciseDetails['${entry.exercise.isCustom ? 'custom' : 'builtIn'}:${entry.exercise.exerciseId}:${entry.exercise.ownerUserId ?? ''}'];
    final sets = _sets.where((s) => s.sessionExerciseId == entry.id).toList()
      ..sort((a, b) => a.setNumber.compareTo(b.setNumber));
    final previous = _previous[entry.id];
    final preservedManualName =
        exercise == null &&
            entry.exercise.isCustom &&
            _session!.isManualLog &&
            _entries.length == 1
        ? _session!.name
        : null;
    final exerciseTitle =
        exercise?.name ??
        preservedManualName ??
        (entry.exercise.isCustom
            ? 'Unavailable custom exercise'
            : 'Exercise details unavailable');
    final sourceLabel = entry.exercise.isCustom ? 'Custom' : 'Built-in';
    return Card(
      margin: const EdgeInsets.only(top: AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: '${entry.order}. $exerciseTitle',
              subtitle: exercise == null
                  ? (preservedManualName == null ? null : sourceLabel)
                  : '$sourceLabel · ${widget.exercises.categories.where((c) => c.id == exercise.categoryId).firstOrNull?.displayName ?? exercise.categoryId} · ${exercise.primaryMuscles.join(', ')}',
            ),
            if (exercise == null && entry.exercise.isCustom)
              Text(
                preservedManualName == null
                    ? 'The custom exercise was removed or is unavailable. Logged workout data is preserved.'
                    : 'This custom exercise was removed from the Library. Logged workout data and name are preserved.',
              ),
            Text(
              _plannedLabel(entry),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (entry.notes != null) Text('Exercise notes: ${entry.notes}'),
            const SizedBox(height: AppSpacing.sm),
            if (sets.isEmpty)
              Text(
                'No sets logged.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              for (final set in sets)
                TimelineRow(
                  title: 'Set ${set.setNumber}',
                  metadata:
                      '${set.repetitions} ${set.repetitions == 1 ? 'rep' : 'reps'} · ${formatWorkoutSetLoad(set)}${set.notes == null ? '' : ' · ${set.notes}'}',
                  trailing: Text(
                    set.isCompleted ? 'Completed' : 'Not completed',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: set.isCompleted
                          ? (theme.extension<AppSemanticColors>() ??
                                    (theme.brightness == Brightness.dark
                                        ? AppSemanticColors.dark
                                        : AppSemanticColors.light))
                                .success
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  isLast: set == sets.last,
                ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Previous completed session',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            if (previous?.previousSession == null ||
                previous?.previousExercise == null)
              Text(
                'No earlier completed performance for this exact exercise.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            if (previous?.previousSession != null &&
                previous?.previousExercise != null) ...[
              Text(
                '${previous!.previousSession!.name} · ${_date(previous.previousSession!.startedAt)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              for (final priorSet
                  in (_previousSets[previous.previousExercise!.id] ??
                      const <WorkoutSet>[]))
                Text(
                  'Set ${priorSet.setNumber}: ${formatWorkoutSetLoad(priorSet)} × ${priorSet.repetitions} reps${priorSet.isCompleted ? '' : ' · Not completed'}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Compare the logged values above; no improvement is inferred.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _section(String title, Widget child) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        child,
      ],
    ),
  );
}

class _HistoryItem {
  const _HistoryItem(this.session, this.exercises, this.sets);
  final WorkoutSession session;
  final List<WorkoutSessionExercise> exercises;
  final List<WorkoutSet> sets;
  int get completedSets => sets.where((s) => s.isCompleted).length;
  int get repetitions => sets.fold(0, (n, s) => n + s.repetitions);
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: AppCard(
        color: colors.errorContainer,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.cloud_off_outlined,
                size: AppIconSizes.large,
                color: colors.onErrorContainer,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onErrorContainer,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextButton.icon(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: colors.onErrorContainer,
              ),
              icon: const ExcludeSemantics(
                child: Icon(Icons.refresh, size: AppIconSizes.small),
              ),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

String _key(Exercise e) => '${e.source.name}:${e.id}:${e.ownerUserId ?? ''}';
String _historyFailure(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated =>
    'Sign in again to view workout history.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'These workouts are not available to the current account.',
  WorkoutFailureKind.notFound || WorkoutFailureKind.referenceConflict =>
    'This workout is no longer available.',
  WorkoutFailureKind.invalidData =>
    'Some saved workout data could not be read.',
  WorkoutFailureKind.conflict =>
    'The workout changed while it was loading. Refresh and retry.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected =>
    'Workout history is temporarily unavailable. Please retry.',
};
String _statusLabel(WorkoutSessionStatus status) =>
    status == WorkoutSessionStatus.completed
    ? 'Completed'
    : status == WorkoutSessionStatus.abandoned
    ? 'Abandoned'
    : 'In progress';
String _date(DateTime value) =>
    '${value.toLocal().year.toString().padLeft(4, '0')}-${value.toLocal().month.toString().padLeft(2, '0')}-${value.toLocal().day.toString().padLeft(2, '0')}';
String _time(DateTime value) {
  final d = value.toLocal();
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

String _duration(WorkoutSession session) =>
    formatWorkoutSessionDuration(session);

String _plannedLabel(WorkoutSessionExercise entry) {
  final targetLoad = formatWorkoutTargetLoad(
    targetWeightKg: entry.targetWeightKg,
    targetLoadType: entry.targetLoadType,
    targetLoadValue: entry.targetLoadValue,
    targetLoadUnit: entry.targetLoadUnit,
    targetLoadBasis: entry.targetLoadBasis,
  );
  return 'Planned: ${entry.plannedSets} sets'
      '${entry.targetRepetitions == null ? '' : ' × ${entry.targetRepetitions} target reps'}'
      '${targetLoad == null ? '' : ' at $targetLoad target'}';
}

String _endTime(WorkoutSession session) {
  final end = session.completedAt ?? session.abandonedAt;
  return end == null
      ? 'End time unavailable'
      : '${session.status == WorkoutSessionStatus.completed ? 'Completed' : 'Abandoned'} ${_time(end)}';
}

String _historyTiming(WorkoutSession session) => session.isManualLog
    ? 'Manually logged'
    : 'Started ${_time(session.startedAt)} · ${_endTime(session)}';
