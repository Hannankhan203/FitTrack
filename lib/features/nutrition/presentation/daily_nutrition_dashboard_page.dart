import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/storage/owner_scoped_json_cache.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/cached_data_banner.dart';
import '../../../shared/widgets/feature_surface.dart';
import '../../../shared/widgets/fit_track_animated_progress.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';

import '../../../shared/widgets/section_header.dart';
import '../../progress/domain/goal_completion_analytics.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../data/local_nutrition_cache.dart';
import '../domain/daily_nutrition_summary.dart';
import '../domain/meal_entry.dart';
import '../domain/meal_repository.dart';
import '../domain/nutrition_goals.dart';
import '../domain/nutrition_goals_repository.dart';
import 'nutrition_goals_page.dart';

class DailyNutritionDashboardPage extends StatefulWidget {
  const DailyNutritionDashboardPage({
    required this.date,
    required this.onDateChanged,
    required this.mealRepository,
    required this.goalsRepository,
    required this.onViewMeals,
    this.cache,
    this.refreshVersion = 0,
    this.sectionSwitcher,
    this.pageHeading,
    this.visible = true,
    this.clock,
    super.key,
  });
  final DateTime date;
  final ValueChanged<DateTime> onDateChanged;
  final MealRepository? mealRepository;
  final NutritionGoalsRepository? goalsRepository;
  final VoidCallback onViewMeals;
  final LocalNutritionCache? cache;
  final int refreshVersion;
  final Widget? sectionSwitcher;
  final Widget? pageHeading;
  final bool visible;
  final DateTime Function()? clock;

  @override
  State<DailyNutritionDashboardPage> createState() =>
      _DailyNutritionDashboardPageState();
}

class _NutritionDashboardData {
  const _NutritionDashboardData(
    this.date,
    this.meals,
    this.goals, {
    this.ownerUserId,
    this.summary,
    this.summaryFromCache = false,
    this.summaryCachedAt,
    this.goalsFromCache = false,
    this.goalsCachedAt,
  });
  final DateTime? date;
  final String? ownerUserId;
  final MealRepositoryResult<List<MealEntry>>? meals;
  final NutritionGoalsResult<NutritionGoals?>? goals;
  final DailyNutritionSummary? summary;
  final bool summaryFromCache;
  final DateTime? summaryCachedAt;
  final bool goalsFromCache;
  final DateTime? goalsCachedAt;
}

