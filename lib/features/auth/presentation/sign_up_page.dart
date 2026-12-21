import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../core/config/supabase_config.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/fit_track_logo_mark.dart';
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

enum _SignUpField { fullName, email, password, confirmPassword }

class _SignUpPageState extends State<SignUpPage> {
  static const _submitKey = Key('sign_up_submit');
  static const _passwordKey = Key('sign_up_password');
  static const _confirmPasswordKey = Key('sign_up_confirm_password');
  static const _compactFormWidthBreakpoint = 360.0;
  static const _maxFullNameLength = 80;

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _nameFocusNode = FocusNode();
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _confirmPasswordFocusNode = FocusNode();
  final Set<_SignUpField> _validatedFields = <_SignUpField>{};

  bool _passwordVisible = false;
  bool _confirmPasswordVisible = false;
  bool _submitted = false;
  bool _isSubmitting = false;
  String? _message;
  bool _isSuccess = false;
  RegistrationStatus? _successStatus;

  @override
  void initState() {
    super.initState();
    _registerFocusValidation(_nameFocusNode, _SignUpField.fullName);
    _registerFocusValidation(_emailFocusNode, _SignUpField.email);
    _registerFocusValidation(_passwordFocusNode, _SignUpField.password);
    _registerFocusValidation(
      _confirmPasswordFocusNode,
      _SignUpField.confirmPassword,
    );
  }

  void _registerFocusValidation(FocusNode node, _SignUpField field) {
    node.addListener(() {
      if (node.hasFocus || !mounted) return;
      void validateOnBlur() {
        if (!mounted) return;
        setState(() => _validatedFields.add(field));
        node.context
            ?.findAncestorStateOfType<FormFieldState<String>>()
            ?.validate();
      }

      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) => validateOnBlur());
      } else {
        validateOnBlur();
      }
    });
  }

  AutovalidateMode _autovalidateModeFor(_SignUpField field) =>
      (_submitted || _validatedFields.contains(field))
      ? AutovalidateMode.onUserInteraction
      : AutovalidateMode.disabled;

  @override
  void dispose() {
    _nameFocusNode.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!_submitted) {
      setState(() => _submitted = true);
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final repository = AuthRepositoryScope.maybeOf(context);
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (repository == null ||
        controller?.status == AuthSessionStatus.unavailable) {
      final customUnavailable = AuthRepositoryScope.maybeUnavailableMessageOf(
        context,
      )?.trim();
      setState(() {
        _message = (customUnavailable != null && customUnavailable.isNotEmpty)
            ? customUnavailable
            : 'Supabase authentication is currently unavailable. Check your Supabase configuration and try again.';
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
    if (name.length > _maxFullNameLength) {
      return 'Name must be 80 characters or fewer.';
    }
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
      brandHeader: const _SignUpBrandHeader(),
      brandPanel: const _SignUpBrandPanel(),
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
                  key: Key('sign_up_info_notice'),
                  icon: Icons.mark_email_unread_outlined,
                  message: 'Email verification may be required before you can sign in.',
                ),
                const SizedBox(height: AppSpacing.md),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final form = AutofillGroup(
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              key: const Key('sign_up_full_name'),
                              controller: _nameController,
                              focusNode: _nameFocusNode,
                              enabled: !_isSubmitting,
                              autovalidateMode: _autovalidateModeFor(
                                _SignUpField.fullName,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Full name',
                                hintText: 'Your name',
                                prefixIcon: Icon(Icons.person_outline_rounded),
                              ),
                              keyboardType: TextInputType.name,
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.name],
                              maxLength: _maxFullNameLength,
                              maxLengthEnforcement: MaxLengthEnforcement.none,
                              buildCounter:
                                  (
                                    context, {
                                    required currentLength,
                                    required isFocused,
                                    maxLength,
                                  }) {
                                    final effectiveLimit =
                                        maxLength ?? _maxFullNameLength;
                                    final effectiveLength = _nameController.text
                                        .trim()
                                        .length;
                                    return Text(
                                      '$effectiveLength/$effectiveLimit characters',
                                      key: const Key(
                                        'sign_up_full_name_counter',
                                      ),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color:
                                                effectiveLength > effectiveLimit
                                                ? Theme.of(context)
                                                      .colorScheme
                                                      .error
                                                : Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                          ),
                                    );
                                  },
                              validator: _validateName,
                              onChanged: (_) => _clearMessage(),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              key: const Key('sign_up_email'),
                              controller: _emailController,
                              focusNode: _emailFocusNode,
                              enabled: !_isSubmitting,
                              autovalidateMode: _autovalidateModeFor(
                                _SignUpField.email,
                              ),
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
                              focusNode: _passwordFocusNode,
                              enabled: !_isSubmitting,
                              autovalidateMode: _autovalidateModeFor(
                                _SignUpField.password,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                hintText: 'At least 8 characters',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: _passwordVisible
                                      ? 'Hide password'
                                      : 'Show password',
                                  onPressed: _isSubmitting
                                      ? null
                                      : () => setState(
                                          () => _passwordVisible =
                                              !_passwordVisible,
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
                              onChanged: (_) {
                                _clearMessage();
                                if (_confirmPasswordController
                                    .text
                                    .isNotEmpty) {
                                  if (!_validatedFields.contains(
                                    _SignUpField.confirmPassword,
                                  )) {
                                    setState(
                                      () => _validatedFields.add(
                                        _SignUpField.confirmPassword,
                                      ),
                                    );
                                  }
                                  _confirmPasswordFocusNode.context
                                      ?.findAncestorStateOfType<
                                        FormFieldState<String>
                                      >()
                                      ?.validate();
                                }
                              },
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'At least 8 characters with at least one letter and one number.',
                              key: const Key('sign_up_password_requirements'),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              key: _confirmPasswordKey,
                              controller: _confirmPasswordController,
                              focusNode: _confirmPasswordFocusNode,
                              enabled: !_isSubmitting,
                              autovalidateMode: _autovalidateModeFor(
                                _SignUpField.confirmPassword,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Confirm password',
                                hintText: 'Re-enter your password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: _confirmPasswordVisible
                                      ? 'Hide confirm password'
                                      : 'Show confirm password',
                                  onPressed: _isSubmitting
                                      ? null
                                      : () => setState(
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
                                key: const Key('sign_up_error_notice'),
                                icon: _isSuccess
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.error_outline_rounded,
                                message: _message!,
                                isError: !_isSuccess,
                                liveRegion: true,
                              ),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            AppActionButton(
                              key: _submitKey,
                              label: _isSubmitting
                                  ? 'Creating account…'
                                  : 'Create account',
                              isLoading: _isSubmitting,
                              expand: true,
                              onPressed: _isSubmitting ? null : _submit,
                            ),
                          ],
                        ),
                      ),
                    );
                    return AppCard(
                      key: const Key('sign_up_form_card'),
                      padding: EdgeInsets.symmetric(
                        horizontal:
                            constraints.maxWidth < _compactFormWidthBreakpoint
                            ? AppSpacing.sm
                            : AppSpacing.md,
                        vertical: AppSpacing.md,
                      ),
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
                enabled: !_isSubmitting,
              ),
            ),
    );
  }
}

