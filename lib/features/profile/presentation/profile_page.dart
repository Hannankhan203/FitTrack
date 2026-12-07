import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/destination_page.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/presentation/auth_repository_scope.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _nameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loaded = false, _loading = true, _saving = false, _signingOut = false;
  String? _email, _error, _success;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _loadProfile();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    try {
      final result = await AuthRepositoryScope.controllerOf(context)
          .getAccountProfile();
      if (!mounted) return;
      if (result case AuthAccountLoaded(:final profile)) {
        setState(() {
          _email = profile.email;
          _nameController.text = profile.fullName ?? '';
          _error = null;
        });
      } else if (result case AuthAccountFailed(:final failure)) {
        setState(() => _error = failure.userMessage);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'We could not load your account details. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String? _validateName(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'Enter your display name.';
    if (name.length > 80) return 'Name must be 80 characters or fewer.';
    return null;
  }

  Future<void> _saveProfile() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
      _success = null;
    });
    try {
      final result = await AuthRepositoryScope.controllerOf(context)
          .updateDisplayName(_nameController.text.trim());
      if (!mounted) return;
      if (result case AuthOperationSuccess()) {
        setState(() {
          _nameController.text = _nameController.text.trim();
          _success = 'Display name saved.';
        });
      } else if (result case AuthOperationFailed(:final failure)) {
        setState(() => _error = failure.userMessage);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _error = 'We could not save your display name. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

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
      _signingOut = true;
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
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) => DestinationPage(
    title: 'Profile',
    description: 'Manage your FitTrack account details.',
    icon: Icons.person_outline_rounded,
    emptyMessage: 'Your personal space is ready to be shaped.',
    action: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Account', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: AppSpacing.md),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else ...[
          Text(
            _email == null || _email!.isEmpty
                ? 'Email address unavailable.'
                : 'Email: $_email',
          ),
          const SizedBox(height: AppSpacing.md),
          Form(
            key: _formKey,
            child: TextFormField(
              key: const Key('profile_display_name'),
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Display name',
                hintText: 'Enter your name',
              ),
              textCapitalization: TextCapitalization.words,
              maxLength: 80,
              buildCounter: (
                context, {
                required currentLength,
                required isFocused,
                maxLength,
              }) => null,
              validator: _validateName,
            ),
          ),
          FilledButton(
            key: const Key('profile_save_name'),
            onPressed: _saving ? null : _saveProfile,
            child: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Save display name'),
          ),
        ],
        if (_success != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            _success!,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
        OutlinedButton.icon(
          key: const Key('profile_sign_out'),
          onPressed: _signingOut ? null : _confirmSignOut,
          icon: _signingOut
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.logout_rounded),
          label: Text(_signingOut ? 'Signing out…' : 'Sign out'),
        ),
      ],
    ),
  );
}
