import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/constants/safe_integer.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/feature_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/timeline_row.dart';
import '../../cardio/domain/cardio_activity.dart';
import '../../cardio/domain/cardio_activity_repository.dart';
import '../../cardio/domain/cardio_analytics.dart';
import '../../cardio/presentation/cardio_activity_details_page.dart';
import '../../home/domain/home_dashboard.dart';
import '../../home/domain/home_dashboard_repository.dart';
import '../../profile/domain/profile_values.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import '../domain/strength_duration_estimator.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'workout_history_page.dart';

enum _WorkoutLogMode { strength, cardio }

/// Manual strength and cardio logging plus read-only activity summaries.
/// Cardio persistence reuses the existing cardio domain model and repository.
class WorkoutLoggingPage extends StatefulWidget {
  const WorkoutLoggingPage({
    required this.exercises,
    required this.sessions,
    this.sets,
    required this.history,
    required this.cardio,
    required this.dashboard,
    this.template,
    this.sectionSwitcher,
    this.onLibraryPressed,
    this.onTemplatesPressed,
    this.refreshVersion = 0,
    super.key,
  });

  final ExerciseRepository exercises;
  final WorkoutSessionRepository? sessions;
  final WorkoutSetRepository? sets;
  final WorkoutHistoryRepository? history;
  final CardioActivityRepository? cardio;
  final HomeDashboardRepository? dashboard;
  final WorkoutTemplate? template;
  final Widget? sectionSwitcher;
  final VoidCallback? onLibraryPressed;
  final VoidCallback? onTemplatesPressed;
  final int refreshVersion;

  @override
  State<WorkoutLoggingPage> createState() => _WorkoutLoggingPageState();
}

class _WorkoutLoggingPageState extends State<WorkoutLoggingPage> {
  static const _maxCardioCalories = 2147483647;
  static const _cardioTypePrefix = 'type:';
  static const _defaultCardioSelectionKey = '${_cardioTypePrefix}running';

  final _formKey = GlobalKey<FormState>();
  final _cardioFormKey = GlobalKey<FormState>();
  final List<_SetControllers> _sets = [];
  final _durationMinutes = TextEditingController();
  final _cardioTitle = TextEditingController();
  final _cardioHours = TextEditingController(text: '0');
  final _cardioMinutes = TextEditingController(text: '0');
  final _cardioSeconds = TextEditingController(text: '0');
  final _cardioDistance = TextEditingController();
  final _cardioCalories = TextEditingController();
  final _cardioNotes = TextEditingController();
  final List<_TemplateLogEntry> _templateEntries = [];
  List<Exercise> _allLibraryExercises = const [];
  List<_RecentWorkoutLogItem> _recentLogs = const [];
  _WorkoutLogMode _mode = _WorkoutLogMode.strength;
  String? _categoryId;
  String? _selectedStrengthExerciseKey;
  String _cardioSelectionKey = _defaultCardioSelectionKey;
  WeightUnit _unit = WeightUnit.kg;
  int _strengthBodyPartResetCount = 0;
  int _strengthExerciseResetCount = 0;
  int _cardioResetCount = 0;
  HomeDashboardDailySummary? _daily;
  HomeDashboardWeeklySummary? _weekly;
  bool _loadingDaily = true;
  bool _loadingWeekly = true;
  bool _summariesInFlight = false;
  bool _loadingExercises = true;
  bool _loadingHistory = false;
  bool _saving = false;
  bool _savingCardio = false;
  bool _updatingManualSetControllers = false;
  bool _templateHasLoadError = false;
  String? _dailyError;
  String? _weeklyError;
  String? _strengthLogsError;
  String? _cardioLogsError;
  String? _customExercisesError;
  String? _templateError;
  String? _cardioDurationError;
  String? _cardioError;
  int _exerciseLoadGeneration = 0;
  int _summaryGeneration = 0;
  int _historyGeneration = 0;

  @override
  void initState() {
    super.initState();
    _sets.add(_createManualSetControllers());
    _allLibraryExercises = widget.exercises.getAllBuiltInExercises();
    _loadCustomExercises();
    _refreshSummaries();
    _loadRecent();
  }

