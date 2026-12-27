import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/section_switcher.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../domain/custom_food_repository.dart';
import '../domain/food_item.dart';
import '../domain/food_repository.dart';
import '../domain/food_source_view.dart';
import '../domain/meal_entry.dart';
import '../domain/meal_repository.dart';
import '../domain/nutrition_goals_repository.dart';
import 'daily_nutrition_dashboard_page.dart';
import 'custom_food_form_page.dart';
import 'daily_meals_page.dart';
import 'food_detail_page.dart';
import 'food_repository_scope.dart';

class NutritionPage extends StatefulWidget {
  const NutritionPage({
    super.key,
    this.refreshVersion = 0,
    this.repository,
    this.mealRepository,
    this.nutritionGoalsRepository,
    this.visible = true,
    this.clock,
  });
  final int refreshVersion;
  final FoodRepository? repository;
  final MealRepository? mealRepository;
  final NutritionGoalsRepository? nutritionGoalsRepository;
  final bool visible;
  final DateTime Function()? clock;
  @override
  State<NutritionPage> createState() => _NutritionPageState();
}

class _NutritionPageState extends State<NutritionPage>
    with WidgetsBindingObserver {
  static const _sections = <SectionSwitcherItem>[
    SectionSwitcherItem(
      value: 0,
      label: 'Overview',
      key: Key('nutrition_section_overview'),
    ),
    SectionSwitcherItem(
      value: 1,
      label: 'Foods',
      key: Key('nutrition_section_foods'),
    ),
    SectionSwitcherItem(
      value: 2,
      label: 'Meals',
      key: Key('nutrition_section_meals'),
    ),
  ];

  int _section = 0;
  int _childRefreshVersion = 0;
  final List<bool> _scrolledUnder = [false, false, false];
  late DateTime _lastKnownToday = _today();
  late DateTime _selectedDate = _lastKnownToday;

  DateTime _today() => stepsCalendarDate((widget.clock ?? DateTime.now)());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      if (_syncCurrentDate()) {
        setState(() {});
      }
    }
  }

  bool _syncCurrentDate() {
    final currentToday = _today();
    if (!currentToday.isAfter(_lastKnownToday)) return false;
    final wasViewingPreviousToday = _selectedDate == _lastKnownToday;
    _lastKnownToday = currentToday;
    if (wasViewingPreviousToday) {
      _selectedDate = currentToday;
      return true;
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant NutritionPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final refreshChanged = oldWidget.refreshVersion != widget.refreshVersion;
    final becameVisible = !oldWidget.visible && widget.visible;
    if (refreshChanged || becameVisible) {
      _syncCurrentDate();
    }
    if (refreshChanged) {
      _childRefreshVersion++;
    }
  }

  FoodRepository get _repository =>
      widget.repository ?? FoodRepositoryScope.of(context);
  MealRepository? get _mealRepository =>
      widget.mealRepository ?? FoodRepositoryScope.mealOf(context);
  NutritionGoalsRepository? get _goalsRepository =>
      widget.nutritionGoalsRepository ?? FoodRepositoryScope.goalsOf(context);

  void _selectDate(DateTime date) {
    final currentToday = _today();
    final normalized = stepsCalendarDate(date);
    if (normalized.isAfter(currentToday)) return;
    if (currentToday.isAfter(_lastKnownToday)) {
      _lastKnownToday = currentToday;
    }
    if (normalized == _selectedDate) return;
    setState(() => _selectedDate = normalized);
  }

  void _onMealLogged(MealEntry _) {
    setState(() => _childRefreshVersion++);
  }

  Widget _buildNutritionHeading(BuildContext context) => Semantics(
    container: true,
    header: true,
    label: 'Nutrition',
    child: ExcludeSemantics(
      child: Text(
        'Nutrition',
        key: const Key('nutrition_page_heading'),
        style: Theme.of(context).textTheme.headlineSmall,
      ),
    ),
  );

  bool _shouldPinSwitcher(BuildContext context, BoxConstraints constraints) {
    final horizontalPadding = constraints.maxWidth < 600
        ? AppSpacing.md
        : AppSpacing.lg;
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
    final selectedStyle =
        (theme.textTheme.labelLarge ??
                AppTypography.textTheme(theme.brightness).labelLarge!)
            .copyWith(fontWeight: FontWeight.w700);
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
    if (sectionIndex == _section && mounted) {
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
    final pageHeading = _buildNutritionHeading(context);
    final showDivider = _scrolledUnder[_section];
    final dividerColor = Theme.of(context).colorScheme.outlineVariant
        .withValues(alpha: 0.7);
    final switcher = SectionSwitcher(
      key: const Key('nutrition_section_switcher'),
      items: _sections,
      selectedValue: _section,
      onSelected: (value) => setState(() => _section = value),
    );
    return Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPadding = constraints.maxWidth < 600
              ? AppSpacing.md
              : AppSpacing.lg;
          final pinSwitcher = _shouldPinSwitcher(context, constraints);
          return Column(
            children: [
              pinSwitcher
                  ? Stack(
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            horizontalPadding,
                            AppSpacing.md,
                            horizontalPadding,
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
                                    'nutrition_section_switcher_divider',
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
                  index: _section,
                  children: [
                    _wrapSection(
                      0,
                      DailyNutritionDashboardPage(
                        refreshVersion: _childRefreshVersion,
                        date: _selectedDate,
                        onDateChanged: _selectDate,
                        mealRepository: _mealRepository,
                        goalsRepository: _goalsRepository,
                        onViewMeals: () => setState(() => _section = 2),
                        sectionSwitcher: !pinSwitcher && _section == 0
                            ? switcher
                            : null,
                        pageHeading: pageHeading,
                        visible: widget.visible && _section == 0,
                        clock: widget.clock,
                      ),
                    ),
                    _wrapSection(
                      1,
                      _FoodLibraryView(
                        repository: _repository,
                        refreshVersion: widget.refreshVersion,
                        date: _selectedDate,
                        mealRepository: _mealRepository,
                        onMealLogged: _onMealLogged,
                        sectionSwitcher: !pinSwitcher && _section == 1
                            ? switcher
                            : null,
                        pageHeading: pageHeading,
                        visible: widget.visible && _section == 1,
                      ),
                    ),
                    _wrapSection(
                      2,
                      DailyMealsPage(
                        refreshVersion: _childRefreshVersion,
                        date: _selectedDate,
                        onDateChanged: _selectDate,
                        repository: _mealRepository,
                        foodRepository: _repository,
                        onMealsChanged: () =>
                            setState(() => _childRefreshVersion++),
                        sectionSwitcher: !pinSwitcher && _section == 2
                            ? switcher
                            : null,
                        pageHeading: pageHeading,
                        visible: widget.visible && _section == 2,
                        clock: widget.clock,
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
}

class _FoodLibraryView extends StatefulWidget {
  const _FoodLibraryView({
    required this.repository,
    required this.date,
    required this.mealRepository,
    this.onMealLogged,
    this.refreshVersion = 0,
    this.sectionSwitcher,
    this.pageHeading,
    this.visible = true,
  });
  final FoodRepository repository;
  final DateTime date;
  final MealRepository? mealRepository;
  final ValueChanged<MealEntry>? onMealLogged;
  final int refreshVersion;
  final Widget? sectionSwitcher;
  final Widget? pageHeading;
  final bool visible;
  @override
  State<_FoodLibraryView> createState() => _FoodLibraryViewState();
}

class _FoodLibraryViewState extends State<_FoodLibraryView> {
  final _search = TextEditingController();
  FoodSourceView _sourceView = FoodSourceView.allFoods;
  static const _pageSize = 30;
  List<FoodItem> _foods = [];
  int _totalCount = 0;
  int _requestGeneration = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _customUnavailable = false;
  Object? _loadError;
  Timer? _searchDebounce;
  bool _searchBusy = false;
  final Set<String> _deletingFoodIds = <String>{};
  CustomFoodRepository? get _custom => widget.repository is CustomFoodRepository
      ? widget.repository as CustomFoodRepository
      : null;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void didUpdateWidget(covariant _FoodLibraryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _deletingFoodIds.clear();
      _refresh(preserveResults: false, notify: false);
    } else if (oldWidget.refreshVersion != widget.refreshVersion) {
      _refresh(preserveResults: true, notify: false);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh({
    bool preserveResults = false,
    bool notify = true,
  }) async {
    if (!mounted) return;
    _searchDebounce?.cancel();
    _searchDebounce = null;
    final generation = ++_requestGeneration;
    final repository = widget.repository;
    void applyStart() {
      _loading = true;
      _loadingMore = false;
      _searchBusy = false;
      _loadError = null;
      if (!preserveResults) {
        _foods = [];
        _totalCount = 0;
        _customUnavailable = false;
      }
    }

    if (notify) {
      setState(applyStart);
    } else {
      applyStart();
    }
    try {
      final page = await repository.browse(
        query: _search.text,
        sourceView: _sourceView,
        limit: _pageSize,
      );
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _foods = page.foods;
        _totalCount = page.totalCount;
        _customUnavailable = page.customUnavailable;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _loadError = error;
        _loading = false;
      });
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || _foods.length >= _totalCount) return;
    final generation = _requestGeneration;
    final repository = widget.repository;
    setState(() => _loadingMore = true);
    try {
      final page = await repository.browse(
        query: _search.text,
        sourceView: _sourceView,
        offset: _foods.length,
        limit: _pageSize,
      );
      if (!mounted || generation != _requestGeneration) return;
      final existingIds = _foods.map((food) => food.id).toSet();
      final appended = page.foods.where((food) => existingIds.add(food.id));
      setState(() {
        _foods = [..._foods, ...appended];
        _totalCount = page.totalCount;
        _customUnavailable = page.customUnavailable;
        _loadingMore = false;
      });
    } on Object {
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _loadingMore = false);
      _showSnackBar('More foods could not be loaded. Try again.');
    }
  }

  Future<void> _create() async {
    final custom = _custom;
    if (custom == null) return;
    final created = await Navigator.of(context).push<FoodItem>(
      MaterialPageRoute(builder: (_) => CustomFoodFormPage(repository: custom)),
    );
    if (mounted && created != null) _refresh(preserveResults: true);
  }

  Future<void> _open(FoodItem food) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FoodDetailPage(
          foodId: food.id,
          repository: widget.repository,
          date: widget.date,
          mealRepository: widget.mealRepository,
          onMealLogged: widget.onMealLogged,
        ),
      ),
    );
    if (mounted && changed == true) _refresh(preserveResults: true);
  }

  Future<void> _edit(FoodItem food) async {
    final custom = _custom;
    if (custom == null ||
        !custom.canManage(food) ||
        _deletingFoodIds.contains(food.id)) {
      return;
    }
    final updated = await Navigator.of(context).push<FoodItem>(
      MaterialPageRoute(
        builder: (_) => CustomFoodFormPage(repository: custom, existing: food),
      ),
    );
    if (mounted && updated != null) _refresh(preserveResults: true);
  }

  Future<void> _delete(FoodItem food) async {
    final custom = _custom;
    if (custom == null ||
        !custom.canManage(food) ||
        _deletingFoodIds.contains(food.id)) {
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Delete custom food?'),
          content: Text(
            'Delete ${food.englishName}? Existing meal entries will remain in your history.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirm != true || !mounted || _deletingFoodIds.contains(food.id)) {
      return;
    }
    setState(() => _deletingFoodIds.add(food.id));
    CustomFoodResult<void>? result;
    var hadUnexpectedError = false;
    try {
      result = await custom.deleteCustom(
        food.id,
        expectedUpdatedAt: food.updatedAt,
      );
    } on Object {
      hadUnexpectedError = true;
    } finally {
      if (mounted) {
        setState(() => _deletingFoodIds.remove(food.id));
      }
    }
    if (!mounted) return;
    if (hadUnexpectedError || result == null) {
      _showSnackBar(_deleteFailureMessage(CustomFoodFailureKind.unexpected));
      return;
    }
    switch (result) {
      case CustomFoodSuccess<void>():
        _showSnackBar('Custom food deleted.');
        _refresh(preserveResults: true);
      case CustomFoodFailure<void>(:final kind):
        _showSnackBar(_deleteFailureMessage(kind));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasPagination = _foods.length < _totalCount;
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = constraints.maxWidth < 600
            ? AppSpacing.md
            : AppSpacing.lg;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            widget.sectionSwitcher == null ? AppSpacing.sm : AppSpacing.md,
            horizontalPadding,
            AppSpacing.lg,
          ),
          children: [
            Center(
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
                    if (widget.pageHeading != null) ...[
                      widget.pageHeading!,
                      const SizedBox(height: AppSpacing.md),
                    ],
                    _FoodLibraryHeader(
                      onCreateCustomFood: _custom == null ? null : _create,
                      horizontalBackdropInset: horizontalPadding / 2,
                      visible: widget.visible,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Semantics(
                      container: true,
                      header: true,
                      label: 'Food source',
                      child: ExcludeSemantics(
                        child: Text(
                          'Food source',
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        for (final view in FoodSourceView.values)
                          ChoiceChip(
                            label: Text(view.label),
                            selected: _sourceView == view,
                            onSelected: (_) {
                              if (_sourceView == view) return;
                              setState(() {
                                _sourceView = view;
                              });
                              _refresh();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _search,
                      onChanged: _onSearchChanged,
                      onSubmitted: _onSearchSubmitted,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        labelText: 'Search foods',
                        hintText: 'Try “banana”, “mango”, or “kela”',
                        prefixIcon: const Icon(Icons.search),
                        helperText:
                            'Matches food names, local names, and aliases.',
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _search.clear();
                                  _onSearchChanged('');
                                },
                              ),
                      ),
                    ),
                    if (_searchBusy)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Semantics(
                          container: true,
                          liveRegion: true,
                          label: 'Searching foods',
                          child: const LinearProgressIndicator(),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    if (_loading && _foods.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                        child: Center(
                          child: AppLoadingIndicator(
                            message: 'Loading foods…',
                            presentation: LoadingPresentation.page,
                          ),
                        ),
                      )
                    else if (_loadError != null && _foods.isEmpty)
                      _StatusMessageCard(
                        icon: Icons.cloud_off_outlined,
                        iconRole: AppIconRole.error,
                        title: 'Foods could not be loaded',
                        message:
                            'Check your connection or sign-in, then try again.',
                        action: FilledButton.tonal(
                          onPressed: () => _refresh(),
                          child: const Text('Retry'),
                        ),
                      )
                    else if (_foods.isEmpty)
                      _customUnavailable
                          ? _StatusMessageCard(
                              icon: Icons.cloud_off_outlined,
                              iconRole: AppIconRole.warning,
                              title: 'Custom foods are unavailable',
                              message: 'Sign in or check your connection, then retry.',
                              action: FilledButton.tonal(
                                onPressed: () => _refresh(),
                                child: const Text('Retry'),
                              ),
                            )
                          : _StatusMessageCard(
                              icon: _search.text.trim().isNotEmpty
                                  ? Icons.search_off
                                  : _sourceView == FoodSourceView.customFoods
                                  ? Icons.restaurant_menu_outlined
                                  : Icons.eco_outlined,
                              iconRole:
                                  _sourceView == FoodSourceView.customFoods
                                  ? AppIconRole.nutrition
                                  : AppIconRole.muted,
                              title: _search.text.trim().isNotEmpty
                                  ? 'No matching foods'
                                  : _sourceView == FoodSourceView.customFoods
                                  ? 'No custom foods yet'
                                  : 'No foods available',
                              message: _search.text.trim().isNotEmpty
                                  ? 'Try another name or choose a different food source.'
                                  : _sourceView == FoodSourceView.customFoods
                                  ? 'Create a custom food to add it to your library.'
                                  : 'Choose another food source or try again later.',
                            )
                    else
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_loading)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                              child: Semantics(
                                container: true,
                                liveRegion: true,
                                label: 'Refreshing foods',
                                child: const LinearProgressIndicator(),
                              ),
                            ),
                          if (_loadError != null) ...[
                            _StatusMessageCard(
                              icon: Icons.cloud_off_outlined,
                              iconRole: AppIconRole.warning,
                              title: 'Could not refresh foods',
                              message: 'Showing the previously loaded list. Check your connection and retry.',
                              action: FilledButton.tonal(
                                onPressed: () =>
                                    _refresh(preserveResults: true),
                                child: const Text('Retry'),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                          ],
                          Semantics(
                            container: true,
                            liveRegion: true,
                            child: Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '$_totalCount ${_totalCount == 1 ? 'food' : 'foods'} found',
                                  key: const Key('food_library_result_count'),
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (hasPagination)
                                  Text(
                                    'Showing ${_foods.length} of $_totalCount',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (_customUnavailable) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Builder(
                              builder: (context) {
                                final semantic =
                                    theme.extension<AppSemanticColors>() ??
                                    (theme.brightness == Brightness.dark
                                        ? AppSemanticColors.dark
                                        : AppSemanticColors.light);
                                return Semantics(
                                  container: true,
                                  liveRegion: true,
                                  child: AppCard(
                                    color: semantic.warningContainer,
                                    padding: const EdgeInsets.all(
                                      AppSpacing.md,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        ExcludeSemantics(
                                          child: Icon(
                                            Icons.info_outline,
                                            color: semantic.onWarningContainer,
                                            size: AppIconSizes.standard,
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.sm),
                                        Expanded(
                                          child: Text(
                                            'Built-in foods remain available while custom foods cannot be loaded. Retry after checking your connection and sign-in.',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: semantic
                                                      .onWarningContainer,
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
                          const SizedBox(height: AppSpacing.sm),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final textScale = MediaQuery.textScalerOf(context)
                                  .scale(1);
                              final useTwoColumns =
                                  constraints.maxWidth >= 680 &&
                                  textScale <= 1.35 &&
                                  _foods.length > 1;
                              final cardOuterWidth = useTwoColumns
                                  ? (constraints.maxWidth - AppSpacing.md) / 2
                                  : constraints.maxWidth;
                              final availableContentWidth = math.max(
                                0.0,
                                cardOuterWidth - AppSpacing.md * 2,
                              );
                              if (!useTwoColumns) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (var i = 0; i < _foods.length; i++) ...[
                                      if (i > 0)
                                        const SizedBox(height: AppSpacing.sm),
                                      _buildFoodCard(
                                        _foods[i],
                                        availableContentWidth:
                                            availableContentWidth,
                                      ),
                                    ],
                                  ],
                                );
                              }
                              final rows = <Widget>[];
                              for (var i = 0; i < _foods.length; i += 2) {
                                if (i > 0) {
                                  rows.add(
                                    const SizedBox(height: AppSpacing.sm),
                                  );
                                }
                                final first = _foods[i];
                                final second = i + 1 < _foods.length
                                    ? _foods[i + 1]
                                    : null;
                                rows.add(
                                  IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(
                                          child: _buildFoodCard(
                                            first,
                                            availableContentWidth:
                                                availableContentWidth,
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.md),
                                        Expanded(
                                          child: second == null
                                              ? const SizedBox.shrink()
                                              : _buildFoodCard(
                                                  second,
                                                  availableContentWidth:
                                                      availableContentWidth,
                                                ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: rows,
                              );
                            },
                          ),
                          if (hasPagination) ...[
                            const SizedBox(height: AppSpacing.md),
                            Center(
                              child: Semantics(
                                liveRegion: _loadingMore,
                                child: OutlinedButton.icon(
                                  onPressed: _loadingMore ? null : _loadMore,
                                  icon: _loadingMore
                                      ? const SizedBox.square(
                                          dimension: AppIconSizes.small,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.expand_more),
                                  label: Text(
                                    _loadingMore ? 'Loading…' : 'Load more',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFoodCard(
    FoodItem food, {
    required double availableContentWidth,
  }) => _FoodCard(
    food: food,
    availableContentWidth: availableContentWidth,
    onTap: () => _open(food),
    onEdit: _custom?.canManage(food) == true ? () => _edit(food) : null,
    onDelete: _custom?.canManage(food) == true ? () => _delete(food) : null,
    isDeleting: _deletingFoodIds.contains(food.id),
  );

  void _onSearchChanged(String _) {
    final generation = ++_requestGeneration;
    _searchDebounce?.cancel();
    setState(() {
      _searchBusy = true;
      _loadingMore = false;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _searchBusy = false);
      _refresh();
    });
  }

  void _onSearchSubmitted(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = null;
    _refresh();
  }
}

String _deleteFailureMessage(CustomFoodFailureKind kind) => switch (kind) {
  CustomFoodFailureKind.conflict =>
    'This food changed elsewhere. Refresh before deleting it.',
  CustomFoodFailureKind.notFound => 'This custom food no longer exists.',
  CustomFoodFailureKind.permissionDenied ||
  CustomFoodFailureKind.ownershipMismatch =>
    'You do not have access to this custom food.',
  CustomFoodFailureKind.unauthenticated => 'Sign in to manage custom foods.',
  CustomFoodFailureKind.invalidData =>
    'This custom food could not be deleted. Refresh and try again.',
  CustomFoodFailureKind.unavailable || CustomFoodFailureKind.unexpected =>
    'Food could not be deleted. Refresh and try again.',
};

String _formatEnergyKcal(double value) {
  final fixed = value.toStringAsFixed(1);
  if (value.abs() < 10000) return '$fixed kcal';
  final parts = fixed.split('.');
  final whole = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '$whole.${parts[1]} kcal';
}

final RegExp _builtInPer100gBoilerplate = RegExp(
  r'^(nutrition\s+)?values\s+are\s+reported\s+per\s+100\s*g(\s+edible\s+portion)?\.?$',
  caseSensitive: false,
);

bool _shouldShowDescription(FoodItem food) {
  final trimmed = food.description.trim();
  if (trimmed.isEmpty) return false;
  if (!food.isBuiltIn) return true;
  return !_builtInPer100gBoilerplate.hasMatch(trimmed);
}

String? _formatServingWeightGrams(double grams) {
  if (!grams.isFinite || grams <= 0) return null;
  if (grams == grams.roundToDouble()) return grams.toStringAsFixed(0);
  final rounded = grams.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  final wasRounded = (grams * 100 - (grams * 100).roundToDouble()).abs() > 1e-6;
  return wasRounded ? '≈ $rounded' : rounded;
}

String? _typicalServingLabel(FoodItem food) {
  if (!food.isBuiltIn || food.servings.isEmpty) return null;
  for (final serving in food.servings) {
    final formatted = _formatServingWeightGrams(serving.weightGrams);
    if (formatted != null) return 'Typical serving: $formatted g';
  }
  return null;
}

String _formatMacroSemanticValue(double? value, String unit) =>
    value == null ? 'not reported' : '${value.toStringAsFixed(1)} $unit';

String _cardSemanticSummary(FoodItem food) {
  final parts = <String>[
    if (food.isBuiltIn || food.localName == null)
      food.englishName
    else
      '${food.englishName}, ${food.localName!}',
    food.isBuiltIn ? 'Built-in' : 'Custom food',
    food.category.label,
  ];
  final nutrition = food.nutrition;
  final typicalServing = _typicalServingLabel(food);
  if (nutrition == null) {
    parts.add('Nutrition not reported');
    if (typicalServing != null) parts.add(typicalServing);
  } else {
    parts.add('Per 100 g reference');
    if (typicalServing != null) parts.add(typicalServing);
    final energyText = nutrition.caloriesKcal == null
        ? 'not reported'
        : _formatEnergyKcal(nutrition.caloriesKcal!);
    parts.add('Energy $energyText');
    parts.add('Protein ${_formatMacroSemanticValue(nutrition.proteinG, 'g')}');
    parts.add(
      'Carbohydrates ${_formatMacroSemanticValue(nutrition.carbohydratesG, 'g')}',
    );
    parts.add('Fat ${_formatMacroSemanticValue(nutrition.fatG, 'g')}');
  }
  return parts.join(', ');
}

class _FoodCard extends StatelessWidget {
  const _FoodCard({
    required this.food,
    required this.availableContentWidth,
    required this.onTap,
    this.onEdit,
    this.onDelete,
    this.isDeleting = false,
  });
  final FoodItem food;
  final double availableContentWidth;
  final VoidCallback onTap;
  final VoidCallback? onEdit, onDelete;
  final bool isDeleting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final nutrition = food.nutrition;
    final canManage = onEdit != null && onDelete != null;
    final hasSeparateTrailing = isDeleting || canManage;
    final hasLocalSubtitle = !food.isBuiltIn && food.localName != null;
    final showDescription = _shouldShowDescription(food);
    final typicalServing = _typicalServingLabel(food);
    final useMacroRow = availableContentWidth >= 270 && textScale <= 1.25;
    final leadingRole = food.isBuiltIn
        ? AppIconRole.nutrition
        : AppIconRole.brand;
    final leadingWellColor = food.isBuiltIn
        ? colors.tertiaryContainer
        : (surfaces?.selected ?? colors.primaryContainer);

    final trailingWidget = isDeleting
        ? Semantics(
            container: true,
            liveRegion: true,
            label: 'Deleting ${food.englishName}',
            child: const SizedBox.square(
              dimension: AppSizes.iconButton,
              child: Center(
                child: SizedBox.square(
                  dimension: AppIconSizes.standard,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          )
        : canManage
        ? PopupMenuButton<String>(
            tooltip: 'Custom food actions',
            onSelected: (value) => value == 'edit' ? onEdit!() : onDelete!(),
            itemBuilder: (menuContext) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(
                value: 'delete',
                child: Text(
                  'Delete',
                  style: Theme.of(menuContext).textTheme.labelLarge?.copyWith(
                    color: Theme.of(menuContext).colorScheme.error,
                  ),
                ),
              ),
            ],
          )
        : IgnorePointer(
            child: ExcludeSemantics(
              child: Icon(
                Icons.chevron_right,
                size: AppIconSizes.standard,
                color: colors.onSurfaceVariant,
              ),
            ),
          );

    final trailingReserve = hasSeparateTrailing
        ? AppSizes.iconButton - AppSpacing.sm
        : AppIconSizes.standard + AppSpacing.xs;

    final cardContent = Semantics(
      container: true,
      button: true,
      label: _cardSemanticSummary(food),
      hint: 'Open food details',
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: hasLocalSubtitle
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: AppSizes.compactIconWell,
                      height: AppSizes.compactIconWell,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: leadingWellColor,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: FitTrackIcon(
                        icon: food.isBuiltIn
                            ? Icons.eco_outlined
                            : Icons.restaurant_menu_outlined,
                        role: leadingRole,
                        size: AppIconSizes.standard,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            food.englishName,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (hasLocalSubtitle)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs / 2,
                              ),
                              child: Text(
                                food.localName!,
                                textDirection: TextDirection.rtl,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(width: trailingReserve),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs + 2,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _FoodTag(
                      icon: food.isBuiltIn ? null : Icons.person_outline,
                      label: food.isBuiltIn ? 'Built-in' : 'Custom food',
                      emphasized: true,
                    ),
                    _FoodTag(label: food.category.label, emphasized: false),
                  ],
                ),
                if (showDescription)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      food.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.xs / 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      nutrition == null
                          ? 'Nutrition not reported'
                          : 'Per 100 g reference',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (typicalServing != null)
                      Text(
                        typicalServing,
                        key: Key('food_result_serving_${food.id}'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs + 2),
                if (nutrition == null)
                  Text(
                    'Nutrition values are unavailable for this food.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  )
                else ...[
                  _FoodEnergySummary(food: food),
                  const SizedBox(height: AppSpacing.sm),
                  if (useMacroRow)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: _macroMetric(
                            context,
                            'Protein',
                            nutrition.proteinG,
                            'g',
                            accentColor: AppColors.dataBlueOf(theme.brightness),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          flex: 4,
                          child: _macroMetric(
                            context,
                            'Carbohydrates',
                            nutrition.carbohydratesG,
                            'g',
                            accentColor: colors.secondary,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          flex: 2,
                          child: _macroMetric(
                            context,
                            'Fat',
                            nutrition.fatG,
                            'g',
                            accentColor: AppIconStyle.colorFor(
                              context,
                              AppIconRole.nutrition,
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    Wrap(
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.xs,
                      children: [
                        _macroMetric(
                          context,
                          'Protein',
                          nutrition.proteinG,
                          'g',
                          accentColor: AppColors.dataBlueOf(theme.brightness),
                        ),
                        _macroMetric(
                          context,
                          'Carbohydrates',
                          nutrition.carbohydratesG,
                          'g',
                          accentColor: colors.secondary,
                        ),
                        _macroMetric(
                          context,
                          'Fat',
                          nutrition.fatG,
                          'g',
                          accentColor: AppIconStyle.colorFor(
                            context,
                            AppIconRole.nutrition,
                          ),
                        ),
                      ],
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    final stack = Stack(
      fit: StackFit.passthrough,
      children: [
        cardContent,
        PositionedDirectional(
          top: hasSeparateTrailing
              ? AppSpacing.md - AppSpacing.xs
              : AppSpacing.md +
                    (AppSizes.compactIconWell - AppIconSizes.standard) / 2,
          end: hasSeparateTrailing ? AppSpacing.xs : AppSpacing.md,
          child: trailingWidget,
        ),
      ],
    );

    return Card(
      key: Key('food_result_${food.id}'),
      clipBehavior: Clip.antiAlias,
      child: hasSeparateTrailing
          ? Semantics(container: true, explicitChildNodes: true, child: stack)
          : stack,
    );
  }
}

class _FoodTag extends StatelessWidget {
  const _FoodTag({this.icon, required this.label, required this.emphasized});
  final IconData? icon;
  final String label;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bgColor = emphasized ? colors.secondaryContainer : Colors.transparent;
    final fgColor = emphasized
        ? colors.onSecondaryContainer
        : colors.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: AppSpacing.xs / 2 + 1,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: emphasized ? null : Border.all(color: colors.outlineVariant),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.xs,
        children: [
          if (icon != null)
            Icon(icon, size: AppIconSizes.small - 2, color: fgColor),
          Text(
            label,
            softWrap: true,
            style: theme.textTheme.labelSmall?.copyWith(color: fgColor),
          ),
        ],
      ),
    );
  }
}

class _FoodEnergySummary extends StatelessWidget {
  const _FoodEnergySummary({required this.food});
  final FoodItem food;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final calories = food.nutrition!.caloriesKcal;
    final display = calories == null
        ? 'Not reported'
        : _formatEnergyKcal(calories);
    return Container(
      key: Key('food_result_energy_${food.id}'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + AppSpacing.xs,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.compact),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs / 2,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.local_fire_department_outlined,
                size: AppIconSizes.small,
                color: colors.onPrimaryContainer,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                'Energy',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onPrimaryContainer,
                ),
              ),
            ],
          ),
          Text(
            display,
            style: AppTypography.metricCompact(theme.brightness)
                .copyWith(color: colors.onPrimaryContainer),
          ),
        ],
      ),
    );
  }
}

Widget _macroMetric(
  BuildContext context,
  String label,
  double? value,
  String unit, {
  required Color accentColor,
}) {
  final theme = Theme.of(context);
  final display = value == null
      ? 'Not reported'
      : '${value.toStringAsFixed(1)} $unit';
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: AppSpacing.xs + 2,
            height: AppSpacing.xs + 2,
            decoration: BoxDecoration(
              color: accentColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
      Text(display, style: AppTypography.metricSmall(theme.brightness)),
    ],
  );
}

class _StatusMessageCard extends StatelessWidget {
  const _StatusMessageCard({
    required this.icon,
    required this.iconRole,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final AppIconRole iconRole;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);
    final iconWellColor = switch (iconRole) {
      AppIconRole.error => colors.errorContainer,
      AppIconRole.warning => semantic.warningContainer,
      AppIconRole.success => semantic.successContainer,
      AppIconRole.nutrition => colors.tertiaryContainer,
      _ => surfaces?.selected ?? colors.primaryContainer,
    };
    final iconColor = switch (iconRole) {
      AppIconRole.error => colors.onErrorContainer,
      AppIconRole.warning => semantic.onWarningContainer,
      AppIconRole.success => semantic.onSuccessContainer,
      _ => null,
    };
    return Semantics(
      container: true,
      liveRegion: true,
      child: AppCard(
        color: surfaces?.raised ?? colors.surfaceContainerLow,
        padding: const EdgeInsets.all(AppSpacing.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: AppSizes.compactIconWell,
                    height: AppSizes.compactIconWell,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: iconWellColor,
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: iconColor != null
                        ? Icon(
                            icon,
                            color: iconColor,
                            size: AppIconSizes.standard,
                          )
                        : FitTrackIcon(
                            icon: icon,
                            role: iconRole,
                            size: AppIconSizes.standard,
                          ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        message,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (action != null) ...[
              const SizedBox(height: AppSpacing.md),
              Align(alignment: AlignmentDirectional.centerEnd, child: action!),
            ],
          ],
        ),
      ),
    );
  }
}

class _FoodLibraryHeader extends StatelessWidget {
  const _FoodLibraryHeader({
    required this.onCreateCustomFood,
    required this.horizontalBackdropInset,
    this.visible = true,
  });

  final VoidCallback? onCreateCustomFood;
  final double horizontalBackdropInset;
  final bool visible;

  static const double _singleRowMinWidth = 340;
  static const double _maxButtonWidthFraction = 0.62;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    const heading = SectionHeader(title: 'Food Library');
    final createButton = onCreateCustomFood == null
        ? null
        : FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(AppSizes.minimumTapTarget, 36),
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: AppSpacing.xs,
              ),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            onPressed: onCreateCustomFood,
            icon: const Icon(Icons.add, size: AppIconSizes.small),
            label: const Text('Create custom food'),
          );

    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              if (createButton != null &&
                  constraints.maxWidth >=
                      _singleRowMinWidth * textScale.clamp(1.0, 2.0)) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(child: heading),
                    const SizedBox(width: AppSpacing.sm),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth:
                            constraints.maxWidth * _maxButtonWidthFraction,
                      ),
                      child: createButton,
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading,
                  if (createButton != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    createButton,
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Browse the offline food catalog and your custom foods. Reference values are shown per 100 g.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );

    return AmbientMotionHost(
      key: const Key('food_library_header_motion_host'),
      visible: visible,
      duration: FitTrackMotion.ambientDrift,
      isolateRepaint: false,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -horizontalBackdropInset,
            right: -horizontalBackdropInset,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: FitTrackAmbientBackdrop(
                  key: const Key('food_library_header_motion_backdrop'),
                  primaryStyle: FitTrackAmbientStyle.animatedGradient,
                  intensity: 0.42,
                  opacity: isDark ? 0.14 : 0.09,
                  borderRadius: BorderRadius.circular(AppRadii.card),
                  visible: visible,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          content,
        ],
      ),
    );
  }
}
