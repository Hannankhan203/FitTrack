import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../home/domain/home_dashboard.dart';
import '../../home/domain/home_dashboard_repository.dart';
import '../../home/presentation/home_dashboard_repository_scope.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../../steps/domain/daily_step_record.dart';
import '../../steps/domain/daily_steps_analytics.dart';
import '../../steps/domain/daily_steps_repository.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../../steps/domain/step_goal.dart';
import '../../steps/presentation/daily_steps_history_page.dart';
import '../../steps/presentation/step_goal_form_page.dart';
import '../../steps/presentation/daily_steps_repository_scope.dart';
import '../../steps/presentation/step_formatters.dart';
import '../../hydration/domain/hydration_analytics.dart';
import '../../hydration/domain/hydration_entry.dart';
import '../../hydration/domain/hydration_goal.dart';
import '../../hydration/domain/hydration_repository.dart';
import '../../hydration/presentation/hydration_goal_form_page.dart';
import '../../hydration/presentation/hydration_page.dart';
import '../../hydration/presentation/hydration_repository_scope.dart';
import '../../profile/domain/fitness_profile.dart';
import '../../profile/domain/fitness_targets.dart';
import '../../profile/domain/profile_data_repositories.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../../weight/domain/weight_history_analytics.dart';
import '../../weight/domain/weight_goal.dart';
import '../../weight/domain/weight_repository.dart';
import '../../weight/domain/weight_record.dart';
import '../../weight/presentation/weight_goal_form_page.dart';
import '../../weight/presentation/weight_history_page.dart';
import '../../weight/presentation/weight_progress_summary_card.dart';
import '../../weight/presentation/weight_repository_scope.dart';
import '../../nutrition/domain/food_repository.dart';
import '../../nutrition/domain/meal_entry.dart';
import '../../nutrition/domain/meal_repository.dart';
import '../../nutrition/domain/nutrition_analytics.dart';
import '../../nutrition/domain/nutrition_goals.dart';
import '../../nutrition/domain/nutrition_goals_repository.dart';
import '../../nutrition/presentation/nutrition_goals_page.dart';
import '../../nutrition/presentation/food_repository_scope.dart';
import '../../nutrition/presentation/nutrition_progress_section.dart';
import '../../nutrition/presentation/daily_meals_page.dart';
import '../../cardio/domain/cardio_activity.dart';
import '../../cardio/domain/cardio_activity_repository.dart';
import '../../cardio/domain/cardio_analytics.dart';
import '../domain/cardio_trend_series.dart';
import '../../cardio/presentation/cardio_activity_details_page.dart';
import '../../cardio/presentation/cardio_section_page.dart';
import '../../cardio/presentation/cardio_repository_scope.dart';
import '../../workouts/domain/exercise.dart';
import '../../workouts/domain/exercise_repository.dart';
import '../../workouts/domain/workout_analytics.dart';
import '../../workouts/domain/workout_models.dart';
import '../../workouts/domain/workout_repositories.dart';
import '../../workouts/presentation/exercise_repository_scope.dart';
import '../../workouts/presentation/workout_repository_scope.dart';
import '../../workouts/presentation/workout_history_page.dart';
import '../../workouts/presentation/workout_load_formatting.dart';
import '../../progress_photos/presentation/progress_photo_repository_scope.dart';
import '../../progress_photos/presentation/progress_photo_section.dart';
import '../../progress_photos/presentation/progress_photo_detail_page.dart';
import '../../progress_photos/presentation/progress_photo_url_cache.dart';
import '../../progress_photos/domain/progress_photo_repository.dart';
import '../data/progress_activity_history_repository.dart';
import '../domain/activity_history.dart';
import '../domain/calendar_timeline_series.dart';
import '../domain/progress_analytics_range.dart';
import '../domain/goal_completion_analytics.dart';
import '../domain/weekly_progress_analytics.dart';
import 'progress_activity_history_section.dart';
import 'progress_goal_completion_section.dart';
import 'progress_timeline_chart.dart';
import 'weekly_progress_section.dart';

