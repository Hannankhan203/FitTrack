import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_iconography.dart';
import '../../features/auth/domain/auth_session.dart';
import '../../features/auth/presentation/auth_repository_scope.dart';
import '../../features/workouts/domain/exercise.dart';
import '../../features/workouts/presentation/exercise_details_page.dart';
import '../../features/home/presentation/home_page.dart';
import '../../features/home/presentation/home_dashboard_repository_scope.dart';
import '../../features/hydration/data/method_channel_hydration_reminder_service.dart';
import '../../features/hydration/presentation/hydration_page.dart';
import '../../features/hydration/presentation/hydration_reminder_controller.dart';
import '../../features/hydration/presentation/hydration_reminder_scope.dart';
import '../../features/nutrition/data/method_channel_nutrition_reminder_service.dart';
import '../../features/nutrition/domain/meal_entry.dart';
import '../../features/nutrition/domain/nutrition_reminder_settings.dart';
import '../../features/nutrition/presentation/nutrition_page.dart';
import '../../features/nutrition/presentation/nutrition_reminder_controller.dart';
import '../../features/nutrition/presentation/nutrition_reminder_scope.dart';
import '../../features/profile/presentation/profile_page.dart';
import '../../features/progress/presentation/progress_page.dart';
import '../../features/settings/presentation/settings_page.dart';
import '../../features/steps/data/method_channel_step_notification_service.dart';
import '../../features/steps/presentation/automatic_step_tracker_scope.dart';
import '../../features/steps/presentation/daily_steps_page.dart';
import '../../features/steps/presentation/daily_steps_repository_scope.dart';
import '../../features/workouts/presentation/workouts_page.dart';
import '../../features/workout_reminders/data/method_channel_workout_reminder_service.dart';
import '../../features/workout_reminders/domain/workout_reminder_settings.dart';
import '../../features/workout_reminders/presentation/workout_reminder_controller.dart';
import '../../features/workout_reminders/presentation/workout_reminder_scope.dart';
import '../../features/motivational_notifications/data/method_channel_motivational_notification_service.dart';
import '../../features/motivational_notifications/domain/motivational_notification_settings.dart';
import '../../features/motivational_notifications/presentation/motivational_notification_controller.dart';
import '../../features/motivational_notifications/presentation/motivational_notification_scope.dart';
import '../../features/motivational_notifications/presentation/motivational_notification_settings_page.dart';
import '../../shared/widgets/fit_track_logo_mark.dart';

