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
import '../domain/workout_analytics.dart';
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
    final rawSessions = (result as WorkoutSuccess<List<WorkoutSession>>).value;
    final sessions = rawSessions
        .where(
          (session) =>
              session.status != WorkoutSessionStatus.unfinished &&
              (_status == null || session.status == _status),
        )
        .toList();
    final List<WorkoutSessionExercise> exerciseRows;
    if (sessions.isEmpty) {
      exerciseRows = const [];
    } else {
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
      exerciseRows =
          (exerciseResult as WorkoutSuccess<List<WorkoutSessionExercise>>)
              .value;
    }
    final List<WorkoutSet> setRows;
    if (exerciseRows.isEmpty) {
      setRows = const [];
    } else {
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
      setRows = (setResult as WorkoutSuccess<List<WorkoutSet>>).value;
    }
    final entriesBySession = <String, List<WorkoutSessionExercise>>{};
    for (final entry in exerciseRows) {
      entriesBySession.putIfAbsent(entry.sessionId, () => []).add(entry);
    }
    final setsByExercise = <String, List<WorkoutSet>>{};
    for (final setRow in setRows) {
      setsByExercise
          .putIfAbsent(setRow.sessionExerciseId, () => [])
          .add(setRow);
    }
    final loaded = sessions.map((session) {
      final entries = [
        ...(entriesBySession[session.id] ?? const <WorkoutSessionExercise>[]),
      ]..sort((a, b) => a.order.compareTo(b.order));
      final sets = <WorkoutSet>[
        for (final entry in entries)
          ...(setsByExercise[entry.id] ?? const <WorkoutSet>[]),
      ];
      return _HistoryItem.fromCanonical(session, entries, sets);
    }).toList();
    setState(() {
      _items.addAll(loaded);
      _hasMore = rawSessions.length == _pageSize;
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
                  if (_status == WorkoutSessionStatus.completed) ...[
                    _HistorySummaryStrip(
                      key: const Key('history_completed_summary'),
                      summary: _calculateCanonicalSummary([
                        for (final item in _items)
                          ..._analyticsRecordsForSession(
                            session: item.session,
                            exercises: item.exercises,
                            sets: item.sets,
                          ),
                      ]),
                      isPartial: _hasMore,
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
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
                      metadata: _historyRowMetadata(item),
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
                        final sessionSummary = _calculateCanonicalSummary(
                          _analyticsRecordsForSession(
                            session: _session!,
                            exercises: _entries,
                            sets: _sets,
                          ),
                        );
                        final uniqueIncompleteSets = {
                          for (final set in _sets)
                            if (!set.isCompleted &&
                                _entries.any(
                                  (entry) =>
                                      entry.sessionId == _session!.id &&
                                      entry.id == set.sessionExerciseId,
                                ))
                              set.id,
                        }.length;
                        final exercisesSupporting =
                            _sessionExercisesSupportingText(
                              _session!,
                              completedExercises:
                                  sessionSummary.completedExercises,
                              plannedExercises: _entries.length,
                            );
                        return Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            SizedBox(
                              width: width,
                              child: MetricTile(
                                key: const Key(
                                  'session_details_exercises_tile',
                                ),
                                label: 'Exercises',
                                value: '${sessionSummary.completedExercises}',
                                supportingText: exercisesSupporting,
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: MetricTile(
                                key: const Key('session_details_sets_tile'),
                                label: 'Completed sets',
                                value: '${sessionSummary.completedSets}',
                                supportingText: uniqueIncompleteSets > 0
                                    ? '$uniqueIncompleteSets not completed (excluded)'
                                    : null,
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: MetricTile(
                                key: const Key('session_details_reps_tile'),
                                label: 'Repetitions',
                                value: '${sessionSummary.repetitions}',
                                supportingText: 'Completed sets only',
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: MetricTile(
                                key: const Key('session_details_volume_tile'),
                                label: 'Volume',
                                value:
                                    '${_formatDecimal(sessionSummary.weightedVolumeKgReps)} kg',
                                supportingText:
                                    sessionSummary.weightedVolumeKgReps > 0
                                    ? 'Completed weighted sets'
                                    : 'No weighted completed sets',
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: MetricTile(
                                key: const Key('session_details_duration_tile'),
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
                    if (_entries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.md),
                        child: Text(
                          'No exercises were recorded in this session.',
                          key: const Key('session_details_no_exercises'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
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
    final exerciseSummary = _calculateCanonicalSummary(
      _analyticsRecordsForSession(
        session: _session!,
        exercises: [entry],
        sets: sets,
      ),
    );
    final isExerciseCompleted = exerciseSummary.completedExercises > 0;
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);
    final statusIcon = isExerciseCompleted
        ? Icons.check_circle_outline
        : _session!.status != WorkoutSessionStatus.completed
        ? Icons.remove_circle_outline
        : Icons.radio_button_unchecked;
    final statusColor = isExerciseCompleted
        ? semantic.success
        : theme.colorScheme.onSurfaceVariant;
    final statusText = isExerciseCompleted
        ? 'Completed exercise · ${exerciseSummary.completedSets} completed ${exerciseSummary.completedSets == 1 ? 'set' : 'sets'} · ${exerciseSummary.repetitions} reps${exerciseSummary.weightedVolumeKgReps > 0 ? ' · ${_formatDecimal(exerciseSummary.weightedVolumeKgReps)} kg volume' : ''}'
        : _session!.status != WorkoutSessionStatus.completed
        ? 'Not counted as completed · abandoned session'
        : sets.isEmpty
        ? 'Planned · not completed (no sets logged)'
        : 'Planned · not completed (no completed sets)';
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
      key: Key('session_exercise_card_${entry.id}'),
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
            const SizedBox(height: AppSpacing.xs),
            Row(
              key: Key('session_exercise_status_${entry.id}'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    statusIcon,
                    size: AppIconSizes.small,
                    color: statusColor,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    statusText,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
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
  const _HistoryItem(this.session, this.exercises, this.sets, this.analytics);

  factory _HistoryItem.fromCanonical(
    WorkoutSession session,
    List<WorkoutSessionExercise> exercises,
    List<WorkoutSet> sets,
  ) => _HistoryItem(
    session,
    exercises,
    sets,
    _calculateCanonicalSummary(
      _analyticsRecordsForSession(
        session: session,
        exercises: exercises,
        sets: sets,
      ),
    ),
  );

  final WorkoutSession session;
  final List<WorkoutSessionExercise> exercises;
  final List<WorkoutSet> sets;
  final WorkoutAnalyticsSummary analytics;

  int get plannedExercises => exercises.length;
  int get completedExercises => analytics.completedExercises;
  int get completedSets => analytics.completedSets;
  int get repetitions => analytics.repetitions;
  double get weightedVolumeKgReps => analytics.weightedVolumeKgReps;
}

class _HistorySummaryStrip extends StatelessWidget {
  const _HistorySummaryStrip({
    required this.summary,
    required this.isPartial,
    super.key,
  });

  final WorkoutAnalyticsSummary summary;
  final bool isPartial;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = AppSpacing.sm;
        final columns = constraints.maxWidth >= 720
            ? 4
            : constraints.maxWidth >= 420
            ? 2
            : 1;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            SizedBox(
              width: width,
              child: MetricTile(
                key: const Key('history_summary_workouts_tile'),
                label: 'Completed workouts',
                value: '${summary.completedWorkouts}',
                supportingText: isPartial ? 'Loaded so far' : 'In current view',
              ),
            ),
            SizedBox(
              width: width,
              child: MetricTile(
                key: const Key('history_summary_exercises_tile'),
                label: 'Completed exercises',
                value: '${summary.completedExercises}',
                supportingText: 'With completed sets',
              ),
            ),
            SizedBox(
              width: width,
              child: MetricTile(
                key: const Key('history_summary_sets_tile'),
                label: 'Completed sets',
                value: '${summary.completedSets}',
                supportingText: '${summary.repetitions} reps',
              ),
            ),
            SizedBox(
              width: width,
              child: MetricTile(
                key: const Key('history_summary_volume_tile'),
                label: 'Volume',
                value: '${_formatDecimal(summary.weightedVolumeKgReps)} kg',
                supportingText: summary.weightedVolumeKgReps > 0
                    ? 'Completed weighted sets'
                    : 'No weighted completed sets',
              ),
            ),
          ],
        );
      },
    );
  }
}

List<WorkoutAnalyticsRecord> _analyticsRecordsForSession({
  required WorkoutSession session,
  required List<WorkoutSessionExercise> exercises,
  required List<WorkoutSet> sets,
}) {
  final setsByExerciseId = <String, List<WorkoutSet>>{};
  for (final setRow in sets) {
    setsByExerciseId
        .putIfAbsent(setRow.sessionExerciseId, () => [])
        .add(setRow);
  }
  final records = <WorkoutAnalyticsRecord>[];
  final sessionEntries = [
    for (final entry in exercises)
      if (entry.sessionId == session.id) entry,
  ];
  if (sessionEntries.isEmpty) {
    records.add(WorkoutAnalyticsRecord(session: session));
  } else {
    for (final entry in sessionEntries) {
      final entrySets = setsByExerciseId[entry.id];
      if (entrySets == null || entrySets.isEmpty) {
        records.add(WorkoutAnalyticsRecord(session: session, exercise: entry));
      } else {
        for (final setRow in entrySets) {
          records.add(
            WorkoutAnalyticsRecord(
              session: session,
              exercise: entry,
              set: setRow,
            ),
          );
        }
      }
    }
  }
  return records;
}

WorkoutAnalyticsSummary _calculateCanonicalSummary(
  List<WorkoutAnalyticsRecord> records,
) {
  DateTime referenceNow = DateTime.now().toUtc();
  for (final record in records) {
    final startedAtUtc = record.session.startedAt.toUtc();
    if (startedAtUtc.isAfter(referenceNow)) {
      referenceNow = startedAtUtc;
    }
  }
  return const WorkoutAnalyticsCalculator().calculate(
    records,
    periodStart: referenceNow,
    periodEndExclusive: referenceNow.add(const Duration(microseconds: 1)),
    allHistory: true,
    now: referenceNow,
  );
}

String _historyExerciseSummary(_HistoryItem item) {
  if (item.session.status != WorkoutSessionStatus.completed) {
    return item.plannedExercises > 0
        ? '0 completed exercises (${item.plannedExercises} planned)'
        : '0 completed exercises';
  }
  if (item.plannedExercises > item.completedExercises) {
    return '${item.completedExercises} completed ${item.completedExercises == 1 ? 'exercise' : 'exercises'} (${item.plannedExercises} planned)';
  }
  return '${item.completedExercises} ${item.completedExercises == 1 ? 'exercise' : 'exercises'}';
}

String _historyRowMetadata(_HistoryItem item) {
  final volumePart = item.weightedVolumeKgReps > 0
      ? ' · ${_formatDecimal(item.weightedVolumeKgReps)} kg volume'
      : '';
  return '${_date(item.session.startedAt)} · ${_historyTiming(item.session)} · ${_statusLabel(item.session.status)}\n'
      '${_historyExerciseSummary(item)} · ${item.completedSets} completed ${item.completedSets == 1 ? 'set' : 'sets'} · ${item.repetitions} reps$volumePart · ${_duration(item.session)}';
}

String _sessionExercisesSupportingText(
  WorkoutSession session, {
  required int completedExercises,
  required int plannedExercises,
}) {
  if (session.status != WorkoutSessionStatus.completed) {
    return '0 completed ($plannedExercises planned)';
  }
  if (plannedExercises > completedExercises) {
    return '$completedExercises completed of $plannedExercises planned';
  }
  return '$completedExercises completed';
}

String _formatDecimal(double value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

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
