import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/presentation/app_shell.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../data/local_profile_completion_cache.dart';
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
    this.completionCache,
    super.key,
  });

  final ProfileDataRepositories? repositories;
  final AuthSessionController sessionController;
  final LocalProfileCompletionCache? completionCache;

  @override
  State<ProfileCompletionGate> createState() => _ProfileCompletionGateState();
}

class _ProfileCompletionGateState extends State<ProfileCompletionGate> {
  late final LocalProfileCompletionCache _completionCache =
      widget.completionCache ?? LocalProfileCompletionCache();
  int _loadRevision = 0;
  String? _loadedUserId;
  bool _loading = true;
  String? _error;
  PersonalProfile? _profile;
  FitnessProfile? _fitness;
  bool _complete = false;
  bool _signingOut = false;

  static bool _isTransientFailure(ProfileFailureKind kind) =>
      kind == ProfileFailureKind.unavailable ||
      kind == ProfileFailureKind.unexpected;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProfileCompletionGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextUserId = widget.repositories?.profile.currentUserId;
    if (nextUserId != _loadedUserId) {
      _profile = null;
      _fitness = null;
      _complete = false;
      _error = null;
      _load();
    }
  }

  Future<void> _load() async {
    final revision = ++_loadRevision;
    final repositories = widget.repositories;
    final userId = repositories?.profile.currentUserId;
    final startingSessionUserId = widget.sessionController.userId;
    _loadedUserId = userId;
    setState(() {
      _loading = true;
      _error = null;
    });
    if (repositories == null ||
        userId == null ||
        repositories.fitnessProfile.currentUserId != userId) {
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _loading = false;
        _complete = false;
        _error = 'Your signed-in profile could not be verified. Please retry.';
      });
      return;
    }

    var allowCachedFallback = false;
    try {
      final profileResult = await repositories.profile.loadCurrentProfile();
      final fitnessResult = await repositories.fitnessProfile
          .loadCurrentFitnessProfile();
      if (!mounted || revision != _loadRevision) return;
      if (repositories.profile.currentUserId != userId ||
          repositories.fitnessProfile.currentUserId != userId ||
          widget.sessionController.userId != startingSessionUserId) {
        throw StateError('session_changed_during_profile_load');
      }

      PersonalProfile? profile;
      FitnessProfile? fitness;
      var profileTransientFailure = false;
      var fitnessTransientFailure = false;
      var authoritativeFailure = false;

      switch (profileResult) {
        case ProfileDataSuccess<PersonalProfile?>(:final value):
          profile = value;
        case ProfileDataFailure<PersonalProfile?>(:final kind):
          if (_isTransientFailure(kind)) {
            profileTransientFailure = true;
          } else {
            authoritativeFailure = true;
          }
      }

      switch (fitnessResult) {
        case ProfileDataSuccess<FitnessProfile?>(:final value):
          fitness = value;
        case ProfileDataFailure<FitnessProfile?>(:final kind):
          if (_isTransientFailure(kind)) {
            fitnessTransientFailure = true;
          } else {
            authoritativeFailure = true;
          }
      }

      if ((profile != null && profile.userId != userId) ||
          (fitness != null && fitness.userId != userId)) {
        _profile = null;
        _fitness = null;
        throw StateError('profile_owner_mismatch');
      }

      if (authoritativeFailure) {
        throw StateError('profile_authoritative_failure');
      }

      if (profileTransientFailure || fitnessTransientFailure) {
        allowCachedFallback = true;
        throw StateError('profile_transient_failure');
      }

      _profile = profile;
      _fitness = fitness;
      final complete = profile != null && fitness != null;
      await _completionCache.writeCompleted(userId, completed: complete);
      if (!mounted || revision != _loadRevision) return;
      if (repositories.profile.currentUserId != userId ||
          repositories.fitnessProfile.currentUserId != userId ||
          widget.sessionController.userId != startingSessionUserId) {
        throw StateError('session_changed_during_profile_cache_write');
      }
      setState(() {
        _loading = false;
        _complete = complete;
      });
    } on StateError {
      if (!mounted || revision != _loadRevision) return;
      if (allowCachedFallback &&
          widget.sessionController.status !=
              AuthSessionStatus.unauthenticated &&
          widget.sessionController.userId == startingSessionUserId) {
        final cachedComplete = await _completionCache.readCompleted(userId);
        if (!mounted || revision != _loadRevision) return;
        if (cachedComplete &&
            repositories.profile.currentUserId == userId &&
            repositories.fitnessProfile.currentUserId == userId &&
            widget.sessionController.status !=
                AuthSessionStatus.unauthenticated &&
            widget.sessionController.userId == startingSessionUserId) {
          setState(() {
            _loading = false;
            _error = null;
            _complete = true;
          });
          return;
        }
      }
      setState(() {
        _loading = false;
        _complete = false;
        _error =
            'We could not load your profile. Check your connection and retry.';
      });
    } catch (_) {
      if (!mounted || revision != _loadRevision) return;
      if (widget.sessionController.status !=
              AuthSessionStatus.unauthenticated &&
          widget.sessionController.userId == startingSessionUserId &&
          repositories.profile.currentUserId == userId &&
          repositories.fitnessProfile.currentUserId == userId) {
        final cachedComplete = await _completionCache.readCompleted(userId);
        if (!mounted || revision != _loadRevision) return;
        if (cachedComplete &&
            repositories.profile.currentUserId == userId &&
            repositories.fitnessProfile.currentUserId == userId &&
            widget.sessionController.status !=
                AuthSessionStatus.unauthenticated &&
            widget.sessionController.userId == startingSessionUserId) {
          setState(() {
            _loading = false;
            _error = null;
            _complete = true;
          });
          return;
        }
      }
      setState(() {
        _loading = false;
        _complete = false;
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
      onCompleted: () {
        final owner = widget.repositories?.profile.currentUserId;
        if (owner != null &&
            widget.repositories?.fitnessProfile.currentUserId == owner) {
          unawaited(_completionCache.writeCompleted(owner, completed: true));
        }
        setState(() => _complete = true);
      },
      onReload: _load,
    );
  }
}
