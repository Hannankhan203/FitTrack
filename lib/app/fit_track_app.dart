import 'dart:async';

import 'package:flutter/material.dart';

import '../features/cardio/domain/cardio_activity_repository.dart';
import '../features/cardio/presentation/cardio_repository_scope.dart';
import '../features/steps/data/automatic_step_sync_coordinator.dart';
import '../features/steps/data/local_daily_step_activity_store.dart';
import '../features/steps/data/local_step_checkpoint_store.dart';
import '../features/steps/data/local_step_sync_queue_store.dart';
import '../features/steps/data/local_step_tracking_preferences_store.dart';
import '../features/steps/data/method_channel_step_connectivity_source.dart';
import '../features/steps/data/method_channel_step_notification_service.dart';
import '../features/steps/data/method_channel_step_sensor_source.dart';
import '../features/steps/domain/daily_steps_repository.dart';
import '../features/steps/domain/step_checkpoint_store.dart';
import '../features/steps/domain/step_connectivity_source.dart';
import '../features/steps/domain/step_notification_service.dart';
import '../features/steps/domain/step_sensor_source.dart';
import '../features/steps/domain/step_sync_queue_store.dart';
import '../features/steps/domain/step_tracking_preferences_store.dart';
import '../features/steps/presentation/automatic_step_tracker_controller.dart';
import '../features/steps/presentation/automatic_step_tracker_scope.dart';
import '../features/steps/presentation/daily_steps_repository_scope.dart';
import '../features/steps/presentation/step_notification_content.dart';
import '../features/steps/presentation/step_notification_coordinator.dart';
import '../features/steps/presentation/step_notification_coordinator_scope.dart';
import '../features/nutrition/data/method_channel_nutrition_reminder_service.dart';
import '../features/nutrition/data/unavailable_food_repository.dart';
import '../features/nutrition/domain/food_repository.dart';
import '../features/nutrition/presentation/food_repository_scope.dart';
import '../features/nutrition/domain/meal_repository.dart';
import '../features/nutrition/domain/nutrition_goals_repository.dart';
import '../features/nutrition/domain/nutrition_reminder_repository.dart';
import '../features/nutrition/presentation/nutrition_reminder_controller.dart';
import '../features/nutrition/presentation/nutrition_reminder_scope.dart';
import '../features/hydration/data/method_channel_hydration_reminder_service.dart';
import '../features/hydration/domain/hydration_reminder_repository.dart';
import '../features/hydration/domain/hydration_repository.dart';
import '../features/hydration/presentation/hydration_reminder_controller.dart';
import '../features/hydration/presentation/hydration_reminder_scope.dart';
import '../features/hydration/presentation/hydration_repository_scope.dart';
import '../features/weight/domain/weight_repository.dart';
import '../features/weight/presentation/weight_repository_scope.dart';
import '../features/progress_photos/domain/progress_photo_repository.dart';
import '../features/progress_photos/presentation/progress_photo_repository_scope.dart';
import '../features/home/domain/home_dashboard_repository.dart';
import '../features/home/presentation/home_dashboard_repository_scope.dart';
import '../core/theme/app_theme.dart';
import '../core/constants/app_spacing.dart';
import '../features/auth/domain/auth_callback.dart';
import '../features/auth/domain/auth_repository.dart';
import '../features/auth/domain/auth_session.dart';
import '../features/auth/domain/auth_session_controller.dart';
import '../features/auth/presentation/auth_repository_scope.dart';
import '../features/auth/presentation/auth_status_card.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/auth/presentation/password_update_page.dart';
import '../features/profile/presentation/profile_repository_scope.dart';
import '../features/profile/presentation/profile_completion_gate.dart';
import '../features/account_data/domain/account_data_repository.dart';
import '../features/account_data/presentation/personal_data_repository_scope.dart';
import '../features/profile/domain/profile_data_repositories.dart';
import '../features/settings/data/appearance_preference_repository.dart';
import '../features/settings/domain/appearance_preference_repository.dart';
import '../features/settings/domain/tracking_schedule_preference.dart';
import '../features/settings/presentation/appearance_controller.dart';
import '../features/settings/presentation/appearance_controller_scope.dart';
import '../features/settings/presentation/tracking_preferences_controller.dart';
import '../features/settings/presentation/tracking_preferences_controller_scope.dart';
import '../features/workouts/data/exercise_repository.dart';
import '../features/workouts/data/local_custom_exercise_media_store.dart';
import '../features/workouts/domain/exercise_repository.dart';
import '../features/workouts/presentation/exercise_media_scope.dart';
import '../features/workouts/presentation/exercise_repository_scope.dart';
import '../features/workouts/domain/workout_repositories.dart';
import '../features/workouts/presentation/workout_repository_scope.dart';
import '../features/workout_reminders/data/method_channel_workout_reminder_service.dart';
import '../features/workout_reminders/domain/workout_reminder_repository.dart';
import '../features/workout_reminders/presentation/workout_reminder_controller.dart';
import '../features/workout_reminders/presentation/workout_reminder_scope.dart';
import '../features/motivational_notifications/data/method_channel_motivational_notification_service.dart';
import '../features/motivational_notifications/domain/motivational_notification_repository.dart';
import '../features/motivational_notifications/presentation/motivational_notification_controller.dart';
import '../features/motivational_notifications/presentation/motivational_notification_scope.dart';
import 'app_config.dart';