/// Provides the persistent five-destination navigation shell for FitTrack.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  final List<int> _refreshVersions = List<int>.filled(5, 0);
  bool _wasBackgrounded = false;
  bool _dailyStepsRouteOpen = false;
  bool _hydrationRouteOpen = false;
  bool _motivationalRouteOpen = false;
  bool _hydrationNavigationScheduled = false;
  bool _nutritionNavigationScheduled = false;
  bool _workoutNavigationScheduled = false;
  bool _motivationalNavigationScheduled = false;
  int _nutritionNavigationRequestId = 0;
  int? _nutritionRequestedSection;
  MealType? _nutritionRequestedMealType;
  final MethodChannelStepNotificationService _notificationDestinationChannel =
      MethodChannelStepNotificationService();
  HydrationReminderController? _hydrationController;
  MethodChannelHydrationReminderService? _fallbackHydrationDestinationChannel;
  NutritionReminderController? _nutritionController;
  MethodChannelNutritionReminderService? _fallbackNutritionDestinationChannel;
  WorkoutReminderController? _workoutReminderController;
  MethodChannelWorkoutReminderService? _fallbackWorkoutDestinationChannel;
  MotivationalNotificationController? _motivationalNotificationController;
  MethodChannelMotivationalNotificationService?
  _fallbackMotivationalDestinationChannel;

  static const _destinations =
      <({String label, IconData icon, IconData selectedIcon})>[
        (
          label: 'Home',
          icon: Icons.home_outlined,
          selectedIcon: Icons.home_rounded,
        ),
        (
          label: 'Workouts',
          icon: Icons.fitness_center_outlined,
          selectedIcon: Icons.fitness_center_rounded,
        ),
        (
          label: 'Nutrition',
          icon: Icons.restaurant_outlined,
          selectedIcon: Icons.restaurant_rounded,
        ),
        (
          label: 'Progress',
          icon: Icons.show_chart_outlined,
          selectedIcon: Icons.show_chart_rounded,
        ),
        (
          label: 'Profile',
          icon: Icons.person_outline_rounded,
          selectedIcon: Icons.person_rounded,
        ),
      ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _notificationDestinationChannel.setDestinationHandler(
      _handleNotificationDestination,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumePendingNotificationDestination();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextHydration = HydrationReminderScope.maybeOf(context);
    if (!identical(_hydrationController, nextHydration)) {
      _hydrationController?.removeListener(_handleHydrationControllerChanged);
      _hydrationController = nextHydration;
      if (nextHydration != null) {
        _fallbackHydrationDestinationChannel?.setDestinationHandler(null);
        nextHydration.addListener(_handleHydrationControllerChanged);
        unawaited(nextHydration.startDestinationListening());
      } else {
        final channel = _fallbackHydrationDestinationChannel ??=
            MethodChannelHydrationReminderService();
        channel.setDestinationHandler(_handleFallbackHydrationDestination);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _consumeFallbackPendingHydrationDestination();
        });
      }
    }
    if (_hydrationController != null) {
      _schedulePendingHydrationCheck();
    }
    final nextNutrition = NutritionReminderScope.maybeOf(context);
    if (!identical(_nutritionController, nextNutrition)) {
      _nutritionController?.removeListener(_handleNutritionControllerChanged);
      _nutritionController = nextNutrition;
      if (nextNutrition != null) {
        _fallbackNutritionDestinationChannel?.setDestinationHandler(null);
        nextNutrition.addListener(_handleNutritionControllerChanged);
        unawaited(nextNutrition.startDestinationListening());
      } else {
        final channel = _fallbackNutritionDestinationChannel ??=
            MethodChannelNutritionReminderService();
        channel.setDestinationHandler(_handleFallbackNutritionDestination);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _consumeFallbackPendingNutritionDestination();
        });
      }
    }
    if (_nutritionController != null) {
      _schedulePendingNutritionCheck();
    }
    final nextWorkout = WorkoutReminderScope.maybeOf(context);
    if (!identical(_workoutReminderController, nextWorkout)) {
      _workoutReminderController?.removeListener(
        _handleWorkoutReminderControllerChanged,
      );
      _workoutReminderController = nextWorkout;
      if (nextWorkout != null) {
        _fallbackWorkoutDestinationChannel?.setDestinationHandler(null);
        nextWorkout.addListener(_handleWorkoutReminderControllerChanged);
        unawaited(nextWorkout.startDestinationListening());
      } else {
        final channel = _fallbackWorkoutDestinationChannel ??=
            MethodChannelWorkoutReminderService();
        channel.setDestinationHandler(_handleFallbackWorkoutDestination);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _consumeFallbackPendingWorkoutDestination();
        });
      }
    }
    if (_workoutReminderController != null) {
      _schedulePendingWorkoutCheck();
    }
    final nextMotivational = MotivationalNotificationScope.maybeOf(context);
    if (!identical(_motivationalNotificationController, nextMotivational)) {
      _motivationalNotificationController?.removeListener(
        _handleMotivationalControllerChanged,
      );
      _motivationalNotificationController = nextMotivational;
      if (nextMotivational != null) {
        _fallbackMotivationalDestinationChannel?.setDestinationHandler(null);
        nextMotivational.addListener(_handleMotivationalControllerChanged);
        unawaited(nextMotivational.startDestinationListening());
      } else {
        final channel = _fallbackMotivationalDestinationChannel ??=
            MethodChannelMotivationalNotificationService();
        channel.setDestinationHandler(_handleFallbackMotivationalDestination);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _consumeFallbackPendingMotivationalDestination();
        });
      }
    }
    if (_motivationalNotificationController != null) {
      _schedulePendingMotivationalCheck();
    }
  }

  @override
  void dispose() {
    _hydrationController?.removeListener(_handleHydrationControllerChanged);
    _fallbackHydrationDestinationChannel?.setDestinationHandler(null);
    _nutritionController?.removeListener(_handleNutritionControllerChanged);
    _fallbackNutritionDestinationChannel?.setDestinationHandler(null);
    _workoutReminderController?.removeListener(
      _handleWorkoutReminderControllerChanged,
    );
    _fallbackWorkoutDestinationChannel?.setDestinationHandler(null);
    _motivationalNotificationController?.removeListener(
      _handleMotivationalControllerChanged,
    );
    _fallbackMotivationalDestinationChannel?.setDestinationHandler(null);
    _notificationDestinationChannel.setDestinationHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _consumePendingNotificationDestination() async {
    final destination = await _notificationDestinationChannel
        .consumePendingDestination();
    if (!mounted || destination == null) return;
    _handleNotificationDestination(destination);
  }

  void _handleNotificationDestination(String destination) {
    if (!mounted ||
        destination !=
            MethodChannelStepNotificationService.destinationDailySteps ||
        _dailyStepsRouteOpen) {
      return;
    }
    _openDailyStepsFromNotification();
  }

  Future<void> _openDailyStepsFromNotification() async {
    if (!mounted || _dailyStepsRouteOpen) return;
    _dailyStepsRouteOpen = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'daily_steps'),
          builder: (_) => DailyStepsPage(
            repository: DailyStepsRepositoryScope.maybeOf(context),
            trackingController: AutomaticStepTrackerScope.maybeOf(context),
          ),
        ),
      );
    } finally {
      _dailyStepsRouteOpen = false;
    }
  }

  void _handleHydrationControllerChanged() {
    _schedulePendingHydrationCheck();
  }

  void _schedulePendingHydrationCheck() {
    if (!mounted || _hydrationNavigationScheduled) return;
    final controller = _hydrationController;
    if (controller == null || controller.pendingDestination == null) return;
    _hydrationNavigationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _hydrationNavigationScheduled = false;
      if (!mounted) return;
      _tryOpenPendingHydrationFromController();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _tryOpenPendingHydrationFromController() {
    final controller = _hydrationController;
    if (!mounted || controller == null) return;
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    if (_hydrationRouteOpen || controller.isHydrationPageOpen) {
      controller.clearPendingDestination();
      return;
    }
    final destination = controller.takePendingDestinationIfReady(
      expectedOwnerUserId: auth?.userId,
    );
    if (destination !=
        MethodChannelHydrationReminderService.destinationHydration) {
      return;
    }
    unawaited(_openHydrationFromNotification());
  }

  Future<void> _consumeFallbackPendingHydrationDestination() async {
    if (_hydrationController != null) return;
    final channel = _fallbackHydrationDestinationChannel;
    if (channel == null) return;
    final destination = await channel.consumePendingDestination();
    if (!mounted || _hydrationController != null || destination == null) {
      return;
    }
    _handleFallbackHydrationDestination(destination);
  }

  void _handleFallbackHydrationDestination(String destination) {
    if (!mounted || _hydrationController != null) return;
    if (destination.trim() !=
        MethodChannelHydrationReminderService.destinationHydration) {
      return;
    }
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    if (_hydrationRouteOpen) return;
    unawaited(_openHydrationFromNotification());
  }

  Future<void> _openHydrationFromNotification() async {
    if (!mounted ||
        _hydrationRouteOpen ||
        (_hydrationController?.isHydrationPageOpen ?? false)) {
      return;
    }
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    _hydrationRouteOpen = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'hydration'),
          builder: (_) => const HydrationPage(),
        ),
      );
    } finally {
      _hydrationRouteOpen = false;
    }
  }

  void _handleNutritionControllerChanged() {
    _schedulePendingNutritionCheck();
  }

  void _schedulePendingNutritionCheck() {
    if (!mounted || _nutritionNavigationScheduled) return;
    final controller = _nutritionController;
    if (controller == null || controller.pendingDestination == null) return;
    _nutritionNavigationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _nutritionNavigationScheduled = false;
      if (!mounted) return;
      _tryOpenPendingNutritionFromController();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _tryOpenPendingNutritionFromController() {
    final controller = _nutritionController;
    if (!mounted || controller == null) return;
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    final destination = controller.takePendingDestinationIfReady(
      expectedOwnerUserId: auth?.userId,
    );
    if (destination == null || !destination.isNutrition) {
      return;
    }
    _openNutritionMealsFromNotification(destination);
  }

  Future<void> _consumeFallbackPendingNutritionDestination() async {
    if (_nutritionController != null) return;
    final channel = _fallbackNutritionDestinationChannel;
    if (channel == null) return;
    final destination = await channel.consumePendingDestination();
    if (!mounted || _nutritionController != null || destination == null) {
      return;
    }
    _handleFallbackNutritionDestination(destination);
  }

  void _handleFallbackNutritionDestination(
    NutritionNotificationDestination destination,
  ) {
    if (!mounted || _nutritionController != null || !destination.isNutrition) {
      return;
    }
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    _openNutritionMealsFromNotification(destination);
  }

  void _openNutritionMealsFromNotification(
    NutritionNotificationDestination destination,
  ) {
    if (!mounted || !destination.isNutrition) return;
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    Navigator.maybeOf(context)?.popUntil((route) => route.isFirst);
    setState(() {
      _selectedIndex = 2;
      _refreshVersions[2]++;
      _nutritionNavigationRequestId++;
      _nutritionRequestedSection = 2;
      _nutritionRequestedMealType = destination.mealType;
    });
  }

  void _handleWorkoutReminderControllerChanged() {
    _schedulePendingWorkoutCheck();
  }

  void _schedulePendingWorkoutCheck() {
    if (!mounted || _workoutNavigationScheduled) return;
    final controller = _workoutReminderController;
    if (controller == null || controller.pendingDestination == null) return;
    _workoutNavigationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _workoutNavigationScheduled = false;
      if (!mounted) return;
      _tryOpenPendingWorkoutFromController();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _tryOpenPendingWorkoutFromController() {
    final controller = _workoutReminderController;
    if (!mounted || controller == null) return;
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    final destination = controller.takePendingDestinationIfReady(
      expectedOwnerUserId: auth?.userId,
    );
    if (destination == null || !destination.isWorkouts) {
      return;
    }
    _openWorkoutsFromNotification(destination);
  }

  Future<void> _consumeFallbackPendingWorkoutDestination() async {
    if (_workoutReminderController != null) return;
    final channel = _fallbackWorkoutDestinationChannel;
    if (channel == null) return;
    final destination = await channel.consumePendingDestination();
    if (!mounted || _workoutReminderController != null || destination == null) {
      return;
    }
    _handleFallbackWorkoutDestination(destination);
  }

  void _handleFallbackWorkoutDestination(
    WorkoutNotificationDestination destination,
  ) {
    if (!mounted ||
        _workoutReminderController != null ||
        !destination.isWorkouts) {
      return;
    }
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    _openWorkoutsFromNotification(destination);
  }

  void _openWorkoutsFromNotification(
    WorkoutNotificationDestination destination,
  ) {
    if (!mounted || !destination.isWorkouts) return;
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    Navigator.maybeOf(context)?.popUntil((route) => route.isFirst);
    setState(() {
      _selectedIndex = 1;
      _refreshVersions[1]++;
    });
  }

  void _handleMotivationalControllerChanged() {
    _schedulePendingMotivationalCheck();
  }

  void _schedulePendingMotivationalCheck() {
    if (!mounted || _motivationalNavigationScheduled) return;
    final controller = _motivationalNotificationController;
    if (controller == null || controller.pendingDestination == null) return;
    _motivationalNavigationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _motivationalNavigationScheduled = false;
      if (!mounted) return;
      _tryOpenPendingMotivationalFromController();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _tryOpenPendingMotivationalFromController() {
    final controller = _motivationalNotificationController;
    if (!mounted || controller == null) return;
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    if (_motivationalRouteOpen || controller.isSettingsPageOpen) {
      controller.clearPendingDestination();
      return;
    }
    final destination = controller.takePendingDestinationIfReady(
      expectedOwnerUserId: auth?.userId,
    );
    if (destination == null || !destination.isMotivation) {
      return;
    }
    _openMotivationFromNotification(destination);
  }

  Future<void> _consumeFallbackPendingMotivationalDestination() async {
    if (_motivationalNotificationController != null) return;
    final channel = _fallbackMotivationalDestinationChannel;
    if (channel == null) return;
    final destination = await channel.consumePendingDestination();
    if (!mounted ||
        _motivationalNotificationController != null ||
        destination == null) {
      return;
    }
    _handleFallbackMotivationalDestination(destination);
  }

  void _handleFallbackMotivationalDestination(
    MotivationalNotificationDestination destination,
  ) {
    if (!mounted ||
        _motivationalNotificationController != null ||
        !destination.isMotivation) {
      return;
    }
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    _openMotivationFromNotification(destination);
  }

  void _openMotivationFromNotification(
    MotivationalNotificationDestination destination,
  ) {
    if (!mounted ||
        !destination.isMotivation ||
        _motivationalRouteOpen ||
        (_motivationalNotificationController?.isSettingsPageOpen ?? false)) {
      return;
    }
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    unawaited(_pushMotivationalSettingsFromNotification());
  }

  Future<void> _pushMotivationalSettingsFromNotification() async {
    if (!mounted ||
        _motivationalRouteOpen ||
        (_motivationalNotificationController?.isSettingsPageOpen ?? false)) {
      return;
    }
    final auth = AuthRepositoryScope.maybeControllerOf(context);
    if (auth != null &&
        (auth.status != AuthSessionStatus.authenticated ||
            auth.userId == null)) {
      return;
    }
    _motivationalRouteOpen = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'motivational_notifications'),
          builder: (_) => const MotivationalNotificationSettingsPage(),
        ),
      );
    } finally {
      _motivationalRouteOpen = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
      return;
    }
    if (state == AppLifecycleState.resumed && _wasBackgrounded && mounted) {
      _wasBackgrounded = false;
      setState(() => _refreshVersions[_selectedIndex]++);
    }
  }

  Future<bool?> _openExerciseDetails(BuildContext context, Exercise exercise) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ExerciseDetailsPage(exerciseId: exercise.id),
      ),
    );
  }

  Future<void> _openTrackingPreferences(BuildContext context) async {
    final editProfile = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            SettingsPage(onEditProfile: () => Navigator.of(context).pop(true)),
      ),
    );
    if (editProfile == true && mounted) {
      _selectDestination(4);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomePage(
        visible: _selectedIndex == 0,
        refreshVersion: _refreshVersions[0],
        dashboardRepository: HomeDashboardRepositoryScope.maybeOf(context),
        onOpenWorkouts: () => _selectDestination(1),
        onOpenNutrition: () => _selectDestination(2),
        onOpenProgress: () => _selectDestination(3),
      ),
      WorkoutsPage(
        visible: _selectedIndex == 1,
        refreshVersion: _refreshVersions[1],
        onExerciseSelected: (exercise) =>
            _openExerciseDetails(context, exercise),
      ),
      NutritionPage(
        visible: _selectedIndex == 2,
        refreshVersion: _refreshVersions[2],
        requestedSection: _nutritionRequestedSection,
        requestedMealType: _nutritionRequestedMealType,
        navigationRequestId: _nutritionNavigationRequestId,
      ),
      ProgressPage(
        visible: _selectedIndex == 3,
        refreshVersion: _refreshVersions[3],
        onOpenTrackingPreferences: () => _openTrackingPreferences(context),
      ),
      ProfilePage(
        visible: _selectedIndex == 4,
        refreshVersion: _refreshVersions[4],
      ),
    ];
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ExcludeSemantics(child: FitTrackLogoMark(size: 28)),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                'FitTrack',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge,
              ),
            ),
          ],
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final useRail =
              constraints.maxWidth >= AppBreakpoints.desktopNavigation;
          return Row(
            children: [
              if (useRail) ...[
                SafeArea(
                  key: const ValueKey<String>('app_shell_rail_safe_area'),
                  top: false,
                  right: false,
                  child: NavigationRail(
                    key: const Key('app_navigation_rail'),
                    selectedIndex: _selectedIndex,
                    onDestinationSelected: _selectDestination,
                    labelType: NavigationRailLabelType.all,
                    groupAlignment: -0.8,
                    minWidth: 80,
                    destinations: [
                      for (final destination in _destinations)
                        NavigationRailDestination(
                          icon: FitTrackIcon(
                            icon: destination.icon,
                            size: AppIconSizes.navigation,
                            role: AppIconRole.muted,
                          ),
                          selectedIcon: FitTrackIcon(
                            icon: destination.selectedIcon,
                            size: AppIconSizes.navigation,
                            role: AppIconRole.brand,
                          ),
                          label: Text(
                            destination.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
                VerticalDivider(
                  key: const ValueKey<String>('app_shell_rail_divider'),
                  width: 1,
                  thickness: 1,
                  color: theme.colorScheme.outlineVariant,
                ),
              ],
              Expanded(
                key: const ValueKey<String>('app_shell_content'),
                child: SafeArea(
                  top: false,
                  bottom: false,
                  child: IndexedStack(
                    index: _selectedIndex,
                    children: [
                      for (var index = 0; index < pages.length; index++)
                        TickerMode(
                          enabled: index == _selectedIndex,
                          child: pages[index],
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= AppBreakpoints.desktopNavigation) {
            return const SizedBox.shrink();
          }
          return DecoratedBox(
            key: const Key('app_navigation_bar_surface'),
            decoration: BoxDecoration(
              color:
                  theme.navigationBarTheme.backgroundColor ??
                  theme.colorScheme.surface,
              border: Border(
                top: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
            child: NavigationBar(
              key: const Key('app_navigation_bar'),
              selectedIndex: _selectedIndex,
              onDestinationSelected: _selectDestination,
              destinations: [
                for (final destination in _destinations)
                  NavigationDestination(
                    icon: FitTrackIcon(
                      icon: destination.icon,
                      size: AppIconSizes.navigation,
                      role: AppIconRole.muted,
                    ),
                    selectedIcon: FitTrackIcon(
                      icon: destination.selectedIcon,
                      size: AppIconSizes.navigation,
                      role: AppIconRole.brand,
                    ),
                    label: destination.label,
                    tooltip: destination.label,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _selectDestination(int index) {
    if (index == _selectedIndex) return;
    setState(() {
      _selectedIndex = index;
      _refreshVersions[index]++;
    });
  }
}
