import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/constants/safe_integer.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/feature_surface.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/timeline_row.dart';
import '../../cardio/domain/cardio_activity.dart';
import '../../cardio/domain/cardio_activity_repository.dart';
import '../../cardio/domain/cardio_analytics.dart';
import '../../cardio/presentation/cardio_activity_details_page.dart';
import '../../home/domain/home_dashboard.dart';
import '../../home/domain/home_dashboard_repository.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import '../domain/strength_duration_estimator.dart';
import '../domain/workout_analytics.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import '../../workout_reminders/presentation/workout_reminder_scope.dart';
import 'workout_history_page.dart';
import 'workout_load_formatting.dart';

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
    this.onTemplatesPressed,
    this.onExitTemplateMode,
    this.refreshVersion = 0,
    this.visible = true,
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
  final VoidCallback? onTemplatesPressed;
  final VoidCallback? onExitTemplateMode;
  final int refreshVersion;
  final bool visible;

  @override
  State<WorkoutLoggingPage> createState() => WorkoutLoggingPageState();
}

class WorkoutLoggingPageState extends State<WorkoutLoggingPage> {
  static const _maxCardioCalories = 2147483647;
  static const _cardioTypePrefix = 'type:';
  static const _defaultCardioSelectionKey = '${_cardioTypePrefix}running';

  final _formKey = GlobalKey<FormState>();
  final _templateFormKey = GlobalKey<FormState>();
  final _cardioFormKey = GlobalKey<FormState>();
  final _templateDurationScrollKey = GlobalKey();
  final _templateFormErrorScrollKey = GlobalKey();
  final List<_SetControllers> _sets = [];
  final _durationMinutes = TextEditingController();
  final _templateDurationMinutes = TextEditingController();
  final _cardioTitle = TextEditingController();
  final _cardioHours = TextEditingController(text: '0');
  final _cardioMinutes = TextEditingController(text: '0');
  final _cardioSeconds = TextEditingController(text: '0');
  final _cardioDistance = TextEditingController();
  final _cardioCalories = TextEditingController();
  final _cardioNotes = TextEditingController();
  final List<_TemplateLogEntry> _templateEntries = [];
  final List<_SetControllers> _pendingControllerDisposals = [];
  bool _controllerDisposalScheduled = false;
  WorkoutTemplate? _seededTemplate;
  bool _exitedTemplateLocally = false;
  bool _discardDialogOpen = false;
  List<Exercise> _allLibraryExercises = const [];
  List<_RecentWorkoutLogItem> _recentLogs = const [];
  _WorkoutLogMode _mode = _WorkoutLogMode.strength;
  String? _categoryId;
  String? _selectedStrengthExerciseKey;
  String _cardioSelectionKey = _defaultCardioSelectionKey;
  WorkoutLoadType _manualLoadType = WorkoutLoadType.mass;
  WorkoutLoadUnit _manualLoadUnit = WorkoutLoadUnit.kg;
  WorkoutLoadBasis? _manualLoadBasis;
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
  bool _retryingMetadata = false;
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
  String? _templateFormError;
  String? _cardioDurationError;
  String? _cardioError;
  int _exerciseLoadGeneration = 0;
  int _summaryGeneration = 0;
  int _historyGeneration = 0;
  int _metadataGeneration = 0;
  final Set<String> _deletingSessionIds = {};
  final ValueNotifier<int> _manualSetRevision = ValueNotifier<int>(0);

  WorkoutTemplate? get _effectiveTemplate =>
      _exitedTemplateLocally ? null : widget.template;

  bool get isSavingTemplate => _effectiveTemplate != null && _saving;

  bool get hasUnsavedTemplateDraft =>
      _effectiveTemplate != null &&
      (_templateEntries.any(
            (entry) => entry.sets.isNotEmpty || entry.hasModifiedLoadConfig,
          ) ||
          _templateDurationMinutes.text.trim().isNotEmpty);

