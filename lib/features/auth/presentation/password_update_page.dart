import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/auth_callback.dart';
import '../domain/auth_session.dart';
import '../domain/password_policy.dart';
import 'auth_page_layout.dart';
import 'auth_repository_scope.dart';
import 'auth_status_card.dart';
import 'forgot_password_page.dart';

class PasswordUpdatePage extends StatefulWidget {
  const PasswordUpdatePage({super.key});
  @override
  State<PasswordUpdatePage> createState() => _PasswordUpdatePageState();
}

class _PasswordUpdatePageState extends State<PasswordUpdatePage> {
  static const _compactFormWidthBreakpoint = 360.0;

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

  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (controller == null) {
      setState(
        () => _error = 'We could not update your password. Request a new reset link and try again.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await controller.updatePassword(_password.text);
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
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (controller == null) {
      setState(
        () =>
            _error = 'We could not leave password recovery. Please try again.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await controller.cancelPasswordRecovery();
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
    final theme = Theme.of(context);
    return AuthPageLayout(
      appBar: AppBar(title: const Text('Update password')),
      compactBrandHeader: true,
      title: 'Choose a new password',
      subtitle: 'Set a strong password for your FitTrack account.',
      content: LayoutBuilder(
        builder: (context, constraints) => AppCard(
          key: const Key('password_update_form_card'),
          padding: EdgeInsets.symmetric(
            horizontal: constraints.maxWidth < _compactFormWidthBreakpoint
                ? AppSpacing.sm
                : AppSpacing.md,
            vertical: AppSpacing.md,
          ),
          child: AutofillGroup(
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    key: const Key('new_password'),
                    controller: _password,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: 'New password',
                      hintText: 'At least 8 characters',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: _passwordVisible
                            ? 'Hide password'
                            : 'Show password',
                        onPressed: _busy
                            ? null
                            : () => setState(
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
                    onChanged: (_) => _clearError(),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'At least 8 characters with at least one letter and one number.',
                    key: const Key('password_update_requirements'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    key: const Key('confirm_new_password'),
                    controller: _confirm,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: 'Confirm new password',
                      hintText: 'Re-enter your password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: _confirmVisible
                            ? 'Hide confirm password'
                            : 'Show confirm password',
                        onPressed: _busy
                            ? null
                            : () => setState(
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
                    onFieldSubmitted: _busy ? null : (_) => _submit(),
                    validator: _validateConfirmation,
                    onChanged: (_) => _clearError(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    AuthStatusCard(
                      key: const Key('password_update_error_notice'),
                      tone: AuthStatusTone.error,
                      message: _error!,
                      liveRegion: true,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  AppActionButton(
                    key: const Key('update_password'),
                    label: _busy ? 'Updating password…' : 'Update password',
                    isLoading: _busy,
                    expand: true,
                    onPressed: _busy ? null : _submit,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      footer: Center(
        child: TextButton(
          key: const Key('cancel_password_recovery'),
          onPressed: _busy ? null : _cancelRecovery,
          child: const Text('Cancel and return to login'),
        ),
      ),
    );
  }
}

class PasswordRecoveryUnavailablePage extends StatelessWidget {
  const PasswordRecoveryUnavailablePage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    final notice = controller?.callbackNotice;
    final recoveryNotice =
        notice != null && notice.isRecoveryFailure ? notice : null;
    final icon =
        recoveryNotice?.kind == AuthCallbackKind.recoveryCrossDevice
        ? Icons.devices_outlined
        : Icons.link_off_rounded;
    final title = recoveryNotice?.title ?? 'Reset link unavailable';
    final subtitle = recoveryNotice != null
        ? 'Request a new password reset link on this device to continue.'
        : 'This password reset link is invalid or has expired. Request a new link to continue.';
    final message =
        recoveryNotice?.message ??
        'Request a new password reset link from the sign-in screen to choose a new password.';

    return AuthPageLayout(
      compactBrandHeader: true,
      title: title,
      subtitle: subtitle,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthStatusCard(
            key: const Key('recovery_unavailable_notice'),
            tone: AuthStatusTone.error,
            icon: icon,
            message: message,
            liveRegion: true,
          ),
          const SizedBox(height: AppSpacing.lg),
          AppActionButton(
            key: const Key('recovery_unavailable_back_to_sign_in'),
            label: 'Back to Sign in',
            variant: AppButtonVariant.primary,
            expand: true,
            onPressed: () => controller?.returnToLogin(),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(
            key: const Key('recovery_unavailable_request_new'),
            onPressed: () {
              final navigator = Navigator.of(context);
              controller?.returnToLogin();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!navigator.mounted) return;
                navigator.push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const ForgotPasswordPage(),
                  ),
                );
              });
            },
            child: const Text('Request a new reset link'),
          ),
        ],
      ),
    );
  }
}
