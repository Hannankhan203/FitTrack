import 'package:flutter/material.dart';

import '../../../app/presentation/app_shell.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../domain/fitness_profile.dart';
import '../domain/profile_data_repositories.dart';
import '../domain/profile_data_result.dart';
import '../domain/personal_profile.dart';
import 'profile_onboarding_page.dart';

/// Resolves whether the authenticated account has completed both profile rows.
class ProfileCompletionGate extends StatefulWidget {
  const ProfileCompletionGate({
    required this.repositories,
    required this.sessionController,
    super.key,
  });

  final ProfileDataRepositories? repositories;
  final AuthSessionController sessionController;

  @override
  State<ProfileCompletionGate> createState() => _ProfileCompletionGateState();
}

class _ProfileCompletionGateState extends State<ProfileCompletionGate> {
  int _loadRevision = 0;
  bool _loading = true;
  String? _error;
  PersonalProfile? _profile;
  FitnessProfile? _fitness;
  bool _complete = false;
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final revision = ++_loadRevision;
    setState(() {
      _loading = true;
      _error = null;
    });
    final repositories = widget.repositories;
    final userId = repositories?.profile.currentUserId;
    if (repositories == null ||
        userId == null ||
        repositories.fitnessProfile.currentUserId != userId) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Your signed-in profile could not be verified. Please retry.';
      });
      return;
    }
    try {
      final profileResult = await repositories.profile.loadCurrentProfile();
      final fitnessResult = await repositories.fitnessProfile
          .loadCurrentFitnessProfile();
      if (!mounted || revision != _loadRevision) return;
      if (repositories.profile.currentUserId != userId ||
          repositories.fitnessProfile.currentUserId != userId) {
        throw StateError('session_changed_during_profile_load');
      }
      if (profileResult case ProfileDataSuccess<PersonalProfile?>(
        :final value,
      )) {
        _profile = value;
      } else {
        throw StateError('profile_load_failed');
      }
      if (fitnessResult case ProfileDataSuccess<FitnessProfile?>(
        :final value,
      )) {
        _fitness = value;
      } else {
        throw StateError('fitness_load_failed');
      }
      if ((_profile != null && _profile!.userId != userId) ||
          (_fitness != null && _fitness!.userId != userId)) {
        _profile = null;
        _fitness = null;
        throw StateError('profile_owner_mismatch');
      }
      setState(() {
        _loading = false;
        _complete = _profile != null && _fitness != null;
      });
    } catch (_) {
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _loading = false;
        _error =
            'We could not load your profile. Check your connection and retry.';
      });
    }
  }

  Future<void> _signOut() async {
    setState(() => _signingOut = true);
    try {
      final result = await widget.sessionController.signOut();
      if (mounted && result is AuthOperationFailed) {
        setState(() => _error = 'We could not sign you out. Please retry.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'We could not sign you out. Please retry.');
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: AppLoadingIndicator(
                key: Key('profile_gate_loading'),
                presentation: LoadingPresentation.page,
                message: 'Checking profile…',
              ),
            ),
          ),
        ),
      );
    }
    if (_error != null) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentCompact,
                ),
                child: AppCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ExcludeSemantics(
                          child: Icon(
                            Icons.cloud_off_outlined,
                            size: AppIconSizes.emptyState,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Semantics(
                        key: const Key('profile_gate_error'),
                        container: true,
                        liveRegion: true,
                        label: _error,
                        child: ExcludeSemantics(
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
                                  Icon(
                                    Icons.error_outline,
                                    size: AppIconSizes.standard,
                                    color: colors.onErrorContainer,
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      _error!,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: colors.onErrorContainer,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppActionButton(
                        key: const Key('profile_gate_retry'),
                        label: 'Retry',
                        leadingIcon: Icons.refresh,
                        expand: true,
                        onPressed: _signingOut ? null : _load,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      AppActionButton(
                        key: const Key('profile_gate_sign_out'),
                        label: _signingOut ? 'Signing out…' : 'Sign out',
                        variant: AppButtonVariant.text,
                        isLoading: _signingOut,
                        expand: true,
                        onPressed: _signingOut ? null : _signOut,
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
    if (_complete) return const AppShell();
    return ProfileOnboardingPage(
      key: ValueKey('${_profile?.updatedAt}|${_fitness?.updatedAt}'),
      initialProfile: _profile,
      initialFitnessProfile: _fitness,
      repositories: widget.repositories!,
      onCompleted: () => setState(() => _complete = true),
      onReload: _load,
    );
  }
}