  Future<bool> confirmDiscardTemplateDraft() async {
    if (_discardDialogOpen || _saving || !mounted) return false;
    _discardDialogOpen = true;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            key: const Key('template_log_discard_dialog'),
            title: const Text('Discard workout draft?'),
            content: const Text(
              'You have unsaved logged sets or duration for this template. Leaving template mode will clear this draft without changing the saved template.',
            ),
            actions: [
              AppActionButton(
                key: const Key('template_log_discard_cancel'),
                label: 'Keep logging',
                variant: AppButtonVariant.text,
                onPressed: () => Navigator.pop(dialogContext, false),
              ),
              AppActionButton(
                key: const Key('template_log_discard_confirm'),
                label: 'Discard draft',
                variant: AppButtonVariant.destructive,
                onPressed: () => Navigator.pop(dialogContext, true),
              ),
            ],
          ),
        ) ??
        false;
    _discardDialogOpen = false;
    return confirmed && mounted;
  }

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
    final templateChanged = !_sameTemplateContent(
      oldWidget.template,
      widget.template,
    );
    if (templateChanged && widget.template != null) {
      _exitedTemplateLocally = false;
    }
    if (oldWidget.refreshVersion != widget.refreshVersion ||
        oldWidget.exercises != widget.exercises) {
      _loadCustomExercises();
    } else if (templateChanged) {
      _syncTemplateStateOnTemplateChange();
    }
  }

  @override
  void dispose() {
    _exerciseLoadGeneration++;
    _summaryGeneration++;
    _historyGeneration++;
    _metadataGeneration++;
    _durationMinutes.dispose();
    _templateDurationMinutes.dispose();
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
    _flushPendingControllerDisposals();
    _manualSetRevision.dispose();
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
      final mappedExercise = mappedBuiltInId == null
          ? null
          : builtInById[mappedBuiltInId];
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
    _syncTemplateEntriesWithLibrary();
  }

  Exercise? _resolveTemplateExercise(WorkoutExerciseReference ref) =>
      _allLibraryExercises
          .where((candidate) => _matchesReference(candidate, ref))
          .firstOrNull;

  ({String? error, bool hasLoadError}) _evaluateTemplateResolution(
    WorkoutTemplate template,
    List<Exercise?> resolvedExercises,
  ) {
    if (template.exercises.isEmpty) {
      return (
        error: 'This template has no exercises to log.',
        hasLoadError: false,
      );
    }
    String? nextError;
    var hasLoadError = false;
    for (var i = 0; i < template.exercises.length; i++) {
      final planned = template.exercises[i];
      final exercise = resolvedExercises[i];
      if (exercise == null) {
        if (planned.exercise.isCustom && _customExercisesError != null) {
          hasLoadError = true;
          nextError ??= 'Custom exercises could not be loaded. Retry to verify this template before logging.';
        } else {
          nextError ??= 'An exercise in this template is unavailable. The complete template is shown, but cannot be logged until every reference is available.';
        }
      } else if (exercise.type == ExerciseType.cardio) {
        nextError ??= 'This template includes cardio. Log cardio through the Cardio workflow in Log Workout; batch template logging supports strength and bodyweight exercises only.';
      }
    }
    return (error: nextError, hasLoadError: hasLoadError);
  }

  void _syncTemplateEntriesWithLibrary() {
    final template = _effectiveTemplate;
    if (template == null) {
      if (_templateEntries.isNotEmpty ||
          _templateError != null ||
          _templateFormError != null ||
          _seededTemplate != null) {
        _clearTemplateState();
      }
      return;
    }
    if (!_sameTemplateContent(_seededTemplate, template) ||
        _templateEntries.length != template.exercises.length) {
      _prepareTemplateEntries();
      return;
    }
    _refreshResolvedTemplateExercises(template);
  }

  void _syncTemplateStateOnTemplateChange() {
    final template = _effectiveTemplate;
    if (template == null) {
      _clearTemplateState();
    } else {
      _prepareTemplateEntries();
    }
  }

  void _refreshResolvedTemplateExercises(WorkoutTemplate template) {
    final resolved = [
      for (final planned in template.exercises)
        _resolveTemplateExercise(planned.exercise),
    ];
    final evaluation = _evaluateTemplateResolution(template, resolved);
    setState(() {
      _templateError = evaluation.error;
      _templateHasLoadError = evaluation.hasLoadError;
      for (var i = 0; i < _templateEntries.length; i++) {
        final entry = _templateEntries[i];
        final wasNull = entry.exercise == null;
        entry.exercise = resolved[i];
        if (wasNull &&
            resolved[i] != null &&
            entry.sets.isEmpty &&
            !entry.hasModifiedLoadConfig) {
          entry.syncDefaultsFromResolvedExercise(resolved[i]);
        }
      }
    });
  }

  void _scheduleControllerDisposals(Iterable<_SetControllers> controllers) {
    final list = controllers.toList(growable: false);
    if (list.isEmpty) return;
    _pendingControllerDisposals.addAll(list);
    if (_controllerDisposalScheduled) return;
    _controllerDisposalScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controllerDisposalScheduled = false;
      if (!mounted) return;
      _flushPendingControllerDisposals();
    });
  }

  void _scheduleEntryDisposals(Iterable<_TemplateLogEntry> entries) {
    _scheduleControllerDisposals(entries.expand((entry) => entry.takeSets()));
  }

  void _flushPendingControllerDisposals() {
    if (_pendingControllerDisposals.isEmpty) return;
    final toDispose = List<_SetControllers>.of(_pendingControllerDisposals);
    _pendingControllerDisposals.clear();
    for (final set in toDispose) {
      set.dispose();
    }
  }

  void _clearTemplateState({bool inSetState = false}) {
    void reset() {
      _templateFormKey.currentState?.reset();
      final staleEntries = List<_TemplateLogEntry>.of(_templateEntries);
      _templateEntries.clear();
      _templateError = null;
      _templateHasLoadError = false;
      _templateFormError = null;
      _seededTemplate = null;
      _templateDurationMinutes.clear();
      _scheduleEntryDisposals(staleEntries);
    }

    if (inSetState) {
      reset();
    } else {
      setState(reset);
    }
  }

  void _prepareTemplateEntries() {
    final template = _effectiveTemplate;
    if (template == null) {
      _clearTemplateState();
      return;
    }
    _templateFormKey.currentState?.reset();
    final staleEntries = List<_TemplateLogEntry>.of(_templateEntries);
    final entries = <_TemplateLogEntry>[];
    final resolved = <Exercise?>[];
    for (final planned in template.exercises) {
      final exercise = _resolveTemplateExercise(planned.exercise);
      resolved.add(exercise);
      entries.add(_TemplateLogEntry.fromPlan(planned, exercise));
    }
    final evaluation = _evaluateTemplateResolution(template, resolved);
    setState(() {
      _seededTemplate = template;
      _templateDurationMinutes.clear();
      _templateError = evaluation.error;
      _templateHasLoadError = evaluation.hasLoadError;
      _templateFormError = null;
      _templateEntries
        ..clear()
        ..addAll(entries);
      _scheduleEntryDisposals(staleEntries);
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
    final today = (repository.clock ?? DateTime.now)();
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

  bool get _hasStrengthMetadataFailure => _recentLogs.any(
    (item) => item is _RecentStrengthWorkoutLog && item.metadataFailed,
  );

  Future<void> _loadRecent() async {
    final history = widget.history;
    final cardio = widget.cardio;
    final generation = ++_historyGeneration;
    _metadataGeneration++;
    if (history == null && cardio == null) {
      if (!mounted) return;
      setState(() {
        _recentLogs = const [];
        _loadingHistory = false;
        _retryingMetadata = false;
        _strengthLogsError = null;
        _cardioLogsError = null;
      });
      return;
    }
    setState(() {
      _loadingHistory = true;
      _retryingMetadata = false;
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

  Future<void> _retryStrengthMetadata() async {
    final history = widget.history;
    if (_loadingHistory ||
        _retryingMetadata ||
        history == null ||
        widget.sets == null) {
      return;
    }
    final failedSessions = [
      for (final item in _recentLogs)
        if (item is _RecentStrengthWorkoutLog && item.metadataFailed)
          item.session,
    ];
    if (failedSessions.isEmpty) return;

    final historyGeneration = _historyGeneration;
    final metadataGeneration = ++_metadataGeneration;
    setState(() => _retryingMetadata = true);

    final metadata = await _loadSetsBySession(
      history: history,
      sessions: failedSessions,
    );
    if (!mounted ||
        historyGeneration != _historyGeneration ||
        metadataGeneration != _metadataGeneration) {
      return;
    }

    final retriedIds = {for (final session in failedSessions) session.id};
    setState(() {
      _recentLogs = [
        for (final item in _recentLogs)
          if (item is _RecentStrengthWorkoutLog &&
              retriedIds.contains(item.session.id))
            _RecentStrengthWorkoutLog(
              session: item.session,
              sets: metadata.loadedSetsBySessionId[item.session.id],
              completedExercises:
                  metadata.completedExercisesBySessionId[item.session.id],
              weightedVolumeKgReps:
                  metadata.completedVolumeBySessionId[item.session.id],
              metadataFailed: metadata.failedSessionIds.contains(
                item.session.id,
              ),
            )
          else
            item,
      ];
      _retryingMetadata = false;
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
        final completedSessions = value
            .where(
              (session) =>
                  session.status == WorkoutSessionStatus.completed &&
                  session.completedAt != null,
            )
            .toList(growable: false);
        final metadata = await _loadSetsBySession(
          history: history,
          sessions: completedSessions,
        );
        return _StrengthLoadResult(
          items: [
            for (final session in completedSessions)
              _RecentStrengthWorkoutLog(
                session: session,
                sets: metadata.loadedSetsBySessionId[session.id],
                completedExercises:
                    metadata.completedExercisesBySessionId[session.id],
                weightedVolumeKgReps:
                    metadata.completedVolumeBySessionId[session.id],
                metadataFailed: metadata.failedSessionIds.contains(session.id),
              ),
          ],
        );
    }
  }

  ({
    int completedExercises,
    List<WorkoutSet> completedSets,
    double weightedVolumeKgReps,
  })
  _summarizeSessionMetadata({
    required WorkoutSession session,
    required List<WorkoutSessionExercise> entries,
    required List<WorkoutSet> rawSets,
  }) {
    final setsByExerciseId = <String, List<WorkoutSet>>{};
    for (final setRow in rawSets) {
      setsByExerciseId
          .putIfAbsent(setRow.sessionExerciseId, () => [])
          .add(setRow);
    }
    final records = <WorkoutAnalyticsRecord>[];
    if (entries.isEmpty) {
      records.add(WorkoutAnalyticsRecord(session: session));
    } else {
      for (final entry in entries) {
        final entrySets = setsByExerciseId[entry.id];
        if (entrySets == null || entrySets.isEmpty) {
          records.add(
            WorkoutAnalyticsRecord(session: session, exercise: entry),
          );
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
    final analytics = const WorkoutAnalyticsCalculator().calculate(
      records,
      periodStart: session.startedAt,
      periodEndExclusive: session.startedAt.add(
        const Duration(microseconds: 1),
      ),
      allHistory: true,
      now: session.startedAt,
    );
    final validExerciseIds = <String>{
      if (session.status == WorkoutSessionStatus.completed)
        for (final entry in entries)
          if (entry.sessionId == session.id) entry.id,
    };
    final completedSetsById = <String, WorkoutSet>{};
    for (final setRow in rawSets) {
      if (!setRow.isCompleted) continue;
      if (!validExerciseIds.contains(setRow.sessionExerciseId)) continue;
      completedSetsById[setRow.id] = setRow;
    }
    final completedSets = completedSetsById.values.toList()
      ..sort((a, b) => a.setNumber.compareTo(b.setNumber));
    return (
      completedExercises: analytics.completedExercises,
      completedSets: completedSets,
      weightedVolumeKgReps: analytics.weightedVolumeKgReps,
    );
  }

  Future<_StrengthMetadataLoadResult> _loadSetsBySession({
    required WorkoutHistoryRepository history,
    required List<WorkoutSession> sessions,
  }) async {
    final setRepository = widget.sets;
    if (sessions.isEmpty || setRepository == null) {
      return const _StrengthMetadataLoadResult();
    }
    final sessionById = <String, WorkoutSession>{
      for (final session in sessions) session.id: session,
    };
    final sessionIds = [for (final session in sessions) session.id];
    final WorkoutResult<List<WorkoutSessionExercise>> exerciseResult;
    try {
      exerciseResult = await history.exercisesForSessions(sessionIds);
    } catch (_) {
      return _StrengthMetadataLoadResult(failedSessionIds: sessionIds.toSet());
    }
    if (exerciseResult is! WorkoutSuccess<List<WorkoutSessionExercise>>) {
      return _StrengthMetadataLoadResult(failedSessionIds: sessionIds.toSet());
    }
    final entries = exerciseResult.value;
    final entriesBySession = <String, List<WorkoutSessionExercise>>{};
    for (final entry in entries) {
      entriesBySession.putIfAbsent(entry.sessionId, () => []).add(entry);
    }

    final loadedSetsBySessionId = <String, List<WorkoutSet>>{};
    final completedExercisesBySessionId = <String, int>{};
    final completedVolumeBySessionId = <String, double>{};
    final sessionsWithEntries = <String>{};
    for (final sessionId in sessionIds) {
      if ((entriesBySession[sessionId] ?? const []).isEmpty) {
        loadedSetsBySessionId[sessionId] = const [];
        completedExercisesBySessionId[sessionId] = 0;
        completedVolumeBySessionId[sessionId] = 0;
      } else {
        sessionsWithEntries.add(sessionId);
      }
    }
    if (entries.isEmpty) {
      return _StrengthMetadataLoadResult(
        loadedSetsBySessionId: loadedSetsBySessionId,
        completedExercisesBySessionId: completedExercisesBySessionId,
        completedVolumeBySessionId: completedVolumeBySessionId,
      );
    }

    final batchSets = setRepository is WorkoutSetBatchRepository
        ? setRepository as WorkoutSetBatchRepository
        : null;
    if (batchSets != null) {
      final exerciseIds = [for (final entry in entries) entry.id];
      final WorkoutResult<List<WorkoutSet>> batchResult;
      try {
        batchResult = await batchSets.setsForExercises(exerciseIds);
      } catch (_) {
        return _StrengthMetadataLoadResult(
          loadedSetsBySessionId: loadedSetsBySessionId,
          completedExercisesBySessionId: completedExercisesBySessionId,
          completedVolumeBySessionId: completedVolumeBySessionId,
          failedSessionIds: sessionsWithEntries,
        );
      }
      if (batchResult is! WorkoutSuccess<List<WorkoutSet>>) {
        return _StrengthMetadataLoadResult(
          loadedSetsBySessionId: loadedSetsBySessionId,
          completedExercisesBySessionId: completedExercisesBySessionId,
          completedVolumeBySessionId: completedVolumeBySessionId,
          failedSessionIds: sessionsWithEntries,
        );
      }
      final sessionByExercise = <String, String>{
        for (final entry in entries) entry.id: entry.sessionId,
      };
      final grouped = <String, List<WorkoutSet>>{
        for (final sessionId in sessionsWithEntries) sessionId: <WorkoutSet>[],
      };
      for (final setRow in batchResult.value) {
        final sessionId = sessionByExercise[setRow.sessionExerciseId];
        if (sessionId != null) {
          grouped[sessionId]?.add(setRow);
        }
      }
      for (final sessionId in sessionsWithEntries) {
        final session = sessionById[sessionId];
        if (session == null) continue;
        final summarized = _summarizeSessionMetadata(
          session: session,
          entries: entriesBySession[sessionId] ?? const [],
          rawSets: grouped[sessionId] ?? const [],
        );
        loadedSetsBySessionId[sessionId] = summarized.completedSets;
        completedExercisesBySessionId[sessionId] =
            summarized.completedExercises;
        completedVolumeBySessionId[sessionId] = summarized.weightedVolumeKgReps;
      }
      return _StrengthMetadataLoadResult(
        loadedSetsBySessionId: loadedSetsBySessionId,
        completedExercisesBySessionId: completedExercisesBySessionId,
        completedVolumeBySessionId: completedVolumeBySessionId,
      );
    }

    final failedSessionIds = <String>{};
    final grouped = <String, List<WorkoutSet>>{
      for (final sessionId in sessionsWithEntries) sessionId: <WorkoutSet>[],
    };
    for (final entry in entries) {
      final WorkoutResult<List<WorkoutSet>> result;
      try {
        result = await setRepository.listSets(entry.id);
      } catch (_) {
        failedSessionIds.add(entry.sessionId);
        continue;
      }
      if (result is WorkoutSuccess<List<WorkoutSet>>) {
        grouped[entry.sessionId]?.addAll(result.value);
      } else {
        failedSessionIds.add(entry.sessionId);
      }
    }
    for (final sessionId in sessionsWithEntries) {
      if (failedSessionIds.contains(sessionId)) continue;
      final session = sessionById[sessionId];
      if (session == null) continue;
      final summarized = _summarizeSessionMetadata(
        session: session,
        entries: entriesBySession[sessionId] ?? const [],
        rawSets: grouped[sessionId] ?? const [],
      );
      loadedSetsBySessionId[sessionId] = summarized.completedSets;
      completedExercisesBySessionId[sessionId] = summarized.completedExercises;
      completedVolumeBySessionId[sessionId] = summarized.weightedVolumeKgReps;
    }
    return _StrengthMetadataLoadResult(
      loadedSetsBySessionId: loadedSetsBySessionId,
      completedExercisesBySessionId: completedExercisesBySessionId,
      completedVolumeBySessionId: completedVolumeBySessionId,
      failedSessionIds: failedSessionIds,
    );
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
    if (_updatingManualSetControllers ||
        !mounted ||
        _effectiveTemplate != null) {
      return;
    }
    _manualSetRevision.value++;
  }

  void _addSet() {
    if (_saving || _sets.length >= maxManualWorkoutSetCount) return;
    setState(() {
      _sets.add(_createManualSetControllers());
    });
  }

  void _removeSet(int index) {
    if (_saving || _sets.length <= 1 || index < 0 || index >= _sets.length) {
      return;
    }
    setState(() {
      final removed = _sets.removeAt(index);
      _disposeManualSetControllers(removed);
    });
  }

  void _applyManualExerciseDefaults(Exercise? exercise) {
    final defaults = resolveDefaultLoadForExercise(exercise);
    if (defaults != null) {
      _manualLoadType = defaults.loadType;
      _manualLoadUnit = defaults.loadUnit;
      _manualLoadBasis = defaults.loadBasis;
      if (defaults.loadType == WorkoutLoadType.bodyweight) {
        _updatingManualSetControllers = true;
        try {
          for (final set in _sets) {
            set.weight.clear();
          }
        } finally {
          _updatingManualSetControllers = false;
        }
      }
    } else {
      _manualLoadType = WorkoutLoadType.mass;
      _manualLoadUnit = WorkoutLoadUnit.kg;
      _manualLoadBasis = null;
    }
  }

  int? _estimateManualDurationSeconds() {
    final inputs = <StrengthSetDurationInput>[];
    for (final set in _sets) {
      final reps = int.tryParse(set.repetitions.text.trim());
      if (reps == null || reps < 1) continue;
      final weightKg = previewCanonicalTotalMassKg(
        rawValue: set.weight.text,
        loadType: _manualLoadType,
        loadUnit: _manualLoadUnit,
        loadBasis: _manualLoadBasis,
      );
      inputs.add(
        StrengthSetDurationInput(repetitions: reps, weightKg: weightKg),
      );
    }
    return estimateStrengthDurationSeconds(inputs, exercise: _exercise);
  }

  void _changeManualLoadType(WorkoutLoadType? next) {
    if (_saving || next == null || next == _manualLoadType) return;
    setState(() {
      _manualLoadType = next;
      _manualLoadUnit = defaultUnitForLoadType(
        next,
        currentMassUnit: _manualLoadUnit,
      );
      _manualLoadBasis = defaultBasisForLoadType(
        next,
        currentMassBasis: _manualLoadBasis,
      );
      if (next == WorkoutLoadType.bodyweight) {
        _updatingManualSetControllers = true;
        try {
          for (final set in _sets) {
            set.weight.clear();
          }
        } finally {
          _updatingManualSetControllers = false;
        }
      }
    });
  }

  Widget _durationField({
    required Key key,
    required TextEditingController controller,
    required bool enabled,
    required String helper,
    String label = 'Completed duration (minutes, optional)',
    TextInputAction textInputAction = TextInputAction.done,
    ValueChanged<String>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sm),
    child: TextFormField(
      key: key,
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.number,
      textInputAction: textInputAction,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 3,
        errorMaxLines: 3,
        suffixText: 'min',
      ),
      validator: _optionalDurationMinutes,
    ),
  );

  int? _durationSecondsFromMinutes(String value) {
    final text = value.trim();
    if (text.isEmpty) return null;
    final minutes = int.tryParse(text);
    if (minutes == null || minutes < 1 || minutes > _maxManualDurationMinutes) {
      return null;
    }
    return minutes * 60;
  }

  Future<void> _save() async {
    final repository = widget.sessions;
    if (_saving || repository == null) return;
    FocusScope.of(context).unfocus();
    final validForm = _formKey.currentState?.validate() ?? false;
    if (!validForm || _exercise == null || _categoryId == null) {
      if (_exercise == null || _categoryId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Choose an exercise to continue.')),
        );
      }
      return;
    }
    final sets = <WorkoutSetDraft>[];
    for (final set in _sets) {
      final validation = validateAndResolveLoadInput(
        loadType: _manualLoadType,
        rawValue: set.weight.text,
        loadUnit: _manualLoadUnit,
        loadBasis: _manualLoadBasis,
        optional: false,
      );
      switch (validation) {
        case WorkoutLoadInputInvalid(:final message):
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
          return;
        case WorkoutLoadInputValid(:final load):
          if (load == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Check the entered load values.')),
            );
            return;
          }
          sets.add(
            WorkoutSetDraft(
              repetitions: int.parse(set.repetitions.text.trim()),
              weightKg: load.weightKg,
              loadType: load.loadType,
              loadValue: load.loadValue,
              loadUnit: load.loadUnit,
              loadBasis: load.loadBasis,
              isCompleted: true,
            ),
          );
      }
    }
    final rawDuration = _durationMinutes.text.trim();
    final int? recordedDurationSeconds;
    final WorkoutDurationSource durationSource;
    if (rawDuration.isNotEmpty) {
      final userEnteredSeconds = _durationSecondsFromMinutes(rawDuration);
      if (userEnteredSeconds == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _optionalDurationMinutes(rawDuration) ??
                  'Enter a positive whole number of minutes.',
            ),
          ),
        );
        return;
      }
      recordedDurationSeconds = userEnteredSeconds;
      durationSource = WorkoutDurationSource.userEntered;
    } else {
      final estimatedDurationSeconds =
          estimateStrengthDurationSecondsFromDrafts(sets, exercise: _exercise);
      recordedDurationSeconds = estimatedDurationSeconds;
      durationSource = estimatedDurationSeconds == null
          ? WorkoutDurationSource.none
          : WorkoutDurationSource.estimated;
    }
    late final WorkoutManualExerciseDraft draft;
    try {
      draft = WorkoutManualExerciseDraft(
        exercise: WorkoutExerciseReference(
          exerciseId: _exercise!.id,
          isCustom: _exercise!.source == ExerciseSource.custom,
          ownerUserId: _exercise!.ownerUserId,
        ),
        exerciseName: _exercise!.name,
        recordedDurationSeconds: recordedDurationSeconds,
        durationSource: durationSource,
        sets: sets,
      );
    } on WorkoutValidationException {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Review the set values and try again.')),
      );
      return;
    }
    setState(() => _saving = true);
    WorkoutResult<WorkoutSession> result;
    try {
      result = await repository.logManualExercise(draft);
    } catch (_) {
      result = const WorkoutFailure(WorkoutFailureKind.unexpected);
    }
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case WorkoutSuccess<WorkoutSession>(:final value):
        if (value.status == WorkoutSessionStatus.completed) {
          unawaited(
            WorkoutReminderScope.syncCompletionIfPresent(
              context,
              ownerUserId: value.ownerId,
              localDate: value.startedAt.toLocal(),
              knownCompleted: true,
            ),
          );
        }
        final durationLabel = _recordedDurationLabel(value);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exercise logged · $durationLabel')),
        );
        _formKey.currentState?.reset();
        setState(() {
          _selectedStrengthExerciseKey = null;
          _categoryId = null;
          _manualLoadType = WorkoutLoadType.mass;
          _manualLoadUnit = WorkoutLoadUnit.kg;
          _manualLoadBasis = null;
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

  void _scheduleScrollToTarget(GlobalKey targetKey) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetContext = targetKey.currentContext;
      if (targetContext == null || !targetContext.mounted) return;
      Scrollable.ensureVisible(
        targetContext,
        alignment: 0.15,
        duration: FitTrackMotion.effectiveDuration(
          context,
          FitTrackMotion.fast,
        ),
        curve: FitTrackMotion.standard,
      );
    });
  }

  Future<void> _handleExitTemplateMode() async {
    if (_saving || _effectiveTemplate == null) return;
    if (hasUnsavedTemplateDraft) {
      final discard = await confirmDiscardTemplateDraft();
      if (!discard || !mounted || _saving) return;
    }
    if (widget.onExitTemplateMode != null) {
      _clearTemplateState();
      widget.onExitTemplateMode!();
    } else {
      setState(() {
        _exitedTemplateLocally = true;
        _clearTemplateState(inSetState: true);
      });
    }
  }

  Future<void> _handleBackToTemplates() async {
    if (_saving || _effectiveTemplate == null) return;
    if (hasUnsavedTemplateDraft) {
      final discard = await confirmDiscardTemplateDraft();
      if (!discard || !mounted || _saving) return;
      _clearTemplateState();
    }
    widget.onTemplatesPressed?.call();
  }

  Future<void> _saveTemplate() async {
    final repository = widget.sessions;
    final template = _effectiveTemplate;
    if (_saving || repository == null || template == null) return;
    FocusScope.of(context).unfocus();
    if (_templateError != null || _templateEntries.isEmpty) {
      setState(() {
        _templateFormError =
            _templateError ?? 'This template cannot be logged.';
      });
      _scheduleScrollToTarget(_templateFormErrorScrollKey);
      return;
    }

    _templateFormKey.currentState?.validate();

    final invalidTargets = <GlobalKey>[];
    var invalidIssueCount = 0;

    for (final entry in _templateEntries) {
      entry.validateLoadConfig();
      if (entry.loadError != null) {
        invalidTargets.add(entry.loadSectionKey);
        invalidIssueCount++;
      }
      if (entry.sets.isEmpty) {
        entry.setsError = 'Add at least one actual completed set.';
        invalidTargets.add(entry.setsSectionKey);
        invalidIssueCount++;
      } else {
        entry.setsError = null;
        for (final set in entry.sets) {
          if (_positiveInteger(set.repetitions.text) != null) {
            invalidTargets.add(set.repsScrollKey);
            invalidIssueCount++;
          }
          if (entry.loadType != WorkoutLoadType.bodyweight &&
              _templateLoadValueValidator(
                    set.weight.text,
                    loadType: entry.loadType,
                    loadUnit: entry.loadUnit,
                    loadBasis: entry.loadBasis,
                  ) !=
                  null) {
            invalidTargets.add(set.weightScrollKey);
            invalidIssueCount++;
          }
        }
      }
    }

    if (_optionalDurationMinutes(_templateDurationMinutes.text) != null) {
      invalidTargets.add(_templateDurationScrollKey);
      invalidIssueCount++;
    }

    if (invalidTargets.isNotEmpty) {
      setState(() {
        _templateFormError =
            'Fix the $invalidIssueCount highlighted ${invalidIssueCount == 1 ? 'issue' : 'issues'} above before saving.';
      });
      _scheduleScrollToTarget(invalidTargets.first);
      return;
    }

    final rawDuration = _templateDurationMinutes.text.trim();
    final recordedSeconds = rawDuration.isEmpty
        ? null
        : _durationSecondsFromMinutes(rawDuration);
    if (rawDuration.isNotEmpty && recordedSeconds == null) {
      setState(() {
        _templateFormError =
            _optionalDurationMinutes(rawDuration) ??
            'Enter a positive whole number of minutes.';
      });
      _scheduleScrollToTarget(_templateDurationScrollKey);
      return;
    }

    final exerciseDrafts = <WorkoutManualExerciseDraft>[];
    try {
      for (final entry in _templateEntries) {
        final sets = <WorkoutSetDraft>[];
        for (final set in entry.sets) {
          final validation = validateAndResolveLoadInput(
            loadType: entry.loadType,
            rawValue: set.weight.text,
            loadUnit: entry.loadUnit,
            loadBasis: entry.loadBasis,
            optional: false,
          );
          switch (validation) {
            case WorkoutLoadInputInvalid(:final message):
              setState(() {
                entry.loadError = message;
                _templateFormError =
                    '${entry.exercise?.name ?? 'Exercise'}: $message';
              });
              _scheduleScrollToTarget(entry.loadSectionKey);
              return;
            case WorkoutLoadInputValid(:final load):
              if (load == null) {
                setState(() {
                  _templateFormError =
                      'Review the actual set values and retry.';
                });
                _scheduleScrollToTarget(entry.cardScrollKey);
                return;
              }
              entry.loadError = null;
              sets.add(
                WorkoutSetDraft(
                  repetitions: int.parse(set.repetitions.text.trim()),
                  weightKg: load.weightKg,
                  loadType: load.loadType,
                  loadValue: load.loadValue,
                  loadUnit: load.loadUnit,
                  loadBasis: load.loadBasis,
                  isCompleted: true,
                ),
              );
          }
        }
        exerciseDrafts.add(
          WorkoutManualExerciseDraft(
            exercise: entry.planned.exercise,
            exerciseName: entry.exercise!.name,
            sets: sets,
          ),
        );
      }
    } on WorkoutValidationException {
      setState(() {
        _templateFormError = 'Review the actual set values and retry.';
      });
      _scheduleScrollToTarget(_templateFormErrorScrollKey);
      return;
    }
    late final WorkoutManualTemplateDraft draft;
    try {
      draft = WorkoutManualTemplateDraft(
        templateId: template.id,
        recordedDurationSeconds: recordedSeconds,
        durationSource: recordedSeconds == null
            ? WorkoutDurationSource.none
            : WorkoutDurationSource.userEntered,
        exercises: exerciseDrafts,
      );
    } on WorkoutValidationException {
      setState(() {
        _templateFormError = 'Review the actual set values and retry.';
      });
      _scheduleScrollToTarget(_templateFormErrorScrollKey);
      return;
    }

    setState(() {
      _saving = true;
      _templateFormError = null;
    });
    WorkoutResult<WorkoutSession> result;
    try {
      result = await repository.logManualTemplate(draft);
    } catch (_) {
      result = const WorkoutFailure(WorkoutFailureKind.unexpected);
    }
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case WorkoutSuccess<WorkoutSession>(:final value):
        if (value.status == WorkoutSessionStatus.completed) {
          unawaited(
            WorkoutReminderScope.syncCompletionIfPresent(
              context,
              ownerUserId: value.ownerId,
              localDate: value.startedAt.toLocal(),
              knownCompleted: true,
            ),
          );
        }
        final durationLabel = _recordedDurationLabel(value);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Workout logged · $durationLabel')),
        );
        _templateFormKey.currentState?.reset();
        setState(() {
          _templateDurationMinutes.clear();
          _templateFormError = null;
          for (final entry in _templateEntries) {
            _scheduleControllerDisposals(entry.takeSets());
            entry.markClean();
          }
        });
        await Future.wait([_refreshSummaries(), _loadRecent()]);
      case WorkoutFailure<WorkoutSession>(:final kind):
        final message = _saveError(kind);
        setState(() => _templateFormError = message);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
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
    final surfaces = theme.extension<AppSurfaceColors>();
    final stackedDropdown = _usesStackedExerciseOption(context);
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
            isDense: !stackedDropdown,
            itemHeight: null,
            initialValue: _bodyParts.contains(_categoryId) ? _categoryId : null,
            decoration: const InputDecoration(labelText: 'Body part'),
            items: [
              for (final id in _bodyParts)
                DropdownMenuItem(
                  value: id,
                  child: Text(
                    _categoryLabel(id),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _saving
                ? null
                : (value) {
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
            isDense: !stackedDropdown,
            itemHeight: null,
            initialValue: _exercise == null
                ? null
                : _exerciseSelectionKey(_exercise!),
            decoration: InputDecoration(
              labelText: 'Exercise',
              helperMaxLines: 3,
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
            onChanged: _saving
                ? null
                : (value) => setState(() {
                    _selectedStrengthExerciseKey = value;
                    _applyManualExerciseDefaults(_exercise);
                  }),
          ),
        ),
        if (!_loadingExercises && _customExercisesError != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _InlineErrorNotice(
            key: const Key('workout_log_custom_exercise_error'),
            retryKey: const Key('workout_log_custom_exercise_retry'),
            message: _customExercisesError!,
            retrySemanticsLabel: 'Retry loading custom exercises',
            onRetry: _loadCustomExercises,
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        const SectionHeader(
          title: 'Completed sets',
          subtitle: 'Enter the actual repetitions and load for each set.',
        ),
        const SizedBox(height: AppSpacing.sm),
        KeyedSubtree(
          key: ValueKey(
            'manual_load_type_state_${_manualLoadType.storageValue}',
          ),
          child: DropdownButtonFormField<WorkoutLoadType>(
            key: const Key('manual_load_type'),
            isExpanded: true,
            isDense: !stackedDropdown,
            itemHeight: null,
            initialValue: _manualLoadType,
            decoration: const InputDecoration(labelText: 'Load type'),
            items: [
              for (final type in WorkoutLoadType.values)
                DropdownMenuItem(
                  value: type,
                  child: Text(
                    formatWorkoutLoadType(type),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _saving ? null : _changeManualLoadType,
          ),
        ),
        if (_manualLoadType == WorkoutLoadType.mass) ...[
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 340 || stackedDropdown;
              final unitField = KeyedSubtree(
                key: ValueKey(
                  'manual_weight_unit_state_${_manualLoadUnit.storageValue}',
                ),
                child: DropdownButtonFormField<WorkoutLoadUnit>(
                  key: const Key('manual_weight_unit'),
                  isExpanded: true,
                  isDense: !stackedDropdown,
                  itemHeight: null,
                  initialValue:
                      (_manualLoadUnit == WorkoutLoadUnit.kg ||
                          _manualLoadUnit == WorkoutLoadUnit.lb)
                      ? _manualLoadUnit
                      : WorkoutLoadUnit.kg,
                  decoration: const InputDecoration(labelText: 'Weight unit'),
                  items: const [
                    DropdownMenuItem(
                      value: WorkoutLoadUnit.kg,
                      child: Text('kg'),
                    ),
                    DropdownMenuItem(
                      value: WorkoutLoadUnit.lb,
                      child: Text('lb'),
                    ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _manualLoadUnit = value);
                          }
                        },
                ),
              );
              final basisField = KeyedSubtree(
                key: ValueKey(
                  'manual_load_basis_state_${_manualLoadBasis?.storageValue ?? 'unset'}',
                ),
                child: DropdownButtonFormField<WorkoutLoadBasis>(
                  key: const Key('manual_load_basis'),
                  isExpanded: true,
                  isDense: !stackedDropdown,
                  itemHeight: null,
                  initialValue:
                      (_manualLoadBasis == WorkoutLoadBasis.total ||
                          _manualLoadBasis == WorkoutLoadBasis.perHand)
                      ? _manualLoadBasis
                      : null,
                  decoration: const InputDecoration(labelText: 'Load basis'),
                  hint: const Text('Select basis'),
                  items: const [
                    DropdownMenuItem(
                      value: WorkoutLoadBasis.total,
                      child: Text(
                        'Total',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: WorkoutLoadBasis.perHand,
                      child: Text(
                        'Per hand',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _manualLoadBasis = value),
                ),
              );
              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    unitField,
                    const SizedBox(height: AppSpacing.sm),
                    basisField,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: unitField),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: basisField),
                ],
              );
            },
          ),
        ] else if (_manualLoadType == WorkoutLoadType.plateCount) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Plate count is stored as plates only and is not converted to kg.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ] else if (_manualLoadType == WorkoutLoadType.resistanceLevel) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Resistance level is stored as level only and is not converted to kg.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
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
                    loadType: _manualLoadType,
                    loadUnit: _manualLoadUnit,
                    loadBasis: _manualLoadBasis,
                    enabled: !_saving,
                    onRemove: _sets.length > 1 ? () => _removeSet(index) : null,
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('manual_add_set'),
                  onPressed: _saving || _sets.length >= maxManualWorkoutSetCount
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
              ListenableBuilder(
                listenable: _manualSetRevision,
                builder: (context, _) {
                  final estimatedDurationSeconds =
                      _estimateManualDurationSeconds();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        key: const Key('manual_estimated_duration'),
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color:
                              surfaces?.raised ??
                              theme.colorScheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(AppRadii.control),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ExcludeSemantics(
                              child: Icon(
                                Icons.schedule_outlined,
                                size: AppIconSizes.standard,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Estimated Duration',
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: theme
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    estimatedDurationSeconds == null
                                        ? 'Enter valid sets to estimate'
                                        : '~${_duration(estimatedDurationSeconds)}',
                                    key: const Key(
                                      'manual_estimated_duration_value',
                                    ),
                                    style: estimatedDurationSeconds == null
                                        ? theme.textTheme.bodyMedium?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          )
                                        : AppTypography.metricCompact(
                                            theme.brightness,
                                          ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Estimated from exercise type, setup, sets, reps, rest, and load — not recorded workout time. Non-mass sets exclude weight.',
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
                      _durationField(
                        key: const Key('manual_actual_duration_minutes'),
                        controller: _durationMinutes,
                        enabled: !_saving,
                        label: 'Actual duration (minutes, optional)',
                        helper: estimatedDurationSeconds == null
                            ? 'Leave blank to use the estimated duration.'
                            : 'Leave blank to use the estimated duration (~${_duration(estimatedDurationSeconds)}).',
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppActionButton(
          key: const Key('save_manual_workout'),
          label: _saving ? 'Saving exercise…' : 'Save completed exercise',
          leadingIcon: Icons.save_outlined,
          onPressed: widget.sessions == null || _saving ? null : _save,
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
    CardioResult<CardioActivity> result;
    try {
      result = await repository.create(draft);
    } catch (_) {
      result = const CardioFailure(CardioFailureKind.unexpected);
    }
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<CardioActivity>(:final value):
        unawaited(
          WorkoutReminderScope.syncCompletionIfPresent(
            context,
            ownerUserId: value.ownerUserId,
            localDate: value.activityAt.toLocal(),
            knownCompleted: true,
          ),
        );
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
                  helperMaxLines: 3,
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
                retrySemanticsLabel: 'Retry loading custom exercises',
                onRetry: _loadCustomExercises,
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
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    _cardioDurationError!,
                    key: const Key('inline_cardio_duration_error'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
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
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Calories burned (kcal, optional)',
                    helperText: 'Enter a value only when manually recorded.',
                    helperMaxLines: 3,
                    errorMaxLines: 3,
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
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Distance (km, optional)',
                    errorMaxLines: 3,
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
              textInputAction: TextInputAction.next,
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
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  _cardioError!,
                  key: const Key('inline_cardio_error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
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
    decoration: InputDecoration(labelText: label, errorMaxLines: 3),
    validator: validator,
  );

  Widget _templateBatchCard(ThemeData theme) {
    final template = _effectiveTemplate!;
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);
    final colors = theme.colorScheme;
    final controlsEnabled = !_saving && _templateError == null;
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
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                AppActionButton(
                  key: const Key('exit_template_mode'),
                  label: 'Switch to manual workout',
                  variant: AppButtonVariant.secondary,
                  leadingIcon: Icons.swap_horiz,
                  onPressed: _saving ? null : _handleExitTemplateMode,
                ),
                if (widget.onTemplatesPressed != null)
                  AppActionButton(
                    key: const Key('template_back_to_templates'),
                    label: 'Back to Templates',
                    variant: AppButtonVariant.text,
                    leadingIcon: Icons.view_list_outlined,
                    onPressed: _saving ? null : _handleBackToTemplates,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: semantic.infoContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, color: semantic.onInfoContainer),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'This saves a manually recorded completed workout. Planned values are reference only; enter the actual sets you performed. No workout timer or automatic set completion is used.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: semantic.onInfoContainer,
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
                        retryKey: const Key(
                          'workout_log_custom_exercise_retry',
                        ),
                        message: _templateError!,
                        retrySemanticsLabel: 'Retry loading custom exercises',
                        onRetry: _saving || _loadingExercises
                            ? null
                            : _loadCustomExercises,
                      )
                    : Semantics(
                        container: true,
                        liveRegion: true,
                        child: Text(
                          _templateError!,
                          key: const Key('template_log_error'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.error,
                          ),
                        ),
                      ),
              ),
            Form(
              key: _templateFormKey,
              child: Column(
                children: [
                  for (var index = 0; index < _templateEntries.length; index++)
                    _templateExerciseCard(index, theme),
                  KeyedSubtree(
                    key: _templateDurationScrollKey,
                    child: _durationField(
                      key: const Key('template_actual_duration_minutes'),
                      controller: _templateDurationMinutes,
                      enabled: controlsEnabled,
                      helper: 'Optional user-entered duration for this completed template workout. Leave blank if unknown.',
                      onChanged: (_) {
                        if (_templateFormError != null) {
                          setState(() => _templateFormError = null);
                        }
                      },
                    ),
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
            if (_templateFormError != null) ...[
              const SizedBox(height: AppSpacing.sm),
              KeyedSubtree(
                key: _templateFormErrorScrollKey,
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: Container(
                    key: const Key('template_log_form_error'),
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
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
                            _templateFormError!,
                            style: theme.textTheme.bodySmall?.copyWith(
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
            AppActionButton(
              key: const Key('save_template_workout'),
              onPressed:
                  widget.sessions == null ||
                      _saving ||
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
    final controlsEnabled =
        !_saving &&
        _templateError == null &&
        entry.exercise != null &&
        entry.exercise?.type != ExerciseType.cardio;
    final targetLoad = formatWorkoutTargetLoad(
      targetWeightKg: plan.targetWeightKg,
      targetLoadType: plan.targetLoadType,
      targetLoadValue: plan.targetLoadValue,
      targetLoadUnit: plan.targetLoadUnit,
      targetLoadBasis: plan.targetLoadBasis,
    );
    final plannedDetails = [
      '${plan.plannedSets} planned ${plan.plannedSets == 1 ? 'set' : 'sets'}',
      if (plan.targetRepetitions != null)
        '${plan.targetRepetitions} target reps',
      if (targetLoad != null) '$targetLoad target',
    ].join(' · ');
    final planNotes = plan.notes?.trim();
    return Card(
      key: Key('template_log_exercise_$index'),
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      color: theme.colorScheme.surfaceContainerLow,
      child: KeyedSubtree(
        key: entry.cardScrollKey,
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
                        if (entry.exercise!.type == ExerciseType.cardio)
                          'Cardio',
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Planned only · $plannedDetails',
                        key: Key('template_plan_only_$index'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (planNotes != null && planNotes.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Notes: $planNotes',
                          key: Key('template_plan_notes_$index'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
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
              if (entry.exercise?.type != ExerciseType.cardio) ...[
                const SizedBox(height: AppSpacing.sm),
                KeyedSubtree(
                  key: entry.loadSectionKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (entry.isLegacyUnspecified &&
                          entry.loadBasis == null) ...[
                        Text(
                          'Historical target basis is unspecified. Select Total or Per hand for your logged sets.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final stackedDropdown = _usesStackedExerciseOption(
                            context,
                          );
                          final stacked =
                              constraints.maxWidth < 360 || stackedDropdown;
                          final typeField = KeyedSubtree(
                            key: ValueKey(
                              'template_load_type_state_${index}_${entry.loadType.storageValue}',
                            ),
                            child: DropdownButtonFormField<WorkoutLoadType>(
                              key: Key('template_load_type_$index'),
                              isExpanded: true,
                              isDense: !stackedDropdown,
                              itemHeight: null,
                              initialValue: entry.loadType,
                              decoration: const InputDecoration(
                                labelText: 'Load type',
                              ),
                              items: [
                                for (final type in WorkoutLoadType.values)
                                  DropdownMenuItem(
                                    value: type,
                                    child: Text(
                                      formatWorkoutLoadType(type),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: !controlsEnabled
                                  ? null
                                  : (next) {
                                      if (next == null) return;
                                      setState(() {
                                        entry.loadType = next;
                                        entry.loadUnit = defaultUnitForLoadType(
                                          next,
                                          currentMassUnit: entry.loadUnit,
                                        );
                                        entry.loadBasis =
                                            defaultBasisForLoadType(
                                              next,
                                              currentMassBasis: entry.loadBasis,
                                            );
                                        if (next ==
                                            WorkoutLoadType.bodyweight) {
                                          for (final set in entry.sets) {
                                            set.weight.clear();
                                          }
                                        }
                                        entry.loadError = null;
                                        _templateFormError = null;
                                      });
                                    },
                            ),
                          );
                          if (entry.loadType != WorkoutLoadType.mass) {
                            return typeField;
                          }
                          final unitField = KeyedSubtree(
                            key: ValueKey(
                              'template_load_unit_state_${index}_${entry.loadUnit.storageValue}',
                            ),
                            child: DropdownButtonFormField<WorkoutLoadUnit>(
                              key: Key('template_load_unit_$index'),
                              isExpanded: true,
                              isDense: !stackedDropdown,
                              itemHeight: null,
                              initialValue:
                                  (entry.loadUnit == WorkoutLoadUnit.kg ||
                                      entry.loadUnit == WorkoutLoadUnit.lb)
                                  ? entry.loadUnit
                                  : WorkoutLoadUnit.kg,
                              decoration: const InputDecoration(
                                labelText: 'Unit',
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: WorkoutLoadUnit.kg,
                                  child: Text('kg'),
                                ),
                                DropdownMenuItem(
                                  value: WorkoutLoadUnit.lb,
                                  child: Text('lb'),
                                ),
                              ],
                              onChanged: !controlsEnabled
                                  ? null
                                  : (unit) {
                                      if (unit == null) return;
                                      setState(() {
                                        entry.loadUnit = unit;
                                        entry.loadError = null;
                                        _templateFormError = null;
                                      });
                                    },
                            ),
                          );
                          final basisField = KeyedSubtree(
                            key: ValueKey(
                              'template_load_basis_state_${index}_${entry.loadBasis?.storageValue ?? 'unset'}',
                            ),
                            child: DropdownButtonFormField<WorkoutLoadBasis>(
                              key: Key('template_load_basis_$index'),
                              isExpanded: true,
                              isDense: !stackedDropdown,
                              itemHeight: null,
                              initialValue:
                                  (entry.loadBasis == WorkoutLoadBasis.total ||
                                      entry.loadBasis ==
                                          WorkoutLoadBasis.perHand)
                                  ? entry.loadBasis
                                  : null,
                              decoration: const InputDecoration(
                                labelText: 'Basis',
                              ),
                              hint: const Text('Select basis'),
                              items: const [
                                DropdownMenuItem(
                                  value: WorkoutLoadBasis.total,
                                  child: Text(
                                    'Total',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: WorkoutLoadBasis.perHand,
                                  child: Text(
                                    'Per hand',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                              onChanged: !controlsEnabled
                                  ? null
                                  : (basis) => setState(() {
                                      entry.loadBasis = basis;
                                      entry.loadError = null;
                                      _templateFormError = null;
                                    }),
                            ),
                          );
                          if (stacked) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                typeField,
                                const SizedBox(height: AppSpacing.xs),
                                unitField,
                                const SizedBox(height: AppSpacing.xs),
                                basisField,
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              typeField,
                              const SizedBox(height: AppSpacing.xs),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: unitField),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(child: basisField),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      if (entry.loadError != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: Text(
                            entry.loadError!,
                            key: Key('template_load_error_$index'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              for (var setIndex = 0; setIndex < entry.sets.length; setIndex++)
                Padding(
                  key: ObjectKey(entry.sets[setIndex]),
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final set = entry.sets[setIndex];
                      final isBodyweight =
                          entry.loadType == WorkoutLoadType.bodyweight;
                      final textScale = MediaQuery.textScalerOf(context)
                          .scale(1);
                      final stackFields =
                          constraints.maxWidth < 340 || textScale >= 1.5;
                      final stackLabel =
                          constraints.maxWidth < 460 || textScale >= 1.5;
                      final valueLabel = switch (entry.loadType) {
                        WorkoutLoadType.mass => 'Actual weight',
                        WorkoutLoadType.plateCount => 'Actual plates',
                        WorkoutLoadType.resistanceLevel => 'Actual level',
                        WorkoutLoadType.bodyweight => '',
                      };
                      final suffixText = switch (entry.loadType) {
                        WorkoutLoadType.mass => formatWorkoutLoadUnit(
                          entry.loadUnit == WorkoutLoadUnit.lb
                              ? WorkoutLoadUnit.lb
                              : WorkoutLoadUnit.kg,
                        ),
                        WorkoutLoadType.plateCount => 'plates',
                        WorkoutLoadType.resistanceLevel => 'level',
                        WorkoutLoadType.bodyweight => '',
                      };
                      final repsField = KeyedSubtree(
                        key: set.repsScrollKey,
                        child: TextFormField(
                          key: Key('template_set_reps_${index}_$setIndex'),
                          controller: set.repetitions,
                          enabled: controlsEnabled,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) {
                            if (_templateFormError != null) {
                              setState(() => _templateFormError = null);
                            }
                          },
                          decoration: const InputDecoration(
                            labelText: 'Actual reps',
                            suffixText: 'reps',
                            errorMaxLines: 3,
                          ),
                          validator: _positiveInteger,
                        ),
                      );
                      final loadField = isBodyweight
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.sm,
                              ),
                              child: Text(
                                'Bodyweight',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            )
                          : KeyedSubtree(
                              key: set.weightScrollKey,
                              child: TextFormField(
                                key: Key(
                                  'template_set_weight_${index}_$setIndex',
                                ),
                                controller: set.weight,
                                enabled: controlsEnabled,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                textInputAction: TextInputAction.next,
                                onChanged: (_) {
                                  if (_templateFormError != null) {
                                    setState(() => _templateFormError = null);
                                  }
                                },
                                decoration: InputDecoration(
                                  labelText: valueLabel,
                                  suffixText: suffixText,
                                  errorMaxLines: 3,
                                ),
                                validator: (value) =>
                                    _templateLoadValueValidator(
                                      value,
                                      loadType: entry.loadType,
                                      loadUnit: entry.loadUnit,
                                      loadBasis: entry.loadBasis,
                                    ),
                              ),
                            );
                      final removeButton = IconButton(
                        key: Key('template_set_remove_${index}_$setIndex'),
                        tooltip: 'Remove actual set ${setIndex + 1}',
                        onPressed: !controlsEnabled
                            ? null
                            : () => setState(() {
                                _scheduleControllerDisposals([
                                  entry.removeSet(setIndex),
                                ]);
                                entry.setsError = null;
                                _templateFormError = null;
                              }),
                        icon: const Icon(Icons.remove_circle_outline),
                      );
                      if (stackFields || isBodyweight) {
                        return Container(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Actual set ${setIndex + 1}',
                                      style: theme.textTheme.titleSmall,
                                    ),
                                  ),
                                  removeButton,
                                ],
                              ),
                              repsField,
                              const SizedBox(height: AppSpacing.sm),
                              loadField,
                            ],
                          ),
                        );
                      }
                      if (stackLabel) {
                        return Container(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Actual set ${setIndex + 1}',
                                      style: theme.textTheme.titleSmall,
                                    ),
                                  ),
                                  removeButton,
                                ],
                              ),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: repsField),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(child: loadField),
                                ],
                              ),
                            ],
                          ),
                        );
                      }
                      return Row(
                        children: [
                          SizedBox(
                            width: 86,
                            child: Text('Actual set ${setIndex + 1}'),
                          ),
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: repsField),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(child: loadField),
                                removeButton,
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              if (entry.exercise?.type != ExerciseType.cardio)
                KeyedSubtree(
                  key: entry.setsSectionKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (entry.setsError != null) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                          child: Semantics(
                            container: true,
                            liveRegion: true,
                            child: Text(
                              entry.setsError!,
                              key: Key('template_sets_error_$index'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ),
                        ),
                      ],
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          key: Key('template_add_actual_set_$index'),
                          onPressed:
                              !controlsEnabled ||
                                  entry.sets.length >= maxManualWorkoutSetCount
                              ? null
                              : () => setState(() {
                                  entry.addSet();
                                  entry.setsError = null;
                                  _templateFormError = null;
                                }),
                          icon: const Icon(Icons.add),
                          label: const Text('Add actual set'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _delete(WorkoutSession session) async {
    final repository = widget.sessions;
    if (repository == null ||
        !session.isManualLog ||
        _deletingSessionIds.contains(session.id)) {
      return;
    }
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
    if (confirmed != true ||
        !mounted ||
        _deletingSessionIds.contains(session.id)) {
      return;
    }
    setState(() => _deletingSessionIds.add(session.id));
    WorkoutResult<void> result;
    try {
      result = await repository.deleteManualExercise(session.id);
    } catch (_) {
      result = const WorkoutFailure(WorkoutFailureKind.unexpected);
    } finally {
      if (mounted) {
        setState(() => _deletingSessionIds.remove(session.id));
      } else {
        _deletingSessionIds.remove(session.id);
      }
    }
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<void>():
        unawaited(
          WorkoutReminderScope.syncCompletionIfPresent(
            context,
            ownerUserId: session.ownerId,
            localDate: session.startedAt.toLocal(),
          ),
        );
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Exercise log deleted.')));
        await Future.wait([_refreshSummaries(), _loadRecent()]);
      case WorkoutFailure<void>(:final kind):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_deleteFailureMessage(kind))));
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
    final result = await Navigator.of(context)
        .push<WorkoutSessionDetailsResult>(
          MaterialPageRoute<WorkoutSessionDetailsResult>(
            builder: (_) => WorkoutSessionDetailsPage(
              sessionId: session.id,
              sessions: sessions,
              sets: sets,
              exercises: widget.exercises,
            ),
          ),
        );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.deleted ? 'Workout deleted.' : 'Workout updated.'),
      ),
    );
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
            retrySemanticsLabel: 'Retry loading recent workout logs',
            onRetry: _loadRecent,
          ),
        ],
        if (!_loadingHistory && _hasStrengthMetadataFailure) ...[
          const SizedBox(height: AppSpacing.sm),
          _InlineErrorNotice(
            key: const Key('recent_workout_logs_metadata_error'),
            retryKey: const Key('recent_workout_logs_metadata_retry'),
            message: _retryingMetadata
                ? 'Retrying set details…'
                : 'Set details could not be loaded for some strength logs.',
            retrySemanticsLabel: 'Retry loading set details',
            onRetry: _retryingMetadata ? null : _retryStrengthMetadata,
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
                    child: ExcludeSemantics(
                      child: Icon(
                        Icons.event_note_outlined,
                        size: AppIconSizes.standard,
                        color: colors.primary,
                      ),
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
              deleting: _deletingSessionIds.contains(_recentLogs[index].id),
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
                  widget.sessions != null && session.isManualLog
                      ? () => _delete(session)
                      : null,
                _RecentCardioWorkoutLog() => null,
              },
            ),
      ],
    );
  }

  Widget _buildLoggingHeaderWithMotion(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final brand =
        theme.extension<AppBrandColors>() ??
        (isDark ? AppBrandColors.dark : AppBrandColors.light);
    return AmbientMotionHost(
      key: const Key('workout_logging_motion_host'),
      visible: widget.visible,
      duration: FitTrackMotion.ambientPulse,
      isolateRepaint: false,
      child: FitTrackAmbientBackdrop(
        key: const Key('workout_logging_header_motion_backdrop'),
        primaryStyle: FitTrackAmbientStyle.energyPulse,
        accentColor: isDark ? brand.electricLime : AppColors.dataBlue,
        intensity: isDark ? 0.56 : 0.52,
        opacity: isDark ? 0.16 : 0.14,
        visible: widget.visible,
        child: const SectionHeader(
          title: 'Log Workout',
          prominent: true,
          subtitle: 'Record your completed exercise, track your performance, and keep your workout history up to date.',
          key: Key('manual_workout_heading'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compactWidth = constraints.maxWidth < 600;
        final horizontalPadding = compactWidth ? AppSpacing.md : AppSpacing.lg;
        final sectionGap = compactWidth ? AppSpacing.md : AppSpacing.lg;
        return CustomScrollView(
          key: const Key('workout_logging_scroll'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                widget.sectionSwitcher == null ? AppSpacing.sm : AppSpacing.md,
                horizontalPadding,
                AppSpacing.lg,
              ),
              sliver: SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.pageContentWide,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.sectionSwitcher != null) ...[
                          widget.sectionSwitcher!,
                          const SizedBox(height: AppSpacing.md),
                        ],
                        _buildLoggingHeaderWithMotion(theme),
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
                        SizedBox(height: sectionGap),
                        if (_effectiveTemplate == null)
                          _manualLogCard(theme)
                        else
                          _templateBatchCard(theme),
                        SizedBox(height: sectionGap),
                        _buildRecentWorkoutLogsSection(theme),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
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
    final strengthExercisesSection = summary?.completedStrengthExercises;
    final strengthExercisesCount =
        strengthExercisesSection is HomeDashboardAvailable<int>
        ? strengthExercisesSection.value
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
    int? estimatedStrengthSeconds;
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
      final estimatedStrength = summary.estimatedStrengthDurationSeconds;
      if (estimatedStrength is HomeDashboardAvailable<int?>) {
        estimatedStrengthSeconds = estimatedStrength.value;
      }
      if (cardioSection is HomeDashboardAvailable<CardioAnalytics>) {
        cardioSeconds = cardioSection.value.durationSeconds;
      } else {
        cardioDurationUnavailable = true;
      }
    }
    if (strengthCount == 0) {
      strengthSeconds = 0;
      estimatedStrengthSeconds = 0;
    }

    final hasEstimatedStrength =
        estimatedStrengthSeconds != null && estimatedStrengthSeconds > 0;

    final dailyPartialUnavailable =
        !loadingDaily &&
        daily != null &&
        dailyError == null &&
        (strengthCountSection is! HomeDashboardAvailable<int> ||
            strengthExercisesSection is! HomeDashboardAvailable<int> ||
            cardioSection is! HomeDashboardAvailable<CardioAnalytics>);

    final noActivities =
        !loadingDaily &&
        dailyError == null &&
        strengthCount == 0 &&
        strengthExercisesCount == 0 &&
        cardioCount == 0 &&
        strengthCountSection is HomeDashboardAvailable<int> &&
        !strengthCountSection.partial &&
        strengthExercisesSection is HomeDashboardAvailable<int> &&
        !strengthExercisesSection.partial &&
        cardioSection is HomeDashboardAvailable<CardioAnalytics> &&
        !cardioSection.partial;

    final activityDate = daily?.date;
    final dateLabel = activityDate == null
        ? null
        : MaterialLocalizations.of(context).formatMediumDate(
            DateTime(activityDate.year, activityDate.month, activityDate.day),
          );
    final int? dailyTotal = switch ((strengthSeconds, cardioSeconds)) {
      (final s?, final c?) => s + c,
      (final s?, null) => s,
      (null, final c?) => c,
      (null, null) => null,
    };

    final strengthDurationLabel = strengthDurationUnavailable
        ? 'Unavailable'
        : strengthCount == 0
        ? 'No activity'
        : strengthSeconds == null
        ? 'Not recorded'
        : _duration(strengthSeconds);
    final strengthDurationSupporting =
        estimatedStrengthSeconds != null && estimatedStrengthSeconds > 0
        ? strengthSeconds == null
              ? 'Est. ~${_duration(estimatedStrengthSeconds)} (excluded)'
              : '+ ~${_duration(estimatedStrengthSeconds)} est.'
        : null;
    final cardioDurationLabel = cardioDurationUnavailable
        ? 'Unavailable'
        : cardioCount == 0
        ? 'No activity'
        : cardioSeconds == null
        ? 'Not recorded'
        : _duration(cardioSeconds);
    final combinedDurationLabel = dailyTotal == null
        ? (strengthDurationUnavailable && cardioDurationUnavailable
              ? 'Unavailable'
              : 'Not recorded')
        : noActivities
        ? 'No activity'
        : _duration(dailyTotal);
    final combinedNotes = <String>[
      if (estimatedStrengthSeconds != null && estimatedStrengthSeconds > 0)
        '~${_duration(estimatedStrengthSeconds)} est. strength excluded',
      if (strengthDurationUnavailable && !cardioDurationUnavailable)
        'Strength unavailable',
      if (cardioDurationUnavailable && !strengthDurationUnavailable)
        'Cardio unavailable',
    ];
    final combinedDurationSupporting = combinedNotes.isEmpty
        ? null
        : combinedNotes.join(' · ');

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
      accentColor: colors.primary,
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
              retrySemanticsLabel: 'Retry loading activity summaries',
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
                  ExcludeSemantics(
                    child: Icon(
                      Icons.event_note_outlined,
                      size: AppIconSizes.standard,
                      color: colors.onSurfaceVariant,
                    ),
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
                retrySemanticsLabel: 'Retry loading activity summaries',
                onRetry: isLoading ? null : onRetry,
              ),
              const SizedBox(height: AppSpacing.sm),
            ] else if (dailyPartialUnavailable) ...[
              _InlineErrorNotice(
                key: const Key('today_activity_partial_error'),
                message: 'Some activity data could not be loaded.',
                retrySemanticsLabel: 'Retry loading activity summaries',
                onRetry: isLoading ? null : onRetry,
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                final strengthCard = _ActivityCountCard(
                  key: const Key('today_strength_workouts_card'),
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
                final exercisesCard = _ActivityCountCard(
                  key: const Key('today_completed_exercises_card'),
                  label: 'Completed exercises',
                  value: strengthExercisesCount?.toString() ?? 'Unavailable',
                  supportingText: strengthExercisesCount == null
                      ? 'Exercise records unavailable.'
                      : strengthExercisesCount == 0
                      ? 'None completed today.'
                      : 'Strength exercises today.',
                  icon: Icons.check_circle_outline,
                  iconColor: strengthColor,
                  iconBackground: strengthContainer,
                );
                final cardioCard = _ActivityCountCard(
                  key: const Key('today_cardio_activities_card'),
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
                if (constraints.maxWidth >= 600 && textScale < 1.5) {
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: strengthCard),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: exercisesCard),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: cardioCard),
                      ],
                    ),
                  );
                }
                if (constraints.maxWidth >= 460 && textScale < 1.5) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: strengthCard),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(child: exercisesCard),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      cardioCard,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    strengthCard,
                    const SizedBox(height: AppSpacing.sm),
                    exercisesCard,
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
                  leading: ExcludeSemantics(
                    child: Icon(
                      Icons.directions_run_outlined,
                      color: cardioColor,
                      size: AppIconSizes.standard,
                    ),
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
                  key: const Key('today_strength_duration_tile'),
                  label: 'Strength',
                  value: strengthDurationLabel,
                  supportingText: strengthDurationSupporting,
                );
                final cardioTile = _DurationTile(
                  key: const Key('today_cardio_duration_tile'),
                  label: 'Cardio',
                  value: cardioDurationLabel,
                );
                final combinedTile = _DurationTile(
                  key: const Key('today_combined_duration_tile'),
                  label: 'Combined recorded duration',
                  value: combinedDurationLabel,
                  supportingText: combinedDurationSupporting,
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
                if (hasEstimatedStrength)
                  _Legend(
                    color: strengthColor,
                    label: 'Estimated strength (excluded)',
                    outlined: true,
                  ),
                _Legend(color: cardioColor, label: 'Recorded cardio'),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _DailyBars(
              strength: strengthSeconds,
              estimatedStrength: estimatedStrengthSeconds,
              cardio: cardioSeconds,
              strengthCount: strengthCount,
              cardioCount: cardioCount,
              strengthUnavailable: strengthDurationUnavailable,
              cardioUnavailable: cardioDurationUnavailable,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Recorded totals include cardio and active-timer or user-entered strength duration. Estimated strength duration is shown separately.',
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
              retrySemanticsLabel: 'Retry loading activity summaries',
              onRetry: isLoading ? null : onRetry,
            )
          else if (weekly != null) ...[
            if (weeklyError != null) ...[
              _InlineErrorNotice(
                key: const Key('today_activity_weekly_error'),
                message: weeklyError!,
                retrySemanticsLabel: 'Retry loading activity summaries',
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
    super.key,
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
                    dimension: AppIconSizes.large,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: iconBackground,
                        borderRadius: BorderRadius.circular(AppRadii.compact),
                      ),
                      child: ExcludeSemantics(
                        child: Icon(
                          icon,
                          size: AppIconSizes.standard,
                          color: iconColor,
                        ),
                      ),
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
    this.supportingText,
    this.emphasized = false,
    super.key,
  });

  final String label;
  final String value;
  final String? supportingText;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final brand = context.brandColors;
    final background = emphasized
        ? brand.surface
        : surfaces?.raised ?? colors.surfaceContainer;
    final labelColor = emphasized ? brand.onSurface : colors.onSurfaceVariant;
    final valueColor = emphasized ? brand.electricLime : colors.onSurface;
    final semanticsLabel = supportingText == null
        ? '$label: $value'
        : '$label: $value. $supportingText';
    return Semantics(
      container: true,
      label: semanticsLabel,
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
              if (supportingText != null) ...[
                const SizedBox(height: 2),
                Text(
                  supportingText!,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: emphasized
                        ? brand.onSurface.withValues(alpha: 0.78)
                        : colors.onSurfaceVariant,
                  ),
                ),
              ],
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
    this.retrySemanticsLabel,
    super.key,
  });

  final String message;
  final VoidCallback? onRetry;
  final Key? retryKey;
  final String? retrySemanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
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
                ExcludeSemantics(
                  child: Icon(
                    Icons.error_outline,
                    size: AppIconSizes.standard,
                    color: colors.onErrorContainer,
                  ),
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
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              icon: const ExcludeSemantics(
                child: Icon(Icons.refresh, size: AppIconSizes.small),
              ),
              label: Text('Retry', semanticsLabel: retrySemanticsLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyBars extends StatelessWidget {
  const _DailyBars({
    required this.strength,
    required this.estimatedStrength,
    required this.cardio,
    required this.strengthCount,
    required this.cardioCount,
    required this.strengthUnavailable,
    required this.cardioUnavailable,
  });

  final int? strength;
  final int? estimatedStrength;
  final int? cardio;
  final int? strengthCount;
  final int? cardioCount;
  final bool strengthUnavailable;
  final bool cardioUnavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final items = [
      (
        label: 'Strength',
        seconds: strength,
        estimatedSeconds: estimatedStrength,
        count: strengthCount,
        unavailable: strengthUnavailable,
        color: colors.primary,
      ),
      (
        label: 'Cardio',
        seconds: cardio,
        estimatedSeconds: null as int?,
        count: cardioCount,
        unavailable: cardioUnavailable,
        color: theme.brightness == Brightness.dark
            ? colors.tertiary
            : AppColors.deepCoral,
      ),
    ];
    final maxValue = items
        .map((item) => (item.seconds ?? 0) + (item.estimatedSeconds ?? 0))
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
              final hasEstimated =
                  item.estimatedSeconds != null && item.estimatedSeconds! > 0;
              final isEstimatedOnly =
                  !item.unavailable &&
                  item.count != 0 &&
                  item.seconds == null &&
                  hasEstimated;
              final String valueText;
              final String semanticsLabel;
              if (item.unavailable) {
                valueText = 'Unavailable';
                semanticsLabel = '${item.label} recorded duration: Unavailable';
              } else if (item.count == 0) {
                valueText = 'No activity';
                semanticsLabel = '${item.label} recorded duration: No activity';
              } else if (item.seconds != null) {
                final recordedText = _duration(item.seconds!);
                if (hasEstimated) {
                  final estText = _duration(item.estimatedSeconds!);
                  valueText = '$recordedText (+ ~$estText est.)';
                  semanticsLabel =
                      '${item.label} recorded duration: $recordedText; estimated: ~$estText (excluded from recorded total)';
                } else {
                  valueText = recordedText;
                  semanticsLabel =
                      '${item.label} recorded duration: $recordedText';
                }
              } else if (hasEstimated) {
                final estText = _duration(item.estimatedSeconds!);
                valueText = 'Est. ~$estText';
                semanticsLabel =
                    '${item.label}: no recorded duration; estimated ~$estText';
              } else {
                valueText = 'Not recorded';
                semanticsLabel =
                    '${item.label} recorded duration: Not recorded';
              }

              final recordedFraction =
                  item.unavailable || item.count == 0 || item.seconds == null
                  ? 0.0
                  : item.seconds! / maxValue;
              final estimatedFraction =
                  item.unavailable || item.count == 0 || !hasEstimated
                  ? 0.0
                  : item.estimatedSeconds! / maxValue;

              final labelStyle = DefaultTextStyle.of(context).style.merge(
                theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              );
              final valueStyle = DefaultTextStyle.of(context).style.merge(
                AppTypography.metricSmall(theme.brightness).copyWith(
                  color: isEstimatedOnly
                      ? colors.onSurfaceVariant
                      : colors.onSurface,
                ),
              );
              final textScaler = MediaQuery.textScalerOf(context);
              final textDirection = Directionality.of(context);
              return Semantics(
                label: semanticsLabel,
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final labelPainter = TextPainter(
                            text: TextSpan(text: item.label, style: labelStyle),
                            textDirection: textDirection,
                            textScaler: textScaler,
                            maxLines: 1,
                          )..layout();
                          final valuePainter = TextPainter(
                            text: TextSpan(text: valueText, style: valueStyle),
                            textDirection: textDirection,
                            textScaler: textScaler,
                            maxLines: 1,
                          )..layout();
                          final shouldStack =
                              constraints.maxWidth.isFinite &&
                              labelPainter.width.ceilToDouble() +
                                      AppSpacing.sm +
                                      valuePainter.width.ceilToDouble() >
                                  constraints.maxWidth;
                          labelPainter.dispose();
                          valuePainter.dispose();

                          if (shouldStack) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.label, style: labelStyle),
                                const SizedBox(height: AppSpacing.xs),
                                Text(valueText, style: valueStyle),
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(
                                child: Text(item.label, style: labelStyle),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Text(valueText, style: valueStyle),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadii.compact),
                        child: Container(
                          height: 10,
                          color: colors.surfaceContainerHighest,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final totalWidth = constraints.maxWidth;
                              final recordedWidth =
                                  (totalWidth * recordedFraction).clamp(
                                    0.0,
                                    totalWidth,
                                  );
                              final estimatedWidth =
                                  (totalWidth * estimatedFraction).clamp(
                                    0.0,
                                    totalWidth - recordedWidth,
                                  );
                              return Row(
                                children: [
                                  if (recordedWidth > 0)
                                    Container(
                                      width: recordedWidth,
                                      height: 10,
                                      color: item.color,
                                    ),
                                  if (estimatedWidth > 0)
                                    Container(
                                      width: estimatedWidth,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: item.color.withValues(
                                          alpha: 0.25,
                                        ),
                                        border: Border.all(
                                          color: item.color,
                                          width: 1,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.compact,
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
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
    final hasEstimatedInWeek = days.any(
      (day) => (day.estimatedStrengthDurationSeconds ?? 0) > 0,
    );
    final maximum = days
        .map(
          (day) =>
              (day.strengthDurationSeconds ?? 0) +
              (day.cardioDurationSeconds ?? 0) +
              (day.estimatedStrengthDurationSeconds ?? 0),
        )
        .fold<int>(1, (a, b) => a > b ? a : b);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return Column(
      key: const Key('today_weekly_bars'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasEstimatedInWeek) ...[
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              _Legend(color: colors.primary, label: 'Recorded'),
              _Legend(
                color: colors.primary,
                label: 'Estimated strength (excluded)',
                outlined: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        SizedBox(
          height: ((hasEstimatedInWeek ? 136 : 124) * scale).toDouble(),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final day in days)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final recorded =
                          (day.strengthDurationSeconds ?? 0) +
                          (day.cardioDurationSeconds ?? 0);
                      final estimated =
                          day.estimatedStrengthDurationSeconds ?? 0;
                      final hasRecorded = recorded > 0;
                      final hasEstimated = estimated > 0;
                      final hasCounts =
                          (day.completedStrengthWorkouts ?? 0) > 0 ||
                          (day.cardioActivities ?? 0) > 0;
                      final sourceUnavailable =
                          day.completedStrengthWorkouts == null &&
                          day.cardioActivities == null &&
                          day.strengthDurationSeconds == null &&
                          day.cardioDurationSeconds == null &&
                          !hasEstimated;
                      final noActivity =
                          !sourceUnavailable &&
                          !hasCounts &&
                          !hasRecorded &&
                          !hasEstimated;

                      final weekdayLabel = _weekdayFull(day.date);
                      final String semanticsLabel;
                      if (sourceUnavailable) {
                        semanticsLabel = '$weekdayLabel activity: unavailable';
                      } else if (hasRecorded && hasEstimated) {
                        semanticsLabel =
                            '$weekdayLabel recorded activity: ${_duration(recorded)}; estimated strength: ~${_duration(estimated)} (excluded from recorded total)';
                      } else if (!hasRecorded && hasEstimated) {
                        semanticsLabel =
                            '$weekdayLabel: no recorded duration; estimated strength: ~${_duration(estimated)}';
                      } else if (hasCounts && !hasRecorded) {
                        semanticsLabel =
                            '$weekdayLabel: activity logged, duration not recorded';
                      } else if (noActivity) {
                        semanticsLabel = '$weekdayLabel: no activity';
                      } else {
                        semanticsLabel =
                            '$weekdayLabel recorded activity: ${_duration(recorded)}';
                      }

                      final labelStyle = theme.textTheme.labelSmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      );

                      final Widget topLabel;
                      if (sourceUnavailable ||
                          (hasCounts && !hasRecorded && !hasEstimated)) {
                        topLabel = Text(
                          '—',
                          maxLines: 1,
                          style: labelStyle?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        );
                      } else if (hasRecorded && hasEstimated) {
                        topLabel = Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _compactDuration(recorded),
                              maxLines: 1,
                              style: labelStyle?.copyWith(
                                color: colors.onSurface,
                              ),
                            ),
                            Text(
                              '~${_compactDuration(estimated)}',
                              maxLines: 1,
                              style: labelStyle?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        );
                      } else if (!hasRecorded && hasEstimated) {
                        topLabel = Text(
                          '~${_compactDuration(estimated)}',
                          maxLines: 1,
                          style: labelStyle?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        );
                      } else {
                        topLabel = Text(
                          _compactDuration(recorded),
                          maxLines: 1,
                          style: labelStyle?.copyWith(
                            color: noActivity
                                ? colors.onSurfaceVariant
                                : colors.onSurface,
                          ),
                        );
                      }

                      return Semantics(
                        label: semanticsLabel,
                        child: ExcludeSemantics(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: topLabel,
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                Expanded(
                                  child: LayoutBuilder(
                                    builder: (context, constraints) {
                                      final maxHeight = constraints.maxHeight;
                                      final recordedMin = maxHeight < 2.0
                                          ? maxHeight
                                          : 2.0;
                                      final recordedHeight =
                                          sourceUnavailable ||
                                              !hasRecorded ||
                                              maxHeight <= 0
                                          ? 0.0
                                          : (maxHeight * recorded / maximum)
                                                .clamp(recordedMin, maxHeight);
                                      final remainingHeight =
                                          (maxHeight - recordedHeight).clamp(
                                            0.0,
                                            maxHeight,
                                          );
                                      final estimatedMin = remainingHeight < 2.0
                                          ? remainingHeight
                                          : 2.0;
                                      final estimatedHeight =
                                          sourceUnavailable ||
                                              !hasEstimated ||
                                              remainingHeight <= 0
                                          ? 0.0
                                          : (maxHeight * estimated / maximum)
                                                .clamp(
                                                  estimatedMin,
                                                  remainingHeight,
                                                );
                                      return Align(
                                        alignment: Alignment.bottomCenter,
                                        child: FractionallySizedBox(
                                          widthFactor: 0.62,
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.end,
                                            children: [
                                              if (estimatedHeight > 0)
                                                Container(
                                                  height: estimatedHeight,
                                                  decoration: BoxDecoration(
                                                    color: colors.primary
                                                        .withValues(
                                                          alpha: 0.25,
                                                        ),
                                                    border: Border.all(
                                                      color: colors.primary,
                                                      width: 1,
                                                    ),
                                                    borderRadius: BorderRadius.vertical(
                                                      top:
                                                          const Radius.circular(
                                                            AppSpacing.xs,
                                                          ),
                                                      bottom: recordedHeight > 0
                                                          ? Radius.zero
                                                          : const Radius.circular(
                                                              AppSpacing.xs,
                                                            ),
                                                    ),
                                                  ),
                                                ),
                                              if (recordedHeight > 0)
                                                Container(
                                                  height: recordedHeight,
                                                  decoration: BoxDecoration(
                                                    color: colors.primary,
                                                    borderRadius: BorderRadius.vertical(
                                                      top: estimatedHeight > 0
                                                          ? Radius.zero
                                                          : const Radius.circular(
                                                              AppSpacing.xs,
                                                            ),
                                                      bottom:
                                                          const Radius.circular(
                                                            AppSpacing.xs,
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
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
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.color,
    required this.label,
    this.outlined = false,
  });
  final Color color;
  final String label;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: outlined ? color.withValues(alpha: 0.25) : color,
            border: outlined ? Border.all(color: color, width: 1) : null,
            shape: BoxShape.circle,
          ),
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
    required this.loadType,
    required this.loadUnit,
    required this.loadBasis,
    this.enabled = true,
    this.onRemove,
    super.key,
  });

  final int index;
  final TextEditingController repetitions;
  final TextEditingController weight;
  final WorkoutLoadType loadType;
  final WorkoutLoadUnit loadUnit;
  final WorkoutLoadBasis? loadBasis;
  final bool enabled;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isBodyweight = loadType == WorkoutLoadType.bodyweight;
    final showCanonicalMassPreview =
        loadType == WorkoutLoadType.mass &&
        (loadUnit == WorkoutLoadUnit.lb ||
            loadBasis == WorkoutLoadBasis.perHand);
    final valueLabel = switch (loadType) {
      WorkoutLoadType.mass => 'Weight',
      WorkoutLoadType.plateCount => 'Plates',
      WorkoutLoadType.resistanceLevel => 'Level',
      WorkoutLoadType.bodyweight => '',
    };
    final suffixText = switch (loadType) {
      WorkoutLoadType.mass => formatWorkoutLoadUnit(
        loadUnit == WorkoutLoadUnit.lb
            ? WorkoutLoadUnit.lb
            : WorkoutLoadUnit.kg,
      ),
      WorkoutLoadType.plateCount => 'plates',
      WorkoutLoadType.resistanceLevel => 'level',
      WorkoutLoadType.bodyweight => '',
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final narrow = constraints.maxWidth < 340 || textScale >= 1.5;
        final repsField = TextFormField(
          key: Key('manual_set_reps_$index'),
          controller: repetitions,
          enabled: enabled,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Repetitions',
            suffixText: 'reps',
            errorMaxLines: 3,
          ),
          validator: _positiveInteger,
        );
        final loadField = isBodyweight
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Text(
                  'Bodyweight — no external mass recorded.',
                  key: Key('manual_set_bodyweight_$index'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            : TextFormField(
                key: Key('manual_set_weight_$index'),
                controller: weight,
                enabled: enabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: valueLabel,
                  suffixText: suffixText,
                  errorMaxLines: 3,
                ),
                validator: (value) => _loadValueValidator(
                  value,
                  loadType: loadType,
                  loadUnit: loadUnit,
                  loadBasis: loadBasis,
                ),
              );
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
                      onPressed: enabled ? onRemove : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                ],
              ),
              if (onRemove == null) const SizedBox(height: AppSpacing.xs),
              if (narrow || isBodyweight) ...[
                repsField,
                const SizedBox(height: AppSpacing.sm),
                loadField,
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: repsField),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: loadField),
                  ],
                ),
              if (showCanonicalMassPreview)
                ListenableBuilder(
                  listenable: weight,
                  builder: (context, _) {
                    final canonicalKg = previewCanonicalTotalMassKg(
                      rawValue: weight.text,
                      loadType: loadType,
                      loadUnit: loadUnit,
                      loadBasis: loadBasis,
                    );
                    if (canonicalKg == null) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: Text(
                        'Canonical total external mass: ${formatCompactWorkoutNumber(canonicalKg)} kg',
                        key: Key('manual_set_canonical_$index'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  },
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
  final repsScrollKey = GlobalKey();
  final weightScrollKey = GlobalKey();
  void dispose() {
    repetitions.dispose();
    weight.dispose();
  }
}

class _TemplateLogEntry {
  _TemplateLogEntry(
    this.planned,
    this.exercise, {
    required this.loadType,
    required this.loadUnit,
    required this.loadBasis,
    this.isLegacyUnspecified = false,
  }) : _initialLoadType = loadType,
       _initialLoadUnit = loadUnit,
       _initialLoadBasis = loadBasis;

  factory _TemplateLogEntry.fromPlan(
    WorkoutTemplateExercise planned,
    Exercise? exercise,
  ) {
    final defaults = _resolveInitialLoadForPlan(planned, exercise);
    return _TemplateLogEntry(
      planned,
      exercise,
      loadType: defaults.loadType,
      loadUnit: defaults.loadUnit,
      loadBasis: defaults.loadBasis,
      isLegacyUnspecified: defaults.isLegacyUnspecified,
    );
  }

  static ({
    WorkoutLoadType loadType,
    WorkoutLoadUnit loadUnit,
    WorkoutLoadBasis? loadBasis,
    bool isLegacyUnspecified,
  })
  _resolveInitialLoadForPlan(
    WorkoutTemplateExercise planned,
    Exercise? exercise,
  ) {
    final targetType = planned.targetLoadType;
    if (targetType != null) {
      final isLegacy =
          targetType == WorkoutLoadType.mass &&
          planned.targetLoadBasis == WorkoutLoadBasis.legacyUnspecified;
      return (
        loadType: targetType,
        loadUnit: planned.targetLoadUnit ?? defaultUnitForLoadType(targetType),
        loadBasis: isLegacy ? null : planned.targetLoadBasis,
        isLegacyUnspecified: isLegacy,
      );
    }
    if (planned.targetWeightKg != null) {
      return (
        loadType: WorkoutLoadType.mass,
        loadUnit: WorkoutLoadUnit.kg,
        loadBasis: null,
        isLegacyUnspecified: true,
      );
    }
    final catalogDefault = resolveDefaultLoadForExercise(exercise);
    if (catalogDefault != null) {
      return (
        loadType: catalogDefault.loadType,
        loadUnit: catalogDefault.loadUnit,
        loadBasis: catalogDefault.loadBasis,
        isLegacyUnspecified: false,
      );
    }
    return (
      loadType: WorkoutLoadType.mass,
      loadUnit: WorkoutLoadUnit.kg,
      loadBasis: null,
      isLegacyUnspecified: false,
    );
  }

  final WorkoutTemplateExercise planned;
  Exercise? exercise;
  final List<_SetControllers> sets = [];
  final cardScrollKey = GlobalKey();
  final loadSectionKey = GlobalKey();
  final setsSectionKey = GlobalKey();
  WorkoutLoadType loadType;
  WorkoutLoadUnit loadUnit;
  WorkoutLoadBasis? loadBasis;
  WorkoutLoadType _initialLoadType;
  WorkoutLoadUnit _initialLoadUnit;
  WorkoutLoadBasis? _initialLoadBasis;
  bool isLegacyUnspecified;
  String? loadError;
  String? setsError;

  bool get hasModifiedLoadConfig =>
      loadType != _initialLoadType ||
      loadUnit != _initialLoadUnit ||
      loadBasis != _initialLoadBasis;

  void markClean() {
    _initialLoadType = loadType;
    _initialLoadUnit = loadUnit;
    _initialLoadBasis = loadBasis;
  }

  void syncDefaultsFromResolvedExercise(Exercise? resolved) {
    final defaults = _resolveInitialLoadForPlan(planned, resolved);
    loadType = defaults.loadType;
    loadUnit = defaults.loadUnit;
    loadBasis = defaults.loadBasis;
    isLegacyUnspecified = defaults.isLegacyUnspecified;
    markClean();
  }

  void validateLoadConfig() {
    if (loadType == WorkoutLoadType.mass &&
        (loadBasis == null ||
            (loadBasis != WorkoutLoadBasis.total &&
                loadBasis != WorkoutLoadBasis.perHand))) {
      loadError =
          isLegacyUnspecified || loadBasis == WorkoutLoadBasis.legacyUnspecified
          ? 'Choose Total or Per hand before saving.'
          : 'Select Total or Per hand load basis.';
      return;
    }
    loadError = null;
  }

  void addSet() => sets.add(_SetControllers());

  _SetControllers removeSet(int index) => sets.removeAt(index);

  List<_SetControllers> takeSets() {
    final taken = List<_SetControllers>.of(sets);
    sets.clear();
    return taken;
  }

  void clearSets() {
    for (final set in sets) {
      set.dispose();
    }
    sets.clear();
  }

  void dispose() => clearSets();
}

bool _sameTemplateContent(WorkoutTemplate? a, WorkoutTemplate? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  if (a.id != b.id ||
      a.ownerId != b.ownerId ||
      a.name != b.name ||
      a.description != b.description ||
      a.exercises.length != b.exercises.length) {
    return false;
  }
  for (var i = 0; i < a.exercises.length; i++) {
    final left = a.exercises[i];
    final right = b.exercises[i];
    if (left.id != right.id ||
        left.templateId != right.templateId ||
        left.order != right.order ||
        left.plannedSets != right.plannedSets ||
        left.targetRepetitions != right.targetRepetitions ||
        left.targetWeightKg != right.targetWeightKg ||
        left.targetLoadType != right.targetLoadType ||
        left.targetLoadValue != right.targetLoadValue ||
        left.targetLoadUnit != right.targetLoadUnit ||
        left.targetLoadBasis != right.targetLoadBasis ||
        left.targetRestSeconds != right.targetRestSeconds ||
        left.notes != right.notes ||
        left.exercise.exerciseId != right.exercise.exerciseId ||
        left.exercise.isCustom != right.exercise.isCustom ||
        left.exercise.ownerUserId != right.exercise.ownerUserId) {
      return false;
    }
  }
  return true;
}

String? _positiveInteger(String? value) {
  final parsed = int.tryParse(value?.trim() ?? '');
  return parsed == null || parsed < 1 ? 'Enter a positive whole number.' : null;
}

String? _loadValueValidator(
  String? value, {
  required WorkoutLoadType loadType,
  required WorkoutLoadUnit loadUnit,
  required WorkoutLoadBasis? loadBasis,
}) {
  final result = validateAndResolveLoadInput(
    loadType: loadType,
    rawValue: value ?? '',
    loadUnit: loadUnit,
    loadBasis: loadBasis,
    optional: false,
  );
  return switch (result) {
    WorkoutLoadInputValid() => null,
    WorkoutLoadInputInvalid(:final message) => message,
  };
}

String? _templateLoadValueValidator(
  String? value, {
  required WorkoutLoadType loadType,
  required WorkoutLoadUnit loadUnit,
  required WorkoutLoadBasis? loadBasis,
}) {
  final effectiveBasis =
      loadType == WorkoutLoadType.mass &&
          (loadBasis == null || loadBasis == WorkoutLoadBasis.legacyUnspecified)
      ? WorkoutLoadBasis.total
      : loadBasis;
  return _loadValueValidator(
    value,
    loadType: loadType,
    loadUnit: loadUnit,
    loadBasis: effectiveBasis,
  );
}

String _duration(int seconds) => formatWorkoutDurationValue(seconds);

String _recordedDurationLabel(WorkoutSession session) =>
    formatWorkoutSessionDuration(session);

const int _maxManualDurationMinutes = 1440;

String? _optionalDurationMinutes(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return null;
  final minutes = int.tryParse(text);
  if (minutes == null || minutes < 1) {
    return 'Enter a positive whole number of minutes.';
  }
  if (minutes > _maxManualDurationMinutes) {
    return 'Maximum duration is 1,440 minutes (24 hours).';
  }
  return null;
}

String _compactDuration(int seconds) => formatWorkoutDurationValue(seconds);

String _weekday(DateTime value) =>
    const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][value.weekday - 1];

String _weekdayFull(DateTime value) => const [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
][value.weekday - 1];
String _saveError(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated => 'Sign in to save a workout.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'This exercise is not available to the active account.',
  WorkoutFailureKind.invalidData =>
    'Review the exercise and set values, then try again.',
  WorkoutFailureKind.notFound => 'The selected exercise could not be found.',
  WorkoutFailureKind.referenceConflict =>
    'The selected exercise or template reference is no longer available.',
  WorkoutFailureKind.conflict =>
    'The exercise could not be saved because it conflicts with existing data.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected => 'The workout could not be saved. Your entries are still here; retry when available.',
};

String _deleteFailureMessage(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated =>
    'Sign in again to delete this exercise log.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'This exercise log is not available to the active account.',
  WorkoutFailureKind.notFound =>
    'This exercise log was already removed or could not be found.',
  WorkoutFailureKind.referenceConflict => 'This exercise log could not be deleted because another record still references it.',
  WorkoutFailureKind.invalidData => 'This exercise log could not be deleted.',
  WorkoutFailureKind.conflict =>
    'This exercise log changed elsewhere. Refresh and try again.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected =>
    'The exercise log could not be deleted right now. Please try again.',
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

String _customExerciseLoadErrorMessage(
  ExerciseRepositoryFailureKind kind,
) => switch (kind) {
  ExerciseRepositoryFailureKind.unauthenticated =>
    'Sign in to load custom exercises. Built-in exercises remain available.',
  ExerciseRepositoryFailureKind.permissionDenied => 'Custom exercises are not available to this account. Built-in exercises remain available.',
  ExerciseRepositoryFailureKind.ownershipMismatch => 'Your session changed. Retry to load custom exercises for the active account.',
  ExerciseRepositoryFailureKind.invalidData => 'Some saved custom exercises could not be read. Built-in exercises remain available.',
  ExerciseRepositoryFailureKind.duplicateName => 'Duplicate custom exercise names need to be resolved. Built-in exercises remain available.',
  ExerciseRepositoryFailureKind.unavailable ||
  ExerciseRepositoryFailureKind.unexpected => 'Custom exercises could not be loaded. Built-in exercises remain available.',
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
          Text(exercise.name, maxLines: 2, overflow: TextOverflow.ellipsis),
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
  const _RecentStrengthWorkoutLog({
    required this.session,
    required this.sets,
    this.completedExercises,
    this.weightedVolumeKgReps,
    this.metadataFailed = false,
  });

  final WorkoutSession session;
  final List<WorkoutSet>? sets;
  final int? completedExercises;
  final double? weightedVolumeKgReps;
  final bool metadataFailed;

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

class _StrengthMetadataLoadResult {
  const _StrengthMetadataLoadResult({
    this.loadedSetsBySessionId = const {},
    this.completedExercisesBySessionId = const {},
    this.completedVolumeBySessionId = const {},
    this.failedSessionIds = const {},
  });

  final Map<String, List<WorkoutSet>> loadedSetsBySessionId;
  final Map<String, int> completedExercisesBySessionId;
  final Map<String, double> completedVolumeBySessionId;
  final Set<String> failedSessionIds;
}

class _CardioLoadResult {
  const _CardioLoadResult({this.items = const [], this.error});

  final List<_RecentCardioWorkoutLog> items;
  final String? error;
}

class _RecentWorkoutLogCard extends StatelessWidget {
  const _RecentWorkoutLogCard({
    required this.item,
    this.deleting = false,
    this.onTap,
    this.onDelete,
    super.key,
  });

  final _RecentWorkoutLogItem item;
  final bool deleting;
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
      case _RecentStrengthWorkoutLog(
        :final session,
        :final sets,
        :final completedExercises,
        :final weightedVolumeKgReps,
        :final metadataFailed,
      ):
        title = session.name;
        subtitle = 'Strength · $dateTimeLabel';
        icon = Icons.fitness_center_outlined;
        accentColor = strengthColor;
        iconBackground = strengthContainer;
        facts = [
          if (metadataFailed)
            (icon: Icons.info_outline, label: 'Set details unavailable')
          else ...[
            if (completedExercises != null)
              (
                icon: Icons.check_circle_outline,
                label:
                    '$completedExercises ${completedExercises == 1 ? 'exercise' : 'exercises'}',
              ),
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
              if (weightedVolumeKgReps != null && weightedVolumeKgReps > 0)
                (
                  icon: Icons.bar_chart_outlined,
                  label: '${_formatDecimal(weightedVolumeKgReps)} kg volume',
                ),
            ],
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
          onTap: deleting ? null : onTap,
          borderRadius: borderRadius,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final textScale = MediaQuery.textScalerOf(context).scale(1);
                    final compactHeader =
                        constraints.maxWidth < 320 || textScale >= 1.5;
                    final deleteButton = onDelete == null
                        ? null
                        : IconButton(
                            key: Key('recent_strength_delete_${item.id}'),
                            tooltip: 'Delete $title log',
                            onPressed: deleting ? null : onDelete,
                            icon: Icon(
                              Icons.delete_outline,
                              color: deleting
                                  ? colors.onSurface.withValues(alpha: 0.38)
                                  : colors.error,
                            ),
                          );
                    final chevron = onTap == null
                        ? null
                        : ExcludeSemantics(
                            child: Icon(
                              Icons.chevron_right,
                              size: AppIconSizes.standard,
                              color: colors.onSurfaceVariant,
                            ),
                          );
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: AppSizes.compactIconWell,
                          height: AppSizes.compactIconWell,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: iconBackground,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                          ),
                          child: ExcludeSemantics(
                            child: Icon(
                              icon,
                              size: AppIconSizes.standard,
                              color: accentColor,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: compactHeader ? AppSpacing.sm : AppSpacing.md,
                        ),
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
                        if (deleteButton != null || chevron != null) ...[
                          const SizedBox(width: AppSpacing.xs),
                          if (compactHeader &&
                              deleteButton != null &&
                              chevron != null)
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [deleteButton, chevron],
                            )
                          else
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [?deleteButton, ?chevron],
                            ),
                        ],
                      ],
                    );
                  },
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
        ExcludeSemantics(
          child: Icon(
            icon,
            size: AppIconSizes.small,
            color: colors.onSurfaceVariant,
          ),
        ),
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

String _strengthWeightLabel(List<WorkoutSet> sets) =>
    summarizeStrengthSetsLoad(sets);

String _cardioDuration(int seconds) => formatWorkoutDurationValue(seconds);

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
