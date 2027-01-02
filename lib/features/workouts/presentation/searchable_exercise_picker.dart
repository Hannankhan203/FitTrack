import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import '../domain/muscle_group.dart';
import 'active_rest_timer_controller.dart';
import 'exercise_details_page.dart';
import 'exercise_library_filter.dart';
import 'exercise_repository_scope.dart';

enum _PickerSourceFilter { all, builtIn, custom }

/// Opens the unified searchable exercise picker as a modal bottom sheet on
/// narrow viewports (`< 600px`) or a dialog on wider screens.
///
/// Provide either a pre-loaded [exercises] list or an [exerciseRepository]
/// (or both — passing [exerciseRepository] enables inspecting full exercise
/// details directly from the picker and retrying custom-exercise loads).
Future<Exercise?> showSearchableExercisePicker({
  required BuildContext context,
  List<Exercise>? exercises,
  List<ExerciseCategory>? categories,
  ExerciseRepository? exerciseRepository,
  Set<String> selectedKeys = const {},
  bool excludeCardio = false,
  String title = 'Choose an exercise',
  String keyPrefix = 'exercise',
  String itemKeyPrefix = 'pick',
  String? customLoadWarning,
  Future<List<Exercise>?> Function()? onRetryCustomLoad,
}) {
  final effectiveRepository =
      exerciseRepository ?? ExerciseRepositoryScope.maybeOf(context);
  final effectiveCategories =
      categories ?? effectiveRepository?.categories ?? const <ExerciseCategory>[];
  final isCompact = MediaQuery.sizeOf(context).width < 600;
  if (isCompact) {
    return showModalBottomSheet<Exercise>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SearchableExercisePicker(
        exercises: exercises,
        categories: effectiveCategories,
        exerciseRepository: effectiveRepository,
        selectedKeys: selectedKeys,
        isBottomSheet: true,
        excludeCardio: excludeCardio,
        title: title,
        keyPrefix: keyPrefix,
        itemKeyPrefix: itemKeyPrefix,
        customLoadWarning: customLoadWarning,
        onRetryCustomLoad: onRetryCustomLoad,
      ),
    );
  }
  return showDialog<Exercise>(
    context: context,
    builder: (context) => SearchableExercisePicker(
      exercises: exercises,
      categories: effectiveCategories,
      exerciseRepository: effectiveRepository,
      selectedKeys: selectedKeys,
      isBottomSheet: false,
      excludeCardio: excludeCardio,
      title: title,
      keyPrefix: keyPrefix,
      itemKeyPrefix: itemKeyPrefix,
      customLoadWarning: customLoadWarning,
      onRetryCustomLoad: onRetryCustomLoad,
    ),
  );
}

/// Reusable searchable, filterable exercise picker supporting built-in and
/// custom exercises, offline fallback, and direct navigation to
/// [ExerciseDetailsPage].
class SearchableExercisePicker extends StatefulWidget {
  const SearchableExercisePicker({
    required this.categories,
    required this.selectedKeys,
    required this.isBottomSheet,
    this.exercises,
    this.exerciseRepository,
    this.excludeCardio = false,
    this.isLoading = false,
    this.title = 'Choose an exercise',
    this.keyPrefix = 'exercise',
    this.itemKeyPrefix = 'pick',
    this.customLoadWarning,
    this.onRetryCustomLoad,
    super.key,
  });

  final List<Exercise>? exercises;
  final List<ExerciseCategory> categories;
  final ExerciseRepository? exerciseRepository;
  final Set<String> selectedKeys;
  final bool isBottomSheet;
  final bool excludeCardio;
  final bool isLoading;
  final String title;
  final String keyPrefix;
  final String itemKeyPrefix;
  final String? customLoadWarning;
  final Future<List<Exercise>?> Function()? onRetryCustomLoad;

  @override
  State<SearchableExercisePicker> createState() =>
      _SearchableExercisePickerState();
}

class _SearchableExercisePickerState extends State<SearchableExercisePicker> {
  final _searchController = TextEditingController();
  String _query = '';
  _PickerSourceFilter _sourceFilter = _PickerSourceFilter.all;
  String? _selectedCategoryId;
  ExerciseType? _selectedType;
  Equipment? _selectedEquipment;
  ExerciseDifficulty? _selectedDifficulty;
  MuscleGroup? _selectedMuscleGroup;
  bool _showMoreFilters = false;

