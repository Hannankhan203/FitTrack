import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/exercise.dart';
import '../domain/exercise_repository.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'exercise_repository_scope.dart';
import 'workout_repository_scope.dart';

class WorkoutTemplatesPage extends StatefulWidget {
  const WorkoutTemplatesPage({
    required this.onLibraryPressed,
    this.onLogPressed,
    this.onLogTemplate,
    this.refreshVersion = 0,
    super.key,
  });
  final VoidCallback onLibraryPressed;
  final VoidCallback? onLogPressed;
  final ValueChanged<WorkoutTemplate>? onLogTemplate;
  final int refreshVersion;

  @override
  State<WorkoutTemplatesPage> createState() => _WorkoutTemplatesPageState();
}

class _WorkoutTemplatesPageState extends State<WorkoutTemplatesPage> {
  WorkoutTemplateRepository? _repository;
  ExerciseRepository? _exercises;
  List<WorkoutTemplate> _templates = const [];
  Map<String, String> _exerciseNames = const {};
  bool _loading = true;
  String? _error;
  bool _started = false;
  int _requestGeneration = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _repository = WorkoutRepositoryScope.maybeOf(context)?.templates;
    _exercises = ExerciseRepositoryScope.of(context);
    _load();
  }

  @override
  void didUpdateWidget(covariant WorkoutTemplatesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion) _load();
  }

  Future<void> _load() async {
    final request = ++_requestGeneration;
    final repository = _repository;
    if (repository == null) {
      setState(() {
        _loading = false;
        _error = 'Workout templates need an available Supabase connection.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await repository.listTemplates();
    if (!mounted || request != _requestGeneration) return;
    switch (result) {
      case WorkoutSuccess<List<WorkoutTemplate>>(:final value):
        final names = {
          for (final exercise in _exercises!.getAllBuiltInExercises())
            '${exercise.source.name}:${exercise.id}': exercise.name,
        };
        if (value.any(
          (template) =>
              template.exercises.any((item) => item.exercise.isCustom),
        )) {
          final custom = await _exercises!.getCustomExercises();
          if (!mounted || request != _requestGeneration) return;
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
          _templates = value;
          _exerciseNames = names;
          _loading = false;
        });
      case WorkoutFailure<List<WorkoutTemplate>>(:final kind):
        setState(() {
          _loading = false;
          _error = _failureMessage(kind);
        });
    }
  }

  Future<void> _edit({
    WorkoutTemplate? existing,
    bool duplicate = false,
  }) async {
    final repository = _repository;
    final exercises = _exercises;
    if (repository == null || exercises == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WorkoutTemplateEditorPage(
          repository: repository,
          exerciseRepository: exercises,
          template: existing,
          duplicate: duplicate,
        ),
      ),
    );
    if (changed == true && mounted) await _load();
  }

  Future<void> _duplicate(WorkoutTemplate template) =>
      _edit(existing: template, duplicate: true);

  String _summary(WorkoutTemplate template) {
    if (template.exercises.isEmpty) return 'Empty template';
    final plannedSets = template.exercises.fold<int>(
      0,
      (total, item) => total + item.plannedSets,
    );
    final lines = <String>[
      '${template.exercises.length} ${template.exercises.length == 1 ? 'exercise' : 'exercises'} · $plannedSets planned ${plannedSets == 1 ? 'set' : 'sets'}',
      if (template.description != null) template.description!,
      for (final item in template.exercises)
        '${item.order}. ${_exerciseNames['${item.exercise.isCustom ? 'custom' : 'builtIn'}:${item.exercise.exerciseId}'] ?? (item.exercise.isCustom ? 'Unavailable custom exercise' : item.exercise.exerciseId)} · ${item.plannedSets} ${item.plannedSets == 1 ? 'set' : 'sets'}${item.targetRepetitions == null ? '' : ' × ${item.targetRepetitions} reps'}${item.targetWeightKg == null ? '' : ' · ${item.targetWeightKg} kg'}',
    ];
    return lines.join('\n');
  }

  Future<void> _delete(WorkoutTemplate template) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete template?'),
        content: Text(
          '“${template.name}” will be removed. This cannot be undone.',
        ),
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
    final result = await _repository!.deleteTemplate(template.id);
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<void>():
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Template deleted.')));
        await _load();
      case WorkoutFailure<void>(:final kind):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_failureMessage(kind))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomScrollView(
      key: const Key('workout_templates_scroll'),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final title = Text(
                  'Workout Templates',
                  key: const Key('workout_templates_heading'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                );
                final create = FilledButton.icon(
                  key: const Key('create_workout_template'),
                  onPressed: _repository == null ? null : () => _edit(),
                  icon: const Icon(Icons.add),
                  label: const Text('Create'),
                );
                final navigation = Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    TextButton.icon(
                      key: const Key('templates_back_to_library'),
                      onPressed: widget.onLibraryPressed,
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Library'),
                    ),
                    if (widget.onLogPressed != null)
                      TextButton.icon(
                        key: const Key('templates_open_logging'),
                        onPressed: widget.onLogPressed,
                        icon: const Icon(Icons.edit_note_outlined),
                        label: const Text('Log Workout'),
                      ),
                  ],
                );
                if (constraints.maxWidth < 680) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: title),
                          create,
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      navigation,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: title),
                        create,
                      ],
                    ),
                    navigation,
                  ],
                );
              },
            ),
          ),
        ),
        if (_loading)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 40),
                    const SizedBox(height: AppSpacing.sm),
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
            ),
          )
        else if (_templates.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.view_list_outlined, size: 44),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'No workout templates yet.',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    const Text(
                      'Create a reusable plan by choosing exercises from your library.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton.icon(
                      onPressed: () => _edit(),
                      icon: const Icon(Icons.add),
                      label: const Text('Create template'),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate((context, index) {
                final template = _templates[index];
                final summary = _summary(template).split('\n');
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Card(
                    key: Key('workout_template_${template.id}'),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const CircleAvatar(
                                child: Icon(Icons.fitness_center_outlined),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: InkWell(
                                  onTap: () => _edit(existing: template),
                                  child: Text(
                                    template.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ),
                              PopupMenuButton<String>(
                                tooltip: 'Template actions',
                                onSelected: (action) {
                                  switch (action) {
                                    case 'edit':
                                      _edit(existing: template);
                                    case 'duplicate':
                                      _duplicate(template);
                                    case 'delete':
                                      _delete(template);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit'),
                                  ),
                                  PopupMenuItem(
                                    value: 'duplicate',
                                    child: Text('Duplicate'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Delete'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          if (summary.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                              ),
                              child: Wrap(
                                spacing: AppSpacing.xs,
                                runSpacing: AppSpacing.xs,
                                children: [
                                  Chip(
                                    avatar: const Icon(
                                      Icons.fitness_center_outlined,
                                      size: 18,
                                    ),
                                    label: Text(summary.first),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ],
                              ),
                            ),
                          if (summary.length > 1 &&
                              template.description != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                                bottom: AppSpacing.xs,
                              ),
                              child: Text(
                                template.description!,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          if (summary.length > 1 &&
                              template.exercises.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Planned exercises',
                                    style: theme.textTheme.labelLarge,
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  for (
                                    var line = template.description == null
                                        ? 1
                                        : 2;
                                    line < summary.length;
                                    line++
                                  )
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: AppSpacing.xs,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Icon(
                                            Icons.circle,
                                            size: 7,
                                            color: theme.colorScheme.primary,
                                          ),
                                          const SizedBox(width: AppSpacing.sm),
                                          Expanded(
                                            child: Text(
                                              summary[line],
                                              style: theme.textTheme.bodySmall,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              alignment: WrapAlignment.end,
                              children: [
                                if (widget.onLogTemplate != null)
                                  FilledButton.tonalIcon(
                                    key: Key(
                                      'log_workout_template_${template.id}',
                                    ),
                                    onPressed: template.exercises.isEmpty
                                        ? null
                                        : () => widget.onLogTemplate!(template),
                                    icon: const Icon(Icons.edit_note_outlined),
                                    label: const Text('Log from Template'),
                                  ),
                                TextButton(
                                  onPressed: () => _edit(existing: template),
                                  child: const Text('Edit template'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }, childCount: _templates.length),
            ),
          ),
      ],
    );
  }
}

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
  late final TextEditingController _name = TextEditingController(
    text: widget.duplicate
        ? 'Copy of ${widget.template?.name ?? ''}'
        : widget.template?.name ?? '',
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.template?.description ?? '',
  );
  final _search = TextEditingController();
  final List<_TemplateEntry> _entries = [];
  List<Exercise> _library = const [];
  bool _loadingExercises = true;
  bool _saving = false;
  bool _hasMissingReferences = false;
  String? _exerciseError;
  String? _formError;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _loadExercises();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _search.dispose();
    for (final entry in _entries) {
      entry.dispose();
    }
    super.dispose();
  }

  Future<void> _loadExercises() async {
    final repository = widget.exerciseRepository;
    final builtIns = repository.getAllBuiltInExercises();
    final result = await repository.getCustomExercises();
    if (!mounted) return;
    switch (result) {
      case ExerciseRepositorySuccess<List<Exercise>>(:final value):
        _library = [...builtIns, ...value];
        _exerciseError = null;
      case ExerciseRepositoryFailure<List<Exercise>>():
        _library = builtIns;
        _exerciseError = 'Custom exercises could not be loaded. Built-in exercises remain available.';
    }
    if (widget.template != null) {
      final byId = {
        for (final exercise in _library)
          '${exercise.source.name}:${exercise.id}': exercise,
      };
      for (final item in widget.template!.exercises) {
        final key =
            '${item.exercise.isCustom ? 'custom' : 'builtIn'}:${item.exercise.exerciseId}';
        final exercise = byId[key];
        if (exercise != null) {
          _entries.add(_TemplateEntry.fromModel(exercise, item));
        } else {
          _hasMissingReferences = true;
        }
      }
    }
    if (_hasMissingReferences) {
      _exerciseError = 'One or more saved exercises are no longer available. The template is read-only so those entries are not silently removed.';
    }
    setState(() => _loadingExercises = false);
  }

  Future<void> _chooseExercise() async {
    final picked = await showDialog<Exercise>(
      context: context,
      builder: (context) => _ExercisePicker(exercises: _library),
    );
    if (picked == null || !mounted) return;
    if (_entries.any(
      (entry) =>
          entry.exercise.id == picked.id &&
          entry.exercise.source == picked.source,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('That exercise is already in this template.'),
        ),
      );
      return;
    }
    setState(() => _entries.add(_TemplateEntry(picked)));
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _entries.length) return;
    setState(() {
      final item = _entries.removeAt(index);
      _entries.insert(target, item);
    });
  }

  void _remove(int index) => setState(() => _entries.removeAt(index).dispose());

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 100) {
      setState(
        () =>
            _formError = 'Enter a template name between 1 and 100 characters.',
      );
      return;
    }
    try {
      final draft = WorkoutTemplateDraft(
        name: name,
        description: _description.text,
        exercises: [
          for (var i = 0; i < _entries.length; i++) _entries[i].toDraft(i + 1),
        ],
      );
      setState(() {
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
          Navigator.pop(context, true);
        case WorkoutFailure<WorkoutTemplate>(:final kind):
          setState(() {
            _saving = false;
            _formError = _failureMessage(kind);
          });
      }
    } on WorkoutValidationException catch (error) {
      setState(() {
        _formError = _validationMessage(error.field);
        _saving = false;
      });
    } on FormatException {
      setState(() {
        _formError = 'Check sets, repetitions, and target weight. Use whole numbers for sets and repetitions.';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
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
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                TextField(
                  controller: _name,
                  maxLength: 100,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Template name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _description,
                  maxLength: 1000,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Description (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_exerciseError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(
                      _exerciseError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Exercises',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const Key('add_template_exercise'),
                      onPressed: _chooseExercise,
                      icon: const Icon(Icons.add),
                      label: const Text('Add'),
                    ),
                  ],
                ),
                if (_entries.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                    child: Text(
                      'Add exercises from your library to build this template.',
                    ),
                  ),
                for (var i = 0; i < _entries.length; i++) _entryCard(i),
                if (_formError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                    ),
                    child: Text(
                      _formError!,
                      key: const Key('template_form_error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                FilledButton.icon(
                  key: const Key('save_workout_template'),
                  onPressed: _saving || _hasMissingReferences ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving…' : 'Save template'),
                ),
              ],
            ),
    ),
  );

  Widget _entryCard(int index) {
    final entry = _entries[index];
    return Card(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${index + 1}. ${entry.exercise.name}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: AppSpacing.xs,
                children: [
                  IconButton(
                    tooltip: 'Move up',
                    onPressed: index == 0 ? null : () => _move(index, -1),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    tooltip: 'Move down',
                    onPressed: index == _entries.length - 1
                        ? null
                        : () => _move(index, 1),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                  IconButton(
                    tooltip: 'Remove exercise',
                    onPressed: () => _remove(index),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final sets = _numberField(
                  entry.sets,
                  'Planned sets *',
                  allowDecimal: false,
                );
                final repetitions = _numberField(
                  entry.repetitions,
                  'Target reps',
                  allowDecimal: false,
                );
                if (constraints.maxWidth < 440) {
                  return Column(
                    children: [
                      sets,
                      const SizedBox(height: AppSpacing.sm),
                      repetitions,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: sets),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: repetitions),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            _numberField(
              entry.weight,
              'Target weight (kg, optional)',
              allowDecimal: true,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: entry.notes,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    required bool allowDecimal,
  }) => TextField(
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: allowDecimal),
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      isDense: true,
    ),
  );
}

class _TemplateEntry {
  _TemplateEntry(this.exercise)
    : sets = TextEditingController(),
      repetitions = TextEditingController(),
      weight = TextEditingController(),
      notes = TextEditingController();
  _TemplateEntry.fromModel(this.exercise, WorkoutTemplateExercise value)
    : sets = TextEditingController(text: '${value.plannedSets}'),
      repetitions = TextEditingController(
        text: value.targetRepetitions?.toString() ?? '',
      ),
      weight = TextEditingController(
        text: value.targetWeightKg?.toString() ?? '',
      ),
      notes = TextEditingController(text: value.notes ?? '');
  final Exercise exercise;
  final TextEditingController sets, repetitions, weight, notes;
  WorkoutTemplateExerciseDraft toDraft(int order) {
    final parsedSets = int.tryParse(sets.text.trim());
    final parsedReps = repetitions.text.trim().isEmpty
        ? null
        : int.tryParse(repetitions.text.trim());
    final parsedWeight = weight.text.trim().isEmpty
        ? null
        : double.tryParse(weight.text.trim());
    if (parsedSets == null ||
        (repetitions.text.trim().isNotEmpty && parsedReps == null) ||
        (weight.text.trim().isNotEmpty && parsedWeight == null)) {
      throw const FormatException('invalid numbers');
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
      targetWeightKg: parsedWeight,
      notes: notes.text,
    );
  }

  void dispose() {
    sets.dispose();
    repetitions.dispose();
    weight.dispose();
    notes.dispose();
  }
}

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker({required this.exercises});
  final List<Exercise> exercises;
  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches = widget.exercises
        .where(
          (e) =>
              e.name.toLowerCase().contains(query.trim().toLowerCase()) ||
              e.primaryMuscles.any(
                (m) => m.toLowerCase().contains(query.trim().toLowerCase()),
              ),
        )
        .toList();
    return AlertDialog(
      title: const Text('Choose an exercise'),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(
          children: [
            TextField(
              key: const Key('template_exercise_search'),
              onChanged: (value) => setState(() => query = value),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Search exercises',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: ListView.builder(
                itemCount: matches.length,
                itemBuilder: (context, index) {
                  final exercise = matches[index];
                  return ListTile(
                    key: Key('pick_${exercise.source.name}_${exercise.id}'),
                    title: Text(exercise.name),
                    subtitle: Text(
                      exercise.source == ExerciseSource.custom
                          ? 'Custom exercise'
                          : 'Built-in',
                    ),
                    onTap: () => Navigator.pop(context, exercise),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

String _failureMessage(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated => 'Sign in to manage workout templates.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'This template is not available to the current account.',
  WorkoutFailureKind.notFound =>
    'The template could not be found. Refresh and try again.',
  WorkoutFailureKind.invalidData => 'Some template information or exercise references are invalid. Check the entries and retry.',
  WorkoutFailureKind.conflict =>
    'A conflicting template update occurred. Reload and try again.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected => 'Workout templates are temporarily unavailable. Your edits are still here; retry when connected.',
};

String _validationMessage(String field) => switch (field) {
  'duplicate_exercise' => 'Each exercise can be added only once.',
  'target_weight_kg' =>
    'Target weight must be a finite, non-negative value in kilograms.',
  _ => 'Check the template name and exercise settings.',
};