class _SignUpBrandHeader extends StatelessWidget {
  const _SignUpBrandHeader();

  static const _compactWidthBreakpoint = 280.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < _compactWidthBreakpoint;
        return Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const ExcludeSemantics(
              child: FitTrackLogoMark(size: AppSizes.compactIconWell),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'FitTrack',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                  if (!narrow)
                    Text(
                      'Your fitness, in one place.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SignUpBrandPanel extends StatelessWidget {
  const _SignUpBrandPanel();

  static const _minHeight = 560.0;
  static const _logoSize = 56.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      key: const Key('auth_brand_panel'),
      constraints: const BoxConstraints(minHeight: _minHeight),
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: AppColors.midnightNavy,
        borderRadius: BorderRadius.circular(AppRadii.hero),
        border: isDark ? Border.all(color: AppColors.darkOutlineVariant) : null,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ExcludeSemantics(
              child: FitTrackLogoMark(
                size: _logoSize,
                borderRadius: AppRadii.button,
                showBorder: true,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'FitTrack',
              style: theme.textTheme.headlineLarge?.copyWith(
                color: AppColors.darkText,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Your fitness, in one place.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: AppColors.darkMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ExcludeSemantics(
              child: Container(
                width: AppSizes.compactIconWell,
                height: AppSpacing.xs,
                decoration: BoxDecoration(
                  color: AppColors.electricLime,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            const _BrandHighlight(
              text: 'Log workouts and track personal progress',
            ),
            const SizedBox(height: AppSpacing.sm),
            const _BrandHighlight(
              text: 'Monitor daily nutrition, hydration, and steps',
            ),
            const SizedBox(height: AppSpacing.sm),
            const _BrandHighlight(
              text: 'Keep your fitness profile synced across sessions',
            ),
          ],
        ),
      ),
    );
  }
}

class _BrandHighlight extends StatelessWidget {
  const _BrandHighlight({required this.text});

  static const _iconTopInset = 2.0;
  static const _iconSize = 18.0;

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: _iconTopInset),
          child: Icon(
            Icons.check_circle_outline_rounded,
            color: AppColors.electricLime,
            size: _iconSize,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.darkText,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.message,
    this.isError = false,
    this.isSuccess = false,
    this.liveRegion = false,
    super.key,
  });

  final IconData icon;
  final String message;
  final bool isError;
  final bool isSuccess;
  final bool liveRegion;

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

    final card = AppCard(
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
    );

    if (!liveRegion) {
      return card;
    }

    return Semantics(liveRegion: true, child: card);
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
  _navigateToSignIn(context, returnToExistingLogin: returnToExistingLogin);
}

class _FutureSignInAction extends StatelessWidget {
  const _FutureSignInAction({
    required this.returnToExistingLogin,
    this.enabled = true,
  });

  final bool returnToExistingLogin;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      const Text('Already have an account?'),
      TextButton(
        onPressed: enabled
            ? () => _navigateToSignIn(
                context,
                returnToExistingLogin: returnToExistingLogin,
              )
            : null,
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
          key: const Key('sign_up_success_notice'),
          icon: needsConfirmation
              ? Icons.mark_email_read_outlined
              : Icons.check_circle_outline_rounded,
          message: needsConfirmation
              ? 'If an account can be created, a verification email will be sent to the address you provided. Follow its instructions before signing in.'
              : 'Your account was created and you are signed in. Continue to get started with FitTrack.',
          isSuccess: true,
          liveRegion: true,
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