class _DailyNutritionDashboardPageState
    extends State<DailyNutritionDashboardPage> {
  static final DateTime _earliestDate = DateTime.utc(1900);

  late DateTime _date = stepsCalendarDate(widget.date);
  int _generation = 0;
  bool _hasLoadedOnce = false;
  late Future<_NutritionDashboardData> _data;
  _NutritionDashboardData? _lastData;
  NutritionGoalsResult<NutritionGoals?>? _lastGoalsResult;
  LocalNutritionCache? _defaultCache;
  String? _knownOwner;

  LocalNutritionCache get _cache =>
      widget.cache ?? (_defaultCache ??= LocalNutritionCache(clock: _now));

  DateTime _now() => (widget.clock ?? DateTime.now)();
  DateTime _today() => stepsCalendarDate(_now());

  String? _resolveOwner() {
    final mealOwner = widget.mealRepository?.currentUserId;
    final goalsOwner = widget.goalsRepository?.currentUserId;
    if (mealOwner != null &&
        goalsOwner != null &&
        !OwnerScopedJsonCache.sameOwner(mealOwner, goalsOwner)) {
      return null;
    }
    return mealOwner ?? goalsOwner;
  }

  static bool _isTransientMealsFailure(MealRepositoryFailureKind kind) =>
      kind == MealRepositoryFailureKind.unavailable ||
      kind == MealRepositoryFailureKind.unexpected;

  static bool _isTransientGoalsFailure(NutritionGoalsFailureKind kind) =>
      kind == NutritionGoalsFailureKind.unavailable ||
      kind == NutritionGoalsFailureKind.unexpected;

  static bool _isAuthoritativeMealResetFailure(
    MealRepositoryFailureKind kind,
  ) =>
      kind == MealRepositoryFailureKind.unauthenticated ||
      kind == MealRepositoryFailureKind.ownershipMismatch ||
      kind == MealRepositoryFailureKind.permissionDenied;

  static bool _isAuthoritativeGoalsResetFailure(
    NutritionGoalsFailureKind kind,
  ) =>
      kind == NutritionGoalsFailureKind.unauthenticated ||
      kind == NutritionGoalsFailureKind.ownershipMismatch ||
      kind == NutritionGoalsFailureKind.permissionDenied;

  @override
  void initState() {
    super.initState();
    _knownOwner = _resolveOwner();
    _data = _load(_date);
  }

  @override
  void didUpdateWidget(DailyNutritionDashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dateChanged =
        stepsCalendarDate(oldWidget.date) != stepsCalendarDate(widget.date);
    final mealRepoChanged = oldWidget.mealRepository != widget.mealRepository;
    final goalsRepoChanged =
        oldWidget.goalsRepository != widget.goalsRepository;
    final nextOwner = _resolveOwner();
    final ownerChanged = !OwnerScopedJsonCache.sameOwner(nextOwner, _knownOwner);
    if (mealRepoChanged || goalsRepoChanged || ownerChanged) {
      _knownOwner = nextOwner;
      _lastGoalsResult = null;
      _lastData = null;
      _hasLoadedOnce = false;
    } else if (dateChanged) {
      _lastData = null;
    }
    if (dateChanged) {
      _date = stepsCalendarDate(widget.date);
      _data = _load(_date);
    } else if (mealRepoChanged ||
        goalsRepoChanged ||
        ownerChanged ||
        oldWidget.refreshVersion != widget.refreshVersion) {
      _data = _load(_date);
    }
  }

  Future<_NutritionDashboardData> _load(DateTime date) async {
    final generation = ++_generation;
    final owner = _resolveOwner();
    _knownOwner = owner;

    Future<MealRepositoryResult<List<MealEntry>>> loadMealsSafe() async {
      try {
        return await _loadAllMeals(date);
      } on Object {
        return const MealRepositoryFailure(
          MealRepositoryFailureKind.unexpected,
        );
      }
    }

    Future<NutritionGoalsResult<NutritionGoals?>> loadGoalsSafe() async {
      final repository = widget.goalsRepository;
      if (repository == null) {
        return const NutritionGoalsFailure<NutritionGoals?>(
          NutritionGoalsFailureKind.unauthenticated,
        );
      }
      try {
        return await repository.loadCurrent();
      } on Object {
        return const NutritionGoalsFailure<NutritionGoals?>(
          NutritionGoalsFailureKind.unexpected,
        );
      }
    }

    final results = await Future.wait<Object>([
      loadMealsSafe(),
      loadGoalsSafe(),
    ]);
    // FutureBuilder also guards inactive futures; this generation documents
    // and enforces that a stale date load is never adopted by this State.
    if (!mounted || generation != _generation) {
      return const _NutritionDashboardData(null, null, null);
    }
    final currentOwner = _resolveOwner();
    if (!OwnerScopedJsonCache.sameOwner(currentOwner, owner)) {
      _lastGoalsResult = null;
      _lastData = null;
      return const _NutritionDashboardData(
        null,
        MealRepositoryFailure(MealRepositoryFailureKind.ownershipMismatch),
        NutritionGoalsFailure(NutritionGoalsFailureKind.ownershipMismatch),
      );
    }

    final mealResult = results[0] as MealRepositoryResult<List<MealEntry>>;
    var goalsResult = results[1] as NutritionGoalsResult<NutritionGoals?>;

    DailyNutritionSummary? summary;
    var summaryFromCache = false;
    DateTime? summaryCachedAt;
    if (mealResult is MealRepositorySuccess<List<MealEntry>>) {
      final validOwner =
          owner == null ||
          mealResult.value.every(
            (entry) =>
                OwnerScopedJsonCache.sameOwner(entry.ownerUserId, owner),
          );
      if (validOwner) {
        summary = DailyNutritionSummary.calculate(date, mealResult.value);
        if (owner != null) {
          unawaited(
            _cache.writeDailySummary(
              owner,
              summary: summary,
              cachedAt: _now(),
            ),
          );
        }
      }
    } else {
      final failureKind = (mealResult as MealRepositoryFailure<List<MealEntry>>)
          .kind;
      if (owner != null && _isTransientMealsFailure(failureKind)) {
        final cached = await _cache.readDailySummary(owner, date: date);
        if (!mounted || generation != _generation) {
          return const _NutritionDashboardData(null, null, null);
        }
        if (!OwnerScopedJsonCache.sameOwner(_resolveOwner(), owner)) {
          _lastGoalsResult = null;
          _lastData = null;
          return const _NutritionDashboardData(
            null,
            MealRepositoryFailure(MealRepositoryFailureKind.ownershipMismatch),
            NutritionGoalsFailure(NutritionGoalsFailureKind.ownershipMismatch),
          );
        }
        if (cached != null) {
          summary = cached.value;
          summaryFromCache = true;
          summaryCachedAt = cached.cachedAt;
        }
      } else if (_isAuthoritativeMealResetFailure(failureKind)) {
        _lastData = null;
      }
    }

    var goalsFromCache = false;
    DateTime? goalsCachedAt;
    if (goalsResult is NutritionGoalsSuccess<NutritionGoals?>) {
      final value = goalsResult.value;
      if (owner != null &&
          (value == null ||
              OwnerScopedJsonCache.sameOwner(value.userId, owner))) {
        unawaited(_cache.writeGoals(owner, goals: value, cachedAt: _now()));
      }
    } else {
      final failureKind =
          (goalsResult as NutritionGoalsFailure<NutritionGoals?>).kind;
      if (owner != null && _isTransientGoalsFailure(failureKind)) {
        final cachedGoals = await _cache.readGoals(owner);
        if (!mounted || generation != _generation) {
          return const _NutritionDashboardData(null, null, null);
        }
        if (!OwnerScopedJsonCache.sameOwner(_resolveOwner(), owner)) {
          _lastGoalsResult = null;
          _lastData = null;
          return const _NutritionDashboardData(
            null,
            MealRepositoryFailure(MealRepositoryFailureKind.ownershipMismatch),
            NutritionGoalsFailure(NutritionGoalsFailureKind.ownershipMismatch),
          );
        }
        if (cachedGoals != null) {
          goalsResult = NutritionGoalsSuccess<NutritionGoals?>(
            cachedGoals.value,
          );
          goalsFromCache = true;
          goalsCachedAt = cachedGoals.cachedAt;
        }
      } else if (_isAuthoritativeGoalsResetFailure(failureKind)) {
        _lastGoalsResult = null;
      }
    }

    final resolved = _NutritionDashboardData(
      date,
      mealResult,
      goalsResult,
      ownerUserId: owner,
      summary: summary,
      summaryFromCache: summaryFromCache,
      summaryCachedAt: summaryCachedAt,
      goalsFromCache: goalsFromCache,
      goalsCachedAt: goalsCachedAt,
    );
    _hasLoadedOnce = true;
    _lastGoalsResult = resolved.goals;
    _lastData = resolved;
    return resolved;
  }

  Future<MealRepositoryResult<List<MealEntry>>> _loadAllMeals(
    DateTime date,
  ) async {
    final repository = widget.mealRepository;
    if (repository == null) {
      return const MealRepositoryFailure(MealRepositoryFailureKind.unavailable);
    }
    final all = <MealEntry>[];
    MealEntry? before;
    // Each request is bounded. The ceiling protects memory if an account has
    // an unusually high number of rows for one day.
    for (var pageIndex = 0; pageIndex < 1000; pageIndex++) {
      final result = await repository.listHistory(
        from: date,
        through: date,
        before: before,
        limit: 100,
      );
      if (result is MealRepositoryFailure<List<MealEntry>>) return result;
      final page = (result as MealRepositorySuccess<List<MealEntry>>).value;
      all.addAll(page);
      if (page.length < 100) return MealRepositorySuccess(all);
      if (page.last.id == before?.id) {
        return const MealRepositoryFailure(
          MealRepositoryFailureKind.unexpected,
        );
      }
      before = page.last;
    }
    return const MealRepositoryFailure(MealRepositoryFailureKind.invalidData);
  }

  void _setDate(DateTime date) {
    final today = _today();
    final next = stepsCalendarDate(date);
    if (next.isBefore(_earliestDate) || next.isAfter(today)) return;
    widget.onDateChanged(next);
  }

  Future<void> _pickDate() async {
    final today = _today();
    final initialCarrier = _date.isBefore(_earliestDate)
        ? _earliestDate
        : (_date.isAfter(today) ? today : _date);
    final date = await showDatePicker(
      context: context,
      initialDate: localCalendarDate(initialCarrier),
      firstDate: localCalendarDate(_earliestDate),
      lastDate: localCalendarDate(today),
    );
    if (date != null && mounted) _setDate(date);
  }

  Future<void> _editGoals() async {
    final goalsRepository = widget.goalsRepository;
    final mealRepository = widget.mealRepository;
    final saved = await Navigator.of(context).push<NutritionGoals?>(
      MaterialPageRoute<NutritionGoals?>(
        builder: (_) => NutritionGoalsPage(repository: goalsRepository),
      ),
    );
    if (!mounted ||
        saved == null ||
        goalsRepository == null ||
        !identical(widget.goalsRepository, goalsRepository) ||
        !identical(widget.mealRepository, mealRepository) ||
        !OwnerScopedJsonCache.sameOwner(
          goalsRepository.currentUserId,
          saved.userId,
        )) {
      return;
    }
    await _cache.writeGoals(saved.userId, goals: saved, cachedAt: _now());
    if (!mounted) return;
    _refresh();
  }

  void _refresh() {
    final future = _load(_date);
    setState(() {
      _data = future;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_NutritionDashboardData>(
    future: _data,
    builder: (context, snapshot) {
      final currentOwner = _resolveOwner();
      final isLoading = snapshot.connectionState != ConnectionState.done;
      final rawData = isLoading ? _lastData : (snapshot.data ?? _lastData);
      final data =
          rawData != null &&
              rawData.date == _date &&
              OwnerScopedJsonCache.sameOwner(rawData.ownerUserId, currentOwner)
          ? rawData
          : null;
      final isInitialLoading = isLoading && data == null && !_hasLoadedOnce;
      final isDateSwitching = isLoading && data == null && _hasLoadedOnce;
      final isRefreshing = isLoading && data != null;
      final meals = data?.meals;
      final cachedOrLiveSummary = data?.summary;
      final mealFailedWithoutCache =
          cachedOrLiveSummary == null &&
          meals is MealRepositoryFailure<List<MealEntry>>;
      final goalsResult = data?.goals;
      final effectiveGoalsResult = isLoading
          ? _lastGoalsResult
          : (goalsResult ?? _lastGoalsResult);
      final entries = meals is MealRepositorySuccess<List<MealEntry>>
          ? meals.value
          : const <MealEntry>[];
      final summary =
          cachedOrLiveSummary ??
          DailyNutritionSummary.calculate(_date, entries);
      final summaryFromCache = data?.summaryFromCache ?? false;
      final goalsFromCache = data?.goalsFromCache ?? false;
      final hasCachedData = summaryFromCache || goalsFromCache;
      final cachedTimestamps = <DateTime>[
        if (summaryFromCache && data?.summaryCachedAt != null)
          data!.summaryCachedAt!,
        if (goalsFromCache && data?.goalsCachedAt != null) data!.goalsCachedAt!,
      ]..sort();
      final bannerCachedAt = cachedTimestamps.isNotEmpty
          ? cachedTimestamps.first
          : _now();
      final goals = goalsResult is NutritionGoalsSuccess<NutritionGoals?>
          ? goalsResult.value
          : null;
      final theme = Theme.of(context);
      final today = _today();
      final isToday =
          _date.year == today.year &&
          _date.month == today.month &&
          _date.day == today.day;
      final isEarliest =
          _date.year <= 1900 && _date.month == 1 && _date.day == 1;
      final goalsActionLabel = switch (effectiveGoalsResult) {
        null => 'Daily goals',
        NutritionGoalsFailure<NutritionGoals?>() => 'Manage daily goals',
        NutritionGoalsSuccess<NutritionGoals?>(:final value) =>
          value == null ? 'Set daily goals' : 'Edit daily goals',
      };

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
              if (widget.sectionSwitcher != null) ...[
                _constrainDashboardWidth(widget.sectionSwitcher!),
                const SizedBox(height: AppSpacing.md),
              ],
              if (widget.pageHeading != null) ...[
                _constrainDashboardWidth(widget.pageHeading!),
                const SizedBox(height: AppSpacing.md),
              ],
              _constrainDashboardWidth(
                _DailyNutritionDateCard(
                  date: _date,
                  isToday: isToday,
                  isEarliest: isEarliest,
                  goalsActionLabel: goalsActionLabel,
                  onPreviousDay: () => _setDate(
                    DateTime.utc(_date.year, _date.month, _date.day - 1),
                  ),
                  onNextDay: () => _setDate(
                    DateTime.utc(_date.year, _date.month, _date.day + 1),
                  ),
                  onPickDate: _pickDate,
                  onEditGoals: _editGoals,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (isInitialLoading)
                _constrainDashboardWidth(
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                    child: Center(
                      child: AppLoadingIndicator(
                        key: Key('daily_nutrition_loading_indicator'),
                        message: 'Loading daily nutrition…',
                        presentation: LoadingPresentation.section,
                      ),
                    ),
                  ),
                )
              else if (isDateSwitching) ...[
                _constrainDashboardWidth(
                  const Padding(
                    padding: EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AppLoadingIndicator(
                        key: Key('daily_nutrition_refresh_indicator'),
                        message: 'Loading selected date…',
                        presentation: LoadingPresentation.inline,
                      ),
                    ),
                  ),
                ),
                _constrainDashboardWidth(
                  SectionHeader(
                    title: 'Daily energy',
                    subtitle:
                        'Your logged intake compared with your daily goal.',
                    leading: const FitTrackIcon(
                      icon: Icons.local_fire_department_outlined,
                      role: AppIconRole.nutrition,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                _constrainDashboardWidth(
                  const _DateSwitchCaloriesPlaceholder(),
                ),
                const SizedBox(height: AppSpacing.lg),
                _constrainDashboardWidth(
                  SectionHeader(
                    title: 'Macronutrients',
                    subtitle:
                        'Logged protein, carbs, and fat against your targets.',
                    leading: const FitTrackIcon(
                      icon: Icons.donut_large_outlined,
                      role: AppIconRole.progress,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                _constrainDashboardWidth(const _DateSwitchMacroPlaceholder()),
                const SizedBox(height: AppSpacing.lg),
                _constrainDashboardWidth(
                  SectionHeader(
                    title: 'Meal breakdown',
                    subtitle: 'Loading entries for this date…',
                    leading: const FitTrackIcon(
                      icon: Icons.restaurant_outlined,
                      role: AppIconRole.nutrition,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                _constrainDashboardWidth(
                  const _DateSwitchBreakdownPlaceholder(),
                ),
                const SizedBox(height: AppSpacing.md),
                _constrainDashboardWidth(
                  FilledButton.tonalIcon(
                    onPressed: widget.onViewMeals,
                    icon: const Icon(Icons.add),
                    label: const Text('View meals and log food'),
                  ),
                ),
              ] else ...[
                if (isRefreshing) ...[
                  _constrainDashboardWidth(
                    const Padding(
                      padding: EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: AppLoadingIndicator(
                          key: Key('daily_nutrition_refresh_indicator'),
                          message: 'Refreshing daily nutrition…',
                          presentation: LoadingPresentation.inline,
                        ),
                      ),
                    ),
                  ),
                ],
                if (hasCachedData) ...[
                  _constrainDashboardWidth(
                    CachedDataBanner(
                      key: const Key('daily_nutrition_cached_banner'),
                      cachedAt: bannerCachedAt,
                      detail: summaryFromCache && goalsFromCache
                          ? 'Nutrition summary and daily goals'
                          : summaryFromCache
                          ? 'Daily nutrition summary'
                          : 'Saved daily nutrition goals',
                      retryKey: const Key('daily_nutrition_cached_retry'),
                      onRetry: isLoading ? null : _refresh,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                if (mealFailedWithoutCache) ...[
                  _constrainDashboardWidth(
                    _errorCard(
                      context,
                      'Meal data is unavailable',
                      'The dashboard could not load meals for this date.',
                      _refresh,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                if (goalsResult is NutritionGoalsFailure<NutritionGoals?>) ...[
                  _constrainDashboardWidth(
                    _errorCard(
                      context,
                      'Daily goals could not be loaded',
                      'Consumed totals are still shown. Retry to load your saved targets.',
                      _refresh,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (mealFailedWithoutCache)
                  _constrainDashboardWidth(
                    const AppCard(
                      child: Text(
                        'Daily totals and meal breakdown are unavailable until meal data loads.',
                      ),
                    ),
                  )
                else ...[
                  _constrainDashboardWidth(
                    SectionHeader(
                      title: 'Daily energy',
                      subtitle:
                          'Your logged intake compared with your daily goal.',
                      leading: const FitTrackIcon(
                        icon: Icons.local_fire_department_outlined,
                        role: AppIconRole.nutrition,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  KeyedSubtree(
                    key: const ValueKey('daily_nutrition_calories_card_slot'),
                    child: _constrainDashboardWidth(
                      _CaloriesProgressCard(
                        date: _date,
                        consumed: summary.caloriesKcal,
                        target: goals?.dailyCaloriesKcal,
                        targetAvailable:
                            goalsResult
                                is NutritionGoalsSuccess<NutritionGoals?>,
                        hasEntries: summary.entryCount > 0,
                        visible: widget.visible,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _constrainDashboardWidth(
                    SectionHeader(
                      title: 'Macronutrients',
                      subtitle: 'Logged protein, carbs, and fat against your targets.',
                      leading: const FitTrackIcon(
                        icon: Icons.donut_large_outlined,
                        role: AppIconRole.progress,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  KeyedSubtree(
                    key: const ValueKey('daily_nutrition_macros_card_slot'),
                    child: _constrainDashboardWidth(
                      _MacroSummaryCard(
                        date: _date,
                        values: [
                          _MacroValue(
                            title: 'Protein',
                            metric: DailyProgressGoalMetric.protein,
                            icon: Icons.bolt_outlined,
                            consumed: summary.proteinG,
                            target: goals?.dailyProteinG,
                            targetAvailable:
                                goalsResult
                                    is NutritionGoalsSuccess<NutritionGoals?>,
                            hasEntries: summary.entryCount > 0,
                            color: AppColors.dataBlueOf(theme.brightness),
                          ),
                          _MacroValue(
                            title: 'Carbohydrates',
                            metric: DailyProgressGoalMetric.carbohydrates,
                            icon: Icons.grain_outlined,
                            consumed: summary.carbohydratesG,
                            target: goals?.dailyCarbohydratesG,
                            targetAvailable:
                                goalsResult
                                    is NutritionGoalsSuccess<NutritionGoals?>,
                            hasEntries: summary.entryCount > 0,
                            color: theme.colorScheme.secondary,
                          ),
                          _MacroValue(
                            title: 'Fat',
                            metric: DailyProgressGoalMetric.fat,
                            icon: Icons.water_drop_outlined,
                            consumed: summary.fatG,
                            target: goals?.dailyFatG,
                            targetAvailable:
                                goalsResult
                                    is NutritionGoalsSuccess<NutritionGoals?>,
                            hasEntries: summary.entryCount > 0,
                            color: AppIconStyle.colorFor(
                              context,
                              AppIconRole.nutrition,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (summary.entryCount == 0) ...[
                    const SizedBox(height: AppSpacing.md),
                    _constrainDashboardWidth(
                      _EmptyMealsCard(onLogMeal: widget.onViewMeals),
                    ),
                  ] else ...[
                    const SizedBox(height: AppSpacing.lg),
                    _constrainDashboardWidth(
                      SectionHeader(
                        title: 'Meal breakdown',
                        subtitle:
                            '${summary.entryCount} ${summary.entryCount == 1 ? 'entry' : 'entries'} across your day',
                        leading: const FitTrackIcon(
                          icon: Icons.restaurant_outlined,
                          role: AppIconRole.nutrition,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _constrainDashboardWidth(
                      _MealBreakdownCard(
                        counts: summary.mealCounts,
                        calories: summary.mealCalories,
                        onTap: widget.onViewMeals,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _constrainDashboardWidth(
                      FilledButton.tonalIcon(
                        onPressed: widget.onViewMeals,
                        icon: const Icon(Icons.add),
                        label: const Text('View meals and log food'),
                      ),
                    ),
                  ],
                ],
              ],
            ],
          );
        },
      );
    },
  );
}

class _DailyNutritionDateCard extends StatelessWidget {
  const _DailyNutritionDateCard({
    required this.date,
    required this.isToday,
    required this.isEarliest,
    required this.goalsActionLabel,
    required this.onPreviousDay,
    required this.onNextDay,
    required this.onPickDate,
    required this.onEditGoals,
  });

  final DateTime date;
  final bool isToday;
  final bool isEarliest;
  final String goalsActionLabel;
  final VoidCallback onPreviousDay;
  final VoidCallback onNextDay;
  final VoidCallback onPickDate;
  final VoidCallback onEditGoals;

  static double _measureWidth(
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final formattedDate = MaterialLocalizations.of(context)
        .formatMediumDate(date);
    final primaryLabel = isToday ? 'Today' : formattedDate;
    final subtitleLabel = isToday ? formattedDate : 'Selected date';
    final fallbackTextTheme = AppTypography.textTheme(theme.brightness);
    final titleStyle =
        theme.textTheme.titleLarge ?? fallbackTextTheme.titleLarge!;
    final subtitleStyle =
        (isToday ? theme.textTheme.bodyMedium : theme.textTheme.bodySmall)
            ?.copyWith(color: colors.onSurfaceVariant) ??
        fallbackTextTheme.bodyMedium!.copyWith(color: colors.onSurfaceVariant);
    final buttonLabelStyle =
        theme.textTheme.labelLarge ?? fallbackTextTheme.labelLarge!;

    final dateHeadingLabel = isToday
        ? 'Today, $formattedDate'
        : '$formattedDate, selected date';
    final dateSummary = Semantics(
      key: const Key('daily_nutrition_date_summary'),
      container: true,
      header: true,
      label: dateHeadingLabel,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(primaryLabel, style: titleStyle),
            const SizedBox(height: AppSpacing.xs),
            Text(
              subtitleLabel,
              key: const Key('daily_nutrition_date_subtitle'),
              style: subtitleStyle,
            ),
          ],
        ),
      ),
    );

    const goalButtonHorizontalPadding = AppSpacing.sm + AppSpacing.xs;
    final goalAction = Semantics(
      hint: 'Account-level targets that apply to every day',
      child: Tooltip(
        message: 'Daily goals apply to every day',
        excludeFromSemantics: true,
        child: OutlinedButton.icon(
          key: const Key('daily_nutrition_goals_action'),
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.onSurface,
            side: BorderSide(color: colors.outlineVariant),
            minimumSize: const Size(
              AppSizes.minimumTapTarget,
              AppSizes.compactIconWell,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: goalButtonHorizontalPadding,
              vertical: AppSpacing.sm,
            ),
            tapTargetSize: MaterialTapTargetSize.padded,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.compact),
            ),
          ),
          onPressed: onEditGoals,
          icon: const Icon(Icons.tune, size: AppIconSizes.standard),
          label: Text(goalsActionLabel),
        ),
      ),
    );

    final previousButton = IconButton(
      key: const Key('daily_nutrition_previous_day'),
      tooltip: 'Previous day',
      onPressed: isEarliest ? null : onPreviousDay,
      icon: const Icon(Icons.chevron_left),
    );

    final nextButton = IconButton(
      key: const Key('daily_nutrition_next_day'),
      tooltip: 'Next day',
      onPressed: isToday ? null : onNextDay,
      icon: const Icon(Icons.chevron_right),
    );

    final chooseDateButton = TextButton.icon(
      key: const Key('daily_nutrition_choose_date'),
      style: TextButton.styleFrom(
        foregroundColor: colors.primary,
        minimumSize: const Size(
          AppSizes.minimumTapTarget,
          AppSizes.minimumTapTarget,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
      ),
      onPressed: onPickDate,
      icon: const Icon(
        Icons.calendar_month_outlined,
        size: AppIconSizes.standard,
      ),
      label: const Text('Choose date', textAlign: TextAlign.center),
    );

    final dateWidth = math.max(
      _measureWidth(primaryLabel, titleStyle, textDirection, textScaler),
      _measureWidth(subtitleLabel, subtitleStyle, textDirection, textScaler),
    );
    final estimatedGoalButtonWidth = math.max(
      _measureWidth(
            goalsActionLabel,
            buttonLabelStyle,
            textDirection,
            textScaler,
          ) +
          AppIconSizes.standard +
          AppSpacing.sm +
          goalButtonHorizontalPadding * 2 +
          AppSpacing.sm,
      AppSizes.minimumTapTarget,
    );
    final estimatedChooseButtonWidth = math.max(
      _measureWidth(
            'Choose date',
            buttonLabelStyle,
            textDirection,
            textScaler,
          ) +
          AppIconSizes.standard +
          AppSpacing.sm +
          AppSpacing.sm * 2 +
          AppSpacing.sm,
      AppSizes.minimumTapTarget,
    );

    return AppCard(
      key: const Key('daily_nutrition_date_card'),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final fitsInline =
                  textScaler.scale(1) < 1.6 &&
                  dateWidth + AppSpacing.md + estimatedGoalButtonWidth <=
                      constraints.maxWidth;
              if (fitsInline) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: dateSummary),
                    const SizedBox(width: AppSpacing.md),
                    goalAction,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  dateSummary,
                  const SizedBox(height: AppSpacing.sm),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: goalAction,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          Divider(
            height: 1,
            thickness: 1,
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: AppSpacing.sm),
          DecoratedBox(
            key: const Key('daily_nutrition_date_controls'),
            decoration: BoxDecoration(
              color: theme.brightness == Brightness.dark
                  ? colors.surfaceContainer
                  : colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final minInlineWidth =
                      AppSizes.iconButton * 2 +
                      AppSpacing.xs * 2 +
                      estimatedChooseButtonWidth;
                  if (minInlineWidth <= constraints.maxWidth) {
                    return Row(
                      children: [
                        previousButton,
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(child: Center(child: chooseDateButton)),
                        const SizedBox(width: AppSpacing.xs),
                        nextButton,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: chooseDateButton),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [previousButton, nextButton],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _TargetDisplayState { notMet, met, metOverTarget }

class _TargetDisplayStatus {
  const _TargetDisplayStatus({required this.state, required this.deltaText});

  final _TargetDisplayState state;
  final String? deltaText;

  bool get isMet =>
      state == _TargetDisplayState.met ||
      state == _TargetDisplayState.metOverTarget;
  bool get isOverTarget => state == _TargetDisplayState.metOverTarget;
}

_TargetDisplayStatus _resolveTargetDisplayStatus({
  required double consumed,
  required double target,
  required NutritionProgress progress,
  required int decimals,
  required String unit,
}) {
  final zeroText = decimals == 0 ? '0' : '0.0';
  final minStep = decimals == 0 ? '<1 $unit' : '<0.1 $unit';
  String formatDelta(double rawDelta) {
    final formatted = _formatDisplayNumber(rawDelta, decimals: decimals);
    return formatted == zeroText ? minStep : '$formatted $unit';
  }

  final isMet = progress.status == DailyProgressGoalStatus.met;
  if (!isMet) {
    return _TargetDisplayStatus(
      state: _TargetDisplayState.notMet,
      deltaText: formatDelta(progress.remaining ?? target),
    );
  }
  if (progress.isOverTarget) {
    return _TargetDisplayStatus(
      state: _TargetDisplayState.metOverTarget,
      deltaText: formatDelta(consumed - target),
    );
  }
  return const _TargetDisplayStatus(
    state: _TargetDisplayState.met,
    deltaText: null,
  );
}

String _formatProgressPercentage(double percentage, {required bool isMet}) {
  final formatted = _formatDisplayNumber(percentage, decimals: 0);
  if (!isMet && formatted == '100') {
    return '99';
  }
  return formatted;
}

String _groupLargeIntegerDigits(String wholeDigits) {
  if (wholeDigits.startsWith('-')) {
    return '-${_groupLargeIntegerDigits(wholeDigits.substring(1))}';
  }
  if (wholeDigits.length < 5) return wholeDigits;
  final buffer = StringBuffer();
  final firstGroupLength = wholeDigits.length % 3;
  var index = 0;
  if (firstGroupLength > 0) {
    buffer.write(wholeDigits.substring(0, firstGroupLength));
    index = firstGroupLength;
  }
  while (index < wholeDigits.length) {
    if (buffer.isNotEmpty) buffer.write(',');
    buffer.write(wholeDigits.substring(index, index + 3));
    index += 3;
  }
  return buffer.toString();
}

String _formatDisplayNumber(double value, {required int decimals}) {
  final fixed = value.toStringAsFixed(decimals);
  final dotIndex = fixed.indexOf('.');
  if (dotIndex < 0) return _groupLargeIntegerDigits(fixed);
  final whole = fixed.substring(0, dotIndex);
  final fraction = fixed.substring(dotIndex);
  return '${_groupLargeIntegerDigits(whole)}$fraction';
}

AppSemanticColors _semanticColorsOf(ThemeData theme) =>
    theme.extension<AppSemanticColors>() ??
    (theme.brightness == Brightness.dark
        ? AppSemanticColors.dark
        : AppSemanticColors.light);

class _CaloriesProgressCard extends StatelessWidget {
  const _CaloriesProgressCard({
    required this.date,
    required this.consumed,
    required this.target,
    required this.targetAvailable,
    this.hasEntries = true,
    this.visible = true,
  });
  final DateTime date;
  final double consumed;
  final double? target;
  final bool targetAvailable;
  final bool hasEntries;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final progress = NutritionProgress(
      consumed: consumed,
      target: target,
      metric: DailyProgressGoalMetric.calories,
    );
    final amount = _formatDisplayNumber(consumed, decimals: 0);
    final targetAmount = target == null
        ? null
        : _formatDisplayNumber(target!, decimals: 0);
    final hasTarget = targetAvailable && target != null;
    final hasEvaluableTarget = hasTarget && hasEntries;
    final displayStatus = hasEvaluableTarget
        ? _resolveTargetDisplayStatus(
            consumed: consumed,
            target: target!,
            progress: progress,
            decimals: 0,
            unit: 'kcal',
          )
        : null;
    final isMet = displayStatus?.isMet ?? false;
    final isOverTarget = displayStatus?.isOverTarget ?? false;
    final isExactTargetMet = isMet && !isOverTarget;
    final isZeroLogged = hasEvaluableTarget && consumed == 0;
    final percentageText = hasEvaluableTarget
        ? _formatProgressPercentage(progress.percentage!, isMet: isMet)
        : null;
    final targetLabel = !targetAvailable
        ? 'Daily goal unavailable'
        : target == null
        ? 'No daily goal set'
        : '$targetAmount kcal daily goal';
    final status = !targetAvailable
        ? 'Goal information could not be loaded'
        : target == null
        ? 'Set a daily goal to see your remaining calories.'
        : !hasEntries
        ? 'No meals logged'
        : isMet
        ? 'Met'
        : 'Not met';
    final statusDetail = !hasEvaluableTarget
        ? null
        : isOverTarget
        ? '${displayStatus!.deltaText} over target'
        : isMet
        ? null
        : isZeroLogged
        ? '0 logged · ${displayStatus!.deltaText} remaining'
        : '${displayStatus!.deltaText} remaining';
    final progressSemanticsLabel = !targetAvailable
        ? 'Calories consumed $amount kilocalories. Daily goal unavailable.'
        : target == null
        ? 'Calories consumed $amount kilocalories. No daily goal set.'
        : !hasEntries
        ? 'Calories consumed $amount kilocalories. $targetAmount kilocalorie daily goal. No meals logged.'
        : 'Calories consumed $amount of $targetAmount kilocalories, $percentageText percent, ${isOverTarget
              ? 'met, ${displayStatus!.deltaText} over target'
              : isMet
              ? 'met'
              : isZeroLogged
              ? 'zero logged, not met, ${displayStatus!.deltaText} remaining'
              : 'not met, ${displayStatus!.deltaText} remaining'}.';
    final theme = Theme.of(context);
    final semantic = _semanticColorsOf(theme);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final barColor = isMet ? semantic.success : theme.colorScheme.primary;
    final statusColor = isMet
        ? semantic.success
        : theme.colorScheme.onSurfaceVariant;
    final detailColor = theme.colorScheme.onSurfaceVariant;
    final isDark = theme.brightness == Brightness.dark;
    return FeatureSurface(
      key: const ValueKey('nutrition_calorie_hero'),
      accentColor: theme.colorScheme.primary,
      padding: EdgeInsets.zero,
      child: AmbientMotionHost(
        key: const Key('nutrition_calorie_hero_motion_host'),
        visible: visible,
        duration: FitTrackMotion.ambientDrift,
        isolateRepaint: false,
        builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
          key: const Key('nutrition_calorie_hero_motion_backdrop'),
          progress: sharedProgress,
          primaryStyle: FitTrackAmbientStyle.animatedGradient,
          secondaryStyle: FitTrackAmbientStyle.flowingLines,
          accentColor: isExactTargetMet
              ? semantic.success
              : theme.colorScheme.primary,
          secondaryAccentColor: AppColors.dataBlueOf(theme.brightness),
          intensity: isExactTargetMet ? 0.52 : 0.44,
          opacity: isDark ? 0.14 : 0.09,
          visible: visible,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final brand = context.brandColors;
                  final title = Row(
                    children: [
                      ExcludeSemantics(
                        child: Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            if (hasTarget && isExactTargetMet)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: OverflowBox(
                                    maxWidth: AppSizes.compactIconWell * 1.9,
                                    maxHeight: AppSizes.compactIconWell * 1.9,
                                    child: AmbientMotionHost(
                                      key: const Key(
                                        'nutrition_calorie_goal_pulse_motion_host',
                                      ),
                                      visible: visible,
                                      duration: FitTrackMotion.ambientPulse,
                                      builder: (context, pulseProgress) =>
                                          FitTrackEnergyPulse(
                                            key: const ValueKey(
                                              'nutrition_calorie_goal_pulse',
                                            ),
                                            progress: pulseProgress,
                                            color: semantic.success,
                                            waveCount: 2,
                                            intensity: 0.55,
                                            opacity: isDark ? 0.24 : 0.16,
                                            strokeWidth: 1.5,
                                            size: const Size.square(
                                              AppSizes.compactIconWell * 1.9,
                                            ),
                                            visible: visible,
                                            isolateRepaint: false,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            SizedBox.square(
                              key: const ValueKey(
                                'nutrition_calorie_hero_icon_well',
                              ),
                              dimension: AppSizes.compactIconWell,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: brand.surface,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.control,
                                  ),
                                  border: isDark
                                      ? Border.all(
                                          color: brand.electricLime.withValues(
                                            alpha: 0.35,
                                          ),
                                        )
                                      : null,
                                ),
                                child: Icon(
                                  Icons.local_fire_department_rounded,
                                  color: brand.electricLime,
                                  size: AppIconSizes.standard,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Calories consumed',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ],
                  );
                  final badge = hasEvaluableTarget && percentageText != null
                      ? Semantics(
                          label: '$percentageText% of goal',
                          excludeSemantics: true,
                          child: FitTrackAnimatedNumber(
                            value: progress.percentage!,
                            resetKey: ValueKey('cal_badge_$date'),
                            builder: (context, animatedPct) {
                              final animatedPctText = _formatProgressPercentage(
                                animatedPct,
                                isMet: isMet,
                              );
                              return _NutritionBadge(
                                label: '$animatedPctText% of goal',
                                icon: isMet ? Icons.check_circle_outline : null,
                                color: isMet
                                    ? semantic.successContainer
                                    : theme.colorScheme.primaryContainer,
                                foreground: isMet
                                    ? semantic.onSuccessContainer
                                    : theme.colorScheme.onPrimaryContainer,
                              );
                            },
                          ),
                        )
                      : null;
                  if (badge == null) return title;
                  if (constraints.maxWidth < 440 || textScale >= 1.3) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        const SizedBox(height: AppSpacing.sm),
                        badge,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: title),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(child: badge),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.md),
              LayoutBuilder(
                builder: (context, constraints) {
                  final stackMetricAndStatus =
                      constraints.maxWidth < 520 || textScale >= 1.4;
                  final metric = Semantics(
                    label: hasTarget
                        ? '$amount / $targetAmount kcal'
                        : '$amount kcal',
                    excludeSemantics: true,
                    child: FitTrackAnimatedNumber(
                      value: consumed,
                      resetKey: date,
                      builder: (context, animatedConsumed) {
                        final animatedAmount = _formatDisplayNumber(
                          animatedConsumed,
                          decimals: 0,
                        );
                        return Text.rich(
                          TextSpan(
                            style: AppTypography.metricLarge(theme.brightness),
                            children: [
                              TextSpan(text: animatedAmount),
                              TextSpan(
                                text: hasTarget
                                    ? ' / $targetAmount kcal'
                                    : ' kcal',
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          key: const ValueKey('nutrition_calories_value'),
                        );
                      },
                    ),
                  );
                  final statusDeltaValue = !hasEvaluableTarget
                      ? null
                      : isOverTarget
                      ? (consumed - target!)
                      : (isMet ? null : (progress.remaining ?? target!));
                  final goalStatus = Column(
                    key: const ValueKey('nutrition_calories_goal_status'),
                    crossAxisAlignment: stackMetricAndStatus
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.end,
                    children: [
                      Text(
                        targetLabel,
                        textAlign: stackMetricAndStatus
                            ? TextAlign.start
                            : TextAlign.end,
                        style: theme.textTheme.labelLarge,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      FitTrackAnimatedStateSwitch(
                        alignment: stackMetricAndStatus
                            ? AlignmentDirectional.centerStart
                            : AlignmentDirectional.centerEnd,
                        child: isMet
                            ? Row(
                                key: ValueKey('cal_status_met_$status'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ExcludeSemantics(
                                    child: Icon(
                                      Icons.check_circle_outline,
                                      size: AppIconSizes.small,
                                      color: statusColor,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Flexible(
                                    child: Text(
                                      status,
                                      textAlign: stackMetricAndStatus
                                          ? TextAlign.start
                                          : TextAlign.end,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: statusColor,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              )
                            : Text(
                                status,
                                key: ValueKey('cal_status_other_$status'),
                                textAlign: stackMetricAndStatus
                                    ? TextAlign.start
                                    : TextAlign.end,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: statusColor,
                                ),
                              ),
                      ),
                      if (statusDetail != null && statusDeltaValue != null) ...[
                        const SizedBox(height: AppSpacing.xs / 2),
                        Semantics(
                          label: statusDetail,
                          excludeSemantics: true,
                          child: FitTrackAnimatedNumber(
                            value: statusDeltaValue,
                            resetKey: ValueKey(
                              'cal_delta_${date}_$isOverTarget',
                            ),
                            builder: (context, animatedDelta) {
                              final formattedDelta = _formatDisplayNumber(
                                animatedDelta,
                                decimals: 0,
                              );
                              final deltaLabel = formattedDelta == '0'
                                  ? '<1 kcal'
                                  : '$formattedDelta kcal';
                              final text = isOverTarget
                                  ? '$deltaLabel over target'
                                  : isZeroLogged &&
                                        animatedDelta == statusDeltaValue
                                  ? '0 logged · $deltaLabel remaining'
                                  : '$deltaLabel remaining';
                              return Text(
                                text,
                                textAlign: stackMetricAndStatus
                                    ? TextAlign.start
                                    : TextAlign.end,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: detailColor,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  );
                  if (stackMetricAndStatus) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        metric,
                        const SizedBox(height: AppSpacing.sm),
                        goalStatus,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: metric),
                      const SizedBox(width: AppSpacing.md),
                      Flexible(child: goalStatus),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.md),
              Semantics(
                container: true,
                label: progressSemanticsLabel,
                child: ExcludeSemantics(
                  child: !hasEvaluableTarget
                      ? Container(
                          key: const ValueKey(
                            'nutrition_calories_progress_bar',
                          ),
                          height: 10,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          child: FitTrackAnimatedLinearProgress(
                            indicatorKey: const ValueKey(
                              'nutrition_calories_progress_bar',
                            ),
                            value: progress.visualProgress,
                            resetKey: date,
                            minHeight: 10,
                            color: barColor,
                            useValueColor: false,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
                          ),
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

class _MacroValue {
  const _MacroValue({
    required this.title,
    required this.metric,
    required this.icon,
    required this.consumed,
    required this.target,
    required this.targetAvailable,
    this.hasEntries = true,
    required this.color,
  });
  final String title;
  final DailyProgressGoalMetric metric;
  final IconData icon;
  final double consumed;
  final double? target;
  final bool targetAvailable;
  final bool hasEntries;
  final Color color;
}

class _MacroSummaryCard extends StatelessWidget {
  const _MacroSummaryCard({required this.date, required this.values});
  final DateTime date;
  final List<_MacroValue> values;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = AppSpacing.sm;
        final minThreeColumnWidth = 640 * math.max(1.0, textScale);
        final minTwoColumnWidth = 420 * math.max(1.0, textScale);
        final useThreeColumns =
            values.length == 3 && constraints.maxWidth >= minThreeColumnWidth;
        if (useThreeColumns) {
          return IntrinsicHeight(
            child: Row(
              key: const ValueKey('nutrition_macro_grid_row'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < values.length; i++) ...[
                  if (i > 0) const SizedBox(width: spacing),
                  Expanded(
                    child: _MacroTile(date: date, value: values[i]),
                  ),
                ],
              ],
            ),
          );
        }
        final useTwoColumns =
            values.length == 3 && constraints.maxWidth >= minTwoColumnWidth;
        if (useTwoColumns) {
          return Column(
            key: const ValueKey('nutrition_macro_grid_two_column'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _MacroTile(date: date, value: values[0]),
                    ),
                    const SizedBox(width: spacing),
                    Expanded(
                      child: _MacroTile(date: date, value: values[1]),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: spacing),
              _MacroTile(date: date, value: values[2]),
            ],
          );
        }
        return Column(
          key: const ValueKey('nutrition_macro_grid_column'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < values.length; i++) ...[
              if (i > 0) const SizedBox(height: spacing),
              _MacroTile(date: date, value: values[i]),
            ],
          ],
        );
      },
    );
  }
}

class _MacroTile extends StatelessWidget {
  const _MacroTile({required this.date, required this.value});
  final DateTime date;
  final _MacroValue value;

  @override
  Widget build(BuildContext context) {
    final progress = NutritionProgress(
      consumed: value.consumed,
      target: value.target,
      metric: value.metric,
    );
    final consumed = _formatDisplayNumber(value.consumed, decimals: 1);
    final target = value.target == null
        ? null
        : _formatDisplayNumber(value.target!, decimals: 1);
    final theme = Theme.of(context);
    final semantic = _semanticColorsOf(theme);
    final hasTarget = value.targetAvailable && value.target != null;
    final hasEvaluableTarget = hasTarget && value.hasEntries;
    final displayStatus = hasEvaluableTarget
        ? _resolveTargetDisplayStatus(
            consumed: value.consumed,
            target: value.target!,
            progress: progress,
            decimals: 1,
            unit: 'g',
          )
        : null;
    final isMet = displayStatus?.isMet ?? false;
    final isOverTarget = displayStatus?.isOverTarget ?? false;
    final isZeroLogged = hasEvaluableTarget && value.consumed == 0;
    final percentageText = hasEvaluableTarget
        ? _formatProgressPercentage(progress.percentage!, isMet: isMet)
        : null;
    final status = !value.targetAvailable
        ? 'Target unavailable'
        : value.target == null
        ? 'Target not set'
        : !value.hasEntries
        ? 'No meals logged'
        : isMet
        ? 'Met'
        : 'Not met';
    final statusDetail = !hasEvaluableTarget
        ? null
        : isOverTarget
        ? '${displayStatus!.deltaText} over target'
        : isMet
        ? null
        : isZeroLogged
        ? '0 logged · ${displayStatus!.deltaText} remaining'
        : '${displayStatus!.deltaText} remaining';
    final progressSemanticsLabel = !value.targetAvailable
        ? '${value.title} consumed $consumed grams. Target unavailable.'
        : !hasTarget
        ? '${value.title} consumed $consumed grams. Target not set.'
        : !value.hasEntries
        ? '${value.title} consumed $consumed grams. $target gram target. No meals logged.'
        : '${value.title} $consumed of $target grams, $percentageText percent, ${isOverTarget
              ? 'met, ${displayStatus!.deltaText} over target'
              : isMet
              ? 'met'
              : isZeroLogged
              ? 'zero logged, not met, ${displayStatus!.deltaText} remaining'
              : 'not met, ${displayStatus!.deltaText} remaining'}.';
    final barColor = isMet ? semantic.success : value.color;
    final statusColor = isMet
        ? semantic.success
        : theme.colorScheme.onSurfaceVariant;
    final detailColor = theme.colorScheme.onSurfaceVariant;
    final statusIcon = isMet ? Icons.check_circle_outline : null;
    final tileId = value.title.toLowerCase();
    return AppCard(
      key: ValueKey('nutrition_macro_tile_$tileId'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: AppSizes.compactIconWell,
                  height: AppSizes.compactIconWell,
                  decoration: BoxDecoration(
                    color: value.color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(AppRadii.control),
                  ),
                  child: Icon(
                    value.icon,
                    color: value.color,
                    size: AppIconSizes.standard,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(value.title, style: theme.textTheme.titleMedium),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            label: hasTarget ? '$consumed / $target g' : '$consumed g',
            excludeSemantics: true,
            child: FitTrackAnimatedNumber(
              value: value.consumed,
              resetKey: date,
              builder: (context, animatedConsumed) => Text.rich(
                TextSpan(
                  style: theme.textTheme.bodyMedium,
                  children: [
                    TextSpan(
                      text: _formatDisplayNumber(animatedConsumed, decimals: 1),
                      style: AppTypography.metricMedium(theme.brightness),
                    ),
                    TextSpan(
                      text: hasTarget ? ' / $target g' : ' g',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            container: true,
            label: progressSemanticsLabel,
            child: ExcludeSemantics(
              child: hasEvaluableTarget
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      child: FitTrackAnimatedLinearProgress(
                        indicatorKey: ValueKey(
                          'nutrition_macro_progress_$tileId',
                        ),
                        value: progress.visualProgress,
                        resetKey: date,
                        color: barColor,
                        useValueColor: false,
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                        minHeight: 8,
                      ),
                    )
                  : Container(
                      key: ValueKey('nutrition_macro_progress_$tileId'),
                      height: 8,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          FitTrackAnimatedStateSwitch(
            child: statusIcon != null
                ? Row(
                    key: ValueKey('macro_status_met_${tileId}_$status'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            statusIcon,
                            size: AppIconSizes.small,
                            color: statusColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          status,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  )
                : Text(
                    status,
                    key: ValueKey('macro_status_other_${tileId}_$status'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: statusColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
          ),
          if (statusDetail != null) ...[
            const SizedBox(height: AppSpacing.xs / 2),
            Builder(
              builder: (context) {
                final deltaValue = isOverTarget
                    ? (value.consumed - value.target!)
                    : (progress.remaining ?? value.target!);
                return Semantics(
                  label: statusDetail,
                  excludeSemantics: true,
                  child: FitTrackAnimatedNumber(
                    value: deltaValue,
                    resetKey: ValueKey(
                      'macro_delta_${tileId}_${date}_$isOverTarget',
                    ),
                    builder: (context, animatedDelta) {
                      final formattedDelta = _formatDisplayNumber(
                        animatedDelta,
                        decimals: 1,
                      );
                      final deltaLabel = formattedDelta == '0.0'
                          ? '<0.1 g'
                          : '$formattedDelta g';
                      final text = isOverTarget
                          ? '$deltaLabel over target'
                          : isZeroLogged && animatedDelta == deltaValue
                          ? '0 logged · $deltaLabel remaining'
                          : '$deltaLabel remaining';
                      return Text(
                        text,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: detailColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyMealsCard extends StatelessWidget {
  const _EmptyMealsCard({required this.onLogMeal});

  final VoidCallback onLogMeal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = AppIconStyle.colorFor(context, AppIconRole.nutrition);
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final iconWell = ExcludeSemantics(
      child: Container(
        width: AppSizes.compactIconWell,
        height: AppSizes.compactIconWell,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Icon(
          Icons.restaurant_outlined,
          color: accent,
          size: AppIconSizes.standard,
        ),
      ),
    );

    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'No meals logged for this date',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Log a meal to start tracking calories and macros for this day.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );

    final action = FilledButton.tonalIcon(
      key: const Key('daily_nutrition_empty_log_meal'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(
          AppSizes.minimumTapTarget,
          AppSizes.minimumTapTarget,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
      ),
      onPressed: onLogMeal,
      icon: const Icon(Icons.add, size: AppIconSizes.standard),
      label: const Text('Log a meal'),
    );

    return AppCard(
      key: const Key('daily_nutrition_empty_meals_card'),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final useInlineLayout =
              constraints.maxWidth >= 520 && textScale < 1.3;
          if (useInlineLayout) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                iconWell,
                const SizedBox(width: AppSpacing.md),
                Expanded(child: copy),
                const SizedBox(width: AppSpacing.md),
                action,
              ],
            );
          }
          final stackIcon = constraints.maxWidth < 300 && textScale >= 1.6;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (stackIcon) ...[
                iconWell,
                const SizedBox(height: AppSpacing.sm),
                copy,
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    iconWell,
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: copy),
                  ],
                ),
              const SizedBox(height: AppSpacing.md),
              action,
            ],
          );
        },
      ),
    );
  }
}

class _NutritionBadge extends StatelessWidget {
  const _NutritionBadge({
    required this.label,
    required this.color,
    required this.foreground,
    this.icon,
  });

  final String label;
  final Color color;
  final Color foreground;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('nutrition_calorie_goal_badge'),
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: AppSpacing.xs,
    ),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(AppRadii.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          ExcludeSemantics(
            child: Icon(icon, size: AppIconSizes.small, color: foreground),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
        Flexible(
          child: Text(
            label,
            softWrap: true,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foreground,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

class _MealBreakdownCard extends StatelessWidget {
  const _MealBreakdownCard({
    required this.counts,
    required this.calories,
    required this.onTap,
  });
  final Map<MealType, int> counts;
  final Map<MealType, double> calories;
  final VoidCallback onTap;

  IconData _mealIcon(MealType meal) => switch (meal) {
    MealType.breakfast => Icons.wb_sunny_outlined,
    MealType.lunch => Icons.lunch_dining_outlined,
    MealType.dinner => Icons.dinner_dining_outlined,
    MealType.snacks => Icons.cookie_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final nutritionAccent = AppIconStyle.colorFor(
      context,
      AppIconRole.nutrition,
    );
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var index = 0; index < MealType.values.length; index++) ...[
            if (index > 0)
              const Divider(
                height: 1,
                indent: AppSpacing.md,
                endIndent: AppSpacing.md,
              ),
            Builder(
              builder: (context) {
                final meal = MealType.values[index];
                final count = counts[meal] ?? 0;
                final kcal = calories[meal] ?? 0;
                final countLabel = '$count ${count == 1 ? 'entry' : 'entries'}';
                final kcalLabel =
                    '${_formatDisplayNumber(kcal, decimals: 0)} kcal';
                final leading = ExcludeSemantics(
                  child: Container(
                    width: AppSizes.compactIconWell,
                    height: AppSizes.compactIconWell,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: nutritionAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: Icon(
                      _mealIcon(meal),
                      size: AppIconSizes.standard,
                      color: nutritionAccent,
                    ),
                  ),
                );
                final titleAndCount = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(meal.label, style: theme.textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.xs / 2),
                    Text(
                      countLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                );
                final calorieValue = Text(
                  kcalLabel,
                  style: AppTypography.metricSmall(theme.brightness).copyWith(
                    color: count > 0
                        ? colors.onSurface
                        : colors.onSurfaceVariant,
                  ),
                );
                return InkWell(
                  onTap: onTap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: AppSizes.minimumTapTarget,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm + AppSpacing.xs,
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final stackTrailing =
                              constraints.maxWidth < 260 || textScale >= 1.6;
                          if (stackTrailing) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                leading,
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      titleAndCount,
                                      const SizedBox(height: AppSpacing.xs),
                                      calorieValue,
                                    ],
                                  ),
                                ),
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              leading,
                              const SizedBox(width: AppSpacing.md),
                              Expanded(child: titleAndCount),
                              const SizedBox(width: AppSpacing.sm),
                              calorieValue,
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _DateSwitchCaloriesPlaceholder extends StatelessWidget {
  const _DateSwitchCaloriesPlaceholder();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brand = context.brandColors;
    final isDark = theme.brightness == Brightness.dark;
    return ExcludeSemantics(
      child: FeatureSurface(
        key: const ValueKey('nutrition_calorie_hero_placeholder'),
        accentColor: colors.primary,
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: AppSizes.compactIconWell,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: brand.surface,
                      borderRadius: BorderRadius.circular(AppRadii.control),
                      border: isDark
                          ? Border.all(
                              color: brand.electricLime.withValues(alpha: 0.35),
                            )
                          : null,
                    ),
                    child: Icon(
                      Icons.local_fire_department_rounded,
                      color: brand.electricLime,
                      size: AppIconSizes.standard,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Calories consumed',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text.rich(
              TextSpan(
                style: AppTypography.metricLarge(theme.brightness),
                children: [
                  TextSpan(
                    text: '—',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                  TextSpan(
                    text: ' kcal',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Loading selected date…',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Container(
              height: 10,
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DateSwitchMacroPlaceholder extends StatelessWidget {
  const _DateSwitchMacroPlaceholder();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final items = [
      (
        title: 'Protein',
        icon: Icons.bolt_outlined,
        color: AppColors.dataBlueOf(theme.brightness),
      ),
      (
        title: 'Carbohydrates',
        icon: Icons.grain_outlined,
        color: colors.secondary,
      ),
      (
        title: 'Fat',
        icon: Icons.water_drop_outlined,
        color: AppIconStyle.colorFor(context, AppIconRole.nutrition),
      ),
    ];

    Widget buildTile(({String title, IconData icon, Color color}) item) =>
        AppCard(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + AppSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: AppSizes.compactIconWell,
                    height: AppSizes.compactIconWell,
                    decoration: BoxDecoration(
                      color: item.color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: Icon(
                      item.icon,
                      color: item.color,
                      size: AppIconSizes.standard,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(item.title, style: theme.textTheme.titleMedium),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text.rich(
                TextSpan(
                  style: theme.textTheme.bodyMedium,
                  children: [
                    TextSpan(
                      text: '—',
                      style: AppTypography.metricMedium(theme.brightness)
                          .copyWith(color: colors.onSurfaceVariant),
                    ),
                    TextSpan(
                      text: ' g',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                height: 8,
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Loading…',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );

    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          const spacing = AppSpacing.sm;
          final minThreeColumnWidth = 640 * math.max(1.0, textScale);
          final minTwoColumnWidth = 420 * math.max(1.0, textScale);
          if (constraints.maxWidth >= minThreeColumnWidth) {
            return IntrinsicHeight(
              child: Row(
                key: const ValueKey('nutrition_macro_placeholder_grid_row'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const SizedBox(width: spacing),
                    Expanded(child: buildTile(items[i])),
                  ],
                ],
              ),
            );
          }
          if (constraints.maxWidth >= minTwoColumnWidth) {
            return Column(
              key: const ValueKey(
                'nutrition_macro_placeholder_grid_two_column',
              ),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: buildTile(items[0])),
                      const SizedBox(width: spacing),
                      Expanded(child: buildTile(items[1])),
                    ],
                  ),
                ),
                const SizedBox(height: spacing),
                buildTile(items[2]),
              ],
            );
          }
          return Column(
            key: const ValueKey('nutrition_macro_placeholder_grid_column'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(height: spacing),
                buildTile(items[i]),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _DateSwitchBreakdownPlaceholder extends StatelessWidget {
  const _DateSwitchBreakdownPlaceholder();

  IconData _mealIcon(MealType meal) => switch (meal) {
    MealType.breakfast => Icons.wb_sunny_outlined,
    MealType.lunch => Icons.lunch_dining_outlined,
    MealType.dinner => Icons.dinner_dining_outlined,
    MealType.snacks => Icons.cookie_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final nutritionAccent = AppIconStyle.colorFor(
      context,
      AppIconRole.nutrition,
    );
    return ExcludeSemantics(
      child: Card(
        key: const ValueKey('nutrition_breakdown_placeholder'),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var index = 0; index < MealType.values.length; index++) ...[
              if (index > 0)
                const Divider(
                  height: 1,
                  indent: AppSpacing.md,
                  endIndent: AppSpacing.md,
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppSizes.minimumTapTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm + AppSpacing.xs,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: AppSizes.compactIconWell,
                        height: AppSizes.compactIconWell,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: nutritionAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(AppRadii.control),
                        ),
                        child: Icon(
                          _mealIcon(MealType.values[index]),
                          size: AppIconSizes.standard,
                          color: nutritionAccent,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              MealType.values[index].label,
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: AppSpacing.xs / 2),
                            Text(
                              'Loading…',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        '—',
                        style: AppTypography.metricSmall(theme.brightness)
                            .copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Widget _constrainDashboardWidth(Widget child) => Center(
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: AppSizes.pageContentWide),
    child: SizedBox(width: double.infinity, child: child),
  ),
);

Widget _errorCard(
  BuildContext context,
  String title,
  String message,
  VoidCallback retry,
) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  return Semantics(
    container: true,
    liveRegion: true,
    child: AppCard(
      color: colors.errorContainer,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs / 2),
              child: Icon(
                Icons.cloud_off_outlined,
                size: AppIconSizes.standard,
                color: colors.onErrorContainer,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          IconButton(
            tooltip: 'Retry loading nutrition data',
            color: colors.onErrorContainer,
            onPressed: retry,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
    ),
  );
}
