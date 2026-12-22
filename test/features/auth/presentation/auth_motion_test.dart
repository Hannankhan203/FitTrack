import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_page_layout.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/auth/presentation/change_password_page.dart';
import 'package:fittrack/features/auth/presentation/forgot_password_page.dart';
import 'package:fittrack/features/auth/presentation/login_page.dart';
import 'package:fittrack/features/auth/presentation/password_update_page.dart';
import 'package:fittrack/features/auth/presentation/sign_up_page.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_floating_particles.dart';

import '../../../fakes/fake_auth_repository.dart';

Future<void> _pumpBounded(
  WidgetTester tester, {
  Duration duration = const Duration(milliseconds: 350),
}) async {
  await tester.pump();
  await tester.pump(duration);
  await tester.pump();
}

void main() {
  group('Authentication animations', () {
    testWidgets(
      'LoginPage, SignUpPage, and ForgotPasswordPage use single shared AmbientMotionHost with calibrated styles across mobile and desktop in light and dark themes',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;

        final screens =
            <({String name, Widget widget, int expectedGradientWidgets})>[
              (
                name: 'LoginPage',
                widget: const LoginPage(),
                expectedGradientWidgets: 2,
              ),
              (
                name: 'SignUpPage',
                widget: const SignUpPage(),
                expectedGradientWidgets: 2,
              ),
              (
                name: 'ForgotPasswordPage',
                widget: const ForgotPasswordPage(),
                expectedGradientWidgets: 1,
              ),
            ];

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          for (final screen in screens) {
            // Mobile layout (360x800).
            tester.view.physicalSize = const Size(360, 800);
            await tester.pumpWidget(
              MaterialApp(theme: theme, home: screen.widget),
            );
            await _pumpBounded(
              tester,
              duration: const Duration(milliseconds: 120),
            );

            expect(
              find.byType(AmbientMotionHost),
              findsOneWidget,
              reason: '${screen.name} mobile (${theme.brightness})',
            );
            expect(find.byType(FitTrackAmbientBackdrop), findsWidgets);
            expect(
              find.byType(FitTrackAnimatedGradient),
              findsNWidgets(screen.expectedGradientWidgets),
            );
            expect(find.byType(FitTrackFloatingParticles), findsOneWidget);
            expect(tester.takeException(), isNull);

            // Desktop layout (1280x900) shares the single host across outer
            // canvas and Midnight Navy brand panel.
            tester.view.physicalSize = const Size(1280, 900);
            await tester.pumpWidget(
              MaterialApp(theme: theme, home: screen.widget),
            );
            await _pumpBounded(
              tester,
              duration: const Duration(milliseconds: 120),
            );

            expect(
              find.byType(AmbientMotionHost),
              findsOneWidget,
              reason: '${screen.name} desktop (${theme.brightness})',
            );
            expect(
              find.descendant(
                of: find.byKey(const Key('auth_brand_panel')),
                matching: find.byType(FitTrackAmbientBackdrop),
              ),
              findsOneWidget,
            );
            expect(find.byType(FitTrackAnimatedGradient), findsNWidgets(2));
            expect(find.byType(FitTrackFloatingParticles), findsNWidgets(2));
            expect(tester.takeException(), isNull);
          }
        }

        // Unrelated auth pages remain untouched without ambient hosts.
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.dark, home: const PasswordUpdatePage()),
        );
        expect(find.byType(AmbientMotionHost), findsNothing);

        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.dark, home: const ChangePasswordPage()),
        );
        expect(find.byType(AmbientMotionHost), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    test('auth motion presets scale calmly from Login to Register to Forgot Password', () {
      expect(
        AuthMotionConfig.recovery.backdropIntensity,
        lessThan(AuthMotionConfig.register.backdropIntensity),
      );
      expect(
        AuthMotionConfig.register.backdropIntensity,
        lessThan(AuthMotionConfig.login.backdropIntensity),
      );
      expect(
        AuthMotionConfig.recovery.brandPanelIntensity,
        lessThan(AuthMotionConfig.register.brandPanelIntensity),
      );
      expect(
        AuthMotionConfig.register.brandPanelIntensity,
        lessThan(AuthMotionConfig.login.brandPanelIntensity),
      );
      expect(AuthMotionConfig.login.showHeaderMotion, isTrue);
      expect(AuthMotionConfig.register.showHeaderMotion, isTrue);
      expect(AuthMotionConfig.recovery.showHeaderMotion, isFalse);
    });

    testWidgets(
      'respects reduced motion, hidden TickerMode, route coverage pause, and clean disposal on all three screens',
      (tester) async {
        final screens = [
          const LoginPage(),
          const SignUpPage(),
          const ForgotPasswordPage(),
        ];

        for (final screen in screens) {
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: TickerMode(
                enabled: true,
                child: MaterialApp(theme: AppTheme.dark, home: screen),
              ),
            ),
          );
          await _pumpBounded(
            tester,
            duration: const Duration(milliseconds: 100),
          );

          final backdropElement = tester.element(
            find.byType(FitTrackAmbientBackdrop).first,
          );
          final controller = AmbientMotionScope.maybeControllerOf(
            backdropElement,
          );
          expect(controller, isNotNull);
          expect(controller!.isAnimating, isTrue);

          // Reduced motion freezes ambient ticker at static fallback.
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: TickerMode(
                enabled: true,
                child: MaterialApp(theme: AppTheme.dark, home: screen),
              ),
            ),
          );
          await _pumpBounded(
            tester,
            duration: const Duration(milliseconds: 50),
          );
          expect(controller.isReducedMotion, isTrue);
          expect(controller.isAnimating, isFalse);
          expect(controller.value, FitTrackMotion.reducedMotionStaticProgress);

          // Hidden TickerMode stops ticking cleanly.
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: TickerMode(
                enabled: false,
                child: MaterialApp(theme: AppTheme.dark, home: screen),
              ),
            ),
          );
          await _pumpBounded(
            tester,
            duration: const Duration(milliseconds: 50),
          );
          expect(controller.isTickerModeEnabled, isFalse);
          expect(controller.isAnimating, isFalse);

          // Disposal leaks zero tickers.
          await tester.pumpWidget(const SizedBox.shrink());
          expect(controller.isDisposed, isTrue);
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'pauses LoginPage ticker when covered by SignUpPage route and resumes on pop',
      (tester) async {
        final repo = FakeAuthRepository();
        final session = AuthSessionController(repo);
        await session.start();
        addTearDown(() {
          session.dispose();
          repo.changes.close();
        });

        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repo,
            sessionController: session,
            child: MaterialApp(theme: AppTheme.dark, home: const LoginPage()),
          ),
        );
        await _pumpBounded(tester);

        final loginController = AmbientMotionScope.maybeControllerOf(
          tester.element(
            find
                .descendant(
                  of: find.byType(LoginPage),
                  matching: find.byType(FitTrackAmbientBackdrop),
                )
                .first,
          ),
        );
        expect(loginController, isNotNull);
        expect(loginController!.isAnimating, isTrue);

        await tester.ensureVisible(
          find.byKey(const Key('login_create_account')),
        );
        await tester.tap(find.byKey(const Key('login_create_account')));
        await _pumpBounded(tester);

        expect(find.byType(SignUpPage), findsOneWidget);
        // LoginPage route is offstage/TickerMode(false) while SignUpPage is top.
        expect(loginController.isAnimating, isFalse);

        final signUpController = AmbientMotionScope.maybeControllerOf(
          tester.element(
            find
                .descendant(
                  of: find.byType(SignUpPage),
                  matching: find.byType(FitTrackAmbientBackdrop),
                )
                .first,
          ),
        );
        expect(signUpController, isNotNull);
        expect(signUpController!.isAnimating, isTrue);

        Navigator.of(tester.element(find.byType(SignUpPage))).pop();
        await _pumpBounded(tester);

        expect(find.byType(LoginPage), findsOneWidget);
        expect(loginController.isAnimating, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'preserves form interactions, scrolling, IME clearance, 320px/2.0x resilience, and zero form rebuilds during animation',
      (tester) async {
        tester.view.physicalSize = const Size(320, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);

        var layoutChildBuilds = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: AuthPageLayout(
              title: 'Welcome back',
              subtitle: 'Sign in to continue.',
              motionConfig: AuthMotionConfig.login,
              content: Builder(
                builder: (context) {
                  layoutChildBuilds++;
                  return ElevatedButton(
                    key: const Key('auth_motion_test_submit'),
                    onPressed: () {},
                    child: const Text('Submit'),
                  );
                },
              ),
            ),
          ),
        );
        expect(layoutChildBuilds, 1);

        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 120));
        expect(layoutChildBuilds, 1);

        // Open soft keyboard on 320px viewport + 2.0x text scaling.
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await _pumpBounded(tester, duration: const Duration(milliseconds: 100));
        await tester.ensureVisible(
          find.byKey(const Key('auth_motion_test_submit')),
        );
        await tester.tap(find.byKey(const Key('auth_motion_test_submit')));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Also confirm real LoginPage pointer pass-through for text entry & password visibility.
        tester.view.viewInsets = FakeViewPadding.zero;
        final repo = FakeAuthRepository();
        final session = AuthSessionController(repo);
        await session.start();
        addTearDown(() {
          session.dispose();
          repo.changes.close();
        });

        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repo,
            sessionController: session,
            child: MaterialApp(theme: AppTheme.light, home: const LoginPage()),
          ),
        );
        await _pumpBounded(tester, duration: const Duration(milliseconds: 100));

        await tester.enterText(
          find.byKey(const Key('login_email')),
          'alex@example.com',
        );
        await tester.enterText(
          find.byKey(const Key('login_password')),
          'StrongPass1',
        );
        await tester.tap(find.byTooltip('Show password'));
        await tester.pump();
        expect(find.byTooltip('Hide password'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });
}