class FitTrackApp extends StatefulWidget {
  const FitTrackApp({
    this.authRepository,
    this.profileRepositories,
    this.exerciseRepository,
    this.exerciseMediaStore,
    this.workoutRepositories,
    this.cardioActivityRepository,
    this.dailyStepsRepository,
    this.foodRepository,
    this.mealRepository,
    this.nutritionGoalsRepository,
    this.hydrationEntryRepository,
    this.hydrationGoalRepository,
    this.weightRepositories,
    this.progressPhotoRepositories,
    this.homeDashboardRepository,
    this.sessionController,
    this.recoveryRedirectUri,
    this.signupRedirectUri,
    this.authUnavailableMessage,
    this.initialCallbackNotice,
    this.initialCallbackFlow,
    this.initialCallbackUri,
    this.onCleanCallbackUri,
    this.appearancePreferenceRepository,
    this.trackingScheduleRepository,
    this.personalDataRepository,
    this.automaticStepTrackerController,
    this.stepSensorSource,
    this.stepConnectivitySource,
    this.stepCheckpointStore,
    this.stepSyncQueueStore,
    this.stepTrackingPreferencesStore,
    this.stepNotificationService,
    this.stepNotificationCoordinator,
    this.hydrationReminderRepository,
    this.hydrationReminderController,
    this.nutritionReminderRepository,
    this.nutritionReminderController,
    this.workoutReminderRepository,
    this.workoutReminderController,
    this.motivationalNotificationRepository,
    this.motivationalNotificationController,
    super.key,
  });
  final AuthRepository? authRepository;
  final ProfileDataRepositories? profileRepositories;
  final ExerciseRepository? exerciseRepository;
  final LocalCustomExerciseMediaStore? exerciseMediaStore;
  final WorkoutRepositories? workoutRepositories;
  final CardioActivityRepository? cardioActivityRepository;
  final DailyStepsRepository? dailyStepsRepository;
  final FoodRepository? foodRepository;
  final MealRepository? mealRepository;
  final NutritionGoalsRepository? nutritionGoalsRepository;
  final HydrationEntryRepository? hydrationEntryRepository;
  final HydrationGoalRepository? hydrationGoalRepository;
  final WeightRepositories? weightRepositories;
  final ProgressPhotoRepositories? progressPhotoRepositories;
  final HomeDashboardRepository? homeDashboardRepository;
  final AuthSessionController? sessionController;
  final String? recoveryRedirectUri;
  final String? signupRedirectUri;
  final String? authUnavailableMessage;
  final AuthCallbackNotice? initialCallbackNotice;
  final AuthCallbackFlow? initialCallbackFlow;
  final Uri? initialCallbackUri;
  final bool Function(Uri uri)? onCleanCallbackUri;
  final AppearancePreferenceRepository? appearancePreferenceRepository;
  final TrackingSchedulePreferencesRepository? trackingScheduleRepository;
  final PersonalDataRepository? personalDataRepository;
  final AutomaticStepTrackerController? automaticStepTrackerController;
  final StepSensorSource? stepSensorSource;
  final StepConnectivitySource? stepConnectivitySource;
  final StepCheckpointStore? stepCheckpointStore;
  final StepSyncQueueStore? stepSyncQueueStore;
  final StepTrackingPreferencesStore? stepTrackingPreferencesStore;
  final StepNotificationService? stepNotificationService;
  final StepNotificationCoordinator? stepNotificationCoordinator;
  final HydrationReminderRepository? hydrationReminderRepository;
  final HydrationReminderController? hydrationReminderController;
  final NutritionReminderRepository? nutritionReminderRepository;
  final NutritionReminderController? nutritionReminderController;
  final WorkoutReminderRepository? workoutReminderRepository;
  final WorkoutReminderController? workoutReminderController;
  final MotivationalNotificationRepository? motivationalNotificationRepository;
  final MotivationalNotificationController? motivationalNotificationController;
  @override
  State<FitTrackApp> createState() => _FitTrackAppState();
}