  late List<Exercise> _exercises;
  bool _loadingCustom = false;
  String? _customLoadWarning;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _customLoadWarning = widget.customLoadWarning;
    if (widget.exercises != null) {
      _exercises = widget.exercises!;
    } else if (widget.exerciseRepository != null) {
      _exercises = widget.exerciseRepository!.getAllBuiltInExercises();
      _loadFromRepository();
    } else {
      _exercises = const [];
    }
  }

  @override
  void didUpdateWidget(covariant SearchableExercisePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.exercises != null && widget.exercises != oldWidget.exercises) {
      _exercises = widget.exercises!;
    }
    if (widget.customLoadWarning != oldWidget.customLoadWarning) {
      _customLoadWarning = widget.customLoadWarning;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadFromRepository() async {
    final repository = widget.exerciseRepository;
    if (repository == null) return;
    final generation = ++_loadGeneration;
    final builtIns = repository.getAllBuiltInExercises();
    setState(() {
      _loadingCustom = true;
      _customLoadWarning = null;
      if (_exercises.isEmpty) {
        _exercises = builtIns;
      }
    });

    ExerciseRepositoryResult<List<Exercise>> result;
    try {
      result = await repository.getCustomExercises();
    } on Object {
      result = const ExerciseRepositoryFailure(
        ExerciseRepositoryFailureKind.unexpected,
      );
    }
    if (!mounted || generation != _loadGeneration) return;

    switch (result) {
      case ExerciseRepositorySuccess<List<Exercise>>(:final value):
        setState(() {
          _exercises = [...builtIns, ...value];
          _loadingCustom = false;
          _customLoadWarning = null;
        });
      case ExerciseRepositoryFailure<List<Exercise>>():
        setState(() {
          _exercises = builtIns;
          _loadingCustom = false;
          _customLoadWarning =
              'Custom exercises could not be loaded. Built-in exercises remain available.';
        });
    }
  }

  Future<void> _handleRetryCustomLoad() async {
    if (_loadingCustom) return;
    final externalRetry = widget.onRetryCustomLoad;
    if (externalRetry != null) {
      setState(() => _loadingCustom = true);
      try {
        final refreshed = await externalRetry();
        if (!mounted) return;
        setState(() {
          if (refreshed != null) {
            _exercises = refreshed;
            _customLoadWarning = null;
          }
          _loadingCustom = false;
        });
      } on Object {
        if (!mounted) return;
        setState(() => _loadingCustom = false);
      }
      return;
    }
    await _loadFromRepository();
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
      _selectedType = null;
      _selectedEquipment = null;
      _selectedDifficulty = null;
      _selectedMuscleGroup = null;
    });
  }

  Future<void> _openExerciseDetails(Exercise exercise) async {
    final repository =
        widget.exerciseRepository ?? ExerciseRepositoryScope.maybeOf(context);
    if (repository == null) return;
    final hasScope = ExerciseRepositoryScope.maybeOf(context) != null;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) {
          final page = ExerciseDetailsPage(exerciseId: exercise.id);
          if (hasScope) return page;
          return ExerciseRepositoryScope(repository: repository, child: page);
        },
      ),
    );
  }

  int get _advancedFilterCount =>
      (_selectedType != null ? 1 : 0) +
      (_selectedEquipment != null ? 1 : 0) +
      (_selectedDifficulty != null ? 1 : 0) +
      (_selectedMuscleGroup != null ? 1 : 0);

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
    final prefix = widget.keyPrefix;
    final itemPrefix = widget.itemKeyPrefix;
    final effectiveRepository =
        widget.exerciseRepository ?? ExerciseRepositoryScope.maybeOf(context);

    final eligibleExercises = widget.excludeCardio
        ? _exercises
              .where((exercise) => exercise.type != ExerciseType.cardio)
              .toList(growable: false)
        : _exercises;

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

    final availableTypes = [
      for (final type in ExerciseType.values)
        if (!widget.excludeCardio || type != ExerciseType.cardio) type,
    ];

    final presentEquipment = <Equipment>{
      for (final exercise in eligibleExercises) ...exercise.equipment,
    };
    final availableEquipment = Equipment.values
        .where(presentEquipment.contains)
        .toList(growable: false);

    final presentMuscleGroups = <MuscleGroup>{
      for (final exercise in eligibleExercises) ...[
        ...exercise.primaryMuscleGroups,
        ...exercise.secondaryMuscleGroups,
      ],
    };
    final availableMuscleGroups = presentMuscleGroups.toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));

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
          if (_selectedType != null && exercise.type != _selectedType) {
            return false;
          }
          if (_selectedDifficulty != null &&
              exercise.difficulty != _selectedDifficulty) {
            return false;
          }
          if (_selectedEquipment != null &&
              !exercise.equipment.contains(_selectedEquipment)) {
            return false;
          }
          if (_selectedMuscleGroup != null &&
              !exercise.primaryMuscleGroups.contains(_selectedMuscleGroup) &&
              !exercise.secondaryMuscleGroups.contains(_selectedMuscleGroup)) {
            return false;
          }
          if (normalizedQuery.isEmpty) return true;
          final categoryName =
              categoryNamesById[exercise.categoryId]?.toLowerCase() ?? '';
          return exercise.name.toLowerCase().contains(normalizedQuery) ||
              categoryName.contains(normalizedQuery) ||
              exercise.primaryMuscles.any(
                (muscle) => muscle.toLowerCase().contains(normalizedQuery),
              ) ||
              exercise.secondaryMuscles.any(
                (muscle) => muscle.toLowerCase().contains(normalizedQuery),
              ) ||
              exercise.primaryMuscleGroups.any(
                (group) =>
                    group.displayName.toLowerCase().contains(normalizedQuery),
              ) ||
              exercise.secondaryMuscleGroups.any(
                (group) =>
                    group.displayName.toLowerCase().contains(normalizedQuery),
              ) ||
              exercise.equipment.any(
                (equipment) => exerciseEquipmentLabel(
                  equipment,
                ).toLowerCase().contains(normalizedQuery),
              ) ||
              exerciseDifficultyLabel(
                exercise.difficulty,
              ).toLowerCase().contains(normalizedQuery) ||
              _exerciseTypeLabel(
                exercise.type,
              ).toLowerCase().contains(normalizedQuery);
        })
        .toList(growable: false);

    final hasNonQueryFilters =
        _sourceFilter != _PickerSourceFilter.all ||
        _selectedCategoryId != null ||
        _advancedFilterCount > 0;
    final hasActiveFilters = normalizedQuery.isNotEmpty || hasNonQueryFilters;

    final showBlockingLoading =
        widget.isLoading || (_loadingCustom && eligibleExercises.isEmpty);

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
                  child: Text(widget.title, style: textTheme.titleLarge),
                ),
              ),
              IconButton(
                key: Key('${prefix}_picker_close'),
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
        if (_loadingCustom && !showBlockingLoading)
          LinearProgressIndicator(
            key: Key('${prefix}_picker_loading'),
            minHeight: 2,
          ),
        Expanded(
          child: showBlockingLoading
              ? Center(
                  key: Key('${prefix}_picker_loading'),
                  child: const AppLoadingIndicator(
                    message: 'Loading exercises…',
                    presentation: LoadingPresentation.section,
                  ),
                )
              : CustomScrollView(
                  key: Key('${prefix}_exercise_picker_scroll'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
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
                            if (_customLoadWarning != null) ...[
                              _CustomLoadWarningBanner(
                                key: Key('${prefix}_picker_custom_error'),
                                retryButtonKey: Key(
                                  '${prefix}_picker_retry_custom',
                                ),
                                message: _customLoadWarning!,
                                retrying: _loadingCustom,
                                onRetry:
                                    widget.onRetryCustomLoad != null ||
                                        widget.exerciseRepository != null
                                    ? _handleRetryCustomLoad
                                    : null,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                            ],
                            TextField(
                              key: Key('${prefix}_exercise_search'),
                              controller: _searchController,
                              textInputAction: TextInputAction.search,
                              onChanged: (value) =>
                                  setState(() => _query = value),
                              decoration: InputDecoration(
                                prefixIcon: const Icon(Icons.search),
                                labelText: 'Search exercises',
                                hintText: 'Name, muscle, equipment, or category',
                                suffixIcon: _query.isEmpty
                                    ? null
                                    : IconButton(
                                        key: Key(
                                          '${prefix}_exercise_search_clear',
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
                                    key: Key('${prefix}_picker_source_all'),
                                    label: const Text('All'),
                                    selected:
                                        _sourceFilter ==
                                        _PickerSourceFilter.all,
                                    onSelected: (_) => setState(
                                      () => _sourceFilter =
                                          _PickerSourceFilter.all,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  FilterChip(
                                    key: Key(
                                      '${prefix}_picker_source_built_in',
                                    ),
                                    label: const Text('Built-in'),
                                    selected:
                                        _sourceFilter ==
                                        _PickerSourceFilter.builtIn,
                                    onSelected: (_) => setState(
                                      () => _sourceFilter =
                                          _PickerSourceFilter.builtIn,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  FilterChip(
                                    key: Key('${prefix}_picker_source_custom'),
                                    label: const Text('Custom'),
                                    selected:
                                        _sourceFilter ==
                                        _PickerSourceFilter.custom,
                                    onSelected: (_) => setState(
                                      () => _sourceFilter =
                                          _PickerSourceFilter.custom,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  FilterChip(
                                    key: Key('${prefix}_picker_more_filters'),
                                    avatar: ExcludeSemantics(
                                      child: Icon(
                                        _showMoreFilters
                                            ? Icons.expand_less
                                            : Icons.tune,
                                        size: AppIconSizes.small,
                                      ),
                                    ),
                                    label: Text(
                                      _advancedFilterCount > 0
                                          ? 'Filters ($_advancedFilterCount)'
                                          : 'More filters',
                                    ),
                                    selected:
                                        _showMoreFilters ||
                                        _advancedFilterCount > 0,
                                    onSelected: (_) => setState(
                                      () => _showMoreFilters =
                                          !_showMoreFilters,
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
                                      key: Key(
                                        '${prefix}_picker_category_all',
                                      ),
                                      label: const Text('All categories'),
                                      selected: _selectedCategoryId == null,
                                      onSelected: (_) => setState(
                                        () => _selectedCategoryId = null,
                                      ),
                                    ),
                                    for (final category
                                        in availableCategories) ...[
                                      const SizedBox(width: AppSpacing.xs),
                                      FilterChip(
                                        key: Key(
                                          '${prefix}_picker_category_${category.id}',
                                        ),
                                        label: Text(category.displayName),
                                        selected:
                                            _selectedCategoryId == category.id,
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
                            if (_showMoreFilters) ...[
                              const SizedBox(height: AppSpacing.sm),
                              _AdvancedFilterSection(
                                key: Key('${prefix}_picker_advanced_filters'),
                                keyPrefix: prefix,
                                availableTypes: availableTypes,
                                selectedType: _selectedType,
                                onTypeChanged: (value) =>
                                    setState(() => _selectedType = value),
                                selectedDifficulty: _selectedDifficulty,
                                onDifficultyChanged: (value) =>
                                    setState(() => _selectedDifficulty = value),
                                availableEquipment: availableEquipment,
                                selectedEquipment: _selectedEquipment,
                                onEquipmentChanged: (value) =>
                                    setState(() => _selectedEquipment = value),
                                availableMuscleGroups: availableMuscleGroups,
                                selectedMuscleGroup: _selectedMuscleGroup,
                                onMuscleGroupChanged: (value) => setState(
                                  () => _selectedMuscleGroup = value,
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
                            key: Key('${prefix}_picker_empty_state'),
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
                                eligibleExercises.isEmpty
                                    ? 'No exercises are available right now.'
                                    : normalizedQuery.isNotEmpty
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
                                  key: Key('${prefix}_picker_clear_filters'),
                                  label:
                                      normalizedQuery.isNotEmpty &&
                                          !hasNonQueryFilters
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
                          color: colorScheme.outlineVariant.withValues(
                            alpha: 0.4,
                          ),
                        ),
                        itemBuilder: (context, index) {
                          final exercise = matches[index];
                          final itemKey =
                              '${exercise.source.name}:${exercise.id}';
                          final alreadyAdded = widget.selectedKeys.contains(
                            itemKey,
                          );
                          final categoryName =
                              categoryNamesById[exercise.categoryId];
                          final subtitleParts = <String>[
                            if (categoryName != null &&
                                categoryName.trim().isNotEmpty)
                              categoryName,
                            if (exercise.primaryMuscles.isNotEmpty)
                              exercise.primaryMuscles.join(', '),
                            if (exercise.type != ExerciseType.cardio &&
                                exercise.defaultRestSeconds != null)
                              '${formatRestDurationCompact(exercise.defaultRestSeconds!)} rest',
                          ];

                          return _PickerExerciseTile(
                            key: Key(
                              '${itemPrefix}_${exercise.source.name}_${exercise.id}',
                            ),
                            addedBadgeKey: Key(
                              '${itemPrefix}_added_${exercise.source.name}_${exercise.id}',
                            ),
                            detailsButtonKey: Key(
                              '${itemPrefix}_details_${exercise.source.name}_${exercise.id}',
                            ),
                            exercise: exercise,
                            subtitle: subtitleParts.join(' · '),
                            alreadyAdded: alreadyAdded,
                            onSelect: () => Navigator.pop(context, exercise),
                            onInspectDetails: effectiveRepository == null
                                ? null
                                : () => _openExerciseDetails(exercise),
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
                key: Key('${prefix}_picker_cancel'),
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
          key: Key('${prefix}_exercise_picker_sheet'),
          height: maxSheetHeight,
          child: pickerBody,
        ),
      );
    }

    final maxDialogHeight = (availableHeight * 0.85).clamp(260.0, 640.0);
    final maxDialogWidth = math.min(540.0, viewportSize.width - AppSpacing.xl);
    return Dialog(
      key: Key('${prefix}_exercise_picker_dialog'),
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

class _PickerExerciseTile extends StatelessWidget {
  const _PickerExerciseTile({
    required this.addedBadgeKey,
    required this.detailsButtonKey,
    required this.exercise,
    required this.subtitle,
    required this.alreadyAdded,
    required this.onSelect,
    this.onInspectDetails,
    super.key,
  });

  final Key addedBadgeKey;
  final Key detailsButtonKey;
  final Exercise exercise;
  final String subtitle;
  final bool alreadyAdded;
  final VoidCallback onSelect;
  final VoidCallback? onInspectDetails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isCustom = exercise.source == ExerciseSource.custom;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      title: Text(
        exercise.name,
        style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: isCustom
                        ? colorScheme.tertiaryContainer
                        : colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(AppRadii.compact),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs + 2,
                      vertical: 2,
                    ),
                    child: Text(
                      isCustom ? 'Custom' : 'Built-in',
                      style: textTheme.labelSmall?.copyWith(
                        color: isCustom
                            ? colorScheme.onTertiaryContainer
                            : colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (alreadyAdded)
                  DecoratedBox(
                    key: addedBadgeKey,
                    decoration: BoxDecoration(
                      color: colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(AppRadii.compact),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 2,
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
                  ),
              ],
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                subtitle,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
      trailing: onInspectDetails == null
          ? null
          : IconButton(
              key: detailsButtonKey,
              tooltip: 'Inspect details for ${exercise.name}',
              constraints: const BoxConstraints(
                minWidth: AppSizes.minimumTapTarget,
                minHeight: AppSizes.minimumTapTarget,
              ),
              onPressed: onInspectDetails,
              icon: const Icon(Icons.info_outline),
            ),
      onTap: onSelect,
    );
  }
}

class _AdvancedFilterSection extends StatelessWidget {
  const _AdvancedFilterSection({
    required this.keyPrefix,
    required this.availableTypes,
    required this.selectedType,
    required this.onTypeChanged,
    required this.selectedDifficulty,
    required this.onDifficultyChanged,
    required this.availableEquipment,
    required this.selectedEquipment,
    required this.onEquipmentChanged,
    required this.availableMuscleGroups,
    required this.selectedMuscleGroup,
    required this.onMuscleGroupChanged,
    super.key,
  });

  final String keyPrefix;
  final List<ExerciseType> availableTypes;
  final ExerciseType? selectedType;
  final ValueChanged<ExerciseType?> onTypeChanged;
  final ExerciseDifficulty? selectedDifficulty;
  final ValueChanged<ExerciseDifficulty?> onDifficultyChanged;
  final List<Equipment> availableEquipment;
  final Equipment? selectedEquipment;
  final ValueChanged<Equipment?> onEquipmentChanged;
  final List<MuscleGroup> availableMuscleGroups;
  final MuscleGroup? selectedMuscleGroup;
  final ValueChanged<MuscleGroup?> onMuscleGroupChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _FilterChipRow<ExerciseType>(
              label: 'Exercise type',
              allKey: Key('${keyPrefix}_picker_type_all'),
              allLabel: 'All types',
              items: availableTypes,
              selected: selectedType,
              itemKey: (type) => Key('${keyPrefix}_picker_type_${type.name}'),
              itemLabel: _exerciseTypeLabel,
              onChanged: onTypeChanged,
              textTheme: textTheme,
              colorScheme: colorScheme,
            ),
            const SizedBox(height: AppSpacing.xs),
            _FilterChipRow<ExerciseDifficulty>(
              label: 'Difficulty',
              allKey: Key('${keyPrefix}_picker_difficulty_all'),
              allLabel: 'All levels',
              items: ExerciseDifficulty.values,
              selected: selectedDifficulty,
              itemKey: (difficulty) =>
                  Key('${keyPrefix}_picker_difficulty_${difficulty.name}'),
              itemLabel: exerciseDifficultyLabel,
              onChanged: onDifficultyChanged,
              textTheme: textTheme,
              colorScheme: colorScheme,
            ),
            if (availableEquipment.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              _FilterChipRow<Equipment>(
                label: 'Equipment',
                allKey: Key('${keyPrefix}_picker_equipment_all'),
                allLabel: 'Any equipment',
                items: availableEquipment,
                selected: selectedEquipment,
                itemKey: (equipment) =>
                    Key('${keyPrefix}_picker_equipment_${equipment.name}'),
                itemLabel: exerciseEquipmentLabel,
                onChanged: onEquipmentChanged,
                textTheme: textTheme,
                colorScheme: colorScheme,
              ),
            ],
            if (availableMuscleGroups.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              _FilterChipRow<MuscleGroup>(
                label: 'Muscle group',
                allKey: Key('${keyPrefix}_picker_muscle_all'),
                allLabel: 'All muscles',
                items: availableMuscleGroups,
                selected: selectedMuscleGroup,
                itemKey: (group) =>
                    Key('${keyPrefix}_picker_muscle_${group.id}'),
                itemLabel: (group) => group.displayName,
                onChanged: onMuscleGroupChanged,
                textTheme: textTheme,
                colorScheme: colorScheme,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FilterChipRow<T> extends StatelessWidget {
  const _FilterChipRow({
    required this.label,
    required this.allKey,
    required this.allLabel,
    required this.items,
    required this.selected,
    required this.itemKey,
    required this.itemLabel,
    required this.onChanged,
    required this.textTheme,
    required this.colorScheme,
  });

  final String label;
  final Key allKey;
  final String allLabel;
  final List<T> items;
  final T? selected;
  final Key Function(T) itemKey;
  final String Function(T) itemLabel;
  final ValueChanged<T?> onChanged;
  final TextTheme textTheme;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: textTheme.labelMedium?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: AppSpacing.xs),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FilterChip(
              key: allKey,
              label: Text(allLabel),
              selected: selected == null,
              onSelected: (_) => onChanged(null),
            ),
            for (final item in items) ...[
              const SizedBox(width: AppSpacing.xs),
              FilterChip(
                key: itemKey(item),
                label: Text(itemLabel(item)),
                selected: selected == item,
                onSelected: (isSelected) => onChanged(isSelected ? item : null),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

class _CustomLoadWarningBanner extends StatelessWidget {
  const _CustomLoadWarningBanner({
    required this.retryButtonKey,
    required this.message,
    required this.retrying,
    this.onRetry,
    super.key,
  });

  final Key retryButtonKey;
  final String message;
  final bool retrying;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.secondaryContainer.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.cloud_off_outlined,
                      size: AppIconSizes.standard,
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      message,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              if (onRetry != null)
                TextButton(
                  key: retryButtonKey,
                  onPressed: retrying ? null : onRetry,
                  child: Text(retrying ? 'Retrying…' : 'Retry'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _exerciseTypeLabel(ExerciseType type) => switch (type) {
  ExerciseType.strength => 'Strength',
  ExerciseType.bodyweight => 'Bodyweight',
  ExerciseType.cardio => 'Cardio',
};
