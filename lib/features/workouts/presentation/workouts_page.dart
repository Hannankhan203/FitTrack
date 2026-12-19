import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../cardio/presentation/cardio_repository_scope.dart';
import '../../home/presentation/home_dashboard_repository_scope.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import '../domain/workout_repositories.dart';
import '../domain/workout_models.dart';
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
  bool _libraryNeedsRefresh = false;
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
      if (_selectedSection != 0) {
        _libraryNeedsRefresh = true;
        return;
      }
      _libraryNeedsRefresh = false;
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
      MaterialPageRoute<bool>(
        builder: (_) =>
            ExerciseFormPage(initialCategoryId: _selectedCategoryId),
      ),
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

  void _selectSection(int value, {WorkoutTemplate? template}) {
    final returningToLibrary = value == 0 && _selectedSection != 0;
    setState(() {
      if (value == 2) {
        _templateForLogging = null;
      } else if (value == 1) {
        _templateForLogging = template;
      }
      _selectedSection = value;
    });
    if (returningToLibrary && _libraryNeedsRefresh) {
      _libraryNeedsRefresh = false;
      _loadCustomExercises();
    }
  }

  Widget _buildSectionSwitcher() => _WorkoutSectionSwitcher(
    key: const Key('workout_section_switcher'),
    selectedSection: _selectedSection,
    onSelected: (value) => _selectSection(value),
  );

  @override
  Widget build(BuildContext context) {
    if (_selectedSection == 2) {
      return WorkoutTemplatesPage(
        refreshVersion: widget.refreshVersion,
        sectionSwitcher: _buildSectionSwitcher(),
        onLibraryPressed: () => _selectSection(0),
        onLogPressed: () => _selectSection(1),
        onLogTemplate: (template) => _selectSection(1, template: template),
      );
    }
    if (_selectedSection == 1) {
      final repositories = WorkoutRepositoryScope.maybeOf(context);
      final sessions = repositories?.sessions;
      return WorkoutLoggingPage(
        refreshVersion: widget.refreshVersion,
        template: _templateForLogging,
        exercises: _repository!,
        sessions: sessions,
        sets: repositories?.sets,
        history: sessions is WorkoutHistoryRepository
            ? sessions as WorkoutHistoryRepository
            : null,
        cardio: CardioRepositoryScope.maybeOf(context),
        dashboard: HomeDashboardRepositoryScope.maybeOf(context),
        sectionSwitcher: _buildSectionSwitcher(),
        onLibraryPressed: () => _selectSection(0),
        onTemplatesPressed: () => _selectSection(2),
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
            AppSpacing.md,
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
                    _buildSectionSwitcher(),
                    const SizedBox(height: AppSpacing.md),
                    _ExerciseLibraryHeader(
                      key: const Key('exercise_library_heading'),
                      title: 'Exercise Library',
                      subtitle:
                          'Browse movements by category or find one by name, muscle, or equipment.',
                      metadata:
                          '${_exercises.length} built-in exercises available offline · ${_customExercises.length} custom',
                      actionLabel: 'Add exercise',
                      onActionPressed: _openCreateForm,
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
                      const SizedBox(height: AppSpacing.sm),
                      Semantics(
                        label: 'Loading custom exercises',
                        liveRegion: true,
                        child: const LinearProgressIndicator(),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      key: const Key('exercise_search_field'),
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search by name, muscle, or equipment',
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
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final useWrap = constraints.maxWidth >= 720;
              return Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.xs,
                  AppSpacing.lg,
                  AppSpacing.xs,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: SizedBox(
                      width: double.infinity,
                      child: _CategoryFilterBar(
                        key: const Key('exercise_category_filters'),
                        categories: _categories,
                        selectedCategoryId: _selectedCategoryId,
                        useWrap: useWrap,
                        onSelected: (categoryId) =>
                            setState(() => _selectedCategoryId = categoryId),
                      ),
                    ),
                  ),
                ),
              );
            },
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
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                    '${visibleExercises.length} ${visibleExercises.length == 1 ? 'exercise' : 'exercises'}',
                    key: const Key('exercise_library_result_count'),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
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
    final colors = theme.colorScheme;
    final categoryName = category?.displayName.trim();
    final normalizedCategory = categoryName?.toLowerCase();
    final categoryDuplicatesPrimary =
        normalizedCategory != null &&
        exercise.primaryMuscles.any((muscle) {
          final normalizedMuscle = muscle.trim().toLowerCase();
          return normalizedMuscle == normalizedCategory ||
              normalizedMuscle.contains(normalizedCategory);
        });
    final inlineMetadata = <String>[
      if (categoryName != null &&
          categoryName.isNotEmpty &&
          !categoryDuplicatesPrimary)
        categoryName,
      if (exercise.primaryMuscles.isNotEmpty)
        'Targets ${exercise.primaryMuscles.join(', ')}',
      exerciseDifficultyLabel(exercise.difficulty),
      if (exercise.equipment.isNotEmpty)
        exercise.equipment.map(exerciseEquipmentLabel).join(', '),
      if (exercise.source == ExerciseSource.builtIn) 'Built-in',
    ];
    final metadataStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        button: true,
        child: InkWell(
          key: Key('exercise_item_${exercise.id}'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.md,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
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
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (exercise.source == ExerciseSource.custom)
                            _CustomSourceBadge(
                              hasFollowingMetadata: inlineMetadata.isNotEmpty,
                            ),
                          for (var i = 0; i < inlineMetadata.length; i++)
                            _InlineMetadataItem(
                              label: inlineMetadata[i],
                              style: metadataStyle,
                              showSeparator: i < inlineMetadata.length - 1,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Icon(
                  Icons.chevron_right,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomSourceBadge extends StatelessWidget {
  const _CustomSourceBadge({required this.hasFollowingMetadata});

  final bool hasFollowingMetadata;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final badge = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.compact),
        border: Border.all(
          color: colors.tertiary.withValues(alpha: 0.25),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 2,
        ),
        child: Text(
          'Custom',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onTertiaryContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
    if (!hasFollowingMetadata) return badge;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        badge,
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: Text(
              '·',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _InlineMetadataItem extends StatelessWidget {
  const _InlineMetadataItem({
    required this.label,
    required this.style,
    required this.showSeparator,
  });

  final String label;
  final TextStyle? style;
  final bool showSeparator;

  @override
  Widget build(BuildContext context) {
    if (!showSeparator) {
      return Text(label, style: style);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(child: Text(label, style: style)),
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: Text('·', style: style),
          ),
        ),
      ],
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
                  borderRadius: BorderRadius.circular(AppRadii.button),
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

class _WorkoutSectionSwitcher extends StatelessWidget {
  const _WorkoutSectionSwitcher({
    required this.selectedSection,
    required this.onSelected,
    super.key,
  });

  final int selectedSection;
  final ValueChanged<int> onSelected;

  static const _sections = <({int value, String label})>[
    (value: 0, label: 'Library'),
    (value: 1, label: 'Log Workout'),
    (value: 2, label: 'Templates'),
  ];

  static const double _desktopMaxWidth = 460;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final trackColor = surfaces?.base ?? colors.surface;
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final baseLabelStyle =
        theme.textTheme.labelLarge ??
        const TextStyle(fontSize: 14, fontWeight: FontWeight.w600);
    final selectedTextStyle = baseLabelStyle.copyWith(
      color: colors.onPrimaryContainer,
      fontWeight: FontWeight.w700,
    );
    final unselectedTextStyle = baseLabelStyle.copyWith(
      color: colors.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );

    final labelWidths = <double>[
      for (final section in _sections)
        _measureLabelWidth(
          section.label,
          selectedTextStyle,
          textDirection,
          textScaler,
        ),
    ];
    final totalLabelWidth = labelWidths.fold<double>(0, (a, b) => a + b);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompactViewport = constraints.maxWidth < 540;
        final trackMaxWidth = isCompactViewport
            ? constraints.maxWidth
            : math.min(constraints.maxWidth, _desktopMaxWidth);
        const horizontalChrome = AppSpacing.xs * 4 + 2;
        final innerAvailableWidth = trackMaxWidth - horizontalChrome;
        const minHorizontalPaddingPerSide = 7.0;
        final minRequiredSingleRowWidth =
            totalLabelWidth + _sections.length * minHorizontalPaddingPerSide * 2;
        final fitsSingleRow = minRequiredSingleRowWidth <= innerAvailableWidth;

        Widget buildSegment({
          required ({int value, String label}) section,
          required EdgeInsetsGeometry textPadding,
          required bool fillCellWidth,
        }) {
          final isSelected = selectedSection == section.value;
          final pill = DecoratedBox(
            decoration: BoxDecoration(
              color: isSelected ? colors.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadii.compact),
              border: isSelected
                  ? Border.all(color: colors.primary.withValues(alpha: 0.25))
                  : null,
            ),
            child: Padding(
              padding: textPadding,
              child: Center(
                widthFactor: fillCellWidth ? null : 1,
                child: Text(
                  section.label,
                  maxLines: fitsSingleRow ? 1 : null,
                  softWrap: !fitsSingleRow,
                  textAlign: TextAlign.center,
                  style: isSelected ? selectedTextStyle : unselectedTextStyle,
                ),
              ),
            ),
          );

          return Semantics(
            container: true,
            button: true,
            selected: isSelected,
            inMutuallyExclusiveGroup: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadii.compact),
                onTap: () => onSelected(section.value),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: AppSizes.minimumTapTarget,
                    minHeight: AppSizes.minimumTapTarget,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    child: pill,
                  ),
                ),
              ),
            ),
          );
        }

        final Widget content;
        if (!fitsSingleRow) {
          content = Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xs,
            ),
            child: Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final section in _sections)
                  buildSegment(
                    section: section,
                    textPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.xs,
                    ),
                    fillCellWidth: false,
                  ),
              ],
            ),
          );
        } else if (isCompactViewport) {
          content = Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              children: [
                for (var i = 0; i < _sections.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    flex: (labelWidths[i] + 16).round(),
                    child: buildSegment(
                      section: _sections[i],
                      textPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                        vertical: AppSpacing.xs,
                      ),
                      fillCellWidth: true,
                    ),
                  ),
                ],
              ],
            ),
          );
        } else {
          final horizontalSidePadding =
              ((innerAvailableWidth - totalLabelWidth) /
                      (_sections.length * 2))
                  .clamp(minHorizontalPaddingPerSide, AppSpacing.md);
          content = Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _sections.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpacing.xs),
                  buildSegment(
                    section: _sections[i],
                    textPadding: EdgeInsets.symmetric(
                      horizontal: horizontalSidePadding,
                      vertical: AppSpacing.xs,
                    ),
                    fillCellWidth: false,
                  ),
                ],
              ],
            ),
          );
        }

        final track = DecoratedBox(
          decoration: BoxDecoration(
            color: trackColor,
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
          child: content,
        );

        if (isCompactViewport) {
          return track;
        }
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _desktopMaxWidth),
            child: track,
          ),
        );
      },
    );
  }

  static double _measureLabelWidth(
    String text,
    TextStyle style,
    TextDirection textDirection,
    TextScaler textScaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }
}

