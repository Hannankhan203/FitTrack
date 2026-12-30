import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../account_data/domain/account_data_repository.dart';
import '../../account_data/presentation/personal_data_page.dart';
import '../../account_data/presentation/personal_data_repository_scope.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../../profile/domain/profile_data_repositories.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import 'settings_page.dart';

/// Describes the current app's actual data behavior and links to existing
/// account controls. This screen makes no legal or compliance assertions.
class PrivacyInformationPage extends StatelessWidget {
  const PrivacyInformationPage({
    required this.onEditProfile,
    this.visible = true,
    super.key,
  });

  final VoidCallback onEditProfile;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final session = AuthRepositoryScope.maybeControllerOf(context);
    final personalData = PersonalDataRepositoryScope.maybeOf(context);
    final profiles = ProfileRepositoryScope.maybeOf(context);
    if (session == null) {
      return _buildScaffold(
        context,
        signedIn: false,
        personalData: personalData,
        profiles: profiles,
      );
    }
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) => _buildScaffold(
        context,
        signedIn:
            session.status == AuthSessionStatus.authenticated &&
            session.userId != null,
        personalData: personalData,
        profiles: profiles,
      ),
    );
  }

  static const _compactPaddingBreakpoint = 360.0;

  Widget _buildScaffold(
    BuildContext context, {
    required bool signedIn,
    required PersonalDataRepository? personalData,
    required ProfileDataRepositories? profiles,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy information')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => ListView(
            padding: EdgeInsets.symmetric(
              horizontal: viewport.maxWidth < _compactPaddingBreakpoint
                  ? AppSpacing.md
                  : AppSpacing.lg,
              vertical: AppSpacing.lg,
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
                      AmbientMotionHost(
                        key: const Key('privacy_header_motion_host'),
                        visible: visible,
                        duration: FitTrackMotion.ambientDrift,
                        isolateRepaint: false,
                        builder: (context, sharedProgress) =>
                            FitTrackAmbientBackdrop(
                              key: const Key('privacy_header_motion_backdrop'),
                              progress: sharedProgress,
                              primaryStyle:
                                  FitTrackAmbientStyle.animatedGradient,
                              accentColor: colors.primary,
                              intensity: 0.24,
                              opacity: theme.brightness == Brightness.dark
                                  ? 0.10
                                  : 0.06,
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              visible: visible,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Semantics(
                                    container: true,
                                    header: true,
                                    label: 'What FitTrack stores and what you can control',
                                    child: ExcludeSemantics(
                                      child: Text(
                                        'What FitTrack stores and what you can control',
                                        style: theme.textTheme.headlineSmall,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  Text(
                                    'FitTrack is a personal fitness tracker. The information below '
                                    'describes the features currently present in this app; it is not '
                                    'a statement of legal or regulatory certification.',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      const _PrivacySection(
                        title: 'Account and profile',
                        body:
                            'When you create an account, Supabase Auth stores the account '
                            'identity and email. Your profile can include your name, '
                            'date of birth, gender choice, height and unit preference. '
                            'Optional information stays unset when you leave it blank. '
                            'FitTrack uses Supabase Auth for sign-in, session restoration, '
                            'password change and recovery.',
                      ),
                      const _PrivacySection(
                        title: 'Fitness and activity records',
                        body:
                            'The signed-in account can store fitness goal and experience '
                            'details, weight records and targets, workout templates and '
                            'sessions (including exercise and set details), cardio '
                            'activities, daily steps and goals, nutrition targets, foods '
                            'you create, meal entries and saved nutrition snapshots, and '
                            'hydration entries and goals. These account records are stored '
                            'remotely in Supabase and are intended to be owner-scoped by '
                            'the app and database policies.',
                      ),
                      const _PrivacySection(
                        title: 'Progress photos',
                        body:
                            'Progress photos are uploaded to the private Supabase Storage '
                            'bucket with account-owned metadata. Viewing uses short-lived '
                            'signed URLs held in memory, not public URLs. New JPEG and PNG '
                            'uploads are re-encoded to remove embedded metadata; WebP '
                            'metadata chunks are removed while image data is retained. '
                            'Existing photos are not rewritten by this change and may '
                            'still contain metadata such as capture details or location.',
                      ),
                      const _PrivacySection(
                        title: 'Device-local preferences and temporary files',
                        body:
                            'Appearance preferences and feature-specific local '
                            'settings (such as Smart hydration reminders and '
                            'automatic step tracking preferences on supported '
                            'devices) use device-local storage on this '
                            'installation. They are not synced to your account '
                            'and remain on this device after sign-out or '
                            'account changes; feature-specific notification '
                            'and tracking settings are scoped to the signed-in '
                            'account ID on this device. '
                            'Selected source photos are accessed through the operating '
                            'system picker; FitTrack does not copy them to an app-managed '
                            'photo archive. Export ZIP files are created temporarily for '
                            'the system share sheet and the app attempts to remove them '
                            'when sharing ends or the page closes.',
                      ),
                      const _PrivacySection(
                        title: 'Export, sign-out and deletion',
                        body:
                            'You can prepare a ZIP export from account data controls. It '
                            'includes available account records and privately downloaded '
                            'photos; the manifest distinguishes unavailable data from an '
                            'empty category. Signing out ends this app session but does '
                            'not delete remote data. Account deletion is a separate, '
                            'permanent action that requires password confirmation and a '
                            'configured trusted deletion service. Provider-managed backups '
                            'or logs may retain data according to provider retention; the '
                            'app cannot control or verify their purge schedule.',
                      ),
                      const _PrivacySection(
                        title:
                            'Services and features not currently implemented',
                        body:
                            'Supabase provides authentication, database and private photo '
                            'storage. The operating system photo picker and share sheet '
                            'handle photo selection and export sharing. The app source '
                            'does not include an analytics, advertising, location, or '
                            'background activity collection integration. '
                            'Notification controls are feature-specific rather '
                            'than global: on Android, features such as Smart '
                            'hydration reminders and automatic step tracking '
                            'notifications can request permission or schedule '
                            'and deliver notifications when enabled and '
                            'permitted by system settings. Not every tracking '
                            'category provides reminders, and enabling a '
                            'feature does not guarantee notification delivery. '
                            'The exercise and built-in food catalogs are bundled app data; '
                            'charts and summaries are calculated from saved records.',
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      const SectionHeader(title: 'Privacy controls'),
                      const SizedBox(height: AppSpacing.sm),
                      AppCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            SettingsNavigationTile(
                              key: const Key('privacy_manage_profile'),
                              icon: Icons.person_outline_rounded,
                              title: 'Inspect profile and fitness information',
                              subtitle: 'Open your existing profile details',
                              onTap: signedIn && profiles != null
                                  ? onEditProfile
                                  : null,
                            ),
                            const Divider(height: 1, indent: 56),
                            SettingsNavigationTile(
                              key: const Key('privacy_manage_account_data'),
                              icon: Icons.download_for_offline_outlined,
                              title: 'Export data or delete account',
                              subtitle:
                                  'Open the existing personal data controls',
                              onTap: signedIn && personalData != null
                                  ? () => Navigator.of(context).push<void>(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const PersonalDataPage(),
                                      ),
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Appearance preferences and available feature-specific '
                        'notification settings are available in Settings and '
                        'apply on this device. Sign out from your Profile; it '
                        'does not remove account data.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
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

class _PrivacySection extends StatelessWidget {
  const _PrivacySection({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              header: true,
              label: title,
              child: ExcludeSemantics(
                child: Text(title, style: theme.textTheme.titleMedium),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
