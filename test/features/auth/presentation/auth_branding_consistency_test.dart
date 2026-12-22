import 'dart:async';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_brand_header.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/auth/presentation/auth_status_card.dart';
import 'package:fittrack/features/auth/presentation/change_password_page.dart';
import 'package:fittrack/features/auth/presentation/forgot_password_page.dart';
import 'package:fittrack/features/auth/presentation/login_page.dart';
import 'package:fittrack/features/auth/presentation/password_update_page.dart';
import 'package:fittrack/features/auth/presentation/sign_up_page.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/fit_track_logo_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';

class _PendingAuthRepository extends FakeAuthRepository {
  _PendingAuthRepository({super.initialStatus});

  Completer<AuthOperationResult>? loginCompleter;
  Completer<AuthOperationResult>? recoveryCompleter;
  Completer<AuthOperationResult>? passwordUpdateCompleter;

  @override
  Future<AuthOperationResult> signInWithPassword(
    String email,
    String password,
  ) {
    final completer = loginCompleter;
    if (completer != null) {
      loginCalls++;
      return completer.future;
    }
    return super.signInWithPassword(email, password);
  }

  @override
  Future<AuthOperationResult> sendPasswordRecovery(
    String email,
    String redirectTo,
  ) {
    final completer = recoveryCompleter;
    if (completer != null) {
      recoveryCalls++;
      recoveryEmail = email;
      recoveryRedirect = redirectTo;
      return completer.future;
    }
    return super.sendPasswordRecovery(email, redirectTo);
  }

  @override
  Future<AuthOperationResult> updatePassword(String password) {
    final completer = passwordUpdateCompleter;
    if (completer != null) {
      passwordUpdateCalls++;
      updatedPassword = password;
      return completer.future;
    }
    return super.updatePassword(password);
  }
}