/// Workout analytics in the existing Progress destination; no new tab added.
class ProgressPage extends StatefulWidget {
  const ProgressPage({
    this.refreshVersion = 0,
    this.repository,
    this.exercises,
    this.cardioRepository,
    this.stepsRepository,
    this.hydrationRepository,
    this.hydrationGoalRepository,
    this.weightRepositories,
    this.mealRepository,
    this.nutritionGoalsRepository,
    this.weeklyRepository,
    this.visible = true,
    this.clock,
    super.key,
  });
  final int refreshVersion;
  final WorkoutAnalyticsRepository? repository;
  final ExerciseRepository? exercises;
  final CardioActivityRepository? cardioRepository;
  final DailyStepsRepository? stepsRepository;
  final HydrationEntryRepository? hydrationRepository;
  final HydrationGoalRepository? hydrationGoalRepository;
  final WeightRepositories? weightRepositories;
  final MealRepository? mealRepository;
  final NutritionGoalsRepository? nutritionGoalsRepository;
  final HomeDashboardRepository? weeklyRepository;
  final bool visible;
  final DateTime Function()? clock;
  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage>
    with WidgetsBindingObserver {
  final _progressScrollController = ScrollController();
  final _pinnedNavigationKey = GlobalKey();
  final _weeklySectionAnchor = GlobalKey();
  final _longTermSectionAnchor = GlobalKey();
  final _weightSectionAnchor = GlobalKey();
  final _dailyActivitySectionAnchor = GlobalKey();
  final _workoutSectionAnchor = GlobalKey();
  final _nutritionSectionAnchor = GlobalKey();
  final _cardioSectionAnchor = GlobalKey();
  final _historySectionAnchor = GlobalKey();
  final _goalsSectionAnchor = GlobalKey();
  final _photosSectionAnchor = GlobalKey();
  _ProgressSectionId _activeSectionId = _ProgressSectionId.weekly;
  bool _navigationScrolledUnder = false;
  bool _programmaticScrollInProgress = false;
  bool _activeSectionUpdateScheduled = false;
  AuthSessionController? _sessionController;
  WorkoutAnalyticsRepository? _repository;
  ExerciseRepository? _exercises;
  CardioActivityRepository? _cardioRepository;
  DailyStepsRepository? _stepsRepository;
  ProgressAnalyticsRange _range = ProgressAnalyticsRange.thirtyDays;
  GoalCompletionRange _goalCompletionRange = GoalCompletionRange.sevenDays;
  WorkoutAnalyticsSummary? _summary;
  String? _selectedIdentity, _error;
  Map<String, Exercise> _catalog = const {};
  bool _started = false, _loading = true;
  CardioAnalytics? _cardioSummary;
  bool _cardioLoading = true;
  String? _cardioError;
  CardioTrendSeries? _cardioTrends;
  bool _cardioHistoryPartial = false;
  DailyStepsAnalytics? _stepsSummary;
  List<DailyStepRecord> _stepsRecords = const [];
  StepGoal? _stepsGoal;
  bool _stepsLoading = true;
  bool _stepsPartial = false;
  bool _stepsGoalUnavailable = false;
  bool _stepsUnauthenticated = false;
  String? _stepsError;
  int _workoutRequest = 0, _cardioRequest = 0, _stepsRequest = 0;
  List<DailyStepRecord> _goalStepsRecords = const [];
  StepGoal? _goalStepsGoal;
  bool _goalStepsLoading = false;
  bool _goalStepsPartial = false;
  bool _goalStepsGoalUnavailable = false;
  bool _goalStepsUnauthenticated = false;
  String? _goalStepsError;
  int _goalStepsRequest = 0;
  late DateTime _snapshotNow;
  DateTime? _scheduledRolloverDate;
  HomeDashboardRepository? _weeklyRepository;
  bool _ownsWeeklyRepository = false;
  WeeklyProgressAnalytics? _weeklyAnalytics;
  late DateTime _weeklySelectedDate;
  bool _weeklyLoading = true;
  String? _weeklyError;
  String? _weeklyOwner;
  int _weeklyRequest = 0;
  final Map<DateTime, HomeDashboardWeeklySummary> _weeklyCache = {};
  StreamSubscription<String?>? _weeklyOwnerSubscription;
  HydrationEntryRepository? _hydrationRepository;
  HydrationGoalRepository? _hydrationGoalRepository;
  HydrationPeriodAnalytics? _hydrationSummary;
  HydrationGoal? _hydrationGoal;
  String? _hydrationError;
  String? _hydrationOwner;
  bool _hydrationLoading = false, _hydrationGoalUnavailable = false;
  bool _hydrationUnauthenticated = false;
  bool _hydrationPartial = false;
  int _hydrationRequest = 0;
  HydrationPeriodAnalytics? _goalHydrationSummary;
  HydrationGoal? _goalHydrationGoal;
  String? _goalHydrationError;
  String? _goalHydrationOwner;
  bool _goalHydrationLoading = false;
  bool _goalHydrationGoalUnavailable = false;
  bool _goalHydrationUnauthenticated = false;
  bool _goalHydrationPartial = false;
  int _goalHydrationRequest = 0;
  WeightRepositories? _weightRepositories;
  ProfileDataRepositories? _profileRepositories;
  WeightHistoryAnalytics? _weightAnalytics;
  WeightGoal? _weightGoal;
  double? _latestWeightKg;
  DateTime? _latestWeightMeasuredOn;
  bool _weightLoading = true;
  bool _weightGoalUnavailable = false;
  bool _latestWeightUnavailable = false;
  String? _weightError;
  String? _weightOwner;
  int _weightRequest = 0;
  FoodRepository? _foodRepository;
  MealRepository? _mealRepository;
  NutritionGoalsRepository? _nutritionGoalsRepository;
  NutritionRangeAnalytics? _nutritionAnalytics;
  NutritionGoals? _nutritionGoals;
  String? _nutritionError;
  String? _nutritionOwner;
  bool _nutritionLoading = true;
  bool _nutritionPartial = false;
  bool _nutritionGoalsUnavailable = false;
  bool _nutritionUnauthenticated = false;
  int _nutritionRequest = 0;
  NutritionRangeAnalytics? _goalNutritionAnalytics;
  NutritionGoals? _goalNutritionGoals;
  String? _goalNutritionError;
  String? _goalNutritionOwner;
  bool _goalNutritionLoading = false;
  bool _goalNutritionPartial = false;
  bool _goalNutritionGoalsUnavailable = false;
  bool _goalNutritionUnauthenticated = false;
  int _goalNutritionRequest = 0;
  WeightGoalTrackingAnalytics _weightGoalTracking =
      const WeightGoalTrackingAnalytics(
        targetKg: null,
        startingKg: null,
        latestKg: null,
        latestRecordedKg: null,
        direction: WeightGoalDirection.undetermined,
        amountAchievedKg: null,
        remainingKg: null,
        progressFraction: null,
        targetReached: false,
        baselineUnavailable: false,
        isPartial: false,
      );
  bool _weightGoalHistoryUnavailable = false;
  WorkoutRepositories? _workoutRepositories;
  ProgressPhotoRepositories? _photoRepositories;
  StreamSubscription<String?>? _photoOwnerSubscription;
  ProgressActivityHistoryRepository? _activityHistoryRepository;
  ProgressPhotoUrlCache? _activityPhotoUrls;
  int _activityRefreshVersion = 0;
  int _photoRefreshVersion = 0;

  DateTime _currentTime() => (widget.clock ?? DateTime.now)();

  DateTime _calendarDate(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day);

  bool get _isSessionSignedOut =>
      _sessionController?.status == AuthSessionStatus.unauthenticated;

  DateTime _resolveSnapshotNowForCycle({required bool captureFresh}) {
    final current = _currentTime();
    if (captureFresh) {
      _snapshotNow = current;
      _scheduledRolloverDate = null;
      return current;
    }
    return _snapshotNow;
  }

  ({DateTime from, DateTime through}) _calendarBoundsFor(DateTime now) =>
      _range.calendarBounds(
        now: now,
        earliestDate: earliestStepsCalendarDate,
      );

  bool get _goalCompletionNeedsDedicatedWindow =>
      _range == ProgressAnalyticsRange.sevenDays &&
      _goalCompletionRange == GoalCompletionRange.thirtyDays;

  ({DateTime from, DateTime through}) _goalCompletionBoundsFor(DateTime now) =>
      _goalCompletionRange.calendarBounds(now: now);

  void _resetDedicatedGoalCompletionFields({
    required bool unavailableAfterReset,
    required bool signedOut,
  }) {
    _goalStepsRecords = const [];
    _goalStepsGoal = null;
    _goalStepsPartial = false;
    _goalStepsGoalUnavailable = unavailableAfterReset;
    _goalStepsUnauthenticated = signedOut;
    _goalStepsError = null;
    _goalStepsLoading = false;
    _goalHydrationSummary = null;
    _goalHydrationGoal = null;
    _goalHydrationOwner = null;
    _goalHydrationGoalUnavailable = unavailableAfterReset;
    _goalHydrationUnauthenticated = signedOut;
    _goalHydrationError = null;
    _goalHydrationPartial = false;
    _goalHydrationLoading = false;
    _goalNutritionAnalytics = null;
    _goalNutritionGoals = null;
    _goalNutritionError = null;
    _goalNutritionOwner = null;
    _goalNutritionPartial = false;
    _goalNutritionGoalsUnavailable = unavailableAfterReset;
    _goalNutritionUnauthenticated = signedOut;
    _goalNutritionLoading = false;
  }

  bool _refreshIfCalendarDateRolledOver() {
    if (!mounted || !_started) return false;
    final current = _currentTime();
    final currentDay = _calendarDate(current);
    if (currentDay == _calendarDate(_snapshotNow)) return false;
    if (_scheduledRolloverDate == currentDay) return true;
    _scheduledRolloverDate = currentDay;
    unawaited(_refreshAll());
    return true;
  }

  void _scheduleMidnightRolloverCheckIfNeeded() {
    if (!_started) return;
    final current = _currentTime();
    final currentDay = _calendarDate(current);
    if (currentDay == _calendarDate(_snapshotNow)) return;
    if (_scheduledRolloverDate == currentDay) return;
    _scheduledRolloverDate = currentDay;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_refreshAll());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshIfCalendarDateRolledOver();
    }
  }

  void _handleSessionStatusChanged({bool reloadAuthenticated = false}) {
    final status = _sessionController?.status;
    _activityPhotoUrls?.clear();
    if (status == AuthSessionStatus.authenticated && !reloadAuthenticated) {
      setState(() {
        _stepsUnauthenticated = false;
        _hydrationUnauthenticated = false;
        _nutritionUnauthenticated = false;
        _goalStepsUnauthenticated = false;
        _goalHydrationUnauthenticated = false;
        _goalNutritionUnauthenticated = false;
      });
      unawaited(_refreshAll());
      return;
    }
    _workoutRequest++;
    _cardioRequest++;
    _stepsRequest++;
    _hydrationRequest++;
    _weightRequest++;
    _nutritionRequest++;
    _goalStepsRequest++;
    _goalHydrationRequest++;
    _goalNutritionRequest++;
    _weeklyRequest++;
    setState(() {
      _summary = null;
      _catalog = const {};
      _error = null;
      _loading = false;
      _cardioSummary = null;
      _cardioTrends = null;
      _cardioHistoryPartial = false;
      _cardioError = null;
      _cardioLoading = false;
      _stepsSummary = null;
      _stepsRecords = const [];
      _stepsGoal = null;
      _stepsPartial = false;
      final signedOut = status == AuthSessionStatus.unauthenticated;
      final unavailableAfterReset = status != AuthSessionStatus.authenticated;
      _stepsGoalUnavailable = unavailableAfterReset;
      _stepsUnauthenticated = signedOut;
      _stepsError = null;
      _stepsLoading = false;
      _hydrationSummary = null;
      _hydrationGoal = null;
      _hydrationOwner = null;
      _hydrationGoalUnavailable = unavailableAfterReset;
      _hydrationUnauthenticated = signedOut;
      _hydrationError = null;
      _hydrationPartial = false;
      _hydrationLoading = false;
      _weightAnalytics = null;
      _weightGoal = null;
      _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
        goal: null,
        records: const [],
      );
      _weightGoalHistoryUnavailable = unavailableAfterReset;
      _latestWeightKg = null;
      _latestWeightMeasuredOn = null;
      _weightError = null;
      _weightLoading = false;
      _weightGoalUnavailable = unavailableAfterReset;
      _latestWeightUnavailable = false;
      _weightOwner = null;
      _nutritionAnalytics = null;
      _nutritionGoals = null;
      _nutritionError = null;
      _nutritionOwner = null;
      _nutritionPartial = false;
      _nutritionGoalsUnavailable = unavailableAfterReset;
      _nutritionUnauthenticated = signedOut;
      _nutritionLoading = false;
      _resetDedicatedGoalCompletionFields(
        unavailableAfterReset: unavailableAfterReset,
        signedOut: signedOut,
      );
      _weeklyAnalytics = null;
      _weeklyCache.clear();
      _weeklyError = null;
      _weeklyLoading = false;
      _weeklyOwner = null;
      if (status != AuthSessionStatus.authenticated) {
        _activityRefreshVersion++;
        _photoRefreshVersion++;
      }
    });
    if (status == AuthSessionStatus.authenticated) {
      unawaited(_refreshAll());
    }
    _scheduleActiveSectionUpdate();
  }

  @override
  void initState() {
    super.initState();
    _snapshotNow = _currentTime();
    _weeklySelectedDate = _snapshotNow;
    WidgetsBinding.instance.addObserver(this);
    _progressScrollController.addListener(_handleProgressScroll);
  }

  @override
  void didUpdateWidget(covariant ProgressPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion) {
      unawaited(_refreshAll());
    } else if (oldWidget.clock != widget.clock) {
      _refreshIfCalendarDateRolledOver();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (!identical(controller, _sessionController)) {
      _sessionController?.removeListener(_handleSessionStatusChanged);
      _sessionController = controller;
      controller?.addListener(_handleSessionStatusChanged);
    }
    final livePhotos = ProgressPhotoRepositoryScope.maybeOf(context);
    if (_started) {
      _syncPhotoRepositories(livePhotos, notify: true);
      return;
    }
    _started = true;
    _repository =
        widget.repository ?? WorkoutRepositoryScope.maybeOf(context)?.analytics;
    _workoutRepositories = WorkoutRepositoryScope.maybeOf(context);
    _exercises = widget.exercises ?? ExerciseRepositoryScope.maybeOf(context);
    _cardioRepository =
        widget.cardioRepository ?? CardioRepositoryScope.maybeOf(context);
    _stepsRepository =
        widget.stepsRepository ?? DailyStepsRepositoryScope.maybeOf(context);
    _hydrationRepository =
        widget.hydrationRepository ??
        HydrationRepositoryScope.entriesOf(context);
    _hydrationGoalRepository =
        widget.hydrationGoalRepository ??
        HydrationRepositoryScope.goalsOf(context);
    _weightRepositories =
        widget.weightRepositories ?? WeightRepositoryScope.maybeOf(context);
    _profileRepositories = ProfileRepositoryScope.maybeOf(context);
    _foodRepository = FoodRepositoryScope.maybeOf(context);
    _mealRepository =
        widget.mealRepository ?? FoodRepositoryScope.mealOf(context);
    _nutritionGoalsRepository =
        widget.nutritionGoalsRepository ?? FoodRepositoryScope.goalsOf(context);
    final weeklySource =
        widget.weeklyRepository ??
        HomeDashboardRepositoryScope.maybeOf(context);
    if (widget.weeklyRepository != null) {
      _weeklyRepository = weeklySource;
    } else if (weeklySource != null) {
      // Progress and Home may load their weekly summaries simultaneously.
      // Give this page its own request generation while reusing the same
      // owner-scoped feature repositories and aggregation implementation.
      _weeklyRepository = HomeDashboardRepository(
        currentUserId: weeklySource.currentUserId,
        workouts: weeklySource.workouts,
        cardio: weeklySource.cardio,
        meals: weeklySource.meals,
        nutritionGoals: weeklySource.nutritionGoals,
        hydrationEntries: weeklySource.hydrationEntries,
        hydrationGoals: weeklySource.hydrationGoals,
        steps: weeklySource.steps,
        weight: weeklySource.weight,
        fitnessTargets: weeklySource.fitnessTargets,
        authenticatedUserChanges: weeklySource.authenticatedUserChanges,
      );
      _ownsWeeklyRepository = true;
    }
    _weeklyOwnerSubscription = _weeklyRepository?.authenticatedUserChanges
        ?.listen(_handleWeeklyOwnerChanged);
    _syncPhotoRepositories(livePhotos, notify: false);
    final snapshotNow = _resolveSnapshotNowForCycle(captureFresh: true);
    _load(snapshotNow: snapshotNow);
    _loadCardio(snapshotNow: snapshotNow);
    _loadSteps(snapshotNow: snapshotNow);
    _loadHydration(snapshotNow: snapshotNow);
    _loadWeight(snapshotNow: snapshotNow);
    _loadNutrition(snapshotNow: snapshotNow);
    _loadWeeklyProgress();
  }

  void _syncPhotoRepositories(
    ProgressPhotoRepositories? next, {
    required bool notify,
  }) {
    final changed = !identical(next, _photoRepositories);
    if (!changed && _activityHistoryRepository != null) return;
    if (changed) {
      unawaited(_photoOwnerSubscription?.cancel());
      _activityPhotoUrls?.clear();
      _photoRepositories = next;
      _activityPhotoUrls = next == null
          ? null
          : ProgressPhotoUrlCache(
              storage: next.storage,
              currentOwnerId: () => next.currentUserId,
            );
      _photoOwnerSubscription = next?.authenticatedUserChanges?.listen(
        _handlePhotoOwnerChanged,
      );
    }
    _activityHistoryRepository = RepositoryProgressActivityHistory(
      ownerIdProvider: _currentActivityOwner,
      workouts: _workoutRepositories,
      cardio: _cardioRepository,
      steps: _stepsRepository,
      hydration: _hydrationRepository,
      meals: _mealRepository,
      weight: _weightRepositories,
      photos: _photoRepositories,
    );
    if (notify && changed && mounted) {
      _activityRefreshVersion++;
      _photoRefreshVersion++;
    }
  }

  void _handlePhotoOwnerChanged(String? owner) {
    _activityPhotoUrls?.clear();
    if (!mounted) return;
    setState(() {
      _activityRefreshVersion++;
      _photoRefreshVersion++;
    });
  }

  void _handlePhotosChanged() {
    if (!mounted) return;
    _activityPhotoUrls?.clear();
    setState(() {
      _activityRefreshVersion++;
      _photoRefreshVersion++;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionController?.removeListener(_handleSessionStatusChanged);
    unawaited(_weeklyOwnerSubscription?.cancel());
    unawaited(_photoOwnerSubscription?.cancel());
    _activityPhotoUrls?.clear();
    _activityPhotoUrls = null;
    _workoutRequest++;
    _cardioRequest++;
    _stepsRequest++;
    _hydrationRequest++;
    _weightRequest++;
    _nutritionRequest++;
    _goalStepsRequest++;
    _goalHydrationRequest++;
    _goalNutritionRequest++;
    _weeklyRequest++;
    if (_ownsWeeklyRepository) _weeklyRepository?.dispose();
    _activityRefreshVersion++;
    _photoRefreshVersion++;
    _progressScrollController.removeListener(_handleProgressScroll);
    _progressScrollController.dispose();
    super.dispose();
  }

  (DateTime?, DateTime?) _bounds([DateTime? now]) {
    final bounds = _range.timestampBounds(now: now ?? _snapshotNow);
    return (bounds.from, bounds.through);
  }

  Future<void> _load({DateTime? snapshotNow}) async {
    if (snapshotNow == null && _refreshIfCalendarDateRolledOver()) return;
    final effectiveNow = snapshotNow ?? _snapshotNow;
    final expectedRequest = _workoutRequest + 1;
    try {
      await _loadSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _workoutRequest != expectedRequest) return;
      setState(() {
        _loading = false;
        _error = 'Workout analytics are temporarily unavailable. Please retry.';
      });
    }
  }

  Future<void> _loadSafely({required DateTime snapshotNow}) async {
    final request = ++_workoutRequest;
    final repository = _repository;
    if (repository == null) {
      setState(() {
        _loading = false;
        _summary = null;
        _catalog = const {};
        _error =
            'Workout analytics require an available signed-in workout service.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final (from, through) = _bounds(snapshotNow);
    final result = await repository.analytics(from: from, through: through);
    if (!mounted || request != _workoutRequest) return;
    if (result case WorkoutFailure<WorkoutAnalyticsData>(:final kind)) {
      setState(() {
        _loading = false;
        _summary = null;
        _catalog = const {};
        _error = _failure(kind);
      });
      return;
    }
    final data = (result as WorkoutSuccess<WorkoutAnalyticsData>).value;
    final records = data.records;
    final start =
        from ??
        (records
                .map((r) => r.session.startedAt)
                .reduceOrNull((a, b) => a.isBefore(b) ? a : b) ??
            snapshotNow.subtract(const Duration(days: 30)));
    final end = through ?? snapshotNow.add(const Duration(days: 1));
    final summary = const WorkoutAnalyticsCalculator().calculate(
      records,
      periodStart: start,
      periodEndExclusive: end,
      allHistory: _range == ProgressAnalyticsRange.allHistory,
      isPartial: data.isPartial,
    );
    final catalog = <String, Exercise>{
      for (final e
          in _exercises?.getAllBuiltInExercises() ?? const <Exercise>[])
        _identity(e): e,
    };
    if (records.any((r) => r.exercise?.exercise.isCustom == true)) {
      final custom = await _exercises?.getCustomExercises();
      if (!mounted || request != _workoutRequest) return;
      if (custom case ExerciseRepositorySuccess<List<Exercise>>(:final value)) {
        catalog.addAll({for (final e in value) _identity(e): e});
      }
    }
    setState(() {
      _summary = summary;
      _catalog = catalog;
      if (_selectedIdentity == null ||
          !summary.performanceByIdentity.containsKey(_selectedIdentity)) {
        _selectedIdentity = _defaultIdentity(summary);
      }
      _loading = false;
    });
  }

  Future<void> _loadCardio({DateTime? snapshotNow}) async {
    if (snapshotNow == null && _refreshIfCalendarDateRolledOver()) return;
    final effectiveNow = snapshotNow ?? _snapshotNow;
    final expectedRequest = _cardioRequest + 1;
    try {
      await _loadCardioSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _cardioRequest != expectedRequest) return;
      setState(() {
        _cardioLoading = false;
        _cardioError =
            'Cardio progress is temporarily unavailable. Please retry.';
        _cardioSummary = null;
        _cardioTrends = null;
      });
    }
  }

  Future<void> _loadCardioSafely({required DateTime snapshotNow}) async {
    final request = ++_cardioRequest;
    final repository = _cardioRepository;
    if (repository == null) {
      setState(() {
        _cardioLoading = false;
        _cardioError = 'Cardio progress is unavailable. Check your signed-in connection and retry.';
        _cardioSummary = null;
      });
      return;
    }
    setState(() {
      _cardioLoading = true;
      _cardioError = null;
    });
    final (from, through) = _bounds(snapshotNow);
    final summaryResult = await repository.analytics(
      from: from,
      through: through,
    );
    if (!mounted || request != _cardioRequest) return;
    if (summaryResult case CardioFailure<CardioAnalytics>(:final kind)) {
      setState(() {
        _cardioLoading = false;
        _cardioError = _cardioFailure(kind);
        _cardioSummary = null;
        _cardioTrends = null;
        _cardioHistoryPartial = false;
      });
      return;
    }
    const pageSize = 100;
    const maxPages = 5;
    final activities = <CardioActivity>[];
    final ids = <String>{};
    CardioActivity? cursor;
    var historyPartial = false;
    for (var pageNumber = 0; pageNumber < maxPages; pageNumber++) {
      CardioResult<List<CardioActivity>> pageResult;
      try {
        pageResult = await repository.list(
          from: from,
          through: through,
          before: cursor,
          limit: pageSize,
        );
      } on Object {
        historyPartial = true;
        break;
      }
      if (!mounted || request != _cardioRequest) return;
      if (pageResult case CardioFailure<List<CardioActivity>>()) {
        historyPartial = true;
        break;
      }
      final page = (pageResult as CardioSuccess<List<CardioActivity>>).value;
      var ordered = page.length <= pageSize;
      for (var index = 1; index < page.length; index++) {
        final previous = page[index - 1];
        final current = page[index];
        final order = previous.activityAt.compareTo(current.activityAt);
        if (order < 0 ||
            (order == 0 && previous.id.compareTo(current.id) <= 0)) {
          ordered = false;
          break;
        }
      }
      if (cursor != null && page.isNotEmpty) {
        final order = cursor.activityAt.compareTo(page.first.activityAt);
        if (order < 0 ||
            (order == 0 && cursor.id.compareTo(page.first.id) <= 0)) {
          ordered = false;
        }
      }
      if (!ordered ||
          page.any(
            (item) =>
                (from != null && item.activityAt.isBefore(from.toUtc())) ||
                (through != null && !item.activityAt.isBefore(through.toUtc())),
          )) {
        historyPartial = true;
        break;
      }
      for (final item in page) {
        if (ids.add(item.id)) activities.add(item);
      }
      if (page.length < pageSize) break;
      final next = page.last;
      if (cursor != null) {
        final order = cursor.activityAt.compareTo(next.activityAt);
        if (order < 0 || (order == 0 && cursor.id.compareTo(next.id) <= 0)) {
          historyPartial = true;
          break;
        }
      }
      cursor = next;
      if (pageNumber == maxPages - 1) historyPartial = true;
    }
    final trends = CardioTrendSeries.calculate(
      activities,
      isPartial: historyPartial,
    );
    setState(() {
      _cardioSummary = (summaryResult as CardioSuccess<CardioAnalytics>).value;
      _cardioTrends = trends;
      _cardioHistoryPartial = historyPartial;
      _cardioLoading = false;
      _cardioError = null;
    });
  }

  Future<void> _refreshAll() async {
    final snapshotNow = _resolveSnapshotNowForCycle(captureFresh: true);
    if (mounted) setState(() => _activityRefreshVersion++);
    _weeklyCache.clear();
    await Future.wait<void>([
      _load(snapshotNow: snapshotNow),
      _loadCardio(snapshotNow: snapshotNow),
      _loadSteps(snapshotNow: snapshotNow),
      _loadHydration(snapshotNow: snapshotNow),
      _loadWeight(snapshotNow: snapshotNow),
      _loadNutrition(snapshotNow: snapshotNow),
      if (_goalCompletionNeedsDedicatedWindow)
        _loadGoalCompletionSources(snapshotNow: snapshotNow),
      _loadWeeklyProgress(),
    ]);
  }

  Future<void> _loadGoalCompletionSources({required DateTime snapshotNow}) =>
      Future.wait<void>([
        _loadGoalNutrition(snapshotNow: snapshotNow),
        _loadGoalHydration(snapshotNow: snapshotNow),
        _loadGoalSteps(snapshotNow: snapshotNow),
      ]);

  Future<void> _loadWeeklyProgress() =>
      _loadWeeklyProgressSafely(allowSupersededRetry: true);

  String _weeklyFailureMessage(HomeDashboardLoadFailureReason reason) =>
      switch (reason) {
        HomeDashboardLoadFailureReason.invalidDate =>
          'This week could not be loaded. Choose a valid week and retry.',
        HomeDashboardLoadFailureReason.unauthenticated =>
          'Sign in to view weekly progress.',
        HomeDashboardLoadFailureReason.unexpected =>
          'Weekly history is temporarily unavailable. Retry to load it again.',
      };

  Future<void> _loadWeeklyProgressSafely({
    required bool allowSupersededRetry,
  }) async {
    final repository = _weeklyRepository;
    final request = ++_weeklyRequest;
    if (repository == null) {
      if (!mounted) return;
      setState(() {
        _weeklyAnalytics = null;
        _weeklyLoading = false;
        _weeklyError = 'Weekly history is unavailable.';
      });
      return;
    }
    final owner = repository.currentUserId();
    final ownerChanged = !_ownerMatches(owner, _weeklyOwner);
    final selected = _weeklySelectedDate;
    final selectedBounds = WeeklyProgressAnalytics.bounds(selected);
    final currentKey = selectedBounds.from;
    final keepExistingSummary =
        !ownerChanged &&
        _weeklyAnalytics != null &&
        _weeklyAnalytics!.current.from == currentKey;
    setState(() {
      if (!keepExistingSummary) {
        _weeklyAnalytics = null;
      }
      if (ownerChanged) {
        _weeklyCache.clear();
      }
      _weeklyOwner = owner;
      _weeklyLoading = true;
      _weeklyError = null;
    });
    if (owner == null) {
      if (!mounted || request != _weeklyRequest) return;
      setState(() {
        _weeklyAnalytics = null;
        _weeklyLoading = false;
        _weeklyError = _weeklyFailureMessage(
          HomeDashboardLoadFailureReason.unauthenticated,
        );
      });
      return;
    }
    final todayBounds = WeeklyProgressAnalytics.bounds(_currentTime());
    final cachedCurrent = _weeklyCache[currentKey];
    final staleCurrentWeekRollover =
        cachedCurrent != null &&
        currentKey == todayBounds.from &&
        DateTime.utc(
          cachedCurrent.through.year,
          cachedCurrent.through.month,
          cachedCurrent.through.day,
        ).isBefore(todayBounds.through);
    HomeDashboardWeeklyLoadResult currentResult;
    if (cachedCurrent != null && !staleCurrentWeekRollover) {
      currentResult = HomeDashboardWeeklyLoaded(cachedCurrent);
    } else {
      try {
        currentResult = await repository.loadWeekly(selected);
      } on ArgumentError {
        currentResult = const HomeDashboardWeeklyFailure(
          HomeDashboardLoadFailureReason.invalidDate,
        );
      } on Object {
        currentResult = const HomeDashboardWeeklyFailure(
          HomeDashboardLoadFailureReason.unexpected,
        );
      }
    }
    if (!mounted || request != _weeklyRequest) return;
    if (!_ownerMatches(repository.currentUserId(), owner)) {
      _clearWeeklyForOwnerChange();
      return;
    }
    switch (currentResult) {
      case HomeDashboardWeeklyLoaded(:final summary):
        final bounds = WeeklyProgressAnalytics.bounds(selected);
        _weeklyCache[bounds.from] = summary;
        HomeDashboardWeeklySummary? previous;
        final previousSelected = bounds.from.subtract(const Duration(days: 7));
        previous = _weeklyCache[previousSelected];
        if (previous == null) {
          HomeDashboardWeeklyLoadResult previousResult;
          try {
            previousResult = await repository.loadWeekly(previousSelected);
          } on Object {
            previousResult = const HomeDashboardWeeklyFailure(
              HomeDashboardLoadFailureReason.unexpected,
            );
          }
          if (!mounted || request != _weeklyRequest) return;
          if (!_ownerMatches(repository.currentUserId(), owner)) {
            _clearWeeklyForOwnerChange();
            return;
          }
          switch (previousResult) {
            case HomeDashboardWeeklyLoaded(:final summary):
              previous = summary;
              _weeklyCache[previousSelected] = summary;
            case HomeDashboardWeeklySuperseded():
              if (allowSupersededRetry) {
                await _loadWeeklyProgressSafely(allowSupersededRetry: false);
                return;
              }
              previous = null;
            case HomeDashboardWeeklyFailure():
              previous = null;
          }
        }
        if (!mounted || request != _weeklyRequest) return;
        if (!_ownerMatches(repository.currentUserId(), owner)) {
          _clearWeeklyForOwnerChange();
          return;
        }
        setState(() {
          _weeklyAnalytics = WeeklyProgressAnalytics(
            current: summary,
            previous: previous,
            comparisonDayCount: summary.days.length,
          );
          _weeklyLoading = false;
          _weeklyError = null;
        });
      case HomeDashboardWeeklySuperseded():
        if (allowSupersededRetry) {
          await _loadWeeklyProgressSafely(allowSupersededRetry: false);
          return;
        }
        setState(() {
          _weeklyLoading = false;
        });
      case HomeDashboardWeeklyFailure(:final reason):
        setState(() {
          _weeklyAnalytics = null;
          _weeklyCache.clear();
          _weeklyLoading = false;
          _weeklyError = _weeklyFailureMessage(reason);
        });
    }
  }

  void _clearWeeklyForOwnerChange() {
    if (!mounted) return;
    setState(() {
      _weeklyAnalytics = null;
      _weeklyCache.clear();
      _weeklyOwner = _weeklyRepository?.currentUserId();
      _weeklyLoading = false;
      _weeklyError = 'Your account changed while weekly history was loading.';
    });
  }

  void _handleWeeklyOwnerChanged(String? owner) {
    if (_ownerMatches(owner, _weeklyOwner) || !mounted) return;
    _handleSessionStatusChanged(reloadAuthenticated: true);
    if (owner != null &&
        _sessionController?.status != AuthSessionStatus.authenticated) {
      unawaited(_refreshAll());
    }
  }

  void _retryWeeklyProgress() {
    final bounds = WeeklyProgressAnalytics.bounds(_weeklySelectedDate);
    _weeklyCache.remove(bounds.from);
    _weeklyCache.remove(bounds.from.subtract(const Duration(days: 7)));
    unawaited(_loadWeeklyProgress());
  }

  void _shiftWeekly(int days) {
    final local = DateTime(
      _weeklySelectedDate.year,
      _weeklySelectedDate.month,
      _weeklySelectedDate.day + days,
    );
    final now = _currentTime();
    final currentWeek = DateTime(
      now.year,
      now.month,
      now.day - (now.weekday - 1),
    );
    final selectedWeek = DateTime(
      local.year,
      local.month,
      local.day - (local.weekday - 1),
    );
    if (selectedWeek.isAfter(currentWeek)) return;
    setState(() => _weeklySelectedDate = local);
    unawaited(_loadWeeklyProgress());
  }

  Future<void> _loadNutrition({DateTime? snapshotNow}) async {
    if (snapshotNow == null && _refreshIfCalendarDateRolledOver()) return;
    final effectiveNow = snapshotNow ?? _snapshotNow;
    final expectedRequest = _nutritionRequest + 1;
    try {
      await _loadNutritionSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _nutritionRequest != expectedRequest) return;
      setState(() {
        _nutritionLoading = false;
        _nutritionError =
            'Nutrition history is temporarily unavailable. Please retry.';
      });
    }
  }

  Future<void> _loadGoalNutrition({DateTime? snapshotNow}) async {
    if (snapshotNow == null && _refreshIfCalendarDateRolledOver()) return;
    if (!_goalCompletionNeedsDedicatedWindow) return;
    final effectiveNow = snapshotNow ?? _snapshotNow;
    final expectedRequest = _goalNutritionRequest + 1;
    try {
      await _loadGoalNutritionSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _goalNutritionRequest != expectedRequest) return;
      setState(() {
        _goalNutritionLoading = false;
        _goalNutritionError =
            'Nutrition history is temporarily unavailable. Please retry.';
      });
    }
  }

  Future<({NutritionGoals? goals, bool unavailable, bool unauthenticated})>
  _readNutritionGoals(String owner) async {
    final goalsRepository = _nutritionGoalsRepository;
    if (goalsRepository == null) {
      return (goals: null, unavailable: true, unauthenticated: false);
    }
    if (!_ownerMatches(goalsRepository.currentUserId, owner)) {
      return (
        goals: null,
        unavailable: true,
        unauthenticated: goalsRepository.currentUserId == null,
      );
    }
    NutritionGoalsResult<NutritionGoals?> result;
    try {
      result = await goalsRepository.loadCurrent();
    } on Object {
      result = const NutritionGoalsFailure(
        NutritionGoalsFailureKind.unexpected,
      );
    }
    if (!_ownerMatches(goalsRepository.currentUserId, owner)) {
      return (
        goals: null,
        unavailable: true,
        unauthenticated: goalsRepository.currentUserId == null,
      );
    }
    return switch (result) {
      NutritionGoalsSuccess<NutritionGoals?>(:final value) =>
        value == null || _ownerMatches(value.userId, owner)
            ? (goals: value, unavailable: false, unauthenticated: false)
            : (goals: null, unavailable: true, unauthenticated: false),
      NutritionGoalsFailure<NutritionGoals?>(:final kind) => (
        goals: null,
        unavailable: true,
        unauthenticated: kind == NutritionGoalsFailureKind.unauthenticated,
      ),
    };
  }

  Future<void> _loadNutritionSafely({required DateTime snapshotNow}) async {
    final request = ++_nutritionRequest;
    await _loadNutritionWindow(
      snapshotNow: snapshotNow,
      bounds: _calendarBoundsFor(snapshotNow),
      isStale: () => !mounted || request != _nutritionRequest,
      currentOwner: _nutritionOwner,
      onSignedOut: () {
        setState(() {
          _nutritionAnalytics = null;
          _nutritionGoals = null;
          _nutritionLoading = false;
          _nutritionPartial = false;
          _nutritionGoalsUnavailable = true;
          _nutritionUnauthenticated = true;
          _nutritionOwner = null;
          _nutritionError = 'Sign in to view nutrition trends.';
        });
      },
      onMissingRepository: () {
        setState(() {
          _nutritionAnalytics = null;
          _nutritionGoals = null;
          _nutritionLoading = false;
          _nutritionPartial = false;
          _nutritionGoalsUnavailable = true;
          _nutritionUnauthenticated = false;
          _nutritionError = 'Nutrition history is unavailable.';
        });
      },
      onStartLoad: (owner, ownerChanged) {
        setState(() {
          if (ownerChanged) {
            _nutritionAnalytics = null;
            _nutritionGoals = null;
            _nutritionError = null;
            _nutritionPartial = false;
            _nutritionGoalsUnavailable = false;
          }
          _nutritionOwner = owner;
          _nutritionLoading = true;
          _nutritionUnauthenticated = false;
          _nutritionError = null;
        });
      },
      onOwnerNull: () {
        setState(() {
          _nutritionAnalytics = null;
          _nutritionGoals = null;
          _nutritionLoading = false;
          _nutritionPartial = false;
          _nutritionGoalsUnavailable = true;
          _nutritionUnauthenticated = true;
          _nutritionError = 'Sign in to view nutrition trends.';
        });
      },
      onOwnerChanged: _clearNutritionForOwnerChange,
      onFailure: ({
        required error,
        required goals,
        required goalsUnavailable,
        required unauthenticated,
      }) {
        setState(() {
          _nutritionLoading = false;
          _nutritionError = error;
          _nutritionAnalytics = null;
          _nutritionGoals = goals;
          _nutritionGoalsUnavailable = goalsUnavailable;
          _nutritionUnauthenticated = unauthenticated;
        });
      },
      onLoaded: ({
        required analytics,
        required goals,
        required partial,
        required goalsUnavailable,
        required error,
      }) {
        setState(() {
          _nutritionAnalytics = analytics;
          _nutritionGoals = goals;
          _nutritionPartial = partial;
          _nutritionGoalsUnavailable = goalsUnavailable;
          _nutritionUnauthenticated = false;
          _nutritionLoading = false;
          _nutritionError = error;
        });
      },
    );
  }

  Future<void> _loadGoalNutritionSafely({required DateTime snapshotNow}) async {
    final request = ++_goalNutritionRequest;
    await _loadNutritionWindow(
      snapshotNow: snapshotNow,
      bounds: _goalCompletionBoundsFor(snapshotNow),
      isStale: () => !mounted || request != _goalNutritionRequest,
      currentOwner: _goalNutritionOwner,
      onSignedOut: () {
        setState(() {
          _goalNutritionAnalytics = null;
          _goalNutritionGoals = null;
          _goalNutritionLoading = false;
          _goalNutritionPartial = false;
          _goalNutritionGoalsUnavailable = true;
          _goalNutritionUnauthenticated = true;
          _goalNutritionOwner = null;
          _goalNutritionError = 'Sign in to view nutrition trends.';
        });
      },
      onMissingRepository: () {
        setState(() {
          _goalNutritionAnalytics = null;
          _goalNutritionGoals = null;
          _goalNutritionLoading = false;
          _goalNutritionPartial = false;
          _goalNutritionGoalsUnavailable = true;
          _goalNutritionUnauthenticated = false;
          _goalNutritionError = 'Nutrition history is unavailable.';
        });
      },
      onStartLoad: (owner, ownerChanged) {
        setState(() {
          if (ownerChanged) {
            _goalNutritionAnalytics = null;
            _goalNutritionGoals = null;
            _goalNutritionError = null;
            _goalNutritionPartial = false;
            _goalNutritionGoalsUnavailable = false;
          }
          _goalNutritionOwner = owner;
          _goalNutritionLoading = true;
          _goalNutritionUnauthenticated = false;
          _goalNutritionError = null;
        });
      },
      onOwnerNull: () {
        setState(() {
          _goalNutritionAnalytics = null;
          _goalNutritionGoals = null;
          _goalNutritionLoading = false;
          _goalNutritionPartial = false;
          _goalNutritionGoalsUnavailable = true;
          _goalNutritionUnauthenticated = true;
          _goalNutritionError = 'Sign in to view nutrition trends.';
        });
      },
      onOwnerChanged: _clearGoalNutritionForOwnerChange,
      onFailure: ({
        required error,
        required goals,
        required goalsUnavailable,
        required unauthenticated,
      }) {
        setState(() {
          _goalNutritionLoading = false;
          _goalNutritionError = error;
          _goalNutritionAnalytics = null;
          _goalNutritionGoals = goals;
          _goalNutritionGoalsUnavailable = goalsUnavailable;
          _goalNutritionUnauthenticated = unauthenticated;
        });
      },
      onLoaded: ({
        required analytics,
        required goals,
        required partial,
        required goalsUnavailable,
        required error,
      }) {
        setState(() {
          _goalNutritionAnalytics = analytics;
          _goalNutritionGoals = goals;
          _goalNutritionPartial = partial;
          _goalNutritionGoalsUnavailable = goalsUnavailable;
          _goalNutritionUnauthenticated = false;
          _goalNutritionLoading = false;
          _goalNutritionError = error;
        });
      },
    );
  }

  Future<void> _loadNutritionWindow({
    required DateTime snapshotNow,
    required ({DateTime from, DateTime through}) bounds,
    required bool Function() isStale,
    required String? currentOwner,
    required VoidCallback onSignedOut,
    required VoidCallback onMissingRepository,
    required void Function(String? owner, bool ownerChanged) onStartLoad,
    required VoidCallback onOwnerNull,
    required VoidCallback onOwnerChanged,
    required void Function({
      required String error,
      required NutritionGoals? goals,
      required bool goalsUnavailable,
      required bool unauthenticated,
    }) onFailure,
    required void Function({
      required NutritionRangeAnalytics analytics,
      required NutritionGoals? goals,
      required bool partial,
      required bool goalsUnavailable,
      required String? error,
    }) onLoaded,
  }) async {
    if (_isSessionSignedOut) {
      onSignedOut();
      return;
    }
    final repository = _mealRepository;
    if (repository == null) {
      onMissingRepository();
      return;
    }
    final owner = repository.currentUserId;
    onStartLoad(owner, currentOwner != owner);
    if (owner == null) {
      onOwnerNull();
      return;
    }

    final goalsFuture = _readNutritionGoals(owner);
    const pageSize = 100;
    const maxPages = 100;
    final entries = <MealEntry>[];
    final seenIds = <String>{};
    MealEntry? cursor;
    var partial = false;
    var failed = false;
    for (var pageNumber = 0; pageNumber < maxPages; pageNumber++) {
      final result = await _readNutritionPage(
        repository,
        from: bounds.from,
        through: bounds.through,
        before: cursor,
        limit: pageSize,
      );
      if (isStale()) return;
      if (!_ownerMatches(repository.currentUserId, owner)) {
        onOwnerChanged();
        return;
      }
      if (result case MealRepositoryFailure<List<MealEntry>>(:final kind)) {
        if (entries.isEmpty) {
          final isAuthFailure =
              kind == MealRepositoryFailureKind.unauthenticated;
          final isOwnershipFailure =
              kind == MealRepositoryFailureKind.ownershipMismatch;
          if (isAuthFailure || isOwnershipFailure) {
            onFailure(
              error: _mealFailure(kind),
              goals: null,
              goalsUnavailable: true,
              unauthenticated: isAuthFailure,
            );
            return;
          }
          final goalState = await goalsFuture;
          if (isStale()) return;
          if (!_ownerMatches(repository.currentUserId, owner)) {
            onOwnerChanged();
            return;
          }
          onFailure(
            error: _mealFailure(kind),
            goals: goalState.unavailable ? null : goalState.goals,
            goalsUnavailable: goalState.unavailable,
            unauthenticated: false,
          );
          return;
        }
        partial = true;
        failed = true;
        break;
      }
      final page = (result as MealRepositorySuccess<List<MealEntry>>).value;
      if (page.any(
        (entry) =>
            !_ownerMatches(entry.ownerUserId, owner) ||
            entry.calendarDate.isBefore(bounds.from) ||
            entry.calendarDate.isAfter(bounds.through),
      )) {
        if (entries.isEmpty) {
          final hasOwnershipMismatch = page.any(
            (entry) => !_ownerMatches(entry.ownerUserId, owner),
          );
          if (hasOwnershipMismatch) {
            onFailure(
              error: 'Nutrition history could not be verified.',
              goals: null,
              goalsUnavailable: true,
              unauthenticated: false,
            );
            return;
          }
          final goalState = await goalsFuture;
          if (isStale()) return;
          if (!_ownerMatches(repository.currentUserId, owner)) {
            onOwnerChanged();
            return;
          }
          onFailure(
            error: 'Nutrition history could not be verified.',
            goals: goalState.unavailable ? null : goalState.goals,
            goalsUnavailable: goalState.unavailable,
            unauthenticated: false,
          );
          return;
        }
        partial = true;
        failed = true;
        break;
      }
      var ordered = true;
      for (var index = 1; index < page.length; index++) {
        if (_compareMealHistory(page[index - 1], page[index]) <= 0) {
          ordered = false;
          break;
        }
      }
      if (!ordered ||
          (cursor != null &&
              page.isNotEmpty &&
              _compareMealHistory(cursor, page.first) <= 0)) {
        if (entries.isEmpty) {
          final goalState = await goalsFuture;
          if (isStale()) return;
          if (!_ownerMatches(repository.currentUserId, owner)) {
            onOwnerChanged();
            return;
          }
          onFailure(
            error: 'Nutrition history could not be verified.',
            goals: goalState.unavailable ? null : goalState.goals,
            goalsUnavailable: goalState.unavailable,
            unauthenticated: false,
          );
          return;
        }
        partial = true;
        failed = true;
        break;
      }
      for (final entry in page) {
        if (seenIds.add(entry.id)) entries.add(entry);
      }
      if (page.length < pageSize) break;
      final next = page.last;
      if (cursor != null && _compareMealHistory(cursor, next) <= 0) {
        partial = true;
        failed = true;
        break;
      }
      cursor = next;
      if (pageNumber == maxPages - 1) partial = true;
    }

    final goalState = await goalsFuture;
    if (isStale()) return;
    if (!_ownerMatches(repository.currentUserId, owner)) {
      onOwnerChanged();
      return;
    }
    final goals = goalState.unavailable ? null : goalState.goals;
    final analytics = NutritionRangeAnalytics.calculate(
      entries: entries,
      from: bounds.from,
      through: bounds.through,
      currentGoals: goals,
      isPartial: partial,
      now: snapshotNow,
    );
    if (isStale()) return;
    if (!_ownerMatches(repository.currentUserId, owner)) {
      onOwnerChanged();
      return;
    }
    onLoaded(
      analytics: analytics,
      goals: goals,
      partial: partial,
      goalsUnavailable: goalState.unavailable,
      error: failed && entries.isEmpty
          ? 'Nutrition history is unavailable.'
          : null,
    );
  }

  void _clearNutritionForOwnerChange() {
    if (!mounted) return;
    setState(() {
      _nutritionAnalytics = null;
      _nutritionGoals = null;
      _nutritionOwner = _mealRepository?.currentUserId;
      _nutritionLoading = false;
      _nutritionPartial = false;
      _nutritionGoalsUnavailable = true;
      _nutritionUnauthenticated = _isSessionSignedOut;
      _nutritionError = 'Nutrition history changed accounts. Retry to reload.';
    });
  }

  void _clearGoalNutritionForOwnerChange() {
    if (!mounted) return;
    setState(() {
      _goalNutritionAnalytics = null;
      _goalNutritionGoals = null;
      _goalNutritionOwner = _mealRepository?.currentUserId;
      _goalNutritionLoading = false;
      _goalNutritionPartial = false;
      _goalNutritionGoalsUnavailable = true;
      _goalNutritionUnauthenticated = _isSessionSignedOut;
      _goalNutritionError =
          'Nutrition history changed accounts. Retry to reload.';
    });
  }

  Future<MealRepositoryResult<List<MealEntry>>> _readNutritionPage(
    MealRepository repository, {
    required DateTime from,
    required DateTime through,
    required MealEntry? before,
    required int limit,
  }) async {
    try {
      return await repository.listHistory(
        from: from,
        through: through,
        before: before,
        limit: limit,
      );
    } on Object {
      return const MealRepositoryFailure(MealRepositoryFailureKind.unexpected);
    }
  }

  WeightHistoryRange get _weightRange => switch (_range) {
    ProgressAnalyticsRange.sevenDays => WeightHistoryRange.sevenDays,
    ProgressAnalyticsRange.thirtyDays => WeightHistoryRange.thirtyDays,
    ProgressAnalyticsRange.ninetyDays => WeightHistoryRange.ninetyDays,
    ProgressAnalyticsRange.allHistory => WeightHistoryRange.allHistory,
  };

  ({WeightGoalContextStatus status, String label}) get _weightGoalContext {
    final tracking = _weightGoalTracking;
    if (_weightGoalUnavailable ||
        _weightGoalHistoryUnavailable ||
        tracking.isPartial) {
      return (
        status: WeightGoalContextStatus.unavailable,
        label: 'Goal direction is unavailable from the saved history.',
      );
    }
    if (_weightGoal == null) {
      return (
        status: WeightGoalContextStatus.neutral,
        label: 'Weight movement is shown neutrally because no target is set.',
      );
    }
    if (tracking.baselineUnavailable) {
      return (
        status: WeightGoalContextStatus.unavailable,
        label: 'Starting weight is unavailable. Log a weight measurement or set your current weight in Profile to track goal progress.',
      );
    }
    if (tracking.insufficientMeasurementHistory) {
      return (
        status: WeightGoalContextStatus.neutral,
        label:
            'Log another measurement to compare progress toward your target.',
      );
    }
    if (tracking.direction == WeightGoalDirection.undetermined ||
        tracking.amountAchievedKg == null) {
      return (
        status: WeightGoalContextStatus.neutral,
        label: 'There is not enough saved history to classify movement toward the target.',
      );
    }
    if (tracking.targetReached) {
      return (
        status: WeightGoalContextStatus.neutral,
        label: 'The latest saved measurement has reached the configured target; further movement is not classified.',
      );
    }
    if (tracking.amountAchievedKg!.abs() < 0.005) {
      return (
        status: WeightGoalContextStatus.unchanged,
        label: 'No measurable movement toward the configured target yet.',
      );
    }
    final direction = tracking.direction == WeightGoalDirection.gain
        ? 'weight-gain'
        : 'weight-loss';
    if (tracking.amountAchievedKg! > 0) {
      return (
        status: WeightGoalContextStatus.toward,
        label:
            'Saved measurements since this goal began are moving toward your $direction target.',
      );
    }
    return (
      status: WeightGoalContextStatus.away,
      label: 'Saved measurements since this goal began are moving away from your configured target.',
    );
  }

  bool get _latestWeightOutsideSelectedRange {
    final measuredOn = _latestWeightMeasuredOn;
    if (measuredOn == null) return false;
    final (from, through) = _weightRange.bounds(now: _snapshotNow);
    return measuredOn.isBefore(from) || measuredOn.isAfter(through);
  }

  Future<void> _loadWeight({DateTime? snapshotNow}) async {
    if (snapshotNow == null && _refreshIfCalendarDateRolledOver()) return;
    final effectiveNow = snapshotNow ?? _snapshotNow;
    final expectedRequest = _weightRequest + 1;
    try {
      await _loadWeightSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _weightRequest != expectedRequest) return;
      setState(() {
        _weightAnalytics = null;
        _weightGoal = null;
        _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
          goal: null,
          records: const [],
        );
        _weightGoalHistoryUnavailable = true;
        _latestWeightKg = null;
        _latestWeightMeasuredOn = null;
        _weightGoalUnavailable = true;
        _latestWeightUnavailable = false;
        _weightLoading = false;
        _weightError =
            'Weight history is temporarily unavailable. Please retry.';
      });
    }
  }

  Future<void> _loadWeightSafely({required DateTime snapshotNow}) async {
    final repositories = _weightRepositories;
    if (repositories == null) {
      setState(() {
        _weightAnalytics = null;
        _weightGoal = null;
        _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
          goal: null,
          records: const [],
        );
        _weightGoalHistoryUnavailable = true;
        _latestWeightKg = null;
        _latestWeightMeasuredOn = null;
        _weightGoalUnavailable = false;
        _latestWeightUnavailable = false;
        _weightLoading = false;
      });
      return;
    }
    if (_isSessionSignedOut) {
      setState(() {
        _weightAnalytics = null;
        _weightGoal = null;
        _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
          goal: null,
          records: const [],
        );
        _weightGoalHistoryUnavailable = true;
        _latestWeightKg = null;
        _latestWeightMeasuredOn = null;
        _weightGoalUnavailable = true;
        _latestWeightUnavailable = false;
        _weightLoading = false;
        _weightError = null;
        _weightOwner = null;
      });
      return;
    }
    final request = ++_weightRequest;
    final owner = repositories.currentUserId;
    setState(() {
      if (!_ownerMatches(_weightOwner, owner)) {
        _weightAnalytics = null;
        _weightGoal = null;
        _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
          goal: null,
          records: const [],
        );
        _weightGoalHistoryUnavailable = false;
        _latestWeightKg = null;
        _latestWeightMeasuredOn = null;
        _weightError = null;
        _weightGoalUnavailable = false;
        _latestWeightUnavailable = false;
      }
      _weightOwner = owner;
      _weightLoading = true;
      _weightError = null;
    });
    final results = await Future.wait<Object>([
      loadWeightHistoryAnalytics(
        repository: repositories.records,
        range: _weightRange,
        now: snapshotNow,
      ),
      _readWeightGoal(repositories.goals),
    ]);
    if (!mounted || request != _weightRequest) return;
    if (!_ownerMatches(repositories.currentUserId, owner)) {
      setState(() {
        _weightAnalytics = null;
        _weightGoal = null;
        _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
          goal: null,
          records: const [],
        );
        _weightGoalHistoryUnavailable = true;
        _latestWeightKg = null;
        _latestWeightMeasuredOn = null;
        _weightLoading = false;
        _weightGoalUnavailable = true;
        _latestWeightUnavailable = false;
        _weightError = 'Your account changed while weight data was loading.';
        _weightOwner = null;
      });
      return;
    }
    final history = results[0] as WeightResult<WeightHistoryAnalytics>;
    final goal = results[1] as WeightResult<WeightGoal?>;
    final analytics = history is WeightSuccess<WeightHistoryAnalytics>
        ? history.value
        : null;
    final latestResult = analytics?.latestWeightKg == null
        ? await _readLatestWeight(repositories.records)
        : null;
    if (!mounted || request != _weightRequest) return;
    if (!_ownerMatches(repositories.currentUserId, owner)) {
      setState(() {
        _weightAnalytics = null;
        _weightGoal = null;
        _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
          goal: null,
          records: const [],
        );
        _weightGoalHistoryUnavailable = true;
        _latestWeightKg = null;
        _latestWeightMeasuredOn = null;
        _weightLoading = false;
        _weightGoalUnavailable = true;
        _latestWeightUnavailable = false;
        _weightError = 'Your account changed while weight data was loading.';
        _weightOwner = null;
      });
      return;
    }
    final latestRecord = latestResult is WeightSuccess<WeightRecord?>
        ? latestResult.value
        : null;
    final goalValue = goal is WeightSuccess<WeightGoal?> ? goal.value : null;
    final ownershipMismatch =
        owner != null &&
        ((analytics?.recordsChronological ?? const <WeightRecord>[]).any(
              (record) => !_ownerMatches(record.ownerUserId, owner),
            ) ||
            (latestRecord != null &&
                !_ownerMatches(latestRecord.ownerUserId, owner)) ||
            (goalValue != null &&
                !_ownerMatches(goalValue.ownerUserId, owner)));
    if (ownershipMismatch) {
      setState(() {
        _weightAnalytics = null;
        _weightGoal = null;
        _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
          goal: null,
          records: const [],
        );
        _weightGoalHistoryUnavailable = true;
        _latestWeightKg = null;
        _latestWeightMeasuredOn = null;
        _weightLoading = false;
        _weightGoalUnavailable = false;
        _latestWeightUnavailable = false;
        _weightError = 'Weight data is unavailable for this account.';
        _weightOwner = null;
      });
      return;
    }
    var goalHistory = _weightRange == WeightHistoryRange.allHistory
        ? analytics
        : null;
    var goalHistoryUnavailable =
        goalValue != null &&
        _weightRange == WeightHistoryRange.allHistory &&
        analytics == null;
    if (goalValue != null && _weightRange != WeightHistoryRange.allHistory) {
      goalHistoryUnavailable = true;
      WeightResult<WeightHistoryAnalytics> allHistory;
      try {
        allHistory = await loadWeightHistoryAnalytics(
          repository: repositories.records,
          range: WeightHistoryRange.allHistory,
          now: snapshotNow,
        );
      } on Object {
        allHistory = const WeightFailure(WeightFailureKind.unavailable);
      }
      if (!mounted || request != _weightRequest) return;
      if (!_ownerMatches(repositories.currentUserId, owner)) {
        setState(() {
          _weightAnalytics = null;
          _weightGoal = null;
          _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
            goal: null,
            records: const [],
          );
          _weightGoalHistoryUnavailable = true;
          _latestWeightKg = null;
          _latestWeightMeasuredOn = null;
          _weightLoading = false;
          _weightGoalUnavailable = true;
          _latestWeightUnavailable = false;
          _weightError = 'Your account changed while weight data was loading.';
          _weightOwner = null;
        });
        return;
      }
      if (allHistory case WeightSuccess<WeightHistoryAnalytics>(:final value)) {
        if (owner != null &&
            value.recordsChronological.any(
              (record) => !_ownerMatches(record.ownerUserId, owner),
            )) {
          goalHistoryUnavailable = true;
        } else {
          goalHistory = value;
          goalHistoryUnavailable = false;
        }
      } else {
        goalHistoryUnavailable = true;
      }
    }
    final (profileWeightKg, fitnessTargetsWeightKg) =
        await _readProfileBaselineWeights(owner);
    if (!mounted || request != _weightRequest) return;
    final tracking = WeightGoalTrackingAnalytics.calculate(
      goal: goalValue,
      records: goalValue == null || goalHistoryUnavailable
          ? analytics?.recordsChronological ??
                (latestRecord == null ? const <WeightRecord>[] : [latestRecord])
          : goalHistory?.recordsChronological ?? const <WeightRecord>[],
      profileWeightKg: profileWeightKg,
      fitnessTargetsWeightKg: fitnessTargetsWeightKg,
      isPartial: goalHistory?.isPartial ?? false,
      historyUnavailable: goalHistoryUnavailable,
      now: snapshotNow,
    );
    setState(() {
      _weightAnalytics = analytics;
      _latestWeightKg = analytics?.latestWeightKg ?? latestRecord?.weightKg;
      _latestWeightMeasuredOn =
          analytics?.recordsChronological.lastOrNull?.measuredOn ??
          latestRecord?.measuredOn;
      _latestWeightUnavailable = latestResult is WeightFailure<WeightRecord?>;
      _weightGoal = goal is WeightSuccess<WeightGoal?> ? goal.value : null;
      _weightGoalUnavailable = goal is WeightFailure<WeightGoal?>;
      _weightGoalTracking = tracking;
      _weightGoalHistoryUnavailable = goalHistoryUnavailable;
      _weightLoading = false;
      _weightError = history is WeightFailure<WeightHistoryAnalytics>
          ? _weightFailureMessage(history.kind)
          : null;
    });
  }

  Future<(double?, double?)> _readProfileBaselineWeights(String? owner) async {
    final profileRepositories = _profileRepositories;
    if (profileRepositories == null) return (null, null);
    double? profileWeightKg;
    double? fitnessTargetsWeightKg;
    final fitnessProfileRepo = profileRepositories.fitnessProfile;
    final profileOwner = owner ?? fitnessProfileRepo.currentUserId;
    if (profileOwner != null &&
        _ownerMatches(fitnessProfileRepo.currentUserId, profileOwner)) {
      try {
        final result = await fitnessProfileRepo.loadCurrentFitnessProfile();
        if (_ownerMatches(fitnessProfileRepo.currentUserId, profileOwner) &&
            result is ProfileDataSuccess<FitnessProfile?>) {
          final profile = result.value;
          if (profile != null && _ownerMatches(profile.userId, profileOwner)) {
            profileWeightKg = profile.currentWeightKg;
          }
        }
      } on Object {
        profileWeightKg = null;
      }
    }
    final fitnessTargetsRepo = profileRepositories.fitnessTargets;
    final targetsOwner = owner ?? fitnessTargetsRepo.currentUserId;
    if (targetsOwner != null &&
        _ownerMatches(fitnessTargetsRepo.currentUserId, targetsOwner)) {
      try {
        final result = await fitnessTargetsRepo.loadCurrentFitnessTargets();
        if (_ownerMatches(fitnessTargetsRepo.currentUserId, targetsOwner) &&
            result is ProfileDataSuccess<FitnessTargets?>) {
          final targets = result.value;
          if (targets != null && _ownerMatches(targets.userId, targetsOwner)) {
            fitnessTargetsWeightKg = targets.currentWeightKg;
          }
        }
      } on Object {
        fitnessTargetsWeightKg = null;
      }
    }
    return (profileWeightKg, fitnessTargetsWeightKg);
  }

  Future<WeightResult<WeightGoal?>> _readWeightGoal(
    WeightGoalRepository repository,
  ) async {
    try {
      return await repository.getCurrent();
    } on Object {
      return const WeightFailure(WeightFailureKind.unexpected);
    }
  }

  Future<WeightResult<WeightRecord?>> _readLatestWeight(
    WeightRecordRepository repository,
  ) async {
    try {
      return await repository.getLatest();
    } on Object {
      return const WeightFailure(WeightFailureKind.unexpected);
    }
  }

  String _weightFailureMessage(WeightFailureKind kind) => switch (kind) {
    WeightFailureKind.unauthenticated =>
      'Sign in again to view weight progress.',
    WeightFailureKind.ownershipMismatch || WeightFailureKind.permissionDenied =>
      'Weight progress is unavailable for this account.',
    WeightFailureKind.invalidData => 'Saved weight history could not be read.',
    WeightFailureKind.conflict => 'Weight history changed. Refresh to retry.',
    WeightFailureKind.notFound => 'Weight history is unavailable.',
    WeightFailureKind.unavailable || WeightFailureKind.unexpected =>
      'Weight progress is temporarily unavailable. Please retry.',
  };

  Future<void> _openWeightHistory() async {
    final repositories = _weightRepositories;
    if (repositories == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WeightHistoryPage(
          repositories: repositories,
          initialRange: _weightRange,
        ),
      ),
    );
    if (!mounted) return;
    _invalidateWeeklyAndActivity();
    unawaited(_loadWeight());
  }

  Future<void> _manageWeightGoal() async {
    final repositories = _weightRepositories;
    if (repositories == null) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WeightGoalFormPage(
          repository: repositories.goals,
          goal: _weightGoal,
          recordsRepository: repositories.records,
        ),
      ),
    );
    if (!mounted) return;
    _invalidateWeeklyAndActivity();
    unawaited(_loadWeight());
  }

  Future<void> _manageNutritionGoals() async {
    final repository = _nutritionGoalsRepository;
    if (repository == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => NutritionGoalsPage(repository: repository),
      ),
    );
    if (!mounted) return;
    _invalidateWeeklyAndActivity();
    unawaited(_loadNutrition());
    if (_goalCompletionNeedsDedicatedWindow) {
      unawaited(_loadGoalNutrition());
    }
  }

  Future<void> _manageHydrationGoal() async {
    final goals = _hydrationGoalRepository;
    if (goals == null || _isSessionSignedOut) return;
    final ownerBeforePush = _currentActivityOwner();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => HydrationGoalFormPage(repository: goals),
      ),
    );
    if (!mounted ||
        saved != true ||
        _isSessionSignedOut ||
        !_ownerMatches(ownerBeforePush, _currentActivityOwner())) {
      return;
    }
    _invalidateWeeklyAndActivity();
    unawaited(_loadHydration());
    if (_goalCompletionNeedsDedicatedWindow) {
      unawaited(_loadGoalHydration());
    }
  }

  Future<void> _manageStepsGoal() async {
    final repository = _stepsRepository;
    if (repository == null) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => StepGoalFormPage(repository: repository),
      ),
    );
    if (!mounted) return;
    _invalidateWeeklyAndActivity();
    unawaited(_loadSteps());
    if (_goalCompletionNeedsDedicatedWindow) {
      unawaited(_loadGoalSteps());
    }
  }

  Future<void> _loadHydration({DateTime? snapshotNow}) async {
    if (snapshotNow == null && _refreshIfCalendarDateRolledOver()) return;
    final effectiveNow = snapshotNow ?? _snapshotNow;
    final expectedRequest = _hydrationRequest + 1;
    try {
      await _loadHydrationSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _hydrationRequest != expectedRequest) return;
      setState(() {
        _hydrationSummary = null;
        _hydrationGoal = null;
        _hydrationGoalUnavailable = true;
        _hydrationPartial = false;
        _hydrationLoading = false;
        _hydrationError =
            'Hydration progress is temporarily unavailable. Please retry.';
      });
    }
  }

  Future<void> _loadGoalHydration({DateTime? snapshotNow}) async {
    if (snapshotNow == null && _refreshIfCalendarDateRolledOver()) return;
    if (!_goalCompletionNeedsDedicatedWindow) return;
    final effectiveNow = snapshotNow ?? _snapshotNow;
    final expectedRequest = _goalHydrationRequest + 1;
    try {
      await _loadGoalHydrationSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _goalHydrationRequest != expectedRequest) return;
      setState(() {
        _goalHydrationSummary = null;
        _goalHydrationGoal = null;
        _goalHydrationGoalUnavailable = true;
        _goalHydrationPartial = false;
        _goalHydrationLoading = false;
        _goalHydrationError =
            'Hydration progress is temporarily unavailable. Please retry.';
      });
    }
  }

  Future<void> _loadHydrationSafely({required DateTime snapshotNow}) async {
    final request = ++_hydrationRequest;
    await _loadHydrationWindow(
      bounds: _calendarBoundsFor(snapshotNow),
      isStale: () => !mounted || request != _hydrationRequest,
      currentOwner: _hydrationOwner,
      onSignedOut: () {
        setState(() {
          _hydrationSummary = null;
          _hydrationGoal = null;
          _hydrationOwner = null;
          _hydrationGoalUnavailable = true;
          _hydrationUnauthenticated = true;
          _hydrationPartial = false;
          _hydrationLoading = false;
          _hydrationError = null;
        });
      },
      onMissingRepository: () {
        setState(() {
          _hydrationSummary = null;
          _hydrationGoal = null;
          _hydrationGoalUnavailable = true;
          _hydrationUnauthenticated = false;
          _hydrationPartial = false;
          _hydrationLoading = false;
          _hydrationError = 'Hydration progress is unavailable.';
        });
      },
      onStartLoad: (owner, ownerChanged) {
        setState(() {
          if (ownerChanged) {
            _hydrationSummary = null;
            _hydrationGoal = null;
            _hydrationGoalUnavailable = false;
          }
          _hydrationOwner = owner;
          _hydrationLoading = true;
          _hydrationUnauthenticated = false;
          _hydrationError = null;
          _hydrationPartial = false;
        });
      },
      onFailure: ({
        required goal,
        required goalUnavailable,
        required unauthenticated,
        required error,
      }) {
        setState(() {
          _hydrationSummary = null;
          _hydrationGoal = goal;
          _hydrationPartial = false;
          _hydrationLoading = false;
          _hydrationUnauthenticated = unauthenticated;
          _hydrationError = error;
          _hydrationGoalUnavailable = goalUnavailable;
        });
      },
      onLoaded: ({
        required summary,
        required goal,
        required goalUnavailable,
        required partial,
      }) {
        setState(() {
          _hydrationSummary = summary;
          _hydrationGoal = goal;
          _hydrationGoalUnavailable = goalUnavailable;
          _hydrationUnauthenticated = false;
          _hydrationPartial = partial;
          _hydrationLoading = false;
          _hydrationError = null;
        });
      },
    );
  }

  Future<void> _loadGoalHydrationSafely({required DateTime snapshotNow}) async {
    final request = ++_goalHydrationRequest;
    await _loadHydrationWindow(
      bounds: _goalCompletionBoundsFor(snapshotNow),
      isStale: () => !mounted || request != _goalHydrationRequest,
      currentOwner: _goalHydrationOwner,
      onSignedOut: () {
        setState(() {
          _goalHydrationSummary = null;
          _goalHydrationGoal = null;
          _goalHydrationOwner = null;
          _goalHydrationGoalUnavailable = true;
          _goalHydrationUnauthenticated = true;
          _goalHydrationPartial = false;
          _goalHydrationLoading = false;
          _goalHydrationError = null;
        });
      },
      onMissingRepository: () {
        setState(() {
          _goalHydrationSummary = null;
          _goalHydrationGoal = null;
          _goalHydrationGoalUnavailable = true;
          _goalHydrationUnauthenticated = false;
          _goalHydrationPartial = false;
          _goalHydrationLoading = false;
          _goalHydrationError = 'Hydration progress is unavailable.';
        });
      },
      onStartLoad: (owner, ownerChanged) {
        setState(() {
          if (ownerChanged) {
            _goalHydrationSummary = null;
            _goalHydrationGoal = null;
            _goalHydrationGoalUnavailable = false;
          }
          _goalHydrationOwner = owner;
          _goalHydrationLoading = true;
          _goalHydrationUnauthenticated = false;
          _goalHydrationError = null;
          _goalHydrationPartial = false;
        });
      },
      onFailure: ({
        required goal,
        required goalUnavailable,
        required unauthenticated,
        required error,
      }) {
        setState(() {
          _goalHydrationSummary = null;
          _goalHydrationGoal = goal;
          _goalHydrationPartial = false;
          _goalHydrationLoading = false;
          _goalHydrationUnauthenticated = unauthenticated;
          _goalHydrationError = error;
          _goalHydrationGoalUnavailable = goalUnavailable;
        });
      },
      onLoaded: ({
        required summary,
        required goal,
        required goalUnavailable,
        required partial,
      }) {
        setState(() {
          _goalHydrationSummary = summary;
          _goalHydrationGoal = goal;
          _goalHydrationGoalUnavailable = goalUnavailable;
          _goalHydrationUnauthenticated = false;
          _goalHydrationPartial = partial;
          _goalHydrationLoading = false;
          _goalHydrationError = null;
        });
      },
    );
  }

  Future<void> _loadHydrationWindow({
    required ({DateTime from, DateTime through}) bounds,
    required bool Function() isStale,
    required String? currentOwner,
    required VoidCallback onSignedOut,
    required VoidCallback onMissingRepository,
    required void Function(String? owner, bool ownerChanged) onStartLoad,
    required void Function({
      required HydrationGoal? goal,
      required bool goalUnavailable,
      required bool unauthenticated,
      required String error,
    }) onFailure,
    required void Function({
      required HydrationPeriodAnalytics summary,
      required HydrationGoal? goal,
      required bool goalUnavailable,
      required bool partial,
    }) onLoaded,
  }) async {
    if (_isSessionSignedOut) {
      onSignedOut();
      return;
    }
    final owner = _currentActivityOwner();
    final repo = _hydrationRepository;
    final goalRepository = _hydrationGoalRepository;
    if (repo == null && goalRepository == null) {
      onMissingRepository();
      return;
    }
    onStartLoad(owner, !_ownerMatches(owner, currentOwner));
    final goalResult = await _readHydrationGoal(goalRepository);
    if (isStale()) return;
    if (!_ownerMatches(_currentActivityOwner(), owner)) {
      onFailure(
        goal: null,
        goalUnavailable: false,
        unauthenticated: false,
        error: 'Hydration history changed accounts. Retry to reload.',
      );
      return;
    }
    if (goalResult
        case HydrationFailure<HydrationGoal?>(
          kind: HydrationFailureKind.unauthenticated,
        )) {
      onFailure(
        goal: null,
        goalUnavailable: true,
        unauthenticated: true,
        error: 'Sign in again to view hydration progress.',
      );
      return;
    }
    var goal = goalResult is HydrationSuccess<HydrationGoal?>
        ? goalResult.value
        : null;
    var goalUnavailable = goalResult is HydrationFailure<HydrationGoal?>;
    if (goal != null && owner != null && !_ownerMatches(goal.userId, owner)) {
      goal = null;
      goalUnavailable = true;
    }
    if (repo == null) {
      onFailure(
        goal: goal,
        goalUnavailable: goalUnavailable,
        unauthenticated: false,
        error: 'Hydration progress is unavailable.',
      );
      return;
    }
    final from = bounds.from;
    final today = bounds.through;
    final rows = <HydrationEntry>[];
    final seenIds = <String>{};
    DateTime? beforeDate;
    String? beforeId;
    var pagesRead = 0;
    var partial = false;
    const pageSize = 100;
    const maxPages = 100;
    while (pagesRead < maxPages) {
      final result = await _readHydrationHistoryPage(
        repo,
        from: from,
        through: today,
        beforeDate: beforeDate,
        beforeId: beforeId,
        limit: pageSize,
      );
      if (isStale()) return;
      if (!_ownerMatches(_currentActivityOwner(), owner)) {
        onFailure(
          goal: null,
          goalUnavailable: false,
          unauthenticated: false,
          error: 'Hydration history changed accounts. Retry to reload.',
        );
        return;
      }
      if (result case HydrationFailure<List<HydrationEntry>>(:final kind)) {
        if (pagesRead > 0) {
          partial = true;
          break;
        }
        final isAuthFailure = kind == HydrationFailureKind.unauthenticated;
        final isOwnershipFailure =
            kind == HydrationFailureKind.ownershipMismatch;
        onFailure(
          goal: isAuthFailure || isOwnershipFailure ? null : goal,
          goalUnavailable: isAuthFailure || isOwnershipFailure
              ? true
              : goalUnavailable,
          unauthenticated: isAuthFailure,
          error: isAuthFailure
              ? 'Sign in again to view hydration progress.'
              : 'Hydration progress is temporarily unavailable. Please retry.',
        );
        return;
      }
      final page = (result as HydrationSuccess<List<HydrationEntry>>).value;
      if (page.isEmpty) break;
      if (owner != null &&
          page.any((row) => !_ownerMatches(row.userId, owner))) {
        onFailure(
          goal: null,
          goalUnavailable: true,
          unauthenticated: false,
          error: 'Hydration history could not be verified.',
        );
        return;
      }
      var ordered = true;
      for (var index = 1; index < page.length; index++) {
        if (_compareHydration(page[index - 1], page[index]) <= 0) {
          ordered = false;
          break;
        }
      }
      if (!ordered ||
          (beforeDate != null &&
              _compareHydrationCursor(page.first, beforeDate, beforeId!) >=
                  0)) {
        partial = true;
        break;
      }
      for (final row in page) {
        if (seenIds.add(row.id)) {
          rows.add(row);
        } else {
          partial = true;
        }
      }
      pagesRead++;
      if (page.length < pageSize) break;
      if (pagesRead == maxPages) {
        partial = true;
        break;
      }
      beforeDate = page.last.consumedDate;
      beforeId = page.last.id;
    }
    final summary = HydrationPeriodAnalytics.calculate(
      entries: rows,
      from: from,
      through: today,
      dailyGoalMl: goal?.targetMl,
    );
    onLoaded(
      summary: summary,
      goal: goal,
      goalUnavailable: goalUnavailable,
      partial: partial,
    );
  }

  Future<HydrationResult<HydrationGoal?>?> _readHydrationGoal(
    HydrationGoalRepository? repository,
  ) async {
    if (repository == null) return null;
    try {
      return await repository.getCurrent();
    } on Object {
      return const HydrationFailure(HydrationFailureKind.unexpected);
    }
  }

  Future<HydrationResult<List<HydrationEntry>>> _readHydrationHistoryPage(
    HydrationEntryRepository repository, {
    required DateTime from,
    required DateTime through,
    required DateTime? beforeDate,
    required String? beforeId,
    required int limit,
  }) async {
    try {
      return await repository.listHistory(
        from: from,
        through: through,
        beforeDate: beforeDate,
        beforeId: beforeId,
        limit: limit,
      );
    } on Object {
      return const HydrationFailure(HydrationFailureKind.unexpected);
    }
  }

  Future<void> _openHydrationDate(DateTime date) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HydrationPage(
          entryRepository: _hydrationRepository,
          goalRepository: _hydrationGoalRepository,
          initialDate: date,
        ),
      ),
    );
    if (!mounted) return;
    _invalidateWeeklyAndActivity();
    unawaited(_loadHydration());
    if (_goalCompletionNeedsDedicatedWindow) {
      unawaited(_loadGoalHydration());
    }
  }

  (DateTime, DateTime) _stepBounds([DateTime? now]) {
    final bounds = _calendarBoundsFor(now ?? _snapshotNow);
    return (bounds.from, bounds.through);
  }

  Future<void> _loadSteps({DateTime? snapshotNow}) async {
    if (snapshotNow == null && _refreshIfCalendarDateRolledOver()) return;
    final effectiveNow = snapshotNow ?? _snapshotNow;
    final expectedRequest = _stepsRequest + 1;
    try {
      await _loadStepsSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _stepsRequest != expectedRequest) return;
      setState(() {
        _stepsSummary = null;
        _stepsRecords = const [];
        _stepsGoal = null;
        _stepsGoalUnavailable = true;
        _stepsPartial = false;
        _stepsLoading = false;
        _stepsError =
            'Daily step progress is temporarily unavailable. Please retry.';
      });
    }
  }

  Future<void> _loadGoalSteps({DateTime? snapshotNow}) async {
    if (snapshotNow == null && _refreshIfCalendarDateRolledOver()) return;
    if (!_goalCompletionNeedsDedicatedWindow) return;
    final effectiveNow = snapshotNow ?? _snapshotNow;
    final expectedRequest = _goalStepsRequest + 1;
    try {
      await _loadGoalStepsSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _goalStepsRequest != expectedRequest) return;
      setState(() {
        _goalStepsRecords = const [];
        _goalStepsGoal = null;
        _goalStepsGoalUnavailable = true;
        _goalStepsPartial = false;
        _goalStepsLoading = false;
        _goalStepsError =
            'Daily step progress is temporarily unavailable. Please retry.';
      });
    }
  }

  Future<void> _loadStepsSafely({required DateTime snapshotNow}) async {
    final request = ++_stepsRequest;
    final (from, through) = _stepBounds(snapshotNow);
    await _loadStepsWindow(
      from: from,
      through: through,
      isStale: () => !mounted || request != _stepsRequest,
      onSignedOut: () {
        setState(() {
          _stepsSummary = null;
          _stepsRecords = const [];
          _stepsGoal = null;
          _stepsGoalUnavailable = true;
          _stepsUnauthenticated = true;
          _stepsPartial = false;
          _stepsLoading = false;
          _stepsError = null;
        });
      },
      onMissingRepository: () {
        setState(() {
          _stepsLoading = false;
          _stepsError = 'Daily step progress is unavailable for this session.';
          _stepsSummary = null;
          _stepsRecords = const [];
          _stepsGoal = null;
          _stepsGoalUnavailable = true;
          _stepsUnauthenticated = false;
        });
      },
      onStartLoad: () {
        setState(() {
          _stepsLoading = true;
          _stepsError = null;
          _stepsGoalUnavailable = false;
          _stepsUnauthenticated = false;
          _stepsPartial = false;
          _stepsRecords = const [];
        });
      },
      onFailure: ({
        required goal,
        required goalUnavailable,
        required unauthenticated,
        required error,
      }) {
        setState(() {
          _stepsSummary = null;
          _stepsRecords = const [];
          _stepsPartial = false;
          _stepsLoading = false;
          _stepsUnauthenticated = unauthenticated;
          _stepsError = error;
          _stepsGoal = goal;
          _stepsGoalUnavailable = goalUnavailable;
        });
      },
      onLoaded: ({
        required summary,
        required records,
        required goal,
        required goalUnavailable,
        required partial,
      }) {
        setState(() {
          _stepsSummary = summary;
          _stepsRecords = records;
          _stepsGoal = goal;
          _stepsGoalUnavailable = goalUnavailable;
          _stepsUnauthenticated = false;
          _stepsPartial = partial;
          _stepsLoading = false;
          _stepsError = null;
        });
      },
    );
  }

  Future<void> _loadGoalStepsSafely({required DateTime snapshotNow}) async {
    final request = ++_goalStepsRequest;
    final bounds = _goalCompletionBoundsFor(snapshotNow);
    await _loadStepsWindow(
      from: bounds.from,
      through: bounds.through,
      isStale: () => !mounted || request != _goalStepsRequest,
      onSignedOut: () {
        setState(() {
          _goalStepsRecords = const [];
          _goalStepsGoal = null;
          _goalStepsGoalUnavailable = true;
          _goalStepsUnauthenticated = true;
          _goalStepsPartial = false;
          _goalStepsLoading = false;
          _goalStepsError = null;
        });
      },
      onMissingRepository: () {
        setState(() {
          _goalStepsLoading = false;
          _goalStepsError =
              'Daily step progress is unavailable for this session.';
          _goalStepsRecords = const [];
          _goalStepsGoal = null;
          _goalStepsGoalUnavailable = true;
          _goalStepsUnauthenticated = false;
        });
      },
      onStartLoad: () {
        setState(() {
          _goalStepsLoading = true;
          _goalStepsError = null;
          _goalStepsGoalUnavailable = false;
          _goalStepsUnauthenticated = false;
          _goalStepsPartial = false;
          _goalStepsRecords = const [];
        });
      },
      onFailure: ({
        required goal,
        required goalUnavailable,
        required unauthenticated,
        required error,
      }) {
        setState(() {
          _goalStepsRecords = const [];
          _goalStepsPartial = false;
          _goalStepsLoading = false;
          _goalStepsUnauthenticated = unauthenticated;
          _goalStepsError = error;
          _goalStepsGoal = goal;
          _goalStepsGoalUnavailable = goalUnavailable;
        });
      },
      onLoaded: ({
        required summary,
        required records,
        required goal,
        required goalUnavailable,
        required partial,
      }) {
        setState(() {
          _goalStepsRecords = records;
          _goalStepsGoal = goal;
          _goalStepsGoalUnavailable = goalUnavailable;
          _goalStepsUnauthenticated = false;
          _goalStepsPartial = partial;
          _goalStepsLoading = false;
          _goalStepsError = null;
        });
      },
    );
  }

  Future<void> _loadStepsWindow({
    required DateTime from,
    required DateTime through,
    required bool Function() isStale,
    required VoidCallback onSignedOut,
    required VoidCallback onMissingRepository,
    required VoidCallback onStartLoad,
    required void Function({
      required StepGoal? goal,
      required bool goalUnavailable,
      required bool unauthenticated,
      required String error,
    }) onFailure,
    required void Function({
      required DailyStepsAnalytics summary,
      required List<DailyStepRecord> records,
      required StepGoal? goal,
      required bool goalUnavailable,
      required bool partial,
    }) onLoaded,
  }) async {
    if (_isSessionSignedOut) {
      onSignedOut();
      return;
    }
    final owner = _currentActivityOwner();
    final repository = _stepsRepository;
    if (repository == null) {
      onMissingRepository();
      return;
    }
    onStartLoad();
    final goalResult = await _readStepGoal(repository);
    if (isStale()) return;
    if (!_ownerMatches(_currentActivityOwner(), owner)) {
      onFailure(
        goal: null,
        goalUnavailable: false,
        unauthenticated: false,
        error: 'Step history changed accounts. Retry to reload.',
      );
      return;
    }
    if (goalResult
        case DailyStepsFailure<StepGoal?>(
          kind: DailyStepsFailureKind.unauthenticated,
        )) {
      onFailure(
        goal: null,
        goalUnavailable: true,
        unauthenticated: true,
        error: _stepsFailure(DailyStepsFailureKind.unauthenticated),
      );
      return;
    }
    var goal = switch (goalResult) {
      DailyStepsSuccess<StepGoal?>(:final value) => value,
      DailyStepsFailure<StepGoal?>() => null,
    };
    var goalUnavailable = goalResult is DailyStepsFailure<StepGoal?>;
    if (goal != null && owner != null && !_ownerMatches(goal.userId, owner)) {
      goal = null;
      goalUnavailable = true;
    }
    var summary = DailyStepsAnalytics.calculate(
      records: const [],
      from: from,
      through: through,
      dailyGoal: goal?.dailyTarget,
    );
    DateTime? cursor;
    const pageSize = 100;
    const maxPages = 100;
    var pagesRead = 0;
    var partial = false;
    final allRecords = <DailyStepRecord>[];
    final seenIds = <String>{};
    final seenDates = <DateTime>{};
    while (pagesRead < maxPages) {
      final result = await _readStepHistoryPage(
        repository,
        from: from,
        through: through,
        beforeDate: cursor,
        limit: pageSize,
      );
      if (isStale()) return;
      if (!_ownerMatches(_currentActivityOwner(), owner)) {
        onFailure(
          goal: null,
          goalUnavailable: false,
          unauthenticated: false,
          error: 'Step history changed accounts. Retry to reload.',
        );
        return;
      }
      if (result case DailyStepsFailure<List<DailyStepRecord>>(:final kind)) {
        if (pagesRead > 0) {
          partial = true;
          break;
        }
        final isAuthFailure = kind == DailyStepsFailureKind.unauthenticated;
        final isOwnershipFailure =
            kind == DailyStepsFailureKind.ownershipMismatch;
        onFailure(
          goal: isAuthFailure || isOwnershipFailure ? null : goal,
          goalUnavailable: isAuthFailure || isOwnershipFailure
              ? true
              : goalUnavailable,
          unauthenticated: isAuthFailure,
          error: _stepsFailure(kind),
        );
        return;
      }
      final page = (result as DailyStepsSuccess<List<DailyStepRecord>>).value;
      if (page.isEmpty) break;
      if (owner != null &&
          page.any((row) => !_ownerMatches(row.ownerUserId, owner))) {
        onFailure(
          goal: null,
          goalUnavailable: true,
          unauthenticated: false,
          error: 'Step history could not be verified.',
        );
        return;
      }
      var ordered = true;
      for (var index = 1; index < page.length; index++) {
        if (!page[index - 1].calendarDate.isAfter(page[index].calendarDate)) {
          ordered = false;
          break;
        }
      }
      if (!ordered ||
          (cursor != null && !page.first.calendarDate.isBefore(cursor))) {
        partial = true;
        break;
      }
      final uniquePage = <DailyStepRecord>[];
      for (final row in page) {
        if (seenIds.add(row.id) && seenDates.add(row.calendarDate)) {
          uniquePage.add(row);
        } else {
          partial = true;
        }
      }
      allRecords.addAll(uniquePage);
      summary = summary.merge(
        DailyStepsAnalytics.calculate(
          records: uniquePage,
          from: from,
          through: through,
          dailyGoal: goal?.dailyTarget,
        ),
      );
      cursor = page.last.calendarDate;
      pagesRead++;
      if (page.length < pageSize) break;
      if (pagesRead == maxPages) {
        partial = true;
        break;
      }
    }
    if (isStale()) return;
    onLoaded(
      summary: summary,
      records: List.unmodifiable(allRecords),
      goal: goal,
      goalUnavailable: goalUnavailable,
      partial: partial,
    );
  }

  Future<DailyStepsResult<StepGoal?>> _readStepGoal(
    DailyStepsRepository repository,
  ) async {
    try {
      return await repository.getGoal();
    } on Object {
      return const DailyStepsFailure(DailyStepsFailureKind.unexpected);
    }
  }

  Future<DailyStepsResult<List<DailyStepRecord>>> _readStepHistoryPage(
    DailyStepsRepository repository, {
    required DateTime from,
    required DateTime through,
    required DateTime? beforeDate,
    required int limit,
  }) async {
    try {
      return await repository.list(
        from: from,
        through: through,
        beforeDate: beforeDate,
        limit: limit,
      );
    } on Object {
      return const DailyStepsFailure(DailyStepsFailureKind.unexpected);
    }
  }

  String _stepsFailure(DailyStepsFailureKind kind) => switch (kind) {
    DailyStepsFailureKind.unauthenticated =>
      'Sign in again to view daily step progress.',
    DailyStepsFailureKind.permissionDenied ||
    DailyStepsFailureKind.ownershipMismatch =>
      'Step progress is unavailable for the current account.',
    DailyStepsFailureKind.notFound => 'Daily step data is no longer available.',
    DailyStepsFailureKind.invalidData =>
      'Saved step progress could not be read.',
    DailyStepsFailureKind.conflict => 'Step data changed. Retry to refresh it.',
    DailyStepsFailureKind.unavailable || DailyStepsFailureKind.unexpected =>
      'Daily step progress is temporarily unavailable. Please retry.',
  };

  Future<void> _openStepsHistory() async {
    final repository = _stepsRepository;
    if (repository == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DailyStepsHistoryPage(repository: repository),
      ),
    );
    if (!mounted) return;
    _invalidateWeeklyAndActivity();
    unawaited(_loadSteps());
    if (_goalCompletionNeedsDedicatedWindow) {
      unawaited(_loadGoalSteps());
    }
  }

  String _cardioFailure(CardioFailureKind kind) => switch (kind) {
    CardioFailureKind.unauthenticated =>
      'Sign in again to view cardio progress.',
    CardioFailureKind.permissionDenied || CardioFailureKind.ownershipMismatch =>
      'Cardio progress is unavailable for the current account.',
    CardioFailureKind.invalidData => 'Saved cardio progress could not be read.',
    CardioFailureKind.notFound => 'Cardio data is no longer available.',
    CardioFailureKind.conflict => 'Cardio data changed. Retry to refresh it.',
    CardioFailureKind.unavailable || CardioFailureKind.unexpected =>
      'Cardio progress is temporarily unavailable. Please retry.',
  };

  Future<void> _openCardioHistory() async {
    final repository = _cardioRepository;
    if (repository == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CardioSectionPage(repository: repository),
      ),
    );
    if (!mounted) return;
    _invalidateWeeklyAndActivity();
    unawaited(_loadCardio());
  }

  bool _ownerMatches(String? left, String? right) {
    if (left == null && right == null) return true;
    if (left == null || right == null) return false;
    return left.toLowerCase() == right.toLowerCase();
  }

  void _invalidateWeeklyAndActivity({bool reloadWeekly = true}) {
    _weeklyCache.clear();
    if (mounted) {
      setState(() {
        _activityRefreshVersion++;
      });
    }
    if (reloadWeekly && _weeklyRepository != null) {
      unawaited(_loadWeeklyProgress());
    }
  }

  String? _currentActivityOwner() {
    final sessionController = _sessionController;
    if (sessionController != null) {
      return sessionController.status == AuthSessionStatus.authenticated
          ? sessionController.userId
          : null;
    }
    return _weeklyRepository?.currentUserId() ??
        _mealRepository?.currentUserId ??
        _photoRepositories?.currentUserId ??
        _weightRepositories?.currentUserId;
  }

  Future<void> _openProgressActivity(ProgressActivity activity) async {
    final route = switch (activity.category) {
      ProgressActivityCategory.workouts => _workoutActivityRoute(activity),
      ProgressActivityCategory.cardio => _cardioActivityRoute(activity),
      ProgressActivityCategory.steps => _stepsActivityRoute(activity),
      ProgressActivityCategory.hydration => _hydrationActivityRoute(activity),
      ProgressActivityCategory.nutrition => _nutritionActivityRoute(activity),
      ProgressActivityCategory.weight => _weightActivityRoute(),
      ProgressActivityCategory.photos => _photoActivityRoute(activity),
      ProgressActivityCategory.all => null,
    };
    if (route == null) {
      _showUnavailableDestinationMessage(activity.category);
      return;
    }
    final ownerBeforePush = _currentActivityOwner();
    final photoReposBeforePush = _photoRepositories;
    final result = await Navigator.of(context).push<Object?>(route);
    if (!mounted) return;
    if (activity.category == ProgressActivityCategory.photos) {
      if (result == true &&
          _ownerMatches(ownerBeforePush, _currentActivityOwner()) &&
          identical(photoReposBeforePush, _photoRepositories)) {
        _activityPhotoUrls?.clear();
        setState(() {
          _activityRefreshVersion++;
          _photoRefreshVersion++;
        });
      }
      return;
    }
    _invalidateWeeklyAndActivity();
    switch (activity.category) {
      case ProgressActivityCategory.workouts:
        unawaited(_load());
      case ProgressActivityCategory.cardio:
        unawaited(_loadCardio());
      case ProgressActivityCategory.weight:
        unawaited(_loadWeight());
      case ProgressActivityCategory.hydration:
        unawaited(_loadHydration());
        if (_goalCompletionNeedsDedicatedWindow) {
          unawaited(_loadGoalHydration());
        }
      case ProgressActivityCategory.steps:
        unawaited(_loadSteps());
        if (_goalCompletionNeedsDedicatedWindow) {
          unawaited(_loadGoalSteps());
        }
      case ProgressActivityCategory.nutrition:
        unawaited(_loadNutrition());
        if (_goalCompletionNeedsDedicatedWindow) {
          unawaited(_loadGoalNutrition());
        }
      case ProgressActivityCategory.all || ProgressActivityCategory.photos:
        break;
    }
  }

  void _showUnavailableDestinationMessage(ProgressActivityCategory category) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final message = switch (category) {
      ProgressActivityCategory.workouts =>
        'Workout details are unavailable right now.',
      ProgressActivityCategory.cardio =>
        'Cardio activity details are unavailable right now.',
      ProgressActivityCategory.steps =>
        'Daily steps history is unavailable right now.',
      ProgressActivityCategory.hydration =>
        'Hydration history is unavailable right now.',
      ProgressActivityCategory.nutrition =>
        'Daily meals are unavailable right now.',
      ProgressActivityCategory.weight =>
        'Weight history is unavailable right now.',
      ProgressActivityCategory.photos =>
        'Progress photo details are unavailable right now.',
      ProgressActivityCategory.all =>
        'This activity destination is unavailable right now.',
    };
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Route<void>? _workoutActivityRoute(ProgressActivity activity) {
    final repositories = _workoutRepositories;
    final sessions = repositories?.sessions;
    final sets = repositories?.sets;
    final exercises = _exercises;
    if (sessions == null || sets == null || exercises == null) return null;
    return MaterialPageRoute<void>(
      builder: (_) => WorkoutSessionDetailsPage(
        sessionId: activity.recordId,
        sessions: sessions,
        sets: sets,
        exercises: exercises,
      ),
    );
  }

  Route<void>? _cardioActivityRoute(ProgressActivity activity) {
    final repository = _cardioRepository;
    if (repository == null) return null;
    return MaterialPageRoute<void>(
      builder: (_) => CardioActivityDetailsPage(
        repository: repository,
        activityId: activity.recordId,
      ),
    );
  }

  Route<void>? _stepsActivityRoute(ProgressActivity activity) {
    final repository = _stepsRepository;
    if (repository == null) return null;
    return MaterialPageRoute<void>(
      builder: (_) => DailyStepsHistoryPage(
        repository: repository,
        initialDate: activity.calendarDate,
      ),
    );
  }

  Route<void>? _hydrationActivityRoute(ProgressActivity activity) {
    if (_hydrationRepository == null) return null;
    return MaterialPageRoute<void>(
      builder: (_) => HydrationPage(
        entryRepository: _hydrationRepository,
        goalRepository: _hydrationGoalRepository,
        initialDate: activity.calendarDate,
      ),
    );
  }

  Route<void>? _nutritionActivityRoute(ProgressActivity activity) {
    final repository = _mealRepository;
    final foodRepository =
        _foodRepository ?? FoodRepositoryScope.maybeOf(context);
    if (repository == null || foodRepository == null) return null;
    return MaterialPageRoute<void>(
      builder: (_) => DailyMealsPage(
        repository: repository,
        foodRepository: foodRepository,
        date: activity.calendarDate,
      ),
    );
  }

  Route<void>? _weightActivityRoute() {
    final repositories = _weightRepositories;
    if (repositories == null) return null;
    final range = switch (_range) {
      ProgressAnalyticsRange.sevenDays => WeightHistoryRange.sevenDays,
      ProgressAnalyticsRange.thirtyDays => WeightHistoryRange.thirtyDays,
      ProgressAnalyticsRange.ninetyDays => WeightHistoryRange.ninetyDays,
      ProgressAnalyticsRange.allHistory => WeightHistoryRange.allHistory,
    };
    return MaterialPageRoute<void>(
      builder: (_) =>
          WeightHistoryPage(repositories: repositories, initialRange: range),
    );
  }

  Route<bool>? _photoActivityRoute(ProgressActivity activity) {
    final repositories = ProgressPhotoRepositoryScope.maybeOf(context);
    final urls = _activityPhotoUrls;
    if (repositories == null ||
        !identical(repositories, _photoRepositories) ||
        urls == null) {
      return null;
    }
    return MaterialPageRoute<bool>(
      builder: (_) => ProgressPhotoDetailPage(
        photoId: activity.recordId,
        repositories: repositories,
        urlCache: urls,
      ),
    );
  }

  String? _defaultIdentity(WorkoutAnalyticsSummary summary) {
    if (summary.exerciseFrequency.isEmpty) return null;
    final entries = summary.exerciseFrequency.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.first.key;
  }

  List<_ProgressSectionLink> _buildSectionLinks() => [
    _ProgressSectionLink(
      id: _ProgressSectionId.weekly,
      label: 'Weekly progress',
      anchor: _weeklySectionAnchor,
    ),
    _ProgressSectionLink(
      id: _ProgressSectionId.longTerm,
      label: 'Long-term progress',
      anchor: _longTermSectionAnchor,
    ),
    _ProgressSectionLink(
      id: _ProgressSectionId.goalCompletion,
      label: 'Goal completion',
      anchor: _goalsSectionAnchor,
    ),
    if (_weightRepositories != null)
      _ProgressSectionLink(
        id: _ProgressSectionId.weight,
        label: 'Weight',
        anchor: _weightSectionAnchor,
      ),
    _ProgressSectionLink(
      id: _ProgressSectionId.workouts,
      label: 'Workouts',
      anchor: _workoutSectionAnchor,
    ),
    _ProgressSectionLink(
      id: _ProgressSectionId.cardio,
      label: 'Cardio',
      anchor: _cardioSectionAnchor,
    ),
    _ProgressSectionLink(
      id: _ProgressSectionId.nutrition,
      label: 'Nutrition',
      anchor: _nutritionSectionAnchor,
    ),
    if (_stepsRepository != null || _hydrationRepository != null)
      _ProgressSectionLink(
        id: _ProgressSectionId.dailyActivity,
        label: 'Daily activity',
        anchor: _dailyActivitySectionAnchor,
      ),
    _ProgressSectionLink(
      id: _ProgressSectionId.history,
      label: 'History',
      anchor: _historySectionAnchor,
    ),
    if (_photoRepositories != null)
      _ProgressSectionLink(
        id: _ProgressSectionId.photos,
        label: 'Photos',
        anchor: _photosSectionAnchor,
      ),
  ];

  _ProgressSectionId _resolvedActiveSectionId(
    List<_ProgressSectionLink> sections,
  ) {
    if (sections.any((section) => section.id == _activeSectionId)) {
      return _activeSectionId;
    }
    return sections.first.id;
  }

  double _pinnedNavigationHeight() {
    final renderObject = _pinnedNavigationKey.currentContext
        ?.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      return renderObject.size.height;
    }
    return 0;
  }

  void _handleProgressScroll() {
    if (!mounted) return;
    _scheduleActiveSectionUpdate();
  }

  void _scheduleActiveSectionUpdate() {
    if (_activeSectionUpdateScheduled || !mounted) return;
    _activeSectionUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _activeSectionUpdateScheduled = false;
      if (!mounted) return;
      _updateNavigationStateFromScroll();
    });
  }

  void _updateNavigationStateFromScroll() {
    if (!_progressScrollController.hasClients) return;
    final position = _progressScrollController.position;
    final nextScrolledUnder = position.pixels > AppSpacing.lg;
    final sections = _buildSectionLinks();
    var nextActive = _resolvedActiveSectionId(sections);

    if (!_programmaticScrollInProgress) {
      nextActive = _computeActiveSectionId(position, sections, nextActive);
    }

    if (nextScrolledUnder != _navigationScrolledUnder ||
        nextActive != _activeSectionId) {
      setState(() {
        _navigationScrolledUnder = nextScrolledUnder;
        _activeSectionId = nextActive;
      });
    }
  }

  _ProgressSectionId _computeActiveSectionId(
    ScrollPosition position,
    List<_ProgressSectionLink> sections,
    _ProgressSectionId currentActive,
  ) {
    if (sections.isEmpty) return currentActive;
    if (position.pixels <= position.minScrollExtent + 1) {
      return sections.first.id;
    }

    final activationLine = _pinnedNavigationHeight() + AppSpacing.md;
    final mountedOffsets = <({int index, _ProgressSectionId id, double top})>[];

    for (var index = 0; index < sections.length; index++) {
      final section = sections[index];
      final sectionContext = section.anchor.currentContext;
      final renderObject = sectionContext?.findRenderObject();
      if (renderObject == null || !renderObject.attached) continue;
      final viewport = RenderAbstractViewport.maybeOf(renderObject);
      if (viewport == null) continue;
      final revealOffset = viewport.getOffsetToReveal(renderObject, 0).offset;
      mountedOffsets.add((
        index: index,
        id: section.id,
        top: revealOffset - position.pixels,
      ));
    }

    if (mountedOffsets.isEmpty) return currentActive;

    // Select the last mounted section that has reached or passed the reading
    // line directly beneath the pinned navigation bar.
    if (position.maxScrollExtent > 0 &&
        position.pixels >= position.maxScrollExtent - 1) {
      return mountedOffsets.last.id;
    }

    var candidate = mountedOffsets.first;
    for (final entry in mountedOffsets) {
      if (entry.top <= activationLine) {
        candidate = entry;
      } else {
        break;
      }
    }

    if (candidate.id == currentActive) return currentActive;

    // Apply small hysteresis so adjacent headings near the activation line do
    // not flicker rapidly during small scroll reversals.
    const hysteresis = 20.0;
    final currentIndex = sections.indexWhere((s) => s.id == currentActive);
    if (currentIndex >= 0) {
      final currentEntry = mountedOffsets
          .where((entry) => entry.id == currentActive)
          .firstOrNull;
      if (currentEntry != null) {
        if (candidate.index > currentIndex &&
            candidate.top > activationLine - hysteresis) {
          return currentActive;
        }
        if (candidate.index < currentIndex &&
            currentEntry.top < activationLine + hysteresis) {
          return currentActive;
        }
      }
    }

    return candidate.id;
  }

  Future<void> _navigateToProgressSection(
    _ProgressSectionLink selected,
    List<_ProgressSectionLink> sections,
  ) async {
    if (!_progressScrollController.hasClients) return;
    if (!sections.any((section) => section.id == selected.id)) return;

    setState(() {
      _activeSectionId = selected.id;
    });
    _programmaticScrollInProgress = true;
    try {
      if (!mounted || !_progressScrollController.hasClients) return;
      final target = selected.anchor.currentContext;
      if (target == null || !target.mounted) return;
      final position = _progressScrollController.position;
      final alignment =
          ((_pinnedNavigationHeight() + AppSpacing.sm) /
                  position.viewportDimension)
              .clamp(0.0, 1.0)
              .toDouble();
      await Scrollable.ensureVisible(
        target,
        alignment: alignment,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _programmaticScrollInProgress = false;
      if (mounted) _scheduleActiveSectionUpdate();
    }
  }

  String _rangeLabel(ProgressAnalyticsRange range) =>
      _rangeLabels[range] ?? _rangeLabels[ProgressAnalyticsRange.thirtyDays]!;

  void _selectRange(ProgressAnalyticsRange range) {
    final normalizedRange = _rangeLabels.containsKey(range)
        ? range
        : ProgressAnalyticsRange.thirtyDays;
    if (_range == normalizedRange) return;
    final snapshotNow = _resolveSnapshotNowForCycle(captureFresh: true);
    final shouldClearDedicatedGoalWindow =
        !(normalizedRange == ProgressAnalyticsRange.sevenDays &&
            _goalCompletionRange == GoalCompletionRange.thirtyDays);
    if (shouldClearDedicatedGoalWindow) {
      _goalNutritionRequest++;
      _goalHydrationRequest++;
      _goalStepsRequest++;
    }
    setState(() {
      _range = normalizedRange;
      if (shouldClearDedicatedGoalWindow) {
        _resetDedicatedGoalCompletionFields(
          unavailableAfterReset: false,
          signedOut: _isSessionSignedOut,
        );
      }
    });
    _load(snapshotNow: snapshotNow);
    _loadCardio(snapshotNow: snapshotNow);
    _loadSteps(snapshotNow: snapshotNow);
    _loadHydration(snapshotNow: snapshotNow);
    _loadWeight(snapshotNow: snapshotNow);
    _loadNutrition(snapshotNow: snapshotNow);
    if (_goalCompletionNeedsDedicatedWindow) {
      unawaited(_loadGoalCompletionSources(snapshotNow: snapshotNow));
    }
    _scheduleActiveSectionUpdate();
  }

  void _selectGoalCompletionRange(GoalCompletionRange range) {
    if (_goalCompletionRange == range) return;
    if (_range == ProgressAnalyticsRange.sevenDays &&
        range == GoalCompletionRange.thirtyDays) {
      final snapshotNow = _snapshotNow;
      setState(() => _goalCompletionRange = range);
      if (_refreshIfCalendarDateRolledOver()) return;
      unawaited(_loadGoalCompletionSources(snapshotNow: snapshotNow));
      return;
    }
    _goalNutritionRequest++;
    _goalHydrationRequest++;
    _goalStepsRequest++;
    setState(() {
      _goalCompletionRange = range;
      _resetDedicatedGoalCompletionFields(
        unavailableAfterReset: false,
        signedOut: _isSessionSignedOut,
      );
    });
    _refreshIfCalendarDateRolledOver();
  }

  @override
  Widget build(BuildContext context) {
    _scheduleMidnightRolloverCheckIfNeeded();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final horizontalPadding = _progressHorizontalPadding(context);
    final summary = _summary;
    final today = _snapshotNow;
    final todayStart = DateTime(today.year, today.month, today.day);
    final currentWeekStart = DateTime(
      todayStart.year,
      todayStart.month,
      todayStart.day - (todayStart.weekday - 1),
    );
    final signedOut = _isSessionSignedOut;
    final useGoalSources = _goalCompletionNeedsDedicatedWindow;
    final goalNutritionLoading = useGoalSources
        ? _goalNutritionLoading
        : _nutritionLoading;
    final goalNutritionError = useGoalSources
        ? _goalNutritionError
        : _nutritionError;
    final goalNutritionAnalytics = useGoalSources
        ? _goalNutritionAnalytics
        : _nutritionAnalytics;
    final goalNutritionGoals = useGoalSources
        ? _goalNutritionGoals
        : _nutritionGoals;
    final goalNutritionPartial = useGoalSources
        ? _goalNutritionPartial
        : _nutritionPartial;
    final goalNutritionGoalsUnavailable = useGoalSources
        ? _goalNutritionGoalsUnavailable
        : _nutritionGoalsUnavailable;
    final goalNutritionUnauthenticated =
        signedOut ||
        (useGoalSources
            ? _goalNutritionUnauthenticated
            : _nutritionUnauthenticated);

    final goalHydrationLoading = useGoalSources
        ? _goalHydrationLoading
        : _hydrationLoading;
    final goalHydrationError = useGoalSources
        ? _goalHydrationError
        : _hydrationError;
    final goalHydrationSummary = useGoalSources
        ? _goalHydrationSummary
        : _hydrationSummary;
    final goalHydrationGoal = useGoalSources
        ? _goalHydrationGoal
        : _hydrationGoal;
    final goalHydrationPartial = useGoalSources
        ? _goalHydrationPartial
        : _hydrationPartial;
    final goalHydrationGoalUnavailable = useGoalSources
        ? _goalHydrationGoalUnavailable
        : _hydrationGoalUnavailable;
    final goalHydrationUnauthenticated =
        signedOut ||
        (useGoalSources
            ? _goalHydrationUnauthenticated
            : _hydrationUnauthenticated);

    final goalStepsLoading = useGoalSources ? _goalStepsLoading : _stepsLoading;
    final goalStepsError = useGoalSources ? _goalStepsError : _stepsError;
    final goalStepsRecords = useGoalSources
        ? _goalStepsRecords
        : _stepsRecords;
    final goalStepsGoal = useGoalSources ? _goalStepsGoal : _stepsGoal;
    final goalStepsPartial = useGoalSources ? _goalStepsPartial : _stepsPartial;
    final goalStepsGoalUnavailable = useGoalSources
        ? _goalStepsGoalUnavailable
        : _stepsGoalUnavailable;
    final goalStepsUnauthenticated =
        signedOut ||
        (useGoalSources ? _goalStepsUnauthenticated : _stepsUnauthenticated);

    final goalCompletion = ProgressGoalCompletionSection(
      key: const Key('progress_goal_completion_section'),
      range: _goalCompletionRange,
      onRangeChanged: _selectGoalCompletionRange,
      visible: widget.visible,
      now: _snapshotNow,
      dateRange: _goalCompletionBoundsFor(_snapshotNow),
      nutrition: DailyGoalSourceSnapshot(
        title: 'Nutrition goals',
        manageLabel: 'Manage nutrition goals',
        loading: goalNutritionLoading,
        unauthenticated: goalNutritionUnauthenticated,
        unavailable: _mealRepository == null || goalNutritionError != null,
        targetUnavailable:
            goalNutritionGoalsUnavailable || _nutritionGoalsRepository == null,
        partial: goalNutritionPartial,
        targets: {
          DailyProgressGoalMetric.calories:
              goalNutritionGoals?.dailyCaloriesKcal,
          DailyProgressGoalMetric.protein: goalNutritionGoals?.dailyProteinG,
          DailyProgressGoalMetric.carbohydrates:
              goalNutritionGoals?.dailyCarbohydratesG,
          DailyProgressGoalMetric.fat: goalNutritionGoals?.dailyFatG,
        },
        days: {
          for (final metric in [
            DailyProgressGoalMetric.calories,
            DailyProgressGoalMetric.protein,
            DailyProgressGoalMetric.carbohydrates,
            DailyProgressGoalMetric.fat,
          ])
            metric: [
              for (final day in goalNutritionAnalytics?.days ?? const [])
                DailyGoalObservation(
                  date: day.date,
                  actual: switch (metric) {
                    DailyProgressGoalMetric.calories => day.caloriesKcal,
                    DailyProgressGoalMetric.protein => day.proteinG,
                    DailyProgressGoalMetric.carbohydrates => day.carbohydratesG,
                    DailyProgressGoalMetric.fat => day.fatG,
                    _ => 0,
                  },
                ),
            ],
        },
        onRetry: goalNutritionUnauthenticated || _mealRepository == null
            ? null
            : (useGoalSources ? _loadGoalNutrition : _loadNutrition),
        onManage:
            goalNutritionUnauthenticated || _nutritionGoalsRepository == null
            ? null
            : _manageNutritionGoals,
      ),
      hydration: DailyGoalSourceSnapshot(
        title: 'Hydration goal',
        manageLabel: 'Manage hydration goal',
        loading: goalHydrationLoading,
        unauthenticated: goalHydrationUnauthenticated,
        unavailable:
            _hydrationRepository == null || goalHydrationError != null,
        targetUnavailable:
            goalHydrationGoalUnavailable || _hydrationGoalRepository == null,
        partial: goalHydrationPartial,
        targets: {
          DailyProgressGoalMetric.hydration: goalHydrationGoal?.targetMl
              .toDouble(),
        },
        days: {
          DailyProgressGoalMetric.hydration: [
            for (final day in goalHydrationSummary?.days ?? const [])
              DailyGoalObservation(
                date: day.date,
                actual: day.totalMl.toDouble(),
              ),
          ],
        },
        onRetry: goalHydrationUnauthenticated || _hydrationRepository == null
            ? null
            : (useGoalSources ? _loadGoalHydration : _loadHydration),
        onManage:
            goalHydrationUnauthenticated || _hydrationGoalRepository == null
            ? null
            : _manageHydrationGoal,
      ),
      steps: DailyGoalSourceSnapshot(
        title: 'Daily steps goal',
        manageLabel: 'Manage step goal',
        loading: goalStepsLoading,
        unauthenticated: goalStepsUnauthenticated,
        unavailable: _stepsRepository == null || goalStepsError != null,
        targetUnavailable: goalStepsGoalUnavailable || _stepsRepository == null,
        partial: goalStepsPartial,
        targets: {
          DailyProgressGoalMetric.steps: goalStepsGoal?.dailyTarget.toDouble(),
        },
        days: {
          DailyProgressGoalMetric.steps: [
            for (final record in goalStepsRecords)
              DailyGoalObservation(
                date: record.calendarDate,
                actual: record.stepCount.toDouble(),
              ),
          ],
        },
        onRetry: goalStepsUnauthenticated || _stepsRepository == null
            ? null
            : (useGoalSources ? _loadGoalSteps : _loadSteps),
        onManage: goalStepsUnauthenticated || _stepsRepository == null
            ? null
            : _manageStepsGoal,
      ),
    );
    final sectionLinks = _buildSectionLinks();
    final activeSectionId = _resolvedActiveSectionId(sectionLinks);
    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          if (notification.depth == 0 &&
              notification.metrics.axis == Axis.vertical) {
            _scheduleActiveSectionUpdate();
          }
          return false;
        },
        child: CustomScrollView(
          key: const Key('progress_analytics_list'),
          controller: _progressScrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                AppSpacing.md,
                horizontalPadding,
                AppSpacing.xs,
              ),
              sliver: SliverToBoxAdapter(
                child: _constrainProgressWidth(
                  AmbientMotionHost(
                    key: const Key('progress_header_motion_host'),
                    visible: widget.visible,
                    duration: FitTrackMotion.ambientDrift,
                    isolateRepaint: false,
                    builder: (context, sharedProgress) =>
                        FitTrackAmbientBackdrop(
                          key: const Key('progress_header_motion_backdrop'),
                          progress: sharedProgress,
                          primaryStyle: FitTrackAmbientStyle.animatedGradient,
                          secondaryStyle: FitTrackAmbientStyle.flowingLines,
                          accentColor: colors.primary,
                          intensity: 0.42,
                          opacity: isDark ? 0.14 : 0.09,
                          borderRadius: BorderRadius.circular(AppRadii.card),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          visible: widget.visible,
                          child: const SectionHeader(
                            key: Key('progress_page_heading'),
                            title: 'Progress',
                            prominent: true,
                          ),
                        ),
                  ),
                ),
              ),
            ),
            PinnedHeaderSliver(
              child: _ProgressPinnedNavigationBar(
                barKey: _pinnedNavigationKey,
                scrolledUnder: _navigationScrolledUnder,
                sections: sectionLinks,
                activeSectionId: activeSectionId,
                onSelected: (section) => unawaited(
                  _navigateToProgressSection(section, sectionLinks),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                AppSpacing.sm,
                horizontalPadding,
                AppSpacing.lg,
              ),
              // Keep anchors mounted for direct navigation within this viewport.
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _constrainProgressWidth(
                      KeyedSubtree(
                        key: _weeklySectionAnchor,
                        child: WeeklyProgressSection(
                          key: const Key('progress_weekly_overview'),
                          analytics: _weeklyAnalytics,
                          selectedDate: _weeklySelectedDate,
                          currentWeekStart: currentWeekStart,
                          loading: _weeklyLoading,
                          error: _weeklyError,
                          visible: widget.visible,
                          onPrevious: () => _shiftWeekly(-7),
                          onNext: () => _shiftWeekly(7),
                          onRetry: _retryWeeklyProgress,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    _constrainProgressWidth(
                      Divider(
                        key: const Key('progress_long_term_divider'),
                        height: 1,
                        thickness: 1,
                        color: colors.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _constrainProgressWidth(
                      KeyedSubtree(
                        key: _longTermSectionAnchor,
                        child: AmbientMotionHost(
                          key: const Key('long_term_header_motion_host'),
                          visible: widget.visible,
                          duration: FitTrackMotion.ambientDrift,
                          isolateRepaint: false,
                          builder: (context, sharedProgress) =>
                              FitTrackAmbientBackdrop(
                                key: const Key(
                                  'long_term_header_motion_backdrop',
                                ),
                                progress: sharedProgress,
                                primaryStyle:
                                    FitTrackAmbientStyle.animatedGradient,
                                secondaryStyle:
                                    FitTrackAmbientStyle.flowingLines,
                                accentColor: colors.primary,
                                intensity: 0.34,
                                opacity: isDark ? 0.12 : 0.07,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.card,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: AppSpacing.sm,
                                ),
                                visible: widget.visible,
                                child: SectionHeader(
                                  key: const Key('long_term_progress_heading'),
                                  title: 'Long-term progress',
                                  subtitle: 'Explore your fitness trends across different time ranges.',
                                  leading: ExcludeSemantics(
                                    child: Container(
                                      width: AppSpacing.xl,
                                      height: AppSpacing.xl,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: colors.primaryContainer,
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.compact,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.insights_outlined,
                                        size: AppIconSizes.standard,
                                        color: colors.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _constrainProgressWidth(
                      _LongTermRangeSelector(
                        selected: _range,
                        onSelected: _selectRange,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _constrainProgressWidth(
                      KeyedSubtree(
                        key: _goalsSectionAnchor,
                        child: goalCompletion,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_weightRepositories != null) ...[
                      _constrainProgressWidth(
                        KeyedSubtree(
                          key: _weightSectionAnchor,
                          child: WeightProgressSummaryCard(
                            rangeLabel: _weightRange.label,
                            analytics: _weightAnalytics,
                            latestWeightKg: _latestWeightKg,
                            latestMeasuredOn: _latestWeightMeasuredOn,
                            latestOutsideRange:
                                _latestWeightOutsideSelectedRange,
                            latestUnavailable: _latestWeightUnavailable,
                            goal: _weightGoal,
                            goalContextStatus: _weightGoalContext.status,
                            goalContextLabel: _weightGoalContext.label,
                            loading: _weightLoading,
                            goalUnavailable: _weightGoalUnavailable,
                            error: _weightError,
                            onRetry: _loadWeight,
                            onOpenHistory: _openWeightHistory,
                            onManageGoal: _manageWeightGoal,
                            goalBaselineKg: _weightGoalTracking.startingKg,
                            goalBaselineSource:
                                _weightGoalTracking.baselineSource,
                            goalSnapshotSource:
                                _weightGoalTracking.snapshotSource,
                            goalBaselineRecordDate:
                                _weightGoalTracking.baselineRecordDate,
                            goalBaselineUnavailable:
                                _weightGoalTracking.baselineUnavailable,
                            goalInsufficientHistory: _weightGoalTracking
                                .insufficientMeasurementHistory,
                            goalIsGain:
                                _weightGoalTracking.direction ==
                                    WeightGoalDirection.undetermined
                                ? null
                                : _weightGoalTracking.direction ==
                                      WeightGoalDirection.gain,
                            goalAmountAchievedKg:
                                _weightGoalTracking.amountAchievedKg,
                            goalRemainingKg: _weightGoalTracking.remainingKg,
                            goalProgressFraction:
                                _weightGoalTracking.progressFraction,
                            goalTargetReached:
                                _weightGoalTracking.targetReached,
                            goalIsPartial: _weightGoalTracking.isPartial,
                            goalHistoryUnavailable:
                                _weightGoalHistoryUnavailable,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    _constrainProgressWidth(
                      KeyedSubtree(
                        key: _workoutSectionAnchor,
                        child: SectionHeader(
                          title: 'Workout analysis',
                          subtitle:
                              'Completed workout records · ${_rangeLabel(_range)} selected',
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (_loading)
                      _constrainProgressWidth(
                        Center(
                          child: Padding(
                            padding: EdgeInsets.all(AppSpacing.lg),
                            child: Semantics(
                              liveRegion: true,
                              label: 'Loading workout analytics',
                              child: CircularProgressIndicator(
                                key: Key('analytics_loading'),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!_loading && _error != null)
                      _constrainProgressWidth(
                        _AnalyticsError(message: _error!, onRetry: _load),
                      ),
                    if (!_loading &&
                        _error == null &&
                        summary?.isPartial == true) ...[
                      _constrainProgressWidth(
                        _StepStatusPanel(
                          icon: Icons.warning_amber_rounded,
                          liveRegion: true,
                          backgroundColor:
                              theme
                                  .extension<AppSemanticColors>()
                                  ?.warningContainer ??
                              theme.colorScheme.tertiaryContainer,
                          foregroundColor:
                              theme
                                  .extension<AppSemanticColors>()
                                  ?.onWarningContainer ??
                              theme.colorScheme.onTertiaryContainer,
                          child: Text(
                            'Workout analytics are partial. Some saved history pages could not be read safely.',
                            key: const Key('progress_workout_partial'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color:
                                  theme
                                      .extension<AppSemanticColors>()
                                      ?.onWarningContainer ??
                                  theme.colorScheme.onTertiaryContainer,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    if (!_loading &&
                        _error == null &&
                        (summary == null ||
                            (summary.completedWorkouts == 0 &&
                                !summary.isPartial)))
                      _constrainProgressWidth(const _AnalyticsEmpty()),
                    if (!_loading &&
                        _error == null &&
                        summary?.completedWorkouts == 0 &&
                        summary?.isPartial == true)
                      _constrainProgressWidth(
                        _StepStatusPanel(
                          icon: Icons.info_outline,
                          backgroundColor:
                              theme.extension<AppSurfaceColors>()?.raised ??
                              theme.colorScheme.surfaceContainer,
                          foregroundColor: theme.colorScheme.onSurfaceVariant,
                          child: Text(
                            'No completed workout records were confirmed in the available pages.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    if (!_loading &&
                        _error == null &&
                        summary != null &&
                        summary.completedWorkouts > 0) ...[
                      _constrainProgressWidth(_MetricGrid(summary: summary)),
                      const SizedBox(height: AppSpacing.md),
                      _constrainProgressWidth(
                        _WorkoutTimelineChartCard(
                          title: 'Workout frequency',
                          subtitle: _range == ProgressAnalyticsRange.sevenDays
                              ? 'Completed sessions per day · rest days marked'
                              : 'Completed sessions per week · rest weeks marked',
                          series: CalendarTimelineSeries.build(
                            observations: [
                              for (final point
                                  in (summary.sessionFrequency.isNotEmpty
                                      ? summary.sessionFrequency
                                      : summary.frequency.where(
                                          (p) => p.value > 0,
                                        )))
                                (date: point.date, value: point.value),
                            ],
                            range: _range,
                            aggregation:
                                _range == ProgressAnalyticsRange.sevenDays
                                ? TimelineAggregation.daily
                                : TimelineAggregation.weekly,
                            mode: TimelineBucketMode.sum,
                            isPartial: summary.isPartial,
                          ),
                          color: theme.colorScheme.primary,
                          unit: 'workouts',
                          seriesLabel: 'Completed workouts',
                          integer: true,
                          missingSlotLabel: 'rest day — no session recorded',
                        ),
                      ),
                      _constrainProgressWidth(
                        _WorkoutTimelineChartCard(
                          title: 'Training volume',
                          subtitle: _range == ProgressAnalyticsRange.sevenDays
                              ? 'Completed weighted sets · total external kg × reps by day'
                              : 'Completed weighted sets · total external kg × reps by week',
                          series: CalendarTimelineSeries.build(
                            observations: [
                              for (final point
                                  in (summary.weightedVolume.isNotEmpty
                                      ? summary.weightedVolume
                                      : summary.volume.where(
                                          (p) => p.value > 0,
                                        )))
                                (date: point.date, value: point.value),
                            ],
                            range: _range,
                            aggregation:
                                _range == ProgressAnalyticsRange.sevenDays
                                ? TimelineAggregation.daily
                                : TimelineAggregation.weekly,
                            mode: TimelineBucketMode.sum,
                            isPartial: summary.isPartial,
                          ),
                          color: theme.colorScheme.tertiary,
                          unit: 'kg × reps',
                          seriesLabel: 'Completed weighted-set volume',
                          missingSlotLabel: 'no weighted sets recorded',
                        ),
                      ),
                      _constrainProgressWidth(
                        _ChartCard(
                          title: 'Exercise frequency by category',
                          subtitle: 'Exercise entries in completed workouts',
                          child: _CategoryChart(
                            values: summary.categoryFrequency,
                            repository: _exercises,
                          ),
                        ),
                      ),
                      if (summary.exerciseFrequency.isNotEmpty) ...[
                        _constrainProgressWidth(_topExercises(summary, theme)),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      _constrainProgressWidth(
                        _exercisePerformanceCard(summary, theme),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _constrainProgressWidth(
                        AppCard(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Recent workouts',
                                style: theme.textTheme.titleLarge,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              for (
                                var index = 0;
                                index < summary.recentSessions.length;
                                index++
                              ) ...[
                                if (index > 0)
                                  Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: theme.colorScheme.outlineVariant
                                        .withValues(alpha: 0.55),
                                  ),
                                ListTile(
                                  key: Key(
                                    'analytics_recent_${summary.recentSessions[index].id}',
                                  ),
                                  contentPadding: EdgeInsets.zero,
                                  leading: ExcludeSemantics(
                                    child: Icon(
                                      Icons.check_circle_outline,
                                      size: AppIconSizes.standard,
                                      color:
                                          theme
                                              .extension<AppSemanticColors>()
                                              ?.success ??
                                          theme.colorScheme.primary,
                                    ),
                                  ),
                                  title: Text(
                                    summary.recentSessions[index].name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${_date(summary.recentSessions[index].startedAt)} · ${_duration(summary.recentSessions[index])}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  trailing: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color:
                                          theme
                                              .extension<AppSemanticColors>()
                                              ?.successContainer ??
                                          theme.colorScheme.secondaryContainer,
                                      borderRadius: BorderRadius.circular(
                                        AppRadii.pill,
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.sm,
                                        vertical: AppSpacing.xs,
                                      ),
                                      child: Text(
                                        'Completed',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color:
                                                  theme
                                                      .extension<
                                                        AppSemanticColors
                                                      >()
                                                      ?.onSuccessContainer ??
                                                  theme
                                                      .colorScheme
                                                      .onSecondaryContainer,
                                            ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    _constrainProgressWidth(
                      KeyedSubtree(
                        key: _cardioSectionAnchor,
                        child: _CardioProgressSection(
                          range: _range,
                          rangeLabel: _rangeLabel(_range),
                          loading: _cardioLoading,
                          error: _cardioError,
                          summary: _cardioSummary,
                          trends: _cardioTrends,
                          historyPartial: _cardioHistoryPartial,
                          onRetry: _loadCardio,
                          onOpenHistory: _openCardioHistory,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _constrainProgressWidth(
                      KeyedSubtree(
                        key: _nutritionSectionAnchor,
                        child: NutritionProgressSection(
                          loading: _nutritionLoading,
                          range: _range,
                          rangeLabel: _rangeLabel(_range),
                          error: _nutritionError,
                          analytics: _nutritionAnalytics,
                          partial: _nutritionPartial,
                          goalsUnavailable: _nutritionGoalsUnavailable,
                          onRetry: _loadNutrition,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_stepsRepository != null ||
                        _hydrationRepository != null) ...[
                      _constrainProgressWidth(
                        KeyedSubtree(
                          key: _dailyActivitySectionAnchor,
                          child: SectionHeader(
                            key: const Key('daily_activity_heading'),
                            title: 'Daily activity',
                            subtitle: 'Recorded steps and hydration over time.',
                            leading: ExcludeSemantics(
                              child: Container(
                                width: AppSpacing.xl,
                                height: AppSpacing.xl,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: colors.primaryContainer,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.compact,
                                  ),
                                ),
                                child: Icon(
                                  Icons.directions_walk_outlined,
                                  size: AppIconSizes.standard,
                                  color: colors.onPrimaryContainer,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (_stepsRepository != null) ...[
                      _constrainProgressWidth(
                        _DailyStepProgressSection(
                          range: _range,
                          rangeLabel: _rangeLabel(_range),
                          loading: _stepsLoading,
                          error: _stepsError,
                          summary: _stepsSummary,
                          records: _stepsRecords,
                          partial: _stepsPartial,
                          goal: _stepsGoal,
                          goalUnavailable: _stepsGoalUnavailable,
                          onRetry: _loadSteps,
                          onOpenHistory: _openStepsHistory,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (_hydrationRepository != null) ...[
                      _constrainProgressWidth(
                        _HydrationProgressSection(
                          range: _range,
                          rangeLabel: _rangeLabel(_range),
                          loading: _hydrationLoading,
                          error: _hydrationError,
                          summary: _hydrationSummary,
                          partial: _hydrationPartial,
                          goal: _hydrationGoal,
                          goalUnavailable: _hydrationGoalUnavailable,
                          onRetry: _loadHydration,
                          onSelectDay: _openHydrationDate,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    _constrainProgressWidth(
                      KeyedSubtree(
                        key: _historySectionAnchor,
                        child: ProgressActivityHistorySection(
                          key: const Key('progress_activity_history'),
                          repository: _activityHistoryRepository,
                          range: _range,
                          ownerChanges:
                              _photoRepositories?.authenticatedUserChanges ??
                              _weeklyRepository?.authenticatedUserChanges,
                          onOpenActivity: _openProgressActivity,
                          refreshVersion: _activityRefreshVersion,
                          visible: widget.visible,
                        ),
                      ),
                    ),
                    if (ProgressPhotoRepositoryScope.maybeOf(context)
                        case final repositories?) ...[
                      const SizedBox(height: AppSpacing.md),
                      _constrainProgressWidth(
                        KeyedSubtree(
                          key: _photosSectionAnchor,
                          child: ProgressPhotoSection(
                            repositories: repositories,
                            refreshVersion:
                                widget.refreshVersion + _photoRefreshVersion,
                            onPhotosChanged: _handlePhotosChanged,
                            visible: widget.visible,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _exercisePerformanceCard(
    WorkoutAnalyticsSummary summary,
    ThemeData theme,
  ) {
    final entries = summary.performanceByIdentity.entries.toList()
      ..sort(
        (a, b) => (summary.exerciseFrequency[b.key] ?? 0).compareTo(
          summary.exerciseFrequency[a.key] ?? 0,
        ),
      );
    final selected = summary.performanceByIdentity[_selectedIdentity];
    final exercise = _selectedIdentity == null
        ? null
        : _catalog[_selectedIdentity];
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Exercise performance & bests in this range',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.sm),
          DropdownMenu<String>(
            key: const Key('analytics_exercise_selector'),
            initialSelection: _selectedIdentity,
            width: double.infinity,
            enableFilter: true,
            enableSearch: true,
            label: const Text('Exercise'),
            inputDecorationTheme: theme.inputDecorationTheme.border != null
                ? theme.inputDecorationTheme
                : const InputDecorationTheme(border: OutlineInputBorder()),
            dropdownMenuEntries: [
              for (final entry in entries)
                DropdownMenuEntry(
                  value: entry.key,
                  label: _catalog[entry.key]?.name ?? 'Unavailable exercise',
                ),
            ],
            onSelected: (value) => setState(() => _selectedIdentity = value),
          ),
          if (selected != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              '${selected.sessions} completed sessions · ${selected.loggedSets} logged sets · ${selected.repetitions} logged reps',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: AppSpacing.xs / 2),
            Text(
              'Most recent: ${selected.mostRecent == null ? 'Not available' : '${_date(selected.mostRecent!.startedAt)} · ${selected.mostRecent!.name}'}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _RecordPill(
                  title: 'Heaviest set',
                  record: selected.heaviest,
                  suffix: 'kg',
                ),
                _RecordPill(
                  title: 'Most reps in a set',
                  record: selected.highestRepetitions,
                  suffix: 'reps',
                  integer: true,
                ),
                _RecordPill(
                  title: 'Estimated 1RM · Epley',
                  record: selected.bestEstimatedOneRepMax,
                  suffix: 'kg',
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Best values are calculated from completed records in the selected range; excluded dates are not compared.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (selected.bestEstimatedOneRepMax != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Estimate only; calculated from completed mass-loaded sets of 1–12 reps. It is not a tested maximum.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (selected.hasPerHandMassSets)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'Per-hand dumbbell entries are normalized to total external mass (2× per-hand) in kg for bests and estimated 1RM.',
                  key: const Key('analytics_exercise_per_hand_note'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (selected.hasNonMassSets)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'Non-mass sets (plate count, resistance level, or bodyweight) are excluded from kg bests and estimated 1RM. They are still counted in sets and reps.',
                  key: const Key('analytics_exercise_non_mass_note'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (selected.hasLegacyUnspecifiedLoad)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'Includes legacy records with unspecified load basis; their original total vs. per-hand convention is unknown.',
                  key: const Key('analytics_exercise_legacy_load_note'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (selected.trend.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              _ChartCard(
                title: '${exercise?.name ?? 'Exercise'} performance trend',
                subtitle: 'Estimated 1RM in total external kg · Epley estimate',
                child: _TrendChart(
                  points: selected.trend,
                  color: theme.colorScheme.secondary,
                  unit: 'kg',
                  seriesLabel: 'Estimated 1RM',
                ),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Text(
                  'No eligible mass-loaded sets for an estimated 1RM trend.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Values summarize completed workouts within the selected range. They are not labeled as newly achieved records.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _topExercises(WorkoutAnalyticsSummary summary, ThemeData theme) {
    final entries = summary.exerciseFrequency.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Most frequently performed', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          for (final entry in entries.take(5))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(_catalog[entry.key]?.name ?? 'Unavailable exercise'),
              trailing: Text(
                '${entry.value}',
                style: AppTypography.metricSmall(theme.brightness),
              ),
            ),
        ],
      ),
    );
  }
}

enum _ProgressSectionId {
  weekly,
  longTerm,
  goalCompletion,
  weight,
  workouts,
  cardio,
  nutrition,
  dailyActivity,
  history,
  photos,
}

class _ProgressSectionLink {
  const _ProgressSectionLink({
    required this.id,
    required this.label,
    required this.anchor,
  });

  final _ProgressSectionId id;
  final String label;
  final GlobalKey anchor;
}

class _ProgressPinnedNavigationBar extends StatelessWidget {
  const _ProgressPinnedNavigationBar({
    required this.barKey,
    required this.scrolledUnder,
    required this.sections,
    required this.activeSectionId,
    required this.onSelected,
  });

  final GlobalKey barKey;
  final bool scrolledUnder;
  final List<_ProgressSectionLink> sections;
  final _ProgressSectionId activeSectionId;
  final ValueChanged<_ProgressSectionLink> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dividerColor = colors.outlineVariant.withValues(alpha: 0.7);
    return DecoratedBox(
      key: barKey,
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(
            color: scrolledUnder ? dividerColor : Colors.transparent,
            width: 1,
          ),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          _progressHorizontalPadding(context),
          AppSpacing.xs,
          _progressHorizontalPadding(context),
          AppSpacing.sm,
        ),
        child: _constrainProgressWidth(
          _ProgressSectionNavigation(
            sections: sections,
            activeSectionId: activeSectionId,
            onSelected: onSelected,
          ),
        ),
      ),
    );
  }
}

class _LongTermRangeSelector extends StatelessWidget {
  const _LongTermRangeSelector({
    required this.selected,
    required this.onSelected,
  });

  final ProgressAnalyticsRange selected;
  final ValueChanged<ProgressAnalyticsRange> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      key: const Key('progress_long_term_range_selector'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Historical range · recorded dates only',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          container: true,
          label: 'Historical date range',
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              for (final entry in _rangeLabels.entries)
                ChoiceChip(
                  key: Key('analytics_range_${entry.key.name}'),
                  label: Text(entry.value),
                  selected: selected == entry.key,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) => onSelected(entry.key),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProgressSectionNavigation extends StatelessWidget {
  const _ProgressSectionNavigation({
    required this.sections,
    required this.activeSectionId,
    required this.onSelected,
  });

  final List<_ProgressSectionLink> sections;
  final _ProgressSectionId activeSectionId;
  final ValueChanged<_ProgressSectionLink> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final activeSection =
        sections
            .where((section) => section.id == activeSectionId)
            .firstOrNull ??
        sections.first;
    final maxMenuHeight = (MediaQuery.sizeOf(context).height * 0.55).clamp(
      200.0,
      480.0,
    );

    return LayoutBuilder(
      builder: (context, constraints) => MenuAnchor(
        alignmentOffset: const Offset(0, AppSpacing.xs),
        style: MenuStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
          ),
          maximumSize: WidgetStatePropertyAll(
            Size(constraints.maxWidth, maxMenuHeight),
          ),
        ),
        menuChildren: [
          for (final section in sections)
            Builder(
              builder: (context) {
                final isActive = section.id == activeSection.id;
                return Semantics(
                  selected: isActive,
                  child: MenuItemButton(
                    key: Key(
                      'progress_jump_${section.label.toLowerCase().replaceAll(' ', '_')}',
                    ),
                    leadingIcon: ExcludeSemantics(
                      child: SizedBox(
                        width: AppIconSizes.standard,
                        child: Center(
                          child: Icon(
                            isActive
                                ? Icons.check_rounded
                                : Icons.circle_outlined,
                            size: isActive
                                ? AppIconSizes.standard
                                : AppSpacing.sm,
                            color: isActive
                                ? colors.primary
                                : colors.onSurfaceVariant.withValues(
                                    alpha: 0.45,
                                  ),
                          ),
                        ),
                      ),
                    ),
                    style: MenuItemButton.styleFrom(
                      minimumSize: const Size(
                        AppSizes.minimumTapTarget,
                        AppSizes.minimumTapTarget,
                      ),
                      backgroundColor: isActive
                          ? colors.primaryContainer
                          : null,
                      foregroundColor: isActive
                          ? colors.onPrimaryContainer
                          : colors.onSurface,
                    ),
                    onPressed: () => onSelected(section),
                    child: Text(
                      section.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: isActive
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
        builder: (context, controller, _) => Semantics(
          button: true,
          expanded: controller.isOpen,
          label: 'Jump to section, currently ${activeSection.label}',
          child: OutlinedButton(
            key: const Key('progress_jump_to_section'),
            onPressed: () {
              if (controller.isOpen) {
                controller.close();
              } else {
                controller.open();
              }
            },
            style: OutlinedButton.styleFrom(
              alignment: AlignmentDirectional.centerStart,
              minimumSize: const Size(
                AppSizes.minimumTapTarget,
                AppSizes.minimumTapTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md - AppSpacing.xs,
                vertical: AppSpacing.sm,
              ),
              backgroundColor:
                  theme.extension<AppSurfaceColors>()?.base ?? colors.surface,
              foregroundColor: colors.onSurface,
              side: BorderSide(
                color: controller.isOpen ? colors.primary : colors.outline,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
            ),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Icon(
                    Icons.format_list_bulleted_rounded,
                    size: AppIconSizes.standard,
                    color: colors.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      activeSection.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    controller.isOpen
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: AppIconSizes.standard,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DailyStepProgressSection extends StatelessWidget {
  const _DailyStepProgressSection({
    required this.range,
    required this.rangeLabel,
    required this.loading,
    required this.error,
    required this.summary,
    required this.records,
    required this.partial,
    required this.goal,
    required this.goalUnavailable,
    required this.onRetry,
    required this.onOpenHistory,
  });

  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final bool loading;
  final String? error;
  final DailyStepsAnalytics? summary;
  final List<DailyStepRecord> records;
  final bool partial;
  final StepGoal? goal;
  final bool goalUnavailable;
  final VoidCallback onRetry;
  final VoidCallback onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final semantic = theme.extension<AppSemanticColors>();
    final value = summary;
    return AppCard(
      key: const Key('progress_daily_steps_section'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Daily step progress',
            subtitle: '$rangeLabel · manually recorded entries',
            leading: ExcludeSemantics(
              child: Container(
                width: AppSpacing.xl,
                height: AppSpacing.xl,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadii.compact),
                ),
                child: Icon(
                  Icons.directions_walk_rounded,
                  size: AppIconSizes.standard,
                  color: colors.onPrimaryContainer,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Missing dates are not counted as zero.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (loading) ...[
            Semantics(
              key: const Key('progress_steps_loading'),
              container: true,
              liveRegion: true,
              label: 'Loading daily step progress',
              child: const ExcludeSemantics(child: LinearProgressIndicator()),
            ),
            const SizedBox(height: AppSpacing.md),
            const _DailyStepsLoadingPlaceholder(),
          ] else if (error != null) ...[
            Semantics(
              container: true,
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.cloud_off_outlined,
                        size: AppIconSizes.standard,
                        color: colors.onErrorContainer,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        error!,
                        key: const Key('progress_steps_error'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('retry_progress_steps'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.minimumTapTarget,
                  ),
                ),
                onPressed: onRetry,
                icon: const ExcludeSemantics(
                  child: Icon(Icons.refresh, size: AppIconSizes.standard),
                ),
                label: const Text('Retry'),
              ),
            ),
          ] else if (value == null) ...[
            _StepStatusPanel(
              icon: Icons.info_outline,
              backgroundColor: surfaces?.raised ?? colors.surfaceContainer,
              foregroundColor: colors.onSurfaceVariant,
              child: Text(
                'Unavailable',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ] else ...[
            if (partial) ...[
              _StepStatusPanel(
                icon: Icons.warning_amber_rounded,
                liveRegion: true,
                backgroundColor:
                    semantic?.warningContainer ?? colors.tertiaryContainer,
                foregroundColor:
                    semantic?.onWarningContainer ?? colors.onTertiaryContainer,
                child: Text(
                  'Showing a partial history; some saved records could not be read safely.',
                  key: const Key('progress_steps_partial'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color:
                        semantic?.onWarningContainer ??
                        colors.onTertiaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                const gap = AppSpacing.sm;
                final textScale = MediaQuery.textScalerOf(context)
                    .scale(1)
                    .clamp(1.0, 2.0);
                final effectiveMin = 132.0 * (textScale >= 1.4 ? 1.35 : 1.0);
                final minTwoColWidth = effectiveMin * 2 + gap;
                final columns =
                    (constraints.maxWidth >= 680 && textScale <= 1.15)
                    ? 4
                    : (constraints.maxWidth >= minTwoColWidth ? 2 : 1);
                final width =
                    (constraints.maxWidth - (columns - 1) * gap) / columns;
                final highest = value.highestRecord;
                final dateText = highest == null
                    ? null
                    : MaterialLocalizations.of(context).formatShortDate(
                        DateTime(
                          highest.calendarDate.year,
                          highest.calendarDate.month,
                          highest.calendarDate.day,
                        ),
                      );
                final tiles = <(String, String, bool)>[
                  ('Total steps', formatStepCount(value.totalSteps), false),
                  ('Days recorded', '${value.recordedDays}', false),
                  (
                    'Average per recorded day',
                    value.averageStepsPerRecordedDay == null
                        ? 'Not recorded'
                        : formatStepAverage(value.averageStepsPerRecordedDay!),
                    value.averageStepsPerRecordedDay == null,
                  ),
                  (
                    'Highest day',
                    highest == null
                        ? 'Not recorded'
                        : '${formatStepCount(highest.stepCount)} · $dateText',
                    highest == null,
                  ),
                ];
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final tile in tiles)
                      SizedBox(
                        width: width,
                        child: _StepMetricTile(
                          label: tile.$1,
                          value: tile.$2,
                          missing: tile.$3,
                        ),
                      ),
                  ],
                );
              },
            ),
            if (value.recordedDays == 0) ...[
              const SizedBox(height: AppSpacing.sm),
              _StepStatusPanel(
                icon: Icons.info_outline,
                backgroundColor: surfaces?.raised ?? colors.surfaceContainer,
                foregroundColor: colors.onSurfaceVariant,
                child: Text(
                  'No recorded step days in this range.',
                  key: const Key('progress_steps_empty'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            if (records.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: colors.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              _StepHistoryChart(
                records: records,
                goal: goal,
                range: range,
                rangeLabel: rangeLabel,
                isPartial: partial,
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (goalUnavailable)
              _StepStatusPanel(
                icon: Icons.info_outline,
                backgroundColor: colors.surfaceContainerHighest,
                foregroundColor: colors.onSurfaceVariant,
                child: Text(
                  'Daily goal data is unavailable.',
                  key: const Key('progress_steps_goal_unavailable'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else if (goal == null)
              _StepStatusPanel(
                icon: Icons.flag_outlined,
                backgroundColor: colors.surfaceContainerHighest,
                foregroundColor: colors.onSurfaceVariant,
                child: Text(
                  'No daily step goal is set.',
                  key: const Key('progress_steps_no_goal'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else
              _StepStatusPanel(
                icon: (value.goalAchievedDays ?? 0) > 0
                    ? Icons.check_circle_outline
                    : Icons.flag_outlined,
                backgroundColor: (value.goalAchievedDays ?? 0) > 0
                    ? (semantic?.successContainer ?? colors.secondaryContainer)
                    : (surfaces?.raised ?? colors.surfaceContainer),
                foregroundColor: (value.goalAchievedDays ?? 0) > 0
                    ? (semantic?.onSuccessContainer ??
                          colors.onSecondaryContainer)
                    : colors.onSurfaceVariant,
                child: Text(
                  '${value.goalAchievedDays ?? 0} of ${value.recordedDays} recorded days met your ${goal!.dailyTarget}-step goal.',
                  key: const Key('progress_steps_goal_days'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: (value.goalAchievedDays ?? 0) > 0
                        ? (semantic?.onSuccessContainer ??
                              colors.onSecondaryContainer)
                        : colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            key: const Key('progress_open_step_history'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(
                AppSizes.minimumTapTarget,
                AppSizes.minimumTapTarget,
              ),
            ),
            onPressed: onOpenHistory,
            icon: const ExcludeSemantics(
              child: Icon(Icons.history, size: AppIconSizes.standard),
            ),
            label: const Text('View step history'),
          ),
        ],
      ),
    );
  }
}

class _StepStatusPanel extends StatelessWidget {
  const _StepStatusPanel({
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.child,
    this.liveRegion = false,
  });

  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final Widget child;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final panel = Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppRadii.compact),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Icon(
              icon,
              size: AppIconSizes.standard,
              color: foregroundColor,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: child),
        ],
      ),
    );
    return liveRegion ? Semantics(liveRegion: true, child: panel) : panel;
  }
}

class _DailyStepsLoadingPlaceholder extends StatelessWidget {
  const _DailyStepsLoadingPlaceholder();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final surfaces = Theme.of(context).extension<AppSurfaceColors>();
    final blockColor = (surfaces?.raised ?? colors.surfaceContainer).withValues(
      alpha: 0.75,
    );
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final height in const [88.0, 112.0]) ...[
            Container(
              height: height,
              decoration: BoxDecoration(
                color: blockColor,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}

class _StepMetricTile extends StatelessWidget {
  const _StepMetricTile({
    required this.label,
    required this.value,
    this.missing = false,
  });

  final String label;
  final String value;
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surfaces?.raised ?? colors.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs / 2),
            Text(
              value,
              style: missing
                  ? theme.textTheme.titleSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    )
                  : AppTypography.metricCompact(theme.brightness),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepHistoryChart extends StatelessWidget {
  const _StepHistoryChart({
    required this.records,
    required this.goal,
    required this.range,
    required this.rangeLabel,
    required this.isPartial,
  });

  final List<DailyStepRecord> records;
  final StepGoal? goal;
  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final bool isPartial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final localizations = MaterialLocalizations.of(context);
    final aggregation = CalendarTimelineSeries.defaultAggregationFor(range);
    final series = CalendarTimelineSeries.build(
      observations: [
        for (final record in records)
          (date: record.calendarDate, value: record.stepCount.toDouble()),
      ],
      range: range,
      aggregation: aggregation,
      mode: TimelineBucketMode.average,
      isPartial: isPartial,
    );
    final goalTarget = goal?.dailyTarget.toDouble();
    final recordedDetails = series.buckets
        .where((bucket) => bucket.hasData)
        .map((bucket) {
          final label = bucket.isSingleDay
              ? localizations.formatFullDate(
                  DateTime(
                    bucket.start.year,
                    bucket.start.month,
                    bucket.start.day,
                  ),
                )
              : '${localizations.formatShortMonthDay(DateTime(bucket.start.year, bucket.start.month, bucket.start.day))}–${localizations.formatShortMonthDay(DateTime(bucket.end.year, bucket.end.month, bucket.end.day))}';
          return '$label: ${bucket.value!.round()} steps';
        })
        .join('; ');
    final missingCount = series.missingBucketCount;
    final unitWord = aggregation == TimelineAggregation.weekly
        ? (missingCount == 1 ? 'week' : 'weeks')
        : (missingCount == 1 ? 'date' : 'dates');
    final missingDescription = missingCount == 0
        ? ''
        : ' $missingCount unrecorded $unitWord preserved as gaps (not counted as zero).';
    final goalDescription = goal == null
        ? ''
        : ' Current configured target: ${goal!.dailyTarget} steps; historical target settings are not stored.';
    final subtitle = aggregation == TimelineAggregation.weekly
        ? 'Weekly average on recorded days in $rangeLabel · unrecorded weeks marked.'
        : 'Calendar timeline for $rangeLabel · unrecorded dates marked separately from 0 steps.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Step history',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs / 2),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xs,
          children: [
            _ChartLegendItem(
              color: colors.primary,
              label: 'Recorded steps · steps',
            ),
            if (goal != null) ...[
              _ChartLegendItem(
                color: semantic?.success ?? colors.secondary,
                label: 'Current goal met',
              ),
              _ChartLegendItem(
                color: colors.tertiary,
                label: 'Current goal · ${goal!.dailyTarget} steps',
                line: true,
                dashed: true,
              ),
            ],
          ],
        ),
        if (goal != null) ...[
          const SizedBox(height: AppSpacing.xs / 2),
          Text(
            'The target line uses your current configured goal; historical target changes are not stored.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.xs),
        ProgressTimelineChart(
          semanticsKey: const Key('progress_steps_history_chart'),
          series: series,
          color: colors.primary,
          unit: 'steps',
          seriesLabel: 'Step history',
          target: goalTarget,
          targetColor: colors.tertiary,
          highlightColor: semantic?.success ?? colors.secondary,
          highlightMode: TimelineHighlightMode.atOrAboveTarget,
          integer: true,
          formatValue: (value) => formatStepCount(value.round()),
          missingSlotLabel: 'not recorded',
          emptyMessage: 'No recorded step days in this range.',
          semanticsLabel:
              'Step history chart. $rangeLabel. '
              '${aggregation == TimelineAggregation.weekly ? 'Weekly average steps on recorded days' : 'Recorded daily steps'}: '
              '$recordedDetails.$missingDescription$goalDescription',
        ),
      ],
    );
  }
}

class _ChartLegendItem extends StatelessWidget {
  const _ChartLegendItem({
    required this.color,
    required this.label,
    this.line = false,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final bool line;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: ExcludeSemantics(
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.xs,
        children: [
          SizedBox(
            width: 22,
            height: 12,
            child: CustomPaint(
              painter: _ProgressLegendMarkPainter(
                color: color,
                line: line,
                dashed: dashed,
              ),
            ),
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    ),
  );
}

class _ProgressLegendMarkPainter extends CustomPainter {
  const _ProgressLegendMarkPainter({
    required this.color,
    required this.line,
    required this.dashed,
  });

  final Color color;
  final bool line;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = line ? 2 : 1;
    final centerY = size.height / 2;
    if (!line) {
      canvas.drawCircle(Offset(size.width / 2, centerY), 4, paint);
    } else if (dashed) {
      for (var x = 0.0; x < size.width; x += 7) {
        canvas.drawLine(
          Offset(x, centerY),
          Offset((x + 4).clamp(0.0, size.width).toDouble(), centerY),
          paint,
        );
      }
    } else {
      canvas.drawLine(Offset(0, centerY), Offset(size.width, centerY), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressLegendMarkPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.line != line ||
      oldDelegate.dashed != dashed;
}

class _CardioProgressSection extends StatelessWidget {
  const _CardioProgressSection({
    required this.range,
    required this.rangeLabel,
    required this.loading,
    required this.error,
    required this.summary,
    required this.trends,
    required this.historyPartial,
    required this.onRetry,
    required this.onOpenHistory,
  });

  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final bool loading;
  final String? error;
  final CardioAnalytics? summary;
  final CardioTrendSeries? trends;
  final bool historyPartial;
  final VoidCallback onRetry;
  final VoidCallback onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          key: const Key('cardio_progress_heading'),
          title: 'Cardio progress',
          subtitle:
              '$rangeLabel selected · recorded cardio sessions and optional metrics',
        ),
        const SizedBox(height: AppSpacing.sm),
        if (loading)
          Center(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Semantics(
                liveRegion: true,
                label: 'Loading cardio progress',
                child: CircularProgressIndicator(
                  key: Key('cardio_progress_loading'),
                ),
              ),
            ),
          )
        else if (error != null)
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(
                          child: Icon(
                            Icons.cloud_off_outlined,
                            size: AppIconSizes.standard,
                            color: colors.onErrorContainer,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            error!,
                            key: const Key('cardio_progress_error'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    TextButton.icon(
                      key: const Key('retry_cardio_progress'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(
                          AppSizes.minimumTapTarget,
                          AppSizes.minimumTapTarget,
                        ),
                      ),
                      onPressed: onRetry,
                      icon: const ExcludeSemantics(
                        child: Icon(Icons.refresh, size: AppIconSizes.standard),
                      ),
                      label: const Text('Retry'),
                    ),
                    TextButton(
                      key: const Key('open_cardio_history_error'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(
                          AppSizes.minimumTapTarget,
                          AppSizes.minimumTapTarget,
                        ),
                      ),
                      onPressed: onOpenHistory,
                      child: const Text('Cardio history'),
                    ),
                  ],
                ),
              ],
            ),
          )
        else if (summary == null || summary!.activityCount == 0)
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No cardio activities in this range.',
                  key: const Key('cardio_progress_empty'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                TextButton(
                  key: const Key('open_cardio_history_empty'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(
                      AppSizes.minimumTapTarget,
                      AppSizes.minimumTapTarget,
                    ),
                  ),
                  onPressed: onOpenHistory,
                  child: const Text('Cardio history'),
                ),
              ],
            ),
          )
        else ...[
          _cardioMetrics(summary!),
          if (summary!.distance.recordedCount < summary!.activityCount ||
              summary!.calories.recordedCount < summary!.activityCount)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                'Missing distance or calorie entries are excluded from totals.',
                key: const Key('cardio_missing_data_note'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          if (historyPartial)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: _StepStatusPanel(
                icon: Icons.warning_amber_rounded,
                liveRegion: true,
                backgroundColor:
                    semantic?.warningContainer ?? colors.tertiaryContainer,
                foregroundColor:
                    semantic?.onWarningContainer ?? colors.onTertiaryContainer,
                child: Text(
                  'Cardio trends use the available history pages and are partial.',
                  key: const Key('progress_cardio_trend_partial'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color:
                        semantic?.onWarningContainer ??
                        colors.onTertiaryContainer,
                  ),
                ),
              ),
            ),
          if (trends != null && trends!.hasAnyData) ...[
            const SizedBox(height: AppSpacing.md),
            if (trends!.activities.length == 1)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(
                  '1 recorded cardio date in this range. Log more sessions to compare trends over time.',
                  key: const Key('cardio_single_session_note'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            _WorkoutTimelineChartCard(
              title: 'Cardio activity trend',
              subtitle:
                  CalendarTimelineSeries.defaultAggregationFor(range) ==
                      TimelineAggregation.weekly
                  ? 'Recorded sessions by week · unrecorded weeks marked'
                  : 'Recorded sessions by local date · unrecorded dates marked',
              series: CalendarTimelineSeries.build(
                observations: [
                  for (final point in trends!.activities)
                    (date: point.date, value: point.value),
                ],
                range: range,
                mode: TimelineBucketMode.sum,
                isPartial: trends!.isPartial,
              ),
              color: colors.primary,
              unit: 'sessions',
              seriesLabel: 'Recorded cardio sessions',
              integer: true,
              missingSlotLabel: 'no cardio recorded',
              semanticsKey: const Key('cardio_activity_chart'),
            ),
            _WorkoutTimelineChartCard(
              title: 'Cardio duration trend',
              subtitle:
                  CalendarTimelineSeries.defaultAggregationFor(range) ==
                      TimelineAggregation.weekly
                  ? 'Total recorded duration by week (minutes)'
                  : 'Recorded duration by local date (minutes)',
              series: CalendarTimelineSeries.build(
                observations: [
                  for (final point in trends!.durationSeconds)
                    (date: point.date, value: point.value / 60),
                ],
                range: range,
                mode: TimelineBucketMode.sum,
                isPartial: trends!.isPartial,
              ),
              color: colors.tertiary,
              unit: 'minutes',
              seriesLabel: 'Recorded duration',
              missingSlotLabel: 'no cardio recorded',
              semanticsKey: const Key('cardio_duration_chart'),
            ),
            if (trends!.distanceKm.isNotEmpty)
              _WorkoutTimelineChartCard(
                title: 'Cardio distance trend',
                subtitle:
                    'Recorded distance only · ${trends!.activitiesWithDistance} ${trends!.activitiesWithDistance == 1 ? 'activity' : 'activities'} had distance',
                series: CalendarTimelineSeries.build(
                  observations: [
                    for (final point in trends!.distanceKm)
                      (date: point.date, value: point.value),
                  ],
                  range: range,
                  mode: TimelineBucketMode.sum,
                  isPartial: trends!.isPartial,
                ),
                color: colors.secondary,
                unit: 'km',
                seriesLabel: 'Recorded distance',
                missingSlotLabel: 'no distance recorded',
                semanticsKey: const Key('cardio_distance_chart'),
              ),
          ] else ...[
            const SizedBox(height: AppSpacing.md),
          ],
          AppCard(
            key: const Key('cardio_type_breakdown'),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('By activity type', style: theme.textTheme.titleLarge),
                const SizedBox(height: AppSpacing.md),
                for (
                  var index = 0;
                  index < summary!.byType.length;
                  index++
                ) ...[
                  if (index > 0)
                    Divider(
                      height: AppSpacing.lg,
                      thickness: 1,
                      color: colors.outlineVariant.withValues(alpha: 0.55),
                    ),
                  _CardioActivityTypeRow(row: summary!.byType[index]),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppCard(
            key: const Key('cardio_recent_card'),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    Text('Cardio sessions', style: theme.textTheme.titleLarge),
                    TextButton(
                      key: const Key('open_cardio_history_from_progress'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(
                          AppSizes.minimumTapTarget,
                          AppSizes.minimumTapTarget,
                        ),
                      ),
                      onPressed: onOpenHistory,
                      child: const Text('Cardio history'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  historyPartial
                      ? 'Some cardio records could not be loaded. Open Cardio history or check Activity history below.'
                      : 'Recent cardio sessions are shown in Activity history below.',
                  key: historyPartial
                      ? const Key('cardio_recent_partial_empty')
                      : const Key('cardio_history_reference_note'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _cardioMetrics(CardioAnalytics value) {
    final items = <(Key, String, String, bool)>[
      (
        const Key('cardio_summary_activities'),
        'Recorded activities',
        '${value.activityCount}',
        false,
      ),
      (
        const Key('cardio_summary_duration'),
        'Total duration',
        _cardioDuration(value.durationSeconds),
        false,
      ),
      (
        const Key('cardio_summary_distance'),
        'Recorded distance',
        _measurement(value.distance, value.activityCount, 'km'),
        !value.distance.hasRecordedValues,
      ),
      (
        const Key('cardio_summary_calories'),
        'Manually recorded calories',
        _measurement(value.calories, value.activityCount, 'kcal'),
        !value.calories.hasRecordedValues,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        const gap = AppSpacing.sm;
        final textScale = MediaQuery.textScalerOf(context)
            .scale(1)
            .clamp(1.0, 2.0);
        final effectiveMin = 132.0 * (textScale >= 1.4 ? 1.45 : 1.0);
        final minTwoColWidth = effectiveMin * 2 + gap;
        final columns = (constraints.maxWidth >= 680 && textScale <= 1.15)
            ? 4
            : (constraints.maxWidth >= minTwoColWidth ? 2 : 1);
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          key: const Key('cardio_summary_grid'),
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final item in items)
              SizedBox(
                width: width,
                child: AppCard(
                  key: item.$1,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.$2,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        item.$3,
                        style: item.$4
                            ? theme.textTheme.titleMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              )
                            : AppTypography.metricMedium(theme.brightness),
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
}

class _CardioActivityTypeRow extends StatelessWidget {
  const _CardioActivityTypeRow({required this.row});

  final CardioActivityTypeAnalytics row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final metrics = <(String, String, bool)>[
      ('Activities', '${row.activityCount}', false),
      ('Total duration', _cardioDuration(row.durationSeconds), false),
      (
        'Recorded distance',
        _measurement(row.distance, row.activityCount, 'km'),
        !row.distance.hasRecordedValues,
      ),
      (
        'Manually recorded calories',
        _measurement(row.calories, row.activityCount, 'kcal'),
        !row.calories.hasRecordedValues,
      ),
    ];

    return Column(
      key: Key('cardio_type_row_${row.activityType.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(row.activityType.label, style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = AppSpacing.md;
            final textScale = MediaQuery.textScalerOf(context)
                .scale(1)
                .clamp(1.0, 2.0);
            final effectiveMin = 120.0 * (textScale >= 1.4 ? 1.5 : 1.0);
            final minTwoColWidth = effectiveMin * 2 + gap;
            final columns = (constraints.maxWidth >= 640 && textScale <= 1.15)
                ? 4
                : (constraints.maxWidth >= minTwoColWidth ? 2 : 1);
            final width =
                (constraints.maxWidth - (columns - 1) * gap) / columns;

            return Wrap(
              spacing: gap,
              runSpacing: AppSpacing.sm,
              children: [
                for (final metric in metrics)
                  SizedBox(
                    width: width,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          metric.$1,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs / 2),
                        Text(
                          metric.$2,
                          style: metric.$3
                              ? theme.textTheme.titleSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                )
                              : AppTypography.metricCompact(theme.brightness),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

String _formatCardioDistance(num value) =>
    '${value == 0 ? '0' : value.toDouble().toStringAsFixed(2)} km';

String _measurement(CardioMetricTotal metric, int activityCount, String unit) {
  if (!metric.hasRecordedValues) return 'Not recorded';
  final total = unit == 'km'
      ? _formatCardioDistance(metric.value)
      : '${metric.value.toInt()} $unit';
  return metric.isCompleteFor(activityCount)
      ? total
      : '$total · ${activityCount - metric.recordedCount} missing';
}

String _cardioDuration(int seconds) {
  if (seconds <= 0) return '0s';
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remaining = seconds % 60;
  if (hours > 0) {
    return remaining > 0
        ? '${hours}h ${minutes}m ${remaining}s'
        : '${hours}h ${minutes}m';
  }
  if (minutes > 0) {
    return remaining > 0 ? '${minutes}m ${remaining}s' : '${minutes}m';
  }
  return '${remaining}s';
}

class _HydrationProgressSection extends StatelessWidget {
  const _HydrationProgressSection({
    required this.range,
    required this.rangeLabel,
    required this.loading,
    required this.error,
    required this.summary,
    required this.partial,
    required this.goal,
    required this.goalUnavailable,
    required this.onRetry,
    required this.onSelectDay,
  });

  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final bool loading, goalUnavailable;
  final String? error;
  final HydrationPeriodAnalytics? summary;
  final bool partial;
  final HydrationGoal? goal;
  final VoidCallback onRetry;
  final ValueChanged<DateTime> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final semantic = theme.extension<AppSemanticColors>();
    final localizations = MaterialLocalizations.of(context);
    final value = summary;
    final goal = this.goal;

    return AppCard(
      key: const Key('progress_hydration_section'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Hydration progress',
            subtitle: '$rangeLabel selected · recorded intake only',
            leading: ExcludeSemantics(
              child: Container(
                width: AppSpacing.xl,
                height: AppSpacing.xl,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadii.compact),
                ),
                child: Icon(
                  Icons.water_drop_outlined,
                  size: AppIconSizes.standard,
                  color: colors.onPrimaryContainer,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Missing dates are omitted.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (loading) ...[
            Semantics(
              key: const Key('progress_hydration_loading'),
              container: true,
              liveRegion: true,
              label: 'Loading hydration progress',
              child: const ExcludeSemantics(child: LinearProgressIndicator()),
            ),
            const SizedBox(height: AppSpacing.md),
            const _DailyStepsLoadingPlaceholder(),
          ] else if (error != null) ...[
            Semantics(
              container: true,
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.cloud_off_outlined,
                        size: AppIconSizes.standard,
                        color: colors.onErrorContainer,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        error!,
                        key: const Key('progress_hydration_error'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('retry_progress_hydration'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.minimumTapTarget,
                  ),
                ),
                onPressed: onRetry,
                icon: const ExcludeSemantics(
                  child: Icon(Icons.refresh, size: AppIconSizes.standard),
                ),
                label: const Text('Retry hydration progress'),
              ),
            ),
          ] else if (value == null) ...[
            _StepStatusPanel(
              icon: Icons.info_outline,
              backgroundColor: surfaces?.raised ?? colors.surfaceContainer,
              foregroundColor: colors.onSurfaceVariant,
              child: Text(
                'Unavailable',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ] else ...[
            if (partial) ...[
              _StepStatusPanel(
                icon: Icons.warning_amber_rounded,
                liveRegion: true,
                backgroundColor:
                    semantic?.warningContainer ?? colors.tertiaryContainer,
                foregroundColor:
                    semantic?.onWarningContainer ?? colors.onTertiaryContainer,
                child: Text(
                  'Showing a partial history; some saved records could not be read safely.',
                  key: const Key('progress_hydration_partial'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color:
                        semantic?.onWarningContainer ??
                        colors.onTertiaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            Builder(
              builder: (context) {
                final hasRecords = value.days.isNotEmpty;
                final bestDay = value.bestDay;
                final bestDayDate = bestDay == null
                    ? null
                    : localizations.formatShortDate(
                        DateTime(
                          bestDay.date.year,
                          bestDay.date.month,
                          bestDay.date.day,
                        ),
                      );
                final avgMl = value.averageMlPerRecordedDay;
                final tiles = <(String, String, bool)>[
                  (
                    'Total intake',
                    hasRecords
                        ? '${formatStepCount(value.totalMl)} ml'
                        : 'Not recorded',
                    !hasRecords,
                  ),
                  ('Days with intake', '${value.recordedDays}', false),
                  (
                    'Average per recorded day',
                    avgMl == null
                        ? 'Not recorded'
                        : '${formatStepCount(int.parse(avgMl.toStringAsFixed(0)))} ml',
                    avgMl == null,
                  ),
                  (
                    'Highest day',
                    bestDay == null
                        ? 'Not recorded'
                        : '${formatStepCount(bestDay.totalMl)} ml · $bestDayDate',
                    bestDay == null,
                  ),
                ];
                return LayoutBuilder(
                  builder: (context, constraints) {
                    const gap = AppSpacing.sm;
                    final textScale = MediaQuery.textScalerOf(context)
                        .scale(1)
                        .clamp(1.0, 2.0);
                    final effectiveMin =
                        132.0 * (textScale >= 1.4 ? 1.35 : 1.0);
                    final minTwoColWidth = effectiveMin * 2 + gap;
                    final columns = constraints.maxWidth >= minTwoColWidth
                        ? 2
                        : 1;
                    final width =
                        (constraints.maxWidth - (columns - 1) * gap) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final tile in tiles)
                          SizedBox(
                            width: width,
                            child: _StepMetricTile(
                              label: tile.$1,
                              value: tile.$2,
                              missing: tile.$3,
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
            if (value.days.isEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              _StepStatusPanel(
                icon: Icons.info_outline,
                backgroundColor: surfaces?.raised ?? colors.surfaceContainer,
                foregroundColor: colors.onSurfaceVariant,
                child: Text(
                  'No recorded intake for this range.',
                  key: const Key('progress_hydration_empty'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (goal == null && goalUnavailable)
              _StepStatusPanel(
                icon: Icons.info_outline,
                backgroundColor: colors.surfaceContainerHighest,
                foregroundColor: colors.onSurfaceVariant,
                child: Text(
                  'The configured hydration goal could not be loaded; goal status is unavailable.',
                  key: const Key('progress_hydration_goal_unavailable'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else if (goal == null)
              _StepStatusPanel(
                icon: Icons.flag_outlined,
                backgroundColor: colors.surfaceContainerHighest,
                foregroundColor: colors.onSurfaceVariant,
                child: Text(
                  value.days.isEmpty
                      ? 'Goal not set'
                      : '${value.recordedDays} ${value.recordedDays == 1 ? 'day' : 'days'} with intake · Goal not set',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else
              _StepStatusPanel(
                icon: (value.goalAchievedDays ?? 0) > 0
                    ? Icons.check_circle_outline
                    : Icons.flag_outlined,
                backgroundColor: (value.goalAchievedDays ?? 0) > 0
                    ? (semantic?.successContainer ?? colors.secondaryContainer)
                    : (surfaces?.raised ?? colors.surfaceContainer),
                foregroundColor: (value.goalAchievedDays ?? 0) > 0
                    ? (semantic?.onSuccessContainer ??
                          colors.onSecondaryContainer)
                    : colors.onSurfaceVariant,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${value.goalAchievedDays ?? 0} ${(value.goalAchievedDays ?? 0) == 1 ? 'day' : 'days'} met '
                      'of ${value.recordedDays} ${value.recordedDays == 1 ? 'day' : 'days'} with intake',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: (value.goalAchievedDays ?? 0) > 0
                            ? (semantic?.onSuccessContainer ??
                                  colors.onSecondaryContainer)
                            : colors.onSurface,
                      ),
                    ),
                    if (value.days.any((day) => (day.exceededMl ?? 0) > 0)) ...[
                      const SizedBox(height: AppSpacing.xs / 2),
                      Text(
                        '${value.days.where((day) => (day.exceededMl ?? 0) > 0).length} '
                        '${value.days.where((day) => (day.exceededMl ?? 0) > 0).length == 1 ? 'day' : 'days'} over target',
                        key: const Key('progress_hydration_over_target_note'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: (value.goalAchievedDays ?? 0) > 0
                              ? (semantic?.onSuccessContainer ??
                                    colors.onSecondaryContainer)
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xs / 2),
                    Text(
                      'Current configured goal: ${formatStepCount(goal.targetMl)} ml/day. Historical goal changes are not stored.',
                      key: const Key('progress_hydration_goal_context'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: (value.goalAchievedDays ?? 0) > 0
                            ? (semantic?.onSuccessContainer ??
                                  colors.onSecondaryContainer)
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            if (value.days.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: colors.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                children: [
                  if (goal == null)
                    _ChartLegendItem(
                      color: AppColors.dataBlueOf(theme.brightness),
                      label: 'Recorded intake · ml',
                    )
                  else ...[
                    _ChartLegendItem(
                      color: AppColors.dataBlueOf(theme.brightness),
                      label: 'Below current goal',
                    ),
                    _ChartLegendItem(
                      color: semantic?.success ?? colors.tertiary,
                      label: 'Current goal met',
                    ),
                    _ChartLegendItem(
                      color: colors.tertiary,
                      label: 'Target · ${formatStepCount(goal.targetMl)} ml',
                      line: true,
                      dashed: true,
                    ),
                  ],
                ],
              ),
              _HydrationBars(
                days: value.days,
                range: range,
                rangeLabel: rangeLabel,
                goal: goal,
                isPartial: partial,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: colors.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              Text(
                'Recent recorded days',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.xs / 2),
              Text(
                'Select a date to view or update entries.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              for (final day in value.days.reversed.take(7))
                ListTile(
                  key: Key(
                    'progress_hydration_day_${day.date.toIso8601String()}',
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                  ),
                  minTileHeight: AppSizes.minimumTapTarget,
                  title: Text(
                    localizations.formatMediumDate(
                      DateTime(day.date.year, day.date.month, day.date.day),
                    ),
                  ),
                  subtitle: Text(
                    '${formatStepCount(day.totalMl)} ml · ${day.entryCount} ${day.entryCount == 1 ? 'entry' : 'entries'}${switch (DailyProgressGoalMetric.hydration.evaluate(actual: day.totalMl.toDouble(), target: day.goalMl?.toDouble())) {
                      DailyProgressGoalStatus.unavailable => '',
                      final s when s.isAchieved && (day.exceededMl ?? 0) > 0 =>
                        ' · Met · ${formatStepCount(day.exceededMl!)} ml over target',
                      final s when s.isAchieved => ' · Met',
                      _ =>
                        ' · Not met · ${formatStepCount(day.remainingMl!)} ml remaining',
                    }}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  trailing: ExcludeSemantics(
                    child: Icon(
                      Icons.chevron_right,
                      size: AppIconSizes.standard,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  onTap: () => onSelectDay(day.date),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _HydrationBars extends StatelessWidget {
  const _HydrationBars({
    required this.days,
    required this.range,
    required this.rangeLabel,
    required this.goal,
    required this.isPartial,
  });

  final List<HydrationDailyAnalytics> days;
  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final HydrationGoal? goal;
  final bool isPartial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final localizations = MaterialLocalizations.of(context);
    final aggregation = CalendarTimelineSeries.defaultAggregationFor(range);
    final series = CalendarTimelineSeries.build(
      observations: [
        for (final day in days) (date: day.date, value: day.totalMl.toDouble()),
      ],
      range: range,
      aggregation: aggregation,
      mode: TimelineBucketMode.average,
      isPartial: isPartial,
    );
    final goalTarget = goal?.targetMl.toDouble();
    final recordedDetails = series.buckets
        .where((bucket) => bucket.hasData)
        .map((bucket) {
          final label = bucket.isSingleDay
              ? localizations.formatFullDate(
                  DateTime(
                    bucket.start.year,
                    bucket.start.month,
                    bucket.start.day,
                  ),
                )
              : '${localizations.formatShortMonthDay(DateTime(bucket.start.year, bucket.start.month, bucket.start.day))}–${localizations.formatShortMonthDay(DateTime(bucket.end.year, bucket.end.month, bucket.end.day))}';
          final metText = goalTarget == null
              ? ''
              : DailyProgressGoalMetric.hydration
                    .evaluate(actual: bucket.value!, target: goalTarget)
                    .isAchieved
              ? ', current goal met'
              : ', current goal not met';
          return '$label: ${formatStepCount(bucket.value!.round())} ml$metText';
        })
        .join('; ');
    final subtitle = aggregation == TimelineAggregation.weekly
        ? 'Weekly average on recorded days in $rangeLabel · unrecorded weeks marked.'
        : 'Calendar timeline for $rangeLabel · unrecorded dates marked without zero-fill.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        ProgressTimelineChart(
          semanticsKey: const Key('progress_hydration_history_chart'),
          series: series,
          color: AppColors.dataBlueOf(theme.brightness),
          unit: 'ml',
          seriesLabel: 'Hydration history',
          target: goalTarget,
          targetColor: colors.tertiary,
          highlightColor: semantic?.success ?? colors.tertiary,
          highlightMode: TimelineHighlightMode.atOrAboveTarget,
          goalMetric: DailyProgressGoalMetric.hydration,
          showOverTargetDetail: true,
          integer: true,
          formatValue: (value) => formatStepCount(value.round()),
          missingSlotLabel: 'no water logged',
          emptyMessage: 'No recorded hydration days in this range.',
          semanticsLabel:
              'Daily hydration history ($rangeLabel). $recordedDetails.'
              '${goalTarget == null ? '' : ' Dashed target line at ${formatStepCount(goal!.targetMl)} ml.'}',
        ),
      ],
    );
  }
}

class _WorkoutTimelineChartCard extends StatelessWidget {
  const _WorkoutTimelineChartCard({
    required this.title,
    required this.subtitle,
    required this.series,
    required this.color,
    required this.unit,
    required this.seriesLabel,
    this.integer = false,
    this.missingSlotLabel = 'no recorded data',
    this.semanticsKey,
  });

  final String title;
  final String subtitle;
  final CalendarTimelineSeries series;
  final Color color;
  final String unit;
  final String seriesLabel;
  final bool integer;
  final String missingSlotLabel;
  final Key? semanticsKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _ChartCard(
      title: title,
      subtitle: subtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              _ChartLegendItem(color: color, label: '$seriesLabel · $unit'),
              _ChartLegendItem(
                color: theme.colorScheme.outlineVariant,
                label: 'No recorded data',
                line: true,
                dashed: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          ProgressTimelineChart(
            semanticsKey: semanticsKey,
            series: series,
            color: color,
            unit: unit,
            seriesLabel: seriesLabel,
            integer: integer,
            missingSlotLabel: missingSlotLabel,
          ),
        ],
      ),
    );
  }
}

const _rangeLabels = {
  ProgressAnalyticsRange.sevenDays: '7 days',
  ProgressAnalyticsRange.thirtyDays: '30 days',
};

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.summary});
  final WorkoutAnalyticsSummary summary;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = AppSpacing.sm;
      final textScale = MediaQuery.textScalerOf(context)
          .scale(1)
          .clamp(1.0, 2.0);
      final effectiveMin = 132.0 * (textScale >= 1.4 ? 1.45 : 1.0);
      final minTwoColWidth = effectiveMin * 2 + gap;
      final columns = (constraints.maxWidth >= 600 && textScale <= 1.25)
          ? 3
          : (constraints.maxWidth >= minTwoColWidth ? 2 : 1);
      final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
      final items = <(String, String, bool)>[
        ('Completed workouts', '${summary.completedWorkouts}', false),
        (
          'Recorded duration',
          summary.durationRecords == 0
              ? 'Not recorded'
              : _durationTotal(summary.duration),
          summary.durationRecords == 0,
        ),
        (
          'Average recorded duration',
          summary.averageDuration == null
              ? 'Unavailable'
              : _durationTotal(summary.averageDuration!),
          summary.averageDuration == null,
        ),
        ('Active workout days', '${summary.activeWorkoutDays}', false),
        (
          'Sessions with duration',
          '${summary.durationRecords} of ${summary.completedWorkouts}',
          false,
        ),
        ('Completed sets', '${summary.completedSets}', false),
        ('Completed reps', '${summary.repetitions}', false),
        (
          'Weighted volume',
          '${summary.weightedVolumeKgReps.toStringAsFixed(0)} kg × reps',
          false,
        ),
        (
          'Average per week',
          summary.averageWorkoutsPerWeek?.toStringAsFixed(1) ?? 'Partial',
          summary.averageWorkoutsPerWeek == null,
        ),
      ];
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final mutedStyle = theme.textTheme.bodySmall?.copyWith(
        color: colors.onSurfaceVariant,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final item in items)
                SizedBox(
                  width: width,
                  child: AppCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.$1,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          item.$2,
                          style: item.$3
                              ? theme.textTheme.titleMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                )
                              : AppTypography.metricMedium(theme.brightness),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Duration metrics count active-timer and manual entries only.',
            key: const Key('analytics_duration_semantics_note'),
            style: mutedStyle,
          ),
          _DurationSourcesDisclosure(summary: summary),
          if (summary.nonMassCompletedSets > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Counts ${summary.massCompletedSets} '
              '${summary.massCompletedSets == 1 ? 'weighted set' : 'weighted sets'}; '
              '${summary.nonMassCompletedSets} bodyweight, plate, or resistance '
              '${summary.nonMassCompletedSets == 1 ? 'set' : 'sets'} excluded.',
              key: const Key('analytics_volume_semantics_note'),
              style: mutedStyle,
            ),
          ],
        ],
      );
    },
  );
}

class _DurationSourcesDisclosure extends StatefulWidget {
  const _DurationSourcesDisclosure({required this.summary});

  final WorkoutAnalyticsSummary summary;

  @override
  State<_DurationSourcesDisclosure> createState() =>
      _DurationSourcesDisclosureState();
}

class _DurationSourcesDisclosureState
    extends State<_DurationSourcesDisclosure> {
  var _expanded = false;

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final provenanceParts = <String>[
      if (summary.activeTimerDurationRecords > 0)
        '${summary.activeTimerDurationRecords} active timer (${_durationTotal(summary.activeTimerDuration)})',
      if (summary.userEnteredDurationRecords > 0)
        '${summary.userEnteredDurationRecords} user-entered (${_durationTotal(summary.userEnteredDuration)})',
      if (summary.estimatedDurationRecords > 0)
        '${summary.estimatedDurationRecords} estimated (${_durationTotal(summary.estimatedDuration)})',
      if (summary.legacyUnspecifiedDurationRecords > 0)
        '${summary.legacyUnspecifiedDurationRecords} legacy unspecified (${_durationTotal(summary.legacyUnspecifiedDuration)})',
      if (summary.unrecordedDurationRecords > 0)
        '${summary.unrecordedDurationRecords} not recorded',
    ];
    if (provenanceParts.isEmpty) return const SizedBox.shrink();

    final excludedParts = <String>[
      if (summary.estimatedDurationRecords > 0)
        '${summary.estimatedDurationRecords} estimated',
      if (summary.legacyUnspecifiedDurationRecords > 0)
        '${summary.legacyUnspecifiedDurationRecords} legacy unspecified',
    ];

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _expanded,
          child: InkWell(
            key: const Key('analytics_duration_sources_toggle'),
            borderRadius: BorderRadius.circular(AppRadii.compact),
            onTap: () => setState(() => _expanded = !_expanded),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSizes.minimumTapTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Duration sources',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colors.onSurface,
                            ),
                          ),
                          if (excludedParts.isNotEmpty && !_expanded) ...[
                            const SizedBox(height: AppSpacing.xs / 2),
                            Text(
                              'Excluded: ${excludedParts.join(' · ')}',
                              key: const Key(
                                'analytics_duration_excluded_summary',
                              ),
                              style: mutedStyle,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    ExcludeSemantics(
                      child: Icon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                        size: AppIconSizes.standard,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              0,
              AppSpacing.xs,
              AppSpacing.xs,
            ),
            child: Text(
              '${provenanceParts.join(' · ')}.',
              key: const Key('analytics_duration_breakdown'),
              style: mutedStyle,
            ),
          ),
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });
  final String title, subtitle;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs / 2),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            child,
          ],
        ),
      ),
    );
  }
}

class _TrendChart extends StatelessWidget {
  const _TrendChart({
    required this.points,
    required this.color,
    required this.unit,
    required this.seriesLabel,
  });
  final List<WorkoutMetricPoint> points;
  final Color color;
  final String unit;
  final String seriesLabel;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (points.isEmpty) {
      return SizedBox(
        height: 80,
        child: Center(
          child: Text(
            'No data for this range.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    final surfaces = theme.extension<AppSurfaceColors>();
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final axisInset = (44 * textScale).clamp(44.0, 92.0).toDouble();
    final crossesYear =
        points.first.date.toLocal().year != points.last.date.toLocal().year;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            _ChartLegendItem(color: color, label: '$seriesLabel · $unit'),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          container: true,
          explicitChildNodes: true,
          label:
              '$seriesLabel trend in $unit with ${points.length} recorded ${points.length == 1 ? 'point' : 'points'}. Individual dates and values follow.',
          child: SizedBox(
            height: 210 + ((textScale - 1).clamp(0.0, 1.0) * 32),
            width: double.infinity,
            child: CustomPaint(
              painter: _TrendPainter(
                points,
                color,
                colors.onSurfaceVariant,
                colors.outlineVariant,
                colors.outline.withValues(alpha: 0.7),
                surfaces?.base ?? colors.surface,
                false,
                textScale,
                axisInset,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final point in points)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Semantics(
                    container: true,
                    label:
                        '${MaterialLocalizations.of(context).formatFullDate(point.date.toLocal())}, ${point.value.toStringAsFixed(1)} $unit',
                    child: ExcludeSemantics(
                      child: Tooltip(
                        message:
                            '${MaterialLocalizations.of(context).formatFullDate(point.date.toLocal())}: ${point.value.toStringAsFixed(1)} $unit',
                        child: Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '${point.date.toLocal().month}/${point.date.toLocal().day}${crossesYear ? '/${point.date.toLocal().year % 100}' : ''} · ${point.value.toStringAsFixed(1)} $unit',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(
    this.points,
    this.color,
    this.labelColor,
    this.gridColor,
    this.baselineColor,
    this.surfaceColor,
    this.integer,
    this.textScale,
    this.axisInset,
  );
  final List<WorkoutMetricPoint> points;
  final Color color;
  final Color labelColor;
  final Color gridColor;
  final Color baselineColor;
  final Color surfaceColor;
  final bool integer;
  final double textScale;
  final double axisInset;
  @override
  void paint(Canvas canvas, Size size) {
    final left = axisInset;
    const right = 8.0, top = 12.0;
    final scaledFontSize = (10 * textScale).clamp(10.0, 20.0).toDouble();
    final bottom = scaledFontSize + 18;
    final w = size.width - left - right, h = size.height - top - bottom;
    if (w <= 0 || h <= 0) return;
    final maxValue = points
        .map((p) => p.value)
        .fold<double>(0, (m, v) => v > m ? v : m);
    final scale = maxValue == 0 ? 1.0 : maxValue * 1.12;
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final baseline = Paint()
      ..color = baselineColor
      ..strokeWidth = 1.25;
    final textStyle = AppTypography.chartLabel(
      color: labelColor,
      fontSize: scaledFontSize,
    ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    for (var i = 0; i <= 3; i++) {
      final y = top + h * i / 3;
      canvas.drawLine(
        Offset(left, y),
        Offset(left + w, y),
        i == 3 ? baseline : grid,
      );
      final value = scale * (1 - i / 3);
      final tp = TextPainter(
        text: TextSpan(
          text: integer ? value.round().toString() : value.toStringAsFixed(0),
          style: textStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: left - 4);
      tp.paint(canvas, Offset(0, y - scaledFontSize / 2));
    }
    final haloPaint = Paint()..color = surfaceColor;
    final pointPaint = Paint()..color = color;
    if (points.length == 1) {
      final p = Offset(
        left + w / 2,
        top + h - (points.first.value / scale * h),
      );
      canvas.drawCircle(p, 6.5, haloPaint);
      canvas.drawCircle(p, 5, pointPaint);
    } else if (points.length > 1) {
      final firstDate = points.first.date;
      final lastDate = points.last.date;
      final span = lastDate.difference(firstDate).inMicroseconds;
      double xFor(WorkoutMetricPoint point) => span == 0
          ? left + w / 2
          : left + w * point.date.difference(firstDate).inMicroseconds / span;
      final path = Path();
      for (var i = 0; i < points.length; i++) {
        final x = xFor(points[i]);
        final y = top + h - (points[i].value / scale * h);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      for (
        var i = 0;
        i < points.length;
        i += ((points.length / 20).ceil().clamp(1, 100))
      ) {
        final x = xFor(points[i]);
        final y = top + h - (points[i].value / scale * h);
        canvas.drawCircle(Offset(x, y), 4.5, haloPaint);
        canvas.drawCircle(Offset(x, y), 3.2, pointPaint);
      }
    }
    for (final i in {0, points.length - 1}) {
      final text = points[i].date.toLocal();
      final hasYearChange =
          points.first.date.toLocal().year != points.last.date.toLocal().year;
      final label = hasYearChange
          ? '${text.month}/${text.day}/${text.year % 100}'
          : '${text.month}/${text.day}';
      final tp = TextPainter(
        text: TextSpan(text: label, style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset((i == 0 ? left : left + w - tp.width), top + h + 8),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.points != points ||
      old.color != color ||
      old.labelColor != labelColor ||
      old.gridColor != gridColor ||
      old.baselineColor != baselineColor ||
      old.surfaceColor != surfaceColor ||
      old.textScale != textScale ||
      old.axisInset != axisInset;
}

class _CategoryChart extends StatelessWidget {
  const _CategoryChart({required this.values, required this.repository});
  final Map<String, int> values;
  final ExerciseRepository? repository;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (values.isEmpty) {
      return SizedBox(
        height: 60,
        child: Center(
          child: Text(
            'No categorized exercises in this range.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    final sorted = values.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final max = sorted.first.value;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final stackRow = constraints.maxWidth < 300 || textScale >= 1.5;
        return Column(
          children: [
            for (final e in sorted)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Builder(
                  builder: (context) {
                    final categoryName =
                        repository?.categories
                            .where((c) => c.id == e.key)
                            .firstOrNull
                            ?.displayName ??
                        e.key;
                    final bar = Semantics(
                      label: '$categoryName: ${e.value} exercise entries',
                      child: ExcludeSemantics(
                        child: LinearProgressIndicator(
                          value: e.value / max,
                          minHeight: AppSpacing.sm + 2,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                        ),
                      ),
                    );
                    if (stackRow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  categoryName,
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Text(
                                '${e.value}',
                                style: AppTypography.metricSmall(
                                  theme.brightness,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          bar,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        SizedBox(
                          width: 108,
                          child: Text(
                            categoryName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: bar),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          '${e.value}',
                          style: AppTypography.metricSmall(theme.brightness),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _RecordPill extends StatelessWidget {
  const _RecordPill({
    required this.title,
    required this.record,
    required this.suffix,
    this.integer = false,
  });
  final String title, suffix;
  final WorkoutRecordValue? record;
  final bool integer;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Chip(
          label: Text(
            '$title: ${record == null ? 'Not set' : '${integer ? record!.value.toInt() : record!.value.toStringAsFixed(1)} $suffix'}',
            style: theme.textTheme.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          avatar: ExcludeSemantics(
            child: Icon(
              Icons.emoji_events_outlined,
              size: AppIconSizes.small,
              color: record == null ? colors.onSurfaceVariant : colors.primary,
            ),
          ),
        ),
        if (record != null)
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.sm),
            child: Text(
              '${_date(record!.date)} · ${record!.workoutName}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
      ],
    );
  }
}

class _AnalyticsEmpty extends StatelessWidget {
  const _AnalyticsEmpty();
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        children: [
          ExcludeSemantics(
            child: Icon(
              Icons.insights_outlined,
              size: AppIconSizes.emptyState,
              color: colors.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'No completed workouts in this range',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Complete a workout to start building your progress history.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _AnalyticsError extends StatelessWidget {
  const _AnalyticsError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.cloud_off_outlined,
                      size: AppIconSizes.standard,
                      color: colors.onErrorContainer,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          TextButton.icon(
            key: const Key('retry_workout_analytics'),
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppSizes.minimumTapTarget,
                AppSizes.minimumTapTarget,
              ),
            ),
            onPressed: onRetry,
            icon: const ExcludeSemantics(
              child: Icon(Icons.refresh, size: AppIconSizes.standard),
            ),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

String _identity(Exercise exercise) =>
    '${exercise.source == ExerciseSource.custom ? 'custom' : 'built_in'}:${exercise.id}:${exercise.ownerUserId ?? ''}';
int _compareHydration(HydrationEntry left, HydrationEntry right) {
  final byDate = left.consumedDate.compareTo(right.consumedDate);
  return byDate == 0 ? left.id.compareTo(right.id) : byDate;
}

int _compareHydrationCursor(
  HydrationEntry entry,
  DateTime cursorDate,
  String cursorId,
) {
  final byDate = entry.consumedDate.compareTo(cursorDate);
  return byDate == 0 ? entry.id.compareTo(cursorId) : byDate;
}

String _failure(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated =>
    'Sign in again to view workout analytics.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'Workout analytics are not available to this account.',
  WorkoutFailureKind.notFound => 'Some workout data is no longer available.',
  WorkoutFailureKind.invalidData =>
    'Some saved workout data could not be read.',
  WorkoutFailureKind.conflict =>
    'Workout data changed while loading. Refresh and retry.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected =>
    'Workout analytics are temporarily unavailable. Please retry.',
};
String _date(DateTime d) =>
    '${d.toLocal().year}-${d.toLocal().month.toString().padLeft(2, '0')}-${d.toLocal().day.toString().padLeft(2, '0')}';
String _duration(WorkoutSession session) =>
    formatWorkoutSessionDuration(session);

String _durationTotal(Duration d) =>
    '${d.inHours}h ${d.inMinutes.remainder(60)}m';

int _compareMealHistory(MealEntry left, MealEntry right) {
  final byDate = left.calendarDate.compareTo(right.calendarDate);
  if (byDate != 0) return byDate;
  final byCreation = left.createdAt.compareTo(right.createdAt);
  return byCreation == 0 ? left.id.compareTo(right.id) : byCreation;
}

String _mealFailure(MealRepositoryFailureKind kind) => switch (kind) {
  MealRepositoryFailureKind.unauthenticated =>
    'Sign in to view nutrition trends.',
  MealRepositoryFailureKind.permissionDenied ||
  MealRepositoryFailureKind.ownershipMismatch =>
    'Nutrition history is unavailable for this account.',
  MealRepositoryFailureKind.invalidData =>
    'Some nutrition history could not be verified.',
  MealRepositoryFailureKind.notFound ||
  MealRepositoryFailureKind.conflict ||
  MealRepositoryFailureKind.unavailable ||
  MealRepositoryFailureKind.unexpected =>
    'Nutrition history is unavailable. Check your connection and retry.',
};

double _progressHorizontalPadding(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 400 ? AppSpacing.md : AppSpacing.lg;

Widget _constrainProgressWidth(Widget child) => Center(
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: AppSizes.pageContentWide),
    child: SizedBox(width: double.infinity, child: child),
  ),
);

extension _NullableDateReduce on Iterable<DateTime> {
  DateTime? reduceOrNull(DateTime Function(DateTime, DateTime) combine) {
    final it = iterator;
    if (!it.moveNext()) return null;
    var value = it.current;
    while (it.moveNext()) {
      value = combine(value, it.current);
    }
    return value;
  }
}
