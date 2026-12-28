import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/destination_empty_state.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'workout_load_formatting.dart';
import 'workout_load_input.dart';

class WorkoutTemplateEditorPage extends StatefulWidget {
  const WorkoutTemplateEditorPage({
    required this.repository,
    required this.exerciseRepository,
    this.template,
    this.duplicate = false,
    super.key,
  });

  final WorkoutTemplateRepository repository;
  final ExerciseRepository exerciseRepository;
  final WorkoutTemplate? template;
  final bool duplicate;

  @override
  State<WorkoutTemplateEditorPage> createState() =>
      _WorkoutTemplateEditorPageState();
}

class _WorkoutTemplateEditorPageState extends State<WorkoutTemplateEditorPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameFieldKey = GlobalKey();
  final _descriptionFieldKey = GlobalKey();
  final _formErrorKey = GlobalKey();
  late final TextEditingController _name = TextEditingController(
    text: _initialTemplateName(widget.template, widget.duplicate),
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.template?.description ?? '',
  );
  final List<_TemplateEntry> _entries = [];
  List<WorkoutTemplateExercise> _unavailableEntries = const [];
  List<Exercise> _library = const [];
  late _TemplateSnapshot _cleanSnapshot;
  bool _loadingExercises = true;
  bool _retryingExercises = false;
  bool _saving = false;
  bool _isDirty = false;
  bool _discardDialogOpen = false;
  bool _hasMissingReferences = false;
  bool _hasUnloadedCustomReferences = false;
  bool _customLoadFailed = false;
  bool _hasSeededTemplateEntries = false;
  bool _submitted = false;
  String? _exerciseError;
  String? _formError;
  bool _initialized = false;
  int _loadGeneration = 0;

  bool get _isReadOnly => _hasMissingReferences;
  bool get _isSaveBlocked =>
      _hasMissingReferences || _hasUnloadedCustomReferences;

  static String _initialTemplateName(
    WorkoutTemplate? template,
    bool duplicate,
  ) {
    final base = template?.name ?? '';
    if (!duplicate) return base;
    const prefix = 'Copy of ';
    final candidate = '$prefix$base';
    if (candidate.length <= 100) return candidate;
    return candidate.substring(0, 100).trimRight();
  }

  static _TemplateSnapshot _buildInitialSnapshot(
    WorkoutTemplate? template,
    bool duplicate,
  ) {
    final initialName = _initialTemplateName(template, duplicate);
    final initialDescription = template?.description ?? '';
    if (template == null || template.exercises.isEmpty) {
      return _TemplateSnapshot(
        name: initialName,
        description: initialDescription,
        entries: const [],
      );
    }
    final ordered = [...template.exercises]
      ..sort((a, b) => a.order.compareTo(b.order));
    return _TemplateSnapshot(
      name: initialName,
      description: initialDescription,
      entries: [
        for (final item in ordered)
          _TemplateEntrySnapshot.fromTemplateExercise(item),
      ],
    );
  }

  _TemplateSnapshot _currentSnapshot() {
    if (widget.template != null && !_hasSeededTemplateEntries) {
      return _TemplateSnapshot(
        name: _name.text,
        description: _description.text,
        entries: _cleanSnapshot.entries,
      );
    }
    final displayItems = _buildDisplayItems();
    return _TemplateSnapshot(
      name: _name.text,
      description: _description.text,
      entries: [
        for (final item in displayItems)
          if (item.resolvedIndex case final index?)
            _TemplateEntrySnapshot.fromEntry(_entries[index])
          else if (item.unavailableModel case final unavailable?)
            _TemplateEntrySnapshot.fromTemplateExercise(unavailable),
      ],
    );
  }

  bool _computeIsDirty() => _currentSnapshot() != _cleanSnapshot;

  void _handleFieldChanged() {
    if (!mounted) return;
    final nextDirty = _computeIsDirty();
    if (nextDirty != _isDirty || _formError != null) {
      setState(() {
        _isDirty = nextDirty;
        if (_formError != null) {
          _formError = null;
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _cleanSnapshot = _buildInitialSnapshot(widget.template, widget.duplicate);
    _name.addListener(_handleFieldChanged);
    _description.addListener(_handleFieldChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _loadExercises();
  }

  @override
  void dispose() {
    _name.removeListener(_handleFieldChanged);
    _description.removeListener(_handleFieldChanged);
    _name.dispose();
    _description.dispose();
    for (final entry in _entries) {
      entry.detachListener(_handleFieldChanged);
      entry.dispose();
    }
    super.dispose();
  }

  String _exerciseKey(Exercise exercise) =>
      '${exercise.source.name}:${exercise.id}';

  String _referenceKey(WorkoutExerciseReference reference) =>
      '${reference.isCustom ? 'custom' : 'builtIn'}:${reference.exerciseId}';

  Future<void> _loadExercises({bool isRetry = false}) async {
    final generation = ++_loadGeneration;
    if (isRetry) {
      setState(() => _retryingExercises = true);
    }

    final repository = widget.exerciseRepository;
    final builtIns = repository.getAllBuiltInExercises();
    ExerciseRepositoryResult<List<Exercise>> result;
    try {
      result = await repository.getCustomExercises();
    } on Object {
      result = const ExerciseRepositoryFailure(
        ExerciseRepositoryFailureKind.unexpected,
      );
    }
    if (!mounted || generation != _loadGeneration) return;

    var customLoadFailed = false;
    List<Exercise> nextLibrary;
    String? nextExerciseError;
    switch (result) {
      case ExerciseRepositorySuccess<List<Exercise>>(:final value):
        nextLibrary = [...builtIns, ...value];
        nextExerciseError = null;
      case ExerciseRepositoryFailure<List<Exercise>>():
        customLoadFailed = true;
        final priorCustom = _library
            .where((exercise) => exercise.source == ExerciseSource.custom)
            .toList(growable: false);
        nextLibrary = priorCustom.isEmpty
            ? builtIns
            : [...builtIns, ...priorCustom];
        nextExerciseError = 'Custom exercises could not be loaded. Built-in exercises remain available.';
    }

    var nextMissingReferences = false;
    var nextUnloadedCustomReferences = false;
    var nextUnavailable = const <WorkoutTemplateExercise>[];

    final template = widget.template;
    final shouldResolveTemplate =
        template != null &&
        (!_hasSeededTemplateEntries ||
            _hasUnloadedCustomReferences ||
            _hasMissingReferences);

    if (shouldResolveTemplate) {
      final orderedTemplateExercises = [...template.exercises]
        ..sort((a, b) => a.order.compareTo(b.order));
      final byKey = {
        for (final exercise in nextLibrary) _exerciseKey(exercise): exercise,
      };
      final existingByKey = {
        for (final entry in _entries) _exerciseKey(entry.exercise): entry,
      };
      final resolvedEntries = <_TemplateEntry>[];
      final unresolvedEntries = <WorkoutTemplateExercise>[];
      final reusedKeys = <String>{};
      var hasUnavailableBuiltIn = false;
      var hasUnavailableCustom = false;

      for (final item in orderedTemplateExercises) {
        final key = _referenceKey(item.exercise);
        final exercise = byKey[key];
        if (exercise != null) {
          final existing = existingByKey[key];
          if (existing != null) {
            reusedKeys.add(key);
            resolvedEntries.add(existing);
          } else {
            final newEntry = _TemplateEntry.fromModel(
              exercise,
              item,
              sourceOrder: item.order,
            )..attachListener(_handleFieldChanged);
            resolvedEntries.add(newEntry);
          }
        } else {
          unresolvedEntries.add(item);
          if (item.exercise.isCustom) {
            hasUnavailableCustom = true;
          } else {
            hasUnavailableBuiltIn = true;
          }
        }
      }

      for (final entry in _entries) {
        if (!reusedKeys.contains(_exerciseKey(entry.exercise))) {
          entry.detachListener(_handleFieldChanged);
          entry.dispose();
        }
      }
      _entries
        ..clear()
        ..addAll(resolvedEntries);
      nextUnavailable = unresolvedEntries;
      _hasSeededTemplateEntries = true;

      if (unresolvedEntries.isNotEmpty) {
        if (customLoadFailed &&
            hasUnavailableCustom &&
            !hasUnavailableBuiltIn) {
          nextUnloadedCustomReferences = true;
          nextExerciseError = 'Custom exercises could not be loaded. Retry to restore saved custom exercises before saving.';
        } else {
          nextMissingReferences = true;
          nextExerciseError = 'One or more saved exercises are no longer available. The template is read-only so those entries are not silently removed.';
        }
      }
    }

    setState(() {
      _library = nextLibrary;
      _customLoadFailed = customLoadFailed;
      _hasMissingReferences = nextMissingReferences;
      _hasUnloadedCustomReferences = nextUnloadedCustomReferences;
      _unavailableEntries = nextUnavailable;
      _exerciseError = nextExerciseError;
      _loadingExercises = false;
      _retryingExercises = false;
      _isDirty = _computeIsDirty();
    });
  }

  Future<void> _chooseExercise() async {
    if (_saving || _isReadOnly) return;
    final selectedKeys = {
      for (final entry in _entries) _exerciseKey(entry.exercise),
    };
    final selectableExercises = _library
        .where((exercise) => exercise.type != ExerciseType.cardio)
        .toList(growable: false);
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final picked = isCompact
        ? await showModalBottomSheet<Exercise>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            showDragHandle: true,
            builder: (context) => _ExercisePicker(
              exercises: selectableExercises,
              categories: widget.exerciseRepository.categories,
              selectedKeys: selectedKeys,
              isBottomSheet: true,
            ),
          )
        : await showDialog<Exercise>(
            context: context,
            builder: (context) => _ExercisePicker(
              exercises: selectableExercises,
              categories: widget.exerciseRepository.categories,
              selectedKeys: selectedKeys,
              isBottomSheet: false,
            ),
          );
    if (picked == null || !mounted) return;
    final Exercise selectedExercise = picked;
    if (selectedExercise.type == ExerciseType.cardio) return;
    if (_entries.any(
      (entry) =>
          entry.exercise.id == selectedExercise.id &&
          entry.exercise.source == selectedExercise.source,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('That exercise is already in this template.'),
        ),
      );
      return;
    }
    setState(() {
      _entries.add(
        _TemplateEntry(selectedExercise)..attachListener(_handleFieldChanged),
      );
      _formError = null;
      _isDirty = _computeIsDirty();
    });
  }

  void _move(int index, int delta) {
    if (_saving || _isReadOnly) return;
    final target = index + delta;
    if (target < 0 || target >= _entries.length) return;
    setState(() {
      final item = _entries.removeAt(index);
      _entries.insert(target, item);
      _formError = null;
      _isDirty = _computeIsDirty();
    });
  }

  void _remove(int index) {
    if (_saving || _isReadOnly) return;
    setState(() {
      final removed = _entries.removeAt(index);
      removed.detachListener(_handleFieldChanged);
      removed.dispose();
      _formError = null;
      _isDirty = _computeIsDirty();
    });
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

  Future<void> _handleCancel() async {
    if (_saving) return;
    await Navigator.maybePop(context, false);
  }

  void _handlePopInvoked(bool didPop, Object? _) {
    if (didPop || _saving || !_isDirty) return;
    _promptDiscardChanges();
  }

  Future<void> _promptDiscardChanges() async {
    if (_discardDialogOpen || _saving || !mounted) return;
    _discardDialogOpen = true;
    final shouldDiscard =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            key: const Key('template_discard_changes_dialog'),
            title: const Text('Discard unsaved changes?'),
            content: const Text(
              'You have unsaved template edits. Leaving now will lose your changes.',
            ),
            actions: [
              AppActionButton(
                key: const Key('template_discard_keep_editing'),
                label: 'Keep editing',
                variant: AppButtonVariant.text,
                onPressed: () => Navigator.pop(dialogContext, false),
              ),
              AppActionButton(
                key: const Key('template_discard_confirm'),
                label: 'Discard changes',
                variant: AppButtonVariant.destructive,
                onPressed: () => Navigator.pop(dialogContext, true),
              ),
            ],
          ),
        ) ??
        false;
    _discardDialogOpen = false;
    if (!shouldDiscard || !mounted || _saving) return;
    _cleanSnapshot = _currentSnapshot();
    _isDirty = false;
    Navigator.pop(context, false);
  }

  Future<void> _save() async {
    if (_saving || _isSaveBlocked) return;
    FocusScope.of(context).unfocus();

    _formKey.currentState?.validate();
    for (final entry in _entries) {
      entry.validateLoad();
    }

    final invalidTargets = <GlobalKey>[];
    var invalidFieldCount = 0;
    var hasCardioEntries = false;

    if (_validateTemplateName(_name.text) != null) {
      invalidTargets.add(_nameFieldKey);
      invalidFieldCount++;
    }
    if (_validateTemplateDescription(_description.text) != null) {
      invalidTargets.add(_descriptionFieldKey);
      invalidFieldCount++;
    }

    for (final entry in _entries) {
      if (entry.exercise.type == ExerciseType.cardio) {
        hasCardioEntries = true;
        invalidTargets.add(entry.cardioNoticeKey);
      }
      if (_validatePlannedSets(entry.sets.text) != null) {
        invalidTargets.add(entry.setsKey);
        invalidFieldCount++;
      }
      if (_validateTargetReps(entry.repetitions.text) != null) {
        invalidTargets.add(entry.repsKey);
        invalidFieldCount++;
      }
      if (entry.loadError != null) {
        invalidTargets.add(entry.loadKey);
        invalidFieldCount++;
      }
      if (_validateEntryNotes(entry.notes.text) != null) {
        invalidTargets.add(entry.notesKey);
        invalidFieldCount++;
      }
    }

    if (invalidTargets.isNotEmpty) {
      final String summaryMessage;
      if (hasCardioEntries && invalidFieldCount == 0) {
        summaryMessage =
            'Remove unsupported cardio exercises before saving this template.';
      } else if (hasCardioEntries) {
        summaryMessage =
            'Remove unsupported cardio exercises and fix the $invalidFieldCount highlighted ${invalidFieldCount == 1 ? 'field' : 'fields'} above before saving.';
      } else {
        summaryMessage =
            'Fix the $invalidFieldCount highlighted ${invalidFieldCount == 1 ? 'field' : 'fields'} above before saving.';
      }
      setState(() {
        _submitted = true;
        _formError = summaryMessage;
      });
      _scheduleScrollToTarget(invalidTargets.first);
      return;
    }

    final name = _name.text.trim();
    try {
      final draft = WorkoutTemplateDraft(
        name: name,
        description: _description.text,
        exercises: [
          for (var i = 0; i < _entries.length; i++) _entries[i].toDraft(i + 1),
        ],
      );
      setState(() {
        _submitted = true;
        _saving = true;
        _formError = null;
      });
      final existing = widget.template;
      final result = existing == null || widget.duplicate
          ? await widget.repository.createTemplate(draft)
          : await widget.repository.updateTemplate(existing.id, draft);
      if (!mounted) return;
      switch (result) {
        case WorkoutSuccess<WorkoutTemplate>():
          _cleanSnapshot = _currentSnapshot();
          _isDirty = false;
          Navigator.pop(context, true);
        case WorkoutFailure<WorkoutTemplate>(:final kind):
          setState(() {
            _saving = false;
            _formError = _editorFailureMessage(kind);
          });
          _scheduleScrollToTarget(_formErrorKey);
      }
    } on WorkoutValidationException catch (error) {
      if (!mounted) return;
      setState(() {
        _formError = _validationMessage(error.field);
        _saving = false;
      });
      _scheduleScrollToTarget(_formErrorKey);
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        final loadMessage = _entries
            .map((entry) => entry.loadError)
            .whereType<String>()
            .firstOrNull;
        _formError =
            loadMessage ??
            (error.message.isNotEmpty && error.message != 'invalid numbers'
                ? error.message
                : 'Check sets, repetitions, and target load. Use whole numbers for sets and repetitions.');
        _saving = false;
      });
      _scheduleScrollToTarget(_formErrorKey);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _formError = _editorFailureMessage(WorkoutFailureKind.unexpected);
        _saving = false;
      });
      _scheduleScrollToTarget(_formErrorKey);
    }
  }

  List<_PlanDisplayItem> _buildDisplayItems() {
    if (_unavailableEntries.isEmpty) {
      return [
        for (var i = 0; i < _entries.length; i++)
          _PlanDisplayItem.resolved(index: i, sortOrder: i + 1),
      ];
    }
    final items = <_PlanDisplayItem>[
      for (var i = 0; i < _entries.length; i++)
        _PlanDisplayItem.resolved(
          index: i,
          sortOrder: _entries[i].sourceOrder ?? (_entries.length + i + 1),
        ),
      for (final unavailable in _unavailableEntries)
        _PlanDisplayItem.unavailable(
          model: unavailable,
          sortOrder: unavailable.order,
        ),
    ];
    items.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final categoryNamesById = {
      for (final category in widget.exerciseRepository.categories)
        category.id: category.displayName,
    };
    final totalExerciseCount = _entries.length + _unavailableEntries.length;
    final displayItems = _buildDisplayItems();

    return PopScope(
      canPop: !_isDirty && !_saving,
      onPopInvokedWithResult: _handlePopInvoked,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.duplicate
                ? 'Duplicate template'
                : widget.template == null
                ? 'Create template'
                : 'Edit template',
          ),
        ),
        body: SafeArea(
          child: _loadingExercises
              ? const Center(
                  child: AppLoadingIndicator(
                    message: 'Loading exercise choices…',
                    presentation: LoadingPresentation.section,
                  ),
                )
              : LayoutBuilder(
                  builder: (context, viewportConstraints) {
                    final viewportWidth = viewportConstraints.maxWidth;
                    final horizontalPadding = viewportWidth < 600
                        ? AppSpacing.md
                        : AppSpacing.lg;
                    final compactCardPadding = viewportWidth < 400
                        ? AppSpacing.md
                        : AppSpacing.card;

                    return ListView(
                      key: const Key('workout_template_editor_scroll'),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        AppSpacing.lg,
                        horizontalPadding,
                        AppSpacing.xxl,
                      ),
                      children: [
                        Center(
                          child: ConstrainedBox(
                            key: const Key('workout_template_editor_content'),
                            constraints: const BoxConstraints(
                              maxWidth: AppSizes.pageContentReading,
                            ),
                            child: Form(
                              key: _formKey,
                              autovalidateMode: _submitted
                                  ? AutovalidateMode.onUserInteraction
                                  : AutovalidateMode.disabled,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _TemplateInformationCard(
                                    nameFieldKey: _nameFieldKey,
                                    descriptionFieldKey: _descriptionFieldKey,
                                    nameController: _name,
                                    descriptionController: _description,
                                    enabled: !_saving && !_isReadOnly,
                                    isEdit:
                                        widget.template != null &&
                                        !widget.duplicate,
                                    isDuplicate: widget.duplicate,
                                    cardPadding: compactCardPadding,
                                  ),
                                  if (_exerciseError != null) ...[
                                    const SizedBox(height: AppSpacing.md),
                                    _TemplateStatusBanner(
                                      key: const Key(
                                        'template_editor_exercise_status',
                                      ),
                                      message: _exerciseError!,
                                      isError: _hasMissingReferences,
                                      unavailableCount: _hasMissingReferences
                                          ? _unavailableEntries.length
                                          : 0,
                                      showRetry: _customLoadFailed,
                                      retrying: _retryingExercises,
                                      onRetry: _retryingExercises
                                          ? null
                                          : () => _loadExercises(isRetry: true),
                                    ),
                                  ],
                                  const SizedBox(height: AppSpacing.lg),
                                  _TemplatePlanHeader(
                                    exerciseCount: totalExerciseCount,
                                    onAddExercise: _saving || _isReadOnly
                                        ? null
                                        : _chooseExercise,
                                  ),
                                  if (displayItems.isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.only(
                                        top: AppSpacing.sm,
                                      ),
                                      child: DestinationEmptyState(
                                        icon: Icons.fitness_center_outlined,
                                        title: 'No planned exercises yet',
                                        message: 'Choose exercises from your library to build this template.',
                                      ),
                                    ),
                                  for (final item in displayItems)
                                    if (item.resolvedIndex case final index?)
                                      _TemplateExerciseCard(
                                        entry: _entries[index],
                                        index: index,
                                        totalEntries: _entries.length,
                                        displayOrder:
                                            _unavailableEntries.isEmpty
                                            ? index + 1
                                            : item.sortOrder,
                                        categoryName:
                                            categoryNamesById[_entries[index]
                                                .exercise
                                                .categoryId],
                                        readOnly: _saving || _isReadOnly,
                                        viewportWidth: viewportWidth,
                                        cardPadding: compactCardPadding,
                                        onMoveUp: () => _move(index, -1),
                                        onMoveDown: () => _move(index, 1),
                                        onRemove: () => _remove(index),
                                        onTargetChanged: () => setState(() {
                                          _formError = null;
                                          _isDirty = _computeIsDirty();
                                        }),
                                      )
                                    else if (item.unavailableModel
                                        case final unavailable?)
                                      _UnavailableExerciseCard(
                                        item: unavailable,
                                        isMissingReference:
                                            _hasMissingReferences,
                                        cardPadding: compactCardPadding,
                                      ),
                                  if (_formError != null) ...[
                                    const SizedBox(height: AppSpacing.md),
                                    KeyedSubtree(
                                      key: _formErrorKey,
                                      child: _TemplateFormErrorBanner(
                                        message: _formError!,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: AppSpacing.lg),
                                  _TemplateEditorFooter(
                                    saving: _saving,
                                    saveDisabled: _saving || _isSaveBlocked,
                                    onSave: _save,
                                    onCancel: _saving ? null : _handleCancel,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _TemplateInformationCard extends StatelessWidget {
  const _TemplateInformationCard({
    required this.nameFieldKey,
    required this.descriptionFieldKey,
    required this.nameController,
    required this.descriptionController,
    required this.enabled,
    required this.isEdit,
    required this.isDuplicate,
    required this.cardPadding,
  });

  final GlobalKey nameFieldKey;
  final GlobalKey descriptionFieldKey;
  final TextEditingController nameController;
  final TextEditingController descriptionController;
  final bool enabled;
  final bool isEdit;
  final bool isDuplicate;
  final double cardPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final metadata = isDuplicate
        ? 'Copy of an existing template'
        : isEdit
        ? 'Editing saved template'
        : 'Custom template';
    final subtitle = isDuplicate
        ? 'Create a separate copy that you can edit.'
        : isEdit
        ? 'Update the name and description for this saved plan.'
        : 'Name this saved plan and add an optional description.';

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.all(cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              metadata,
              style: textTheme.labelMedium?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Semantics(
              header: true,
              child: Text('Template information', style: textTheme.titleLarge),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              subtitle,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            KeyedSubtree(
              key: nameFieldKey,
              child: TextFormField(
                controller: nameController,
                enabled: enabled,
                maxLength: 100,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Template name',
                  hintText: 'e.g. Upper body strength',
                  helperText: 'Required · up to 100 characters',
                  helperMaxLines: 3,
                  errorMaxLines: 4,
                ),
                validator: _validateTemplateName,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            KeyedSubtree(
              key: descriptionFieldKey,
              child: TextFormField(
                controller: descriptionController,
                enabled: enabled,
                maxLength: 1000,
                minLines: 2,
                maxLines: 4,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  hintText: 'Focus, split notes, or reminders',
                  helperText: 'Up to 1000 characters',
                  helperMaxLines: 3,
                  errorMaxLines: 4,
                  alignLabelWithHint: true,
                ),
                validator: _validateTemplateDescription,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TemplateStatusBanner extends StatelessWidget {
  const _TemplateStatusBanner({
    required this.message,
    required this.isError,
    required this.unavailableCount,
    required this.showRetry,
    required this.retrying,
    required this.onRetry,
    super.key,
  });

  final String message;
  final bool isError;
  final int unavailableCount;
  final bool showRetry;
  final bool retrying;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final background = isError
        ? colorScheme.errorContainer
        : colorScheme.secondaryContainer;
    final foreground = isError
        ? colorScheme.onErrorContainer
        : colorScheme.onSecondaryContainer;
    final icon = isError ? Icons.error_outline : Icons.info_outline;

    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      icon,
                      size: AppIconSizes.standard,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isError && unavailableCount > 0) ...[
                          Text(
                            '$unavailableCount unavailable saved ${unavailableCount == 1 ? 'entry' : 'entries'} · Read-only',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: foreground,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                        ],
                        Text(
                          message,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: foreground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (showRetry) ...[
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: isError
                      ? OutlinedButton.icon(
                          key: const Key('template_editor_retry_exercises'),
                          onPressed: onRetry,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: foreground,
                            side: BorderSide(
                              color: foreground.withValues(alpha: 0.4),
                            ),
                          ),
                          icon: retrying
                              ? SizedBox.square(
                                  dimension: AppIconSizes.small,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: foreground,
                                  ),
                                )
                              : const ExcludeSemantics(
                                  child: Icon(
                                    Icons.refresh,
                                    size: AppIconSizes.standard,
                                  ),
                                ),
                          label: Text(retrying ? 'Retrying…' : 'Retry'),
                        )
                      : AppActionButton(
                          key: const Key('template_editor_retry_exercises'),
                          label: retrying ? 'Retrying…' : 'Retry',
                          variant: AppButtonVariant.secondary,
                          leadingIcon: Icons.refresh,
                          isLoading: retrying,
                          onPressed: onRetry,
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

class _TemplatePlanHeader extends StatelessWidget {
  const _TemplatePlanHeader({
    required this.exerciseCount,
    required this.onAddExercise,
  });

  final int exerciseCount;
  final VoidCallback? onAddExercise;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: true,
              child: Text('Exercise plan', style: textTheme.titleLarge),
            ),
            if (exerciseCount > 0)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppRadii.compact),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  child: Text(
                    '$exerciseCount ${exerciseCount == 1 ? 'exercise' : 'exercises'}',
                    style: textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Arrange the planned exercise sequence and optional targets. These values are not completed workout records.',
          style: textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    final addButton = AppActionButton(
      key: const Key('add_template_exercise'),
      label: 'Add exercise',
      variant: AppButtonVariant.secondary,
      leadingIcon: Icons.add,
      onPressed: onAddExercise,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final stackAction = constraints.maxWidth < 520 || textScale >= 1.3;
        if (stackAction) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading,
              const SizedBox(height: AppSpacing.sm),
              addButton,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: heading),
            const SizedBox(width: AppSpacing.md),
            addButton,
          ],
        );
      },
    );
  }
}

class _TemplateExerciseCard extends StatelessWidget {
  const _TemplateExerciseCard({
    required this.entry,
    required this.index,
    required this.totalEntries,
    required this.displayOrder,
    required this.categoryName,
    required this.readOnly,
    required this.viewportWidth,
    required this.cardPadding,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRemove,
    required this.onTargetChanged,
  });

  final _TemplateEntry entry;
  final int index;
  final int totalEntries;
  final int displayOrder;
  final String? categoryName;
  final bool readOnly;
  final double viewportWidth;
  final double cardPadding;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onRemove;
  final VoidCallback onTargetChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final isCardio = entry.exercise.type == ExerciseType.cardio;

    final metadataParts = <String>[
      entry.exercise.source == ExerciseSource.custom
          ? 'Custom exercise'
          : 'Built-in exercise',
      if (categoryName != null && categoryName!.trim().isNotEmpty)
        categoryName!,
      if (entry.exercise.primaryMuscles.isNotEmpty)
        entry.exercise.primaryMuscles.join(', '),
    ];
    final metadataText = metadataParts.join(' · ');

    final headerInfo = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Container(
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(AppRadii.compact),
            ),
            child: Text(
              '$displayOrder',
              style: textTheme.labelMedium?.copyWith(
                color: colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    header: true,
                    label: 'Exercise $displayOrder: ${entry.exercise.name}',
                    child: Text(
                      entry.exercise.name,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      softWrap: true,
                    ),
                  ),
                  if (isCardio)
                    DecoratedBox(
                      key: Key('template_editor_cardio_badge_$index'),
                      decoration: BoxDecoration(
                        color: colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(AppRadii.compact),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: 2,
                        ),
                        child: Text(
                          'Cardio · Unsupported',
                          style: textTheme.labelSmall?.copyWith(
                            color: colorScheme.onErrorContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (metadataText.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  metadataText,
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final actions = <Widget>[
      IconButton(
        key: Key('template_move_up_$index'),
        tooltip: 'Move up',
        constraints: const BoxConstraints(
          minWidth: AppSizes.minimumTapTarget,
          minHeight: AppSizes.minimumTapTarget,
        ),
        onPressed: readOnly || index == 0 ? null : onMoveUp,
        icon: const Icon(Icons.arrow_upward),
      ),
      IconButton(
        key: Key('template_move_down_$index'),
        tooltip: 'Move down',
        constraints: const BoxConstraints(
          minWidth: AppSizes.minimumTapTarget,
          minHeight: AppSizes.minimumTapTarget,
        ),
        onPressed: readOnly || index == totalEntries - 1 ? null : onMoveDown,
        icon: const Icon(Icons.arrow_downward),
      ),
      IconButton(
        key: Key('template_remove_$index'),
        tooltip: 'Remove exercise',
        color: colorScheme.error,
        constraints: const BoxConstraints(
          minWidth: AppSizes.minimumTapTarget,
          minHeight: AppSizes.minimumTapTarget,
        ),
        onPressed: readOnly ? null : onRemove,
        icon: const Icon(Icons.delete_outline),
      ),
    ];

    return Card(
      key: Key('template_editor_exercise_card_$index'),
      margin: const EdgeInsets.only(top: AppSpacing.md),
      child: Padding(
        padding: EdgeInsets.all(cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KeyedSubtree(
              key: entry.cardioNoticeKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final inlineActions =
                          constraints.maxWidth >= 460 && textScale < 1.3;
                      if (inlineActions) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: headerInfo),
                            const SizedBox(width: AppSpacing.xs),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: actions,
                            ),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          headerInfo,
                          const SizedBox(height: AppSpacing.xs),
                          Wrap(spacing: AppSpacing.xs, children: actions),
                        ],
                      );
                    },
                  ),
                  if (isCardio) ...[
                    const SizedBox(height: AppSpacing.sm),
                    DecoratedBox(
                      key: Key('template_editor_cardio_note_$index'),
                      decoration: BoxDecoration(
                        color: colorScheme.errorContainer.withValues(
                          alpha: 0.45,
                        ),
                        borderRadius: BorderRadius.circular(AppRadii.compact),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xs,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ExcludeSemantics(
                              child: Icon(
                                Icons.warning_amber_rounded,
                                size: AppIconSizes.small,
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                'Cardio exercises cannot be saved in workout templates. Remove this exercise above before saving, and log cardio through the Cardio workflow.',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Divider(
              height: 1,
              color: colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Planned configuration',
              key: Key('template_planned_config_heading_$index'),
              style: textTheme.labelLarge?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final sets = KeyedSubtree(
                  key: entry.setsKey,
                  child: _numberField(
                    controller: entry.sets,
                    label: 'Planned sets *',
                    hint: 'e.g. 3',
                    allowDecimal: false,
                    enabled: !readOnly,
                    validator: _validatePlannedSets,
                  ),
                );
                final repetitions = KeyedSubtree(
                  key: entry.repsKey,
                  child: _numberField(
                    controller: entry.repetitions,
                    label: 'Target reps',
                    hint: 'Optional',
                    allowDecimal: false,
                    enabled: !readOnly,
                    validator: _validateTargetReps,
                  ),
                );
                final collapseColumns = textScale >= 1.3;
                final useTwoColumns =
                    !collapseColumns &&
                    viewportWidth >= 440 &&
                    constraints.maxWidth >= 340;

                if (useTwoColumns) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: sets),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: repetitions),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sets,
                    const SizedBox(height: AppSpacing.sm),
                    repetitions,
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            KeyedSubtree(
              key: entry.loadKey,
              child: WorkoutLoadFields(
                keyPrefix: 'template_target_load_$index',
                loadType: entry.targetLoadType,
                loadUnit: entry.targetLoadUnit,
                loadBasis: entry.targetLoadBasis,
                valueController: entry.weight,
                allowNone: true,
                enabled: !readOnly,
                isLegacyUnspecified: entry.isLegacyUnspecified,
                valueLabel: switch (entry.targetLoadType) {
                  WorkoutLoadType.mass =>
                    'Target weight (${formatWorkoutLoadUnit(entry.targetLoadUnit == WorkoutLoadUnit.lb ? WorkoutLoadUnit.lb : WorkoutLoadUnit.kg)}, optional)',
                  WorkoutLoadType.plateCount => 'Target plates (optional)',
                  WorkoutLoadType.resistanceLevel =>
                    'Target resistance level (optional)',
                  WorkoutLoadType.bodyweight || null => null,
                },
                errorText: entry.loadError,
                onLoadTypeChanged: (next) {
                  entry.targetLoadType = next;
                  if (next == null) {
                    entry.targetLoadUnit = WorkoutLoadUnit.kg;
                    entry.targetLoadBasis = null;
                    entry.weight.clear();
                    entry.isLegacyUnspecified = false;
                  } else {
                    entry.targetLoadUnit = defaultUnitForLoadType(
                      next,
                      currentMassUnit: entry.targetLoadUnit,
                    );
                    entry.targetLoadBasis = defaultBasisForLoadType(
                      next,
                      currentMassBasis: entry.targetLoadBasis,
                    );
                    if (next == WorkoutLoadType.bodyweight) {
                      entry.weight.clear();
                      entry.isLegacyUnspecified = false;
                    }
                  }
                  entry.loadError = null;
                  onTargetChanged();
                },
                onLoadUnitChanged: (unit) {
                  entry.targetLoadUnit = unit;
                  entry.loadError = null;
                  onTargetChanged();
                },
                onLoadBasisChanged: (basis) {
                  entry.targetLoadBasis = basis;
                  entry.loadError = null;
                  onTargetChanged();
                },
                onValueChanged: (_) {
                  entry.loadError = null;
                  onTargetChanged();
                },
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            KeyedSubtree(
              key: entry.notesKey,
              child: TextFormField(
                controller: entry.notes,
                enabled: !readOnly,
                maxLength: 1000,
                minLines: 1,
                maxLines: 3,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'Tempo, rest, or form cues',
                  helperMaxLines: 3,
                  errorMaxLines: 4,
                  alignLabelWithHint: true,
                ),
                validator: _validateEntryNotes,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _numberField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required bool allowDecimal,
    required bool enabled,
    required FormFieldValidator<String> validator,
  }) => TextFormField(
    controller: controller,
    enabled: enabled,
    keyboardType: TextInputType.numberWithOptions(decimal: allowDecimal),
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      errorMaxLines: 4,
      helperMaxLines: 3,
    ),
    validator: validator,
  );
}

class _UnavailableExerciseCard extends StatelessWidget {
  const _UnavailableExerciseCard({
    required this.item,
    required this.isMissingReference,
    required this.cardPadding,
  });

  final WorkoutTemplateExercise item;
  final bool isMissingReference;
  final double cardPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final background = isMissingReference
        ? colorScheme.errorContainer.withValues(alpha: 0.35)
        : colorScheme.secondaryContainer.withValues(alpha: 0.4);
    final foreground = isMissingReference
        ? colorScheme.onErrorContainer
        : colorScheme.onSecondaryContainer;
    final title = isMissingReference
        ? 'Unavailable saved exercise'
        : 'Custom exercise (could not load)';
    final refId = item.exercise.exerciseId;
    final shortRef = refId.length > 6
        ? refId.substring(refId.length - 6)
        : refId;
    final identityLabel = item.exercise.isCustom
        ? 'Saved custom exercise · Ref #$shortRef'
        : 'Saved built-in exercise · $refId';
    final targetLoad = formatWorkoutTargetLoad(
      targetWeightKg: item.targetWeightKg,
      targetLoadType: item.targetLoadType,
      targetLoadValue: item.targetLoadValue,
      targetLoadUnit: item.targetLoadUnit,
      targetLoadBasis: item.targetLoadBasis,
    );
    final targetRepetitionsLabel = item.targetRepetitions == null
        ? null
        : '${item.targetRepetitions} target reps';
    final summaryParts = <String>[
      '${item.plannedSets} planned ${item.plannedSets == 1 ? 'set' : 'sets'}',
      ?targetRepetitionsLabel,
      ?targetLoad,
    ];
    final trimmedNotes = item.notes?.trim();

    return Card(
      key: Key('template_unavailable_exercise_${item.order}'),
      margin: const EdgeInsets.only(top: AppSpacing.md),
      color: background,
      child: Padding(
        padding: EdgeInsets.all(cardPadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: foreground.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppRadii.compact),
                ),
                child: Text(
                  '${item.order}',
                  style: textTheme.labelMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          isMissingReference
                              ? Icons.warning_amber_rounded
                              : Icons.cloud_off_outlined,
                          size: AppIconSizes.standard,
                          color: foreground,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          title,
                          style: textTheme.titleMedium?.copyWith(
                            color: foreground,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    identityLabel,
                    style: textTheme.bodySmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    summaryParts.join(' · '),
                    style: textTheme.bodySmall?.copyWith(
                      color: foreground,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (trimmedNotes != null && trimmedNotes.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Notes: $trimmedNotes',
                      style: textTheme.bodySmall?.copyWith(color: foreground),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    isMissingReference
                        ? 'Preserved in read-only mode so this entry is not silently removed.'
                        : 'Retry loading custom exercises above to inspect and edit this entry.',
                    style: textTheme.bodySmall?.copyWith(color: foreground),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TemplateFormErrorBanner extends StatelessWidget {
  const _TemplateFormErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(AppRadii.control),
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
                  color: colorScheme.onErrorContainer,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  key: const Key('template_form_error'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TemplateEditorFooter extends StatelessWidget {
  const _TemplateEditorFooter({
    required this.saving,
    required this.saveDisabled,
    required this.onSave,
    required this.onCancel,
  });

  final bool saving;
  final bool saveDisabled;
  final VoidCallback onSave;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final save = AppActionButton(
      key: const Key('save_workout_template'),
      label: saving ? 'Saving…' : 'Save template',
      variant: AppButtonVariant.primary,
      leadingIcon: Icons.save_outlined,
      isLoading: saving,
      onPressed: saveDisabled ? null : onSave,
    );
    final cancel = AppActionButton(
      key: const Key('cancel_workout_template'),
      label: 'Cancel',
      variant: AppButtonVariant.secondary,
      onPressed: onCancel,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final stack = constraints.maxWidth < 420 || textScale >= 1.3;
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              save,
              const SizedBox(height: AppSpacing.sm),
              cancel,
            ],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            cancel,
            const SizedBox(width: AppSpacing.sm),
            save,
          ],
        );
      },
    );
  }
}

class _PlanDisplayItem {
  const _PlanDisplayItem.resolved({required int index, required this.sortOrder})
    : resolvedIndex = index,
      unavailableModel = null;

  const _PlanDisplayItem.unavailable({
    required WorkoutTemplateExercise model,
    required this.sortOrder,
  }) : resolvedIndex = null,
       unavailableModel = model;

  final int? resolvedIndex;
  final WorkoutTemplateExercise? unavailableModel;
  final int sortOrder;
}

class _TemplateSnapshot {
  const _TemplateSnapshot({
    required this.name,
    required this.description,
    required this.entries,
  });

  final String name;
  final String description;
  final List<_TemplateEntrySnapshot> entries;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _TemplateSnapshot) return false;
    if (name != other.name ||
        description != other.description ||
        entries.length != other.entries.length) {
      return false;
    }
    for (var i = 0; i < entries.length; i++) {
      if (entries[i] != other.entries[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(name, description, Object.hashAll(entries));
}

class _TemplateEntrySnapshot {
  const _TemplateEntrySnapshot({
    required this.exerciseKey,
    required this.sets,
    required this.repetitions,
    required this.loadType,
    required this.loadUnit,
    required this.weight,
    required this.loadBasis,
    required this.notes,
  });

  factory _TemplateEntrySnapshot.fromEntry(_TemplateEntry entry) =>
      _TemplateEntrySnapshot(
        exerciseKey: '${entry.exercise.source.name}:${entry.exercise.id}',
        sets: entry.sets.text,
        repetitions: entry.repetitions.text,
        loadType: entry.targetLoadType,
        loadUnit: entry.targetLoadUnit,
        weight: entry.weight.text,
        loadBasis: entry.targetLoadBasis,
        notes: entry.notes.text,
      );

  factory _TemplateEntrySnapshot.fromTemplateExercise(
    WorkoutTemplateExercise value,
  ) {
    final WorkoutLoadType? loadType;
    final WorkoutLoadUnit loadUnit;
    final WorkoutLoadBasis? loadBasis;
    if (value.targetLoadType != null) {
      loadType = value.targetLoadType;
      loadUnit =
          value.targetLoadUnit ?? defaultUnitForLoadType(value.targetLoadType!);
      if (value.targetLoadType == WorkoutLoadType.mass &&
          value.targetLoadBasis == WorkoutLoadBasis.legacyUnspecified) {
        loadBasis = null;
      } else {
        loadBasis = value.targetLoadBasis;
      }
    } else if (value.targetWeightKg != null) {
      loadType = WorkoutLoadType.mass;
      loadUnit = WorkoutLoadUnit.kg;
      loadBasis = null;
    } else {
      loadType = null;
      loadUnit = WorkoutLoadUnit.kg;
      loadBasis = null;
    }
    return _TemplateEntrySnapshot(
      exerciseKey:
          '${value.exercise.isCustom ? ExerciseSource.custom.name : ExerciseSource.builtIn.name}:${value.exercise.exerciseId}',
      sets: '${value.plannedSets}',
      repetitions: value.targetRepetitions?.toString() ?? '',
      loadType: loadType,
      loadUnit: loadUnit,
      weight: value.targetLoadType == WorkoutLoadType.bodyweight
          ? ''
          : value.targetLoadValue != null
          ? formatCompactWorkoutNumber(value.targetLoadValue!)
          : value.targetWeightKg != null
          ? formatCompactWorkoutNumber(value.targetWeightKg!)
          : '',
      loadBasis: loadBasis,
      notes: value.notes ?? '',
    );
  }

  final String exerciseKey;
  final String sets;
  final String repetitions;
  final WorkoutLoadType? loadType;
  final WorkoutLoadUnit loadUnit;
  final String weight;
  final WorkoutLoadBasis? loadBasis;
  final String notes;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _TemplateEntrySnapshot &&
        other.exerciseKey == exerciseKey &&
        other.sets == sets &&
        other.repetitions == repetitions &&
        other.loadType == loadType &&
        other.loadUnit == loadUnit &&
        other.weight == weight &&
        other.loadBasis == loadBasis &&
        other.notes == notes;
  }

  @override
  int get hashCode => Object.hash(
    exerciseKey,
    sets,
    repetitions,
    loadType,
    loadUnit,
    weight,
    loadBasis,
    notes,
  );
}

class _TemplateEntry {
  _TemplateEntry(this.exercise)
    : sourceOrder = null,
      sets = TextEditingController(),
      repetitions = TextEditingController(),
      weight = TextEditingController(),
      notes = TextEditingController() {
    final catalogDefault = resolveDefaultLoadForExercise(exercise);
    if (catalogDefault != null &&
        catalogDefault.loadType == WorkoutLoadType.mass) {
      targetLoadType = WorkoutLoadType.mass;
      targetLoadUnit = catalogDefault.loadUnit;
      targetLoadBasis = catalogDefault.loadBasis;
    } else {
      targetLoadType = null;
      targetLoadUnit = WorkoutLoadUnit.kg;
      targetLoadBasis = null;
    }
    isLegacyUnspecified = false;
  }

  _TemplateEntry.fromModel(
    this.exercise,
    WorkoutTemplateExercise value, {
    required this.sourceOrder,
  }) : sets = TextEditingController(text: '${value.plannedSets}'),
       repetitions = TextEditingController(
         text: value.targetRepetitions?.toString() ?? '',
       ),
       weight = TextEditingController(
         text: value.targetLoadType == WorkoutLoadType.bodyweight
             ? ''
             : value.targetLoadValue != null
             ? formatCompactWorkoutNumber(value.targetLoadValue!)
             : value.targetWeightKg != null
             ? formatCompactWorkoutNumber(value.targetWeightKg!)
             : '',
       ),
       notes = TextEditingController(text: value.notes ?? '') {
    if (value.targetLoadType != null) {
      targetLoadType = value.targetLoadType;
      targetLoadUnit =
          value.targetLoadUnit ?? defaultUnitForLoadType(value.targetLoadType!);
      if (value.targetLoadType == WorkoutLoadType.mass &&
          value.targetLoadBasis == WorkoutLoadBasis.legacyUnspecified) {
        isLegacyUnspecified = true;
        targetLoadBasis = null;
      } else {
        isLegacyUnspecified = false;
        targetLoadBasis = value.targetLoadBasis;
      }
    } else if (value.targetWeightKg != null) {
      targetLoadType = WorkoutLoadType.mass;
      targetLoadUnit = WorkoutLoadUnit.kg;
      isLegacyUnspecified = true;
      targetLoadBasis = null;
    } else {
      targetLoadType = null;
      targetLoadUnit = WorkoutLoadUnit.kg;
      isLegacyUnspecified = false;
      targetLoadBasis = null;
    }
  }

  final Exercise exercise;
  final int? sourceOrder;
  final GlobalKey cardioNoticeKey = GlobalKey();
  final GlobalKey setsKey = GlobalKey();
  final GlobalKey repsKey = GlobalKey();
  final GlobalKey loadKey = GlobalKey();
  final GlobalKey notesKey = GlobalKey();
  final TextEditingController sets;
  final TextEditingController repetitions;
  final TextEditingController weight;
  final TextEditingController notes;
  WorkoutLoadType? targetLoadType;
  WorkoutLoadUnit targetLoadUnit = WorkoutLoadUnit.kg;
  WorkoutLoadBasis? targetLoadBasis;
  bool isLegacyUnspecified = false;
  String? loadError;
  VoidCallback? _listener;

  void attachListener(VoidCallback listener) {
    if (_listener == listener) return;
    detachListener(_listener);
    _listener = listener;
    sets.addListener(listener);
    repetitions.addListener(listener);
    weight.addListener(listener);
    notes.addListener(listener);
  }

  void detachListener(VoidCallback? listener) {
    final target = listener ?? _listener;
    if (target == null) return;
    sets.removeListener(target);
    repetitions.removeListener(target);
    weight.removeListener(target);
    notes.removeListener(target);
    if (target == _listener) {
      _listener = null;
    }
  }

  WorkoutLoadInputResult validateLoad() {
    final validation = validateAndResolveLoadInput(
      loadType: targetLoadType,
      rawValue: weight.text,
      loadUnit: targetLoadUnit,
      loadBasis: targetLoadBasis,
      optional: true,
    );
    loadError = switch (validation) {
      WorkoutLoadInputInvalid(:final message) => message,
      WorkoutLoadInputValid() => null,
    };
    return validation;
  }

  WorkoutTemplateExerciseDraft toDraft(int order) {
    final parsedSets = int.tryParse(sets.text.trim());
    final parsedReps = repetitions.text.trim().isEmpty
        ? null
        : int.tryParse(repetitions.text.trim());
    if (parsedSets == null ||
        (repetitions.text.trim().isNotEmpty && parsedReps == null)) {
      throw const FormatException('invalid numbers');
    }
    final validation = validateLoad();
    final ResolvedWorkoutLoad? resolved;
    switch (validation) {
      case WorkoutLoadInputInvalid(:final message):
        loadError = message;
        throw FormatException(message);
      case WorkoutLoadInputValid(:final load):
        loadError = null;
        resolved = load;
    }
    return WorkoutTemplateExerciseDraft(
      exercise: WorkoutExerciseReference(
        exerciseId: exercise.id,
        isCustom: exercise.source == ExerciseSource.custom,
        ownerUserId: exercise.ownerUserId,
      ),
      order: order,
      plannedSets: parsedSets,
      targetRepetitions: parsedReps,
      targetWeightKg: resolved?.weightKg,
      targetLoadType: resolved?.loadType,
      targetLoadValue: resolved?.loadValue,
      targetLoadUnit: resolved?.loadUnit,
      targetLoadBasis: resolved?.loadBasis,
      notes: notes.text,
    );
  }

  void dispose() {
    detachListener(_listener);
    sets.dispose();
    repetitions.dispose();
    weight.dispose();
    notes.dispose();
  }
}

enum _PickerSourceFilter { all, builtIn, custom }

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker({
    required this.exercises,
    required this.categories,
    required this.selectedKeys,
    required this.isBottomSheet,
  });

  final List<Exercise> exercises;
  final List<ExerciseCategory> categories;
  final Set<String> selectedKeys;
  final bool isBottomSheet;

  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  final _searchController = TextEditingController();
  String _query = '';
  _PickerSourceFilter _sourceFilter = _PickerSourceFilter.all;
  String? _selectedCategoryId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _sourceFilter = _PickerSourceFilter.all;
      _selectedCategoryId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final mediaQuery = MediaQuery.of(context);
    final viewportSize = mediaQuery.size;
    final keyboardInset = mediaQuery.viewInsets.bottom;
    final availableHeight = math.max(
      220.0,
      viewportSize.height - keyboardInset,
    );

    final eligibleExercises = widget.exercises
        .where((exercise) => exercise.type != ExerciseType.cardio)
        .toList(growable: false);
    final categoryNamesById = {
      for (final category in widget.categories)
        category.id: category.displayName,
    };
    final presentCategoryIds = {
      for (final exercise in eligibleExercises) exercise.categoryId,
    };
    final availableCategories = widget.categories
        .where((category) => presentCategoryIds.contains(category.id))
        .toList(growable: false);

    final normalizedQuery = _query.trim().toLowerCase();
    final matches = eligibleExercises
        .where((exercise) {
          final sourceMatches = switch (_sourceFilter) {
            _PickerSourceFilter.all => true,
            _PickerSourceFilter.builtIn =>
              exercise.source == ExerciseSource.builtIn,
            _PickerSourceFilter.custom =>
              exercise.source == ExerciseSource.custom,
          };
          if (!sourceMatches) return false;
          if (_selectedCategoryId != null &&
              exercise.categoryId != _selectedCategoryId) {
            return false;
          }
          if (normalizedQuery.isEmpty) return true;
          final categoryName =
              categoryNamesById[exercise.categoryId]?.toLowerCase() ?? '';
          return exercise.name.toLowerCase().contains(normalizedQuery) ||
              categoryName.contains(normalizedQuery) ||
              exercise.primaryMuscles.any(
                (muscle) => muscle.toLowerCase().contains(normalizedQuery),
              );
        })
        .toList(growable: false);

    final hasActiveFilters =
        normalizedQuery.isNotEmpty ||
        _sourceFilter != _PickerSourceFilter.all ||
        _selectedCategoryId != null;

    final pickerBody = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            widget.isBottomSheet ? AppSpacing.xs : AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Choose an exercise',
                    style: textTheme.titleLarge,
                  ),
                ),
              ),
              IconButton(
                key: const Key('template_picker_close'),
                tooltip: 'Close',
                constraints: const BoxConstraints(
                  minWidth: AppSizes.minimumTapTarget,
                  minHeight: AppSizes.minimumTapTarget,
                ),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        Divider(
          height: 1,
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
        Expanded(
          child: CustomScrollView(
            key: const Key('template_exercise_picker_scroll'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        key: const Key('template_exercise_search'),
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        onChanged: (value) => setState(() => _query = value),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          labelText: 'Search exercises',
                          hintText: 'Name, muscle, or category',
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  key: const Key(
                                    'template_exercise_search_clear',
                                  ),
                                  tooltip: 'Clear search',
                                  onPressed: _clearSearch,
                                  icon: const Icon(Icons.close),
                                ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            FilterChip(
                              key: const Key('template_picker_source_all'),
                              label: const Text('All'),
                              selected:
                                  _sourceFilter == _PickerSourceFilter.all,
                              onSelected: (_) => setState(
                                () => _sourceFilter = _PickerSourceFilter.all,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            FilterChip(
                              key: const Key('template_picker_source_built_in'),
                              label: const Text('Built-in'),
                              selected:
                                  _sourceFilter == _PickerSourceFilter.builtIn,
                              onSelected: (_) => setState(
                                () =>
                                    _sourceFilter = _PickerSourceFilter.builtIn,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            FilterChip(
                              key: const Key('template_picker_source_custom'),
                              label: const Text('Custom'),
                              selected:
                                  _sourceFilter == _PickerSourceFilter.custom,
                              onSelected: (_) => setState(
                                () =>
                                    _sourceFilter = _PickerSourceFilter.custom,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (availableCategories.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xs),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              FilterChip(
                                key: const Key('template_picker_category_all'),
                                label: const Text('All categories'),
                                selected: _selectedCategoryId == null,
                                onSelected: (_) =>
                                    setState(() => _selectedCategoryId = null),
                              ),
                              for (final category in availableCategories) ...[
                                const SizedBox(width: AppSpacing.xs),
                                FilterChip(
                                  key: Key(
                                    'template_picker_category_${category.id}',
                                  ),
                                  label: Text(category.displayName),
                                  selected: _selectedCategoryId == category.id,
                                  onSelected: (selected) => setState(
                                    () => _selectedCategoryId = selected
                                        ? category.id
                                        : null,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (matches.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      key: const Key('template_picker_empty_state'),
                      children: [
                        ExcludeSemantics(
                          child: Icon(
                            Icons.search_off_outlined,
                            size: AppIconSizes.large,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          normalizedQuery.isNotEmpty
                              ? 'No exercises match "${_query.trim()}".'
                              : 'No exercises match the selected filters.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (hasActiveFilters) ...[
                          const SizedBox(height: AppSpacing.sm),
                          AppActionButton(
                            key: const Key('template_picker_clear_filters'),
                            label:
                                normalizedQuery.isNotEmpty &&
                                    _sourceFilter == _PickerSourceFilter.all &&
                                    _selectedCategoryId == null
                                ? 'Clear search'
                                : 'Clear search & filters',
                            variant: AppButtonVariant.secondary,
                            onPressed: _resetFilters,
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              else
                SliverList.separated(
                  itemCount: matches.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    indent: AppSpacing.md,
                    endIndent: AppSpacing.md,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                  itemBuilder: (context, index) {
                    final exercise = matches[index];
                    final itemKey = '${exercise.source.name}:${exercise.id}';
                    final alreadyAdded = widget.selectedKeys.contains(itemKey);
                    final categoryName = categoryNamesById[exercise.categoryId];
                    final subtitleParts = <String>[
                      exercise.source == ExerciseSource.custom
                          ? 'Custom exercise'
                          : 'Built-in',
                      if (categoryName != null &&
                          categoryName.trim().isNotEmpty)
                        categoryName,
                      if (exercise.primaryMuscles.isNotEmpty)
                        exercise.primaryMuscles.join(', '),
                    ];

                    return ListTile(
                      key: Key('pick_${exercise.source.name}_${exercise.id}'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xs,
                      ),
                      title: Text(
                        exercise.name,
                        style: textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        subtitleParts.join(' · '),
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: alreadyAdded
                          ? DecoratedBox(
                              key: Key(
                                'pick_added_${exercise.source.name}_${exercise.id}',
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.compact,
                                ),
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
                                        Icons.check,
                                        size: AppIconSizes.small,
                                        color: colorScheme.onSecondaryContainer,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.xs),
                                    Text(
                                      'Added',
                                      style: textTheme.labelSmall?.copyWith(
                                        color: colorScheme.onSecondaryContainer,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : null,
                      onTap: () => Navigator.pop(context, exercise),
                    );
                  },
                ),
            ],
          ),
        ),
        if (!widget.isBottomSheet) ...[
          Divider(
            height: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AppActionButton(
                key: const Key('template_picker_cancel'),
                label: 'Cancel',
                variant: AppButtonVariant.text,
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ),
        ],
      ],
    );

    if (widget.isBottomSheet) {
      final maxSheetHeight = math.min(
        availableHeight * 0.9,
        viewportSize.height * 0.9,
      );
      return Padding(
        padding: EdgeInsets.only(bottom: keyboardInset),
        child: SizedBox(
          key: const Key('template_exercise_picker_sheet'),
          height: maxSheetHeight,
          child: pickerBody,
        ),
      );
    }

    final maxDialogHeight = (availableHeight * 0.85).clamp(260.0, 600.0);
    final maxDialogWidth = math.min(520.0, viewportSize.width - AppSpacing.xl);
    return Dialog(
      key: const Key('template_exercise_picker_dialog'),
      insetPadding: const EdgeInsets.all(AppSpacing.md),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxDialogWidth,
          maxHeight: maxDialogHeight,
        ),
        child: pickerBody,
      ),
    );
  }
}

String? _validateTemplateName(String? value) {
  final trimmed = (value ?? '').trim();
  if (trimmed.isEmpty || trimmed.length > 100) {
    return 'Enter a template name between 1 and 100 characters.';
  }
  return null;
}

String? _validateTemplateDescription(String? value) {
  if ((value ?? '').trim().length > 1000) {
    return 'Description must be 1000 characters or fewer.';
  }
  return null;
}

String? _validateEntryNotes(String? value) {
  if ((value ?? '').trim().length > 1000) {
    return 'Notes must be 1000 characters or fewer.';
  }
  return null;
}

String? _validatePlannedSets(String? value) {
  final trimmed = (value ?? '').trim();
  if (trimmed.isEmpty) {
    return 'Enter planned sets.';
  }
  final parsed = int.tryParse(trimmed);
  if (parsed == null) {
    return 'Use a whole number.';
  }
  if (parsed < 1) {
    return 'Use at least 1 set.';
  }
  return null;
}

String? _validateTargetReps(String? value) {
  final trimmed = (value ?? '').trim();
  if (trimmed.isEmpty) return null;
  final parsed = int.tryParse(trimmed);
  if (parsed == null) {
    return 'Use a whole number.';
  }
  if (parsed < 1) {
    return 'Use at least 1 rep.';
  }
  return null;
}

String _editorFailureMessage(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated => 'Sign in to manage workout templates.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'This template is not available to the current account.',
  WorkoutFailureKind.notFound =>
    'The template could not be found. Refresh and try again.',
  WorkoutFailureKind.referenceConflict => 'A referenced exercise or template is no longer available. Check your entries and try again.',
  WorkoutFailureKind.invalidData => 'Some template information or exercise references are invalid. Check the entries and retry.',
  WorkoutFailureKind.conflict =>
    'A conflicting template update occurred. Reload and try again.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected => 'Workout templates are temporarily unavailable. Your edits are still here; retry when connected.',
};

String _validationMessage(String field) => switch (field) {
  'duplicate_exercise' => 'Each exercise can be added only once.',
  'target_weight_kg' =>
    'Target weight must be a finite, non-negative value in kilograms.',
  'target_load' => 'Check the target load type, value, unit, and basis. Legacy unspecified loads cannot be saved.',
  _ => 'Check the template name and exercise settings.',
};
