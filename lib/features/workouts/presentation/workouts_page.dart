import 'package:flutter/material.dart';

import '../../cardio/presentation/cardio_repository_scope.dart';
import '../../cardio/presentation/cardio_section_page.dart';
import '../../../core/constants/app_spacing.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import 'exercise_category_icons.dart';
import 'exercise_library_filter.dart';
import 'exercise_form_page.dart';
import 'exercise_repository_scope.dart';
import 'workout_session_navigation.dart';
import 'workout_history_page.dart';
import 'workout_repository_scope.dart';
import 'workout_templates_page.dart';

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
  bool _showTemplates = false;
  int _customRequest = 0;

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
      if (_showTemplates) return;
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

  Future<void> _openHistory() async {
    final repos = WorkoutRepositoryScope.maybeOf(context);
    if (repos?.sessions == null || repos?.sets == null || _repository == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Workout history is unavailable until workout services are configured.',
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutHistoryPage(
          sessions: repos!.sessions!,
          sets: repos.sets!,
          exercises: _repository!,
        ),
      ),
    );
  }

  Future<void> _openCardio() async {
    final repository = CardioRepositoryScope.maybeOf(context);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CardioSectionPage(repository: repository),
      ),
    );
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
    if (_showTemplates) {
      return WorkoutTemplatesPage(
        refreshVersion: widget.refreshVersion,
        onLibraryPressed: () => setState(() => _showTemplates = false),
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
                    SegmentedButton<bool>(
                      key: const Key('workout_section_switcher'),
                      segments: const [
                        ButtonSegment(
                          value: false,
                          label: Text('Library'),
                          icon: Icon(Icons.fitness_center_outlined),
                        ),
                        ButtonSegment(
                          value: true,
                          label: Text('Templates'),
                          icon: Icon(Icons.view_list_outlined),
                        ),
                      ],
                      selected: {_showTemplates},
                      onSelectionChanged: (value) =>
                          setState(() => _showTemplates = value.single),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Exercise Library',
                      key: const Key('exercise_library_heading'),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '${_exercises.length} built-in exercises available offline · ${_customExercises.length} custom',
                      key: const Key('exercise_library_total_count'),
                      style: theme.textTheme.bodyMedium?.copyWith(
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
                        OutlinedButton.icon(
                          key: const Key('start_empty_workout'),
                          onPressed: () => startOrResumeWorkout(context),
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('Start workout'),
                        ),
                        OutlinedButton.icon(
                          key: const Key('open_workout_history'),
                          onPressed: _openHistory,
                          icon: const Icon(Icons.history),
                          label: const Text('History'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Card(
                      key: const Key('cardio_entry_point'),
                      child: ListTile(
                        leading: Icon(
                          Icons.directions_run_outlined,
                          color: theme.colorScheme.primary,
                        ),
                        title: const Text('Cardio activities'),
                        subtitle: const Text(
                          'Log cardio separately from strength workouts.',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openCardio,
                      ),
                    ),
                    if (_customError case final error?) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        error,
                        key: const Key('custom_exercise_load_error'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ] else if (_customLoading) ...[
                      const SizedBox(height: AppSpacing.xs),
                      const LinearProgressIndicator(),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      key: const Key('exercise_search_field'),
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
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
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 54,
            child: SingleChildScrollView(
              key: const Key('exercise_category_filters'),
              scrollDirection: Axis.horizontal,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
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
                          avatar: Icon(
                            exerciseCategoryIcon(category),
                            size: 18,
                          ),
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
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _LibraryMessage(
              icon: Icons.cloud_off_outlined,
              title: _error!,
              actionLabel: 'Retry',
              onPressed: _loadCatalog,
            ),
          )
        else if (_exercises.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: _LibraryMessage(
              icon: Icons.fitness_center_outlined,
              title: 'No exercises are available yet.',
            ),
          )
        else if (visibleExercises.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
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
                      child: _ExerciseListCard(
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

class _ExerciseListCard extends StatelessWidget {
  const _ExerciseListCard({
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
      exercise.primaryMuscles.join(', '),
      exerciseDifficultyLabel(exercise.difficulty),
      if (exercise.equipment.isNotEmpty)
        exercise.equipment.map(exerciseEquipmentLabel).join(', '),
    ];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('exercise_item_${exercise.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  exerciseCategory == null
                      ? Icons.fitness_center_outlined
                      : exerciseCategoryIcon(exerciseCategory),
                  color: theme.colorScheme.onPrimaryContainer,
                  size: 21,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            exercise.name,
                            key: Key('exercise_name_${exercise.id}'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (exercise.source == ExerciseSource.custom) ...[
                          const SizedBox(width: AppSpacing.xs),
                          _SourceChip(label: 'Custom', custom: true),
                        ] else ...[
                          const SizedBox(width: AppSpacing.xs),
                          const _SourceChip(label: 'Built-in'),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      meta.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant,
                semanticLabel: 'Open ${exercise.name}',
              ),
            ],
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
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: theme.colorScheme.primary),
            const SizedBox(height: AppSpacing.md),
            Text(title, textAlign: TextAlign.center),
            if (actionLabel != null && onPressed != null) ...[
              const SizedBox(height: AppSpacing.md),
              TextButton(onPressed: onPressed, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
