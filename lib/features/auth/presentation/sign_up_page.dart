import 'package:flutter/material.dart';

import '../../../core/config/supabase_config.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../profile/presentation/profile_completion_gate.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../domain/auth_session.dart';
import '../domain/registration.dart';
import '../domain/password_policy.dart';
import 'auth_repository_scope.dart';
import 'login_page.dart';
import 'auth_page_layout.dart';

/// Responsive email-and-password registration screen.
class SignUpPage extends StatefulWidget {
  const SignUpPage({this.returnToExistingLogin = false, super.key});

  final bool returnToExistingLogin;

  @override
  State<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends State<SignUpPage> {
  static const _submitKey = Key('sign_up_submit');
  static const _passwordKey = Key('sign_up_password');
  static const _confirmPasswordKey = Key('sign_up_confirm_password');

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _passwordVisible = false;
  bool _confirmPasswordVisible = false;
  bool _isSubmitting = false;
  String? _message;
  bool _isSuccess = false;
  RegistrationStatus? _successStatus;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting || !(_formKey.currentState?.validate() ?? false)) return;

    final repository = AuthRepositoryScope.maybeOf(context);
    if (repository == null) {
      setState(() {
        _message = AuthRepositoryScope.maybeUnavailableMessageOf(context) ?? 'Supabase authentication is currently unavailable. Check your Supabase configuration and try again.';
        _isSuccess = false;
      });
      return;
    }

    final request = RegistrationRequest(
      fullName: _nameController.text.trim(),
      email: _emailController.text.trim(),
      password: _passwordController.text,
      emailRedirectTo: SupabaseConfig.validAuthRedirectUriOrNull(
        AuthRepositoryScope.maybeSignupRedirectUriOf(context),
      ),
    );

    setState(() {
      _isSubmitting = true;
      _message = null;
      _isSuccess = false;
    });

    try {
      final result = await repository.register(request);
      if (!mounted) return;
      switch (result) {
        case RegistrationSuccess(:final status):
          _passwordController.clear();
          _confirmPasswordController.clear();
          setState(() {
            _successStatus = status;
            _isSuccess = true;
          });
        case RegistrationFailed(:final failure):
          setState(() {
            _message = failure.userMessage;
            _isSuccess = false;
          });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _message = 'Something went wrong while creating your account. Please try again.';
        _isSuccess = false;
      });
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _clearMessage() {
    if (_message != null) setState(() => _message = null);
  }

