import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/auth_session.dart';
import '../domain/password_policy.dart';
import 'auth_repository_scope.dart';

class PasswordUpdatePage extends StatefulWidget {
  const PasswordUpdatePage({super.key});
  @override
  State<PasswordUpdatePage> createState() => _PasswordUpdatePageState();
}

class _PasswordUpdatePageState extends State<PasswordUpdatePage> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController(), _confirm = TextEditingController();
  bool _passwordVisible = false, _confirmVisible = false, _busy = false;
  String? _error;
  @override
  void dispose() {
    _password.clear();
    _confirm.clear();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String? _validatePassword(String? value) => validateNewPassword(value);

  String? _validateConfirmation(String? value) {
    if (value == null || value.isEmpty) return 'Confirm your new password.';
    if (value != _password.text) return 'Passwords do not match.';
    return null;
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await AuthRepositoryScope.controllerOf(context)
          .updatePassword(_password.text);
      if (!mounted) return;
      if (result case AuthOperationFailed(:final failure)) {
        setState(() => _error = failure.userMessage);
      } else {
        _password.clear();
        _confirm.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Your password was updated.')),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'We could not update your password. Request a new reset link and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelRecovery() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await AuthRepositoryScope.controllerOf(context)
          .cancelPasswordRecovery();
      if (!mounted) return;
      if (result case AuthOperationFailed(:final failure)) {
        setState(() => _error = failure.userMessage);
      } else {
        _password.clear();
        _confirm.clear();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'We could not leave password recovery. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Update password')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: AppSpacing.md,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          Icons.fitness_center_rounded,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      Text(
                        'FitTrack',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  const SectionHeader(
                    title: 'Choose a new password',
                    subtitle:
                        'Set a strong password for your FitTrack account.',
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          key: const Key('new_password'),
                          controller: _password,
                          decoration: InputDecoration(
                            labelText: 'New password',
                            helperText: 'At least 8 characters with letters and numbers',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: _passwordVisible
                                  ? 'Hide password'
                                  : 'Show password',
                              onPressed: () => setState(
                                () => _passwordVisible = !_passwordVisible,
                              ),
                              icon: Icon(
                                _passwordVisible
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                          ),
                          obscureText: !_passwordVisible,
                          autofillHints: const [AutofillHints.newPassword],
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.next,
                          validator: _validatePassword,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('confirm_new_password'),
                          controller: _confirm,
                          decoration: InputDecoration(
                            labelText: 'Confirm new password',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: _confirmVisible
                                  ? 'Hide password'
                                  : 'Show password',
                              onPressed: () => setState(
                                () => _confirmVisible = !_confirmVisible,
                              ),
                              icon: Icon(
                                _confirmVisible
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                          ),
                          obscureText: !_confirmVisible,
                          autofillHints: const [AutofillHints.newPassword],
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          validator: _validateConfirmation,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          AppCard(
                            child: Text(
                              _error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.lg),
                        FilledButton(
                          key: const Key('update_password'),
                          onPressed: _busy ? null : _submit,
                          child: _busy
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Update Password'),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextButton(
                          key: const Key('cancel_password_recovery'),
                          onPressed: _busy ? null : _cancelRecovery,
                          child: const Text('Cancel and return to login'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PasswordRecoveryUnavailablePage extends StatelessWidget {
  const PasswordRecoveryUnavailablePage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.link_off_rounded, size: 48),
                const SizedBox(height: AppSpacing.lg),
                const SectionHeader(
                  title: 'Reset link unavailable',
                  subtitle: 'This password reset link is invalid or has expired. Request a new link to continue.',
                ),
                const SizedBox(height: AppSpacing.lg),
                FilledButton(
                  onPressed: () =>
                      AuthRepositoryScope.controllerOf(context).returnToLogin(),
                  child: const Text('Back to Login'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
