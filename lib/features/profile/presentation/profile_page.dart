import 'package:flutter/material.dart';

import '../../../shared/widgets/destination_page.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/presentation/auth_repository_scope.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool _busy = false;
  String? _error;
  Future<void> _confirmSignOut() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You will return to the FitTrack sign-in screen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await AuthRepositoryScope.controllerOf(context).signOut();
      if (!mounted) return;
      if (result case AuthOperationFailed(:final failure)) {
        setState(() => _error = failure.userMessage);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'We could not sign you out. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DestinationPage(
    title: 'Profile',
    description: 'A future home for your FitTrack preferences.',
    icon: Icons.person_outline_rounded,
    emptyMessage: 'Your personal space is ready to be shaped.',
    action: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        FilledButton.icon(
          onPressed: _busy ? null : _confirmSignOut,
          icon: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.logout_rounded),
          label: Text(_busy ? 'Signing out…' : 'Sign out'),
        ),
      ],
    ),
  );
}
