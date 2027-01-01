import 'package:flutter/material.dart';

import '../../account_data/presentation/personal_data_page.dart';
import '../../account_data/presentation/personal_data_repository_scope.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../../auth/presentation/change_password_page.dart';
import '../../hydration/presentation/hydration_reminder_scope.dart';
import '../../hydration/presentation/hydration_reminder_settings_page.dart';
import '../../nutrition/presentation/food_repository_scope.dart';
import '../../nutrition/presentation/nutrition_goals_page.dart';
import '../../nutrition/presentation/nutrition_reminder_scope.dart';
import '../../nutrition/presentation/nutrition_reminder_settings_page.dart';
import '../../profile/presentation/fitness_goals_page.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../../weight/presentation/weight_management_page.dart';
import '../../weight/presentation/weight_repository_scope.dart';
import '../../workout_reminders/presentation/workout_reminder_scope.dart';
import '../../workout_reminders/presentation/workout_reminder_settings_page.dart';
import '../../motivational_notifications/presentation/motivational_notification_scope.dart';
import '../../motivational_notifications/presentation/motivational_notification_settings_page.dart';
import 'appearance_preference_panel.dart';
import 'privacy_information_page.dart';
import 'tracking_preferences_controller_scope.dart';
import 'tracking_preferences_panel.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    required this.onEditProfile,
    this.visible = true,
    super.key,
  });

  /// Returns to the existing Profile editor instead of duplicating its form.
  final VoidCallback onEditProfile;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final session = AuthRepositoryScope.maybeControllerOf(context);
    if (session == null) {
      return _content(
        context,
        personalSettingsAvailable: false,
        accountSecurityAvailable: false,
      );
    }
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) {
        final repositories = ProfileRepositoryScope.maybeOf(context);
        final owner = repositories?.profile.currentUserId;
        final personalSettingsAvailable =
            session.status == AuthSessionStatus.authenticated &&
            owner != null &&
            repositories?.fitnessProfile.currentUserId == owner;
        return _content(
          context,
          personalSettingsAvailable: personalSettingsAvailable,
          accountSecurityAvailable:
              session.status == AuthSessionStatus.authenticated,
        );
      },
    );
  }

  static const _compactPaddingBreakpoint = 360.0;

  Widget _settingsSectionIcon(BuildContext context, IconData icon) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: AppIconSizes.large,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Icon(
            icon,
            size: AppIconSizes.standard,
            color: colors.onPrimaryContainer,
          ),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context, {
    required bool personalSettingsAvailable,
    required bool accountSecurityAvailable,
  }) {
    final theme = Theme.of(context);
    final nutritionGoalsRepository = FoodRepositoryScope.goalsOf(context);
    final weightRepositories = WeightRepositoryScope.maybeOf(context);
    final personalDataRepository = PersonalDataRepositoryScope.maybeOf(context);
    final trackingPreferencesAvailable =
        accountSecurityAvailable &&
        TrackingPreferencesControllerScope.maybeOf(context) != null;
    final hasHydrationReminders = HydrationReminderScope.maybeOf(context) != null;
    final hasMealReminders = NutritionReminderScope.maybeOf(context) != null;
    final hasWorkoutReminders = WorkoutReminderScope.maybeOf(context) != null;
    final hasMotivationalNotifications =
        MotivationalNotificationScope.maybeOf(context) != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: viewport.maxWidth < _compactPaddingBreakpoint
                  ? AppSpacing.md
                  : AppSpacing.lg,
              vertical: AppSpacing.lg,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentCompact,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AmbientMotionHost(
                      key: const Key('settings_header_motion_host'),
                      visible: visible,
                      duration: FitTrackMotion.ambientDrift,
                      isolateRepaint: false,
                      builder: (context, sharedProgress) =>
                          FitTrackAmbientBackdrop(
                            key: const Key('settings_header_motion_backdrop'),
                            progress: sharedProgress,
                            primaryStyle: FitTrackAmbientStyle.animatedGradient,
                            secondaryStyle: FitTrackAmbientStyle.flowingLines,
                            accentColor: theme.colorScheme.primary,
                            intensity: 0.28,
                            opacity: theme.brightness == Brightness.dark
                                ? 0.12
                                : 0.07,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                              vertical: AppSpacing.xs,
                            ),
                            visible: visible,
                            child: SectionHeader(
                              title: 'Privacy',
                              subtitle: 'Understand how FitTrack stores and protects your information.',
                              leading: _settingsSectionIcon(
                                context,
                                Icons.shield_outlined,
                              ),
                            ),
                          ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: SettingsNavigationTile(
                        key: const Key('settings_privacy_information'),
                        icon: Icons.shield_outlined,
                        title: 'Privacy information and controls',
                        subtitle:
                            'Data use, storage, export, and account controls',
                        onTap: () {
                          final navigator = Navigator.of(context);
                          var returned = false;
                          navigator.push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => PrivacyInformationPage(
                                onEditProfile: () {
                                  if (returned || !navigator.mounted) return;
                                  returned = true;
                                  navigator.pop();
                                  onEditProfile();
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    SectionHeader(
                      title: 'App preferences',
                      subtitle: 'Choose how FitTrack works on this device.',
                      leading: _settingsSectionIcon(
                        context,
                        Icons.tune_rounded,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    const AppearancePreferencePanel(),
                    if (hasHydrationReminders ||
                        hasMealReminders ||
                        hasWorkoutReminders ||
                        hasMotivationalNotifications) ...[
                      const SizedBox(height: AppSpacing.lg),
                      SectionHeader(
                        title: 'Notifications',
                        subtitle: 'Manage reminder alerts on this device.',
                        leading: _settingsSectionIcon(
                          context,
                          Icons.notifications_outlined,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (hasHydrationReminders)
                        AppCard(
                          padding: EdgeInsets.zero,
                          child: SettingsNavigationTile(
                            key: const Key('settings_hydration_reminders'),
                            icon: Icons.notifications_active_outlined,
                            title: 'Smart hydration reminders',
                            subtitle: 'Recurring alerts, quiet hours, permission status, and goal pause',
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    const HydrationReminderSettingsPage(),
                              ),
                            ),
                          ),
                        ),
                      if (hasHydrationReminders && hasMealReminders)
                        const SizedBox(height: AppSpacing.sm),
                      if (hasMealReminders)
                        AppCard(
                          padding: EdgeInsets.zero,
                          child: SettingsNavigationTile(
                            key: const Key('settings_meal_reminders'),
                            icon: Icons.restaurant_menu_outlined,
                            title: 'Meal reminders',
                            subtitle:
                                'Daily alerts for breakfast, lunch, dinner, and snacks',
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    const NutritionReminderSettingsPage(),
                              ),
                            ),
                          ),
                        ),
                      if (hasWorkoutReminders &&
                          (hasHydrationReminders || hasMealReminders))
                        const SizedBox(height: AppSpacing.sm),
                      if (hasWorkoutReminders)
                        AppCard(
                          padding: EdgeInsets.zero,
                          child: SettingsNavigationTile(
                            key: const Key('settings_workout_reminders'),
                            icon: Icons.fitness_center_outlined,
                            title: 'Workout and cardio reminders',
                            subtitle:
                                'Scheduled weekdays, reminder hours, and daily alert frequency',
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    const WorkoutReminderSettingsPage(),
                              ),
                            ),
                          ),
                        ),
                      if (hasMotivationalNotifications &&
                          (hasHydrationReminders ||
                              hasMealReminders ||
                              hasWorkoutReminders))
                        const SizedBox(height: AppSpacing.sm),
                      if (hasMotivationalNotifications)
                        AppCard(
                          padding: EdgeInsets.zero,
                          child: SettingsNavigationTile(
                            key: const Key(
                              'settings_motivational_notifications',
                            ),
                            icon: Icons.auto_awesome_outlined,
                            title: 'Motivational Notifications',
                            subtitle:
                                'Daily encouragement alerts, active hours, and frequency',
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    const MotivationalNotificationSettingsPage(),
                              ),
                            ),
                          ),
                        ),
                    ],
                    if (trackingPreferencesAvailable) ...[
                      const SizedBox(height: AppSpacing.lg),
                      const TrackingPreferencesPanel(),
                    ],
                    if (accountSecurityAvailable) ...[
                      const SizedBox(height: AppSpacing.lg),
                      SectionHeader(
                        title: 'Account security',
                        subtitle:
                            'Manage how you access your FitTrack account.',
                        leading: _settingsSectionIcon(
                          context,
                          Icons.lock_outline_rounded,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      AppCard(
                        padding: EdgeInsets.zero,
                        child: SettingsNavigationTile(
                          key: const Key('settings_change_password'),
                          icon: Icons.password_rounded,
                          title: 'Change password',
                          subtitle:
                              'Verify your current password before updating it',
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => const ChangePasswordPage(),
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (accountSecurityAvailable) ...[
                      const SizedBox(height: AppSpacing.lg),
                      SectionHeader(
                        title: 'Personal data',
                        subtitle: 'Export your data or permanently delete your account.',
                        leading: _settingsSectionIcon(
                          context,
                          Icons.folder_outlined,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      AppCard(
                        padding: EdgeInsets.zero,
                        child: SettingsNavigationTile(
                          key: const Key('settings_personal_data'),
                          icon: Icons.privacy_tip_outlined,
                          title: 'Data export and account deletion',
                          subtitle: 'Download a copy or permanently remove your account',
                          onTap: personalDataRepository == null
                              ? null
                              : () => Navigator.of(context).push<void>(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const PersonalDataPage(),
                                  ),
                                ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    SectionHeader(
                      title: 'Personal settings',
                      subtitle: 'Manage your profile, fitness information, and goals.',
                      leading: _settingsSectionIcon(
                        context,
                        Icons.person_outline_rounded,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          SettingsNavigationTile(
                            key: const Key('settings_edit_profile'),
                            icon: Icons.person_outline_rounded,
                            title: 'Personal and fitness profile',
                            subtitle: 'Name, measurements, activity, experience, and goal',
                            onTap: personalSettingsAvailable
                                ? onEditProfile
                                : null,
                          ),
                          const Divider(height: 1, indent: 56),
                          SettingsNavigationTile(
                            key: const Key('settings_fitness_targets'),
                            icon: Icons.flag_outlined,
                            title: 'Fitness goals and targets',
                            subtitle:
                                'Fitness goal, profile weight, and separate nutrition targets',
                            onTap: personalSettingsAvailable
                                ? () => Navigator.of(context).push<void>(
                                    MaterialPageRoute<void>(
                                      builder: (_) => const FitnessGoalsPage(),
                                    ),
                                  )
                                : null,
                          ),
                          const Divider(height: 1, indent: 56),
                          SettingsNavigationTile(
                            key: const Key('settings_nutrition_goals'),
                            icon: Icons.restaurant_outlined,
                            title: 'Daily nutrition goals',
                            subtitle: 'Calories and macros for Home daily progress, separate from Fitness targets',
                            onTap: personalSettingsAvailable
                                ? () => Navigator.of(context).push<void>(
                                    MaterialPageRoute<void>(
                                      builder: (_) => NutritionGoalsPage(
                                        repository: nutritionGoalsRepository,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                          const Divider(height: 1, indent: 56),
                          SettingsNavigationTile(
                            key: const Key('settings_weight_management'),
                            icon: Icons.monitor_weight_outlined,
                            title: 'Weight management',
                            subtitle: 'Weight history, measurements, and goal, separate from Profile weight',
                            onTap: personalSettingsAvailable
                                ? () {
                                    final navigator = Navigator.of(context);
                                    var returned = false;
                                    navigator.push<void>(
                                      MaterialPageRoute<void>(
                                        builder: (_) => WeightManagementPage(
                                          repositories: weightRepositories,
                                          onOpenProfile: () {
                                            if (returned ||
                                                !navigator.mounted) {
                                              return;
                                            }
                                            returned = true;
                                            navigator.pop();
                                            onEditProfile();
                                          },
                                        ),
                                      ),
                                    );
                                  }
                                : null,
                          ),
                        ],
                      ),
                    ),
                    if (!personalSettingsAvailable) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Sign in to access personal and fitness settings.',
                        key: const Key('settings_signed_out_message'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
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

class SettingsNavigationTile extends StatelessWidget {
  const SettingsNavigationTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  static const _tileHorizontalInset = 12.0;

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces =
        theme.extension<AppSurfaceColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSurfaceColors.dark
            : AppSurfaceColors.light);
    final isEnabled = onTap != null;

    return Semantics(
      container: true,
      button: true,
      label: '$title. $subtitle',
      enabled: isEnabled,
      onTap: onTap,
      child: ExcludeSemantics(
        child: ListTile(
          enabled: isEnabled,
          minTileHeight: AppSizes.minimumTapTarget,
          minVerticalPadding: AppSpacing.sm,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: _tileHorizontalInset,
            vertical: AppSpacing.xs,
          ),
          minLeadingWidth: AppIconSizes.large,
          horizontalTitleGap: _tileHorizontalInset,
          leading: SizedBox.square(
            dimension: AppIconSizes.large,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isEnabled ? surfaces.interactive : surfaces.disabled,
                borderRadius: BorderRadius.circular(AppRadii.compact),
              ),
              child: Center(
                child: Icon(
                  icon,
                  size: AppIconSizes.standard,
                  color: isEnabled ? colors.primary : surfaces.disabledContent,
                ),
              ),
            ),
          ),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: Icon(
            Icons.chevron_right_rounded,
            size: AppIconSizes.standard,
            color: isEnabled
                ? colors.onSurfaceVariant
                : surfaces.disabledContent,
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}