void main() {
  group('Unified FitTrack auth branding', () {
    testWidgets(
      'mobile and desktop auth pages use FitTrackLogoMark and never render legacy dumbbell icon',
      (tester) async {
        final pages = <String, Widget>{
          'LoginPage': const LoginPage(),
          'SignUpPage': const SignUpPage(),
          'ForgotPasswordPage': const ForgotPasswordPage(),
          'PasswordUpdatePage': const PasswordUpdatePage(),
          'PasswordRecoveryUnavailablePage':
              const PasswordRecoveryUnavailablePage(),
        };

        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final isDark = theme.brightness == Brightness.dark;
          for (final entry in pages.entries) {
            // Mobile viewport uses AuthBrandHeader + FitTrackLogoMark.
            tester.view.physicalSize = const Size(360, 800);
            await tester.pumpWidget(
              MaterialApp(theme: theme, home: entry.value),
            );
            await _pumpSettleSafe(tester);

            expect(
              tester.takeException(),
              isNull,
              reason: '${entry.key} mobile (${theme.brightness})',
            );
            expect(find.byType(AuthBrandHeader), findsOneWidget);
            expect(find.byType(FitTrackLogoMark), findsOneWidget);
            expect(find.byIcon(Icons.fitness_center_rounded), findsNothing);
            final wordmark = tester.widget<Text>(
              find.descendant(
                of: find.byType(AuthBrandHeader),
                matching: find.text('FitTrack'),
              ),
            );
            expect(wordmark.style?.color, theme.colorScheme.onSurface);

            // Desktop viewport uses Midnight Navy brand panel + FitTrackLogoMark.
            tester.view.physicalSize = const Size(1280, 900);
            await tester.pumpWidget(
              MaterialApp(theme: theme, home: entry.value),
            );
            await _pumpSettleSafe(tester);

            expect(
              tester.takeException(),
              isNull,
              reason: '${entry.key} desktop (${theme.brightness})',
            );
            final panelFinder = find.byKey(const Key('auth_brand_panel'));
            expect(panelFinder, findsOneWidget);
            expect(
              find.descendant(
                of: panelFinder,
                matching: find.byType(FitTrackLogoMark),
              ),
              findsOneWidget,
            );
            expect(find.byIcon(Icons.fitness_center_rounded), findsNothing);

            final panel = tester.widget<Container>(panelFinder);
            final decoration = panel.decoration! as BoxDecoration;
            expect(decoration.color, AppColors.midnightNavy);
            if (isDark) {
              expect(decoration.border, isNotNull);
            } else {
              expect(decoration.border, isNull);
            }
          }
        }
      },
    );

    testWidgets(
      'mobile AuthBrandHeader renders framed accent bar and differentiates primary vs compact recovery logo sizes across 320px, 400px, and 720px',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final brand = theme.extension<AppBrandColors>()!;
          for (final width in const [320.0, 400.0, 720.0]) {
            tester.view.physicalSize = Size(width, 900);

            // Primary flow (LoginPage) uses 48px FitTrackLogoMark.
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: const LoginPage(),
              ),
            );
            await _pumpSettleSafe(tester);

            expect(
              find.byKey(const Key('auth_brand_header_surface')),
              findsOneWidget,
            );
            final accentBar = find.byKey(const Key('auth_brand_accent_bar'));
            expect(accentBar, findsOneWidget);
            final coloredBoxes = tester
                .widgetList<ColoredBox>(
                  find.descendant(
                    of: accentBar,
                    matching: find.byType(ColoredBox),
                  ),
                )
                .map((box) => box.color)
                .toList();
            expect(coloredBoxes, [brand.electricLime, brand.surface]);

            final loginHeader = tester.widget<AuthBrandHeader>(
              find.byType(AuthBrandHeader),
            );
            expect(loginHeader.compact, isFalse);
            final loginLogo = tester.widget<FitTrackLogoMark>(
              find.byType(FitTrackLogoMark),
            );
            expect(loginLogo.size, AppSizes.buttonHeight);
            expect(loginLogo.showBorder, isTrue);
            expect(tester.takeException(), isNull);

            // Secondary recovery flow uses compact 40px FitTrackLogoMark.
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: const ForgotPasswordPage(),
              ),
            );
            await _pumpSettleSafe(tester);

            final recoveryHeader = tester.widget<AuthBrandHeader>(
              find.byType(AuthBrandHeader),
            );
            expect(recoveryHeader.compact, isTrue);
            final recoveryLogo = tester.widget<FitTrackLogoMark>(
              find.byType(FitTrackLogoMark),
            );
            expect(recoveryLogo.size, AppSizes.compactIconWell);
            expect(recoveryLogo.showBorder, isTrue);
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });

  group('AuthStatusCard', () {
    testWidgets(
      'uses semantic containers in light/dark themes, falls back safely on plain ThemeData, and respects liveRegion',
      (tester) async {
        for (final theme in [
          AppTheme.light,
          AppTheme.dark,
          ThemeData.light(),
          ThemeData.dark(),
        ]) {
          final isDark = theme.brightness == Brightness.dark;
          final expectedSemantic = isDark
              ? AppSemanticColors.dark
              : AppSemanticColors.light;

          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: const Scaffold(
                body: Column(
                  children: [
                    AuthStatusCard(
                      key: Key('card_info'),
                      tone: AuthStatusTone.info,
                      message: 'Info notice',
                    ),
                    AuthStatusCard(
                      key: Key('card_success'),
                      tone: AuthStatusTone.success,
                      message: 'Success notice',
                      liveRegion: true,
                    ),
                    AuthStatusCard(
                      key: Key('card_error'),
                      tone: AuthStatusTone.error,
                      message: 'Error notice',
                      liveRegion: true,
                    ),
                  ],
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);

          DecoratedBox boxOf(Key key) => tester.widget<DecoratedBox>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(DecoratedBox),
            ),
          );

          expect(
            (boxOf(const Key('card_info')).decoration as BoxDecoration).color,
            expectedSemantic.infoContainer,
          );
          expect(
            (boxOf(const Key('card_success')).decoration as BoxDecoration)
                .color,
            expectedSemantic.successContainer,
          );
          expect(
            (boxOf(const Key('card_error')).decoration as BoxDecoration).color,
            theme.colorScheme.errorContainer,
          );

          // Decorative icon is wrapped in ExcludeSemantics.
          expect(
            find.ancestor(
              of: find.descendant(
                of: find.byKey(const Key('card_info')),
                matching: find.byType(Icon),
              ),
              matching: find.byType(ExcludeSemantics),
            ),
            findsOneWidget,
          );

          // liveRegion semantics only enabled when requested.
          final infoSemantics = find.descendant(
            of: find.byKey(const Key('card_info')),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          );
          final errorSemantics = find.descendant(
            of: find.byKey(const Key('card_error')),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          );
          expect(infoSemantics, findsNothing);
          expect(errorSemantics, findsOneWidget);
        }
      },
    );
  });

  group('Unified auth loading, error, and recovery states', () {
    testWidgets(
      'LoginPage disables controls during pending sign-in, prevents duplicate calls, and renders AuthStatusCard on failure',
      (tester) async {
        final completer = Completer<AuthOperationResult>();
        final repo = _PendingAuthRepository()..loginCompleter = completer;
        final controller = AuthSessionController(repo);
        await controller.start();
        addTearDown(() {
          controller.dispose();
          repo.changes.close();
        });

        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repo,
            sessionController: controller,
            child: MaterialApp(theme: AppTheme.light, home: const LoginPage()),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(find.byKey(const Key('login_form_card')), findsOneWidget);
        expect(find.byType(AppCard), findsWidgets);

        await tester.enterText(
          find.byKey(const Key('login_email')),
          'alex@example.com',
        );
        await tester.enterText(
          find.byKey(const Key('login_password')),
          'Pass1234',
        );
        await tester.tap(find.byKey(const Key('login_submit')));
        await tester.pump();

        final loadingButton = tester.widget<AppActionButton>(
          find.byKey(const Key('login_submit')),
        );
        expect(loadingButton.isLoading, isTrue);
        expect(loadingButton.label, 'Signing in…');
        expect(loadingButton.onPressed, isNull);
        expect(
          tester
              .widget<TextFormField>(find.byKey(const Key('login_email')))
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<TextFormField>(find.byKey(const Key('login_password')))
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<AppActionButton>(
                find.byKey(const Key('login_create_account')),
              )
              .onPressed,
          isNull,
        );

        // Duplicate tap while busy does not re-trigger signInWithPassword.
        await tester.tap(find.byKey(const Key('login_submit')));
        await tester.pump();
        expect(repo.loginCalls, 1);

        completer.complete(
          const AuthOperationFailed(
            AuthFailure(AuthFailureKind.invalidCredentials),
          ),
        );
        await _pumpSettleSafe(tester);

        final errorCard = tester.widget<AuthStatusCard>(
          find.byKey(const Key('login_error_notice')),
        );
        expect(errorCard.tone, AuthStatusTone.error);
        expect(errorCard.liveRegion, isTrue);
        expect(
          tester
              .widget<AppActionButton>(find.byKey(const Key('login_submit')))
              .isLoading,
          isFalse,
        );
      },
    );

    testWidgets(
      'ForgotPasswordPage disables inputs while pending, shows live-region error/success cards, and returns to Sign in',
      (tester) async {
        final completer = Completer<AuthOperationResult>();
        final repo = _PendingAuthRepository()..recoveryCompleter = completer;
        final controller = AuthSessionController(repo);
        await controller.start();
        addTearDown(() {
          controller.dispose();
          repo.changes.close();
        });

        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repo,
            sessionController: controller,
            recoveryRedirectUri: 'com.fittrack.testing:/auth-callback',
            child: MaterialApp(theme: AppTheme.light, home: const LoginPage()),
          ),
        );
        await _pumpSettleSafe(tester);

        await tester.ensureVisible(find.text('Forgot password?'));
        await tester.tap(find.text('Forgot password?'));
        await _pumpSettleSafe(tester);
        expect(find.byType(ForgotPasswordPage), findsOneWidget);
        expect(find.byKey(const Key('recovery_form_card')), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('recovery_email')),
          'alex@example.com',
        );
        await tester.tap(find.byKey(const Key('send_reset_link')));
        await tester.pump();

        final pendingButton = tester.widget<AppActionButton>(
          find.byKey(const Key('send_reset_link')),
        );
        expect(pendingButton.isLoading, isTrue);
        expect(pendingButton.label, 'Sending reset link…');
        expect(
          tester
              .widget<TextFormField>(find.byKey(const Key('recovery_email')))
              .enabled,
          isFalse,
        );

        // Fail first to verify AuthStatusCard error notice.
        completer.complete(
          const AuthOperationFailed(
            AuthFailure(AuthFailureKind.connectionUnavailable),
          ),
        );
        await _pumpSettleSafe(tester);

        final errorNotice = tester.widget<AuthStatusCard>(
          find.byKey(const Key('recovery_error_notice')),
        );
        expect(errorNotice.tone, AuthStatusTone.error);
        expect(errorNotice.liveRegion, isTrue);

        // Retry with success to verify AuthStatusCard success notice + return button.
        repo.recoveryCompleter = null;
        await tester.tap(find.byKey(const Key('send_reset_link')));
        await _pumpSettleSafe(tester);

        final successNotice = tester.widget<AuthStatusCard>(
          find.byKey(const Key('recovery_success_notice')),
        );
        expect(successNotice.tone, AuthStatusTone.success);
        expect(successNotice.liveRegion, isTrue);

        final backButton = find.byKey(const Key('recovery_back_to_sign_in'));
        expect(backButton, findsOneWidget);
        expect(
          tester.widget<AppActionButton>(backButton).variant,
          AppButtonVariant.secondary,
        );
        await tester.tap(backButton);
        await _pumpSettleSafe(tester);
        expect(find.byType(LoginPage), findsOneWidget);
      },
    );

    testWidgets(
      'PasswordUpdatePage exposes distinct tooltips, password requirements, pending loading state, and error notice',
      (tester) async {
        final completer = Completer<AuthOperationResult>();
        final repo = _PendingAuthRepository(
          initialStatus: AuthSessionStatus.passwordRecovery,
        )..passwordUpdateCompleter = completer;
        final controller = AuthSessionController(repo);
        await controller.start();
        addTearDown(() {
          controller.dispose();
          repo.changes.close();
        });

        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repo,
            sessionController: controller,
            child: MaterialApp(
              theme: AppTheme.dark,
              home: const PasswordUpdatePage(),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(
          find.byKey(const Key('password_update_form_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('password_update_requirements')),
          findsOneWidget,
        );
        expect(find.byTooltip('Show password'), findsOneWidget);
        expect(find.byTooltip('Show confirm password'), findsOneWidget);

        await tester.tap(find.byTooltip('Show confirm password'));
        await tester.pump();
        expect(find.byTooltip('Hide confirm password'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('new_password')),
          'StrongPass1',
        );
        await tester.enterText(
          find.byKey(const Key('confirm_new_password')),
          'StrongPass1',
        );
        await tester.tap(find.byKey(const Key('update_password')));
        await tester.pump();

        final submitButton = tester.widget<AppActionButton>(
          find.byKey(const Key('update_password')),
        );
        expect(submitButton.isLoading, isTrue);
        expect(submitButton.label, 'Updating password…');
        expect(
          tester
              .widget<TextButton>(
                find.byKey(const Key('cancel_password_recovery')),
              )
              .onPressed,
          isNull,
        );

        completer.complete(
          const AuthOperationFailed(AuthFailure(AuthFailureKind.weakPassword)),
        );
        await _pumpSettleSafe(tester);

        final errorNotice = tester.widget<AuthStatusCard>(
          find.byKey(const Key('password_update_error_notice')),
        );
        expect(errorNotice.tone, AuthStatusTone.error);
        expect(errorNotice.liveRegion, isTrue);
      },
    );

    testWidgets(
      'PasswordRecoveryUnavailablePage uses unified FitTrack branding and returns controller to unauthenticated',
      (tester) async {
        final repo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.recoveryUnavailable,
        );
        final controller = AuthSessionController(repo);
        await controller.start();
        addTearDown(() {
          controller.dispose();
          repo.changes.close();
        });

        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repo,
            sessionController: controller,
            child: MaterialApp(
              theme: AppTheme.light,
              home: const PasswordRecoveryUnavailablePage(),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final notice = tester.widget<AuthStatusCard>(
          find.byKey(const Key('recovery_unavailable_notice')),
        );
        expect(notice.tone, AuthStatusTone.error);
        expect(notice.icon, Icons.link_off_rounded);

        await tester.tap(
          find.byKey(const Key('recovery_unavailable_back_to_sign_in')),
        );
        await _pumpSettleSafe(tester);
        expect(controller.status, AuthSessionStatus.unauthenticated);
      },
    );

    testWidgets(
      'ChangePasswordPage frames fields in AppCard with distinct visibility tooltips',
      (tester) async {
        final repo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
        );
        final controller = AuthSessionController(repo);
        await controller.start();
        addTearDown(() {
          controller.dispose();
          repo.changes.close();
        });

        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repo,
            sessionController: controller,
            child: MaterialApp(
              theme: AppTheme.light,
              home: const ChangePasswordPage(),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(
          find.byKey(const Key('change_password_form_card')),
          findsOneWidget,
        );
        expect(find.byTooltip('Show current password'), findsOneWidget);
        expect(find.byTooltip('Show new password'), findsOneWidget);
        expect(find.byTooltip('Show confirm password'), findsOneWidget);

        await tester.tap(find.byTooltip('Show current password'));
        await tester.pump();
        expect(find.byTooltip('Hide current password'), findsOneWidget);
      },
    );
  });

  group('Narrow viewport and 2.0x text scale resilience', () {
    testWidgets(
      'all refined auth screens render without overflow at 320x640 and 2.0x text scale in light and dark modes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
        );
        final controller = AuthSessionController(repo);
        await controller.start();
        addTearDown(() {
          controller.dispose();
          repo.changes.close();
        });

        final pages = <String, Widget>{
          'LoginPage': const LoginPage(),
          'ForgotPasswordPage': const ForgotPasswordPage(),
          'PasswordUpdatePage': const PasswordUpdatePage(),
          'PasswordRecoveryUnavailablePage':
              const PasswordRecoveryUnavailablePage(),
          'ChangePasswordPage': const ChangePasswordPage(),
        };

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          for (final entry in pages.entries) {
            await tester.pumpWidget(
              AuthRepositoryScope(
                repository: repo,
                sessionController: controller,
                child: MaterialApp(
                  theme: theme,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(2.0)),
                    child: child!,
                  ),
                  home: entry.value,
                ),
              ),
            );
            await _pumpSettleSafe(tester);
            expect(
              tester.takeException(),
              isNull,
              reason:
                  '${entry.key} overflowed at 320x640 @ 2.0x (${theme.brightness})',
            );
          }
        }
      },
    );
  });
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}
