import 'dart:async';

import 'package:flutter/material.dart';

import '../../steps/domain/daily_steps_values.dart';
import '../domain/food_item.dart';
import '../domain/food_nutrition.dart';
import '../domain/food_repository.dart';
import '../domain/food_serving.dart';
import '../domain/meal_entry.dart';
import '../domain/meal_repository.dart';
import 'custom_food_form_page.dart' show SingleDecimalTextInputFormatter;
import 'food_repository_scope.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/section_header.dart';

class MealEntryFormPage extends StatefulWidget {
  const MealEntryFormPage({
    super.key,
    required this.date,
    this.repository,
    this.mealRepository,
    this.existing,
    this.initialFood,
    this.initialMealType,
    this.initialQuantityGrams,
  });
  final DateTime date;
  final FoodRepository? repository;
  final MealRepository? mealRepository;
  final MealEntry? existing;
  final FoodItem? initialFood;
  final MealType? initialMealType;
  final double? initialQuantityGrams;
  @override
  State<MealEntryFormPage> createState() => _MealEntryFormPageState();
}

String _formatInitialGrams(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  final fixed = value.toStringAsFixed(3);
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

class _MealEntryFormPageState extends State<MealEntryFormPage> {
  late final TextEditingController _search = TextEditingController();
  late final TextEditingController _grams = TextEditingController(
    text: widget.existing != null
        ? _formatInitialGrams(widget.existing!.quantityGrams)
        : (widget.initialQuantityGrams != null &&
                  widget.initialQuantityGrams!.isFinite &&
                  widget.initialQuantityGrams! > 0
              ? _formatInitialGrams(widget.initialQuantityGrams!)
              : '100'),
  );
  late MealRepository? _mealRepository;
  FoodItem? _selected;
  MealType _mealType = MealType.breakfast;
  List<FoodItem> _foods = const [];
  int _foodCount = 0;
  int _requestGeneration = 0;
  bool _loadingFoods = true;
  bool _loadingMore = false;
  bool _searchBusy = false;
  bool _saving = false;
  bool _originalLoading = false;
  bool _originalUnavailable = false;
  bool _originalLookupFailed = false;
  int _selectionRevision = 0;
  Object? _foodError;
  String? _loadMoreError;
  String? _error;
  Timer? _searchDebounce;

  FoodRepository get _foodRepository =>
      widget.repository ?? FoodRepositoryScope.of(context);

  @override
  void initState() {
    super.initState();
    _mealType =
        widget.existing?.mealType ??
        widget.initialMealType ??
        MealType.breakfast;
    _selected = widget.initialFood;
    _originalLoading = widget.existing != null && _selected == null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _mealRepository =
          widget.mealRepository ?? FoodRepositoryScope.mealOf(context);
      unawaited(_loadFoods());
      if (widget.existing != null && _selected == null) {
        unawaited(_resolveOriginalFood());
      }
    });
  }

  @override
  void dispose() {
    _requestGeneration++;
    _searchDebounce?.cancel();
    _searchDebounce = null;
    _search.dispose();
    _grams.dispose();
    super.dispose();
  }

  Future<void> _loadFoods() async {
    if (!mounted) return;
    _searchDebounce?.cancel();
    _searchDebounce = null;
    final generation = ++_requestGeneration;
    setState(() {
      _searchBusy = false;
      _loadingFoods = true;
      _loadingMore = false;
      _foodError = null;
      _loadMoreError = null;
    });
    try {
      final page = await _foodRepository.browse(query: _search.text, limit: 30);
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _foods = page.foods;
        _foodCount = page.totalCount;
        _loadingFoods = false;
        _searchBusy = false;
      });
    } on Object catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _foods = const [];
        _foodCount = 0;
        _foodError = error;
        _loadingFoods = false;
        _searchBusy = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore ||
        _loadingFoods ||
        _searchBusy ||
        _foods.length >= _foodCount) {
      return;
    }
    final generation = _requestGeneration;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await _foodRepository.browse(
        query: _search.text,
        offset: _foods.length,
        limit: 30,
      );
      if (!mounted || generation != _requestGeneration) return;
      final ids = _foods.map((food) => food.id).toSet();
      setState(() {
        _foods = [..._foods, ...page.foods.where((food) => ids.add(food.id))];
        _foodCount = page.totalCount;
        _loadingMore = false;
      });
    } on Object {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _loadingMore = false;
        _loadMoreError = 'More foods could not be loaded. Retry to continue.';
      });
    }
  }

  void _onSearchChanged(String _) {
    final generation = ++_requestGeneration;
    _searchDebounce?.cancel();
    setState(() {
      _searchBusy = true;
      _loadingFoods = false;
      _loadingMore = false;
      _foodError = null;
      _loadMoreError = null;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || generation != _requestGeneration) return;
      unawaited(_loadFoods());
    });
  }

  Future<void> _resolveOriginalFood() async {
    final existing = widget.existing;
    if (existing == null) return;
    final revision = _selectionRevision;
    try {
      final food = await _foodRepository.getById(existing.foodId);
      if (!mounted) return;
      setState(() {
        _originalUnavailable = food == null;
        _originalLookupFailed = false;
        if (_selectionRevision == revision &&
            _selected == null &&
            food != null) {
          _selected = food;
        }
        _originalLoading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _originalLookupFailed = true;
        _originalLoading = false;
      });
    }
  }

  double? get _weight => double.tryParse(_grams.text.trim());

  bool get _preservingOriginal =>
      widget.existing != null &&
      (_selected == null || _selected!.id == widget.existing!.foodId);

  FoodNutrition? get _preview {
    final weight = _weight;
    if (weight == null || !weight.isFinite || weight <= 0 || weight > 20000) {
      return null;
    }
    if (_preservingOriginal) {
      final existing = widget.existing!;
      if (!existing.quantityGrams.isFinite || existing.quantityGrams <= 0) {
        return null;
      }
      final ratio = weight / existing.quantityGrams;
      final old = existing.nutrition;
      double? scale(double? value) => value == null ? null : value * ratio;
      try {
        return FoodNutrition(
          caloriesKcal: scale(old.caloriesKcal),
          proteinG: scale(old.proteinG),
          carbohydratesG: scale(old.carbohydratesG),
          fatG: scale(old.fatG),
          fiberG: scale(old.fiberG),
          sugarG: scale(old.sugarG),
          saturatedFatG: scale(old.saturatedFatG),
        );
      } on Exception {
        return null;
      }
    }
    final food = _selected;
    if (food?.nutrition == null) return null;
    try {
      return food!.nutrition!.forServing(
        FoodServing(id: 'preview', label: 'Preview', weightGrams: weight),
      );
    } on Exception {
      return null;
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final existing = widget.existing;
    final food = _selected;
    final weight = _weight;
    final meals = _mealRepository;
    if (existing == null && food == null) {
      setState(() => _error = 'Choose a food with nutrition available.');
      return;
    }
    if (existing == null && food?.nutrition == null) {
      setState(
        () => _error = 'This food does not have all required nutrition values and cannot be logged.',
      );
      return;
    }
    if (meals == null) {
      setState(
        () => _error = 'Meal logging is unavailable until the authenticated data service is ready.',
      );
      return;
    }
    if (weight == null || !weight.isFinite || weight <= 0 || weight > 20000) {
      setState(
        () => _error =
            'Enter a quantity greater than 0 g and no more than 20,000 g.',
      );
      return;
    }
    late MealEntryDraft draft;
    try {
      draft = _preservingOriginal
          ? MealEntryDraft.fromExistingSnapshot(
              existing: existing!,
              mealType: _mealType,
              calendarDate: widget.date,
              quantityGrams: weight,
            )
          : MealEntryDraft(
              food: food!,
              mealType: _mealType,
              calendarDate: widget.date,
              quantityGrams: weight,
            );
    } on DailyStepsValidationException {
      setState(
        () => _error = 'Choose a valid meal date that is today or earlier.',
      );
      return;
    } on Exception {
      setState(
        () => _error = 'This food does not have all required nutrition values and cannot be logged.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    var succeeded = false;
    try {
      final result = existing == null
          ? await meals.add(draft)
          : await meals.update(
              existing.id,
              draft,
              expectedUpdatedAt: existing.updatedAt,
            );
      if (!mounted) return;
      switch (result) {
        case MealRepositorySuccess<MealEntry>(:final value):
          succeeded = true;
          Navigator.of(context).pop(value);
        case MealRepositoryFailure<MealEntry>(:final kind):
          setState(() => _error = _mealError(kind));
      }
    } on Object {
      if (mounted) {
        setState(
          () => _error = _mealError(MealRepositoryFailureKind.unexpected),
        );
      }
    } finally {
      if (mounted && !succeeded) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final resultsBusy = _loadingFoods || _searchBusy;
    final hasVisibleServings =
        _selected?.servings.isNotEmpty == true && !_preservingOriginal;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Log food' : 'Edit meal entry'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.xl,
          ),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentReading,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MealContextCard(
                      date: stepsCalendarDate(widget.date),
                      mealType: _mealType,
                    ),
                    if (widget.existing != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text('Editing ${widget.existing!.foodName}'),
                      if (_originalLoading) const LinearProgressIndicator(),
                      if (_originalUnavailable) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: AppCard(
                            color:
                                theme
                                    .extension<AppSemanticColors>()
                                    ?.warningContainer ??
                                colors.errorContainer,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    Icons.info_outline,
                                    size: AppIconSizes.standard,
                                    color:
                                        theme
                                            .extension<AppSemanticColors>()
                                            ?.onWarningContainer ??
                                        colors.onErrorContainer,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    'The original food “${widget.existing!.foodName}” is no longer available in your food library. Its saved meal snapshot is preserved. Choose another food only if you want to replace it.',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color:
                                          theme
                                              .extension<AppSemanticColors>()
                                              ?.onWarningContainer ??
                                          colors.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (_originalLookupFailed) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: AppCard(
                            color:
                                theme
                                    .extension<AppSemanticColors>()
                                    ?.warningContainer ??
                                colors.errorContainer,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    Icons.cloud_off_outlined,
                                    size: AppIconSizes.standard,
                                    color:
                                        theme
                                            .extension<AppSemanticColors>()
                                            ?.onWarningContainer ??
                                        colors.onErrorContainer,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'The original food could not be checked in your food library. Its saved meal snapshot is preserved; you can retry or intentionally choose a replacement.',
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color:
                                                  theme
                                                      .extension<
                                                        AppSemanticColors
                                                      >()
                                                      ?.onWarningContainer ??
                                                  colors.onErrorContainer,
                                            ),
                                      ),
                                      const SizedBox(height: AppSpacing.xs),
                                      TextButton(
                                        onPressed: _originalLoading
                                            ? null
                                            : () {
                                                setState(
                                                  () => _originalLoading = true,
                                                );
                                                unawaited(
                                                  _resolveOriginalFood(),
                                                );
                                              },
                                        child: const Text(
                                          'Retry original food lookup',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    const SectionHeader(
                      title: 'Choose a food',
                      subtitle:
                          'Search and select a saved food to add to this meal.',
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _search,
                      onChanged: _onSearchChanged,
                      onSubmitted: (_) => unawaited(_loadFoods()),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        labelText: 'Search foods',
                        hintText: 'Enter a food name or alias',
                        helperText:
                            'Matches food names, local names, and aliases.',
                        helperMaxLines: 2,
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                onPressed: () {
                                  _search.clear();
                                  _onSearchChanged('');
                                },
                                icon: const Icon(Icons.clear),
                              ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_searchBusy || (_loadingFoods && _foods.isNotEmpty))
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: Semantics(
                          container: true,
                          liveRegion: true,
                          label: 'Searching foods',
                          child: const LinearProgressIndicator(),
                        ),
                      ),
                    if (_loadingFoods && _foods.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                        child: Center(
                          child: AppLoadingIndicator(
                            message: 'Loading foods…',
                            presentation: LoadingPresentation.section,
                          ),
                        ),
                      )
                    else if (_foodError != null && _foods.isEmpty)
                      Builder(
                        builder: (context) {
                          final failure = _foodLoadFailureCopy(_foodError!);
                          return _foodState(
                            context,
                            failure.title,
                            failure.message,
                            icon: failure.icon,
                            iconRole: failure.iconRole,
                            action: FilledButton.tonal(
                              onPressed: () => unawaited(_loadFoods()),
                              child: const Text('Retry'),
                            ),
                          );
                        },
                      )
                    else if (_foods.isEmpty)
                      _search.text.trim().isNotEmpty
                          ? _foodState(
                              context,
                              'No matching foods',
                              'Try another search term.',
                              icon: Icons.search_off,
                              iconRole: AppIconRole.nutrition,
                            )
                          : _foodState(
                              context,
                              'No custom foods yet',
                              'Create a custom food in the Foods tab to log it here.',
                              icon: Icons.restaurant_menu_outlined,
                              iconRole: AppIconRole.nutrition,
                            )
                    else ...[
                      for (final (index, item) in _foods.indexed) ...[
                        if (index > 0) const SizedBox(height: AppSpacing.sm),
                        _FoodSelectionCard(
                          item: item,
                          selected: _selected?.id == item.id,
                          enabled: !resultsBusy,
                          onTap: () => setState(() {
                            _selected = item;
                            _selectionRevision++;
                            _error = null;
                          }),
                        ),
                      ],
                      if (_loadMoreError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.md),
                          child: _foodState(
                            context,
                            'More foods unavailable',
                            _loadMoreError!,
                            icon: Icons.cloud_off_outlined,
                            iconRole: AppIconRole.error,
                            action: TextButton(
                              onPressed: (_loadingMore || resultsBusy)
                                  ? null
                                  : () => unawaited(_loadMore()),
                              child: const Text('Retry'),
                            ),
                          ),
                        ),
                      if (_foods.length < _foodCount) ...[
                        const SizedBox(height: AppSpacing.md),
                        OutlinedButton.icon(
                          onPressed: (_loadingMore || resultsBusy)
                              ? null
                              : _loadMore,
                          icon: _loadingMore
                              ? const SizedBox.square(
                                  dimension: AppIconSizes.small,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const ExcludeSemantics(
                                  child: Icon(
                                    Icons.expand_more,
                                    size: AppIconSizes.standard,
                                  ),
                                ),
                          label: Text(
                            _loadingMore ? 'Loading…' : 'Load more foods',
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    const SectionHeader(
                      title: 'Meal details',
                      subtitle: 'Choose the meal category and enter the consumed amount.',
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (_selected != null || widget.existing != null) ...[
                      _SelectedFoodSummaryCard(
                        name:
                            _selected?.englishName ?? widget.existing!.foodName,
                        subtitle: _preservingOriginal
                            ? 'Existing entry keeps its saved nutrition snapshot'
                            : _selected?.nutrition == null
                            ? 'Nutrition unavailable'
                            : 'Selected food · ${_fmt(_selected!.nutrition!.caloriesKcal)} kcal per 100 g',
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    DropdownButtonFormField<MealType>(
                      initialValue: _mealType,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Meal'),
                      items: [
                        for (final meal in MealType.values)
                          DropdownMenuItem(
                            value: meal,
                            child: Text(
                              meal.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      selectedItemBuilder: (context) => [
                        for (final meal in MealType.values)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              meal.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) => value == null
                          ? null
                          : setState(() => _mealType = value),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _grams,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: const [
                        SingleDecimalTextInputFormatter(),
                      ],
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Consumed quantity (g)',
                        helperText: hasVisibleServings
                            ? 'Enter grams or choose a defined serving below.'
                            : 'Enter the consumed amount in grams.',
                        helperMaxLines: 2,
                      ),
                    ),
                    if (hasVisibleServings) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          for (final serving in _selected!.servings)
                            ActionChip(
                              label: Text(serving.label),
                              onPressed: () => setState(
                                () => _grams.text = _formatInitialGrams(
                                  serving.weightGrams,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (_preview != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      _NutritionPreviewCard(
                        title: _preservingOriginal
                            ? 'Saved snapshot · ${_formatInitialGrams(_weight!)} g'
                            : 'Nutrition preview · ${_formatInitialGrams(_weight!)} g',
                        nutrition: _preview!,
                      ),
                    ],
                    if (_selected?.nutrition == null && _selected != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Semantics(
                        container: true,
                        liveRegion: true,
                        label: 'This food is missing required nutrition values and cannot be logged.',
                        child: ExcludeSemantics(
                          child: AppCard(
                            color:
                                theme
                                    .extension<AppSemanticColors>()
                                    ?.warningContainer ??
                                colors.errorContainer,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.warning_amber_outlined,
                                  size: AppIconSizes.standard,
                                  color:
                                      theme
                                          .extension<AppSemanticColors>()
                                          ?.onWarningContainer ??
                                      colors.onErrorContainer,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    'This food is missing required nutrition values and cannot be logged.',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color:
                                          theme
                                              .extension<AppSemanticColors>()
                                              ?.onWarningContainer ??
                                          colors.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Semantics(
                        container: true,
                        liveRegion: true,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.errorContainer,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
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
                                    color: colors.onErrorContainer,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    _error!,
                                    style: theme.textTheme.bodyMedium?.copyWith(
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
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          AppSizes.buttonHeight,
                        ),
                      ),
                      onPressed: _saving || _originalLoading ? null : _save,
                      child: _saving
                          ? Semantics(
                              container: true,
                              liveRegion: true,
                              label: widget.existing == null
                                  ? 'Saving meal'
                                  : 'Saving changes',
                              child: const SizedBox.square(
                                dimension: AppIconSizes.standard,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : Text(
                              widget.existing == null
                                  ? 'Save meal'
                                  : 'Save changes',
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _mealContextIcon(MealType meal) => switch (meal) {
  MealType.breakfast => Icons.wb_sunny_outlined,
  MealType.lunch => Icons.lunch_dining_outlined,
  MealType.dinner => Icons.dinner_dining_outlined,
  MealType.snacks => Icons.cookie_outlined,
};

class _MealContextCard extends StatelessWidget {
  const _MealContextCard({required this.date, required this.mealType});

  final DateTime date;
  final MealType mealType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final hasExtensions =
        surfaces != null && theme.extension<AppSemanticColors>() != null;
    final accent = hasExtensions
        ? AppIconStyle.colorFor(context, AppIconRole.nutrition)
        : (theme.brightness == Brightness.light
              ? AppColors.deepCoral
              : colors.tertiary);
    final mealLabel = 'Meal · ${mealType.label}';
    final dateLabel =
        'Meal date · ${MaterialLocalizations.of(context).formatMediumDate(date)}';
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final iconWell = Container(
      width: AppSizes.compactIconWell,
      height: AppSizes.compactIconWell,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: hasExtensions
          ? FitTrackIcon(
              icon: _mealContextIcon(mealType),
              role: AppIconRole.nutrition,
              size: AppIconSizes.standard,
            )
          : Icon(
              _mealContextIcon(mealType),
              color: accent,
              size: AppIconSizes.standard,
            ),
    );

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          mealLabel,
          key: const Key('meal_entry_context_meal'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          dateLabel,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );

    return Semantics(
      container: true,
      label: '$mealLabel, $dateLabel',
      child: ExcludeSemantics(
        child: AppCard(
          color: surfaces?.raised ?? colors.surfaceContainerLow,
          padding: const EdgeInsets.all(AppSpacing.md),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 260 && textScale >= 1.6) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    iconWell,
                    const SizedBox(height: AppSpacing.sm),
                    details,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  iconWell,
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: details),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FoodSelectionCard extends StatelessWidget {
  const _FoodSelectionCard({
    required this.item,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final FoodItem item;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final categoryLabel = item.category.label;
    final nutrition = item.nutrition;
    final calorieLabel = nutrition == null
        ? null
        : '${_fmt(nutrition.caloriesKcal)} kcal';
    final borderColor = selected
        ? colors.primary
        : colors.outlineVariant.withValues(alpha: 0.6);
    final cardColor = selected
        ? (surfaces?.selected ?? colors.primaryContainer)
        : (surfaces?.base ?? colors.surface);
    final titleColor = selected ? colors.onPrimaryContainer : colors.onSurface;
    final secondaryColor = selected
        ? colors.onPrimaryContainer.withValues(alpha: 0.85)
        : colors.onSurfaceVariant;
    final calorieColor = selected ? colors.onPrimaryContainer : colors.primary;
    final semanticLabel = nutrition == null
        ? '${item.englishName}, $categoryLabel, Nutrition unavailable'
        : '${item.englishName}, $categoryLabel, Per 100 g, $calorieLabel';

    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      enabled: enabled,
      button: true,
      label: semanticLabel,
      onTap: enabled ? onTap : null,
      child: Card(
        key: Key('meal_entry_food_${item.id}'),
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        color: cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: borderColor, width: 1.5),
        ),
        child: InkWell(
          onTap: enabled ? onTap : null,
          excludeFromSemantics: true,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.6,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
                      child: Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: AppIconSizes.navigation,
                        color: selected
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm + AppSpacing.xs),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.englishName,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          if (nutrition == null)
                            Text(
                              '$categoryLabel · Nutrition unavailable',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: secondaryColor,
                              ),
                            )
                          else
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '$categoryLabel · Per 100 g',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: secondaryColor,
                                  ),
                                ),
                                Text(
                                  calorieLabel!,
                                  style: AppTypography.metricSmall(
                                    theme.brightness,
                                  ).copyWith(color: calorieColor),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _foodState(
  BuildContext context,
  String title,
  String message, {
  required IconData icon,
  required AppIconRole iconRole,
  Widget? action,
}) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final surfaces = theme.extension<AppSurfaceColors>();
  final hasExtensions =
      surfaces != null && theme.extension<AppSemanticColors>() != null;
  final accent = hasExtensions
      ? AppIconStyle.colorFor(context, iconRole)
      : switch (iconRole) {
          AppIconRole.error => colors.error,
          AppIconRole.nutrition =>
            theme.brightness == Brightness.light
                ? AppColors.deepCoral
                : colors.tertiary,
          _ => colors.onSurfaceVariant,
        };
  final textScale = MediaQuery.textScalerOf(context).scale(1);

  final iconWell = Container(
    width: AppSizes.compactIconWell,
    height: AppSizes.compactIconWell,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: accent.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(AppRadii.control),
    ),
    child: hasExtensions
        ? FitTrackIcon(icon: icon, role: iconRole, size: AppIconSizes.standard)
        : Icon(icon, color: accent, size: AppIconSizes.standard),
  );

  final details = Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: theme.textTheme.titleMedium),
      const SizedBox(height: AppSpacing.xs),
      Text(
        message,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
    ],
  );

  final semanticLabel = message.startsWith(title)
      ? message
      : '$title. $message';
  final announcement = Semantics(
    container: true,
    liveRegion: true,
    label: semanticLabel,
    child: ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 260 && textScale >= 1.6) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                iconWell,
                const SizedBox(height: AppSpacing.sm),
                details,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              iconWell,
              const SizedBox(width: AppSpacing.md),
              Expanded(child: details),
            ],
          );
        },
      ),
    ),
  );

  return AppCard(
    color: surfaces?.raised ?? colors.surfaceContainerLow,
    padding: const EdgeInsets.all(AppSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        announcement,
        if (action != null) ...[
          const SizedBox(height: AppSpacing.md),
          Align(alignment: AlignmentDirectional.centerEnd, child: action),
        ],
      ],
    ),
  );
}

String _fmt(double? value) =>
    value == null ? 'Not reported' : value.toStringAsFixed(1);

({IconData icon, AppIconRole iconRole, String title, String message})
_foodLoadFailureCopy(Object error) {
  if (error is FoodLookupException) {
    return switch (error.kind) {
      FoodLookupFailureKind.serviceUnavailable => (
        icon: Icons.cloud_off_outlined,
        iconRole: AppIconRole.error,
        title: 'Food service is unavailable',
        message: 'Your custom foods cannot be reached right now. Try again.',
      ),
      FoodLookupFailureKind.unauthenticated => (
        icon: Icons.lock_outline,
        iconRole: AppIconRole.warning,
        title: 'Sign in required',
        message: 'Sign in to view and select your custom foods, then retry.',
      ),
      FoodLookupFailureKind.permissionDenied => (
        icon: Icons.block_outlined,
        iconRole: AppIconRole.error,
        title: 'Access unavailable',
        message: 'You do not have permission to view these custom foods.',
      ),
      FoodLookupFailureKind.unavailable => (
        icon: Icons.cloud_off_outlined,
        iconRole: AppIconRole.error,
        title: 'Foods could not be loaded',
        message: 'Check your connection or sign-in, then try again.',
      ),
    };
  }
  return (
    icon: Icons.cloud_off_outlined,
    iconRole: AppIconRole.error,
    title: 'Foods could not be loaded',
    message: 'Check your connection or sign-in, then try again.',
  );
}

String _mealError(MealRepositoryFailureKind kind) => switch (kind) {
  MealRepositoryFailureKind.conflict =>
    'This meal changed elsewhere. Reload the latest entry before saving.',
  MealRepositoryFailureKind.notFound => 'This meal entry no longer exists.',
  MealRepositoryFailureKind.unauthenticated => 'Sign in to log meals.',
  MealRepositoryFailureKind.permissionDenied ||
  MealRepositoryFailureKind.ownershipMismatch =>
    'You do not have access to this meal entry.',
  MealRepositoryFailureKind.invalidData =>
    'The meal entry is invalid. Review the values and try again.',
  MealRepositoryFailureKind.unavailable ||
  MealRepositoryFailureKind.unexpected =>
    'Meal could not be saved. Your changes are still here; try again.',
};

class _SelectedFoodSummaryCard extends StatelessWidget {
  const _SelectedFoodSummaryCard({required this.name, required this.subtitle});

  final String name;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final hasExtensions =
        surfaces != null && theme.extension<AppSemanticColors>() != null;
    final accent = hasExtensions
        ? AppIconStyle.colorFor(context, AppIconRole.nutrition)
        : (theme.brightness == Brightness.light
              ? AppColors.deepCoral
              : colors.tertiary);
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final iconWell = Container(
      width: AppSizes.compactIconWell,
      height: AppSizes.compactIconWell,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: hasExtensions
          ? const FitTrackIcon(
              icon: Icons.restaurant_outlined,
              role: AppIconRole.nutrition,
              size: AppIconSizes.standard,
            )
          : Icon(
              Icons.restaurant_outlined,
              color: accent,
              size: AppIconSizes.standard,
            ),
    );

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );

    return Semantics(
      container: true,
      label: '$name, $subtitle',
      child: ExcludeSemantics(
        child: AppCard(
          color: surfaces?.raised ?? colors.surfaceContainerLow,
          padding: const EdgeInsets.all(AppSpacing.md),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 260 && textScale >= 1.6) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    iconWell,
                    const SizedBox(height: AppSpacing.sm),
                    details,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  iconWell,
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: details),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _NutritionPreviewCard extends StatelessWidget {
  const _NutritionPreviewCard({required this.title, required this.nutrition});

  final String title;
  final FoodNutrition nutrition;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final hasExtensions =
        surfaces != null && theme.extension<AppSemanticColors>() != null;
    final fatAccent = hasExtensions
        ? AppIconStyle.colorFor(context, AppIconRole.nutrition)
        : (theme.brightness == Brightness.light
              ? AppColors.deepCoral
              : colors.tertiary);
    final caloriesText = nutrition.caloriesKcal == null
        ? 'Not reported'
        : '${_fmt(nutrition.caloriesKcal)} kcal';

    return AppCard(
      color: surfaces?.raised ?? colors.surfaceContainerLow,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            header: true,
            label: title,
            child: ExcludeSemantics(
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            container: true,
            label: 'Calories $caloriesText',
            child: ExcludeSemantics(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm + AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.local_fire_department_outlined,
                          size: AppIconSizes.standard,
                          color: colors.onPrimaryContainer,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          'Calories',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      caloriesText,
                      style: AppTypography.metricCompact(theme.brightness)
                          .copyWith(color: colors.onPrimaryContainer),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              _PreviewValue(
                label: 'Protein',
                value: nutrition.proteinG,
                unit: 'g',
                accentColor: AppColors.dataBlueOf(theme.brightness),
              ),
              _PreviewValue(
                label: 'Carbs',
                value: nutrition.carbohydratesG,
                unit: 'g',
                accentColor: colors.secondary,
              ),
              _PreviewValue(
                label: 'Fat',
                value: nutrition.fatG,
                unit: 'g',
                accentColor: fatAccent,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PreviewValue extends StatelessWidget {
  const _PreviewValue({
    required this.label,
    required this.value,
    required this.unit,
    required this.accentColor,
  });
  final String label;
  final double? value;
  final String unit;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final displayed = value == null ? 'Not reported' : '${_fmt(value)} $unit';
    return Semantics(
      container: true,
      label: '$label $displayed',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + AppSpacing.xs,
              vertical: AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: AppSpacing.sm,
                      height: AppSpacing.sm,
                      decoration: BoxDecoration(
                        color: accentColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs / 2),
                Text(
                  displayed,
                  style: AppTypography.metricSmall(theme.brightness),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