class _FitTrackAppState extends State<FitTrackApp> with WidgetsBindingObserver {
  late final AuthSessionController _controller =
      widget.sessionController ??
      AuthSessionController(
        widget.authRepository,
        initialCallbackNotice: widget.initialCallbackNotice,
        initialCallbackFlow: widget.initialCallbackFlow,
        initialCallbackUri: widget.initialCallbackUri,
        onCleanCallbackUri: widget.onCleanCallbackUri,
      );
  late final ExerciseRepository _exerciseRepository =
      widget.exerciseRepository ?? const LocalExerciseRepository();
  late final LocalCustomExerciseMediaStore _exerciseMediaStore =
      widget.exerciseMediaStore ??
      (_exerciseRepository is LocalExerciseRepository
          ? _exerciseRepository.customMediaStore
          : null) ??
      LocalCustomExerciseMediaStore();
  late final AppearanceController _appearanceController = AppearanceController(
    widget.appearancePreferenceRepository ??
        LocalAppearancePreferenceRepository(SharedPreferencesAppearanceStore()),
  );
  late final TrackingPreferencesController? _trackingPreferencesController =
      widget.trackingScheduleRepository == null
      ? null
      : TrackingPreferencesController(widget.trackingScheduleRepository!);
  late final StepNotificationMetricsController?
  _stepNotificationMetricsController =
      _createStepNotificationMetricsController();
  late final AutomaticStepTrackerController? _automaticStepTrackerController =
      _createAutomaticStepTrackerController();
  StepNotificationCoordinator? _stepNotificationCoordinator;
  late final HydrationReminderController? _hydrationReminderController =
      _createHydrationReminderController();
  late final NutritionReminderController? _nutritionReminderController =
      _createNutritionReminderController();
  late final WorkoutReminderController? _workoutReminderController =
      _createWorkoutReminderController();
  late final MotivationalNotificationController?
  _motivationalNotificationController =
      _createMotivationalNotificationController();
  bool get _ownsController => widget.sessionController == null;
  bool get _ownsStepTrackerController =>
      widget.automaticStepTrackerController == null &&
      _automaticStepTrackerController != null;
  bool get _ownsStepNotificationCoordinator =>
      widget.stepNotificationCoordinator == null &&
      _stepNotificationCoordinator != null;
  bool get _ownsHydrationReminderController =>
      widget.hydrationReminderController == null &&
      _hydrationReminderController != null;
  bool get _ownsNutritionReminderController =>
      widget.nutritionReminderController == null &&
      _nutritionReminderController != null;
  bool get _ownsWorkoutReminderController =>
      widget.workoutReminderController == null &&
      _workoutReminderController != null;
  bool get _ownsMotivationalNotificationController =>
      widget.motivationalNotificationController == null &&
      _motivationalNotificationController != null;

