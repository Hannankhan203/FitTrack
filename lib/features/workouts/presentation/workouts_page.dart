import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_typography.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_switcher.dart';
import '../../cardio/presentation/cardio_repository_scope.dart';
import '../../home/presentation/home_dashboard_repository_scope.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import '../domain/muscle_group.dart';
import '../domain/workout_repositories.dart';
import '../domain/workout_models.dart';
import 'exercise_filter_controls.dart';
import 'exercise_library_filter.dart';
import 'exercise_form_page.dart';
import 'exercise_repository_scope.dart';
import 'workout_repository_scope.dart';
import 'workout_templates_page.dart';
import 'workout_logging_page.dart';

/// Offline-first browser for the app's bundled exercise catalog.
class WorkoutsPage extends StatefulWidget {
  const WorkoutsPage({
    this.visible = true,
    this.refreshVersion = 0,
    this.onExerciseSelected,
    super.key,
  });

  /// Controls whether nested ambient animations are allowed to tick.
  final bool visible;

  /// Opens the selected exercise in the details route and returns `true` when
  /// the exercise was edited or deleted.
  final Future<bool?> Function(Exercise)? onExerciseSelected;
  final int refreshVersion;

  @override
  State<WorkoutsPage> createState() => _WorkoutsPageState();
}

class _WorkoutsPageState extends State<WorkoutsPage> {
  static const _sections = <SectionSwitcherItem>[
    SectionSwitcherItem(value: 0, label: 'Library'),
    SectionSwitcherItem(value: 1, label: 'Log Workout'),
    SectionSwitcherItem(value: 2, label: 'Templates'),
  ];

  final _searchController = TextEditingController();
  final _loggingPageKey = GlobalKey<WorkoutLoggingPageState>();
  ExerciseRepository? _repository;
  List<Exercise> _exercises = const [];
  List<Exercise> _customExercises = const [];
  int _catalogVersion = 0;
  int _customVersion = 0;
  int _cachedCatalogVersion = -1;
  int _cachedCustomVersion = -1;
  List<Exercise>? _cachedBuiltInExercises;
  List<Exercise>? _cachedCustomExercises;
  ExerciseFilterCriteria? _cachedCriteria;
  List<Exercise> _cachedVisibleExercises = const [];
  List<ExerciseCategory> _categories = const [];
  ExerciseFilterCriteria _criteria = const ExerciseFilterCriteria();
  bool _showAdvancedFilters = false;
  String? _error;
  String? _customError;
  bool _customLoading = false;
  bool _loading = true;
  bool _started = false;
  int _selectedSection = 0;
  int _customRequest = 0;
  final List<bool> _scrolledUnder = [false, false, false];
  bool _loggingVisited = false;
  bool _templatesVisited = false;
  bool _libraryNeedsRefresh = false;
  bool _loggingNeedsRefresh = false;
  bool _templatesNeedsRefresh = false;
  int _loggingRefreshVersion = 0;
  int _templatesRefreshVersion = 0;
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

  void _markOtherSectionsStale({required int except}) {
    if (except != 0) _libraryNeedsRefresh = true;
    if (except != 1 && _loggingVisited) _loggingNeedsRefresh = true;
    if (except != 2 && _templatesVisited) _templatesNeedsRefresh = true;
  }

