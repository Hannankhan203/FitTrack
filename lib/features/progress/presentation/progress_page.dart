import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_entrance.dart';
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
import '../../steps/domain/step_metrics_estimator.dart';
import '../../steps/presentation/daily_steps_history_page.dart';
import '../../steps/presentation/step_goal_form_page.dart';
import '../../steps/presentation/daily_steps_repository_scope.dart';
import '../../steps/presentation/step_formatters.dart';
import '../../hydration/domain/hydration_analytics.dart';
import '../../hydration/domain/hydration_entry.dart';
import '../../hydration/domain/hydration_goal.dart';
import '../../hydration/domain/hydration_repository.dart';
import '../../hydration/presentation/hydration_goal_form_page.dart';
import '../../hydration/presentation/hydration_repository_scope.dart';
import '../../profile/domain/fitness_profile.dart';
import '../../profile/domain/fitness_targets.dart';
import '../../profile/domain/personal_profile.dart';
import '../../profile/domain/profile_data_repositories.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/domain/profile_values.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../../weight/domain/weight_history_analytics.dart';
import '../../weight/domain/weight_goal.dart';
import '../../weight/domain/weight_repository.dart';
import '../../weight/domain/weight_record.dart';
import '../../weight/domain/weight_values.dart';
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
import '../../cardio/presentation/cardio_repository_scope.dart';
import '../../workouts/domain/exercise_repository.dart';
import '../../workouts/domain/workout_analytics.dart';
import '../../workouts/domain/workout_repositories.dart';
import '../../workouts/presentation/exercise_repository_scope.dart';
import '../../workouts/presentation/workout_repository_scope.dart';
import '../../workouts/presentation/workout_history_page.dart';
import '../../progress_photos/presentation/progress_photo_repository_scope.dart';
import '../../progress_photos/presentation/progress_photo_section.dart';
import '../../progress_photos/presentation/progress_photo_detail_page.dart';
import '../../progress_photos/presentation/progress_photo_url_cache.dart';
import '../../progress_photos/domain/progress_photo_repository.dart';
import '../../settings/domain/tracking_schedule_preference.dart';
import '../../settings/presentation/tracking_preferences_controller.dart';
import '../../settings/presentation/tracking_preferences_controller_scope.dart';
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
    this.onOpenTrackingPreferences,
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
  final VoidCallback? onOpenTrackingPreferences;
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
  static const double _navigationTopHideThreshold =
      AppSpacing.xxl + AppSpacing.lg;
  static const double _navigationScrollDeltaThreshold = AppSpacing.lg;

  _ProgressSectionId _activeSectionId = _ProgressSectionId.weekly;
  bool _navigationScrolledUnder = false;
  bool _navigationVisible = false;
  bool _navigationMenuOpen = false;
  bool _programmaticScrollInProgress = false;
  int _programmaticScrollGeneration = 0;
  bool _activeSectionUpdateScheduled = false;
  double _lastTrackedScrollPixels = 0;
  double _accumulatedScrollDelta = 0;
  AuthSessionController? _sessionController;
  WorkoutAnalyticsRepository? _repository;
  ExerciseRepository? _exercises;
  CardioActivityRepository? _cardioRepository;
  DailyStepsRepository? _stepsRepository;
  ProgressAnalyticsRange _range = ProgressAnalyticsRange.thirtyDays;
  WorkoutAnalyticsSummary? _summary;
  String? _error;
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
  TrackingPreferencesController? _trackingPreferencesController;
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
  WeightRepositories? _weightRepositories;
  ProfileDataRepositories? _profileRepositories;
  WeightHistoryAnalytics? _weightAnalytics;
  WeightGoal? _weightGoal;
  WeightUnit _weightUnit = WeightUnit.kg;
  double? _latestWeightKg;
  DateTime? _latestWeightMeasuredOn;
  bool _weightLoading = true;
  bool _weightGoalUnavailable = false;
  bool _latestWeightUnavailable = false;
  String? _weightError;
  String? _weightOwner;
  int _weightRequest = 0;
  MeasurementSystem _stepMetricsUnit = MeasurementSystem.metric;
  double? _stepMetricsHeightCm;
  double? _stepMetricsFitnessWeightKg;
  double? _stepMetricsLatestWeightKg;
  bool _stepMetricsWeightBlocked = false;
  String? _stepMetricsOwner;
  int _stepMetricsRequest = 0;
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
  String? _workoutOwner;
  String? _cardioOwner;
  String? _lastSessionOwner;
  String? _lastActivityOwner;
  final StreamController<String?> _activityOwnerController =
      StreamController<String?>.broadcast();
  HomeDashboardRepository? _weeklySource;
  bool _weeklySourceWasWidgetOverride = false;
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
      _range.calendarBounds(now: now, earliestDate: earliestStepsCalendarDate);

  GoalCompletionRange get _derivedGoalCompletionRange => switch (_range) {
    ProgressAnalyticsRange.sevenDays => GoalCompletionRange.sevenDays,
    ProgressAnalyticsRange.thirtyDays => GoalCompletionRange.thirtyDays,
    ProgressAnalyticsRange.ninetyDays ||
    ProgressAnalyticsRange.allHistory => GoalCompletionRange.thirtyDays,
  };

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
    final nextSessionOwner = _sessionController == null
        ? null
        : (status == AuthSessionStatus.authenticated
              ? _sessionController!.userId
              : null);
    final sessionOwnerChanged =
        _sessionController != null &&
        !_ownerMatches(_lastSessionOwner, nextSessionOwner);
    _lastSessionOwner = nextSessionOwner;

    final nextActivityOwner = _currentActivityOwner();
    final activityOwnerChanged = !_ownerMatches(
      _lastActivityOwner,
      nextActivityOwner,
    );
    if (activityOwnerChanged) {
      _lastActivityOwner = nextActivityOwner;
      if (!_activityOwnerController.isClosed) {
        _activityOwnerController.add(nextActivityOwner);
      }
    }

    _activityPhotoUrls?.clear();
    if (status == AuthSessionStatus.authenticated &&
        !reloadAuthenticated &&
        !sessionOwnerChanged) {
      setState(() {
        _stepsUnauthenticated = false;
        _hydrationUnauthenticated = false;
        _nutritionUnauthenticated = false;
      });
      unawaited(_refreshAll(refreshActivity: !activityOwnerChanged));
      return;
    }
    _workoutRequest++;
    _cardioRequest++;
    _stepsRequest++;
    _hydrationRequest++;
    _weightRequest++;
    _stepMetricsRequest++;
    _nutritionRequest++;
    _weeklyRequest++;
    setState(() {
      _summary = null;
      _error = null;
      _loading = false;
      _workoutOwner = null;
      _cardioSummary = null;
      _cardioTrends = null;
      _cardioHistoryPartial = false;
      _cardioError = null;
      _cardioLoading = false;
      _cardioOwner = null;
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
      _weightUnit = WeightUnit.kg;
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
      _stepMetricsUnit = MeasurementSystem.metric;
      _stepMetricsHeightCm = null;
      _stepMetricsFitnessWeightKg = null;
      _stepMetricsLatestWeightKg = null;
      _stepMetricsWeightBlocked = false;
      _stepMetricsOwner = null;
      _nutritionAnalytics = null;
      _nutritionGoals = null;
      _nutritionError = null;
      _nutritionOwner = null;
      _nutritionPartial = false;
      _nutritionGoalsUnavailable = unavailableAfterReset;
      _nutritionUnauthenticated = signedOut;
      _nutritionLoading = false;
      _weeklyAnalytics = null;
      _weeklyCache.clear();
      _weeklyError = null;
      _weeklyLoading = false;
      _weeklyOwner = null;
      if (status != AuthSessionStatus.authenticated) {
        if (!activityOwnerChanged) {
          _activityRefreshVersion++;
        }
        _photoRefreshVersion++;
      } else if (sessionOwnerChanged) {
        _photoRefreshVersion++;
      }
    });
    if (status == AuthSessionStatus.authenticated) {
      unawaited(_refreshAll(refreshActivity: !activityOwnerChanged));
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
      _syncDependencies(context, reloadChanged: false);
      unawaited(_refreshAll());
      return;
    }
    _syncDependencies(context, reloadChanged: true);
    if (oldWidget.clock != widget.clock) {
      _refreshIfCalendarDateRolledOver();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncDependencies(context, reloadChanged: true);
  }

  void _syncDependencies(BuildContext context, {required bool reloadChanged}) {
    final isInitial = !_started;
    _started = true;

    final nextSessionController = AuthRepositoryScope.maybeControllerOf(
      context,
    );
    final sessionControllerChanged = !identical(
      nextSessionController,
      _sessionController,
    );
    if (sessionControllerChanged) {
      _sessionController?.removeListener(_handleSessionStatusChanged);
      _sessionController = nextSessionController;
      nextSessionController?.addListener(_handleSessionStatusChanged);
    }

    final nextPreferencesController =
        TrackingPreferencesControllerScope.maybeOf(context);
    if (!identical(nextPreferencesController, _trackingPreferencesController)) {
      _trackingPreferencesController?.removeListener(
        _handleTrackingPreferencesChanged,
      );
      _trackingPreferencesController = nextPreferencesController;
      nextPreferencesController?.addListener(_handleTrackingPreferencesChanged);
    }

    final workoutScope = WorkoutRepositoryScope.maybeOf(context);
    final nextRepository = widget.repository ?? workoutScope?.analytics;
    final nextWorkoutRepositories = workoutScope;
    final nextExercises =
        widget.exercises ?? ExerciseRepositoryScope.maybeOf(context);
    final nextCardioRepository =
        widget.cardioRepository ?? CardioRepositoryScope.maybeOf(context);
    final nextStepsRepository =
        widget.stepsRepository ?? DailyStepsRepositoryScope.maybeOf(context);
    final nextHydrationRepository =
        widget.hydrationRepository ??
        HydrationRepositoryScope.entriesOf(context);
    final nextHydrationGoalRepository =
        widget.hydrationGoalRepository ??
        HydrationRepositoryScope.goalsOf(context);
    final nextWeightRepositories =
        widget.weightRepositories ?? WeightRepositoryScope.maybeOf(context);
    final nextProfileRepositories = ProfileRepositoryScope.maybeOf(context);
    final nextFoodRepository = FoodRepositoryScope.maybeOf(context);
    final nextMealRepository =
        widget.mealRepository ?? FoodRepositoryScope.mealOf(context);
    final nextNutritionGoalsRepository =
        widget.nutritionGoalsRepository ?? FoodRepositoryScope.goalsOf(context);
    final nextWeeklyFromWidget = widget.weeklyRepository != null;
    final nextWeeklySource =
        widget.weeklyRepository ??
        HomeDashboardRepositoryScope.maybeOf(context);
    final nextPhotoRepositories = ProgressPhotoRepositoryScope.maybeOf(context);

    final workoutChanged = !identical(nextRepository, _repository);
    final workoutReposChanged = !identical(
      nextWorkoutRepositories,
      _workoutRepositories,
    );
    final cardioChanged = !identical(nextCardioRepository, _cardioRepository);
    final stepsChanged = !identical(nextStepsRepository, _stepsRepository);
    final hydrationEntriesChanged = !identical(
      nextHydrationRepository,
      _hydrationRepository,
    );
    final hydrationGoalsChanged = !identical(
      nextHydrationGoalRepository,
      _hydrationGoalRepository,
    );
    final hydrationChanged = hydrationEntriesChanged || hydrationGoalsChanged;
    final weightChanged = !identical(
      nextWeightRepositories,
      _weightRepositories,
    );
    final profileChanged = !identical(
      nextProfileRepositories,
      _profileRepositories,
    );
    final weightSliceChanged = weightChanged || profileChanged;
    final mealChanged = !identical(nextMealRepository, _mealRepository);
    final nutritionGoalsChanged = !identical(
      nextNutritionGoalsRepository,
      _nutritionGoalsRepository,
    );
    final nutritionChanged = mealChanged || nutritionGoalsChanged;
    final weeklyChanged =
        !identical(nextWeeklySource, _weeklySource) ||
        nextWeeklyFromWidget != _weeklySourceWasWidgetOverride;
    final photosChanged = !identical(nextPhotoRepositories, _photoRepositories);

    final activityBackingChanged =
        _activityHistoryRepository == null ||
        workoutReposChanged ||
        cardioChanged ||
        stepsChanged ||
        hydrationEntriesChanged ||
        mealChanged ||
        weightChanged ||
        photosChanged;

    _repository = nextRepository;
    _workoutRepositories = nextWorkoutRepositories;
    _exercises = nextExercises;
    _cardioRepository = nextCardioRepository;
    _stepsRepository = nextStepsRepository;
    _hydrationRepository = nextHydrationRepository;
    _hydrationGoalRepository = nextHydrationGoalRepository;
    _weightRepositories = nextWeightRepositories;
    _profileRepositories = nextProfileRepositories;
    _foodRepository = nextFoodRepository;
    _mealRepository = nextMealRepository;
    _nutritionGoalsRepository = nextNutritionGoalsRepository;

    if (weeklyChanged) {
      unawaited(_weeklyOwnerSubscription?.cancel());
      _weeklyOwnerSubscription = null;
      if (_ownsWeeklyRepository) {
        _weeklyRepository?.dispose();
        _ownsWeeklyRepository = false;
      }
      _weeklySource = nextWeeklySource;
      _weeklySourceWasWidgetOverride = nextWeeklyFromWidget;
      if (nextWeeklyFromWidget) {
        _weeklyRepository = nextWeeklySource;
      } else if (nextWeeklySource != null) {
        // Progress and Home may load their weekly summaries simultaneously.
        // Give this page its own request generation while reusing the same
        // owner-scoped feature repositories and aggregation implementation.
        _weeklyRepository = HomeDashboardRepository(
          currentUserId: nextWeeklySource.currentUserId,
          workouts: nextWeeklySource.workouts,
          cardio: nextWeeklySource.cardio,
          meals: nextWeeklySource.meals,
          nutritionGoals: nextWeeklySource.nutritionGoals,
          hydrationEntries: nextWeeklySource.hydrationEntries,
          hydrationGoals: nextWeeklySource.hydrationGoals,
          steps: nextWeeklySource.steps,
          weight: nextWeeklySource.weight,
          fitnessTargets: nextWeeklySource.fitnessTargets,
          authenticatedUserChanges: nextWeeklySource.authenticatedUserChanges,
        );
        _ownsWeeklyRepository = true;
      } else {
        _weeklyRepository = null;
      }
      _weeklyOwnerSubscription = _weeklyRepository?.authenticatedUserChanges
          ?.listen(_handleWeeklyOwnerChanged);
    }

    _syncPhotoRepositories(
      nextPhotoRepositories,
      rebuildActivityHistory: activityBackingChanged,
      notify: !isInitial,
    );

    if (isInitial) {
      _lastSessionOwner = nextSessionController == null
          ? null
          : (nextSessionController.status == AuthSessionStatus.authenticated
                ? nextSessionController.userId
                : null);
      _lastActivityOwner = _currentActivityOwner();
      final snapshotNow = _resolveSnapshotNowForCycle(captureFresh: true);
      _load(snapshotNow: snapshotNow);
      _loadCardio(snapshotNow: snapshotNow);
      _loadSteps(snapshotNow: snapshotNow);
      _loadHydration(snapshotNow: snapshotNow);
      _loadWeight(snapshotNow: snapshotNow);
      unawaited(
        _loadStepMetricsProfile(
          loadFitnessProfile: _weightRepositories == null,
        ),
      );
      _loadNutrition(snapshotNow: snapshotNow);
      _loadWeeklyProgress();
      return;
    }

    final nextSessionOwner = nextSessionController == null
        ? null
        : (nextSessionController.status == AuthSessionStatus.authenticated
              ? nextSessionController.userId
              : null);
    if (sessionControllerChanged &&
        (!_ownerMatches(_lastSessionOwner, nextSessionOwner) ||
            nextSessionController?.status ==
                AuthSessionStatus.unauthenticated)) {
      _handleSessionStatusChanged(
        reloadAuthenticated:
            nextSessionController?.status == AuthSessionStatus.authenticated,
      );
      return;
    }
    _lastSessionOwner = nextSessionOwner;

    final nextActivityOwner = _currentActivityOwner();
    if (!_ownerMatches(_lastActivityOwner, nextActivityOwner)) {
      _lastActivityOwner = nextActivityOwner;
      if (!_activityOwnerController.isClosed) {
        _activityOwnerController.add(nextActivityOwner);
      }
    }

    if (workoutChanged) {
      _workoutRequest++;
      _summary = null;
      _error = null;
      _workoutOwner = null;
      if (reloadChanged) {
        _load(snapshotNow: _snapshotNow);
      }
    }
    if (cardioChanged) {
      _cardioRequest++;
      _cardioSummary = null;
      _cardioTrends = null;
      _cardioHistoryPartial = false;
      _cardioError = null;
      _cardioOwner = null;
      if (reloadChanged) {
        _loadCardio(snapshotNow: _snapshotNow);
      }
    }
    if (stepsChanged) {
      _stepsRequest++;
      _stepsSummary = null;
      _stepsRecords = const [];
      _stepsGoal = null;
      _stepsPartial = false;
      _stepsGoalUnavailable = false;
      _stepsError = null;
      if (reloadChanged) {
        _loadSteps(snapshotNow: _snapshotNow);
      }
    }
    if (hydrationChanged) {
      _hydrationRequest++;
      _hydrationSummary = null;
      _hydrationGoal = null;
      _hydrationGoalUnavailable = false;
      _hydrationPartial = false;
      _hydrationError = null;
      _hydrationOwner = null;
      if (reloadChanged) {
        _loadHydration(snapshotNow: _snapshotNow);
      }
    }
    if (weightSliceChanged) {
      _weightRequest++;
      _weightAnalytics = null;
      _weightGoal = null;
      _weightUnit = WeightUnit.kg;
      _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
        goal: null,
        records: const [],
      );
      _weightGoalHistoryUnavailable = false;
      _latestWeightKg = null;
      _latestWeightMeasuredOn = null;
      _weightGoalUnavailable = false;
      _latestWeightUnavailable = false;
      _weightError = null;
      _weightOwner = null;
      _stepMetricsRequest++;
      _stepMetricsUnit = MeasurementSystem.metric;
      _stepMetricsHeightCm = null;
      _stepMetricsFitnessWeightKg = null;
      _stepMetricsLatestWeightKg = null;
      _stepMetricsWeightBlocked = false;
      _stepMetricsOwner = null;
      if (reloadChanged) {
        _loadWeight(snapshotNow: _snapshotNow);
        unawaited(
          _loadStepMetricsProfile(
            loadFitnessProfile: _weightRepositories == null,
          ),
        );
      }
    }
    if (nutritionChanged) {
      _nutritionRequest++;
      _nutritionAnalytics = null;
      _nutritionGoals = null;
      _nutritionError = null;
      _nutritionOwner = null;
      _nutritionPartial = false;
      _nutritionGoalsUnavailable = false;
      if (reloadChanged) {
        _loadNutrition(snapshotNow: _snapshotNow);
      }
    }
    if (weeklyChanged) {
      _weeklyRequest++;
      _weeklyCache.clear();
      _weeklyAnalytics = null;
      _weeklyError = null;
      _weeklyOwner = null;
      if (reloadChanged) {
        unawaited(_loadWeeklyProgress());
      }
    }
  }

  void _syncPhotoRepositories(
    ProgressPhotoRepositories? next, {
    required bool rebuildActivityHistory,
    required bool notify,
  }) {
    final changed = !identical(next, _photoRepositories);
    if (!changed &&
        !rebuildActivityHistory &&
        _activityHistoryRepository != null) {
      return;
    }
    if (changed) {
      unawaited(_photoOwnerSubscription?.cancel());
      _photoOwnerSubscription = null;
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
    if (rebuildActivityHistory || _activityHistoryRepository == null) {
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
    }
    if (notify && changed && mounted) {
      _photoRefreshVersion++;
    }
  }

  void _handlePhotoOwnerChanged(String? owner) {
    _activityPhotoUrls?.clear();
    if (!mounted) return;
    setState(() {
      if (_sessionController == null) {
        _activityRefreshVersion++;
      }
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
    _trackingPreferencesController?.removeListener(
      _handleTrackingPreferencesChanged,
    );
    unawaited(_weeklyOwnerSubscription?.cancel());
    unawaited(_photoOwnerSubscription?.cancel());
    unawaited(_activityOwnerController.close());
    _activityPhotoUrls?.clear();
    _activityPhotoUrls = null;
    _workoutRequest++;
    _cardioRequest++;
    _stepsRequest++;
    _hydrationRequest++;
    _weightRequest++;
    _stepMetricsRequest++;
    _nutritionRequest++;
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
    final startOwner = _currentActivityOwner();
    try {
      await _loadSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _workoutRequest != expectedRequest) return;
      if (_isSessionSignedOut ||
          !_ownerMatches(_currentActivityOwner(), startOwner)) {
        _clearWorkoutForOwnerChange();
        return;
      }
      setState(() {
        _loading = false;
        _summary = null;
        _error = 'Workout analytics are temporarily unavailable. Please retry.';
      });
    }
  }

  void _clearWorkoutForOwnerChange() {
    if (!mounted) return;
    final signedOut = _isSessionSignedOut;
    setState(() {
      _loading = false;
      _summary = null;
      _workoutOwner = _currentActivityOwner();
      _error = signedOut
          ? 'Sign in again to view workout analytics.'
          : 'Your account changed while workout analytics were loading.';
    });
  }

  Future<void> _loadSafely({required DateTime snapshotNow}) async {
    final request = ++_workoutRequest;
    if (_isSessionSignedOut) {
      setState(() {
        _loading = false;
        _summary = null;
        _workoutOwner = null;
        _error = 'Sign in again to view workout analytics.';
      });
      return;
    }
    final repository = _repository;
    if (repository == null) {
      setState(() {
        _loading = false;
        _summary = null;
        _workoutOwner = null;
        _error =
            'Workout analytics require an available signed-in workout service.';
      });
      return;
    }
    final owner = _currentActivityOwner();
    final ownerChanged = !_ownerMatches(_workoutOwner, owner);
    setState(() {
      if (ownerChanged) {
        _summary = null;
      }
      _workoutOwner = owner;
      _loading = true;
      _error = null;
    });
    final (from, through) = _bounds(snapshotNow);
    final result = await repository.analytics(from: from, through: through);
    if (!mounted || request != _workoutRequest) return;
    if (_isSessionSignedOut || !_ownerMatches(_currentActivityOwner(), owner)) {
      _clearWorkoutForOwnerChange();
      return;
    }
    if (result case WorkoutFailure<WorkoutAnalyticsData>(:final kind)) {
      setState(() {
        _loading = false;
        _summary = null;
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
      now: snapshotNow,
    );
    if (!mounted || request != _workoutRequest) return;
    if (_isSessionSignedOut || !_ownerMatches(_currentActivityOwner(), owner)) {
      _clearWorkoutForOwnerChange();
      return;
    }
    setState(() {
      _summary = summary;
      _loading = false;
      _error = null;
    });
  }

  Future<void> _loadCardio({DateTime? snapshotNow}) async {
    if (snapshotNow == null && _refreshIfCalendarDateRolledOver()) return;
    final effectiveNow = snapshotNow ?? _snapshotNow;
    final expectedRequest = _cardioRequest + 1;
    final startOwner = _currentActivityOwner();
    try {
      await _loadCardioSafely(snapshotNow: effectiveNow);
    } on Object {
      if (!mounted || _cardioRequest != expectedRequest) return;
      if (_isSessionSignedOut ||
          !_ownerMatches(_currentActivityOwner(), startOwner)) {
        _clearCardioForOwnerChange();
        return;
      }
      setState(() {
        _cardioLoading = false;
        _cardioError =
            'Cardio progress is temporarily unavailable. Please retry.';
        _cardioSummary = null;
        _cardioTrends = null;
        _cardioHistoryPartial = false;
      });
    }
  }

  void _clearCardioForOwnerChange() {
    if (!mounted) return;
    final signedOut = _isSessionSignedOut;
    setState(() {
      _cardioLoading = false;
      _cardioSummary = null;
      _cardioTrends = null;
      _cardioHistoryPartial = false;
      _cardioOwner = _currentActivityOwner();
      _cardioError = signedOut
          ? 'Sign in again to view cardio progress.'
          : 'Your account changed while cardio progress was loading.';
    });
  }

  Future<void> _loadCardioSafely({required DateTime snapshotNow}) async {
    final request = ++_cardioRequest;
    if (_isSessionSignedOut) {
      setState(() {
        _cardioLoading = false;
        _cardioSummary = null;
        _cardioTrends = null;
        _cardioHistoryPartial = false;
        _cardioOwner = null;
        _cardioError = 'Sign in again to view cardio progress.';
      });
      return;
    }
    final repository = _cardioRepository;
    if (repository == null) {
      setState(() {
        _cardioLoading = false;
        _cardioError = 'Cardio progress is unavailable. Check your signed-in connection and retry.';
        _cardioSummary = null;
        _cardioTrends = null;
        _cardioHistoryPartial = false;
        _cardioOwner = null;
      });
      return;
    }
    final owner = _currentActivityOwner();
    final ownerChanged = !_ownerMatches(_cardioOwner, owner);
    setState(() {
      if (ownerChanged) {
        _cardioSummary = null;
        _cardioTrends = null;
        _cardioHistoryPartial = false;
      }
      _cardioOwner = owner;
      _cardioLoading = true;
      _cardioError = null;
    });
    final (from, through) = _bounds(snapshotNow);
    final summaryResult = await repository.analytics(
      from: from,
      through: through,
    );
    if (!mounted || request != _cardioRequest) return;
    if (_isSessionSignedOut || !_ownerMatches(_currentActivityOwner(), owner)) {
      _clearCardioForOwnerChange();
      return;
    }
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
        if (!mounted || request != _cardioRequest) return;
        if (_isSessionSignedOut ||
            !_ownerMatches(_currentActivityOwner(), owner)) {
          _clearCardioForOwnerChange();
          return;
        }
        historyPartial = true;
        break;
      }
      if (!mounted || request != _cardioRequest) return;
      if (_isSessionSignedOut ||
          !_ownerMatches(_currentActivityOwner(), owner)) {
        _clearCardioForOwnerChange();
        return;
      }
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
    if (!mounted || request != _cardioRequest) return;
    if (_isSessionSignedOut || !_ownerMatches(_currentActivityOwner(), owner)) {
      _clearCardioForOwnerChange();
      return;
    }
    setState(() {
      _cardioSummary = (summaryResult as CardioSuccess<CardioAnalytics>).value;
      _cardioTrends = trends;
      _cardioHistoryPartial = historyPartial;
      _cardioLoading = false;
      _cardioError = null;
    });
  }

  Future<void> _refreshAll({bool refreshActivity = true}) async {
    final snapshotNow = _resolveSnapshotNowForCycle(captureFresh: true);
    if (refreshActivity && mounted) setState(() => _activityRefreshVersion++);
    _weeklyCache.clear();
    await Future.wait<void>([
      _load(snapshotNow: snapshotNow),
      _loadCardio(snapshotNow: snapshotNow),
      _loadSteps(snapshotNow: snapshotNow),
      _loadHydration(snapshotNow: snapshotNow),
      _loadWeight(snapshotNow: snapshotNow),
      _loadStepMetricsProfile(loadFitnessProfile: _weightRepositories == null),
      _loadNutrition(snapshotNow: snapshotNow),
      _loadWeeklyProgress(),
    ]);
  }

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

  void _handleTrackingPreferencesChanged() {
    if (!mounted) return;
    setState(() {});
  }

  TrackingScheduleCategory _scheduleCategoryFor(
    WeeklyConsistencyRowKind kind,
  ) => switch (kind) {
    WeeklyConsistencyRowKind.training => TrackingScheduleCategory.training,
    WeeklyConsistencyRowKind.nutrition => TrackingScheduleCategory.nutrition,
    WeeklyConsistencyRowKind.steps => TrackingScheduleCategory.steps,
    WeeklyConsistencyRowKind.hydration => TrackingScheduleCategory.hydration,
    WeeklyConsistencyRowKind.weight => TrackingScheduleCategory.weight,
  };

  WeeklyProgressAnalytics? _scheduleAwareWeeklyAnalytics() {
    final base = _weeklyAnalytics;
    if (base == null) return null;
    final preferences = _trackingPreferencesController;
    final canApplySchedules =
        preferences != null &&
        preferences.initialized &&
        !preferences.loading &&
        preferences.loadError == null &&
        _weeklyOwner != null &&
        _ownerMatches(preferences.activeOwnerId, _weeklyOwner);
    final history = canApplySchedules ? preferences.history : null;
    return WeeklyProgressAnalytics(
      current: base.current,
      previous: base.previous,
      comparisonDayCount: base.comparisonDayCount,
      today: stepsCalendarDate(_currentTime()),
      scheduleResolver: history == null
          ? null
          : (kind, date) =>
                history.resolveForDate(_scheduleCategoryFor(kind), date),
    );
  }

  void _handleWeeklyOwnerChanged(String? owner) {
    if (_ownerMatches(owner, _weeklyOwner) || !mounted) return;
    if (_sessionController == null) {
      _handleSessionStatusChanged(reloadAuthenticated: true);
      if (owner != null) {
        unawaited(_refreshAll());
      }
      return;
    }
    _weeklyRequest++;
    setState(() {
      _weeklyAnalytics = null;
      _weeklyCache.clear();
      _weeklyError = null;
      _weeklyLoading = false;
      _weeklyOwner = _weeklyRepository?.currentUserId();
    });
    if (!_isSessionSignedOut && _weeklyRepository != null) {
      unawaited(_loadWeeklyProgress());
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
      onFailure:
          ({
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
      onLoaded:
          ({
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
    })
    onFailure,
    required void Function({
      required NutritionRangeAnalytics analytics,
      required NutritionGoals? goals,
      required bool partial,
      required bool goalsUnavailable,
      required String? error,
    })
    onLoaded,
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
    onStartLoad(owner, !_ownerMatches(currentOwner, owner));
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
        _weightUnit = WeightUnit.kg;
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
        _weightUnit = WeightUnit.kg;
        _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
          goal: null,
          records: const [],
        );
        _weightGoalHistoryUnavailable = true;
        _latestWeightKg = null;
        _latestWeightMeasuredOn = null;
        _weightGoalUnavailable = false;
        _latestWeightUnavailable = false;
        _stepMetricsLatestWeightKg = null;
        _stepMetricsWeightBlocked = false;
        _weightLoading = false;
      });
      return;
    }
    if (_isSessionSignedOut) {
      setState(() {
        _weightAnalytics = null;
        _weightGoal = null;
        _weightUnit = WeightUnit.kg;
        _weightGoalTracking = WeightGoalTrackingAnalytics.calculate(
          goal: null,
          records: const [],
        );
        _weightGoalHistoryUnavailable = true;
        _latestWeightKg = null;
        _latestWeightMeasuredOn = null;
        _weightGoalUnavailable = true;
        _latestWeightUnavailable = false;
        _stepMetricsLatestWeightKg = null;
        _stepMetricsWeightBlocked = false;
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
        _weightUnit = WeightUnit.kg;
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
        _stepMetricsLatestWeightKg = null;
        _stepMetricsWeightBlocked = false;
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
        _weightUnit = WeightUnit.kg;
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
        _stepMetricsLatestWeightKg = null;
        _stepMetricsWeightBlocked = true;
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
        _weightUnit = WeightUnit.kg;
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
        _stepMetricsLatestWeightKg = null;
        _stepMetricsWeightBlocked = true;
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
        _weightUnit = WeightUnit.kg;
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
        _stepMetricsLatestWeightKg = null;
        _stepMetricsWeightBlocked = true;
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
          _weightUnit = WeightUnit.kg;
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
          _stepMetricsLatestWeightKg = null;
          _stepMetricsWeightBlocked = true;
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
    final (profileWeightKg, fitnessTargetsWeightKg, weightUnit) =
        await _readProfileBaselineWeights(owner);
    if (!mounted || request != _weightRequest) return;
    if (!_ownerMatches(repositories.currentUserId, owner)) {
      setState(() {
        _weightAnalytics = null;
        _weightGoal = null;
        _weightUnit = WeightUnit.kg;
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
        _stepMetricsLatestWeightKg = null;
        _stepMetricsWeightBlocked = true;
        _weightError = 'Your account changed while weight data was loading.';
        _weightOwner = null;
      });
      return;
    }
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
    final weightSecurityFailure =
        (history is WeightFailure<WeightHistoryAnalytics> &&
            (history.kind == WeightFailureKind.unauthenticated ||
                history.kind == WeightFailureKind.ownershipMismatch)) ||
        (latestResult is WeightFailure<WeightRecord?> &&
            (latestResult.kind == WeightFailureKind.unauthenticated ||
                latestResult.kind == WeightFailureKind.ownershipMismatch));
    final currentStepOwner = _resolveStepMetricsOwner();
    final stepWeightOwnerMatches =
        owner != null &&
        _ownerMatches(_stepMetricsOwner ?? owner, owner) &&
        (currentStepOwner == null || _ownerMatches(currentStepOwner, owner));
    setState(() {
      _weightAnalytics = analytics;
      _weightUnit = weightUnit;
      _latestWeightKg = analytics?.latestWeightKg ?? latestRecord?.weightKg;
      _latestWeightMeasuredOn =
          analytics?.recordsChronological.lastOrNull?.measuredOn ??
          latestRecord?.measuredOn;
      _latestWeightUnavailable = latestResult is WeightFailure<WeightRecord?>;
      if (stepWeightOwnerMatches) {
        _stepMetricsLatestWeightKg = weightSecurityFailure
            ? null
            : _validatedStepMetricWeightKg(
                analytics?.latestWeightKg ?? latestRecord?.weightKg,
              );
        _stepMetricsFitnessWeightKg = weightSecurityFailure
            ? null
            : _validatedStepMetricWeightKg(profileWeightKg);
        _stepMetricsWeightBlocked = weightSecurityFailure;
      } else {
        _stepMetricsLatestWeightKg = null;
        _stepMetricsFitnessWeightKg = null;
        _stepMetricsWeightBlocked = true;
      }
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

  Future<(double?, double?, WeightUnit)> _readProfileBaselineWeights(
    String? owner,
  ) async {
    final profileRepositories = _profileRepositories;
    if (profileRepositories == null) return (null, null, WeightUnit.kg);
    double? profileWeightKg;
    double? fitnessTargetsWeightKg;
    var weightUnit = WeightUnit.kg;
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
            weightUnit = profile.preferredWeightUnit;
          }
        }
      } on Object {
        profileWeightKg = null;
        weightUnit = WeightUnit.kg;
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
    return (profileWeightKg, fitnessTargetsWeightKg, weightUnit);
  }

  double? _validatedStepMetricWeightKg(double? value) {
    if (value == null) return null;
    try {
      return validateWeightKg(value, 'weight_kg');
    } on WeightValidationException {
      return null;
    }
  }

  String? _resolveStepMetricsOwner() {
    final sessionController = _sessionController;
    if (sessionController != null) {
      return sessionController.status == AuthSessionStatus.authenticated
          ? sessionController.userId
          : null;
    }
    return _weeklyRepository?.currentUserId() ??
        _weightRepositories?.currentUserId ??
        _profileRepositories?.profile.currentUserId ??
        _profileRepositories?.fitnessProfile.currentUserId ??
        _mealRepository?.currentUserId ??
        _photoRepositories?.currentUserId;
  }

  Future<void> _loadStepMetricsProfile({
    bool loadFitnessProfile = true,
  }) async {
    final request = ++_stepMetricsRequest;
    final profileRepo = _profileRepositories?.profile;
    final fitnessRepo = loadFitnessProfile
        ? _profileRepositories?.fitnessProfile
        : null;
    final owner = _resolveStepMetricsOwner();
    if (_isSessionSignedOut || owner == null) {
      if (mounted &&
          (_stepMetricsUnit != MeasurementSystem.metric ||
              _stepMetricsHeightCm != null ||
              _stepMetricsFitnessWeightKg != null ||
              _stepMetricsLatestWeightKg != null ||
              _stepMetricsWeightBlocked ||
              _stepMetricsOwner != null)) {
        setState(() {
          _stepMetricsUnit = MeasurementSystem.metric;
          _stepMetricsHeightCm = null;
          _stepMetricsFitnessWeightKg = null;
          _stepMetricsLatestWeightKg = null;
          _stepMetricsWeightBlocked = false;
          _stepMetricsOwner = null;
        });
      }
      return;
    }
    final ownerChanged =
        _stepMetricsOwner != null && !_ownerMatches(_stepMetricsOwner, owner);
    if (ownerChanged && mounted) {
      setState(() {
        _stepMetricsUnit = MeasurementSystem.metric;
        _stepMetricsHeightCm = null;
        _stepMetricsFitnessWeightKg = null;
        _stepMetricsLatestWeightKg = null;
        _stepMetricsWeightBlocked = false;
        _stepMetricsOwner = owner;
      });
    } else {
      _stepMetricsOwner ??= owner;
    }
    if (profileRepo == null && fitnessRepo == null) {
      if (mounted &&
          (_stepMetricsUnit != MeasurementSystem.metric ||
              _stepMetricsHeightCm != null ||
              (loadFitnessProfile && _stepMetricsFitnessWeightKg != null))) {
        setState(() {
          _stepMetricsUnit = MeasurementSystem.metric;
          _stepMetricsHeightCm = null;
          if (loadFitnessProfile) {
            _stepMetricsFitnessWeightKg = null;
          }
        });
      }
      return;
    }

    Future<PersonalProfile?> readPersonalProfile() async {
      final repo = profileRepo;
      if (repo == null) return null;
      final repoOwner = repo.currentUserId;
      if (repoOwner == null || !_ownerMatches(repoOwner, owner)) return null;
      try {
        final result = await repo.loadCurrentProfile();
        if (!_ownerMatches(repo.currentUserId, repoOwner) ||
            !_ownerMatches(_resolveStepMetricsOwner(), owner)) {
          return null;
        }
        if (result case ProfileDataSuccess<PersonalProfile?>(:final value)) {
          return value != null && _ownerMatches(value.userId, owner)
              ? value
              : null;
        }
      } on Object {
        return null;
      }
      return null;
    }

    Future<FitnessProfile?> readFitnessProfile() async {
      final repo = fitnessRepo;
      if (repo == null) return null;
      final repoOwner = repo.currentUserId;
      if (repoOwner == null || !_ownerMatches(repoOwner, owner)) return null;
      try {
        final result = await repo.loadCurrentFitnessProfile();
        if (!_ownerMatches(repo.currentUserId, repoOwner) ||
            !_ownerMatches(_resolveStepMetricsOwner(), owner)) {
          return null;
        }
        if (result case ProfileDataSuccess<FitnessProfile?>(:final value)) {
          return value != null && _ownerMatches(value.userId, owner)
              ? value
              : null;
        }
      } on Object {
        return null;
      }
      return null;
    }

    final results = await Future.wait<Object?>([
      readPersonalProfile(),
      if (loadFitnessProfile) readFitnessProfile(),
    ]);
    if (!mounted || request != _stepMetricsRequest) return;
    if (!_ownerMatches(_resolveStepMetricsOwner(), owner)) {
      setState(() {
        _stepMetricsUnit = MeasurementSystem.metric;
        _stepMetricsHeightCm = null;
        _stepMetricsFitnessWeightKg = null;
        _stepMetricsLatestWeightKg = null;
        _stepMetricsWeightBlocked = false;
        _stepMetricsOwner = null;
      });
      return;
    }
    final personalProfile = results[0] as PersonalProfile?;
    final fitnessProfile = loadFitnessProfile
        ? results[1] as FitnessProfile?
        : null;
    final nextUnit =
        personalProfile?.preferredMeasurementUnit ?? MeasurementSystem.metric;
    final nextHeightCm = personalProfile?.heightCm;
    final nextFitnessWeightKg = loadFitnessProfile
        ? _validatedStepMetricWeightKg(fitnessProfile?.currentWeightKg)
        : _stepMetricsFitnessWeightKg;
    if (_stepMetricsUnit != nextUnit ||
        _stepMetricsHeightCm != nextHeightCm ||
        _stepMetricsFitnessWeightKg != nextFitnessWeightKg ||
        !_ownerMatches(_stepMetricsOwner, owner)) {
      setState(() {
        _stepMetricsOwner = owner;
        _stepMetricsUnit = nextUnit;
        _stepMetricsHeightCm = nextHeightCm;
        _stepMetricsFitnessWeightKg = nextFitnessWeightKg;
      });
    }
  }

  StepMetricsEstimate? _resolveProgressStepEstimate(
    DailyStepsAnalytics? summary,
  ) {
    if (summary == null || _isSessionSignedOut) return null;
    final currentOwner = _resolveStepMetricsOwner();
    final ownerMatches =
        _stepMetricsOwner == null ||
        _ownerMatches(_stepMetricsOwner, currentOwner);
    final resolvedHeightCm = ownerMatches ? _stepMetricsHeightCm : null;
    final resolvedWeightKg = !ownerMatches || _stepMetricsWeightBlocked
        ? null
        : (_stepMetricsLatestWeightKg ?? _stepMetricsFitnessWeightKg);
    final steps = summary.recordedDays > 0 ? summary.totalSteps : null;
    return StepMetricsEstimator.estimate(
      steps: steps,
      heightCm: resolvedHeightCm,
      weightKg: resolvedWeightKg,
    );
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
      onFailure:
          ({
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
      onLoaded:
          ({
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
    })
    onFailure,
    required void Function({
      required HydrationPeriodAnalytics summary,
      required HydrationGoal? goal,
      required bool goalUnavailable,
      required bool partial,
    })
    onLoaded,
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
    if (goalResult case HydrationFailure<HydrationGoal?>(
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
      onFailure:
          ({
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
      onLoaded:
          ({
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
    })
    onFailure,
    required void Function({
      required DailyStepsAnalytics summary,
      required List<DailyStepRecord> records,
      required StepGoal? goal,
      required bool goalUnavailable,
      required bool partial,
    })
    onLoaded,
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
    if (goalResult case DailyStepsFailure<StepGoal?>(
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
      ProgressActivityCategory.hydration => null,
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
      case ProgressActivityCategory.steps:
        unawaited(_loadSteps());
      case ProgressActivityCategory.nutrition:
        unawaited(_loadNutrition());
      case ProgressActivityCategory.all ||
          ProgressActivityCategory.hydration ||
          ProgressActivityCategory.photos:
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
        'Hydration entries are managed on the Dashboard.',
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

  void _handleNavigationMenuOpenChanged(bool isOpen) {
    if (!mounted) return;
    _navigationMenuOpen = isOpen;
    if (!isOpen) {
      _scheduleActiveSectionUpdate();
    }
  }

  void _handleProgressScroll() {
    if (!mounted || !_progressScrollController.hasClients) return;
    final position = _progressScrollController.position;
    if (!position.hasPixels || !position.hasContentDimensions) return;
    final pixels = position.pixels;

    if (_programmaticScrollInProgress) {
      _lastTrackedScrollPixels = pixels;
      _accumulatedScrollDelta = 0;
      _scheduleActiveSectionUpdate();
      return;
    }

    final minExtent = position.minScrollExtent;
    final maxExtent = position.maxScrollExtent < minExtent
        ? minExtent
        : position.maxScrollExtent;
    final clampedPrevious = _lastTrackedScrollPixels.clamp(
      minExtent,
      maxExtent,
    );
    final clampedCurrent = pixels.clamp(minExtent, maxExtent);
    final delta = clampedCurrent - clampedPrevious;
    _lastTrackedScrollPixels = pixels;

    if (pixels <= minExtent + _navigationTopHideThreshold) {
      _accumulatedScrollDelta = 0;
      if (_navigationVisible && !_navigationMenuOpen) {
        setState(() {
          _navigationVisible = false;
        });
      }
    } else if (delta != 0) {
      if ((delta > 0 && _accumulatedScrollDelta < 0) ||
          (delta < 0 && _accumulatedScrollDelta > 0)) {
        _accumulatedScrollDelta = delta;
      } else {
        _accumulatedScrollDelta += delta;
      }

      if (_accumulatedScrollDelta <= -_navigationScrollDeltaThreshold) {
        _accumulatedScrollDelta = 0;
        if (!_navigationVisible) {
          setState(() {
            _navigationVisible = true;
          });
        }
      } else if (_accumulatedScrollDelta >= _navigationScrollDeltaThreshold) {
        _accumulatedScrollDelta = 0;
        if (_navigationVisible && !_navigationMenuOpen) {
          setState(() {
            _navigationVisible = false;
          });
        }
      }
    }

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
    if (!position.hasPixels || !position.hasContentDimensions) return;
    final nextScrolledUnder = position.pixels > AppSpacing.lg;
    final sections = _buildSectionLinks();
    var nextActive = _resolvedActiveSectionId(sections);
    var nextVisible = _navigationVisible;

    if (!_programmaticScrollInProgress) {
      nextActive = _computeActiveSectionId(position, sections, nextActive);
      if (position.pixels <=
              position.minScrollExtent + _navigationTopHideThreshold &&
          !_navigationMenuOpen) {
        _accumulatedScrollDelta = 0;
        nextVisible = false;
      }
    }

    if (nextScrolledUnder != _navigationScrolledUnder ||
        nextActive != _activeSectionId ||
        nextVisible != _navigationVisible) {
      setState(() {
        _navigationScrolledUnder = nextScrolledUnder;
        _activeSectionId = nextActive;
        _navigationVisible = nextVisible;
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

    final jumpToken = ++_programmaticScrollGeneration;
    setState(() {
      _activeSectionId = selected.id;
    });
    _programmaticScrollInProgress = true;
    try {
      if (!mounted || !_progressScrollController.hasClients) return;
      final target = selected.anchor.currentContext;
      if (target == null || !target.mounted) return;
      final renderObject = target.findRenderObject();
      if (renderObject == null || !renderObject.attached) return;
      final viewport = RenderAbstractViewport.maybeOf(renderObject);
      if (viewport == null) return;
      final position = _progressScrollController.position;
      if (!position.hasViewportDimension || position.viewportDimension <= 0) {
        return;
      }
      final revealOffset = viewport.getOffsetToReveal(renderObject, 0.0).offset;
      if (!revealOffset.isFinite) return;
      final targetOffset =
          (revealOffset - (_pinnedNavigationHeight() + AppSpacing.sm))
              .clamp(position.minScrollExtent, position.maxScrollExtent)
              .toDouble();
      final duration = FitTrackMotion.effectiveDuration(
        context,
        FitTrackMotion.normal,
      );
      if (duration == Duration.zero) {
        position.jumpTo(targetOffset);
      } else {
        await position.animateTo(
          targetOffset,
          duration: duration,
          curve: FitTrackMotion.entrance,
        );
      }
    } finally {
      if (jumpToken == _programmaticScrollGeneration) {
        _programmaticScrollInProgress = false;
        if (_progressScrollController.hasClients &&
            _progressScrollController.position.hasPixels) {
          _lastTrackedScrollPixels = _progressScrollController.position.pixels;
          _accumulatedScrollDelta = 0;
        }
        if (mounted) _scheduleActiveSectionUpdate();
      }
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
    setState(() => _range = normalizedRange);
    _load(snapshotNow: snapshotNow);
    _loadCardio(snapshotNow: snapshotNow);
    _loadSteps(snapshotNow: snapshotNow);
    _loadHydration(snapshotNow: snapshotNow);
    _loadWeight(snapshotNow: snapshotNow);
    _loadNutrition(snapshotNow: snapshotNow);
    _scheduleActiveSectionUpdate();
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
    final goalCompletionRange = _derivedGoalCompletionRange;
    final nutritionUnauthenticated = signedOut || _nutritionUnauthenticated;
    final hydrationUnauthenticated = signedOut || _hydrationUnauthenticated;
    final stepsUnauthenticated = signedOut || _stepsUnauthenticated;

    final goalCompletion = ProgressGoalCompletionSection(
      key: const Key('progress_goal_completion_section'),
      range: goalCompletionRange,
      visible: widget.visible,
      now: _snapshotNow,
      dateRange: goalCompletionRange.calendarBounds(now: _snapshotNow),
      cappedFromRangeLabel:
          _range == ProgressAnalyticsRange.ninetyDays ||
              _range == ProgressAnalyticsRange.allHistory
          ? _rangeLabel(_range)
          : null,
      nutrition: DailyGoalSourceSnapshot(
        title: 'Nutrition goals',
        manageLabel: 'Manage nutrition goals',
        loading: _nutritionLoading,
        unauthenticated: nutritionUnauthenticated,
        unavailable: _mealRepository == null || _nutritionError != null,
        targetUnavailable:
            _nutritionGoalsUnavailable || _nutritionGoalsRepository == null,
        partial: _nutritionPartial,
        targets: {
          DailyProgressGoalMetric.calories: _nutritionGoals?.dailyCaloriesKcal,
          DailyProgressGoalMetric.protein: _nutritionGoals?.dailyProteinG,
          DailyProgressGoalMetric.carbohydrates:
              _nutritionGoals?.dailyCarbohydratesG,
          DailyProgressGoalMetric.fat: _nutritionGoals?.dailyFatG,
        },
        days: {
          for (final metric in [
            DailyProgressGoalMetric.calories,
            DailyProgressGoalMetric.protein,
            DailyProgressGoalMetric.carbohydrates,
            DailyProgressGoalMetric.fat,
          ])
            metric: [
              for (final day in _nutritionAnalytics?.days ?? const [])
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
        onRetry: nutritionUnauthenticated || _mealRepository == null
            ? null
            : _loadNutrition,
        onManage: nutritionUnauthenticated || _nutritionGoalsRepository == null
            ? null
            : _manageNutritionGoals,
      ),
      hydration: DailyGoalSourceSnapshot(
        title: 'Hydration goal',
        manageLabel: 'Manage hydration goal',
        loading: _hydrationLoading,
        unauthenticated: hydrationUnauthenticated,
        unavailable: _hydrationRepository == null || _hydrationError != null,
        targetUnavailable:
            _hydrationGoalUnavailable || _hydrationGoalRepository == null,
        partial: _hydrationPartial,
        targets: {
          DailyProgressGoalMetric.hydration: _hydrationGoal?.targetMl
              .toDouble(),
        },
        days: {
          DailyProgressGoalMetric.hydration: [
            for (final day in _hydrationSummary?.days ?? const [])
              DailyGoalObservation(
                date: day.date,
                actual: day.totalMl.toDouble(),
              ),
          ],
        },
        onRetry: hydrationUnauthenticated || _hydrationRepository == null
            ? null
            : _loadHydration,
        onManage: hydrationUnauthenticated || _hydrationGoalRepository == null
            ? null
            : _manageHydrationGoal,
      ),
      steps: DailyGoalSourceSnapshot(
        title: 'Daily steps goal',
        manageLabel: 'Manage step goal',
        loading: _stepsLoading,
        unauthenticated: stepsUnauthenticated,
        unavailable: _stepsRepository == null || _stepsError != null,
        targetUnavailable: _stepsGoalUnavailable || _stepsRepository == null,
        partial: _stepsPartial,
        targets: {
          DailyProgressGoalMetric.steps: _stepsGoal?.dailyTarget.toDouble(),
        },
        days: {
          DailyProgressGoalMetric.steps: [
            for (final record in _stepsRecords)
              DailyGoalObservation(
                date: record.calendarDate,
                actual: record.stepCount.toDouble(),
              ),
          ],
        },
        onRetry: stepsUnauthenticated || _stepsRepository == null
            ? null
            : _loadSteps,
        onManage: stepsUnauthenticated || _stepsRepository == null
            ? null
            : _manageStepsGoal,
      ),
    );
    final sectionLinks = _buildSectionLinks();
    final activeSectionId = _resolvedActiveSectionId(sectionLinks);
    final reducedMotion = FitTrackMotion.isReducedMotion(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        RefreshIndicator(
          onRefresh: _refreshAll,
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (notification) {
              if (notification.depth == 0 &&
                  notification.metrics.axis == Axis.vertical) {
                if (_progressScrollController.hasClients &&
                    _progressScrollController.position.hasPixels &&
                    !_progressScrollController
                        .position
                        .isScrollingNotifier
                        .value) {
                  _lastTrackedScrollPixels =
                      _progressScrollController.position.pixels;
                  _accumulatedScrollDelta = 0;
                }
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
                              primaryStyle:
                                  FitTrackAmbientStyle.animatedGradient,
                              secondaryStyle: FitTrackAmbientStyle.flowingLines,
                              accentColor: colors.primary,
                              intensity: 0.42,
                              opacity: isDark ? 0.14 : 0.09,
                              borderRadius: BorderRadius.circular(
                                AppRadii.card,
                              ),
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
                              analytics: _scheduleAwareWeeklyAnalytics(),
                              selectedDate: _weeklySelectedDate,
                              currentWeekStart: currentWeekStart,
                              loading: _weeklyLoading,
                              error: _weeklyError,
                              visible: widget.visible,
                              trackingScheduleLoading:
                                  _trackingPreferencesController?.loading ??
                                  false,
                              trackingScheduleError:
                                  _trackingPreferencesController?.loadError,
                              onRetryTrackingSchedules:
                                  _trackingPreferencesController == null
                                  ? null
                                  : () => unawaited(
                                      _trackingPreferencesController!.retry(),
                                    ),
                              onOpenTrackingPreferences:
                                  widget.onOpenTrackingPreferences,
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
                                      key: const Key(
                                        'long_term_progress_heading',
                                      ),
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
                                visible: widget.visible,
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
                                goalRemainingKg:
                                    _weightGoalTracking.remainingKg,
                                goalProgressFraction:
                                    _weightGoalTracking.progressFraction,
                                goalTargetReached:
                                    _weightGoalTracking.targetReached,
                                goalIsPartial: _weightGoalTracking.isPartial,
                                goalHistoryUnavailable:
                                    _weightGoalHistoryUnavailable,
                                unit: _weightUnit,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        _constrainProgressWidth(
                          KeyedSubtree(
                            key: _workoutSectionAnchor,
                            child: _WorkoutProgressSection(
                              range: _range,
                              rangeLabel: _rangeLabel(_range),
                              loading: _loading,
                              error: _error,
                              summary: summary,
                              now: _snapshotNow,
                              visible: widget.visible,
                              onRetry: _load,
                            ),
                          ),
                        ),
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
                              now: _snapshotNow,
                              visible: widget.visible,
                              onRetry: _loadCardio,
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
                              visible: widget.visible,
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
                                subtitle:
                                    'Recorded steps and hydration over time.',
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
                              stepEstimate: _resolveProgressStepEstimate(
                                _stepsSummary,
                              ),
                              measurementUnit:
                                  _stepMetricsOwner == null ||
                                      _ownerMatches(
                                        _stepMetricsOwner,
                                        _resolveStepMetricsOwner(),
                                      )
                                  ? _stepMetricsUnit
                                  : MeasurementSystem.metric,
                              now: _snapshotNow,
                              visible: widget.visible,
                              onRetry: _loadSteps,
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
                              now: _snapshotNow,
                              visible: widget.visible,
                              onRetry: _loadHydration,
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
                              nonInteractiveCategories: const {
                                ProgressActivityCategory.hydration,
                              },
                              ownerChanges: _sessionController != null
                                  ? _activityOwnerController.stream
                                  : (_photoRepositories
                                            ?.authenticatedUserChanges ??
                                        _weeklyRepository
                                            ?.authenticatedUserChanges),
                              onOpenActivity: _openProgressActivity,
                              refreshVersion: _activityRefreshVersion,
                              visible: widget.visible,
                            ),
                          ),
                        ),
                        if (_photoRepositories case final repositories?) ...[
                          const SizedBox(height: AppSpacing.md),
                          _constrainProgressWidth(
                            KeyedSubtree(
                              key: _photosSectionAnchor,
                              child: ProgressPhotoSection(
                                repositories: repositories,
                                refreshVersion:
                                    widget.refreshVersion +
                                    _photoRefreshVersion,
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
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: _ProgressContextualNavigationBar(
            visible: _navigationVisible,
            reducedMotion: reducedMotion,
            barKey: _pinnedNavigationKey,
            scrolledUnder: _navigationScrolledUnder,
            sections: sectionLinks,
            activeSectionId: activeSectionId,
            onSelected: (section) =>
                unawaited(_navigateToProgressSection(section, sectionLinks)),
            onMenuOpenChanged: _handleNavigationMenuOpenChanged,
          ),
        ),
      ],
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

class _ProgressContextualNavigationBar extends StatefulWidget {
  const _ProgressContextualNavigationBar({
    required this.visible,
    required this.reducedMotion,
    required this.barKey,
    required this.scrolledUnder,
    required this.sections,
    required this.activeSectionId,
    required this.onSelected,
    required this.onMenuOpenChanged,
  });

  final bool visible;
  final bool reducedMotion;
  final GlobalKey barKey;
  final bool scrolledUnder;
  final List<_ProgressSectionLink> sections;
  final _ProgressSectionId activeSectionId;
  final ValueChanged<_ProgressSectionLink> onSelected;
  final ValueChanged<bool> onMenuOpenChanged;

  @override
  State<_ProgressContextualNavigationBar> createState() =>
      _ProgressContextualNavigationBarState();
}

class _ProgressContextualNavigationBarState
    extends State<_ProgressContextualNavigationBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _visibilityController;
  late final CurvedAnimation _curvedAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _visibilityController = AnimationController(
      vsync: this,
      duration: FitTrackMotion.fast,
      reverseDuration: FitTrackMotion.fast,
      value: widget.visible ? 1.0 : 0.0,
    );
    _curvedAnimation = CurvedAnimation(
      parent: _visibilityController,
      curve: FitTrackMotion.entrance,
      reverseCurve: FitTrackMotion.exit,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -1),
      end: Offset.zero,
    ).animate(_curvedAnimation);
  }

  @override
  void didUpdateWidget(covariant _ProgressContextualNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reducedMotion) {
      final target = widget.visible ? 1.0 : 0.0;
      if (_visibilityController.value != target ||
          _visibilityController.isAnimating) {
        _visibilityController.value = target;
      }
      return;
    }
    if (oldWidget.visible != widget.visible) {
      if (widget.visible) {
        _visibilityController.forward();
      } else {
        _visibilityController.reverse();
      }
    }
  }

  @override
  void dispose() {
    _curvedAnimation.dispose();
    _visibilityController.dispose();
    super.dispose();
  }

  Widget _buildBar() => _ProgressPinnedNavigationBar(
    barKey: widget.barKey,
    scrolledUnder: widget.scrolledUnder,
    sections: widget.sections,
    activeSectionId: widget.activeSectionId,
    onSelected: widget.onSelected,
    onMenuOpenChanged: widget.onMenuOpenChanged,
  );

  @override
  Widget build(BuildContext context) {
    if (widget.reducedMotion) {
      if (!widget.visible) {
        return const SizedBox.shrink(
          key: Key('progress_contextual_navigation_hidden'),
        );
      }
      return KeyedSubtree(
        key: const Key('progress_contextual_navigation_visible'),
        child: _buildBar(),
      );
    }

    return AnimatedBuilder(
      animation: _visibilityController,
      child: _buildBar(),
      builder: (context, child) {
        if (_visibilityController.isDismissed && !widget.visible) {
          return const SizedBox.shrink(
            key: Key('progress_contextual_navigation_hidden'),
          );
        }
        final interactive = widget.visible && _visibilityController.value > 0;
        return ClipRect(
          key: const Key('progress_contextual_navigation_transition'),
          child: IgnorePointer(
            ignoring: !interactive,
            child: ExcludeSemantics(
              excluding: !interactive,
              child: FadeTransition(
                opacity: _curvedAnimation,
                child: SlideTransition(position: _slideAnimation, child: child),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProgressPinnedNavigationBar extends StatelessWidget {
  const _ProgressPinnedNavigationBar({
    required this.barKey,
    required this.scrolledUnder,
    required this.sections,
    required this.activeSectionId,
    required this.onSelected,
    this.onMenuOpenChanged,
  });

  final GlobalKey barKey;
  final bool scrolledUnder;
  final List<_ProgressSectionLink> sections;
  final _ProgressSectionId activeSectionId;
  final ValueChanged<_ProgressSectionLink> onSelected;
  final ValueChanged<bool>? onMenuOpenChanged;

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
            onMenuOpenChanged: onMenuOpenChanged,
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
    this.onMenuOpenChanged,
  });

  final List<_ProgressSectionLink> sections;
  final _ProgressSectionId activeSectionId;
  final ValueChanged<_ProgressSectionLink> onSelected;
  final ValueChanged<bool>? onMenuOpenChanged;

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
        onOpen: onMenuOpenChanged == null
            ? null
            : () => onMenuOpenChanged!(true),
        onClose: onMenuOpenChanged == null
            ? null
            : () => onMenuOpenChanged!(false),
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
                return MergeSemantics(
                  child: Semantics(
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
    this.stepEstimate,
    this.measurementUnit = MeasurementSystem.metric,
    required this.now,
    required this.visible,
    required this.onRetry,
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
  final StepMetricsEstimate? stepEstimate;
  final MeasurementSystem measurementUnit;
  final DateTime now;
  final bool visible;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final semantic = theme.extension<AppSemanticColors>();
    final value = summary;

    Widget buildResolvedBody() {
      if (error != null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
          ],
        );
      }
      if (value == null) {
        return _StepStatusPanel(
          icon: Icons.info_outline,
          backgroundColor: surfaces?.raised ?? colors.surfaceContainer,
          foregroundColor: colors.onSurfaceVariant,
          child: Text(
            'Unavailable',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
          Builder(
            builder: (context) {
              final hasRecords = value.recordedDays > 0;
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
              return _DailyActivitySummaryStrip(
                stripKey: const Key('steps_summary_strip'),
                items: [
                  (
                    const Key('steps_summary_total'),
                    'Total steps',
                    hasRecords
                        ? formatStepCount(value.totalSteps)
                        : 'Not recorded',
                    !hasRecords,
                  ),
                  (
                    const Key('steps_summary_days'),
                    'Days recorded',
                    '${value.recordedDays}',
                    false,
                  ),
                  (
                    const Key('steps_summary_average'),
                    'Average per recorded day',
                    value.averageStepsPerRecordedDay == null
                        ? 'Not recorded'
                        : formatStepAverage(value.averageStepsPerRecordedDay!),
                    value.averageStepsPerRecordedDay == null,
                  ),
                  (
                    const Key('steps_summary_highest'),
                    'Highest day',
                    highest == null
                        ? 'Not recorded'
                        : '${formatStepCount(highest.stepCount)} · $dateText',
                    highest == null,
                  ),
                ],
              );
            },
          ),
          if (value.recordedDays > 0 && stepEstimate != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _ProgressWalkingMetricsSection(
              key: const Key('progress_steps_estimates'),
              estimate: stepEstimate!,
              measurementUnit: measurementUnit,
            ),
          ],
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
            const SizedBox(height: AppSpacing.sm),
            _StepHistoryChart(
              records: records,
              goal: goal,
              range: range,
              rangeLabel: rangeLabel,
              isPartial: partial,
              now: now,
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Met current goal on ${value.goalAchievedDays ?? 0} of ${value.recordedDays} recorded ${value.recordedDays == 1 ? 'day' : 'days'}.',
                    key: const Key('progress_steps_goal_days'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: (value.goalAchievedDays ?? 0) > 0
                          ? (semantic?.onSuccessContainer ??
                                colors.onSecondaryContainer)
                          : colors.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs / 2),
                  Text(
                    'Current daily goal: ${formatStepCount(goal!.dailyTarget)} steps.',
                    key: const Key('progress_steps_goal_context'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: (value.goalAchievedDays ?? 0) > 0
                          ? (semantic?.onSuccessContainer ??
                                colors.onSecondaryContainer)
                          : colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    return FitTrackViewportEntranceHost(
      visible: visible,
      ready: !loading,
      builder: (context, animateBodyOnly) {
        final card = AppCard(
          key: const Key('progress_daily_steps_section'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: 'Daily step progress',
                subtitle: '$rangeLabel · recorded entries',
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
                  child: const ExcludeSemantics(
                    child: LinearProgressIndicator(),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                const _DailyStepsLoadingPlaceholder(),
              ] else if (animateBodyOnly)
                FitTrackEntranceItem(
                  offsetY: 10.0,
                  child: buildResolvedBody(),
                )
              else
                buildResolvedBody(),
            ],
          ),
        );
        if (animateBodyOnly) {
          return card;
        }
        return FitTrackEntranceItem(
          offsetY: 10.0,
          child: card,
        );
      },
    );
  }
}

class _ProgressWalkingMetricsSection extends StatelessWidget {
  const _ProgressWalkingMetricsSection({
    required this.estimate,
    required this.measurementUnit,
    super.key,
  });

  final StepMetricsEstimate estimate;
  final MeasurementSystem measurementUnit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final distance = estimate.distance;
    final calories = estimate.activeCalories;
    final distanceValueText = formatWalkingDistanceResult(
      distance,
      unit: measurementUnit,
      unavailableLabel: unavailableStepMetricLabel,
    );
    final caloriesUnavailableOverride = switch (calories) {
      StepActiveCaloriesUnavailable(
        reason: StepMetricUnavailableReason.missingSteps,
      ) =>
        unavailableStepMetricLabel,
      _ => null,
    };
    final caloriesValueText = formatActiveCaloriesResult(
      calories,
      unavailableLabel: caloriesUnavailableOverride,
    );
    final usedAverageStride =
        distance is StepDistanceAvailable && distance.usedAverageStrideFallback;
    final strideNote = usedAverageStride
        ? formatStrideEstimateNote(distance)
        : null;
    final isCaloriesPrompt = switch (calories) {
      StepActiveCaloriesUnavailable(
        reason:
            StepMetricUnavailableReason.missingWeight ||
            StepMetricUnavailableReason.invalidWeight,
      ) =>
        true,
      _ => false,
    };

    final distanceSemantics = switch (distance) {
      StepDistanceAvailable(:final usedAverageStrideFallback) =>
        usedAverageStrideFallback
            ? 'Estimated total walking distance: $distanceValueText, estimated using average stride'
            : 'Estimated total walking distance: $distanceValueText',
      StepDistanceUnavailable() =>
        'Estimated total walking distance unavailable',
    };
    final caloriesSemantics = switch (calories) {
      StepActiveCaloriesAvailable() =>
        'Estimated total active walking calories: $caloriesValueText',
      StepActiveCaloriesUnavailable(
        reason:
            StepMetricUnavailableReason.missingWeight ||
            StepMetricUnavailableReason.invalidWeight,
      ) =>
        'Estimated total active walking calories unavailable. Add weight to estimate.',
      StepActiveCaloriesUnavailable() =>
        'Estimated total active walking calories unavailable',
    };

    final distanceTile = Semantics(
      container: true,
      label: distanceSemantics,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Est. total distance',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs / 2),
          Text(
            distanceValueText,
            key: const Key('progress_steps_estimated_distance'),
            style:
                (distance is StepDistanceAvailable
                        ? AppTypography.metricCompact(theme.brightness)
                        : theme.textTheme.titleSmall)
                    ?.copyWith(
                      color: distance is StepDistanceAvailable
                          ? colors.onSurface
                          : colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
          ),
        ],
      ),
    );

    final caloriesTile = Semantics(
      container: true,
      label: caloriesSemantics,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Est. active calories',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs / 2),
          Text(
            caloriesValueText,
            key: const Key('progress_steps_estimated_calories'),
            style:
                (calories is StepActiveCaloriesAvailable
                        ? AppTypography.metricCompact(theme.brightness)
                        : (isCaloriesPrompt
                              ? theme.textTheme.bodyMedium
                              : theme.textTheme.titleSmall))
                    ?.copyWith(
                      color: calories is StepActiveCaloriesAvailable
                          ? colors.onSurface
                          : colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale =
                  (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
                    1.0,
                    3.0,
                  );
              final stackVertically =
                  constraints.maxWidth < 300 || textScale >= 1.35;
              if (stackVertically) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    distanceTile,
                    const SizedBox(height: AppSpacing.sm),
                    caloriesTile,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: distanceTile),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: caloriesTile),
                ],
              );
            },
          ),
          if (strideNote != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              strideNote,
              key: const Key('progress_steps_stride_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xs / 2),
          Text(
            'Estimates use your current profile measurements.',
            key: const Key('progress_steps_estimate_note'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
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

class _DailyActivitySummaryStrip extends StatelessWidget {
  const _DailyActivitySummaryStrip({
    required this.stripKey,
    required this.items,
  });

  final Key stripKey;
  final List<(Key, String, String, bool)> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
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
        return Container(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
          ),
          child: Wrap(
            key: stripKey,
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final item in items)
                SizedBox(
                  width: width,
                  child: Semantics(
                    container: true,
                    label: '${item.$2}: ${item.$3}',
                    child: ExcludeSemantics(
                      child: Column(
                        key: item.$1,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$2,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs / 2),
                          Text(
                            item.$3,
                            style: item.$4
                                ? theme.textTheme.titleSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  )
                                : AppTypography.metricCompact(theme.brightness)
                                      .copyWith(color: colors.onSurface),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _StepHistoryChart extends StatefulWidget {
  const _StepHistoryChart({
    required this.records,
    required this.goal,
    required this.range,
    required this.rangeLabel,
    required this.isPartial,
    required this.now,
  });

  final List<DailyStepRecord> records;
  final StepGoal? goal;
  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final bool isPartial;
  final DateTime now;

  @override
  State<_StepHistoryChart> createState() => _StepHistoryChartState();
}

class _StepHistoryChartState extends State<_StepHistoryChart> {
  CalendarTimelineBucket? _selectedBucket;

  @override
  void didUpdateWidget(covariant _StepHistoryChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.range != widget.range ||
        oldWidget.goal?.dailyTarget != widget.goal?.dailyTarget ||
        !identical(oldWidget.records, widget.records)) {
      _selectedBucket = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final localizations = MaterialLocalizations.of(context);
    final aggregation = CalendarTimelineSeries.defaultAggregationFor(
      widget.range,
    );
    final series = CalendarTimelineSeries.build(
      observations: [
        for (final record in widget.records)
          (date: record.calendarDate, value: record.stepCount.toDouble()),
      ],
      range: widget.range,
      aggregation: aggregation,
      mode: TimelineBucketMode.average,
      now: widget.now,
      isPartial: widget.isPartial,
    );
    final goal = widget.goal;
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
        : ' Current daily goal: ${formatStepCount(goal.dailyTarget)} steps.';
    final subtitle = aggregation == TimelineAggregation.weekly
        ? 'Weekly average on recorded days in ${widget.rangeLabel} · unrecorded weeks marked.'
        : 'Calendar timeline for ${widget.rangeLabel} · unrecorded dates marked separately from 0 steps.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
                label:
                    'Current goal · ${formatStepCount(goal.dailyTarget)} steps',
                line: true,
                dashed: true,
              ),
            ],
            _ChartLegendItem(
              color: colors.outlineVariant,
              label: 'No recorded data',
              line: true,
              dashed: true,
            ),
          ],
        ),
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
          goalMetric: DailyProgressGoalMetric.steps,
          integer: true,
          formatValue: (value) => formatStepCount(value.round()),
          missingSlotLabel: 'not recorded',
          showSelectedReadout: false,
          onBucketSelected: (bucket) {
            setState(() => _selectedBucket = bucket);
          },
          emptyMessage: 'No recorded step days in this range.',
          semanticsLabel:
              'Step history chart. ${widget.rangeLabel}. '
              '${aggregation == TimelineAggregation.weekly ? 'Weekly average steps on recorded days' : 'Recorded daily steps'}: '
              '$recordedDetails.$missingDescription$goalDescription',
        ),
        if (_selectedBucket case final bucket?) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            _formatStepsBucketReadout(
              localizations: localizations,
              bucket: bucket,
              dailyGoal: goal?.dailyTarget,
            ),
            key: const Key('progress_steps_selected_readout'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

String _formatStepsBucketReadout({
  required MaterialLocalizations localizations,
  required CalendarTimelineBucket bucket,
  required int? dailyGoal,
}) {
  final start = DateTime(
    bucket.start.year,
    bucket.start.month,
    bucket.start.day,
  );
  final dateText = bucket.isSingleDay
      ? localizations.formatMediumDate(start)
      : '${localizations.formatShortMonthDay(start)}–${localizations.formatShortMonthDay(DateTime(bucket.end.year, bucket.end.month, bucket.end.day))}';
  if (!bucket.hasData) return '$dateText · not recorded';
  final count = bucket.value!.round();
  final base = '$dateText · ${formatStepCount(count)} steps';
  if (dailyGoal == null) return base;
  final status = DailyProgressGoalMetric.steps.evaluate(
    actual: bucket.value!,
    target: dailyGoal.toDouble(),
  );
  if (status.isAchieved) {
    final over = count - dailyGoal;
    return over > 0
        ? '$base · met · ${formatStepCount(over)} steps over goal'
        : '$base · met';
  }
  final remaining = dailyGoal - count;
  return '$base · not met · ${formatStepCount(remaining)} steps remaining';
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

class _WorkoutProgressSection extends StatelessWidget {
  const _WorkoutProgressSection({
    required this.range,
    required this.rangeLabel,
    required this.loading,
    required this.error,
    required this.summary,
    required this.now,
    required this.visible,
    required this.onRetry,
  });

  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final bool loading;
  final String? error;
  final WorkoutAnalyticsSummary? summary;
  final DateTime now;
  final bool visible;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final semantic = theme.extension<AppSemanticColors>();
    final value = summary;

    Widget buildResolvedBody() {
      if (error != null) {
        return _AnalyticsError(message: error!, onRetry: onRetry);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (value?.isPartial == true) ...[
            _StepStatusPanel(
              icon: Icons.warning_amber_rounded,
              liveRegion: true,
              backgroundColor:
                  semantic?.warningContainer ?? colors.tertiaryContainer,
              foregroundColor:
                  semantic?.onWarningContainer ?? colors.onTertiaryContainer,
              child: Text(
                'Workout analytics are partial. Some saved history pages could not be read safely.',
                key: const Key('progress_workout_partial'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color:
                      semantic?.onWarningContainer ??
                      colors.onTertiaryContainer,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (value == null || (value.completedWorkouts == 0 && !value.isPartial))
            const _AnalyticsEmpty()
          else if (value.completedWorkouts == 0 && value.isPartial)
            _StepStatusPanel(
              icon: Icons.info_outline,
              backgroundColor: surfaces?.raised ?? colors.surfaceContainer,
              foregroundColor: colors.onSurfaceVariant,
              child: Text(
                'No completed workout records were confirmed in the available pages.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            )
          else if (value.completedWorkouts > 0)
            WorkoutFrequencyChartCard(
              summary: value,
              range: range,
              now: now,
            ),
        ],
      );
    }

    return FitTrackViewportEntranceHost(
      visible: visible,
      ready: !loading,
      builder: (context, animateBodyOnly) {
        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: 'Workout analysis',
              subtitle: 'Completed workout records · $rangeLabel selected',
            ),
            const SizedBox(height: AppSpacing.sm),
            if (loading)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Semantics(
                    liveRegion: true,
                    label: 'Loading workout analytics',
                    child: const CircularProgressIndicator(
                      key: Key('analytics_loading'),
                    ),
                  ),
                ),
              )
            else if (animateBodyOnly)
              FitTrackEntranceItem(
                offsetY: 10.0,
                child: buildResolvedBody(),
              )
            else
              buildResolvedBody(),
          ],
        );
        if (animateBodyOnly) {
          return content;
        }
        return FitTrackEntranceItem(
          offsetY: 10.0,
          child: content,
        );
      },
    );
  }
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
    required this.now,
    required this.visible,
    required this.onRetry,
  });

  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final bool loading;
  final String? error;
  final CardioAnalytics? summary;
  final CardioTrendSeries? trends;
  final bool historyPartial;
  final DateTime now;
  final bool visible;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Widget buildResolvedBody() {
      if (error != null) {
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
                ],
              ),
            ],
          ),
        );
      }
      if (summary == null || summary!.activityCount == 0) {
        return AppCard(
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
            ],
          ),
        );
      }
      return _CardioActivityTrendCard(
        summary: summary!,
        trends: trends,
        range: range,
        historyPartial: historyPartial,
        now: now,
      );
    }

    return FitTrackViewportEntranceHost(
      visible: visible,
      ready: !loading,
      builder: (context, animateBodyOnly) {
        final content = Column(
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
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Semantics(
                    liveRegion: true,
                    label: 'Loading cardio progress',
                    child: const CircularProgressIndicator(
                      key: Key('cardio_progress_loading'),
                    ),
                  ),
                ),
              )
            else if (animateBodyOnly)
              FitTrackEntranceItem(
                offsetY: 10.0,
                child: buildResolvedBody(),
              )
            else
              buildResolvedBody(),
          ],
        );
        if (animateBodyOnly) {
          return content;
        }
        return FitTrackEntranceItem(
          offsetY: 10.0,
          child: content,
        );
      },
    );
  }
}

class _CardioActivityTrendCard extends StatefulWidget {
  const _CardioActivityTrendCard({
    required this.summary,
    required this.trends,
    required this.range,
    required this.historyPartial,
    required this.now,
  });

  final CardioAnalytics summary;
  final CardioTrendSeries? trends;
  final ProgressAnalyticsRange range;
  final bool historyPartial;
  final DateTime now;

  @override
  State<_CardioActivityTrendCard> createState() =>
      _CardioActivityTrendCardState();
}

class _CardioActivityTrendCardState extends State<_CardioActivityTrendCard> {
  CalendarTimelineBucket? _selectedBucket;

  @override
  void didUpdateWidget(covariant _CardioActivityTrendCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.range != widget.range ||
        !identical(oldWidget.trends, widget.trends)) {
      _selectedBucket = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final summary = widget.summary;
    final trends = widget.trends;
    final hasChartData = trends != null && trends.hasAnyData;
    final isWeekly =
        CalendarTimelineSeries.defaultAggregationFor(widget.range) ==
        TimelineAggregation.weekly;
    final hasMissingMeasurements =
        summary.distance.recordedCount < summary.activityCount ||
        summary.calories.recordedCount < summary.activityCount;

    final series = hasChartData
        ? CalendarTimelineSeries.build(
            observations: [
              for (final point in trends.activities)
                (date: point.date, value: point.value),
            ],
            range: widget.range,
            mode: TimelineBucketMode.sum,
            now: widget.now,
            isPartial: trends.isPartial,
          )
        : null;

    return _ChartCard(
      title: 'Cardio activity trend',
      subtitle: isWeekly
          ? 'Recorded sessions by week · unrecorded weeks marked'
          : 'Recorded sessions by local date · unrecorded dates marked',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardioSummaryStrip(summary: summary),
          if (hasMissingMeasurements)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                'Missing distance or calorie entries are excluded from totals.',
                key: const Key('cardio_missing_data_note'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          if (widget.historyPartial)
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
          if (hasChartData && trends.activities.length == 1)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                '1 recorded cardio day in this range.',
                key: const Key('cardio_single_session_note'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          if (hasChartData && series != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                _ChartLegendItem(
                  color: colors.primary,
                  label: 'Recorded cardio sessions · sessions',
                ),
                _ChartLegendItem(
                  color: colors.outlineVariant,
                  label: 'No recorded data',
                  line: true,
                  dashed: true,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            ProgressTimelineChart(
              semanticsKey: const Key('cardio_activity_chart'),
              series: series,
              color: colors.primary,
              unit: 'sessions',
              seriesLabel: 'Recorded cardio sessions',
              integer: true,
              missingSlotLabel: 'no cardio recorded',
              showSelectedReadout: false,
              onBucketSelected: (bucket) {
                setState(() => _selectedBucket = bucket);
              },
            ),
            if (_selectedBucket case final bucket?) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                _formatCardioBucketReadout(
                  localizations: MaterialLocalizations.of(context),
                  bucket: bucket,
                  trends: trends,
                ),
                key: const Key('cardio_selected_bucket_readout'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ] else ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Cardio activity trend history is unavailable.',
              key: const Key('cardio_trend_unavailable'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CardioSummaryStrip extends StatelessWidget {
  const _CardioSummaryStrip({required this.summary});

  final CardioAnalytics summary;

  @override
  Widget build(BuildContext context) {
    final items = <(Key, String, String, bool)>[
      (
        const Key('cardio_summary_activities'),
        'Recorded activities',
        '${summary.activityCount}',
        false,
      ),
      (
        const Key('cardio_summary_duration'),
        'Total duration',
        _cardioDuration(summary.durationSeconds),
        false,
      ),
      (
        const Key('cardio_summary_distance'),
        'Recorded distance',
        _measurement(summary.distance, summary.activityCount, 'km'),
        !summary.distance.hasRecordedValues,
      ),
      (
        const Key('cardio_summary_calories'),
        'Recorded calories',
        _measurement(summary.calories, summary.activityCount, 'kcal'),
        !summary.calories.hasRecordedValues,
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
        return Container(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
          ),
          child: Wrap(
            key: const Key('cardio_summary_grid'),
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final item in items)
                SizedBox(
                  width: width,
                  child: Semantics(
                    container: true,
                    label: '${item.$2}: ${item.$3}',
                    child: ExcludeSemantics(
                      child: Column(
                        key: item.$1,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$2,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs / 2),
                          Text(
                            item.$3,
                            style: item.$4
                                ? theme.textTheme.titleMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  )
                                : AppTypography.metricCompact(theme.brightness)
                                      .copyWith(color: colors.onSurface),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

String _formatCardioBucketReadout({
  required MaterialLocalizations localizations,
  required CalendarTimelineBucket bucket,
  required CardioTrendSeries trends,
}) {
  final start = DateTime(
    bucket.start.year,
    bucket.start.month,
    bucket.start.day,
  );
  final dateText = bucket.isSingleDay
      ? localizations.formatMediumDate(start)
      : '${localizations.formatShortMonthDay(start)}–${localizations.formatShortMonthDay(DateTime(bucket.end.year, bucket.end.month, bucket.end.day))}';
  if (!bucket.hasData) return '$dateText · no cardio recorded';

  final bucketStart = DateTime.utc(
    bucket.start.year,
    bucket.start.month,
    bucket.start.day,
  );
  final bucketEnd = DateTime.utc(
    bucket.end.year,
    bucket.end.month,
    bucket.end.day,
  );
  bool inBucket(DateTime date) =>
      !date.isBefore(bucketStart) && !date.isAfter(bucketEnd);

  var sessionCount = 0;
  for (final point in trends.activities) {
    if (inBucket(point.date)) sessionCount += point.value.round();
  }
  if (sessionCount == 0) return '$dateText · no cardio recorded';

  var totalDurationSeconds = 0;
  for (final point in trends.durationSeconds) {
    if (inBucket(point.date)) totalDurationSeconds += point.value.round();
  }

  var distanceTotal = 0.0;
  var distanceRecordedCount = 0;
  for (final point in trends.distanceKm) {
    if (inBucket(point.date)) {
      distanceTotal += point.value;
      distanceRecordedCount += trends.distanceRecordedCounts[point.date] ?? 1;
    }
  }

  var caloriesTotal = 0;
  var caloriesRecordedCount = 0;
  for (final point in trends.caloriesKcal) {
    if (inBucket(point.date)) {
      caloriesTotal += point.value.round();
      caloriesRecordedCount += trends.caloriesRecordedCounts[point.date] ?? 1;
    }
  }

  final sessionLabel = sessionCount == 1
      ? '1 session'
      : '$sessionCount sessions';
  final distanceText = distanceRecordedCount == 0
      ? 'distance not recorded'
      : _measurement(
          CardioMetricTotal(
            value: distanceTotal,
            recordedCount: distanceRecordedCount,
          ),
          sessionCount,
          'km',
        );
  final caloriesText = caloriesRecordedCount == 0
      ? 'calories not recorded'
      : _measurement(
          CardioMetricTotal(
            value: caloriesTotal,
            recordedCount: caloriesRecordedCount,
          ),
          sessionCount,
          'kcal',
        );

  return '$dateText · $sessionLabel · ${_cardioDuration(totalDurationSeconds)} · $distanceText · $caloriesText';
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
    required this.now,
    required this.visible,
    required this.onRetry,
  });

  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final bool loading, goalUnavailable;
  final String? error;
  final HydrationPeriodAnalytics? summary;
  final bool partial;
  final HydrationGoal? goal;
  final DateTime now;
  final bool visible;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final semantic = theme.extension<AppSemanticColors>();
    final localizations = MaterialLocalizations.of(context);
    final value = summary;
    final goal = this.goal;

    Widget buildResolvedBody() {
      if (error != null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
          ],
        );
      }
      if (value == null) {
        return _StepStatusPanel(
          icon: Icons.info_outline,
          backgroundColor: surfaces?.raised ?? colors.surfaceContainer,
          foregroundColor: colors.onSurfaceVariant,
          child: Text(
            'Unavailable',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
              return _DailyActivitySummaryStrip(
                stripKey: const Key('hydration_summary_strip'),
                items: [
                  (
                    const Key('hydration_summary_total'),
                    'Total intake',
                    hasRecords
                        ? '${formatStepCount(value.totalMl)} ml'
                        : 'Not recorded',
                    !hasRecords,
                  ),
                  (
                    const Key('hydration_summary_days'),
                    'Days with intake',
                    '${value.recordedDays}',
                    false,
                  ),
                  (
                    const Key('hydration_summary_average'),
                    'Average per recorded day',
                    avgMl == null
                        ? 'Not recorded'
                        : '${formatStepCount(int.parse(avgMl.toStringAsFixed(0)))} ml',
                    avgMl == null,
                  ),
                  (
                    const Key('hydration_summary_highest'),
                    'Highest day',
                    bestDay == null
                        ? 'Not recorded'
                        : '${formatStepCount(bestDay.totalMl)} ml · $bestDayDate',
                    bestDay == null,
                  ),
                ],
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
          if (value.days.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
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
              now: now,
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
              child: Builder(
                builder: (context) {
                  final achievedDays = value.goalAchievedDays ?? 0;
                  final exceededDays = value.days
                      .where((day) => (day.exceededMl ?? 0) > 0)
                      .length;
                  final primaryColor = achievedDays > 0
                      ? (semantic?.onSuccessContainer ??
                            colors.onSecondaryContainer)
                      : colors.onSurface;
                  final secondaryColor = achievedDays > 0
                      ? (semantic?.onSuccessContainer ??
                            colors.onSecondaryContainer)
                      : colors.onSurfaceVariant;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Met current goal on $achievedDays of ${value.recordedDays} recorded ${value.recordedDays == 1 ? 'day' : 'days'}.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: primaryColor,
                        ),
                      ),
                      if (exceededDays > 0) ...[
                        const SizedBox(height: AppSpacing.xs / 2),
                        Text(
                          '$exceededDays recorded ${exceededDays == 1 ? 'day' : 'days'} exceeded the current goal.',
                          key: const Key('progress_hydration_over_target_note'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: secondaryColor,
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xs / 2),
                      Text(
                        'Current daily goal: ${formatStepCount(goal.targetMl)} ml.',
                        key: const Key('progress_hydration_goal_context'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: secondaryColor,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      );
    }

    return FitTrackViewportEntranceHost(
      visible: visible,
      ready: !loading,
      builder: (context, animateBodyOnly) {
        final card = AppCard(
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
                  child: const ExcludeSemantics(
                    child: LinearProgressIndicator(),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                const _DailyStepsLoadingPlaceholder(),
              ] else if (animateBodyOnly)
                FitTrackEntranceItem(
                  offsetY: 10.0,
                  child: buildResolvedBody(),
                )
              else
                buildResolvedBody(),
            ],
          ),
        );
        if (animateBodyOnly) {
          return card;
        }
        return FitTrackEntranceItem(
          offsetY: 10.0,
          child: card,
        );
      },
    );
  }
}

class _HydrationBars extends StatefulWidget {
  const _HydrationBars({
    required this.days,
    required this.range,
    required this.rangeLabel,
    required this.goal,
    required this.isPartial,
    required this.now,
  });

  final List<HydrationDailyAnalytics> days;
  final ProgressAnalyticsRange range;
  final String rangeLabel;
  final HydrationGoal? goal;
  final bool isPartial;
  final DateTime now;

  @override
  State<_HydrationBars> createState() => _HydrationBarsState();
}

class _HydrationBarsState extends State<_HydrationBars> {
  CalendarTimelineBucket? _selectedBucket;

  @override
  void didUpdateWidget(covariant _HydrationBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.range != widget.range ||
        oldWidget.goal?.targetMl != widget.goal?.targetMl ||
        !identical(oldWidget.days, widget.days)) {
      _selectedBucket = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final localizations = MaterialLocalizations.of(context);
    final aggregation = CalendarTimelineSeries.defaultAggregationFor(
      widget.range,
    );
    final series = CalendarTimelineSeries.build(
      observations: [
        for (final day in widget.days)
          (date: day.date, value: day.totalMl.toDouble()),
      ],
      range: widget.range,
      aggregation: aggregation,
      mode: TimelineBucketMode.average,
      now: widget.now,
      isPartial: widget.isPartial,
    );
    final goal = widget.goal;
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
        ? 'Weekly average on recorded days in ${widget.rangeLabel} · unrecorded weeks marked.'
        : 'Calendar timeline for ${widget.rangeLabel} · unrecorded dates marked without zero-fill.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
          showSelectedReadout: false,
          onBucketSelected: (bucket) {
            setState(() => _selectedBucket = bucket);
          },
          emptyMessage: 'No recorded hydration days in this range.',
          semanticsLabel:
              'Daily hydration history (${widget.rangeLabel}). $recordedDetails.'
              '${goalTarget == null ? '' : ' Dashed target line at ${formatStepCount(goal!.targetMl)} ml.'}',
        ),
        if (_selectedBucket case final bucket?) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            _formatHydrationBucketReadout(
              localizations: localizations,
              bucket: bucket,
              days: widget.days,
              dailyGoalMl: goal?.targetMl,
            ),
            key: const Key('progress_hydration_selected_readout'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

String _formatHydrationBucketReadout({
  required MaterialLocalizations localizations,
  required CalendarTimelineBucket bucket,
  required List<HydrationDailyAnalytics> days,
  required int? dailyGoalMl,
}) {
  final start = DateTime(
    bucket.start.year,
    bucket.start.month,
    bucket.start.day,
  );
  final dateText = bucket.isSingleDay
      ? localizations.formatMediumDate(start)
      : '${localizations.formatShortMonthDay(start)}–${localizations.formatShortMonthDay(DateTime(bucket.end.year, bucket.end.month, bucket.end.day))}';
  if (!bucket.hasData) return '$dateText · no water logged';
  final totalMl = bucket.value!.round();
  final parts = <String>[dateText, '${formatStepCount(totalMl)} ml'];
  if (bucket.isSingleDay) {
    final matchingDay = days
        .where(
          (day) =>
              day.date.year == bucket.start.year &&
              day.date.month == bucket.start.month &&
              day.date.day == bucket.start.day,
        )
        .firstOrNull;
    if (matchingDay != null) {
      parts.add(
        '${matchingDay.entryCount} ${matchingDay.entryCount == 1 ? 'entry' : 'entries'}',
      );
    }
  }
  if (dailyGoalMl != null) {
    final status = DailyProgressGoalMetric.hydration.evaluate(
      actual: bucket.value!,
      target: dailyGoalMl.toDouble(),
    );
    if (status.isAchieved) {
      final over = totalMl - dailyGoalMl;
      parts.add(
        over > 0 ? 'met · ${formatStepCount(over)} ml over target' : 'met',
      );
    } else {
      final remaining = dailyGoalMl - totalMl;
      parts.add('not met · ${formatStepCount(remaining)} ml remaining');
    }
  }
  return parts.join(' · ');
}

/// Calendar-aligned frequency chart for completed strength workouts.
class WorkoutFrequencyChartCard extends StatelessWidget {
  const WorkoutFrequencyChartCard({
    required this.summary,
    required this.range,
    required this.now,
    super.key,
  });

  final WorkoutAnalyticsSummary summary;
  final ProgressAnalyticsRange range;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final aggregation = CalendarTimelineSeries.defaultAggregationFor(range);
    final isDaily = aggregation == TimelineAggregation.daily;
    return _WorkoutTimelineChartCard(
      semanticsKey: const Key('workout_frequency_chart'),
      title: 'Workout frequency',
      subtitle: isDaily
          ? 'Completed strength sessions per day · rest days marked'
          : 'Completed strength sessions per week · rest weeks marked',
      series: CalendarTimelineSeries.build(
        observations: [
          for (final point
              in (summary.sessionFrequency.isNotEmpty
                  ? summary.sessionFrequency
                  : summary.frequency.where((p) => p.value > 0)))
            (date: point.date, value: point.value),
        ],
        range: range,
        aggregation: aggregation,
        mode: TimelineBucketMode.sum,
        now: now,
        isPartial: summary.isPartial,
      ),
      color: Theme.of(context).colorScheme.primary,
      unit: 'workouts',
      seriesLabel: 'Completed strength workouts',
      integer: true,
      missingSlotLabel: isDaily
          ? 'rest day — no session recorded'
          : 'no session recorded',
      summaryStrip: _WorkoutFrequencySummaryStrip(summary: summary),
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
    this.summaryStrip,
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
  final Widget? summaryStrip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _ChartCard(
      title: title,
      subtitle: subtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (summaryStrip case final strip?) ...[
            strip,
            const SizedBox(height: AppSpacing.sm),
          ],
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

final _rangeLabels = {
  ProgressAnalyticsRange.sevenDays: ProgressAnalyticsRange.sevenDays.label,
  ProgressAnalyticsRange.thirtyDays: ProgressAnalyticsRange.thirtyDays.label,
};

class _WorkoutFrequencySummaryStrip extends StatelessWidget {
  const _WorkoutFrequencySummaryStrip({required this.summary});

  final WorkoutAnalyticsSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final items = <(Key, String, String, bool)>[
      (
        const Key('workout_summary_completed_workouts'),
        'Completed workouts',
        '${summary.completedWorkouts}',
        false,
      ),
      (
        const Key('workout_summary_active_days'),
        'Active strength days',
        '${summary.activeWorkoutDays}',
        false,
      ),
      (
        const Key('workout_summary_average_per_week'),
        'Average per week',
        summary.averageWorkoutsPerWeek == null
            ? 'Partial'
            : '${summary.averageWorkoutsPerWeek!.toStringAsFixed(1)} workouts/week',
        summary.averageWorkoutsPerWeek == null,
      ),
    ];

    return Container(
      key: const Key('workout_frequency_summary_strip'),
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: Wrap(
        spacing: AppSpacing.lg,
        runSpacing: AppSpacing.sm,
        children: [
          for (final item in items)
            Semantics(
              container: true,
              label: '${item.$2}: ${item.$3}',
              child: ExcludeSemantics(
                child: Column(
                  key: item.$1,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.$2,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs / 2),
                    Text(
                      item.$3,
                      style: item.$4
                          ? theme.textTheme.titleMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            )
                          : AppTypography.metricCompact(theme.brightness)
                                .copyWith(color: colors.onSurface),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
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
  WorkoutFailureKind.referenceConflict =>
    'Referenced workout data changed while loading. Refresh and retry.',
  WorkoutFailureKind.conflict =>
    'Workout data changed while loading. Refresh and retry.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected =>
    'Workout analytics are temporarily unavailable. Please retry.',
};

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