  StepNotificationMetricsController?
  _createStepNotificationMetricsController() {
    if (widget.dailyStepsRepository == null &&
        widget.automaticStepTrackerController == null &&
        widget.stepNotificationCoordinator == null) {
      return null;
    }
    return StepNotificationMetricsController(
      profileRepositories: widget.profileRepositories,
      weightRepositories: widget.weightRepositories,
      dailyStepsRepository: widget.dailyStepsRepository,
    );
  }

  AutomaticStepTrackerController? _createAutomaticStepTrackerController() {
    if (widget.automaticStepTrackerController != null) {
      return widget.automaticStepTrackerController;
    }
    final stepsRepository = widget.dailyStepsRepository;
    if (stepsRepository == null) return null;
    final checkpointStore =
        widget.stepCheckpointStore ?? LocalStepCheckpointStore();
    final syncQueueStore =
        widget.stepSyncQueueStore ?? LocalStepSyncQueueStore();
    return AutomaticStepTrackerController(
      sensorSource: widget.stepSensorSource ?? MethodChannelStepSensorSource(),
      connectivitySource:
          widget.stepConnectivitySource ??
          MethodChannelStepConnectivitySource(),
      preferencesStore:
          widget.stepTrackingPreferencesStore ??
          LocalStepTrackingPreferencesStore(),
      syncCoordinator: AutomaticStepSyncCoordinator(
        repository: stepsRepository,
        checkpointStore: checkpointStore,
        syncQueueStore: syncQueueStore,
      ),
      activityStore: LocalDailyStepActivityStore(),
      metricsController: _stepNotificationMetricsController,
    );
  }

  StepNotificationCoordinator? _createStepNotificationCoordinator() {
    if (widget.stepNotificationCoordinator != null) {
      return widget.stepNotificationCoordinator;
    }
    final tracker = _automaticStepTrackerController;
    if (tracker == null) return null;
    final service =
        widget.stepNotificationService ??
        MethodChannelStepNotificationService();
    return StepNotificationCoordinator(
      tracker: tracker,
      notificationService: service,
      metricsController: _stepNotificationMetricsController,
    );
  }

  HydrationReminderController? _createHydrationReminderController() {
    if (widget.hydrationReminderController != null) {
      return widget.hydrationReminderController;
    }
    if (widget.hydrationReminderRepository == null &&
        widget.hydrationEntryRepository == null &&
        widget.hydrationGoalRepository == null) {
      return null;
    }
    return HydrationReminderController(
      reminderRepository:
          widget.hydrationReminderRepository ??
          MethodChannelHydrationReminderService(),
      entryRepository: widget.hydrationEntryRepository,
      goalRepository: widget.hydrationGoalRepository,
    );
  }

  NutritionReminderController? _createNutritionReminderController() {
    if (widget.nutritionReminderController != null) {
      return widget.nutritionReminderController;
    }
    if (widget.nutritionReminderRepository == null &&
        widget.mealRepository == null &&
        widget.nutritionGoalsRepository == null &&
        widget.foodRepository == null) {
      return null;
    }
    return NutritionReminderController(
      repository:
          widget.nutritionReminderRepository ??
          MethodChannelNutritionReminderService(),
    );
  }

  WorkoutReminderController? _createWorkoutReminderController() {
    if (widget.workoutReminderController != null) {
      return widget.workoutReminderController;
    }
    if (widget.workoutReminderRepository == null &&
        widget.workoutRepositories == null &&
        widget.cardioActivityRepository == null &&
        widget.trackingScheduleRepository == null) {
      return null;
    }
    final sessions = widget.workoutRepositories?.sessions;
    final workoutHistory = sessions is WorkoutHistoryRepository
        ? sessions as WorkoutHistoryRepository
        : null;
    return WorkoutReminderController(
      repository:
          widget.workoutReminderRepository ??
          MethodChannelWorkoutReminderService(),
      workoutHistoryRepository: workoutHistory,
      cardioRepository: widget.cardioActivityRepository,
    );
  }

