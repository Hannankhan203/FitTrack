import 'package:flutter/material.dart';

import '../../account_data/presentation/personal_data_page.dart';
import '../../account_data/presentation/personal_data_repository_scope.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../../auth/presentation/change_password_page.dart';
import '../../nutrition/presentation/food_repository_scope.dart';
import '../../nutrition/presentation/nutrition_goals_page.dart';
import '../../profile/presentation/fitness_goals_page.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../../weight/presentation/weight_management_page.dart';
import '../../weight/presentation/weight_repository_scope.dart';
import 'appearance_preference_panel.dart';
import 'notification_preferences_panel.dart';
import 'privacy_information_page.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({required this.onEditProfile, super.key});

  /// Returns to the existing Profile editor instead of duplicating its form.
  final VoidCallback onEditProfile;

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

  Widget _content(
    BuildContext context, {
    required bool personalSettingsAvailable,
    required bool accountSecurityAvailable,
  }) {
    final nutritionGoalsRepository = FoodRepositoryScope.goalsOf(context);
    final weightRepositories = WeightRepositoryScope.maybeOf(context);
    final personalDataRepository = PersonalDataRepositoryScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionHeader(
                    title: 'Privacy',
                    subtitle: 'Understand how FitTrack stores and protects your information.',
                  ),
                  const SizedBox(height: AppSpacing.md),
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
                  const SectionHeader(
                    title: 'App preferences',
                    subtitle: 'Choose how FitTrack works on this device.',
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const AppearancePreferencePanel(),
                  const SizedBox(height: AppSpacing.lg),
                  const SectionHeader(
                    title: 'Notification preferences',
                    subtitle: 'Choose reminder preferences for this device.',
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const NotificationPreferencesPanel(),
                  if (accountSecurityAvailable) ...[
                    const SizedBox(height: AppSpacing.lg),
                    const SectionHeader(
                      title: 'Account security',
                      subtitle: 'Manage how you access your FitTrack account.',
                    ),
                    const SizedBox(height: AppSpacing.md),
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
                    const SectionHeader(
                      title: 'Personal data',
                      subtitle: 'Export your data or permanently delete your account.',
                    ),
                    const SizedBox(height: AppSpacing.md),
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
                  const SectionHeader(
                    title: 'Personal settings',
                    subtitle:
                        'Manage your profile, fitness information, and goals.',
                  ),
                  const SizedBox(height: AppSpacing.md),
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
                              'Fitness goal, weight, calories, and macros',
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
                          subtitle:
                              'Calories and macros used by Home daily progress',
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
                          subtitle:
                              'Weight history, measurements, and goal, separate from Profile weight',
                          onTap: personalSettingsAvailable
                              ? () {
                                  final navigator = Navigator.of(context);
                                  var returned = false;
                                  navigator.push<void>(
                                    MaterialPageRoute<void>(
                                      builder: (_) => WeightManagementPage(
                                        repositories: weightRepositories,
                                        onOpenProfile: () {
                                          if (returned || !navigator.mounted) {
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
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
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

class SettingsNavigationTile extends StatelessWidget {
  const SettingsNavigationTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: '$title. $subtitle',
    enabled: onTap != null,
    onTap: onTap,
    child: ExcludeSemantics(
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    ),
  );
}