class _ExerciseLibraryHeader extends StatelessWidget {
  const _ExerciseLibraryHeader({
    required this.title,
    required this.subtitle,
    required this.metadata,
    required this.actionLabel,
    required this.onActionPressed,
    super.key,
  });

  final String title;
  final String subtitle;
  final String metadata;
  final String actionLabel;
  final VoidCallback onActionPressed;

  bool _canFitInline(
    BuildContext context,
    ThemeData theme,
    double maxWidth,
  ) {
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final titleStyle =
        theme.textTheme.headlineSmall ??
        const TextStyle(fontSize: 22, fontWeight: FontWeight.w700);
    final buttonStyle =
        theme.textTheme.labelLarge ??
        const TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

    final titlePainter = TextPainter(
      text: TextSpan(text: title, style: titleStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final fullTitleWidth = titlePainter.width.ceilToDouble();
    titlePainter.dispose();

    final buttonLabelPainter = TextPainter(
      text: TextSpan(text: actionLabel, style: buttonStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final estimatedButtonWidth = math.max(
      buttonLabelPainter.width.ceilToDouble() + 16 + AppSpacing.sm + 32,
      AppSizes.minimumTapTarget,
    );
    buttonLabelPainter.dispose();

    return fullTitleWidth + AppSpacing.md + estimatedButtonWidth <= maxWidth;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleWidget = Text(
      title,
      style: theme.textTheme.headlineSmall,
    );
    final actionButton = FilledButton.icon(
      key: const Key('add_custom_exercise'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(AppSizes.minimumTapTarget, 36),
        padding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: AppSpacing.xs,
        ),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: onActionPressed,
      icon: const Icon(Icons.add, size: 16),
      label: Text(actionLabel),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (_canFitInline(context, theme, constraints.maxWidth)) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: titleWidget),
                  const SizedBox(width: AppSpacing.md),
                  actionButton,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                titleWidget,
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: actionButton,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          subtitle,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          metadata,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _CategoryFilterBar extends StatefulWidget {
  const _CategoryFilterBar({
    required this.categories,
    required this.selectedCategoryId,
    required this.useWrap,
    required this.onSelected,
    super.key,
  });

  final List<ExerciseCategory> categories;
  final String? selectedCategoryId;
  final bool useWrap;
  final ValueChanged<String?> onSelected;

  @override
  State<_CategoryFilterBar> createState() => _CategoryFilterBarState();
}

class _CategoryFilterBarState extends State<_CategoryFilterBar> {
  final _scrollController = ScrollController();
  bool _canScrollStart = false;
  bool _canScrollEnd = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_syncScrollAffordance);
    _scheduleScrollAffordanceSync();
  }

  @override
  void didUpdateWidget(covariant _CategoryFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.useWrap != widget.useWrap ||
        oldWidget.categories.length != widget.categories.length) {
      _scheduleScrollAffordanceSync();
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_syncScrollAffordance)
      ..dispose();
    super.dispose();
  }

  void _scheduleScrollAffordanceSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncScrollAffordance();
      }
    });
  }

  void _syncScrollAffordance() {
    if (widget.useWrap || !_scrollController.hasClients) {
      if (_canScrollStart || _canScrollEnd) {
        setState(() {
          _canScrollStart = false;
          _canScrollEnd = false;
        });
      }
      return;
    }
    final position = _scrollController.position;
    final nextStart = position.pixels > 2;
    final nextEnd = position.maxScrollExtent - position.pixels > 2;
    if (nextStart != _canScrollStart || nextEnd != _canScrollEnd) {
      setState(() {
        _canScrollStart = nextStart;
        _canScrollEnd = nextEnd;
      });
    }
  }

  List<Widget> _buildChips() => [
    FilterChip(
      key: const Key('exercise_category_all'),
      label: const Text('All'),
      selected: widget.selectedCategoryId == null,
      onSelected: (_) => widget.onSelected(null),
    ),
    for (final category in widget.categories)
      FilterChip(
        key: Key('exercise_category_${category.id}'),
        label: Text(category.displayName),
        selected: widget.selectedCategoryId == category.id,
        onSelected: (_) => widget.onSelected(category.id),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final chips = _buildChips();
    if (widget.useWrap) {
      return Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: chips,
      );
    }

    final fadeColor = Theme.of(context).scaffoldBackgroundColor;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _scheduleScrollAffordanceSync();
        return false;
      },
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          SingleChildScrollView(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: AppSpacing.sm,
              children: chips,
            ),
          ),
          if (_canScrollStart)
            PositionedDirectional(
              top: 0,
              bottom: 0,
              start: 0,
              width: AppSpacing.lg,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    key: const Key('exercise_category_scroll_affordance_start'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: AlignmentDirectional.centerStart,
                        end: AlignmentDirectional.centerEnd,
                        colors: [fadeColor, fadeColor.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_canScrollEnd)
            PositionedDirectional(
              top: 0,
              bottom: 0,
              end: 0,
              width: AppSpacing.lg,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    key: const Key('exercise_category_scroll_affordance_end'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: AlignmentDirectional.centerEnd,
                        end: AlignmentDirectional.centerStart,
                        colors: [fadeColor, fadeColor.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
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