  MotivationalNotificationController?
  _createMotivationalNotificationController() {
    if (widget.motivationalNotificationController != null) {
      return widget.motivationalNotificationController;
    }
    return MotivationalNotificationController(
      repository:
          widget.motivationalNotificationRepository ??
          MethodChannelMotivationalNotificationService(),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_handleAuthSessionChangedForMetrics);
    _controller.start();
    _stepNotificationCoordinator = _createStepNotificationCoordinator();
    _automaticStepTrackerController?.bindAuthController(_controller);
    _hydrationReminderController?.bindAuthController(_controller);
    unawaited(_hydrationReminderController?.startDestinationListening());
    _nutritionReminderController?.bindAuthController(_controller);
    unawaited(_nutritionReminderController?.startDestinationListening());
    _workoutReminderController?.bindAuthController(_controller);
    if (_trackingPreferencesController != null) {
      _workoutReminderController?.bindTrackingPreferencesController(
        _trackingPreferencesController,
      );
    }
    unawaited(_workoutReminderController?.startDestinationListening());
    _motivationalNotificationController?.bindAuthController(_controller);
    unawaited(_motivationalNotificationController?.startDestinationListening());
    _handleAuthSessionChangedForMetrics();
    _appearanceController.load();
    _trackingPreferencesController?.load();
  }

