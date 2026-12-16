import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/section_header.dart';
import '../../cardio/presentation/cardio_repository_scope.dart';
import '../../home/presentation/home_dashboard_repository_scope.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import '../domain/workout_repositories.dart';
import '../domain/workout_models.dart';
import 'exercise_category_icons.dart';
import 'exercise_library_filter.dart';
import 'exercise_form_page.dart';
import 'exercise_repository_scope.dart';
import 'workout_repository_scope.dart';
import 'workout_templates_page.dart';
import 'workout_logging_page.dart';

/// Offline-first browser for the app's bundled exercise catalog.
class WorkoutsPage extends StatefulWidget {
  const WorkoutsPage({
    this.refreshVersion = 0,
    this.onExerciseSelected,
    super.key,
  });

  /// Opens the selected exercise in the details route.
  final Future<void> Function(Exercise)? onExerciseSelected;
  final int refreshVersion;

  @override
  State<WorkoutsPage> createState() => _WorkoutsPageState();
}

class _WorkoutsPageState extends State<WorkoutsPage> {
  final _searchController = TextEditingController();
  ExerciseRepository? _repository;
  List<Exercise> _exercises = const [];
  List<Exercise> _customExercises = const [];
  List<ExerciseCategory> _categories = const [];
  String? _selectedCategoryId;
  String? _error;
  String? _customError;
  bool _customLoading = false;
  bool _loading = true;
  bool _started = false;
  int _selectedSection = 0;
  int _customRequest = 0;
  WorkoutTemplate? _templateForLogging;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _repository = ExerciseRepositoryScope.of(context);
      _loadCatalog();
    }
  }

  @override
  void didUpdateWidget(covariant WorkoutsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion) {
      if (_selectedSection != 0) return;
      _loadCustomExercises();
    }
  }

  @override
  void dispose() {
    _customRequest++;
    _searchController.dispose();
    super.dispose();
  }

  void _loadCatalog() {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repository = _repository!;
      final categories = repository.categories;
      final exercises = repository.getAllBuiltInExercises();
      if (categories.isEmpty || exercises.isEmpty) {
        setState(() {
          _categories = categories;
          _exercises = exercises;
          _loading = false;
        });
        return;
      }
      final categoryIds = categories.map((category) => category.id).toSet();
      if (exercises.any(
        (exercise) => !categoryIds.contains(exercise.categoryId),
      )) {
        throw const FormatException('Invalid catalog category reference.');
      }
      setState(() {
        _categories = categories;
        _exercises = exercises;
        _loading = false;
      });
      _loadCustomExercises();
    } catch (_) {
      setState(() {
        _loading = false;
        _error = 'We could not load the exercise library. Please retry.';
      });
    }
  }

  Future<void> _loadCustomExercises() async {
    final repository = _repository;
    if (repository == null) return;
    final request = ++_customRequest;
    setState(() {
      _customLoading = true;
      _customError = null;
    });
    final result = await repository.getCustomExercises();
    if (!mounted || request != _customRequest) return;
    switch (result) {
      case ExerciseRepositorySuccess<List<Exercise>>(:final value):
        setState(() {
          _customExercises = value;
          _customLoading = false;
        });
      case ExerciseRepositoryFailure<List<Exercise>>(:final kind):
        setState(() {
          if (kind == ExerciseRepositoryFailureKind.unauthenticated ||
              kind == ExerciseRepositoryFailureKind.permissionDenied ||
              kind == ExerciseRepositoryFailureKind.ownershipMismatch) {
            _customExercises = const [];
          }
          _customLoading = false;
          _customError = switch (kind) {
            ExerciseRepositoryFailureKind.unauthenticated =>
              'Sign in to load and manage custom exercises.',
            ExerciseRepositoryFailureKind.permissionDenied =>
              'Custom exercises are not available to this account.',
            ExerciseRepositoryFailureKind.ownershipMismatch => 'Your session changed. Refresh to load exercises for the active account.',
            ExerciseRepositoryFailureKind.invalidData =>
              'Some saved custom exercises could not be read.',
            ExerciseRepositoryFailureKind.duplicateName =>
              'Duplicate custom exercise names need to be resolved.',
            ExerciseRepositoryFailureKind.unavailable ||
            ExerciseRepositoryFailureKind.unexpected =>
              'Custom exercises require an available Supabase connection.',
          };
        });
    }
  }

  Future<void> _openCreateForm() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const ExerciseFormPage()),
    );
    if (!mounted) return;
    await _loadCustomExercises();
  }

  Future<void> _selectExercise(Exercise exercise) async {
    final callback = widget.onExerciseSelected;
    if (callback == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Exercise details are unavailable.')),
      );
      return;
    }
    await callback(exercise);
    if (!mounted) return;
    await _loadCustomExercises();
  }

  List<Exercise> get _allExercises =>
      List.unmodifiable([..._exercises, ..._customExercises]);

  List<Exercise> get _visibleExercises => filterExercises(
    exercises: _allExercises,
    categoryId: _selectedCategoryId,
    query: _searchController.text,
  );

  ExerciseCategory? _category(String categoryId) {
    for (final category in _categories) {
      if (category.id == categoryId) return category;
    }
    return null;
  }

  String _categoryName(String categoryId) =>
      _category(categoryId)?.displayName ?? 'Exercise';

  int _countForCategory(String categoryId) => _allExercises
      .where((exercise) => exercise.categoryId == categoryId)
      .length;

  @override
  Widget build(BuildContext context) {
    if (_selectedSection == 2) {
      return WorkoutTemplatesPage(
        refreshVersion: widget.refreshVersion,
        onLibraryPressed: () => setState(() => _selectedSection = 0),
        onLogPressed: () => setState(() {
          _templateForLogging = null;
          _selectedSection = 1;
        }),
        onLogTemplate: (template) => setState(() {
          _templateForLogging = template;
          _selectedSection = 1;
        }),
      );
    }
    if (_selectedSection == 1) {
      final repositories = WorkoutRepositoryScope.maybeOf(context);
      final sessions = repositories?.sessions;
      return WorkoutLoggingPage(
        template: _templateForLogging,
        exercises: _repository!,
        sessions: sessions,
        history: sessions is WorkoutHistoryRepository
            ? sessions as WorkoutHistoryRepository
            : null,
        cardio: CardioRepositoryScope.maybeOf(context),
        dashboard: HomeDashboardRepositoryScope.maybeOf(context),
        onLibraryPressed: () => setState(() => _selectedSection = 0),
        onTemplatesPressed: () => setState(() {
          _templateForLogging = null;
          _selectedSection = 2;
        }),
      );
    }
    final theme = Theme.of(context);
    final visibleExercises = _visibleExercises;
    return CustomScrollView(
      key: const Key('exercise_library_scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<int>(
                      key: const Key('workout_section_switcher'),
                      segments: const [
                        ButtonSegment(
                          value: 0,
                          label: Text('Library'),
                          icon: Icon(Icons.fitness_center_outlined),
                        ),
                        ButtonSegment(
                          value: 1,
                          label: Text('Log Workout'),
                          icon: Icon(Icons.edit_note_outlined),
                        ),
                        ButtonSegment(
                          value: 2,
                          label: Text('Templates'),
                          icon: Icon(Icons.view_list_outlined),
                        ),
                      ],
                      selected: {_selectedSection},
                      onSelectionChanged: (value) =>
                          setState(() => _selectedSection = value.single),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const SectionHeader(
                      title: 'Exercise Library',
                      prominent: true,
                      subtitle: 'Browse movements by category or find one by name, muscle, or equipment.',
                      key: Key('exercise_library_heading'),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      '${_exercises.length} built-in exercises available offline · ${_customExercises.length} custom',
                      key: const Key('exercise_library_total_count'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        FilledButton.icon(
                          key: const Key('add_custom_exercise'),
                          onPressed: _openCreateForm,
                          icon: const Icon(Icons.add),
                          label: const Text('Add exercise'),
                        ),
                      ],
                    ),
                    if (_customError case final error?) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: Text(
                              error,
                              key: const Key('custom_exercise_load_error'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            key: const Key('custom_exercise_retry'),
                            onPressed: _customLoading
                                ? null
                                : _loadCustomExercises,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ] else if (_customLoading) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Semantics(
                        label: 'Loading custom exercises',
                        liveRegion: true,
                        child: LinearProgressIndicator(),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      key: const Key('exercise_search_field'),
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Search the library',
                        hintText: 'Search exercises, muscles, equipment',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _searchController.text.isEmpty
                            ? null
                            : IconButton(
                                key: const Key('exercise_search_clear'),
                                tooltip: 'Clear search',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {});
                                },
                                icon: const Icon(Icons.close),
                              ),
                        filled: true,
                        fillColor: theme.colorScheme.surfaceContainerLow,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadii.control),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadii.control),
                          borderSide: BorderSide(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadii.control),
                          borderSide: BorderSide(
                            color: theme.colorScheme.primary,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SingleChildScrollView(
            key: const Key('exercise_category_filters'),
            scrollDirection: Axis.horizontal,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: FilterChip(
                      key: const Key('exercise_category_all'),
                      label: Text('All (${_allExercises.length})'),
                      selected: _selectedCategoryId == null,
                      onSelected: (_) =>
                          setState(() => _selectedCategoryId = null),
                    ),
                  ),
                  for (final category in _categories)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.sm),
                      child: FilterChip(
                        key: Key('exercise_category_${category.id}'),
                        avatar: Icon(exerciseCategoryIcon(category), size: 18),
                        label: Text(
                          '${category.displayName} (${_countForCategory(category.id)})',
                        ),
                        selected: _selectedCategoryId == category.id,
                        onSelected: (_) =>
                            setState(() => _selectedCategoryId = category.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.xs,
          ),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Text(
                  '${visibleExercises.length} ${visibleExercises.length == 1 ? 'exercise' : 'exercises'}',
                  key: const Key('exercise_library_result_count'),
                  style: theme.textTheme.labelLarge,
                ),
              ),
            ),
          ),
        ),
        if (_loading)
          SliverFillRemaining(
            hasScrollBody: false,
            child: const _LibraryLoading(),
          )
        else if (_error != null)
          SliverToBoxAdapter(
            child: Center(
              child: _LibraryMessage(
                icon: Icons.cloud_off_outlined,
                title: _error!,
                actionLabel: 'Retry',
                onPressed: _loadCatalog,
              ),
            ),
          )
        else if (_exercises.isEmpty)
          const SliverToBoxAdapter(
            child: _LibraryMessage(
              icon: Icons.fitness_center_outlined,
              title: 'No exercises are available yet.',
            ),
          )
        else if (visibleExercises.isEmpty)
          SliverToBoxAdapter(
            child: _LibraryMessage(
              icon: Icons.search_off_outlined,
              title: _emptyResultMessage(),
              actionLabel: 'Show all exercises',
              onPressed: () => setState(() {
                _selectedCategoryId = null;
                _searchController.clear();
              }),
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
                final exercise = visibleExercises[index];
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: _ExerciseListRow(
                        exercise: exercise,
                        category: _category(exercise.categoryId),
                        onTap: () {
                          _selectExercise(exercise);
                        },
                      ),
                    ),
                  ),
                );
              }, childCount: visibleExercises.length),
            ),
          ),
      ],
    );
  }

  String _emptyResultMessage() {
    final category = _selectedCategoryId == null
        ? null
        : _categoryName(_selectedCategoryId!);
    if (_searchController.text.trim().isEmpty && category != null) {
      return 'No exercises are listed in $category yet.';
    }
    if (_searchController.text.trim().isEmpty) {
      return 'No exercises match the selected filters.';
    }
    return category == null
        ? 'No exercises match “${_searchController.text.trim()}”. Try another search.'
        : 'No exercises match “${_searchController.text.trim()}” in $category. Try another search or choose All.';
  }
}

