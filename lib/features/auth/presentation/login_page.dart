import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../settings/presentation/appearance_preference_panel.dart';
import '../domain/auth_callback.dart';
import '../domain/auth_session.dart';
import 'auth_motion_widgets.dart';
import 'auth_page_layout.dart';
import 'auth_repository_scope.dart';
import 'auth_status_card.dart';
import 'forgot_password_page.dart';
import 'sign_up_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const _compactFormWidthBreakpoint = 360.0;

  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _visible = false, _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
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
      value == null || value.isEmpty ? 'Enter your password.' : null;

  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (controller == null) {
      setState(
        () => _error = 'Supabase authentication is currently unavailable. Check your Supabase configuration and try again.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await controller.signIn(
        _email.text.trim(),
        _password.text,
      );
      if (!mounted) return;
      if (result case AuthOperationFailed(:final failure)) {
        setState(() => _error = failure.userMessage);
      } else {
        _password.clear();
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Something went wrong while signing in. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    final authUnavailable =
        AuthRepositoryScope.maybeOf(context) == null ||
        controller?.status == AuthSessionStatus.unavailable;

    return AuthPageLayout(
      title: 'Welcome back',
      subtitle: 'Sign in to continue your FitTrack journey.',
      motionConfig: AuthMotionConfig.login,
      animateContent: false,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthAnimatedVisibility(
            visible: authUnavailable,
            child: authUnavailable
                ? Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: AuthStatusCard(
                      key: const Key('login_unavailable_notice'),
                      tone: AuthStatusTone.info,
                      message:
                          AuthRepositoryScope.maybeUnavailableMessageOf(
                            context,
                          ) ??
                          'Supabase authentication is currently unavailable. '
                              'Check your Supabase configuration and try again.',
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (controller != null)
            AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final notice = controller.callbackNotice;
                final visibleNotice = notice != null && !notice.isSuccess
                    ? notice
                    : null;
                final icon = visibleNotice == null
                    ? Icons.error_outline_rounded
                    : switch (visibleNotice.kind) {
                        AuthCallbackKind.localDevPortMismatch =>
                          Icons.swap_horiz_rounded,
                        AuthCallbackKind.emailVerificationCrossDevice ||
                        AuthCallbackKind.recoveryCrossDevice ||
                        AuthCallbackKind.callbackCrossDevice =>
                          Icons.devices_outlined,
                        AuthCallbackKind.emailVerificationExpired ||
                        AuthCallbackKind.emailVerificationInvalid ||
                        AuthCallbackKind.recoveryExpired ||
                        AuthCallbackKind.recoveryInvalid =>
                          Icons.link_off_rounded,
                        AuthCallbackKind.emailVerificationSucceeded =>
                          Icons.mark_email_read_outlined,
                        AuthCallbackKind.callbackFailed =>
                          Icons.error_outline_rounded,
                      };
                return AuthAnimatedVisibility(
                  visible: visibleNotice != null,
                  contentKey: visibleNotice?.kind,
                  child: visibleNotice != null
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: AuthStatusCard(
                            key: const Key('login_callback_notice'),
                            tone: visibleNotice.isCrossDeviceOrPortMismatch
                                ? AuthStatusTone.info
                                : AuthStatusTone.error,
                            icon: icon,
                            title: visibleNotice.title,
                            message: visibleNotice.message,
                            liveRegion: true,
                            trailing: IconButton(
                              key: const Key('login_callback_notice_dismiss'),
                              tooltip: 'Dismiss notice',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: controller.clearCallbackNotice,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                );
              },
            ),
          AuthEntranceItem(
            begin: 0.18,
            end: 0.94,
            curve: FitTrackMotion.standard,
            offsetY: 14.0,
            child: LayoutBuilder(
              builder: (context, constraints) => AppCard(
                key: const Key('login_form_card'),
                padding: EdgeInsets.symmetric(
                  horizontal: constraints.maxWidth < _compactFormWidthBreakpoint
                      ? AppSpacing.sm
                      : AppSpacing.md,
                  vertical: AppSpacing.md,
                ),
                child: AutofillGroup(
                  child: Form(
                    key: _formKey,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          key: const Key('login_email'),
                          controller: _email,
                          enabled: !_busy,
                          decoration: const InputDecoration(
                            labelText: 'Email address',
                            hintText: 'you@example.com',
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [
                            AutofillHints.username,
                            AutofillHints.email,
                          ],
                          autocorrect: false,
                          validator: _validateEmail,
                          onChanged: (_) => _clearError(),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('login_password'),
                          controller: _password,
                          enabled: !_busy,
                          decoration: InputDecoration(
                            labelText: 'Password',
                            hintText: 'Enter your password',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: _visible
                                  ? 'Hide password'
                                  : 'Show password',
                              onPressed: _busy
                                  ? null
                                  : () => setState(() => _visible = !_visible),
                              icon: AuthIconCrossfade(
                                child: Icon(
                                  _visible
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  key: ValueKey<bool>(_visible),
                                ),
                              ),
                            ),
                          ),
                          obscureText: !_visible,
                          autofillHints: const [AutofillHints.password],
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: _busy ? null : (_) => _submit(),
                          validator: _validatePassword,
                          onChanged: (_) => _clearError(),
                        ),
                        AuthAnimatedVisibility(
                          visible: _error != null,
                          contentKey: _error,
                          child: _error != null
                              ? Padding(
                                  padding: const EdgeInsets.only(
                                    top: AppSpacing.md,
                                  ),
                                  child: AuthStatusCard(
                                    key: const Key('login_error_notice'),
                                    tone: AuthStatusTone.error,
                                    message: _error!,
                                    liveRegion: true,
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        AuthSubmitFeedback(
                          enabled: !_busy,
                          isLoading: _busy,
                          child: AppActionButton(
                            key: const Key('login_submit'),
                            label: _busy ? 'Signing in…' : 'Sign in',
                            isLoading: _busy,
                            expand: true,
                            onPressed: _busy ? null : _submit,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).push<void>(
                      authPageRoute<void>(
                        context,
                        builder: (_) => const ForgotPasswordPage(),
                      ),
                    ),
              child: const Text('Forgot password?'),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppActionButton(
            key: const Key('login_create_account'),
            label: 'Create account',
            variant: AppButtonVariant.secondary,
            leadingIcon: Icons.person_add_alt_1_rounded,
            expand: true,
            onPressed: _busy
                ? null
                : () => Navigator.of(context).push<void>(
                    authPageRoute<void>(
                      context,
                      builder: (_) =>
                          const SignUpPage(returnToExistingLogin: true),
                    ),
                  ),
          ),
          const SizedBox(height: AppSpacing.md),
          const AppearancePreferencePanel(),
        ],
      ),
    );
  }
}
