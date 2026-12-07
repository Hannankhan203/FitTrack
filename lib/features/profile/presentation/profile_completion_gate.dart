import 'package:flutter/material.dart';

import '../../../app/presentation/app_shell.dart';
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
    setState(() {
      _loading = true;
      _error = null;
    });
    final repositories = widget.repositories;
    if (repositories == null ||
        repositories.profile.currentUserId == null ||
        repositories.fitnessProfile.currentUserId !=
            repositories.profile.currentUserId) {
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
      if (!mounted) return;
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
      setState(() {
        _loading = false;
        _complete = _profile != null && _fitness != null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'We could not load your profile. Check your connection and retry.';
      });
    }
  }

  Future<void> _signOut() async {
    setState(() => _signingOut = true);
    await widget.sessionController.signOut();
    if (mounted) setState(() => _signingOut = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null) {
      return Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off_outlined, size: 40),
                  const SizedBox(height: 16),
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                  TextButton(
                    onPressed: _signingOut ? null : _signOut,
                    child: Text(_signingOut ? 'Signing out…' : 'Sign out'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (_complete) return const AppShell();
    return ProfileOnboardingPage(
      initialProfile: _profile,
      initialFitnessProfile: _fitness,
      repositories: widget.repositories!,
      onCompleted: () => setState(() => _complete = true),
    );
  }
}