  void _handleAuthSessionChangedForMetrics() {
    if (_ownsStepTrackerController) return;
    final metricsController = _stepNotificationMetricsController;
    if (metricsController == null) return;
    final hasSessionIdentity =
        _controller.status == AuthSessionStatus.authenticated ||
        (_controller.status == AuthSessionStatus.unavailable &&
            _controller.userId != null);
    final owner = hasSessionIdentity ? _controller.userId : null;
    unawaited(metricsController.syncOwner(owner));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_hydrationReminderController?.handleAppResumed());
      unawaited(_nutritionReminderController?.handleAppResumed());
      unawaited(_workoutReminderController?.handleAppResumed());
      unawaited(_motivationalNotificationController?.handleAppResumed());
    }
    final stepTracker = _automaticStepTrackerController;
    final notificationCoordinator = _stepNotificationCoordinator;
    if (stepTracker == null) return;
    if (state == AppLifecycleState.resumed && notificationCoordinator != null) {
      unawaited(notificationCoordinator.refreshPermission());
      if (!_ownsStepTrackerController) {
        unawaited(notificationCoordinator.refreshMetrics());
      }
    }
    unawaited(stepTracker.handleAppLifecycleState(state));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_handleAuthSessionChangedForMetrics);
    if (_ownsHydrationReminderController) {
      _hydrationReminderController?.dispose();
    }
    if (_ownsNutritionReminderController) {
      _nutritionReminderController?.dispose();
    }
    if (_ownsWorkoutReminderController) {
      _workoutReminderController?.dispose();
    }
    if (_ownsMotivationalNotificationController) {
      _motivationalNotificationController?.dispose();
    }
    if (_ownsStepNotificationCoordinator) {
      _stepNotificationCoordinator?.dispose();
    }
    if (_ownsStepTrackerController) {
      _automaticStepTrackerController?.dispose();
    }
    _stepNotificationMetricsController?.dispose();
    widget.homeDashboardRepository?.dispose();
    final personalData = widget.personalDataRepository;
    if (personalData is DisposablePersonalDataRepository) {
      unawaited(personalData.dispose());
    }
    _appearanceController.dispose();
    _trackingPreferencesController?.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HomeDashboardRepositoryScope(
    repository: widget.homeDashboardRepository,
    child: ProgressPhotoRepositoryScope(
      repositories: widget.progressPhotoRepositories,
      child: WeightRepositoryScope(
        repositories: widget.weightRepositories,
        child: HydrationRepositoryScope(
          entries: widget.hydrationEntryRepository,
          goals: widget.hydrationGoalRepository,
          child: CardioRepositoryScope(
            repository: widget.cardioActivityRepository,
            child: FoodRepositoryScope(
              repository:
                  widget.foodRepository ?? const UnavailableFoodRepository(),
              mealRepository: widget.mealRepository,
              nutritionGoalsRepository: widget.nutritionGoalsRepository,
              child: DailyStepsRepositoryScope(
                repository: widget.dailyStepsRepository,
                child: WorkoutRepositoryScope(
                  repositories: widget.workoutRepositories,
                  child: ExerciseRepositoryScope(
                    repository: _exerciseRepository,
                    child: ExerciseMediaScope(
                      mediaStore: _exerciseMediaStore,
                      activeUserIdProvider: () => _controller.userId,
                      child: ProfileRepositoryScope(
                        repositories: widget.profileRepositories,
                        child: PersonalDataRepositoryScope(
                          repository: widget.personalDataRepository,
                          child: AuthRepositoryScope(
                            repository: widget.authRepository,
                            sessionController: _controller,
                            recoveryRedirectUri: widget.recoveryRedirectUri,
                            signupRedirectUri: widget.signupRedirectUri,
                            unavailableMessage: widget.authUnavailableMessage,
                            child: AppearanceControllerScope(
                              controller: _appearanceController,
                              child: _maybeAutomaticStepTrackerScope(
                                controller: _automaticStepTrackerController,
                                child: _maybeStepNotificationCoordinatorScope(
                                  coordinator: _stepNotificationCoordinator,
                                  child: _maybeHydrationReminderScope(
                                    controller: _hydrationReminderController,
                                    child: _maybeNutritionReminderScope(
                                      controller: _nutritionReminderController,
                                      child: _maybeWorkoutReminderScope(
                                        controller: _workoutReminderController,
                                        child: _maybeMotivationalNotificationScope(
                                          controller:
                                              _motivationalNotificationController,
                                          child: _maybeTrackingPreferencesScope(
                                            controller:
                                                _trackingPreferencesController,
                                            child: AnimatedBuilder(
                                              animation: _appearanceController,
                                              builder: (context, _) => AnimatedBuilder(
                                                animation: _controller,
                                                builder: (context, _) => MaterialApp(
                                                  key: ValueKey(
                                                    _controller.generation,
                                                  ),
                                                  title: AppConfig.appName,
                                                  debugShowCheckedModeBanner:
                                                      false,
                                                  theme: AppTheme.light,
                                                  darkTheme: AppTheme.dark,
                                                  themeMode:
                                                      _appearanceController
                                                          .themeMode,
                                                  home:
                                                      _appearanceController
                                                          .initialized
                                                      ? const _AuthGate()
                                                      : const _AppearanceLoadingPage(),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _maybeAutomaticStepTrackerScope({
    required AutomaticStepTrackerController? controller,
    required Widget child,
  }) => controller == null
      ? child
      : AutomaticStepTrackerScope(controller: controller, child: child);

  Widget _maybeStepNotificationCoordinatorScope({
    required StepNotificationCoordinator? coordinator,
    required Widget child,
  }) => coordinator == null
      ? child
      : StepNotificationCoordinatorScope(
          coordinator: coordinator,
          child: child,
        );

  Widget _maybeHydrationReminderScope({
    required HydrationReminderController? controller,
    required Widget child,
  }) => controller == null
      ? child
      : HydrationReminderScope(controller: controller, child: child);

  Widget _maybeNutritionReminderScope({
    required NutritionReminderController? controller,
    required Widget child,
  }) => controller == null
      ? child
      : NutritionReminderScope(controller: controller, child: child);

  Widget _maybeWorkoutReminderScope({
    required WorkoutReminderController? controller,
    required Widget child,
  }) => controller == null
      ? child
      : WorkoutReminderScope(controller: controller, child: child);

  Widget _maybeMotivationalNotificationScope({
    required MotivationalNotificationController? controller,
    required Widget child,
  }) => controller == null
      ? child
      : MotivationalNotificationScope(controller: controller, child: child);

  Widget _maybeTrackingPreferencesScope({
    required TrackingPreferencesController? controller,
    required Widget child,
  }) => controller == null
      ? child
      : TrackingPreferencesControllerScope(
          controller: controller,
          child: child,
        );
}

class _AppearanceLoadingPage extends StatelessWidget {
  const _AppearanceLoadingPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Semantics(
        label: 'Loading appearance preference',
        child: const CircularProgressIndicator(),
      ),
    ),
  );
}

class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  AuthSessionController? _controller;
  AuthSessionStatus? _lastStatus;
  String? _lastUserId;
  bool _popScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextController = AuthRepositoryScope.maybeControllerOf(context);
    if (!identical(_controller, nextController)) {
      _controller?.removeListener(_handleAuthChange);
      _controller = nextController;
      _lastStatus = nextController?.status;
      _lastUserId = nextController?.userId;
      _controller?.addListener(_handleAuthChange);
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_handleAuthChange);
    super.dispose();
  }

  void _handleAuthChange() {
    final controller = _controller;
    if (controller == null) return;
    final nextStatus = controller.status;
    final nextUserId = controller.userId;
    final previousStatus = _lastStatus;
    final previousUserId = _lastUserId;
    _lastStatus = nextStatus;
    _lastUserId = nextUserId;
    if (previousStatus == null) return;
    final identityChanged =
        previousUserId != null &&
        nextUserId != null &&
        previousUserId != nextUserId;
    if (previousStatus == nextStatus && !identityChanged) return;
    final preserveAuthenticatedOnUnavailable =
        nextStatus == AuthSessionStatus.unavailable && nextUserId != null;
    final shouldPop =
        identityChanged ||
        switch (nextStatus) {
          AuthSessionStatus.passwordRecovery ||
          AuthSessionStatus.recoveryUnavailable ||
          AuthSessionStatus.unauthenticated =>
            previousStatus != AuthSessionStatus.initializing,
          AuthSessionStatus.unavailable =>
            !preserveAuthenticatedOnUnavailable &&
                previousStatus != AuthSessionStatus.initializing,
          AuthSessionStatus.initializing ||
          AuthSessionStatus.authenticated => false,
        };
    if (shouldPop && !_popScheduled) {
      _popScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _popScheduled = false;
        if (!mounted) return;
        Navigator.maybeOf(context)?.popUntil((route) => route.isFirst);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return const LoginPage();
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final showAuthenticatedShell =
            controller.status == AuthSessionStatus.authenticated ||
            (controller.status == AuthSessionStatus.unavailable &&
                controller.userId != null);
        final content = showAuthenticatedShell
            ? _AuthenticatedWithCallbackBanner(
                notice: controller.callbackNotice,
                onDismissNotice: controller.clearCallbackNotice,
                child: ProfileCompletionGate(
                  key: ValueKey('profile_gate_${controller.userId ?? ''}'),
                  repositories: ProfileRepositoryScope.maybeOf(context),
                  sessionController: controller,
                ),
              )
            : switch (controller.status) {
                AuthSessionStatus.initializing => const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                ),
                AuthSessionStatus.passwordRecovery =>
                  const PasswordUpdatePage(),
                AuthSessionStatus.recoveryUnavailable =>
                  const PasswordRecoveryUnavailablePage(),
                AuthSessionStatus.unauthenticated ||
                AuthSessionStatus.unavailable => const LoginPage(),
                AuthSessionStatus.authenticated => const SizedBox.shrink(),
              };
        return Stack(
          children: [
            content,
            if (controller.signOutInProgress) ...[
              const Positioned.fill(
                child: ModalBarrier(
                  dismissible: false,
                  color: Color(0x66000000),
                ),
              ),
              Center(
                child: Semantics(
                  label: 'Signing out',
                  child: const CircularProgressIndicator(),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _AuthenticatedWithCallbackBanner extends StatelessWidget {
  const _AuthenticatedWithCallbackBanner({
    required this.notice,
    required this.onDismissNotice,
    required this.child,
  });

  final AuthCallbackNotice? notice;
  final VoidCallback onDismissNotice;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final activeNotice = notice;
    if (activeNotice == null || !activeNotice.isSuccess) {
      return child;
    }
    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              child: AuthStatusCard(
                key: const Key('auth_callback_success_notice'),
                tone: AuthStatusTone.success,
                icon: Icons.mark_email_read_outlined,
                title: activeNotice.title,
                message: activeNotice.message,
                liveRegion: true,
                trailing: IconButton(
                  key: const Key('auth_callback_success_dismiss'),
                  tooltip: 'Dismiss notice',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onDismissNotice,
                ),
              ),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}
