import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/auth_session.dart';
import '../domain/password_policy.dart';
import 'auth_repository_scope.dart';

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key});

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmation = TextEditingController();
  bool _currentVisible = false;
  bool _newVisible = false;
  bool _confirmationVisible = false;
  bool _busy = false;
  String? _error;
  bool _succeeded = false;

  @override
  void dispose() {
    _current.clear();
    _newPassword.clear();
    _confirmation.clear();
    _current.dispose();
    _newPassword.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  String? _validateCurrent(String? value) =>
      value == null || value.isEmpty ? 'Enter your current password.' : null;

  String? _validateNew(String? value) {
    final policyMessage = validateNewPassword(value);
    if (policyMessage != null) return policyMessage;
    if (value == _current.text) {
      return 'Choose a new password that differs from your current password.';
    }
    return null;
  }

  String? _validateConfirmation(String? value) {
    if (value == null || value.isEmpty) return 'Confirm your new password.';
    if (value != _newPassword.text) return 'Passwords do not match.';
    return null;
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final controller = AuthRepositoryScope.controllerOf(context);
    setState(() {
      _busy = true;
      _error = null;
      _succeeded = false;
    });
    try {
      final result = await controller.changeSignedInPassword(
        currentPassword: _current.text,
        newPassword: _newPassword.text,
      );
      if (!mounted) return;
      if (result case AuthOperationFailed(:final failure)) {
        setState(() => _error = failure.userMessage);
      } else {
        _clearSecrets();
        setState(() => _succeeded = true);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'We could not update your password. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clearSecrets() {
    _current.clear();
    _newPassword.clear();
    _confirmation.clear();
  }

  Widget _passwordField({
    required String label,
    required Key key,
    required TextEditingController controller,
    required bool visible,
    required VoidCallback toggleVisibility,
    required String? Function(String?) validator,
    required Iterable<String> autofillHints,
    TextInputAction textInputAction = TextInputAction.next,
    ValueChanged<String>? onSubmitted,
  }) => TextFormField(
    key: key,
    controller: controller,
    enabled: !_busy,
    obscureText: !visible,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: autofillHints,
    textInputAction: textInputAction,
    validator: validator,
    onFieldSubmitted: _busy ? null : onSubmitted,
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: const Icon(Icons.lock_outline),
      suffixIcon: IconButton(
        tooltip: visible ? 'Hide password' : 'Show password',
        onPressed: _busy ? null : toggleVisibility,
        icon: Icon(
          visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    return Scaffold(
      appBar: AppBar(title: const Text('Change password')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.pageContentCompact,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionHeader(
                    title: 'Secure your account',
                    subtitle: 'Confirm your current password before choosing a new one.',
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _passwordField(
                          label: 'Current password',
                          key: const Key('current_password'),
                          controller: _current,
                          visible: _currentVisible,
                          toggleVisibility: () => setState(
                            () => _currentVisible = !_currentVisible,
                          ),
                          validator: _validateCurrent,
                          autofillHints: const [AutofillHints.password],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _passwordField(
                          label: 'New password',
                          key: const Key('signed_in_new_password'),
                          controller: _newPassword,
                          visible: _newVisible,
                          toggleVisibility: () =>
                              setState(() => _newVisible = !_newVisible),
                          validator: _validateNew,
                          autofillHints: const [AutofillHints.newPassword],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'At least 8 characters with at least one letter and one number.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _passwordField(
                          label: 'Confirm new password',
                          key: const Key('signed_in_confirm_password'),
                          controller: _confirmation,
                          visible: _confirmationVisible,
                          toggleVisibility: () => setState(
                            () => _confirmationVisible = !_confirmationVisible,
                          ),
                          validator: _validateConfirmation,
                          autofillHints: const [AutofillHints.newPassword],
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submit(),
                        ),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Semantics(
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
                                  color: colors.onErrorContainer,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    _error!,
                                    key: const Key('change_password_error'),
                                    style: theme.textTheme.bodyMedium?.copyWith(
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
                  ],
                  if (_succeeded) ...[
                    const SizedBox(height: AppSpacing.md),
                    Semantics(
                      container: true,
                      liveRegion: true,
                      label: 'Your password was updated successfully.',
                      child: ExcludeSemantics(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color:
                                semantic?.successContainer ??
                                colors.secondaryContainer,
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
                                  Icons.check_circle_outline,
                                  color:
                                      semantic?.onSuccessContainer ??
                                      colors.onSecondaryContainer,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    'Your password was updated successfully.',
                                    key: const Key('change_password_success'),
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color:
                                          semantic?.onSuccessContainer ??
                                          colors.onSecondaryContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  AppActionButton(
                    key: const Key('change_password_submit'),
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
    );
  }
}
