import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_iconography.dart';
import '../../features/workouts/domain/exercise.dart';
import '../../features/workouts/presentation/exercise_details_page.dart';
import '../../features/home/presentation/home_page.dart';
import '../../features/home/presentation/home_dashboard_repository_scope.dart';
import '../../features/nutrition/presentation/nutrition_page.dart';
import '../../features/profile/presentation/profile_page.dart';
import '../../features/progress/presentation/progress_page.dart';
import '../../features/settings/presentation/settings_page.dart';
import '../../features/steps/data/method_channel_step_notification_service.dart';
import '../../features/steps/presentation/automatic_step_tracker_scope.dart';
import '../../features/steps/presentation/daily_steps_page.dart';
import '../../features/steps/presentation/daily_steps_repository_scope.dart';
import '../../features/workouts/presentation/workouts_page.dart';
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
  final MethodChannelStepNotificationService _notificationDestinationChannel =
      MethodChannelStepNotificationService();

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
  void dispose() {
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