  @override
  void didUpdateWidget(covariant WorkoutLoggingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion ||
        oldWidget.exercises != widget.exercises) {
      _loadCustomExercises();
    } else if (oldWidget.template?.id != widget.template?.id &&
        widget.template != null) {
      _prepareTemplateEntries();
    }
  }

  @override
  void dispose() {
    _exerciseLoadGeneration++;
    _durationMinutes.dispose();
    _cardioTitle.dispose();
    _cardioHours.dispose();
    _cardioMinutes.dispose();
    _cardioSeconds.dispose();
    _cardioDistance.dispose();
    _cardioCalories.dispose();
    _cardioNotes.dispose();
    for (final set in _sets) {
      _disposeManualSetControllers(set);
    }
    for (final entry in _templateEntries) {
      entry.dispose();
    }
    super.dispose();
  }

  List<Exercise> get _availableExercises => _allLibraryExercises
      .where((exercise) => exercise.type != ExerciseType.cardio)
      .toList(growable: false);

  List<Exercise> get _cardioExercises {
    final seenKeys = <String>{};
    final result = <Exercise>[];
    for (final exercise in _allLibraryExercises) {
      if (exercise.type != ExerciseType.cardio) continue;
      final key = _exerciseSelectionKey(exercise);
      if (seenKeys.add(key)) {
        result.add(exercise);
      }
    }
    return List.unmodifiable(result);
  }

  String _cardioTypeSelectionKey(CardioActivityType type) =>
      '$_cardioTypePrefix${type.id}';

  CardioActivityType? _cardioTypeFromSelectionKey(String key) {
    if (!key.startsWith(_cardioTypePrefix)) return null;
    final id = key.substring(_cardioTypePrefix.length);
    for (final type in CardioActivityTypes.all) {
      if (type.id == id) return type;
    }
    return null;
  }

  List<Exercise> get _filteredExercises => _availableExercises
      .where(
        (exercise) => _categoryId == null || exercise.categoryId == _categoryId,
      )
      .toList(growable: false);

  Exercise? get _exercise {
    final key = _selectedStrengthExerciseKey;
    if (key == null) return null;
    for (final exercise in _filteredExercises) {
      if (_exerciseSelectionKey(exercise) == key) return exercise;
    }
    return null;
  }

  List<_CardioActivityOption> _cardioActivityOptions() {
    final cardioExercises = _cardioExercises;
    final builtInById = <String, Exercise>{
      for (final exercise in cardioExercises)
        if (exercise.source == ExerciseSource.builtIn) exercise.id: exercise,
    };
    final customExercises = [
      for (final exercise in cardioExercises)
        if (exercise.source == ExerciseSource.custom) exercise,
    ];
    final consumedBuiltInIds = <String>{};
    final options = <_CardioActivityOption>[];

    for (final type in CardioActivityTypes.all) {
      if (type == CardioActivityType.other) continue;
      final mappedBuiltInId = _builtInCardioIdForType(type);
      final mappedExercise =
          mappedBuiltInId == null ? null : builtInById[mappedBuiltInId];
      if (mappedExercise != null) {
        consumedBuiltInIds.add(mappedExercise.id);
        options.add(
          _CardioActivityOption(
            selectionKey: _exerciseSelectionKey(mappedExercise),
            label: type.label,
            activityType: type,
            exercise: mappedExercise,
          ),
        );
      } else {
        options.add(
          _CardioActivityOption(
            selectionKey: _cardioTypeSelectionKey(type),
            label: type.label,
            activityType: type,
          ),
        );
      }
    }

    for (final exercise in cardioExercises) {
      if (exercise.source != ExerciseSource.builtIn ||
          consumedBuiltInIds.contains(exercise.id) ||
          exercise.id == 'treadmill_brisk_walk') {
        continue;
      }
      options.add(
        _CardioActivityOption(
          selectionKey: _exerciseSelectionKey(exercise),
          label: exercise.name,
          activityType:
              _defaultCardioTypeForBuiltIn(exercise.id) ??
              CardioActivityType.other,
          exercise: exercise,
        ),
      );
    }

    final standardLabels = {
      for (final option in options) option.label.trim().toLowerCase(),
      CardioActivityType.other.label.trim().toLowerCase(),
    };
    final customNameCounts = <String, int>{};
    for (final exercise in customExercises) {
      final normalized = exercise.name.trim().toLowerCase();
      customNameCounts[normalized] = (customNameCounts[normalized] ?? 0) + 1;
    }

    for (final exercise in customExercises) {
      final normalized = exercise.name.trim().toLowerCase();
      final hasDuplicateName =
          (customNameCounts[normalized] ?? 0) > 1 ||
          standardLabels.contains(normalized);
      final categoryLabel = _categoryLabel(exercise.categoryId);
      final sameNameCategoryCount = customExercises
          .where(
            (candidate) =>
                candidate.name.trim().toLowerCase() == normalized &&
                candidate.categoryId == exercise.categoryId,
          )
          .length;
      final shortId = exercise.id.length >= 4
          ? exercise.id.substring(exercise.id.length - 4)
          : exercise.id;
      final disambiguator = !hasDuplicateName
          ? null
          : sameNameCategoryCount > 1
          ? '$categoryLabel · #$shortId'
          : categoryLabel;
      options.add(
        _CardioActivityOption(
          selectionKey: _exerciseSelectionKey(exercise),
          label: exercise.name,
          activityType: CardioActivityType.other,
          exercise: exercise,
          disambiguator: disambiguator,
        ),
      );
    }

    options.add(
      _CardioActivityOption(
        selectionKey: _cardioTypeSelectionKey(CardioActivityType.other),
        label: CardioActivityType.other.label,
        activityType: CardioActivityType.other,
      ),
    );
    return List.unmodifiable(options);
  }

  _CardioActivityOption _selectedCardioOption([
    List<_CardioActivityOption>? options,
  ]) {
    final resolvedOptions = options ?? _cardioActivityOptions();
    for (final option in resolvedOptions) {
      if (option.selectionKey == _cardioSelectionKey) {
        return option;
      }
    }
    for (final option in resolvedOptions) {
      if (option.selectionKey == _defaultCardioSelectionKey) {
        return option;
      }
    }
    return resolvedOptions.first;
  }

  bool _isCardioCategory(ExerciseCategory category) =>
      category.id == 'cardio' ||
      category.displayName.trim().toLowerCase() == 'cardio';

  List<String> get _bodyParts => widget.exercises.categories
      .where(
        (category) =>
            !_isCardioCategory(category) &&
            _availableExercises.any(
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
    final generation = ++_exerciseLoadGeneration;
    if (mounted && (!_loadingExercises || _customExercisesError != null)) {
      setState(() {
        _loadingExercises = true;
        _customExercisesError = null;
      });
    }
    ExerciseRepositoryResult<List<Exercise>> result;
    try {
      result = await widget.exercises.getCustomExercises();
    } catch (_) {
      result = const ExerciseRepositoryFailure(
        ExerciseRepositoryFailureKind.unexpected,
      );
    }
    if (!mounted || generation != _exerciseLoadGeneration) return;
    final builtIns = widget.exercises.getAllBuiltInExercises();
    switch (result) {
      case ExerciseRepositorySuccess<List<Exercise>>(:final value):
        final merged = <Exercise>[...builtIns, ...value];
        final strengthExists =
            _selectedStrengthExerciseKey != null &&
            merged.any(
              (exercise) =>
                  exercise.type != ExerciseType.cardio &&
                  _exerciseSelectionKey(exercise) ==
                      _selectedStrengthExerciseKey,
            );
        final cardioIsType =
            _cardioTypeFromSelectionKey(_cardioSelectionKey) != null;
        final cardioExists =
            cardioIsType ||
            merged.any(
              (exercise) =>
                  exercise.type == ExerciseType.cardio &&
                  _exerciseSelectionKey(exercise) == _cardioSelectionKey,
            );
        setState(() {
          _allLibraryExercises = merged;
          _loadingExercises = false;
          _customExercisesError = null;
          if (_categoryId != null && !_bodyParts.contains(_categoryId)) {
            _categoryId = null;
            _strengthBodyPartResetCount++;
          }
          if (_selectedStrengthExerciseKey != null && !strengthExists) {
            _selectedStrengthExerciseKey = null;
            _strengthExerciseResetCount++;
          }
          if (!cardioExists) {
            _cardioSelectionKey = _defaultCardioSelectionKey;
            _cardioResetCount++;
          }
        });
      case ExerciseRepositoryFailure<List<Exercise>>(:final kind):
        final dropCustom =
            kind == ExerciseRepositoryFailureKind.unauthenticated ||
            kind == ExerciseRepositoryFailureKind.permissionDenied ||
            kind == ExerciseRepositoryFailureKind.ownershipMismatch;
        final nextLibrary = dropCustom ? builtIns : _allLibraryExercises;
        final strengthExists =
            _selectedStrengthExerciseKey != null &&
            nextLibrary.any(
              (exercise) =>
                  exercise.type != ExerciseType.cardio &&
                  _exerciseSelectionKey(exercise) ==
                      _selectedStrengthExerciseKey,
            );
        final cardioIsType =
            _cardioTypeFromSelectionKey(_cardioSelectionKey) != null;
        final cardioExists =
            cardioIsType ||
            nextLibrary.any(
              (exercise) =>
                  exercise.type == ExerciseType.cardio &&
                  _exerciseSelectionKey(exercise) == _cardioSelectionKey,
            );
        setState(() {
          _allLibraryExercises = nextLibrary;
          _loadingExercises = false;
          _customExercisesError = _customExerciseLoadErrorMessage(kind);
          if (_categoryId != null && !_bodyParts.contains(_categoryId)) {
            _categoryId = null;
            _strengthBodyPartResetCount++;
          }
          if (_selectedStrengthExerciseKey != null && !strengthExists) {
            _selectedStrengthExerciseKey = null;
            _strengthExerciseResetCount++;
          }
          if (!cardioExists) {
            _cardioSelectionKey = _defaultCardioSelectionKey;
            _cardioResetCount++;
          }
        });
    }
    if (widget.template != null) _prepareTemplateEntries();
  }

  void _prepareTemplateEntries() {
    final template = widget.template!;
    for (final entry in _templateEntries) {
      entry.dispose();
    }
    final entries = <_TemplateLogEntry>[];
    String? nextError;
    var hasLoadError = false;
    for (final planned in template.exercises) {
      final exercise = _allLibraryExercises
          .where((candidate) => _matchesReference(candidate, planned.exercise))
          .firstOrNull;
      if (exercise == null) {
        if (planned.exercise.isCustom && _customExercisesError != null) {
          hasLoadError = true;
          nextError ??=
              'Custom exercises could not be loaded. Retry to verify this template before logging.';
        } else {
          nextError ??=
              'An exercise in this template is unavailable. The complete template is shown, but cannot be logged until every reference is available.';
        }
      } else if (exercise.type == ExerciseType.cardio) {
        nextError ??=
            'This template includes cardio. Log cardio through the Cardio workflow in Log Workout; batch template logging supports strength and bodyweight exercises only.';
      }
      entries.add(_TemplateLogEntry(planned, exercise));
    }
    if (template.exercises.isEmpty) {
      nextError = 'This template has no exercises to log.';
      hasLoadError = false;
    }
    setState(() {
      _templateError = nextError;
      _templateHasLoadError = hasLoadError;
      _templateEntries
        ..clear()
        ..addAll(entries);
    });
  }

  void _handleManualSummaryRefresh() {
    if (_summariesInFlight) return;
    _refreshSummaries();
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
        _summariesInFlight = false;
        _dailyError = 'Today’s activity is unavailable.';
        _weeklyError = 'Weekly activity is unavailable.';
      });
      return;
    }
    setState(() {
      _summariesInFlight = true;
      _loadingDaily = true;
      _loadingWeekly = true;
      _dailyError = null;
      _weeklyError = null;
    });
    final today = DateTime.now();
    try {
      await Future.wait([
        _loadDailySummary(repository, today, generation),
        _loadWeeklySummary(repository, today, generation),
      ]);
    } finally {
      if (mounted && generation == _summaryGeneration) {
        setState(() => _summariesInFlight = false);
      }
    }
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
        _dailyError = _daily == null
            ? 'Today’s activity could not be loaded.'
            : null;
      });
    } catch (_) {
      if (!mounted || generation != _summaryGeneration) return;
      setState(() {
        _daily = null;
        _loadingDaily = false;
        _dailyError = 'Today’s activity could not be loaded.';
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
        _weeklyError = _weekly == null
            ? 'Weekly activity could not be loaded.'
            : null;
      });
    } catch (_) {
      if (!mounted || generation != _summaryGeneration) return;
      setState(() {
        _weekly = null;
        _loadingWeekly = false;
        _weeklyError = 'Weekly activity could not be loaded.';
      });
    }
  }

  Future<void> _loadRecent() async {
    final history = widget.history;
    final cardio = widget.cardio;
    if (history == null && cardio == null) {
      if (!mounted) return;
      setState(() {
        _recentLogs = const [];
        _loadingHistory = false;
        _strengthLogsError = null;
        _cardioLogsError = null;
      });
      return;
    }
    final generation = ++_historyGeneration;
    setState(() {
      _loadingHistory = true;
      _strengthLogsError = null;
      _cardioLogsError = null;
    });
    final strengthFuture = _fetchRecentStrengthLogs(history);
    final cardioFuture = _fetchRecentCardioLogs(cardio);
    final strengthResult = await strengthFuture;
    final cardioResult = await cardioFuture;
    if (!mounted || generation != _historyGeneration) return;

    final combined =
        <_RecentWorkoutLogItem>[...strengthResult.items, ...cardioResult.items]
          ..sort((a, b) {
            final dateCompare = b.occurredAt.compareTo(a.occurredAt);
            if (dateCompare != 0) return dateCompare;
            return b.id.compareTo(a.id);
          });

    setState(() {
      _recentLogs = combined;
      _loadingHistory = false;
      _strengthLogsError = strengthResult.error;
      _cardioLogsError = cardioResult.error;
    });
  }

  Future<_StrengthLoadResult> _fetchRecentStrengthLogs(
    WorkoutHistoryRepository? history,
  ) async {
    if (history == null) {
      return const _StrengthLoadResult();
    }
    final WorkoutResult<List<WorkoutSession>> result;
    try {
      result = await history.history(
        status: WorkoutSessionStatus.completed,
        limit: 50,
      );
    } catch (_) {
      return const _StrengthLoadResult(
        error: 'Strength workout logs could not be loaded.',
      );
    }
    switch (result) {
      case WorkoutFailure<List<WorkoutSession>>():
        return const _StrengthLoadResult(
          error: 'Strength workout logs could not be loaded.',
        );
      case WorkoutSuccess<List<WorkoutSession>>(:final value):
        final manualSessions = value
            .where((session) => session.isManualLog)
            .toList(growable: false);
        final setsBySession = await _loadSetsBySession(
          history: history,
          sessions: manualSessions,
        );
        return _StrengthLoadResult(
          items: [
            for (final session in manualSessions)
              _RecentStrengthWorkoutLog(
                session: session,
                sets: setsBySession?[session.id],
              ),
          ],
        );
    }
  }

  Future<Map<String, List<WorkoutSet>>?> _loadSetsBySession({
    required WorkoutHistoryRepository history,
    required List<WorkoutSession> sessions,
  }) async {
    final setRepository = widget.sets;
    if (sessions.isEmpty || setRepository == null) return null;
    final sessionIds = [for (final session in sessions) session.id];
    final WorkoutResult<List<WorkoutSessionExercise>> exerciseResult;
    try {
      exerciseResult = await history.exercisesForSessions(sessionIds);
    } catch (_) {
      return null;
    }
    if (exerciseResult is! WorkoutSuccess<List<WorkoutSessionExercise>>) {
      return null;
    }
    final entries = exerciseResult.value;
    if (entries.isEmpty) return null;

    final exerciseIds = [for (final entry in entries) entry.id];
    final batchSets = setRepository is WorkoutSetBatchRepository
        ? setRepository as WorkoutSetBatchRepository
        : null;
    final List<WorkoutSet> setRows;
    try {
      if (batchSets != null) {
        final batchResult = await batchSets.setsForExercises(exerciseIds);
        if (batchResult is! WorkoutSuccess<List<WorkoutSet>>) {
          return null;
        }
        setRows = batchResult.value;
      } else {
        final all = <WorkoutSet>[];
        for (final entry in entries) {
          final result = await setRepository.listSets(entry.id);
          if (result is! WorkoutSuccess<List<WorkoutSet>>) {
            return null;
          }
          all.addAll(result.value);
        }
        setRows = all;
      }
    } catch (_) {
      return null;
    }

    final sessionByExercise = <String, String>{
      for (final entry in entries) entry.id: entry.sessionId,
    };
    final grouped = <String, List<WorkoutSet>>{};
    for (final entry in entries) {
      grouped.putIfAbsent(entry.sessionId, () => <WorkoutSet>[]);
    }
    for (final setRow in setRows) {
      final sessionId = sessionByExercise[setRow.sessionExerciseId];
      if (sessionId != null) {
        grouped[sessionId]?.add(setRow);
      }
    }
    for (final list in grouped.values) {
      list.sort((a, b) => a.setNumber.compareTo(b.setNumber));
    }
    return grouped;
  }

  Future<_CardioLoadResult> _fetchRecentCardioLogs(
    CardioActivityRepository? cardio,
  ) async {
    if (cardio == null) {
      return const _CardioLoadResult();
    }
    final CardioResult<List<CardioActivity>> result;
    try {
      result = await cardio.list(limit: 50);
    } catch (_) {
      return const _CardioLoadResult(
        error: 'Cardio activities could not be loaded.',
      );
    }
    switch (result) {
      case CardioFailure<List<CardioActivity>>():
        return const _CardioLoadResult(
          error: 'Cardio activities could not be loaded.',
        );
      case CardioSuccess<List<CardioActivity>>(:final value):
        return _CardioLoadResult(
          items: [
            for (final activity in value)
              _RecentCardioWorkoutLog(activity: activity),
          ],
        );
    }
  }

  _SetControllers _createManualSetControllers() {
    final set = _SetControllers();
    set.repetitions.addListener(_handleManualSetChanged);
    set.weight.addListener(_handleManualSetChanged);
    return set;
  }

  void _disposeManualSetControllers(_SetControllers set) {
    set.repetitions.removeListener(_handleManualSetChanged);
    set.weight.removeListener(_handleManualSetChanged);
    set.dispose();
  }

  void _handleManualSetChanged() {
    if (_updatingManualSetControllers || !mounted || widget.template != null) {
      return;
    }
    setState(() {});
  }

  void _addSet() {
    if (_sets.length >= maxManualWorkoutSetCount) return;
    setState(() {
      _sets.add(_createManualSetControllers());
    });
  }

  void _removeSet(int index) {
    if (_sets.length <= 1 || index < 0 || index >= _sets.length) return;
    setState(() {
      final removed = _sets.removeAt(index);
      _disposeManualSetControllers(removed);
    });
  }

  int? _estimateManualDurationSeconds() {
    final weightMultiplier = _unit == WeightUnit.kg ? 1.0 : 1 / 2.2046226218;
    final inputs = <StrengthSetDurationInput>[];
    for (final set in _sets) {
      final reps = int.tryParse(set.repetitions.text.trim());
      if (reps == null || reps < 1) continue;
      final weightText = set.weight.text.trim();
      final parsedWeight = weightText.isEmpty
          ? null
          : double.tryParse(weightText);
      final weightKg =
          parsedWeight == null || !parsedWeight.isFinite || parsedWeight < 0
          ? null
          : _canonicalKg(parsedWeight * weightMultiplier);
      inputs.add(
        StrengthSetDurationInput(repetitions: reps, weightKg: weightKg),
      );
    }
    return estimateStrengthDurationSeconds(inputs);
  }

  void _changeUnit(WeightUnit? value) {
    if (value == null || value == _unit) return;
    setState(() {
      _updatingManualSetControllers = true;
      try {
        for (final set in _sets) {
          final old = double.tryParse(set.weight.text);
          if (old != null) {
            final kg = _unit == WeightUnit.kg ? old : old / 2.2046226218;
            set.weight.text = (value == WeightUnit.kg ? kg : kg * 2.2046226218)
                .toStringAsFixed(2);
          }
        }
      } finally {
        _updatingManualSetControllers = false;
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
    final sets = [
      for (final set in _sets)
        WorkoutSetDraft(
          repetitions: int.parse(set.repetitions.text.trim()),
          weightKg: _canonicalKg(
            double.parse(set.weight.text.trim()) * weightMultiplier,
          ),
          isCompleted: true,
        ),
    ];
    final estimatedDurationSeconds = estimateStrengthDurationSecondsFromDrafts(
      sets,
    );
    final draft = WorkoutManualExerciseDraft(
      exercise: WorkoutExerciseReference(
        exerciseId: _exercise!.id,
        isCustom: _exercise!.source == ExerciseSource.custom,
        ownerUserId: _exercise!.ownerUserId,
      ),
      exerciseName: _exercise!.name,
      recordedDurationSeconds: estimatedDurationSeconds,
      sets: sets,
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
          _selectedStrengthExerciseKey = null;
          _categoryId = null;
          _strengthBodyPartResetCount++;
          _strengthExerciseResetCount++;
          _durationMinutes.clear();
          _updatingManualSetControllers = true;
          try {
            for (final set in _sets) {
              _disposeManualSetControllers(set);
            }
            _sets
              ..clear()
              ..add(_createManualSetControllers());
          } finally {
            _updatingManualSetControllers = false;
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

  Widget _manualLogCard(ThemeData theme) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final showIcons = constraints.maxWidth >= 340 || textScale < 1.5;
              return SegmentedButton<_WorkoutLogMode>(
                key: const Key('workout_log_mode_toggle'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: _WorkoutLogMode.strength,
                    icon: showIcons
                        ? const Icon(Icons.fitness_center_outlined)
                        : null,
                    label: const Text(
                      'Strength',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment(
                    value: _WorkoutLogMode.cardio,
                    icon: showIcons
                        ? const Icon(Icons.directions_run_outlined)
                        : null,
                    label: const Text(
                      'Cardio',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (selection) => setState(() {
                  _mode = selection.first;
                }),
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
          if (_mode == _WorkoutLogMode.strength)
            ..._manualStrengthFormContent(theme)
          else
            ..._inlineCardioFormContent(theme),
        ],
      ),
    ),
  );

  List<Widget> _manualStrengthFormContent(ThemeData theme) {
    final estimatedDurationSeconds = _estimateManualDurationSeconds();
    final surfaces = theme.extension<AppSurfaceColors>();
    return [
      const SectionHeader(
        title: 'Strength exercise',
        subtitle: 'Record one completed exercise and the sets you performed.',
      ),
      const SizedBox(height: AppSpacing.md),
      if (_bodyParts.isEmpty)
        const Text('No strength or bodyweight exercises are available.')
      else ...[
        KeyedSubtree(
          key: ValueKey('manual_body_part_reset_$_strengthBodyPartResetCount'),
          child: DropdownButtonFormField<String>(
            key: const Key('manual_body_part'),
            isExpanded: true,
            initialValue: _bodyParts.contains(_categoryId) ? _categoryId : null,
            decoration: const InputDecoration(labelText: 'Body part'),
            items: [
              for (final id in _bodyParts)
                DropdownMenuItem(value: id, child: Text(_categoryLabel(id))),
            ],
            onChanged: (value) {
              if (value == null || !_bodyParts.contains(value)) return;
              setState(() {
                _categoryId = value;
                _selectedStrengthExerciseKey = null;
                _strengthExerciseResetCount++;
              });
            },
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        KeyedSubtree(
          key: ValueKey('manual_exercise_reset_$_strengthExerciseResetCount'),
          child: DropdownButtonFormField<String>(
            key: const Key('manual_exercise'),
            isExpanded: true,
            isDense: !_usesStackedExerciseOption(context),
            itemHeight: null,
            initialValue: _exercise == null
                ? null
                : _exerciseSelectionKey(_exercise!),
            decoration: InputDecoration(
              labelText: 'Exercise',
              helperText: _loadingExercises
                  ? 'Loading custom exercises…'
                  : _exercise?.source == ExerciseSource.custom
                  ? 'Custom exercise from your library'
                  : _exercise != null
                  ? 'Built-in library exercise'
                  : 'Select a built-in or custom exercise from your library.',
            ),
            items: [
              for (final exercise in _filteredExercises)
                DropdownMenuItem<String>(
                  value: _exerciseSelectionKey(exercise),
                  child: _ExerciseDropdownOption(exercise: exercise),
                ),
            ],
            onChanged: (value) =>
                setState(() => _selectedStrengthExerciseKey = value),
          ),
        ),
        if (!_loadingExercises && _customExercisesError != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _InlineErrorNotice(
            key: const Key('workout_log_custom_exercise_error'),
            retryKey: const Key('workout_log_custom_exercise_retry'),
            message: _customExercisesError!,
            onRetry: _loadCustomExercises,
          ),
        ],
        if (widget.onLibraryPressed != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('strength_manage_in_library'),
              onPressed: widget.onLibraryPressed,
              icon: const Icon(Icons.library_books_outlined, size: 18),
              label: const Text('Create or edit exercises in Library'),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        const SectionHeader(
          title: 'Completed sets',
          subtitle: 'Enter the actual repetitions and weight for each set.',
        ),
        const SizedBox(height: AppSpacing.sm),
        DropdownButtonFormField<WeightUnit>(
          key: const Key('manual_weight_unit'),
          isExpanded: true,
          initialValue: _unit,
          decoration: const InputDecoration(labelText: 'Weight unit'),
          items: const [
            DropdownMenuItem(value: WeightUnit.kg, child: Text('kg')),
            DropdownMenuItem(value: WeightUnit.lb, child: Text('lb')),
          ],
          onChanged: _changeUnit,
        ),
        const SizedBox(height: AppSpacing.sm),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < _sets.length; index++)
                Padding(
                  key: ObjectKey(_sets[index]),
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _ManualSetFields(
                    key: Key('manual_set_group_$index'),
                    index: index,
                    repetitions: _sets[index].repetitions,
                    weight: _sets[index].weight,
                    unit: _unit,
                    onRemove: _sets.length > 1 ? () => _removeSet(index) : null,
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('manual_add_set'),
                  onPressed: _sets.length >= maxManualWorkoutSetCount
                      ? null
                      : _addSet,
                  icon: const Icon(Icons.add),
                  label: const Text('Add set'),
                ),
              ),
              if (_sets.length >= maxManualWorkoutSetCount) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Maximum of $maxManualWorkoutSetCount sets reached.',
                  key: const Key('manual_set_limit_note'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Container(
                key: const Key('manual_estimated_duration'),
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: surfaces?.raised ?? theme.colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.schedule_outlined,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Estimated Duration',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            estimatedDurationSeconds == null
                                ? 'Enter valid sets to estimate'
                                : '~${_duration(estimatedDurationSeconds)}',
                            key: const Key('manual_estimated_duration_value'),
                            style: estimatedDurationSeconds == null
                                ? theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  )
                                : AppTypography.metricCompact(theme.brightness),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Approximate estimate based on your sets, repetitions, and weights — not an actual timer measurement.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppActionButton(
          key: const Key('save_manual_workout'),
          label: _saving ? 'Saving exercise…' : 'Save completed exercise',
          leadingIcon: Icons.save_outlined,
          onPressed: widget.sessions == null ? null : _save,
          isLoading: _saving,
          expand: true,
        ),
        if (widget.sessions == null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(
              'Workout logging is unavailable until services are configured.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    ];
  }

  int? _readCardioDurationSeconds() {
    final hours = int.tryParse(
      _cardioHours.text.trim().isEmpty ? '0' : _cardioHours.text.trim(),
    );
    final minutes = int.tryParse(
      _cardioMinutes.text.trim().isEmpty ? '0' : _cardioMinutes.text.trim(),
    );
    final seconds = int.tryParse(
      _cardioSeconds.text.trim().isEmpty ? '0' : _cardioSeconds.text.trim(),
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

  String? _cardioComponentValidator(String? value, String field) {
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

  String? _cardioWholeNumber(String? value, String label, {int? max}) {
    if (value == null || value.trim().isEmpty) return null;
    final parsed = int.tryParse(value.trim());
    if (parsed == null) return 'Enter whole-number $label.';
    if (parsed < 0 || (max != null && parsed > max)) {
      return '$label must be between 0 and ${max ?? maxSafeJavaScriptInteger}.';
    }
    return null;
  }

  Future<void> _saveCardio() async {
    if (_savingCardio) return;
    FocusScope.of(context).unfocus();
    final repository = widget.cardio;
    if (repository == null) {
      setState(
        () => _cardioError =
            'Cardio logging is unavailable until services are configured.',
      );
      return;
    }
    final validForm = _cardioFormKey.currentState?.validate() ?? false;
    final duration = _readCardioDurationSeconds();
    setState(() {
      _cardioDurationError = duration == null || duration <= 0
          ? 'Enter a positive duration.'
          : null;
      _cardioError = null;
    });
    if (!validForm || duration == null || duration <= 0) return;

    final distanceText = _cardioDistance.text.trim();
    final caloriesText = _cardioCalories.text.trim();
    final selectedOption = _selectedCardioOption();
    final selectedExercise = selectedOption.exercise;
    final resolvedType = selectedOption.activityType;
    final CardioActivityDraft draft;
    try {
      draft = CardioActivityDraft(
        activityType: resolvedType,
        activityAt: DateTime.now().toUtc(),
        durationSeconds: duration,
        distanceKm: distanceText.isEmpty ? null : double.parse(distanceText),
        caloriesBurnedKcal: caloriesText.isEmpty
            ? null
            : int.parse(caloriesText),
        title: _cardioTitle.text,
        notes: _cardioNotes.text,
        exerciseReference: selectedExercise == null
            ? null
            : WorkoutExerciseReference(
                exerciseId: selectedExercise.id,
                isCustom: selectedExercise.source == ExerciseSource.custom,
                ownerUserId: selectedExercise.ownerUserId,
              ),
        exerciseNameSnapshot: selectedExercise?.name,
      );
    } on CardioValidationException {
      setState(
        () => _cardioError = 'Review the cardio activity values and try again.',
      );
      return;
    }

    setState(() => _savingCardio = true);
    final result = await repository.create(draft);
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<CardioActivity>(:final value):
        _cardioFormKey.currentState?.reset();
        setState(() {
          _savingCardio = false;
          _cardioSelectionKey = _defaultCardioSelectionKey;
          _cardioResetCount++;
          _cardioHours.text = '0';
          _cardioMinutes.text = '0';
          _cardioSeconds.text = '0';
          _cardioDistance.clear();
          _cardioCalories.clear();
          _cardioTitle.clear();
          _cardioNotes.clear();
          _cardioDurationError = null;
          _cardioError = null;
        });
        final displayLabel =
            value.exerciseNameSnapshot ?? value.activityType.label;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cardio activity logged · $displayLabel (${_duration(value.durationSeconds)})',
            ),
          ),
        );
        await Future.wait([_refreshSummaries(), _loadRecent()]);
      case CardioFailure<CardioActivity>(:final kind):
        final message = _cardioFailureMessage(kind);
        setState(() {
          _savingCardio = false;
          _cardioError = message;
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  String _cardioActivityHelperText(_CardioActivityOption selectedOption) {
    if (_loadingExercises) {
      return 'Loading custom cardio exercises…';
    }
    final selectedExercise = selectedOption.exercise;
    if (selectedExercise != null) {
      final sourceLabel = selectedExercise.source == ExerciseSource.custom
          ? 'Custom'
          : 'Built-in';
      return '$sourceLabel library exercise · "${selectedExercise.name}".';
    }
    if (selectedOption.activityType == CardioActivityType.other) {
      return 'Quick-log fallback for unlisted or one-off cardio activities.';
    }
    return 'Quick-log activity without a linked library exercise.';
  }

  List<Widget> _inlineCardioFormContent(ThemeData theme) {
    final cardioAvailable = widget.cardio != null;
    final options = _cardioActivityOptions();
    final selectedOption = _selectedCardioOption(options);
    return [
      const SectionHeader(
        title: 'Cardio activity',
        subtitle: 'Choose a cardio activity or an exercise from your library.',
      ),
      const SizedBox(height: AppSpacing.md),
      Form(
        key: _cardioFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyedSubtree(
              key: ValueKey('cardio_type_reset_$_cardioResetCount'),
              child: DropdownButtonFormField<String>(
                key: const Key('inline_cardio_activity_type'),
                isExpanded: true,
                isDense: !_usesStackedExerciseOption(context),
                itemHeight: null,
                initialValue: selectedOption.selectionKey,
                decoration: InputDecoration(
                  labelText: 'Cardio Activity',
                  helperText: _cardioActivityHelperText(selectedOption),
                ),
                selectedItemBuilder: (context) {
                  final stacked = _usesStackedExerciseOption(context);
                  return [
                    for (final option in options)
                      option.exercise?.source == ExerciseSource.custom
                          ? _CardioCustomExerciseOption(
                              name: option.label,
                              disambiguator: option.disambiguator,
                              singleLine: !stacked,
                            )
                          : Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                option.label,
                                maxLines: stacked ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                  ];
                },
                items: [
                  for (final option in options)
                    DropdownMenuItem<String>(
                      value: option.selectionKey,
                      child: option.exercise?.source == ExerciseSource.custom
                          ? _CardioCustomExerciseOption(
                              name: option.label,
                              disambiguator: option.disambiguator,
                            )
                          : Text(
                              option.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                ],
                onChanged: _savingCardio
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _cardioSelectionKey = value);
                        }
                      },
              ),
            ),
            if (!_loadingExercises && _customExercisesError != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _InlineErrorNotice(
                key: const Key('workout_log_custom_exercise_error'),
                retryKey: const Key('workout_log_custom_exercise_retry'),
                message: _customExercisesError!,
                onRetry: _loadCustomExercises,
              ),
            ],
            if (widget.onLibraryPressed != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('cardio_manage_in_library'),
                  onPressed: widget.onLibraryPressed,
                  icon: const Icon(Icons.library_books_outlined, size: 18),
                  label: const Text('Create or edit exercises in Library'),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Text('Duration', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(14);
                final stacked = constraints.maxWidth < 360 || textScale > 18;
                final hoursField = _inlineCardioDurationField(
                  key: const Key('inline_cardio_duration_hours'),
                  controller: _cardioHours,
                  label: 'Hours',
                  validator: (value) =>
                      _cardioComponentValidator(value, 'hours'),
                );
                final minutesField = _inlineCardioDurationField(
                  key: const Key('inline_cardio_duration_minutes'),
                  controller: _cardioMinutes,
                  label: 'Minutes',
                  validator: (value) =>
                      _cardioComponentValidator(value, 'minutes'),
                );
                final secondsField = _inlineCardioDurationField(
                  key: const Key('inline_cardio_duration_seconds'),
                  controller: _cardioSeconds,
                  label: 'Seconds',
                  validator: (value) =>
                      _cardioComponentValidator(value, 'seconds'),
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
                  crossAxisAlignment: CrossAxisAlignment.start,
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
            if (_cardioDurationError != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  _cardioDurationError!,
                  key: const Key('inline_cardio_duration_error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(14);
                final stacked = constraints.maxWidth < 460 || textScale > 18;
                final caloriesField = TextFormField(
                  key: const Key('inline_cardio_calories'),
                  controller: _cardioCalories,
                  enabled: !_savingCardio,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Calories burned (kcal, optional)',
                    helperText: 'Enter a value only when manually recorded.',
                  ),
                  validator: (value) => _cardioWholeNumber(
                    value,
                    'calories',
                    max: _maxCardioCalories,
                  ),
                );
                final distanceField = TextFormField(
                  key: const Key('inline_cardio_distance_km'),
                  controller: _cardioDistance,
                  enabled: !_savingCardio,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Distance (km, optional)',
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) return null;
                    final parsed = double.tryParse(value.trim());
                    if (parsed == null || !parsed.isFinite) {
                      return 'Enter a finite distance in kilometers.';
                    }
                    if (parsed < 0) return 'Distance cannot be negative.';
                    return null;
                  },
                );
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      caloriesField,
                      const SizedBox(height: AppSpacing.sm),
                      distanceField,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: caloriesField),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: distanceField),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              key: const Key('inline_cardio_title'),
              controller: _cardioTitle,
              enabled: !_savingCardio,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Title (optional)',
                hintText: 'For example, Morning run',
              ),
              validator: (value) => (value?.trim().length ?? 0) > 100
                  ? 'Title must be 100 characters or fewer.'
                  : null,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              key: const Key('inline_cardio_notes'),
              controller: _cardioNotes,
              enabled: !_savingCardio,
              minLines: 2,
              maxLines: 3,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
              validator: (value) => (value?.trim().length ?? 0) > 1000
                  ? 'Notes must be 1000 characters or fewer.'
                  : null,
            ),
            if (_cardioError != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _cardioError!,
                key: const Key('inline_cardio_error'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            AppActionButton(
              key: const Key('save_inline_cardio'),
              label: _savingCardio
                  ? 'Saving activity…'
                  : 'Save cardio activity',
              leadingIcon: Icons.save_outlined,
              onPressed: cardioAvailable && !_savingCardio ? _saveCardio : null,
              isLoading: _savingCardio,
              expand: true,
            ),
            if (!cardioAvailable)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  'Cardio logging is unavailable until services are configured.',
                  key: const Key('inline_cardio_unavailable'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
  }

  Widget _inlineCardioDurationField({
    required Key key,
    required TextEditingController controller,
    required String label,
    required String? Function(String?) validator,
  }) => TextFormField(
    key: key,
    controller: controller,
    enabled: !_savingCardio,
    keyboardType: TextInputType.number,
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(labelText: label),
    validator: validator,
  );

  Widget _templateBatchCard(ThemeData theme) {
    final template = widget.template!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: 'Log from Template',
              prominent: true,
              subtitle: template.name,
              metadata: template.description,
            ),
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'This saves a manually recorded completed workout. Planned values are reference only; enter the actual sets you performed. No workout timer or automatic set completion is used.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SectionHeader(
              title: 'Planned exercise sequence',
              metadata:
                  '${template.exercises.length} ${template.exercises.length == 1 ? 'exercise' : 'exercises'} · plan only',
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
                child: _templateHasLoadError
                    ? _InlineErrorNotice(
                        key: const Key('template_custom_exercise_error'),
                        retryKey: const Key('workout_log_custom_exercise_retry'),
                        message: _templateError!,
                        onRetry: _loadCustomExercises,
                      )
                    : Text(
                        _templateError!,
                        key: const Key('template_log_error'),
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
            AppActionButton(
              key: const Key('save_template_workout'),
              onPressed:
                  widget.sessions == null ||
                      _templateError != null ||
                      _templateEntries.isEmpty
                  ? null
                  : _saveTemplate,
              label: _saving ? 'Saving…' : 'Save completed workout',
              leadingIcon: Icons.save_outlined,
              isLoading: _saving,
              expand: true,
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
            SectionHeader(
              title:
                  '${index + 1}. ${entry.exercise?.name ?? (plan.exercise.isCustom ? (_customExercisesError != null ? 'Custom exercise (could not load)' : 'Unavailable custom exercise') : 'Unavailable built-in exercise')}',
              prominent: true,
              subtitle: entry.exercise == null
                  ? 'Exercise details are unavailable; saved planned values are preserved.'
                  : [
                      if (entry.exercise!.type == ExerciseType.cardio) 'Cardio',
                      entry.exercise!.source == ExerciseSource.custom
                          ? 'Custom'
                          : 'Built-in',
                      for (final category in widget.exercises.categories)
                        if (category.id == entry.exercise!.categoryId)
                          category.displayName,
                      if (entry.exercise!.primaryMuscles.isNotEmpty)
                        entry.exercise!.primaryMuscles.join(', '),
                    ].join(' · '),
            ),
            const SizedBox(height: AppSpacing.xs),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadii.compact),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Text(
                  'Planned only · $plannedDetails',
                  key: Key('template_plan_only_$index'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            if (entry.exercise?.type == ExerciseType.cardio) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Cardio exercise · log this activity separately in the Cardio mode of Log Workout.',
                key: Key('template_cardio_exercise_note_$index'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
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
            if (entry.exercise?.type != ExerciseType.cardio)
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

  Future<void> _openCardioDetails(CardioActivity activity) async {
    final repository = widget.cardio;
    if (repository == null) return;
    final result = await Navigator.of(context)
        .push<CardioActivityDetailsResult>(
          MaterialPageRoute<CardioActivityDetailsResult>(
            builder: (_) => CardioActivityDetailsPage(
              repository: repository,
              activityId: activity.id,
            ),
          ),
        );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.deleted
              ? 'Cardio activity deleted.'
              : 'Cardio activity updated.',
        ),
      ),
    );
    await Future.wait([_refreshSummaries(), _loadRecent()]);
  }

  Future<void> _openStrengthDetails(WorkoutSession session) async {
    final sessions = widget.sessions;
    final sets = widget.sets;
    if (sessions == null || sets == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutSessionDetailsPage(
          sessionId: session.id,
          sessions: sessions,
          sets: sets,
          exercises: widget.exercises,
        ),
      ),
    );
    if (!mounted) return;
    await Future.wait([_refreshSummaries(), _loadRecent()]);
  }

  Widget _buildRecentWorkoutLogsSection(ThemeData theme) {
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final hasAnyError = _strengthLogsError != null || _cardioLogsError != null;
    final partialErrorMessage = switch ((
      _strengthLogsError,
      _cardioLogsError,
    )) {
      (final s?, final c?) when s.isNotEmpty && c.isNotEmpty =>
        'Recent workout logs could not be loaded.',
      (final s?, null) when s.isNotEmpty =>
        _recentLogs.isEmpty ? 'Strength workout logs could not be loaded.' : 'Strength workout logs could not be loaded. Showing available cardio activities.',
      (null, final c?) when c.isNotEmpty =>
        _recentLogs.isEmpty ? 'Cardio activities could not be loaded.' : 'Cardio activities could not be loaded. Showing available strength logs.',
      _ => null,
    };

    return Column(
      key: const Key('recent_workout_logs_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(
          key: Key('recent_workout_logs_header'),
          title: 'Recent Workout Logs',
          subtitle: 'Your saved strength and cardio activities, newest first.',
        ),
        if (_loadingHistory) ...[
          const SizedBox(height: AppSpacing.sm),
          const ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(AppRadii.pill)),
            child: LinearProgressIndicator(
              key: Key('recent_workout_logs_loading'),
              semanticsLabel: 'Loading recent workout logs',
            ),
          ),
        ],
        if (!_loadingHistory && partialErrorMessage != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _InlineErrorNotice(
            key: Key(
              _recentLogs.isEmpty
                  ? 'recent_workout_logs_error'
                  : 'recent_workout_logs_partial_error',
            ),
            message: partialErrorMessage,
            onRetry: _loadRecent,
          ),
        ],
        if (!_loadingHistory && !hasAnyError && _recentLogs.isEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Card(
            key: const Key('recent_workout_logs_empty'),
            color: surfaces?.raised ?? colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: AppSizes.compactIconWell,
                    height: AppSizes.compactIconWell,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: surfaces?.selected ?? colors.primaryContainer,
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: Icon(
                      Icons.event_note_outlined,
                      size: 20,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'No workout logs yet',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Your completed strength and cardio activities will appear here.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else
          for (var index = 0; index < _recentLogs.length; index++)
            _RecentWorkoutLogCard(
              key: Key('recent_workout_log_$index'),
              item: _recentLogs[index],
              onTap: switch (_recentLogs[index]) {
                _RecentStrengthWorkoutLog(:final session) =>
                  widget.sessions != null && widget.sets != null
                      ? () => _openStrengthDetails(session)
                      : null,
                _RecentCardioWorkoutLog(:final activity) =>
                  widget.cardio != null
                      ? () => _openCardioDetails(activity)
                      : null,
              },
              onDelete: switch (_recentLogs[index]) {
                _RecentStrengthWorkoutLog(:final session) =>
                  widget.sessions != null ? () => _delete(session) : null,
                _RecentCardioWorkoutLog() => null,
              },
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomScrollView(
      key: const Key('workout_logging_scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            widget.sectionSwitcher == null ? AppSpacing.sm : AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 840),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.sectionSwitcher != null) ...[
                      widget.sectionSwitcher!,
                      const SizedBox(height: AppSpacing.md),
                    ],
                    const SectionHeader(
                      title: 'Log Workout',
                      prominent: true,
                      subtitle: 'Record your completed exercise, track your performance, and keep your workout history up to date.',
                      key: Key('manual_workout_heading'),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _ActivitySummary(
                      daily: _daily,
                      weekly: _weekly,
                      loadingDaily: _loadingDaily,
                      loadingWeekly: _loadingWeekly,
                      dailyError: _dailyError,
                      weeklyError: _weeklyError,
                      onRetry: _handleManualSummaryRefresh,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (widget.template == null)
                      _manualLogCard(theme)
                    else
                      _templateBatchCard(theme),
                    const SizedBox(height: AppSpacing.lg),
                    _buildRecentWorkoutLogsSection(theme),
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
    required this.dailyError,
    required this.weeklyError,
    required this.onRetry,
  });

  final HomeDashboardDailySummary? daily;
  final HomeDashboardWeeklySummary? weekly;
  final bool loadingDaily;
  final bool loadingWeekly;
  final String? dailyError;
  final String? weeklyError;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final isDark = theme.brightness == Brightness.dark;
    final isLoading = loadingDaily || loadingWeekly;
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final workout = daily?.workouts;
    final summary =
        workout is HomeDashboardAvailable<HomeDashboardWorkoutSummary>
        ? workout.value
        : null;
    final strengthCountSection = summary?.completedStrengthSessions;
    final strengthCount = strengthCountSection is HomeDashboardAvailable<int>
        ? strengthCountSection.value
        : null;
    final latestNameSection = summary?.recentStrengthWorkoutName;
    final latestName = latestNameSection is HomeDashboardAvailable<String?>
        ? latestNameSection.value
        : null;
    final cardioSection = summary?.cardio;
    final cardioSummary =
        cardioSection is HomeDashboardAvailable<CardioAnalytics>
        ? cardioSection.value
        : null;
    final cardioCount = cardioSummary?.activityCount;

    int? strengthSeconds;
    int? cardioSeconds;
    var strengthDurationUnavailable = summary == null;
    var cardioDurationUnavailable = summary == null;
    if (summary != null) {
      final strengthDuration = summary.completedStrengthDurationSeconds;
      if (strengthDuration is HomeDashboardAvailable<int?>) {
        strengthSeconds = strengthDuration.value;
      } else {
        strengthDurationUnavailable = true;
      }
      if (cardioSection is HomeDashboardAvailable<CardioAnalytics>) {
        cardioSeconds = cardioSection.value.durationSeconds;
      } else {
        cardioDurationUnavailable = true;
      }
    }
    if (strengthCount == 0) strengthSeconds = 0;

    final dailyPartialUnavailable =
        !loadingDaily &&
        daily != null &&
        dailyError == null &&
        (strengthCountSection is! HomeDashboardAvailable<int> ||
            cardioSection is! HomeDashboardAvailable<CardioAnalytics>);

    final noActivities =
        !loadingDaily &&
        dailyError == null &&
        strengthCount == 0 &&
        cardioCount == 0 &&
        strengthCountSection is HomeDashboardAvailable<int> &&
        !strengthCountSection.partial &&
        cardioSection is HomeDashboardAvailable<CardioAnalytics> &&
        !cardioSection.partial;

    final activityDate = daily?.date;
    final dateLabel = activityDate == null
        ? null
        : MaterialLocalizations.of(context).formatMediumDate(
            DateTime(activityDate.year, activityDate.month, activityDate.day),
          );
    final dailyTotal = strengthSeconds == null || cardioSeconds == null
        ? null
        : strengthSeconds + cardioSeconds;

    final strengthDurationLabel = strengthSeconds == null
        ? (strengthDurationUnavailable ? 'Unavailable' : 'Not recorded')
        : strengthCount == 0
        ? 'No activity'
        : _duration(strengthSeconds);
    final cardioDurationLabel = cardioSeconds == null
        ? (cardioDurationUnavailable ? 'Unavailable' : 'Not recorded')
        : cardioCount == 0
        ? 'No activity'
        : _duration(cardioSeconds);
    final combinedDurationLabel = dailyTotal == null
        ? (strengthDurationUnavailable || cardioDurationUnavailable
              ? 'Unavailable'
              : 'Not recorded')
        : noActivities
        ? 'No activity'
        : _duration(dailyTotal);

    final cardioEntries =
        cardioSummary?.byType
            .where((entry) => entry.activityCount > 0)
            .toList(growable: false) ??
        const <CardioActivityTypeAnalytics>[];

    final strengthColor = colors.primary;
    final strengthContainer = colors.primaryContainer;
    final cardioColor = isDark ? colors.tertiary : AppColors.deepCoral;
    final cardioContainer = isDark
        ? colors.tertiaryContainer
        : AppColors.deepCoral.withValues(alpha: 0.12);

    return FeatureSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Today’s activity', style: theme.textTheme.titleLarge),
                    if (dateLabel != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        dateLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              IconButton(
                key: const Key('refresh_today_activity'),
                onPressed: isLoading ? null : onRetry,
                tooltip: isLoading
                    ? 'Refreshing activity summaries'
                    : 'Refresh activity summaries',
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (isLoading) ...[
            const SizedBox(height: AppSpacing.sm),
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(AppRadii.pill)),
              child: LinearProgressIndicator(
                key: Key('today_activity_loading'),
                semanticsLabel: 'Loading activity summaries',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Text('Completed activities', style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            'Your completed workouts and cardio activities for today.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (loadingDaily && daily == null)
            Text(
              'Loading today’s activity…',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else if (dailyError != null && daily == null)
            _InlineErrorNotice(
              key: const Key('today_activity_daily_error'),
              message: dailyError!,
              onRetry: isLoading ? null : onRetry,
            )
          else if (noActivities)
            Container(
              key: const Key('today_activity_empty'),
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: surfaces?.raised ?? colors.surfaceContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.event_note_outlined,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'No completed strength workouts or cardio activities recorded today.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            if (dailyError != null) ...[
              _InlineErrorNotice(
                key: const Key('today_activity_daily_error'),
                message: dailyError!,
                onRetry: isLoading ? null : onRetry,
              ),
              const SizedBox(height: AppSpacing.sm),
            ] else if (dailyPartialUnavailable) ...[
              _InlineErrorNotice(
                key: const Key('today_activity_partial_error'),
                message: 'Some activity data could not be loaded.',
                onRetry: isLoading ? null : onRetry,
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                final strengthCard = _ActivityCountCard(
                  label: 'Strength workouts',
                  value: strengthCount?.toString() ?? 'Unavailable',
                  supportingText: strengthCount == null
                      ? 'Workout records unavailable.'
                      : strengthCount == 0
                      ? 'None logged today.'
                      : latestName == null
                      ? 'Completed today.'
                      : 'Latest: $latestName',
                  icon: Icons.fitness_center_outlined,
                  iconColor: strengthColor,
                  iconBackground: strengthContainer,
                );
                final cardioCard = _ActivityCountCard(
                  label: 'Cardio activities',
                  value: cardioCount?.toString() ?? 'Unavailable',
                  supportingText: cardioCount == null
                      ? 'Cardio records unavailable.'
                      : cardioCount == 0
                      ? 'None logged today.'
                      : 'Completed today.',
                  icon: Icons.directions_run_outlined,
                  iconColor: cardioColor,
                  iconBackground: cardioContainer,
                );
                final sideBySide =
                    constraints.maxWidth >= 460 && textScale < 1.5;
                if (sideBySide) {
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: strengthCard),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: cardioCard),
                      ],
                    ),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    strengthCard,
                    const SizedBox(height: AppSpacing.sm),
                    cardioCard,
                  ],
                );
              },
            ),
            if (cardioEntries.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text('Cardio by type', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              for (final (index, entry) in cardioEntries.indexed)
                TimelineRow(
                  title: entry.activityType.label,
                  metadata:
                      '${entry.activityCount} ${entry.activityCount == 1 ? 'activity' : 'activities'} · ${_duration(entry.durationSeconds)}',
                  leading: Icon(
                    Icons.directions_run_outlined,
                    color: cardioColor,
                    size: 20,
                  ),
                  isLast: index == cardioEntries.length - 1,
                ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text('Recorded duration', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final strengthTile = _DurationTile(
                  label: 'Strength',
                  value: strengthDurationLabel,
                );
                final cardioTile = _DurationTile(
                  label: 'Cardio',
                  value: cardioDurationLabel,
                );
                final combinedTile = _DurationTile(
                  label: 'Combined recorded duration',
                  value: combinedDurationLabel,
                  emphasized: true,
                );
                if (constraints.maxWidth >= 600 && textScale < 1.5) {
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: strengthTile),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: cardioTile),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: combinedTile),
                      ],
                    ),
                  );
                }
                if (constraints.maxWidth >= 320 && textScale < 1.5) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: strengthTile),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(child: cardioTile),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      combinedTile,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    strengthTile,
                    const SizedBox(height: AppSpacing.sm),
                    cardioTile,
                    const SizedBox(height: AppSpacing.sm),
                    combinedTile,
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Today by activity', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                _Legend(color: strengthColor, label: 'Recorded strength'),
                _Legend(color: cardioColor, label: 'Recorded cardio'),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _DailyBars(
              strength: strengthSeconds,
              cardio: cardioSeconds,
              strengthCount: strengthCount,
              cardioCount: cardioCount,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Includes logged cardio and manually entered strength duration.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Divider(
            height: 1,
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: AppSpacing.md),
          Text('This week', style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            'Recorded activity duration by day',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (loadingWeekly && weekly == null)
            Text(
              'Loading weekly activity…',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else if (weeklyError != null && weekly == null)
            _InlineErrorNotice(
              key: const Key('today_activity_weekly_error'),
              message: weeklyError!,
              onRetry: isLoading ? null : onRetry,
            )
          else if (weekly != null) ...[
            if (weeklyError != null) ...[
              _InlineErrorNotice(
                key: const Key('today_activity_weekly_error'),
                message: weeklyError!,
                onRetry: isLoading ? null : onRetry,
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            _WeeklyBars(days: weekly!.days),
          ],
        ],
      ),
    );
  }
}

class _ActivityCountCard extends StatelessWidget {
  const _ActivityCountCard({
    required this.label,
    required this.value,
    required this.supportingText,
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
  });

  final String label;
  final String value;
  final String supportingText;
  final IconData icon;
  final Color iconColor;
  final Color iconBackground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    return Semantics(
      container: true,
      label: '$label: $value. $supportingText',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: surfaces?.raised ?? colors.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox.square(
                    dimension: 32,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: iconBackground,
                        borderRadius: BorderRadius.circular(AppRadii.compact),
                      ),
                      child: Icon(icon, size: 18, color: iconColor),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(value, style: AppTypography.metricMedium(theme.brightness)),
              const SizedBox(height: AppSpacing.xs),
              Text(
                supportingText,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DurationTile extends StatelessWidget {
  const _DurationTile({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final background = emphasized
        ? colors.primaryContainer
        : surfaces?.raised ?? colors.surfaceContainer;
    final labelColor = emphasized
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;
    final valueColor = emphasized
        ? colors.onPrimaryContainer
        : colors.onSurface;
    return Semantics(
      container: true,
      label: '$label: $value',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(color: labelColor),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                value,
                style:
                    (emphasized
                            ? AppTypography.metricMedium(theme.brightness)
                            : AppTypography.metricCompact(theme.brightness))
                        .copyWith(color: valueColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineErrorNotice extends StatelessWidget {
  const _InlineErrorNotice({
    required this.message,
    required this.onRetry,
    this.retryKey,
    super.key,
  });

  final String message;
  final VoidCallback? onRetry;
  final Key? retryKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 18,
                color: colors.onErrorContainer,
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          TextButton.icon(
            key: retryKey,
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: colors.onErrorContainer,
              visualDensity: VisualDensity.compact,
            ),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _DailyBars extends StatelessWidget {
  const _DailyBars({
    required this.strength,
    required this.cardio,
    required this.strengthCount,
    required this.cardioCount,
  });

  final int? strength;
  final int? cardio;
  final int? strengthCount;
  final int? cardioCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final items = [
      (
        label: 'Strength',
        seconds: strength,
        count: strengthCount,
        color: colors.primary,
      ),
      (
        label: 'Cardio',
        seconds: cardio,
        count: cardioCount,
        color: theme.brightness == Brightness.dark
            ? colors.tertiary
            : AppColors.deepCoral,
      ),
    ];
    final maxValue = items
        .map((item) => item.seconds)
        .whereType<int>()
        .fold<int>(1, (a, b) => a > b ? a : b);
    return Column(
      key: const Key('today_daily_bars'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < items.length; index++) ...[
          if (index > 0) const SizedBox(height: AppSpacing.sm),
          Builder(
            builder: (context) {
              final item = items[index];
              final valueText = item.seconds == null
                  ? 'Unavailable'
                  : item.count == 0
                  ? 'No activity'
                  : _duration(item.seconds!);
              final fraction = item.seconds == null || item.count == 0
                  ? 0.0
                  : item.seconds! / maxValue;
              return Semantics(
                label: '${item.label} recorded duration: $valueText',
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.label,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            valueText,
                            style: AppTypography.metricSmall(theme.brightness),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadii.compact),
                        child: LinearProgressIndicator(
                          minHeight: 10,
                          value: fraction,
                          backgroundColor: colors.surfaceContainerHighest,
                          color: item.color,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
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
    final colors = theme.colorScheme;
    final maximum = days
        .map(
          (day) =>
              (day.strengthDurationSeconds ?? 0) +
              (day.cardioDurationSeconds ?? 0),
        )
        .fold<int>(1, (a, b) => a > b ? a : b);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return SizedBox(
      key: const Key('today_weekly_bars'),
      height: (116 * scale).toDouble(),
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
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                unavailable ? '—' : _compactDuration(total),
                                maxLines: 1,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: unavailable
                                      ? colors.onSurfaceVariant
                                      : colors.onSurface,
                                ),
                              ),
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
                                      color: colors.primary,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _weekday(day.date),
                                maxLines: 1,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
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

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _ManualSetFields extends StatelessWidget {
  const _ManualSetFields({
    required this.index,
    required this.repetitions,
    required this.weight,
    required this.unit,
    this.onRemove,
    super.key,
  });

  final int index;
  final TextEditingController repetitions;
  final TextEditingController weight;
  final WeightUnit unit;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 340;
        final fields = [
          TextFormField(
            key: Key('manual_set_reps_$index'),
            controller: repetitions,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Repetitions',
              suffixText: 'reps',
            ),
            validator: _positiveInteger,
          ),
          TextFormField(
            key: Key('manual_set_weight_$index'),
            controller: weight,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Weight',
              suffixText: unit.name,
            ),
            validator: (value) => _weightValidator(value, unit: unit),
          ),
        ];
        return Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Set ${index + 1}',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  if (onRemove != null)
                    IconButton(
                      key: Key('manual_set_remove_$index'),
                      tooltip: 'Remove Set ${index + 1}',
                      onPressed: onRemove,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              if (narrow) ...[
                fields[0],
                const SizedBox(height: AppSpacing.sm),
                fields[1],
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: fields[0]),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: fields[1]),
                  ],
                ),
            ],
          ),
        );
      },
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

String _cardioFailureMessage(CardioFailureKind kind) => switch (kind) {
  CardioFailureKind.unauthenticated =>
    'Sign in again before saving cardio activities.',
  CardioFailureKind.permissionDenied || CardioFailureKind.ownershipMismatch =>
    'Your account changed. Reopen Cardio to continue.',
  CardioFailureKind.notFound => 'This cardio activity is no longer available.',
  CardioFailureKind.invalidData =>
    'Review the cardio activity values and try again.',
  CardioFailureKind.conflict =>
    'This activity changed elsewhere. Please try again.',
  CardioFailureKind.unavailable || CardioFailureKind.unexpected => 'Cardio activities are temporarily unavailable. Your entries are still here; please try again.',
};

String _exerciseSelectionKey(Exercise exercise) =>
    exercise.source == ExerciseSource.custom
    ? 'custom:${exercise.ownerUserId ?? ''}:${exercise.id}'
    : 'builtIn:${exercise.id}';

bool _matchesReference(Exercise candidate, WorkoutExerciseReference ref) =>
    candidate.id == ref.exerciseId &&
    (candidate.source == ExerciseSource.custom) == ref.isCustom &&
    (!ref.isCustom || candidate.ownerUserId == ref.ownerUserId);

String? _builtInCardioIdForType(CardioActivityType type) => switch (type) {
  CardioActivityType.stationaryCycling => 'stationary_bike',
  CardioActivityType.rowing => 'rowing_machine',
  CardioActivityType.jumpRope => 'jump_rope',
  _ => null,
};

CardioActivityType? _defaultCardioTypeForBuiltIn(String exerciseId) =>
    switch (exerciseId) {
      'stationary_bike' => CardioActivityType.stationaryCycling,
      'rowing_machine' => CardioActivityType.rowing,
      'jump_rope' => CardioActivityType.jumpRope,
      _ => null,
    };

String _customExerciseLoadErrorMessage(ExerciseRepositoryFailureKind kind) =>
    switch (kind) {
      ExerciseRepositoryFailureKind.unauthenticated =>
        'Sign in to load custom exercises. Built-in exercises remain available.',
      ExerciseRepositoryFailureKind.permissionDenied =>
        'Custom exercises are not available to this account. Built-in exercises remain available.',
      ExerciseRepositoryFailureKind.ownershipMismatch =>
        'Your session changed. Retry to load custom exercises for the active account.',
      ExerciseRepositoryFailureKind.invalidData =>
        'Some saved custom exercises could not be read. Built-in exercises remain available.',
      ExerciseRepositoryFailureKind.duplicateName =>
        'Duplicate custom exercise names need to be resolved. Built-in exercises remain available.',
      ExerciseRepositoryFailureKind.unavailable ||
      ExerciseRepositoryFailureKind.unexpected =>
        'Custom exercises could not be loaded. Built-in exercises remain available.',
    };

bool _usesStackedExerciseOption(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) >= 1.5;

class _CardioActivityOption {
  const _CardioActivityOption({
    required this.selectionKey,
    required this.label,
    required this.activityType,
    this.exercise,
    this.disambiguator,
  });

  final String selectionKey;
  final String label;
  final CardioActivityType activityType;
  final Exercise? exercise;
  final String? disambiguator;
}

class _CardioCustomExerciseOption extends StatelessWidget {
  const _CardioCustomExerciseOption({
    required this.name,
    this.disambiguator,
    this.singleLine = false,
  });

  final String name;
  final String? disambiguator;
  final bool singleLine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = Text(
      'Custom',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.primary,
      ),
    );
    if (singleLine) {
      return Row(
        children: [
          Expanded(
            child: disambiguator == null
                ? Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)
                : Text.rich(
                    TextSpan(
                      text: name,
                      children: [
                        TextSpan(
                          text: ' · $disambiguator',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          const SizedBox(width: AppSpacing.xs),
          badge,
        ],
      );
    }
    final secondary = disambiguator == null
        ? null
        : Text(
            disambiguator!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          );
    if (_usesStackedExerciseOption(context)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
          ?secondary,
          badge,
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: secondary == null
              ? Text(name, maxLines: 2, overflow: TextOverflow.ellipsis)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
                    secondary,
                  ],
                ),
        ),
        const SizedBox(width: AppSpacing.xs),
        badge,
      ],
    );
  }
}

class _ExerciseDropdownOption extends StatelessWidget {
  const _ExerciseDropdownOption({required this.exercise});

  final Exercise exercise;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCustom = exercise.source == ExerciseSource.custom;
    final badge = Text(
      isCustom ? 'Custom' : 'Built-in',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelSmall?.copyWith(
        color: isCustom
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
    );
    if (_usesStackedExerciseOption(context)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            exercise.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          badge,
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            exercise.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        badge,
      ],
    );
  }
}

sealed class _RecentWorkoutLogItem {
  const _RecentWorkoutLogItem();
  DateTime get occurredAt;
  String get id;
}

final class _RecentStrengthWorkoutLog extends _RecentWorkoutLogItem {
  const _RecentStrengthWorkoutLog({required this.session, required this.sets});

  final WorkoutSession session;
  final List<WorkoutSet>? sets;

  @override
  DateTime get occurredAt => session.startedAt;

  @override
  String get id => session.id;
}

final class _RecentCardioWorkoutLog extends _RecentWorkoutLogItem {
  const _RecentCardioWorkoutLog({required this.activity});

  final CardioActivity activity;

  @override
  DateTime get occurredAt => activity.activityAt;

  @override
  String get id => activity.id;
}

class _StrengthLoadResult {
  const _StrengthLoadResult({this.items = const [], this.error});

  final List<_RecentStrengthWorkoutLog> items;
  final String? error;
}

class _CardioLoadResult {
  const _CardioLoadResult({this.items = const [], this.error});

  final List<_RecentCardioWorkoutLog> items;
  final String? error;
}

class _RecentWorkoutLogCard extends StatelessWidget {
  const _RecentWorkoutLogCard({
    required this.item,
    this.onTap,
    this.onDelete,
    super.key,
  });

  final _RecentWorkoutLogItem item;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final isDark = theme.brightness == Brightness.dark;

    final strengthColor = colors.primary;
    final strengthContainer = colors.primaryContainer;
    final cardioColor = isDark ? colors.tertiary : AppColors.deepCoral;
    final cardioContainer = isDark
        ? colors.tertiaryContainer
        : AppColors.deepCoral.withValues(alpha: 0.12);

    final dateTimeLabel = _formatLocalDateTime(context, item.occurredAt);
    final String title;
    final String subtitle;
    final IconData icon;
    final Color accentColor;
    final Color iconBackground;
    final List<({IconData icon, String label})> facts;

    switch (item) {
      case _RecentStrengthWorkoutLog(:final session, :final sets):
        title = session.name;
        subtitle = 'Strength · $dateTimeLabel';
        icon = Icons.fitness_center_outlined;
        accentColor = strengthColor;
        iconBackground = strengthContainer;
        facts = [
          if (sets != null && sets.isNotEmpty) ...[
            (
              icon: Icons.repeat,
              label: '${sets.length} ${sets.length == 1 ? 'set' : 'sets'}',
            ),
            (icon: Icons.replay_outlined, label: _strengthRepsLabel(sets)),
            (
              icon: Icons.fitness_center_outlined,
              label: _strengthWeightLabel(sets),
            ),
          ],
          (
            icon: Icons.schedule_outlined,
            label: _recordedDurationLabel(session),
          ),
        ];
      case _RecentCardioWorkoutLog(:final activity):
        title = activity.displayTitle;
        subtitle = [
          'Cardio',
          ...activity.displayMetadataTags,
          dateTimeLabel,
        ].join(' · ');
        icon = _cardioActivityIcon(activity.activityType);
        accentColor = cardioColor;
        iconBackground = cardioContainer;
        facts = [
          (
            icon: Icons.schedule_outlined,
            label: _cardioDuration(activity.durationSeconds),
          ),
          if (activity.distanceKm != null)
            (
              icon: Icons.straighten,
              label: '${_formatDecimal(activity.distanceKm!)} km',
            ),
          if (activity.caloriesBurnedKcal != null)
            (
              icon: Icons.local_fire_department_outlined,
              label: '${activity.caloriesBurnedKcal} kcal',
            ),
        ];
    }

    final borderRadius = BorderRadius.circular(AppRadii.card);
    return Card(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      color: surfaces?.raised ?? colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: borderRadius),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: AppSizes.compactIconWell,
                      height: AppSizes.compactIconWell,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: iconBackground,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Icon(icon, size: 20, color: accentColor),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onDelete != null || onTap != null) ...[
                      const SizedBox(width: AppSpacing.xs),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (onDelete != null)
                            IconButton(
                              key: Key('recent_strength_delete_${item.id}'),
                              tooltip: 'Delete $title log',
                              onPressed: onDelete,
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.delete_outline),
                            ),
                          if (onTap != null)
                            Icon(
                              Icons.chevron_right,
                              color: colors.onSurfaceVariant,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final fact in facts)
                        _RecentLogFact(icon: fact.icon, label: fact.label),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentLogFact extends StatelessWidget {
  const _RecentLogFact({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: colors.onSurfaceVariant),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

String _formatLocalDateTime(BuildContext context, DateTime value) {
  final local = value.toLocal();
  final localizations = MaterialLocalizations.of(context);
  return '${localizations.formatMediumDate(local)} · '
      '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

String _strengthRepsLabel(List<WorkoutSet> sets) {
  final reps = [for (final set in sets) set.repetitions];
  final total = reps.fold<int>(0, (sum, value) => sum + value);
  final minReps = reps.reduce((a, b) => a < b ? a : b);
  final maxReps = reps.reduce((a, b) => a > b ? a : b);
  if (sets.length == 1) {
    return '$minReps ${minReps == 1 ? 'rep' : 'reps'}';
  }
  if (minReps == maxReps) {
    return '$total reps ($minReps/set)';
  }
  return '$minReps–$maxReps reps ($total total)';
}

String _strengthWeightLabel(List<WorkoutSet> sets) {
  final weights = [for (final set in sets) set.weightKg];
  final minKg = weights.reduce((a, b) => a < b ? a : b);
  final maxKg = weights.reduce((a, b) => a > b ? a : b);
  if (minKg == maxKg) {
    return '${_formatDecimal(minKg)} kg';
  }
  return '${_formatDecimal(minKg)}–${_formatDecimal(maxKg)} kg';
}

String _cardioDuration(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remaining = seconds % 60;
  if (hours > 0) {
    return remaining > 0
        ? '${hours}h ${minutes}m ${remaining}s'
        : '${hours}h ${minutes}m';
  }
  if (minutes > 0) {
    return remaining > 0 ? '${minutes}m ${remaining}s' : '${minutes}m';
  }
  return '${remaining}s';
}

String _formatDecimal(double value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

IconData _cardioActivityIcon(CardioActivityType type) => switch (type) {
  CardioActivityType.running => Icons.directions_run_rounded,
  CardioActivityType.treadmill => Icons.directions_run_outlined,
  CardioActivityType.walking => Icons.directions_walk_rounded,
  CardioActivityType.outdoorCycling => Icons.pedal_bike_rounded,
  CardioActivityType.stationaryCycling => Icons.directions_bike_rounded,
  CardioActivityType.swimming => Icons.pool_rounded,
  CardioActivityType.elliptical => Icons.directions_run_outlined,
  CardioActivityType.rowing => Icons.rowing_rounded,
  CardioActivityType.hiking => Icons.hiking_rounded,
  CardioActivityType.stairClimbing => Icons.stairs_rounded,
  CardioActivityType.jumpRope => Icons.sports_gymnastics_rounded,
  CardioActivityType.other => Icons.favorite_outline_rounded,
};
import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/constants/safe_integer.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/feature_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/timeline_row.dart';
import '../../cardio/domain/cardio_activity.dart';
import '../../cardio/domain/cardio_activity_repository.dart';
import '../../cardio/domain/cardio_analytics.dart';
import '../../cardio/presentation/cardio_activity_details_page.dart';
import '../../home/domain/home_dashboard.dart';
import '../../home/domain/home_dashboard_repository.dart';
import '../../profile/domain/profile_values.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import '../domain/strength_duration_estimator.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'workout_history_page.dart';

enum _WorkoutLogMode { strength, cardio }

/// Manual strength and cardio logging plus read-only activity summaries.
/// Cardio persistence reuses the existing cardio domain model and repository.
class WorkoutLoggingPage extends StatefulWidget {
  const WorkoutLoggingPage({
    required this.exercises,
    required this.sessions,
    this.sets,
    required this.history,
    required this.cardio,
    required this.dashboard,
    this.template,
    this.sectionSwitcher,
    this.onLibraryPressed,
    this.onTemplatesPressed,
    this.refreshVersion = 0,
    super.key,
  });

  final ExerciseRepository exercises;
  final WorkoutSessionRepository? sessions;
  final WorkoutSetRepository? sets;
  final WorkoutHistoryRepository? history;
  final CardioActivityRepository? cardio;
  final HomeDashboardRepository? dashboard;
  final WorkoutTemplate? template;
  final Widget? sectionSwitcher;
  final VoidCallback? onLibraryPressed;
  final VoidCallback? onTemplatesPressed;
  final int refreshVersion;

  @override
  State<WorkoutLoggingPage> createState() => _WorkoutLoggingPageState();
}

class _WorkoutLoggingPageState extends State<WorkoutLoggingPage> {
  static const _maxCardioCalories = 2147483647;
  static const _cardioTypePrefix = 'type:';
  static const _defaultCardioSelectionKey = '${_cardioTypePrefix}running';

  final _formKey = GlobalKey<FormState>();
  final _cardioFormKey = GlobalKey<FormState>();
  final List<_SetControllers> _sets = [];
  final _durationMinutes = TextEditingController();
  final _cardioTitle = TextEditingController();
  final _cardioHours = TextEditingController(text: '0');
  final _cardioMinutes = TextEditingController(text: '0');
  final _cardioSeconds = TextEditingController(text: '0');
  final _cardioDistance = TextEditingController();
  final _cardioCalories = TextEditingController();
  final _cardioNotes = TextEditingController();
  final List<_TemplateLogEntry> _templateEntries = [];
  List<Exercise> _allLibraryExercises = const [];
  List<_RecentWorkoutLogItem> _recentLogs = const [];
  _WorkoutLogMode _mode = _WorkoutLogMode.strength;
  String? _categoryId;
  String? _selectedStrengthExerciseKey;
  String _cardioSelectionKey = _defaultCardioSelectionKey;
  WeightUnit _unit = WeightUnit.kg;
  int _strengthBodyPartResetCount = 0;
  int _strengthExerciseResetCount = 0;
  int _cardioResetCount = 0;
  HomeDashboardDailySummary? _daily;
  HomeDashboardWeeklySummary? _weekly;
  bool _loadingDaily = true;
  bool _loadingWeekly = true;
  bool _summariesInFlight = false;
  bool _loadingExercises = true;
  bool _loadingHistory = false;
  bool _saving = false;
  bool _savingCardio = false;
  bool _updatingManualSetControllers = false;
  bool _templateHasLoadError = false;
  String? _dailyError;
  String? _weeklyError;
  String? _strengthLogsError;
  String? _cardioLogsError;
  String? _customExercisesError;
  String? _templateError;
  String? _cardioDurationError;
  String? _cardioError;
  int _exerciseLoadGeneration = 0;
  int _summaryGeneration = 0;
  int _historyGeneration = 0;

  @override
  void initState() {
    super.initState();
    _sets.add(_createManualSetControllers());
    _allLibraryExercises = widget.exercises.getAllBuiltInExercises();
    _loadCustomExercises();
    _refreshSummaries();
    _loadRecent();
  }

  @override
  void didUpdateWidget(covariant WorkoutLoggingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion ||
        oldWidget.exercises != widget.exercises) {
      _loadCustomExercises();
    } else if (oldWidget.template?.id != widget.template?.id &&
        widget.template != null) {
      _prepareTemplateEntries();
    }
  }

  @override
  void dispose() {
    _exerciseLoadGeneration++;
    _durationMinutes.dispose();
    _cardioTitle.dispose();
    _cardioHours.dispose();
    _cardioMinutes.dispose();
    _cardioSeconds.dispose();
    _cardioDistance.dispose();
    _cardioCalories.dispose();
    _cardioNotes.dispose();
    for (final set in _sets) {
      _disposeManualSetControllers(set);
    }
    for (final entry in _templateEntries) {
      entry.dispose();
    }
    super.dispose();
  }

  List<Exercise> get _availableExercises => _allLibraryExercises
      .where((exercise) => exercise.type != ExerciseType.cardio)
      .toList(growable: false);

  List<Exercise> get _cardioExercises {
    final seenKeys = <String>{};
    final result = <Exercise>[];
    for (final exercise in _allLibraryExercises) {
      if (exercise.type != ExerciseType.cardio) continue;
      final key = _exerciseSelectionKey(exercise);
      if (seenKeys.add(key)) {
        result.add(exercise);
      }
    }
    return List.unmodifiable(result);
  }

  String _cardioTypeSelectionKey(CardioActivityType type) =>
      '$_cardioTypePrefix${type.id}';

  CardioActivityType? _cardioTypeFromSelectionKey(String key) {
    if (!key.startsWith(_cardioTypePrefix)) return null;
    final id = key.substring(_cardioTypePrefix.length);
    for (final type in CardioActivityTypes.all) {
      if (type.id == id) return type;
    }
    return null;
  }

  List<Exercise> get _filteredExercises => _availableExercises
      .where(
        (exercise) => _categoryId == null || exercise.categoryId == _categoryId,
      )
      .toList(growable: false);

  Exercise? get _exercise {
    final key = _selectedStrengthExerciseKey;
    if (key == null) return null;
    for (final exercise in _filteredExercises) {
      if (_exerciseSelectionKey(exercise) == key) return exercise;
    }
    return null;
  }

  List<_CardioActivityOption> _cardioActivityOptions() {
    final cardioExercises = _cardioExercises;
    final builtInById = <String, Exercise>{
      for (final exercise in cardioExercises)
        if (exercise.source == ExerciseSource.builtIn) exercise.id: exercise,
    };
    final customExercises = [
      for (final exercise in cardioExercises)
        if (exercise.source == ExerciseSource.custom) exercise,
    ];
    final consumedBuiltInIds = <String>{};
    final options = <_CardioActivityOption>[];

    for (final type in CardioActivityTypes.all) {
      if (type == CardioActivityType.other) continue;
      final mappedBuiltInId = _builtInCardioIdForType(type);
      final mappedExercise =
          mappedBuiltInId == null ? null : builtInById[mappedBuiltInId];
      if (mappedExercise != null) {
        consumedBuiltInIds.add(mappedExercise.id);
        options.add(
          _CardioActivityOption(
            selectionKey: _exerciseSelectionKey(mappedExercise),
            label: type.label,
            activityType: type,
            exercise: mappedExercise,
          ),
        );
      } else {
        options.add(
          _CardioActivityOption(
            selectionKey: _cardioTypeSelectionKey(type),
            label: type.label,
            activityType: type,
          ),
        );
      }
    }

    for (final exercise in cardioExercises) {
      if (exercise.source != ExerciseSource.builtIn ||
          consumedBuiltInIds.contains(exercise.id) ||
          exercise.id == 'treadmill_brisk_walk') {
        continue;
      }
      options.add(
        _CardioActivityOption(
          selectionKey: _exerciseSelectionKey(exercise),
          label: exercise.name,
          activityType:
              _defaultCardioTypeForBuiltIn(exercise.id) ??
              CardioActivityType.other,
          exercise: exercise,
        ),
      );
    }

    final standardLabels = {
      for (final option in options) option.label.trim().toLowerCase(),
      CardioActivityType.other.label.trim().toLowerCase(),
    };
    final customNameCounts = <String, int>{};
    for (final exercise in customExercises) {
      final normalized = exercise.name.trim().toLowerCase();
      customNameCounts[normalized] = (customNameCounts[normalized] ?? 0) + 1;
    }

    for (final exercise in customExercises) {
      final normalized = exercise.name.trim().toLowerCase();
      final hasDuplicateName =
          (customNameCounts[normalized] ?? 0) > 1 ||
          standardLabels.contains(normalized);
      final categoryLabel = _categoryLabel(exercise.categoryId);
      final sameNameCategoryCount = customExercises
          .where(
            (candidate) =>
                candidate.name.trim().toLowerCase() == normalized &&
                candidate.categoryId == exercise.categoryId,
          )
          .length;
      final shortId = exercise.id.length >= 4
          ? exercise.id.substring(exercise.id.length - 4)
          : exercise.id;
      final disambiguator = !hasDuplicateName
          ? null
          : sameNameCategoryCount > 1
          ? '$categoryLabel · #$shortId'
          : categoryLabel;
      options.add(
        _CardioActivityOption(
          selectionKey: _exerciseSelectionKey(exercise),
          label: exercise.name,
          activityType: CardioActivityType.other,
          exercise: exercise,
          disambiguator: disambiguator,
        ),
      );
    }

    options.add(
      _CardioActivityOption(
        selectionKey: _cardioTypeSelectionKey(CardioActivityType.other),
        label: CardioActivityType.other.label,
        activityType: CardioActivityType.other,
      ),
    );
    return List.unmodifiable(options);
  }

  _CardioActivityOption _selectedCardioOption([
    List<_CardioActivityOption>? options,
  ]) {
    final resolvedOptions = options ?? _cardioActivityOptions();
    for (final option in resolvedOptions) {
      if (option.selectionKey == _cardioSelectionKey) {
        return option;
      }
    }
    for (final option in resolvedOptions) {
      if (option.selectionKey == _defaultCardioSelectionKey) {
        return option;
      }
    }
    return resolvedOptions.first;
  }

  bool _isCardioCategory(ExerciseCategory category) =>
      category.id == 'cardio' ||
      category.displayName.trim().toLowerCase() == 'cardio';

  List<String> get _bodyParts => widget.exercises.categories
      .where(
        (category) =>
            !_isCardioCategory(category) &&
            _availableExercises.any(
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
    final generation = ++_exerciseLoadGeneration;
    if (mounted && (!_loadingExercises || _customExercisesError != null)) {
      setState(() {
        _loadingExercises = true;
        _customExercisesError = null;
      });
    }
    ExerciseRepositoryResult<List<Exercise>> result;
    try {
      result = await widget.exercises.getCustomExercises();
    } catch (_) {
      result = const ExerciseRepositoryFailure(
        ExerciseRepositoryFailureKind.unexpected,
      );
    }
    if (!mounted || generation != _exerciseLoadGeneration) return;
    final builtIns = widget.exercises.getAllBuiltInExercises();
    switch (result) {
      case ExerciseRepositorySuccess<List<Exercise>>(:final value):
        final merged = <Exercise>[...builtIns, ...value];
        final strengthExists =
            _selectedStrengthExerciseKey != null &&
            merged.any(
              (exercise) =>
                  exercise.type != ExerciseType.cardio &&
                  _exerciseSelectionKey(exercise) ==
                      _selectedStrengthExerciseKey,
            );
        final cardioIsType =
            _cardioTypeFromSelectionKey(_cardioSelectionKey) != null;
        final cardioExists =
            cardioIsType ||
            merged.any(
              (exercise) =>
                  exercise.type == ExerciseType.cardio &&
                  _exerciseSelectionKey(exercise) == _cardioSelectionKey,
            );
        setState(() {
          _allLibraryExercises = merged;
          _loadingExercises = false;
          _customExercisesError = null;
          if (_categoryId != null && !_bodyParts.contains(_categoryId)) {
            _categoryId = null;
            _strengthBodyPartResetCount++;
          }
          if (_selectedStrengthExerciseKey != null && !strengthExists) {
            _selectedStrengthExerciseKey = null;
            _strengthExerciseResetCount++;
          }
          if (!cardioExists) {
            _cardioSelectionKey = _defaultCardioSelectionKey;
            _cardioResetCount++;
          }
        });
      case ExerciseRepositoryFailure<List<Exercise>>(:final kind):
        final dropCustom =
            kind == ExerciseRepositoryFailureKind.unauthenticated ||
            kind == ExerciseRepositoryFailureKind.permissionDenied ||
            kind == ExerciseRepositoryFailureKind.ownershipMismatch;
        final nextLibrary = dropCustom ? builtIns : _allLibraryExercises;
        final strengthExists =
            _selectedStrengthExerciseKey != null &&
            nextLibrary.any(
              (exercise) =>
                  exercise.type != ExerciseType.cardio &&
                  _exerciseSelectionKey(exercise) ==
                      _selectedStrengthExerciseKey,
            );
        final cardioIsType =
            _cardioTypeFromSelectionKey(_cardioSelectionKey) != null;
        final cardioExists =
            cardioIsType ||
            nextLibrary.any(
              (exercise) =>
                  exercise.type == ExerciseType.cardio &&
                  _exerciseSelectionKey(exercise) == _cardioSelectionKey,
            );
        setState(() {
          _allLibraryExercises = nextLibrary;
          _loadingExercises = false;
          _customExercisesError = _customExerciseLoadErrorMessage(kind);
          if (_categoryId != null && !_bodyParts.contains(_categoryId)) {
            _categoryId = null;
            _strengthBodyPartResetCount++;
          }
          if (_selectedStrengthExerciseKey != null && !strengthExists) {
            _selectedStrengthExerciseKey = null;
            _strengthExerciseResetCount++;
          }
          if (!cardioExists) {
            _cardioSelectionKey = _defaultCardioSelectionKey;
            _cardioResetCount++;
          }
        });
    }
    if (widget.template != null) _prepareTemplateEntries();
  }

  void _prepareTemplateEntries() {
    final template = widget.template!;
    for (final entry in _templateEntries) {
      entry.dispose();
    }
    final entries = <_TemplateLogEntry>[];
    String? nextError;
    var hasLoadError = false;
    for (final planned in template.exercises) {
      final exercise = _allLibraryExercises
          .where((candidate) => _matchesReference(candidate, planned.exercise))
          .firstOrNull;
      if (exercise == null) {
        if (planned.exercise.isCustom && _customExercisesError != null) {
          hasLoadError = true;
          nextError ??=
              'Custom exercises could not be loaded. Retry to verify this template before logging.';
        } else {
          nextError ??=
              'An exercise in this template is unavailable. The complete template is shown, but cannot be logged until every reference is available.';
        }
      } else if (exercise.type == ExerciseType.cardio) {
        nextError ??=
            'This template includes cardio. Log cardio through the Cardio workflow in Log Workout; batch template logging supports strength and bodyweight exercises only.';
      }
      entries.add(_TemplateLogEntry(planned, exercise));
    }
    if (template.exercises.isEmpty) {
      nextError = 'This template has no exercises to log.';
      hasLoadError = false;
    }
    setState(() {
      _templateError = nextError;
      _templateHasLoadError = hasLoadError;
      _templateEntries
        ..clear()
        ..addAll(entries);
    });
  }

  void _handleManualSummaryRefresh() {
    if (_summariesInFlight) return;
    _refreshSummaries();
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
        _summariesInFlight = false;
        _dailyError = 'Today’s activity is unavailable.';
        _weeklyError = 'Weekly activity is unavailable.';
      });
      return;
    }
    setState(() {
      _summariesInFlight = true;
      _loadingDaily = true;
      _loadingWeekly = true;
      _dailyError = null;
      _weeklyError = null;
    });
    final today = DateTime.now();
    try {
      await Future.wait([
        _loadDailySummary(repository, today, generation),
        _loadWeeklySummary(repository, today, generation),
      ]);
    } finally {
      if (mounted && generation == _summaryGeneration) {
        setState(() => _summariesInFlight = false);
      }
    }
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
        _dailyError = _daily == null
            ? 'Today’s activity could not be loaded.'
            : null;
      });
    } catch (_) {
      if (!mounted || generation != _summaryGeneration) return;
      setState(() {
        _daily = null;
        _loadingDaily = false;
        _dailyError = 'Today’s activity could not be loaded.';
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
        _weeklyError = _weekly == null
            ? 'Weekly activity could not be loaded.'
            : null;
      });
    } catch (_) {
      if (!mounted || generation != _summaryGeneration) return;
      setState(() {
        _weekly = null;
        _loadingWeekly = false;
        _weeklyError = 'Weekly activity could not be loaded.';
      });
    }
  }

  Future<void> _loadRecent() async {
    final history = widget.history;
    final cardio = widget.cardio;
    if (history == null && cardio == null) {
      if (!mounted) return;
      setState(() {
        _recentLogs = const [];
        _loadingHistory = false;
        _strengthLogsError = null;
        _cardioLogsError = null;
      });
      return;
    }
    final generation = ++_historyGeneration;
    setState(() {
      _loadingHistory = true;
      _strengthLogsError = null;
      _cardioLogsError = null;
    });
    final strengthFuture = _fetchRecentStrengthLogs(history);
    final cardioFuture = _fetchRecentCardioLogs(cardio);
    final strengthResult = await strengthFuture;
    final cardioResult = await cardioFuture;
    if (!mounted || generation != _historyGeneration) return;

    final combined =
        <_RecentWorkoutLogItem>[...strengthResult.items, ...cardioResult.items]
          ..sort((a, b) {
            final dateCompare = b.occurredAt.compareTo(a.occurredAt);
            if (dateCompare != 0) return dateCompare;
            return b.id.compareTo(a.id);
          });

    setState(() {
      _recentLogs = combined;
      _loadingHistory = false;
      _strengthLogsError = strengthResult.error;
      _cardioLogsError = cardioResult.error;
    });
  }

  Future<_StrengthLoadResult> _fetchRecentStrengthLogs(
    WorkoutHistoryRepository? history,
  ) async {
    if (history == null) {
      return const _StrengthLoadResult();
    }
    final WorkoutResult<List<WorkoutSession>> result;
    try {
      result = await history.history(
        status: WorkoutSessionStatus.completed,
        limit: 50,
      );
    } catch (_) {
      return const _StrengthLoadResult(
        error: 'Strength workout logs could not be loaded.',
      );
    }
    switch (result) {
      case WorkoutFailure<List<WorkoutSession>>():
        return const _StrengthLoadResult(
          error: 'Strength workout logs could not be loaded.',
        );
      case WorkoutSuccess<List<WorkoutSession>>(:final value):
        final manualSessions = value
            .where((session) => session.isManualLog)
            .toList(growable: false);
        final setsBySession = await _loadSetsBySession(
          history: history,
          sessions: manualSessions,
        );
        return _StrengthLoadResult(
          items: [
            for (final session in manualSessions)
              _RecentStrengthWorkoutLog(
                session: session,
                sets: setsBySession?[session.id],
              ),
          ],
        );
    }
  }

  Future<Map<String, List<WorkoutSet>>?> _loadSetsBySession({
    required WorkoutHistoryRepository history,
    required List<WorkoutSession> sessions,
  }) async {
    final setRepository = widget.sets;
    if (sessions.isEmpty || setRepository == null) return null;
    final sessionIds = [for (final session in sessions) session.id];
    final WorkoutResult<List<WorkoutSessionExercise>> exerciseResult;
    try {
      exerciseResult = await history.exercisesForSessions(sessionIds);
    } catch (_) {
      return null;
    }
    if (exerciseResult is! WorkoutSuccess<List<WorkoutSessionExercise>>) {
      return null;
    }
    final entries = exerciseResult.value;
    if (entries.isEmpty) return null;

    final exerciseIds = [for (final entry in entries) entry.id];
    final batchSets = setRepository is WorkoutSetBatchRepository
        ? setRepository as WorkoutSetBatchRepository
        : null;
    final List<WorkoutSet> setRows;
    try {
      if (batchSets != null) {
        final batchResult = await batchSets.setsForExercises(exerciseIds);
        if (batchResult is! WorkoutSuccess<List<WorkoutSet>>) {
          return null;
        }
        setRows = batchResult.value;
      } else {
        final all = <WorkoutSet>[];
        for (final entry in entries) {
          final result = await setRepository.listSets(entry.id);
          if (result is! WorkoutSuccess<List<WorkoutSet>>) {
            return null;
          }
          all.addAll(result.value);
        }
        setRows = all;
      }
    } catch (_) {
      return null;
    }

    final sessionByExercise = <String, String>{
      for (final entry in entries) entry.id: entry.sessionId,
    };
    final grouped = <String, List<WorkoutSet>>{};
    for (final entry in entries) {
      grouped.putIfAbsent(entry.sessionId, () => <WorkoutSet>[]);
    }
    for (final setRow in setRows) {
      final sessionId = sessionByExercise[setRow.sessionExerciseId];
      if (sessionId != null) {
        grouped[sessionId]?.add(setRow);
      }
    }
    for (final list in grouped.values) {
      list.sort((a, b) => a.setNumber.compareTo(b.setNumber));
    }
    return grouped;
  }

  Future<_CardioLoadResult> _fetchRecentCardioLogs(
    CardioActivityRepository? cardio,
  ) async {
    if (cardio == null) {
      return const _CardioLoadResult();
    }
    final CardioResult<List<CardioActivity>> result;
    try {
      result = await cardio.list(limit: 50);
    } catch (_) {
      return const _CardioLoadResult(
        error: 'Cardio activities could not be loaded.',
      );
    }
    switch (result) {
      case CardioFailure<List<CardioActivity>>():
        return const _CardioLoadResult(
          error: 'Cardio activities could not be loaded.',
        );
      case CardioSuccess<List<CardioActivity>>(:final value):
        return _CardioLoadResult(
          items: [
            for (final activity in value)
              _RecentCardioWorkoutLog(activity: activity),
          ],
        );
    }
  }

  _SetControllers _createManualSetControllers() {
    final set = _SetControllers();
    set.repetitions.addListener(_handleManualSetChanged);
    set.weight.addListener(_handleManualSetChanged);
    return set;
  }

  void _disposeManualSetControllers(_SetControllers set) {
    set.repetitions.removeListener(_handleManualSetChanged);
    set.weight.removeListener(_handleManualSetChanged);
    set.dispose();
  }

  void _handleManualSetChanged() {
    if (_updatingManualSetControllers || !mounted || widget.template != null) {
      return;
    }
    setState(() {});
  }

  void _addSet() {
    if (_sets.length >= maxManualWorkoutSetCount) return;
    setState(() {
      _sets.add(_createManualSetControllers());
    });
  }

  void _removeSet(int index) {
    if (_sets.length <= 1 || index < 0 || index >= _sets.length) return;
    setState(() {
      final removed = _sets.removeAt(index);
      _disposeManualSetControllers(removed);
    });
  }

  int? _estimateManualDurationSeconds() {
    final weightMultiplier = _unit == WeightUnit.kg ? 1.0 : 1 / 2.2046226218;
    final inputs = <StrengthSetDurationInput>[];
    for (final set in _sets) {
      final reps = int.tryParse(set.repetitions.text.trim());
      if (reps == null || reps < 1) continue;
      final weightText = set.weight.text.trim();
      final parsedWeight = weightText.isEmpty
          ? null
          : double.tryParse(weightText);
      final weightKg =
          parsedWeight == null || !parsedWeight.isFinite || parsedWeight < 0
          ? null
          : _canonicalKg(parsedWeight * weightMultiplier);
      inputs.add(
        StrengthSetDurationInput(repetitions: reps, weightKg: weightKg),
      );
    }
    return estimateStrengthDurationSeconds(inputs);
  }

  void _changeUnit(WeightUnit? value) {
    if (value == null || value == _unit) return;
    setState(() {
      _updatingManualSetControllers = true;
      try {
        for (final set in _sets) {
          final old = double.tryParse(set.weight.text);
          if (old != null) {
            final kg = _unit == WeightUnit.kg ? old : old / 2.2046226218;
            set.weight.text = (value == WeightUnit.kg ? kg : kg * 2.2046226218)
                .toStringAsFixed(2);
          }
        }
      } finally {
        _updatingManualSetControllers = false;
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
    final sets = [
      for (final set in _sets)
        WorkoutSetDraft(
          repetitions: int.parse(set.repetitions.text.trim()),
          weightKg: _canonicalKg(
            double.parse(set.weight.text.trim()) * weightMultiplier,
          ),
          isCompleted: true,
        ),
    ];
    final estimatedDurationSeconds = estimateStrengthDurationSecondsFromDrafts(
      sets,
    );
    final draft = WorkoutManualExerciseDraft(
      exercise: WorkoutExerciseReference(
        exerciseId: _exercise!.id,
        isCustom: _exercise!.source == ExerciseSource.custom,
        ownerUserId: _exercise!.ownerUserId,
      ),
      exerciseName: _exercise!.name,
      recordedDurationSeconds: estimatedDurationSeconds,
      sets: sets,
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
          _selectedStrengthExerciseKey = null;
          _categoryId = null;
          _strengthBodyPartResetCount++;
          _strengthExerciseResetCount++;
          _durationMinutes.clear();
          _updatingManualSetControllers = true;
          try {
            for (final set in _sets) {
              _disposeManualSetControllers(set);
            }
            _sets
              ..clear()
              ..add(_createManualSetControllers());
          } finally {
            _updatingManualSetControllers = false;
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

  Widget _manualLogCard(ThemeData theme) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final showIcons = constraints.maxWidth >= 340 || textScale < 1.5;
              return SegmentedButton<_WorkoutLogMode>(
                key: const Key('workout_log_mode_toggle'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: _WorkoutLogMode.strength,
                    icon: showIcons
                        ? const Icon(Icons.fitness_center_outlined)
                        : null,
                    label: const Text(
                      'Strength',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment(
                    value: _WorkoutLogMode.cardio,
                    icon: showIcons
                        ? const Icon(Icons.directions_run_outlined)
                        : null,
                    label: const Text(
                      'Cardio',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (selection) => setState(() {
                  _mode = selection.first;
                }),
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
          if (_mode == _WorkoutLogMode.strength)
            ..._manualStrengthFormContent(theme)
          else
            ..._inlineCardioFormContent(theme),
        ],
      ),
    ),
  );

  List<Widget> _manualStrengthFormContent(ThemeData theme) {
    final estimatedDurationSeconds = _estimateManualDurationSeconds();
    final surfaces = theme.extension<AppSurfaceColors>();
    return [
      const SectionHeader(
        title: 'Strength exercise',
        subtitle: 'Record one completed exercise and the sets you performed.',
      ),
      const SizedBox(height: AppSpacing.md),
      if (_bodyParts.isEmpty)
        const Text('No strength or bodyweight exercises are available.')
      else ...[
        KeyedSubtree(
          key: ValueKey('manual_body_part_reset_$_strengthBodyPartResetCount'),
          child: DropdownButtonFormField<String>(
            key: const Key('manual_body_part'),
            isExpanded: true,
            initialValue: _bodyParts.contains(_categoryId) ? _categoryId : null,
            decoration: const InputDecoration(labelText: 'Body part'),
            items: [
              for (final id in _bodyParts)
                DropdownMenuItem(value: id, child: Text(_categoryLabel(id))),
            ],
            onChanged: (value) {
              if (value == null || !_bodyParts.contains(value)) return;
              setState(() {
                _categoryId = value;
                _selectedStrengthExerciseKey = null;
                _strengthExerciseResetCount++;
              });
            },
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        KeyedSubtree(
          key: ValueKey('manual_exercise_reset_$_strengthExerciseResetCount'),
          child: DropdownButtonFormField<String>(
            key: const Key('manual_exercise'),
            isExpanded: true,
            isDense: !_usesStackedExerciseOption(context),
            itemHeight: null,
            initialValue: _exercise == null
                ? null
                : _exerciseSelectionKey(_exercise!),
            decoration: InputDecoration(
              labelText: 'Exercise',
              helperText: _loadingExercises
                  ? 'Loading custom exercises…'
                  : _exercise?.source == ExerciseSource.custom
                  ? 'Custom exercise from your library'
                  : _exercise != null
                  ? 'Built-in library exercise'
                  : 'Select a built-in or custom exercise from your library.',
            ),
            items: [
              for (final exercise in _filteredExercises)
                DropdownMenuItem<String>(
                  value: _exerciseSelectionKey(exercise),
                  child: _ExerciseDropdownOption(exercise: exercise),
                ),
            ],
            onChanged: (value) =>
                setState(() => _selectedStrengthExerciseKey = value),
          ),
        ),
        if (!_loadingExercises && _customExercisesError != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _InlineErrorNotice(
            key: const Key('workout_log_custom_exercise_error'),
            retryKey: const Key('workout_log_custom_exercise_retry'),
            message: _customExercisesError!,
            onRetry: _loadCustomExercises,
          ),
        ],
        if (widget.onLibraryPressed != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('strength_manage_in_library'),
              onPressed: widget.onLibraryPressed,
              icon: const Icon(Icons.library_books_outlined, size: 18),
              label: const Text('Create or edit exercises in Library'),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        const SectionHeader(
          title: 'Completed sets',
          subtitle: 'Enter the actual repetitions and weight for each set.',
        ),
        const SizedBox(height: AppSpacing.sm),
        DropdownButtonFormField<WeightUnit>(
          key: const Key('manual_weight_unit'),
          isExpanded: true,
          initialValue: _unit,
          decoration: const InputDecoration(labelText: 'Weight unit'),
          items: const [
            DropdownMenuItem(value: WeightUnit.kg, child: Text('kg')),
            DropdownMenuItem(value: WeightUnit.lb, child: Text('lb')),
          ],
          onChanged: _changeUnit,
        ),
        const SizedBox(height: AppSpacing.sm),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < _sets.length; index++)
                Padding(
                  key: ObjectKey(_sets[index]),
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _ManualSetFields(
                    key: Key('manual_set_group_$index'),
                    index: index,
                    repetitions: _sets[index].repetitions,
                    weight: _sets[index].weight,
                    unit: _unit,
                    onRemove: _sets.length > 1 ? () => _removeSet(index) : null,
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('manual_add_set'),
                  onPressed: _sets.length >= maxManualWorkoutSetCount
                      ? null
                      : _addSet,
                  icon: const Icon(Icons.add),
                  label: const Text('Add set'),
                ),
              ),
              if (_sets.length >= maxManualWorkoutSetCount) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Maximum of $maxManualWorkoutSetCount sets reached.',
                  key: const Key('manual_set_limit_note'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Container(
                key: const Key('manual_estimated_duration'),
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: surfaces?.raised ?? theme.colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.schedule_outlined,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Estimated Duration',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            estimatedDurationSeconds == null
                                ? 'Enter valid sets to estimate'
                                : '~${_duration(estimatedDurationSeconds)}',
                            key: const Key('manual_estimated_duration_value'),
                            style: estimatedDurationSeconds == null
                                ? theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  )
                                : AppTypography.metricCompact(theme.brightness),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Approximate estimate based on your sets, repetitions, and weights — not an actual timer measurement.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppActionButton(
          key: const Key('save_manual_workout'),
          label: _saving ? 'Saving exercise…' : 'Save completed exercise',
          leadingIcon: Icons.save_outlined,
          onPressed: widget.sessions == null ? null : _save,
          isLoading: _saving,
          expand: true,
        ),
        if (widget.sessions == null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(
              'Workout logging is unavailable until services are configured.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    ];
  }

  int? _readCardioDurationSeconds() {
    final hours = int.tryParse(
      _cardioHours.text.trim().isEmpty ? '0' : _cardioHours.text.trim(),
    );
    final minutes = int.tryParse(
      _cardioMinutes.text.trim().isEmpty ? '0' : _cardioMinutes.text.trim(),
    );
    final seconds = int.tryParse(
      _cardioSeconds.text.trim().isEmpty ? '0' : _cardioSeconds.text.trim(),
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

  String? _cardioComponentValidator(String? value, String field) {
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

  String? _cardioWholeNumber(String? value, String label, {int? max}) {
    if (value == null || value.trim().isEmpty) return null;
    final parsed = int.tryParse(value.trim());
    if (parsed == null) return 'Enter whole-number $label.';
    if (parsed < 0 || (max != null && parsed > max)) {
      return '$label must be between 0 and ${max ?? maxSafeJavaScriptInteger}.';
    }
    return null;
  }

  Future<void> _saveCardio() async {
    if (_savingCardio) return;
    FocusScope.of(context).unfocus();
    final repository = widget.cardio;
    if (repository == null) {
      setState(
        () => _cardioError =
            'Cardio logging is unavailable until services are configured.',
      );
      return;
    }
    final validForm = _cardioFormKey.currentState?.validate() ?? false;
    final duration = _readCardioDurationSeconds();
    setState(() {
      _cardioDurationError = duration == null || duration <= 0
          ? 'Enter a positive duration.'
          : null;
      _cardioError = null;
    });
    if (!validForm || duration == null || duration <= 0) return;

    final distanceText = _cardioDistance.text.trim();
    final caloriesText = _cardioCalories.text.trim();
    final selectedOption = _selectedCardioOption();
    final selectedExercise = selectedOption.exercise;
    final resolvedType = selectedOption.activityType;
    final CardioActivityDraft draft;
    try {
      draft = CardioActivityDraft(
        activityType: resolvedType,
        activityAt: DateTime.now().toUtc(),
        durationSeconds: duration,
        distanceKm: distanceText.isEmpty ? null : double.parse(distanceText),
        caloriesBurnedKcal: caloriesText.isEmpty
            ? null
            : int.parse(caloriesText),
        title: _cardioTitle.text,
        notes: _cardioNotes.text,
        exerciseReference: selectedExercise == null
            ? null
            : WorkoutExerciseReference(
                exerciseId: selectedExercise.id,
                isCustom: selectedExercise.source == ExerciseSource.custom,
                ownerUserId: selectedExercise.ownerUserId,
              ),
        exerciseNameSnapshot: selectedExercise?.name,
      );
    } on CardioValidationException {
      setState(
        () => _cardioError = 'Review the cardio activity values and try again.',
      );
      return;
    }

    setState(() => _savingCardio = true);
    final result = await repository.create(draft);
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<CardioActivity>(:final value):
        _cardioFormKey.currentState?.reset();
        setState(() {
          _savingCardio = false;
          _cardioSelectionKey = _defaultCardioSelectionKey;
          _cardioResetCount++;
          _cardioHours.text = '0';
          _cardioMinutes.text = '0';
          _cardioSeconds.text = '0';
          _cardioDistance.clear();
          _cardioCalories.clear();
          _cardioTitle.clear();
          _cardioNotes.clear();
          _cardioDurationError = null;
          _cardioError = null;
        });
        final displayLabel =
            value.exerciseNameSnapshot ?? value.activityType.label;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cardio activity logged · $displayLabel (${_duration(value.durationSeconds)})',
            ),
          ),
        );
        await Future.wait([_refreshSummaries(), _loadRecent()]);
      case CardioFailure<CardioActivity>(:final kind):
        final message = _cardioFailureMessage(kind);
        setState(() {
          _savingCardio = false;
          _cardioError = message;
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  String _cardioActivityHelperText(_CardioActivityOption selectedOption) {
    if (_loadingExercises) {
      return 'Loading custom cardio exercises…';
    }
    final selectedExercise = selectedOption.exercise;
    if (selectedExercise != null) {
      final sourceLabel = selectedExercise.source == ExerciseSource.custom
          ? 'Custom'
          : 'Built-in';
      return '$sourceLabel library exercise · "${selectedExercise.name}".';
    }
    if (selectedOption.activityType == CardioActivityType.other) {
      return 'Quick-log fallback for unlisted or one-off cardio activities.';
    }
    return 'Quick-log activity without a linked library exercise.';
  }

  List<Widget> _inlineCardioFormContent(ThemeData theme) {
    final cardioAvailable = widget.cardio != null;
    final options = _cardioActivityOptions();
    final selectedOption = _selectedCardioOption(options);
    return [
      const SectionHeader(
        title: 'Cardio activity',
        subtitle: 'Choose a cardio activity or an exercise from your library.',
      ),
      const SizedBox(height: AppSpacing.md),
      Form(
        key: _cardioFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyedSubtree(
              key: ValueKey('cardio_type_reset_$_cardioResetCount'),
              child: DropdownButtonFormField<String>(
                key: const Key('inline_cardio_activity_type'),
                isExpanded: true,
                isDense: !_usesStackedExerciseOption(context),
                itemHeight: null,
                initialValue: selectedOption.selectionKey,
                decoration: InputDecoration(
                  labelText: 'Cardio Activity',
                  helperText: _cardioActivityHelperText(selectedOption),
                ),
                selectedItemBuilder: (context) {
                  final stacked = _usesStackedExerciseOption(context);
                  return [
                    for (final option in options)
                      option.exercise?.source == ExerciseSource.custom
                          ? _CardioCustomExerciseOption(
                              name: option.label,
                              disambiguator: option.disambiguator,
                              singleLine: !stacked,
                            )
                          : Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                option.label,
                                maxLines: stacked ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                  ];
                },
                items: [
                  for (final option in options)
                    DropdownMenuItem<String>(
                      value: option.selectionKey,
                      child: option.exercise?.source == ExerciseSource.custom
                          ? _CardioCustomExerciseOption(
                              name: option.label,
                              disambiguator: option.disambiguator,
                            )
                          : Text(
                              option.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                ],
                onChanged: _savingCardio
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _cardioSelectionKey = value);
                        }
                      },
              ),
            ),
            if (!_loadingExercises && _customExercisesError != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _InlineErrorNotice(
                key: const Key('workout_log_custom_exercise_error'),
                retryKey: const Key('workout_log_custom_exercise_retry'),
                message: _customExercisesError!,
                onRetry: _loadCustomExercises,
              ),
            ],
            if (widget.onLibraryPressed != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('cardio_manage_in_library'),
                  onPressed: widget.onLibraryPressed,
                  icon: const Icon(Icons.library_books_outlined, size: 18),
                  label: const Text('Create or edit exercises in Library'),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Text('Duration', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(14);
                final stacked = constraints.maxWidth < 360 || textScale > 18;
                final hoursField = _inlineCardioDurationField(
                  key: const Key('inline_cardio_duration_hours'),
                  controller: _cardioHours,
                  label: 'Hours',
                  validator: (value) =>
                      _cardioComponentValidator(value, 'hours'),
                );
                final minutesField = _inlineCardioDurationField(
                  key: const Key('inline_cardio_duration_minutes'),
                  controller: _cardioMinutes,
                  label: 'Minutes',
                  validator: (value) =>
                      _cardioComponentValidator(value, 'minutes'),
                );
                final secondsField = _inlineCardioDurationField(
                  key: const Key('inline_cardio_duration_seconds'),
                  controller: _cardioSeconds,
                  label: 'Seconds',
                  validator: (value) =>
                      _cardioComponentValidator(value, 'seconds'),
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
                  crossAxisAlignment: CrossAxisAlignment.start,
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
            if (_cardioDurationError != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  _cardioDurationError!,
                  key: const Key('inline_cardio_duration_error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(14);
                final stacked = constraints.maxWidth < 460 || textScale > 18;
                final caloriesField = TextFormField(
                  key: const Key('inline_cardio_calories'),
                  controller: _cardioCalories,
                  enabled: !_savingCardio,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Calories burned (kcal, optional)',
                    helperText: 'Enter a value only when manually recorded.',
                  ),
                  validator: (value) => _cardioWholeNumber(
                    value,
                    'calories',
                    max: _maxCardioCalories,
                  ),
                );
                final distanceField = TextFormField(
                  key: const Key('inline_cardio_distance_km'),
                  controller: _cardioDistance,
                  enabled: !_savingCardio,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Distance (km, optional)',
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) return null;
                    final parsed = double.tryParse(value.trim());
                    if (parsed == null || !parsed.isFinite) {
                      return 'Enter a finite distance in kilometers.';
                    }
                    if (parsed < 0) return 'Distance cannot be negative.';
                    return null;
                  },
                );
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      caloriesField,
                      const SizedBox(height: AppSpacing.sm),
                      distanceField,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: caloriesField),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: distanceField),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              key: const Key('inline_cardio_title'),
              controller: _cardioTitle,
              enabled: !_savingCardio,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Title (optional)',
                hintText: 'For example, Morning run',
              ),
              validator: (value) => (value?.trim().length ?? 0) > 100
                  ? 'Title must be 100 characters or fewer.'
                  : null,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              key: const Key('inline_cardio_notes'),
              controller: _cardioNotes,
              enabled: !_savingCardio,
              minLines: 2,
              maxLines: 3,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
              validator: (value) => (value?.trim().length ?? 0) > 1000
                  ? 'Notes must be 1000 characters or fewer.'
                  : null,
            ),
            if (_cardioError != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _cardioError!,
                key: const Key('inline_cardio_error'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            AppActionButton(
              key: const Key('save_inline_cardio'),
              label: _savingCardio
                  ? 'Saving activity…'
                  : 'Save cardio activity',
              leadingIcon: Icons.save_outlined,
              onPressed: cardioAvailable && !_savingCardio ? _saveCardio : null,
              isLoading: _savingCardio,
              expand: true,
            ),
            if (!cardioAvailable)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  'Cardio logging is unavailable until services are configured.',
                  key: const Key('inline_cardio_unavailable'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
  }

  Widget _inlineCardioDurationField({
    required Key key,
    required TextEditingController controller,
    required String label,
    required String? Function(String?) validator,
  }) => TextFormField(
    key: key,
    controller: controller,
    enabled: !_savingCardio,
    keyboardType: TextInputType.number,
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(labelText: label),
    validator: validator,
  );

  Widget _templateBatchCard(ThemeData theme) {
    final template = widget.template!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: 'Log from Template',
              prominent: true,
              subtitle: template.name,
              metadata: template.description,
            ),
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'This saves a manually recorded completed workout. Planned values are reference only; enter the actual sets you performed. No workout timer or automatic set completion is used.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SectionHeader(
              title: 'Planned exercise sequence',
              metadata:
                  '${template.exercises.length} ${template.exercises.length == 1 ? 'exercise' : 'exercises'} · plan only',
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
                child: _templateHasLoadError
                    ? _InlineErrorNotice(
                        key: const Key('template_custom_exercise_error'),
                        retryKey: const Key('workout_log_custom_exercise_retry'),
                        message: _templateError!,
                        onRetry: _loadCustomExercises,
                      )
                    : Text(
                        _templateError!,
                        key: const Key('template_log_error'),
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
            AppActionButton(
              key: const Key('save_template_workout'),
              onPressed:
                  widget.sessions == null ||
                      _templateError != null ||
                      _templateEntries.isEmpty
                  ? null
                  : _saveTemplate,
              label: _saving ? 'Saving…' : 'Save completed workout',
              leadingIcon: Icons.save_outlined,
              isLoading: _saving,
              expand: true,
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
            SectionHeader(
              title:
                  '${index + 1}. ${entry.exercise?.name ?? (plan.exercise.isCustom ? (_customExercisesError != null ? 'Custom exercise (could not load)' : 'Unavailable custom exercise') : 'Unavailable built-in exercise')}',
              prominent: true,
              subtitle: entry.exercise == null
                  ? 'Exercise details are unavailable; saved planned values are preserved.'
                  : [
                      if (entry.exercise!.type == ExerciseType.cardio) 'Cardio',
                      entry.exercise!.source == ExerciseSource.custom
                          ? 'Custom'
                          : 'Built-in',
                      for (final category in widget.exercises.categories)
                        if (category.id == entry.exercise!.categoryId)
                          category.displayName,
                      if (entry.exercise!.primaryMuscles.isNotEmpty)
                        entry.exercise!.primaryMuscles.join(', '),
                    ].join(' · '),
            ),
            const SizedBox(height: AppSpacing.xs),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadii.compact),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Text(
                  'Planned only · $plannedDetails',
                  key: Key('template_plan_only_$index'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            if (entry.exercise?.type == ExerciseType.cardio) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Cardio exercise · log this activity separately in the Cardio mode of Log Workout.',
                key: Key('template_cardio_exercise_note_$index'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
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
            if (entry.exercise?.type != ExerciseType.cardio)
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

  Future<void> _openCardioDetails(CardioActivity activity) async {
    final repository = widget.cardio;
    if (repository == null) return;
    final result = await Navigator.of(context)
        .push<CardioActivityDetailsResult>(
          MaterialPageRoute<CardioActivityDetailsResult>(
            builder: (_) => CardioActivityDetailsPage(
              repository: repository,
              activityId: activity.id,
            ),
          ),
        );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.deleted
              ? 'Cardio activity deleted.'
              : 'Cardio activity updated.',
        ),
      ),
    );
    await Future.wait([_refreshSummaries(), _loadRecent()]);
  }

  Future<void> _openStrengthDetails(WorkoutSession session) async {
    final sessions = widget.sessions;
    final sets = widget.sets;
    if (sessions == null || sets == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutSessionDetailsPage(
          sessionId: session.id,
          sessions: sessions,
          sets: sets,
          exercises: widget.exercises,
        ),
      ),
    );
    if (!mounted) return;
    await Future.wait([_refreshSummaries(), _loadRecent()]);
  }

  Widget _buildRecentWorkoutLogsSection(ThemeData theme) {
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final hasAnyError = _strengthLogsError != null || _cardioLogsError != null;
    final partialErrorMessage = switch ((
      _strengthLogsError,
      _cardioLogsError,
    )) {
      (final s?, final c?) when s.isNotEmpty && c.isNotEmpty =>
        'Recent workout logs could not be loaded.',
      (final s?, null) when s.isNotEmpty =>
        _recentLogs.isEmpty ? 'Strength workout logs could not be loaded.' : 'Strength workout logs could not be loaded. Showing available cardio activities.',
      (null, final c?) when c.isNotEmpty =>
        _recentLogs.isEmpty ? 'Cardio activities could not be loaded.' : 'Cardio activities could not be loaded. Showing available strength logs.',
      _ => null,
    };

    return Column(
      key: const Key('recent_workout_logs_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(
          key: Key('recent_workout_logs_header'),
          title: 'Recent Workout Logs',
          subtitle: 'Your saved strength and cardio activities, newest first.',
        ),
        if (_loadingHistory) ...[
          const SizedBox(height: AppSpacing.sm),
          const ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(AppRadii.pill)),
            child: LinearProgressIndicator(
              key: Key('recent_workout_logs_loading'),
              semanticsLabel: 'Loading recent workout logs',
            ),
          ),
        ],
        if (!_loadingHistory && partialErrorMessage != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _InlineErrorNotice(
            key: Key(
              _recentLogs.isEmpty
                  ? 'recent_workout_logs_error'
                  : 'recent_workout_logs_partial_error',
            ),
            message: partialErrorMessage,
            onRetry: _loadRecent,
          ),
        ],
        if (!_loadingHistory && !hasAnyError && _recentLogs.isEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Card(
            key: const Key('recent_workout_logs_empty'),
            color: surfaces?.raised ?? colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: AppSizes.compactIconWell,
                    height: AppSizes.compactIconWell,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: surfaces?.selected ?? colors.primaryContainer,
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: Icon(
                      Icons.event_note_outlined,
                      size: 20,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'No workout logs yet',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Your completed strength and cardio activities will appear here.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else
          for (var index = 0; index < _recentLogs.length; index++)
            _RecentWorkoutLogCard(
              key: Key('recent_workout_log_$index'),
              item: _recentLogs[index],
              onTap: switch (_recentLogs[index]) {
                _RecentStrengthWorkoutLog(:final session) =>
                  widget.sessions != null && widget.sets != null
                      ? () => _openStrengthDetails(session)
                      : null,
                _RecentCardioWorkoutLog(:final activity) =>
                  widget.cardio != null
                      ? () => _openCardioDetails(activity)
                      : null,
              },
              onDelete: switch (_recentLogs[index]) {
                _RecentStrengthWorkoutLog(:final session) =>
                  widget.sessions != null ? () => _delete(session) : null,
                _RecentCardioWorkoutLog() => null,
              },
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomScrollView(
      key: const Key('workout_logging_scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            widget.sectionSwitcher == null ? AppSpacing.sm : AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 840),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.sectionSwitcher != null) ...[
                      widget.sectionSwitcher!,
                      const SizedBox(height: AppSpacing.md),
                    ],
                    const SectionHeader(
                      title: 'Log Workout',
                      prominent: true,
                      subtitle: 'Record your completed exercise, track your performance, and keep your workout history up to date.',
                      key: Key('manual_workout_heading'),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _ActivitySummary(
                      daily: _daily,
                      weekly: _weekly,
                      loadingDaily: _loadingDaily,
                      loadingWeekly: _loadingWeekly,
                      dailyError: _dailyError,
                      weeklyError: _weeklyError,
                      onRetry: _handleManualSummaryRefresh,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (widget.template == null)
                      _manualLogCard(theme)
                    else
                      _templateBatchCard(theme),
                    const SizedBox(height: AppSpacing.lg),
                    _buildRecentWorkoutLogsSection(theme),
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
    required this.dailyError,
    required this.weeklyError,
    required this.onRetry,
  });

  final HomeDashboardDailySummary? daily;
  final HomeDashboardWeeklySummary? weekly;
  final bool loadingDaily;
  final bool loadingWeekly;
  final String? dailyError;
  final String? weeklyError;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final isDark = theme.brightness == Brightness.dark;
    final isLoading = loadingDaily || loadingWeekly;
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final workout = daily?.workouts;
    final summary =
        workout is HomeDashboardAvailable<HomeDashboardWorkoutSummary>
        ? workout.value
        : null;
    final strengthCountSection = summary?.completedStrengthSessions;
    final strengthCount = strengthCountSection is HomeDashboardAvailable<int>
        ? strengthCountSection.value
        : null;
    final latestNameSection = summary?.recentStrengthWorkoutName;
    final latestName = latestNameSection is HomeDashboardAvailable<String?>
        ? latestNameSection.value
        : null;
    final cardioSection = summary?.cardio;
    final cardioSummary =
        cardioSection is HomeDashboardAvailable<CardioAnalytics>
        ? cardioSection.value
        : null;
    final cardioCount = cardioSummary?.activityCount;

    int? strengthSeconds;
    int? cardioSeconds;
    var strengthDurationUnavailable = summary == null;
    var cardioDurationUnavailable = summary == null;
    if (summary != null) {
      final strengthDuration = summary.completedStrengthDurationSeconds;
      if (strengthDuration is HomeDashboardAvailable<int?>) {
        strengthSeconds = strengthDuration.value;
      } else {
        strengthDurationUnavailable = true;
      }
      if (cardioSection is HomeDashboardAvailable<CardioAnalytics>) {
        cardioSeconds = cardioSection.value.durationSeconds;
      } else {
        cardioDurationUnavailable = true;
      }
    }
    if (strengthCount == 0) strengthSeconds = 0;

    final dailyPartialUnavailable =
        !loadingDaily &&
        daily != null &&
        dailyError == null &&
        (strengthCountSection is! HomeDashboardAvailable<int> ||
            cardioSection is! HomeDashboardAvailable<CardioAnalytics>);

    final noActivities =
        !loadingDaily &&
        dailyError == null &&
        strengthCount == 0 &&
        cardioCount == 0 &&
        strengthCountSection is HomeDashboardAvailable<int> &&
        !strengthCountSection.partial &&
        cardioSection is HomeDashboardAvailable<CardioAnalytics> &&
        !cardioSection.partial;

    final activityDate = daily?.date;
    final dateLabel = activityDate == null
        ? null
        : MaterialLocalizations.of(context).formatMediumDate(
            DateTime(activityDate.year, activityDate.month, activityDate.day),
          );
    final dailyTotal = strengthSeconds == null || cardioSeconds == null
        ? null
        : strengthSeconds + cardioSeconds;

    final strengthDurationLabel = strengthSeconds == null
        ? (strengthDurationUnavailable ? 'Unavailable' : 'Not recorded')
        : strengthCount == 0
        ? 'No activity'
        : _duration(strengthSeconds);
    final cardioDurationLabel = cardioSeconds == null
        ? (cardioDurationUnavailable ? 'Unavailable' : 'Not recorded')
        : cardioCount == 0
        ? 'No activity'
        : _duration(cardioSeconds);
    final combinedDurationLabel = dailyTotal == null
        ? (strengthDurationUnavailable || cardioDurationUnavailable
              ? 'Unavailable'
              : 'Not recorded')
        : noActivities
        ? 'No activity'
        : _duration(dailyTotal);

    final cardioEntries =
        cardioSummary?.byType
            .where((entry) => entry.activityCount > 0)
            .toList(growable: false) ??
        const <CardioActivityTypeAnalytics>[];

    final strengthColor = colors.primary;
    final strengthContainer = colors.primaryContainer;
    final cardioColor = isDark ? colors.tertiary : AppColors.deepCoral;
    final cardioContainer = isDark
        ? colors.tertiaryContainer
        : AppColors.deepCoral.withValues(alpha: 0.12);

    return FeatureSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Today’s activity', style: theme.textTheme.titleLarge),
                    if (dateLabel != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        dateLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              IconButton(
                key: const Key('refresh_today_activity'),
                onPressed: isLoading ? null : onRetry,
                tooltip: isLoading
                    ? 'Refreshing activity summaries'
                    : 'Refresh activity summaries',
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (isLoading) ...[
            const SizedBox(height: AppSpacing.sm),
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(AppRadii.pill)),
              child: LinearProgressIndicator(
                key: Key('today_activity_loading'),
                semanticsLabel: 'Loading activity summaries',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Text('Completed activities', style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            'Your completed workouts and cardio activities for today.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (loadingDaily && daily == null)
            Text(
              'Loading today’s activity…',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else if (dailyError != null && daily == null)
            _InlineErrorNotice(
              key: const Key('today_activity_daily_error'),
              message: dailyError!,
              onRetry: isLoading ? null : onRetry,
            )
          else if (noActivities)
            Container(
              key: const Key('today_activity_empty'),
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: surfaces?.raised ?? colors.surfaceContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.event_note_outlined,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'No completed strength workouts or cardio activities recorded today.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            if (dailyError != null) ...[
              _InlineErrorNotice(
                key: const Key('today_activity_daily_error'),
                message: dailyError!,
                onRetry: isLoading ? null : onRetry,
              ),
              const SizedBox(height: AppSpacing.sm),
            ] else if (dailyPartialUnavailable) ...[
              _InlineErrorNotice(
                key: const Key('today_activity_partial_error'),
                message: 'Some activity data could not be loaded.',
                onRetry: isLoading ? null : onRetry,
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                final strengthCard = _ActivityCountCard(
                  label: 'Strength workouts',
                  value: strengthCount?.toString() ?? 'Unavailable',
                  supportingText: strengthCount == null
                      ? 'Workout records unavailable.'
                      : strengthCount == 0
                      ? 'None logged today.'
                      : latestName == null
                      ? 'Completed today.'
                      : 'Latest: $latestName',
                  icon: Icons.fitness_center_outlined,
                  iconColor: strengthColor,
                  iconBackground: strengthContainer,
                );
                final cardioCard = _ActivityCountCard(
                  label: 'Cardio activities',
                  value: cardioCount?.toString() ?? 'Unavailable',
                  supportingText: cardioCount == null
                      ? 'Cardio records unavailable.'
                      : cardioCount == 0
                      ? 'None logged today.'
                      : 'Completed today.',
                  icon: Icons.directions_run_outlined,
                  iconColor: cardioColor,
                  iconBackground: cardioContainer,
                );
                final sideBySide =
                    constraints.maxWidth >= 460 && textScale < 1.5;
                if (sideBySide) {
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: strengthCard),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: cardioCard),
                      ],
                    ),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    strengthCard,
                    const SizedBox(height: AppSpacing.sm),
                    cardioCard,
                  ],
                );
              },
            ),
            if (cardioEntries.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text('Cardio by type', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              for (final (index, entry) in cardioEntries.indexed)
                TimelineRow(
                  title: entry.activityType.label,
                  metadata:
                      '${entry.activityCount} ${entry.activityCount == 1 ? 'activity' : 'activities'} · ${_duration(entry.durationSeconds)}',
                  leading: Icon(
                    Icons.directions_run_outlined,
                    color: cardioColor,
                    size: 20,
                  ),
                  isLast: index == cardioEntries.length - 1,
                ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text('Recorded duration', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final strengthTile = _DurationTile(
                  label: 'Strength',
                  value: strengthDurationLabel,
                );
                final cardioTile = _DurationTile(
                  label: 'Cardio',
                  value: cardioDurationLabel,
                );
                final combinedTile = _DurationTile(
                  label: 'Combined recorded duration',
                  value: combinedDurationLabel,
                  emphasized: true,
                );
                if (constraints.maxWidth >= 600 && textScale < 1.5) {
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: strengthTile),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: cardioTile),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: combinedTile),
                      ],
                    ),
                  );
                }
                if (constraints.maxWidth >= 320 && textScale < 1.5) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: strengthTile),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(child: cardioTile),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      combinedTile,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    strengthTile,
                    const SizedBox(height: AppSpacing.sm),
                    cardioTile,
                    const SizedBox(height: AppSpacing.sm),
                    combinedTile,
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Today by activity', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                _Legend(color: strengthColor, label: 'Recorded strength'),
                _Legend(color: cardioColor, label: 'Recorded cardio'),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _DailyBars(
              strength: strengthSeconds,
              cardio: cardioSeconds,
              strengthCount: strengthCount,
              cardioCount: cardioCount,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Includes logged cardio and manually entered strength duration.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Divider(
            height: 1,
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: AppSpacing.md),
          Text('This week', style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            'Recorded activity duration by day',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (loadingWeekly && weekly == null)
            Text(
              'Loading weekly activity…',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else if (weeklyError != null && weekly == null)
            _InlineErrorNotice(
              key: const Key('today_activity_weekly_error'),
              message: weeklyError!,
              onRetry: isLoading ? null : onRetry,
            )
          else if (weekly != null) ...[
            if (weeklyError != null) ...[
              _InlineErrorNotice(
                key: const Key('today_activity_weekly_error'),
                message: weeklyError!,
                onRetry: isLoading ? null : onRetry,
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            _WeeklyBars(days: weekly!.days),
          ],
        ],
      ),
    );
  }
}

class _ActivityCountCard extends StatelessWidget {
  const _ActivityCountCard({
    required this.label,
    required this.value,
    required this.supportingText,
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
  });

  final String label;
  final String value;
  final String supportingText;
  final IconData icon;
  final Color iconColor;
  final Color iconBackground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    return Semantics(
      container: true,
      label: '$label: $value. $supportingText',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: surfaces?.raised ?? colors.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox.square(
                    dimension: 32,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: iconBackground,
                        borderRadius: BorderRadius.circular(AppRadii.compact),
                      ),
                      child: Icon(icon, size: 18, color: iconColor),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(value, style: AppTypography.metricMedium(theme.brightness)),
              const SizedBox(height: AppSpacing.xs),
              Text(
                supportingText,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DurationTile extends StatelessWidget {
  const _DurationTile({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final background = emphasized
        ? colors.primaryContainer
        : surfaces?.raised ?? colors.surfaceContainer;
    final labelColor = emphasized
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;
    final valueColor = emphasized
        ? colors.onPrimaryContainer
        : colors.onSurface;
    return Semantics(
      container: true,
      label: '$label: $value',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(color: labelColor),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                value,
                style:
                    (emphasized
                            ? AppTypography.metricMedium(theme.brightness)
                            : AppTypography.metricCompact(theme.brightness))
                        .copyWith(color: valueColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineErrorNotice extends StatelessWidget {
  const _InlineErrorNotice({
    required this.message,
    required this.onRetry,
    this.retryKey,
    super.key,
  });

  final String message;
  final VoidCallback? onRetry;
  final Key? retryKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 18,
                color: colors.onErrorContainer,
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          TextButton.icon(
            key: retryKey,
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: colors.onErrorContainer,
              visualDensity: VisualDensity.compact,
            ),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _DailyBars extends StatelessWidget {
  const _DailyBars({
    required this.strength,
    required this.cardio,
    required this.strengthCount,
    required this.cardioCount,
  });

  final int? strength;
  final int? cardio;
  final int? strengthCount;
  final int? cardioCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final items = [
      (
        label: 'Strength',
        seconds: strength,
        count: strengthCount,
        color: colors.primary,
      ),
      (
        label: 'Cardio',
        seconds: cardio,
        count: cardioCount,
        color: theme.brightness == Brightness.dark
            ? colors.tertiary
            : AppColors.deepCoral,
      ),
    ];
    final maxValue = items
        .map((item) => item.seconds)
        .whereType<int>()
        .fold<int>(1, (a, b) => a > b ? a : b);
    return Column(
      key: const Key('today_daily_bars'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < items.length; index++) ...[
          if (index > 0) const SizedBox(height: AppSpacing.sm),
          Builder(
            builder: (context) {
              final item = items[index];
              final valueText = item.seconds == null
                  ? 'Unavailable'
                  : item.count == 0
                  ? 'No activity'
                  : _duration(item.seconds!);
              final fraction = item.seconds == null || item.count == 0
                  ? 0.0
                  : item.seconds! / maxValue;
              return Semantics(
                label: '${item.label} recorded duration: $valueText',
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.label,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            valueText,
                            style: AppTypography.metricSmall(theme.brightness),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadii.compact),
                        child: LinearProgressIndicator(
                          minHeight: 10,
                          value: fraction,
                          backgroundColor: colors.surfaceContainerHighest,
                          color: item.color,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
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
    final colors = theme.colorScheme;
    final maximum = days
        .map(
          (day) =>
              (day.strengthDurationSeconds ?? 0) +
              (day.cardioDurationSeconds ?? 0),
        )
        .fold<int>(1, (a, b) => a > b ? a : b);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return SizedBox(
      key: const Key('today_weekly_bars'),
      height: (116 * scale).toDouble(),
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
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                unavailable ? '—' : _compactDuration(total),
                                maxLines: 1,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: unavailable
                                      ? colors.onSurfaceVariant
                                      : colors.onSurface,
                                ),
                              ),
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
                                      color: colors.primary,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _weekday(day.date),
                                maxLines: 1,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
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

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _ManualSetFields extends StatelessWidget {
  const _ManualSetFields({
    required this.index,
    required this.repetitions,
    required this.weight,
    required this.unit,
    this.onRemove,
    super.key,
  });

  final int index;
  final TextEditingController repetitions;
  final TextEditingController weight;
  final WeightUnit unit;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 340;
        final fields = [
          TextFormField(
            key: Key('manual_set_reps_$index'),
            controller: repetitions,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Repetitions',
              suffixText: 'reps',
            ),
            validator: _positiveInteger,
          ),
          TextFormField(
            key: Key('manual_set_weight_$index'),
            controller: weight,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Weight',
              suffixText: unit.name,
            ),
            validator: (value) => _weightValidator(value, unit: unit),
          ),
        ];
        return Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Set ${index + 1}',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  if (onRemove != null)
                    IconButton(
                      key: Key('manual_set_remove_$index'),
                      tooltip: 'Remove Set ${index + 1}',
                      onPressed: onRemove,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              if (narrow) ...[
                fields[0],
                const SizedBox(height: AppSpacing.sm),
                fields[1],
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: fields[0]),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: fields[1]),
                  ],
                ),
            ],
          ),
        );
      },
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

String _cardioFailureMessage(CardioFailureKind kind) => switch (kind) {
  CardioFailureKind.unauthenticated =>
    'Sign in again before saving cardio activities.',
  CardioFailureKind.permissionDenied || CardioFailureKind.ownershipMismatch =>
    'Your account changed. Reopen Cardio to continue.',
  CardioFailureKind.notFound => 'This cardio activity is no longer available.',
  CardioFailureKind.invalidData =>
    'Review the cardio activity values and try again.',
  CardioFailureKind.conflict =>
    'This activity changed elsewhere. Please try again.',
  CardioFailureKind.unavailable || CardioFailureKind.unexpected => 'Cardio activities are temporarily unavailable. Your entries are still here; please try again.',
};

String _exerciseSelectionKey(Exercise exercise) =>
    exercise.source == ExerciseSource.custom
    ? 'custom:${exercise.ownerUserId ?? ''}:${exercise.id}'
    : 'builtIn:${exercise.id}';

bool _matchesReference(Exercise candidate, WorkoutExerciseReference ref) =>
    candidate.id == ref.exerciseId &&
    (candidate.source == ExerciseSource.custom) == ref.isCustom &&
    (!ref.isCustom || candidate.ownerUserId == ref.ownerUserId);

String? _builtInCardioIdForType(CardioActivityType type) => switch (type) {
  CardioActivityType.stationaryCycling => 'stationary_bike',
  CardioActivityType.rowing => 'rowing_machine',
  CardioActivityType.jumpRope => 'jump_rope',
  _ => null,
};

CardioActivityType? _defaultCardioTypeForBuiltIn(String exerciseId) =>
    switch (exerciseId) {
      'stationary_bike' => CardioActivityType.stationaryCycling,
      'rowing_machine' => CardioActivityType.rowing,
      'jump_rope' => CardioActivityType.jumpRope,
      _ => null,
    };

String _customExerciseLoadErrorMessage(ExerciseRepositoryFailureKind kind) =>
    switch (kind) {
      ExerciseRepositoryFailureKind.unauthenticated =>
        'Sign in to load custom exercises. Built-in exercises remain available.',
      ExerciseRepositoryFailureKind.permissionDenied =>
        'Custom exercises are not available to this account. Built-in exercises remain available.',
      ExerciseRepositoryFailureKind.ownershipMismatch =>
        'Your session changed. Retry to load custom exercises for the active account.',
      ExerciseRepositoryFailureKind.invalidData =>
        'Some saved custom exercises could not be read. Built-in exercises remain available.',
      ExerciseRepositoryFailureKind.duplicateName =>
        'Duplicate custom exercise names need to be resolved. Built-in exercises remain available.',
      ExerciseRepositoryFailureKind.unavailable ||
      ExerciseRepositoryFailureKind.unexpected =>
        'Custom exercises could not be loaded. Built-in exercises remain available.',
    };

bool _usesStackedExerciseOption(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) >= 1.5;

class _CardioActivityOption {
  const _CardioActivityOption({
    required this.selectionKey,
    required this.label,
    required this.activityType,
    this.exercise,
    this.disambiguator,
  });

  final String selectionKey;
  final String label;
  final CardioActivityType activityType;
  final Exercise? exercise;
  final String? disambiguator;
}

class _CardioCustomExerciseOption extends StatelessWidget {
  const _CardioCustomExerciseOption({
    required this.name,
    this.disambiguator,
    this.singleLine = false,
  });

  final String name;
  final String? disambiguator;
  final bool singleLine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = Text(
      'Custom',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.primary,
      ),
    );
    if (singleLine) {
      return Row(
        children: [
          Expanded(
            child: disambiguator == null
                ? Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)
                : Text.rich(
                    TextSpan(
                      text: name,
                      children: [
                        TextSpan(
                          text: ' · $disambiguator',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          const SizedBox(width: AppSpacing.xs),
          badge,
        ],
      );
    }
    final secondary = disambiguator == null
        ? null
        : Text(
            disambiguator!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          );
    if (_usesStackedExerciseOption(context)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
          ?secondary,
          badge,
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: secondary == null
              ? Text(name, maxLines: 2, overflow: TextOverflow.ellipsis)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
                    secondary,
                  ],
                ),
        ),
        const SizedBox(width: AppSpacing.xs),
        badge,
      ],
    );
  }
}

class _ExerciseDropdownOption extends StatelessWidget {
  const _ExerciseDropdownOption({required this.exercise});

  final Exercise exercise;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCustom = exercise.source == ExerciseSource.custom;
    final badge = Text(
      isCustom ? 'Custom' : 'Built-in',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelSmall?.copyWith(
        color: isCustom
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
    );
    if (_usesStackedExerciseOption(context)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            exercise.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          badge,
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            exercise.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        badge,
      ],
    );
  }
}

sealed class _RecentWorkoutLogItem {
  const _RecentWorkoutLogItem();
  DateTime get occurredAt;
  String get id;
}

final class _RecentStrengthWorkoutLog extends _RecentWorkoutLogItem {
  const _RecentStrengthWorkoutLog({required this.session, required this.sets});

  final WorkoutSession session;
  final List<WorkoutSet>? sets;

  @override
  DateTime get occurredAt => session.startedAt;

  @override
  String get id => session.id;
}

final class _RecentCardioWorkoutLog extends _RecentWorkoutLogItem {
  const _RecentCardioWorkoutLog({required this.activity});

  final CardioActivity activity;

  @override
  DateTime get occurredAt => activity.activityAt;

  @override
  String get id => activity.id;
}

class _StrengthLoadResult {
  const _StrengthLoadResult({this.items = const [], this.error});

  final List<_RecentStrengthWorkoutLog> items;
  final String? error;
}

class _CardioLoadResult {
  const _CardioLoadResult({this.items = const [], this.error});

  final List<_RecentCardioWorkoutLog> items;
  final String? error;
}

class _RecentWorkoutLogCard extends StatelessWidget {
  const _RecentWorkoutLogCard({
    required this.item,
    this.onTap,
    this.onDelete,
    super.key,
  });

  final _RecentWorkoutLogItem item;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final isDark = theme.brightness == Brightness.dark;

    final strengthColor = colors.primary;
    final strengthContainer = colors.primaryContainer;
    final cardioColor = isDark ? colors.tertiary : AppColors.deepCoral;
    final cardioContainer = isDark
        ? colors.tertiaryContainer
        : AppColors.deepCoral.withValues(alpha: 0.12);

    final dateTimeLabel = _formatLocalDateTime(context, item.occurredAt);
    final String title;
    final String subtitle;
    final IconData icon;
    final Color accentColor;
    final Color iconBackground;
    final List<({IconData icon, String label})> facts;

    switch (item) {
      case _RecentStrengthWorkoutLog(:final session, :final sets):
        title = session.name;
        subtitle = 'Strength · $dateTimeLabel';
        icon = Icons.fitness_center_outlined;
        accentColor = strengthColor;
        iconBackground = strengthContainer;
        facts = [
          if (sets != null && sets.isNotEmpty) ...[
            (
              icon: Icons.repeat,
              label: '${sets.length} ${sets.length == 1 ? 'set' : 'sets'}',
            ),
            (icon: Icons.replay_outlined, label: _strengthRepsLabel(sets)),
            (
              icon: Icons.fitness_center_outlined,
              label: _strengthWeightLabel(sets),
            ),
          ],
          (
            icon: Icons.schedule_outlined,
            label: _recordedDurationLabel(session),
          ),
        ];
      case _RecentCardioWorkoutLog(:final activity):
        title = activity.displayTitle;
        subtitle = [
          'Cardio',
          ...activity.displayMetadataTags,
          dateTimeLabel,
        ].join(' · ');
        icon = _cardioActivityIcon(activity.activityType);
        accentColor = cardioColor;
        iconBackground = cardioContainer;
        facts = [
          (
            icon: Icons.schedule_outlined,
            label: _cardioDuration(activity.durationSeconds),
          ),
          if (activity.distanceKm != null)
            (
              icon: Icons.straighten,
              label: '${_formatDecimal(activity.distanceKm!)} km',
            ),
          if (activity.caloriesBurnedKcal != null)
            (
              icon: Icons.local_fire_department_outlined,
              label: '${activity.caloriesBurnedKcal} kcal',
            ),
        ];
    }

    final borderRadius = BorderRadius.circular(AppRadii.card);
    return Card(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      color: surfaces?.raised ?? colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: borderRadius),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: AppSizes.compactIconWell,
                      height: AppSizes.compactIconWell,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: iconBackground,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Icon(icon, size: 20, color: accentColor),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onDelete != null || onTap != null) ...[
                      const SizedBox(width: AppSpacing.xs),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (onDelete != null)
                            IconButton(
                              key: Key('recent_strength_delete_${item.id}'),
                              tooltip: 'Delete $title log',
                              onPressed: onDelete,
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.delete_outline),
                            ),
                          if (onTap != null)
                            Icon(
                              Icons.chevron_right,
                              color: colors.onSurfaceVariant,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final fact in facts)
                        _RecentLogFact(icon: fact.icon, label: fact.label),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentLogFact extends StatelessWidget {
  const _RecentLogFact({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: colors.onSurfaceVariant),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

String _formatLocalDateTime(BuildContext context, DateTime value) {
  final local = value.toLocal();
  final localizations = MaterialLocalizations.of(context);
  return '${localizations.formatMediumDate(local)} · '
      '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

String _strengthRepsLabel(List<WorkoutSet> sets) {
  final reps = [for (final set in sets) set.repetitions];
  final total = reps.fold<int>(0, (sum, value) => sum + value);
  final minReps = reps.reduce((a, b) => a < b ? a : b);
  final maxReps = reps.reduce((a, b) => a > b ? a : b);
  if (sets.length == 1) {
    return '$minReps ${minReps == 1 ? 'rep' : 'reps'}';
  }
  if (minReps == maxReps) {
    return '$total reps ($minReps/set)';
  }
  return '$minReps–$maxReps reps ($total total)';
}

String _strengthWeightLabel(List<WorkoutSet> sets) {
  final weights = [for (final set in sets) set.weightKg];
  final minKg = weights.reduce((a, b) => a < b ? a : b);
  final maxKg = weights.reduce((a, b) => a > b ? a : b);
  if (minKg == maxKg) {
    return '${_formatDecimal(minKg)} kg';
  }
  return '${_formatDecimal(minKg)}–${_formatDecimal(maxKg)} kg';
}

String _cardioDuration(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remaining = seconds % 60;
  if (hours > 0) {
    return remaining > 0
        ? '${hours}h ${minutes}m ${remaining}s'
        : '${hours}h ${minutes}m';
  }
  if (minutes > 0) {
    return remaining > 0 ? '${minutes}m ${remaining}s' : '${minutes}m';
  }
  return '${remaining}s';
}

String _formatDecimal(double value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

IconData _cardioActivityIcon(CardioActivityType type) => switch (type) {
  CardioActivityType.running => Icons.directions_run_rounded,
  CardioActivityType.treadmill => Icons.directions_run_outlined,
  CardioActivityType.walking => Icons.directions_walk_rounded,
  CardioActivityType.outdoorCycling => Icons.pedal_bike_rounded,
  CardioActivityType.stationaryCycling => Icons.directions_bike_rounded,
  CardioActivityType.swimming => Icons.pool_rounded,
  CardioActivityType.elliptical => Icons.directions_run_outlined,
  CardioActivityType.rowing => Icons.rowing_rounded,
  CardioActivityType.hiking => Icons.hiking_rounded,
  CardioActivityType.stairClimbing => Icons.stairs_rounded,
  CardioActivityType.jumpRope => Icons.sports_gymnastics_rounded,
  CardioActivityType.other => Icons.favorite_outline_rounded,
};