class _ExerciseListRow extends StatelessWidget {
  const _ExerciseListRow({
    required this.exercise,
    required this.category,
    required this.onTap,
  });

  final Exercise exercise;
  final ExerciseCategory? category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exerciseCategory = category;
    final categoryName = exerciseCategory?.displayName ?? 'Exercise';
    final meta = <String>[
      categoryName,
      if (exercise.primaryMuscles.isNotEmpty)
        'Targets ${exercise.primaryMuscles.join(', ')}',
      exerciseDifficultyLabel(exercise.difficulty),
      if (exercise.equipment.isNotEmpty)
        exercise.equipment.map(exerciseEquipmentLabel).join(', '),
    ];
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('exercise_item_${exercise.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.md,
          ),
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
                        Text(
                          exercise.name,
                          key: Key('exercise_name_${exercise.id}'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          exercise.description,
                          key: Key('exercise_description_${exercise.id}'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Icon(
                    Icons.chevron_right,
                    color: theme.colorScheme.onSurfaceVariant,
                    semanticLabel: 'Open ${exercise.name}',
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (exercise.source == ExerciseSource.custom)
                    _SourceChip(label: 'Custom', custom: true)
                  else
                    const _SourceChip(label: 'Built-in'),
                  for (final item in meta) _ExerciseMetaChip(label: item),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExerciseMetaChip extends StatelessWidget {
  const _ExerciseMetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({required this.label, this.custom = false});

  final String label;
  final bool custom;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Chip(
      label: Text(label),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      backgroundColor: custom
          ? colors.tertiaryContainer
          : colors.surfaceContainerHighest,
      labelStyle: TextStyle(
        color: custom ? colors.onTertiaryContainer : colors.onSurfaceVariant,
      ),
    );
  }
}

class _LibraryMessage extends StatelessWidget {
  const _LibraryMessage({
    required this.icon,
    required this.title,
    this.actionLabel,
    this.onPressed,
  });

  final IconData icon;
  final String title;
  final String? actionLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadii.card),
                ),
                child: Icon(
                  icon,
                  size: 28,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              if (actionLabel != null && onPressed != null) ...[
                const SizedBox(height: AppSpacing.md),
                FilledButton.tonal(
                  onPressed: onPressed,
                  child: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryLoading extends StatelessWidget {
  const _LibraryLoading();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Loading exercise library',
      child: ExcludeSemantics(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var index = 0; index < 3; index++) ...[
                    if (index > 0) const SizedBox(height: AppSpacing.sm),
                    Container(
                      height: 104,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(AppRadii.card),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