  @override
  void didUpdateWidget(covariant WorkoutsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion) {
      _markOtherSectionsStale(except: _selectedSection);
      switch (_selectedSection) {
        case 0:
          _libraryNeedsRefresh = false;
          _loadCustomExercises();
        case 1:
          _loggingNeedsRefresh = false;
          setState(() => _loggingRefreshVersion++);
        case 2:
          _templatesNeedsRefresh = false;
          setState(() => _templatesRefreshVersion++);
      }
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
          _catalogVersion++;
          _loading = false;
        });
      } else {
        final categoryIds = categories.map((category) => category.id).toSet();
        if (exercises.any(
          (exercise) => !categoryIds.contains(exercise.categoryId),
        )) {
          throw const FormatException('Invalid catalog category reference.');
        }
        setState(() {
          _categories = categories;
          _exercises = exercises;
          _catalogVersion++;
          _loading = false;
        });
      }
    } catch (_) {
      setState(() {
        _loading = false;
        _error = 'We could not load the exercise library. Please retry.';
      });
    }
    _loadCustomExercises();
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
          _customVersion++;
          _customLoading = false;
        });
      case ExerciseRepositoryFailure<List<Exercise>>(:final kind):
        setState(() {
          if (kind == ExerciseRepositoryFailureKind.unauthenticated ||
              kind == ExerciseRepositoryFailureKind.permissionDenied ||
              kind == ExerciseRepositoryFailureKind.ownershipMismatch) {
            _customExercises = const [];
            _customVersion++;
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
            ExerciseRepositoryFailureKind.unexpected => 'Custom exercises are temporarily unavailable. Built-in exercises remain available offline.',
          };
        });
    }
  }

  Future<void> _openCreateForm() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            ExerciseFormPage(initialCategoryId: _criteria.categoryId),
      ),
    );
    if (!mounted || saved != true) return;
    _markOtherSectionsStale(except: 0);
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
    final changed = await callback(exercise);
    if (!mounted ||
        exercise.source != ExerciseSource.custom ||
        changed != true) {
      return;
    }
    _markOtherSectionsStale(except: 0);
    await _loadCustomExercises();
  }

  int _optionsCatalogVersion = -1;
  int _optionsCustomVersion = -1;
  List<Equipment> _cachedAvailableEquipment = const [];
  List<MuscleGroup> _cachedAvailableMuscleGroups = const [];

  void _ensureFilterOptionsCached() {
    if (_optionsCatalogVersion == _catalogVersion &&
        _optionsCustomVersion == _customVersion) {
      return;
    }
    final all = _allLibraryExercises;
    _cachedAvailableEquipment = availableExerciseEquipment(all);
    _cachedAvailableMuscleGroups = availableExerciseMuscleGroups(all);
    _optionsCatalogVersion = _catalogVersion;
    _optionsCustomVersion = _customVersion;
  }

  List<Equipment> get _availableEquipment {
    _ensureFilterOptionsCached();
    return _cachedAvailableEquipment;
  }

  List<MuscleGroup> get _availableMuscleGroups {
    _ensureFilterOptionsCached();
    return _cachedAvailableMuscleGroups;
  }

  void _resetAllLibraryFilters() {
    _searchController.clear();
    setState(() {
      _criteria = _criteria.cleared();
    });
  }

  List<Exercise> get _allLibraryExercises => [..._exercises, ..._customExercises];

  Map<String, String> get _categoryNamesById => {
    for (final category in _categories) category.id: category.displayName,
  };

  List<Exercise> get _visibleExercises {
    final query = _searchController.text;
    final effectiveCriteria = _criteria.query == query
        ? _criteria
        : _criteria.copyWith(query: query);
    if (_cachedCatalogVersion == _catalogVersion &&
        _cachedCustomVersion == _customVersion &&
        identical(_cachedBuiltInExercises, _exercises) &&
        identical(_cachedCustomExercises, _customExercises) &&
        _cachedCriteria == effectiveCriteria) {
      return _cachedVisibleExercises;
    }
    final filtered = filterExercises(
      exercises: _allLibraryExercises,
      criteria: effectiveCriteria,
      categoryNamesById: _categoryNamesById,
    );
    _cachedCatalogVersion = _catalogVersion;
    _cachedCustomVersion = _customVersion;
    _cachedBuiltInExercises = _exercises;
    _cachedCustomExercises = _customExercises;
    _cachedCriteria = effectiveCriteria;
    _cachedVisibleExercises = filtered;
    return filtered;
  }

  ExerciseCategory? _category(String categoryId) {
    for (final category in _categories) {
      if (category.id == categoryId) return category;
    }
    return null;
  }

  String _categoryName(String categoryId) =>
      _category(categoryId)?.displayName ?? 'Exercise';

  void _selectSection(int value, {WorkoutTemplate? template}) {
    final loggingState = _loggingPageKey.currentState;
    final leavingTemplateMode =
        _selectedSection == 1 &&
        _templateForLogging != null &&
        (value != 1 || !_sameTemplateContent(_templateForLogging, template));
    if (leavingTemplateMode && loggingState != null) {
      if (loggingState.isSavingTemplate) return;
      if (loggingState.hasUnsavedTemplateDraft) {
        _confirmAndSelectSection(
          value,
          template: template,
          loggingState: loggingState,
        );
        return;
      }
    }
    _applySelectSection(value, template: template);
  }

  Future<void> _confirmAndSelectSection(
    int value, {
    WorkoutTemplate? template,
    required WorkoutLoggingPageState loggingState,
  }) async {
    final discard = await loggingState.confirmDiscardTemplateDraft();
    if (!discard || !mounted || loggingState.isSavingTemplate) return;
    _applySelectSection(value, template: template);
  }

  void _applySelectSection(int value, {WorkoutTemplate? template}) {
    final returningToLibrary = value == 0 && _selectedSection != 0;
    final returningToLogging =
        value == 1 && _selectedSection != 1 && _loggingVisited;
    final returningToTemplates =
        value == 2 && _selectedSection != 2 && _templatesVisited;
    setState(() {
      if (value == 1) {
        _loggingVisited = true;
        _templateForLogging = template;
        if (returningToLogging && _loggingNeedsRefresh) {
          _loggingNeedsRefresh = false;
          _loggingRefreshVersion++;
        }
      } else {
        _templateForLogging = null;
        if (value == 2) {
          _templatesVisited = true;
          if (returningToTemplates && _templatesNeedsRefresh) {
            _templatesNeedsRefresh = false;
            _templatesRefreshVersion++;
          }
        }
      }
      _selectedSection = value;
    });
    if (returningToLibrary && _libraryNeedsRefresh) {
      _libraryNeedsRefresh = false;
      _loadCustomExercises();
    }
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

  double _sectionHorizontalPadding(double viewportWidth) =>
      viewportWidth < 600 ? AppSpacing.md : AppSpacing.lg;

  bool _shouldPinSwitcher(BuildContext context, BoxConstraints constraints) {
    final horizontalPadding = _sectionHorizontalPadding(constraints.maxWidth);
    final availableWidth = math.min(
      math.max(0.0, constraints.maxWidth - horizontalPadding * 2),
      AppSizes.pageContentWide,
    );
    final isCompactViewport = availableWidth < 540;
    final trackMaxWidth = isCompactViewport
        ? availableWidth
        : math.min(availableWidth, 460.0);
    final horizontalChrome = AppSpacing.xs * (_sections.length + 1) + 2;
    final innerAvailableWidth = trackMaxWidth - horizontalChrome;

    final theme = Theme.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final fallbackTextTheme = AppTypography.textTheme(theme.brightness);
    final selectedStyle =
        (theme.textTheme.labelLarge ?? fallbackTextTheme.labelLarge!).copyWith(
          fontWeight: FontWeight.w700,
        );
    var totalLabelWidth = 0.0;
    for (final item in _sections) {
      final painter = TextPainter(
        text: TextSpan(text: item.label, style: selectedStyle),
        textDirection: textDirection,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      totalLabelWidth += painter.width.ceilToDouble();
      painter.dispose();
    }
    const minHorizontalPaddingPerSide = 7.0;
    final minRequiredSingleRowWidth =
        totalLabelWidth + _sections.length * minHorizontalPaddingPerSide * 2;
    if (minRequiredSingleRowWidth > innerAvailableWidth) return false;

    const pinnedHeaderHeight =
        AppSpacing.md + AppSizes.minimumTapTarget + 2 + AppSpacing.sm;
    const minComfortableBodyHeight = pinnedHeaderHeight * 4.5;
    if (constraints.hasBoundedHeight &&
        constraints.maxHeight < minComfortableBodyHeight) {
      return false;
    }
    return true;
  }

  bool _handleScrollNotification(int sectionIndex, Notification notification) {
    final ScrollMetrics metrics;
    final int depth;
    if (notification is ScrollNotification) {
      metrics = notification.metrics;
      depth = notification.depth;
    } else if (notification is ScrollMetricsNotification) {
      metrics = notification.metrics;
      depth = notification.depth;
    } else {
      return false;
    }
    if (depth != 0 || metrics.axis != Axis.vertical) return false;
    final next = metrics.pixels > 0.5;
    if (_scrolledUnder[sectionIndex] == next) return false;
    _scrolledUnder[sectionIndex] = next;
    if (sectionIndex == _selectedSection && mounted) {
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      } else {
        setState(() {});
      }
    }
    return false;
  }

  Widget _wrapSection(int index, Widget child) =>
      NotificationListener<Notification>(
        onNotification: (notification) =>
            _handleScrollNotification(index, notification),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visibleExercises = _visibleExercises;
    final repositories = WorkoutRepositoryScope.maybeOf(context);
    final sessions = repositories?.sessions;
    final showDivider = _scrolledUnder[_selectedSection];
    final dividerColor = theme.colorScheme.outlineVariant.withValues(
      alpha: 0.7,
    );
    final switcher = SectionSwitcher(
      key: const Key('workout_section_switcher'),
      items: _sections,
      selectedValue: _selectedSection,
      onSelected: (value) => _selectSection(value),
    );
    return Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final pinSwitcher = _shouldPinSwitcher(context, constraints);
          final sectionHorizontalPadding = _sectionHorizontalPadding(
            constraints.maxWidth,
          );
          return Column(
            children: [
              pinSwitcher
                  ? Stack(
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            sectionHorizontalPadding,
                            AppSpacing.md,
                            sectionHorizontalPadding,
                            AppSpacing.sm,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: AppSizes.pageContentWide,
                              ),
                              child: SizedBox(
                                width: double.infinity,
                                child: switcher,
                              ),
                            ),
                          ),
                        ),
                        if (showDivider)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: IgnorePointer(
                              child: ExcludeSemantics(
                                child: Divider(
                                  key: const Key(
                                    'workout_section_switcher_divider',
                                  ),
                                  height: 1,
                                  thickness: 1,
                                  color: dividerColor,
                                ),
                              ),
                            ),
                          ),
                      ],
                    )
                  : const SizedBox.shrink(),
              Expanded(
                child: IndexedStack(
                  index: _selectedSection,
                  children: [
                    TickerMode(
                      enabled: _selectedSection == 0,
                      child: _wrapSection(
                        0,
                        _buildLibraryView(
                          theme,
                          visibleExercises,
                          horizontalPadding: sectionHorizontalPadding,
                          sectionSwitcher: !pinSwitcher && _selectedSection == 0
                              ? switcher
                              : null,
                        ),
                      ),
                    ),
                    TickerMode(
                      enabled: _selectedSection == 1,
                      child: _wrapSection(
                        1,
                        _loggingVisited
                            ? WorkoutLoggingPage(
                                key: _loggingPageKey,
                                visible:
                                    widget.visible && _selectedSection == 1,
                                refreshVersion: _loggingRefreshVersion,
                                template: _templateForLogging,
                                exercises: _repository!,
                                sessions: sessions,
                                sets: repositories?.sets,
                                history: sessions is WorkoutHistoryRepository
                                    ? sessions as WorkoutHistoryRepository
                                    : null,
                                cardio: CardioRepositoryScope.maybeOf(context),
                                dashboard: HomeDashboardRepositoryScope.maybeOf(
                                  context,
                                ),
                                sectionSwitcher:
                                    !pinSwitcher && _selectedSection == 1
                                    ? switcher
                                    : null,
                                onTemplatesPressed: () => _selectSection(2),
                                onExitTemplateMode: () => _selectSection(1),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                    TickerMode(
                      enabled: _selectedSection == 2,
                      child: _wrapSection(
                        2,
                        _templatesVisited
                            ? WorkoutTemplatesPage(
                                visible:
                                    widget.visible && _selectedSection == 2,
                                refreshVersion: _templatesRefreshVersion,
                                sectionSwitcher:
                                    !pinSwitcher && _selectedSection == 2
                                    ? switcher
                                    : null,
                                onLibraryPressed: () => _selectSection(0),
                                onLogPressed: () => _selectSection(1),
                                onLogTemplate: (template) =>
                                    _selectSection(1, template: template),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLibraryHeaderWithMotion(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final brand =
        theme.extension<AppBrandColors>() ??
        (isDark ? AppBrandColors.dark : AppBrandColors.light);
    final isVisible = widget.visible && _selectedSection == 0;
    final gradientColors = isDark
        ? [
            AppColors.midnightNavy.withValues(alpha: 0.68),
            AppColors.darkSurfaceElevated.withValues(alpha: 0.45),
            brand.electricLime.withValues(alpha: 0.14),
          ]
        : [
            AppColors.lightSurfaceRaised.withValues(alpha: 0.68),
            AppColors.dataBlue.withValues(alpha: 0.20),
            AppColors.midnightNavy.withValues(alpha: 0.12),
          ];

    return AmbientMotionHost(
      key: const Key('exercise_library_motion_host'),
      visible: isVisible,
      duration: FitTrackMotion.ambientDrift,
      isolateRepaint: false,
      child: FitTrackAmbientBackdrop(
        key: const Key('exercise_library_header_motion_backdrop'),
        primaryStyle: FitTrackAmbientStyle.animatedGradient,
        secondaryStyle: FitTrackAmbientStyle.flowingLines,
        gradientColors: gradientColors,
        accentColor: isDark ? brand.electricLime : AppColors.midnightNavy,
        secondaryAccentColor: isDark
            ? AppColors.darkDataBlue
            : brand.electricLime,
        intensity: isDark ? 0.62 : 0.58,
        opacity: isDark ? 0.15 : 0.12,
        visible: isVisible,
        child: _ExerciseLibraryHeader(
          key: const Key('exercise_library_heading'),
          title: 'Exercise Library',
          subtitle: 'Browse by category or search name, muscle, or equipment.',
          metadata:
              '${_exercises.length} built-in offline · ${_customExercises.length} custom',
          actionLabel: 'Add exercise',
          onActionPressed: _openCreateForm,
        ),
      ),
    );
  }

  Widget _buildLibraryView(
    ThemeData theme,
    List<Exercise> visibleExercises, {
    required double horizontalPadding,
    Widget? sectionSwitcher,
  }) {
    final colors = theme.colorScheme;
    return CustomScrollView(
      key: const Key('exercise_library_scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            sectionSwitcher == null ? AppSpacing.sm : AppSpacing.md,
            horizontalPadding,
            AppSpacing.xs,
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
                    if (sectionSwitcher != null) ...[
                      sectionSwitcher,
                      const SizedBox(height: AppSpacing.md),
                    ],
                    _buildLibraryHeaderWithMotion(theme),
                    SizedBox(
                      height: AppSpacing.sm,
                      child: _customLoading && _customError == null
                          ? Center(
                              child: Semantics(
                                label: 'Loading custom exercises',
                                liveRegion: true,
                                child: const LinearProgressIndicator(
                                  minHeight: 2,
                                ),
                              ),
                            )
                          : null,
                    ),
                    TextField(
                      key: const Key('exercise_search_field'),
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onChanged: (value) => setState(
                        () => _criteria = _criteria.copyWith(query: value),
                      ),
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
                                  setState(
                                    () => _criteria = _criteria.copyWith(
                                      query: '',
                                    ),
                                  );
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
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  AppSpacing.xs,
                  horizontalPadding,
                  0,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.pageContentWide,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: _CategoryFilterBar(
                        key: const Key('exercise_category_filters'),
                        categories: _categories,
                        selectedCategoryId: _criteria.categoryId,
                        useWrap: useWrap,
                        onSelected: (categoryId) => setState(
                          () => _criteria = categoryId == null
                              ? _criteria.copyWith(clearCategoryId: true)
                              : _criteria.copyWith(categoryId: categoryId),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            AppSpacing.xs,
            horizontalPadding,
            AppSpacing.xs,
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
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${visibleExercises.length} ${visibleExercises.length == 1 ? 'exercise' : 'exercises'}',
                          key: const Key('exercise_library_result_count'),
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        FilterChip(
                          key: const Key('exercise_library_more_filters'),
                          avatar: ExcludeSemantics(
                            child: Icon(
                              _showAdvancedFilters
                                  ? Icons.expand_less
                                  : Icons.tune,
                              size: AppIconSizes.small,
                            ),
                          ),
                          label: Text(
                            _criteria.panelFilterCount > 0
                                ? 'Filters (${_criteria.panelFilterCount})'
                                : 'Filters',
                          ),
                          selected:
                              _showAdvancedFilters ||
                              _criteria.panelFilterCount > 0,
                          onSelected: (_) => setState(
                            () => _showAdvancedFilters = !_showAdvancedFilters,
                          ),
                        ),
                      ],
                    ),
                    if (_showAdvancedFilters) ...[
                      const SizedBox(height: AppSpacing.sm),
                      ExerciseAdvancedFilterPanel(
                        key: const Key('exercise_library_advanced_filters'),
                        keyPrefix: 'exercise_filter',
                        showSourceFilter: true,
                        selectedSource: _criteria.source,
                        onSourceChanged: (value) => setState(
                          () => _criteria = _criteria.copyWith(source: value),
                        ),
                        availableTypes: availableExerciseTypes(),
                        selectedType: _criteria.type,
                        onTypeChanged: (value) => setState(
                          () => _criteria = value == null
                              ? _criteria.copyWith(clearType: true)
                              : _criteria.copyWith(type: value),
                        ),
                        selectedDifficulty: _criteria.difficulty,
                        onDifficultyChanged: (value) => setState(
                          () => _criteria = value == null
                              ? _criteria.copyWith(clearDifficulty: true)
                              : _criteria.copyWith(difficulty: value),
                        ),
                        availableEquipment: _availableEquipment,
                        selectedEquipment: _criteria.equipment,
                        onEquipmentChanged: (value) => setState(
                          () => _criteria = value == null
                              ? _criteria.copyWith(clearEquipment: true)
                              : _criteria.copyWith(equipment: value),
                        ),
                        availableMuscleGroups: _availableMuscleGroups,
                        selectedMuscleGroup: _criteria.muscleGroup,
                        onMuscleGroupChanged: (value) => setState(
                          () => _criteria = value == null
                              ? _criteria.copyWith(clearMuscleGroup: true)
                              : _criteria.copyWith(muscleGroup: value),
                        ),
                      ),
                    ],
                    if (_criteria.hasNonQueryFilters) ...[
                      const SizedBox(height: AppSpacing.xs),
                      ExerciseActiveFiltersBar(
                        keyPrefix: 'exercise_library',
                        criteria: _criteria,
                        categoryName: _criteria.categoryId == null
                            ? null
                            : _categoryName(_criteria.categoryId!),
                        onClearCategory: () => setState(
                          () => _criteria = _criteria.copyWith(
                            clearCategoryId: true,
                          ),
                        ),
                        onClearSource: () => setState(
                          () => _criteria = _criteria.copyWith(
                            source: ExerciseSourceFilter.all,
                          ),
                        ),
                        onClearType: () => setState(
                          () => _criteria = _criteria.copyWith(clearType: true),
                        ),
                        onClearDifficulty: () => setState(
                          () => _criteria = _criteria.copyWith(
                            clearDifficulty: true,
                          ),
                        ),
                        onClearEquipment: () => setState(
                          () => _criteria = _criteria.copyWith(
                            clearEquipment: true,
                          ),
                        ),
                        onClearMuscleGroup: () => setState(
                          () => _criteria = _criteria.copyWith(
                            clearMuscleGroup: true,
                          ),
                        ),
                        onResetAll: _resetAllLibraryFilters,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_customError case final error?)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              0,
              horizontalPadding,
              AppSpacing.xs,
            ),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.pageContentWide,
                  ),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.errorContainer,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xs,
                        ),
                        child: LayoutBuilder(
                          builder: (context, bannerConstraints) {
                            final stackRetry =
                                MediaQuery.textScalerOf(context).scale(14) >
                                    18 &&
                                bannerConstraints.maxWidth < 420;
                            final iconAndText = Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    Icons.cloud_off_outlined,
                                    size: AppIconSizes.small,
                                    color: colors.onErrorContainer,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    error,
                                    key: const Key(
                                      'custom_exercise_load_error',
                                    ),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            );
                            final retryButton = TextButton.icon(
                              key: const Key('custom_exercise_retry'),
                              style: TextButton.styleFrom(
                                foregroundColor: colors.onErrorContainer,
                                minimumSize: const Size(
                                  AppSizes.minimumTapTarget,
                                  AppSizes.minimumTapTarget,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                ),
                                tapTargetSize: MaterialTapTargetSize.padded,
                              ),
                              onPressed: _customLoading
                                  ? null
                                  : _loadCustomExercises,
                              icon: const ExcludeSemantics(
                                child: Icon(
                                  Icons.refresh,
                                  size: AppIconSizes.small,
                                ),
                              ),
                              label: const Text('Retry'),
                            );
                            if (stackRetry) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  iconAndText,
                                  Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: retryButton,
                                  ),
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(child: iconAndText),
                                const SizedBox(width: AppSpacing.xs),
                                retryButton,
                              ],
                            );
                          },
                        ),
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
            child: _LibraryLoading(horizontalPadding: horizontalPadding),
          )
        else if (_error != null && _customExercises.isEmpty)
          SliverToBoxAdapter(
            child: Center(
              child: _LibraryMessage(
                key: const Key('exercise_catalog_error'),
                icon: Icons.cloud_off_outlined,
                title: _error!,
                actionLabel: 'Retry',
                onPressed: _loadCatalog,
                isError: true,
              ),
            ),
          )
        else if (_exercises.isEmpty && _customExercises.isEmpty)
          _customLoading
              ? SliverFillRemaining(
                  hasScrollBody: false,
                  child: _LibraryLoading(horizontalPadding: horizontalPadding),
                )
              : const SliverToBoxAdapter(
                  child: _LibraryMessage(
                    icon: Icons.fitness_center_outlined,
                    title: 'No exercises are available yet.',
                  ),
                )
        else ...[
          if (_error != null)
            SliverToBoxAdapter(
              child: Center(
                child: _LibraryMessage(
                  key: const Key('exercise_catalog_error'),
                  icon: Icons.cloud_off_outlined,
                  title: _error!,
                  actionLabel: 'Retry',
                  onPressed: _loadCatalog,
                  isError: true,
                ),
              ),
            ),
          if (visibleExercises.isEmpty)
            SliverToBoxAdapter(
              child: _LibraryMessage(
                key: const Key('exercise_library_empty_state'),
                icon: Icons.search_off_outlined,
                title: _emptyResultMessage(),
                actionLabel: 'Show all exercises',
                onPressed: _resetAllLibraryFilters,
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                AppSpacing.xs,
                horizontalPadding,
                AppSpacing.lg,
              ),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final exercise = visibleExercises[index];
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSizes.pageContentWide,
                      ),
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
      ],
    );
  }

  String _emptyResultMessage() {
    final trimmedQuery = _searchController.text.trim();
    final category = _criteria.categoryId == null
        ? null
        : _categoryName(_criteria.categoryId!);
    final hasPanelFilters = _criteria.panelFilterCount > 0;
    if (trimmedQuery.isEmpty) {
      if (category != null && !hasPanelFilters) {
        return 'No exercises are listed in $category yet.';
      }
      return 'No exercises match the selected filters.';
    }
    if (hasPanelFilters) {
      return 'No exercises match “$trimmedQuery” with the active filters. Try clearing a filter.';
    }
    return category == null
        ? 'No exercises match “$trimmedQuery”. Try another search.'
        : 'No exercises match “$trimmedQuery” in $category. Try another search or choose All.';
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
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed)) {
              return colors.primary.withValues(alpha: 0.14);
            }
            if (states.contains(WidgetState.focused)) {
              return colors.primary.withValues(alpha: 0.16);
            }
            if (states.contains(WidgetState.hovered)) {
              return colors.primary.withValues(alpha: 0.08);
            }
            return null;
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 12,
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
                      const SizedBox(height: AppSpacing.xs),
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
                Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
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
        border: Border.all(color: colors.tertiary.withValues(alpha: 0.25)),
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
    this.isError = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? actionLabel;
  final VoidCallback? onPressed;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final containerColor = isError
        ? colors.errorContainer
        : colors.primaryContainer;
    final foregroundColor = isError
        ? colors.onErrorContainer
        : colors.onPrimaryContainer;
    final content = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppSizes.pageContentCompact,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: containerColor,
                    borderRadius: BorderRadius.circular(AppRadii.button),
                  ),
                  child: Icon(
                    icon,
                    size: AppIconSizes.feature,
                    color: foregroundColor,
                  ),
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
    if (!isError) return content;
    return Semantics(container: true, liveRegion: true, child: content);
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

  bool _canFitInline(BuildContext context, ThemeData theme, double maxWidth) {
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final fallbackTextTheme = AppTypography.textTheme(theme.brightness);
    final titleStyle =
        theme.textTheme.headlineSmall ?? fallbackTextTheme.headlineSmall!;
    final buttonStyle =
        theme.textTheme.labelLarge ?? fallbackTextTheme.labelLarge!;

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
      buttonLabelPainter.width.ceilToDouble() +
          AppIconSizes.small +
          AppSpacing.sm +
          24,
      AppSizes.minimumTapTarget,
    );
    buttonLabelPainter.dispose();

    return fullTitleWidth + AppSpacing.sm + estimatedButtonWidth <= maxWidth;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleWidget = Semantics(
      container: true,
      header: true,
      label: title,
      child: ExcludeSemantics(
        child: Text(title, style: theme.textTheme.headlineSmall),
      ),
    );
    final actionButton = FilledButton.icon(
      key: const Key('add_custom_exercise'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(AppSizes.minimumTapTarget, 36),
        padding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: AppSpacing.xs,
        ),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: onActionPressed,
      icon: const ExcludeSemantics(
        child: Icon(Icons.add, size: AppIconSizes.small),
      ),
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
                  const SizedBox(width: AppSpacing.sm),
                  actionButton,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                titleWidget,
                const SizedBox(height: AppSpacing.xs),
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
        onSelected: (selected) =>
            widget.onSelected(selected ? category.id : null),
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
            child: Row(spacing: AppSpacing.sm, children: chips),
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
  const _LibraryLoading({this.horizontalPadding = AppSpacing.lg});

  final double horizontalPadding;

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
            constraints: const BoxConstraints(
              maxWidth: AppSizes.pageContentWide,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: AppSpacing.md,
              ),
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