  String? _validateName(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'Enter your full name.';
    if (name.length > 80) return 'Name must be 80 characters or fewer.';
    return null;
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Enter your email address.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  String? _validatePassword(String? value) =>
      validatePasswordPolicy(value, emptyMessage: 'Enter a password.');

  String? _validateConfirmation(String? value) {
    if (value == null || value.isEmpty) return 'Confirm your password.';
    if (value != _passwordController.text) return 'Passwords do not match.';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final needsConfirmation =
        _successStatus == RegistrationStatus.emailConfirmationRequired;
    return AuthPageLayout(
      title: _isSuccess
          ? needsConfirmation
                ? 'Check your email'
                : 'Account created'
          : 'Create your account',
      subtitle: _isSuccess
          ? needsConfirmation
                ? 'Your registration request has been received.'
                : 'Your FitTrack account is ready.'
          : 'Create your account to get started with FitTrack.',
      content: !_isSuccess
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _StatusCard(
                  icon: Icons.mark_email_unread_outlined,
                  message: 'Email verification may be required before you can sign in.',
                ),
                const SizedBox(height: AppSpacing.md),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final form = AutofillGroup(
                      child: Form(
                        key: _formKey,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              key: const Key('sign_up_full_name'),
                              controller: _nameController,
                              decoration: const InputDecoration(
                                labelText: 'Full name',
                                hintText: 'Your name',
                                prefixIcon: Icon(Icons.person_outline_rounded),
                              ),
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.name],
                              maxLength: 80,
                              buildCounter: (
                                context, {
                                required currentLength,
                                required isFocused,
                                maxLength,
                              }) => null,
                              validator: _validateName,
                              onChanged: (_) => _clearMessage(),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              key: const Key('sign_up_email'),
                              controller: _emailController,
                              decoration: const InputDecoration(
                                labelText: 'Email address',
                                hintText: 'you@example.com',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.email],
                              autocorrect: false,
                              validator: _validateEmail,
                              onChanged: (_) => _clearMessage(),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              key: _passwordKey,
                              controller: _passwordController,
                              decoration: InputDecoration(
                                labelText: 'Password',
                                hintText: 'At least 8 characters',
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
                              onChanged: (_) => _clearMessage(),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              key: _confirmPasswordKey,
                              controller: _confirmPasswordController,
                              decoration: InputDecoration(
                                labelText: 'Confirm password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: _confirmPasswordVisible
                                      ? 'Hide password'
                                      : 'Show password',
                                  onPressed: () => setState(
                                    () => _confirmPasswordVisible =
                                        !_confirmPasswordVisible,
                                  ),
                                  icon: Icon(
                                    _confirmPasswordVisible
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                  ),
                                ),
                              ),
                              obscureText: !_confirmPasswordVisible,
                              autofillHints: const [AutofillHints.newPassword],
                              autocorrect: false,
                              enableSuggestions: false,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => _submit(),
                              validator: _validateConfirmation,
                              onChanged: (_) => _clearMessage(),
                            ),
                            if (_message != null) ...[
                              const SizedBox(height: AppSpacing.md),
                              _StatusCard(
                                icon: Icons.info_outline_rounded,
                                message: _message!,
                                isError: !_isSuccess,
                              ),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            FilledButton(
                              key: _submitKey,
                              onPressed: _isSubmitting ? null : _submit,
                              child: _isSubmitting
                                  ? const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox.square(
                                          dimension: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                        SizedBox(width: AppSpacing.sm),
                                        Text('Creating account…'),
                                      ],
                                    )
                                  : const Text('Create Account'),
                            ),
                          ],
                        ),
                      ),
                    );
                    return constraints.maxWidth < 360
                        ? form
                        : AppCard(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: form,
                          );
                  },
                ),
              ],
            )
          : _RegistrationSuccess(
              status: _successStatus!,
              returnToExistingLogin: widget.returnToExistingLogin,
            ),
      footer: _isSuccess
          ? null
          : Center(
              child: _FutureSignInAction(
                returnToExistingLogin: widget.returnToExistingLogin,
              ),
            ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.message,
    this.isError = false,
    this.isSuccess = false,
  });

  final IconData icon;
  final String message;
  final bool isError;
  final bool isSuccess;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final semantic = Theme.of(context).extension<AppSemanticColors>();
    final color = isError
        ? colors.onErrorContainer
        : isSuccess
        ? semantic?.onSuccessContainer ?? colors.onPrimaryContainer
        : semantic?.onInfoContainer ?? colors.onPrimaryContainer;
    final surfaceColor = isError
        ? colors.errorContainer
        : isSuccess
        ? semantic?.successContainer ?? colors.primaryContainer
        : semantic?.infoContainer ?? colors.primaryContainer;

    return Semantics(
      liveRegion: true,
      child: AppCard(
        color: surfaceColor,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _navigateToSignIn(
  BuildContext context, {
  required bool returnToExistingLogin,
}) {
  final navigator = Navigator.of(context);
  if (returnToExistingLogin && navigator.canPop()) {
    navigator.pop();
    return;
  }
  navigator.push<void>(
    MaterialPageRoute<void>(builder: (_) => const LoginPage()),
  );
}

void _continueAfterSignUp(
  BuildContext context, {
  required bool returnToExistingLogin,
}) {
  final navigator = Navigator.of(context);
  final controller = AuthRepositoryScope.maybeControllerOf(context);
  if (controller?.status == AuthSessionStatus.authenticated) {
    if (navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
      return;
    }
    navigator.pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => ProfileCompletionGate(
          repositories: ProfileRepositoryScope.maybeOf(context),
          sessionController: controller!,
        ),
      ),
    );
    return;
  }
  _navigateToSignIn(
    context,
    returnToExistingLogin: returnToExistingLogin,
  );
}

class _FutureSignInAction extends StatelessWidget {
  const _FutureSignInAction({required this.returnToExistingLogin});

  final bool returnToExistingLogin;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      const Text('Already have an account?'),
      TextButton(
        onPressed: () => _navigateToSignIn(
          context,
          returnToExistingLogin: returnToExistingLogin,
        ),
        child: const Text('Sign in'),
      ),
    ],
  );
}

class _RegistrationSuccess extends StatelessWidget {
  const _RegistrationSuccess({
    required this.status,
    required this.returnToExistingLogin,
  });

  final RegistrationStatus status;
  final bool returnToExistingLogin;

  @override
  Widget build(BuildContext context) {
    final needsConfirmation =
        status == RegistrationStatus.emailConfirmationRequired;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatusCard(
          icon: needsConfirmation
              ? Icons.mark_email_read_outlined
              : Icons.check_circle_outline_rounded,
          message: needsConfirmation
              ? 'If an account can be created, a verification email will be sent to the address you provided. Follow its instructions before signing in.'
              : 'Your account was created and you are signed in. Continue to get started with FitTrack.',
          isSuccess: true,
        ),
        const SizedBox(height: AppSpacing.lg),
        if (needsConfirmation)
          AppActionButton(
            key: const Key('sign_up_back_to_sign_in'),
            label: 'Back to Sign in',
            variant: AppButtonVariant.secondary,
            expand: true,
            onPressed: () => _navigateToSignIn(
              context,
              returnToExistingLogin: returnToExistingLogin,
            ),
          )
        else
          AppActionButton(
            key: const Key('sign_up_continue'),
            label: 'Continue to FitTrack',
            variant: AppButtonVariant.primary,
            expand: true,
            onPressed: () => _continueAfterSignUp(
              context,
              returnToExistingLogin: returnToExistingLogin,
            ),
          ),
      ],
    );
  }
}
