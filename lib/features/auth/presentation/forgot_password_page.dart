import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/auth_session.dart';
import 'auth_motion_widgets.dart';
import 'auth_page_layout.dart';
import 'auth_repository_scope.dart';
import 'auth_status_card.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});
  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  static const _compactFormWidthBreakpoint = 360.0;

  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _busy = false, _sent = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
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

  void _clearMessage() {
    if (_message != null) setState(() => _message = null);
  }

  Future<void> _send() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (controller == null) {
      setState(
        () =>
            _message = 'We could not send the reset request. Please try again.',
      );
      return;
    }
    final recoveryRedirectUri = AuthRepositoryScope.maybeRecoveryRedirectUriOf(
      context,
    );
    setState(() {
      _busy = true;
      _message = null;
      _sent = false;
    });
    try {
      final result = await controller.sendPasswordRecovery(
        _email.text.trim(),
        recoveryRedirectUri,
      );
      if (!mounted) return;
      switch (result) {
        case AuthOperationSuccess():
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() => _sent = true);
        case AuthOperationFailed(:final failure):
          setState(() => _message = failure.userMessage);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message =
              'We could not send the reset request. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPageLayout(
      appBar: AppBar(title: const Text('Password recovery')),
      compactBrandHeader: true,
      motionConfig: AuthMotionConfig.recovery,
      animateContent: false,
      footerVisible: !_sent,
      title: _sent ? 'Check your email' : 'Forgot password',
      subtitle: _sent
          ? 'Your password reset request has been received.'
          : 'Enter your account email and we’ll send instructions to reset '
                'your password.',
      content: AuthEntranceItem(
        begin: 0.18,
        end: 0.94,
        curve: FitTrackMotion.standard,
        offsetY: 14.0,
        child: AuthAnimatedStateSwitch(
          child: _sent
              ? KeyedSubtree(
                  key: const ValueKey<String>('recovery_state_success'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AuthStatusCard(
                        key: Key('recovery_success_notice'),
                        tone: AuthStatusTone.success,
                        icon: Icons.mark_email_read_outlined,
                        animateIcon: true,
                        message:
                            'If the address is eligible, password reset '
                            'instructions will be sent. Open the secure link '
                            'in this same browser or device where you '
                            'requested the reset.',
                        liveRegion: true,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      AppActionButton(
                        key: const Key('recovery_back_to_sign_in'),
                        label: 'Back to Sign in',
                        variant: AppButtonVariant.secondary,
                        expand: true,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ],
                  ),
                )
              : KeyedSubtree(
                  key: const ValueKey<String>('recovery_state_form'),
                  child: LayoutBuilder(
                    builder: (context, constraints) => AppCard(
                      key: const Key('recovery_form_card'),
                      padding: EdgeInsets.symmetric(
                        horizontal:
                            constraints.maxWidth < _compactFormWidthBreakpoint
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
                                key: const Key('recovery_email'),
                                controller: _email,
                                enabled: !_busy,
                                decoration: const InputDecoration(
                                  labelText: 'Email address',
                                  hintText: 'you@example.com',
                                  prefixIcon: Icon(Icons.email_outlined),
                                ),
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.done,
                                autofillHints: const [AutofillHints.email],
                                autocorrect: false,
                                validator: _validateEmail,
                                onChanged: (_) => _clearMessage(),
                                onFieldSubmitted: _busy ? null : (_) => _send(),
                              ),
                              AuthAnimatedVisibility(
                                visible: _message != null,
                                contentKey: _message,
                                child: _message != null
                                    ? Padding(
                                        padding: const EdgeInsets.only(
                                          top: AppSpacing.md,
                                        ),
                                        child: AuthStatusCard(
                                          key: const Key(
                                            'recovery_error_notice',
                                          ),
                                          tone: AuthStatusTone.error,
                                          message: _message!,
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
                                  key: const Key('send_reset_link'),
                                  label: _busy
                                      ? 'Sending reset link…'
                                      : 'Send reset link',
                                  isLoading: _busy,
                                  expand: true,
                                  onPressed: _busy ? null : _send,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
      footer: Center(
        child: TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
          child: const Text('Back to Sign in'),
        ),
      ),
    );
  }
}
