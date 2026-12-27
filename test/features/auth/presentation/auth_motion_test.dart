import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_motion_widgets.dart';
import 'package:fittrack/features/auth/presentation/auth_page_layout.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/auth/presentation/auth_status_card.dart';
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
                expectedGradientWidgets: 2,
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

    test('auth motion presets scale calmly from Login to Register to Forgot Password while keeping recovery clearly visible', () {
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
      expect(
        AuthMotionConfig.recovery.headerIntensity,
        lessThan(AuthMotionConfig.register.headerIntensity),
      );
      expect(
        AuthMotionConfig.register.headerIntensity,
        lessThan(AuthMotionConfig.login.headerIntensity),
      );
      expect(
        AuthMotionConfig.recovery.backdropIntensity *
            AuthMotionConfig.recovery.backdropOpacity,
        greaterThanOrEqualTo(0.12),
      );
      expect(
        AuthMotionConfig.recovery.brandPanelIntensity *
            AuthMotionConfig.recovery.brandPanelOpacity,
        greaterThanOrEqualTo(0.18),
      );
      expect(AuthMotionConfig.login.showHeaderMotion, isTrue);
      expect(AuthMotionConfig.register.showHeaderMotion, isTrue);
      expect(AuthMotionConfig.recovery.showHeaderMotion, isTrue);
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

    testWidgets(
      'foreground entrance completes within 350 ms, respects reduced motion '
      'immediately, and stays absent on unrelated auth screens',
      (tester) async {
        final screens = <Widget>[
          const LoginPage(),
          const SignUpPage(),
          const ForgotPasswordPage(),
        ];

        for (final screen in screens) {
          // Animated entrance settles cleanly at 350 ms.
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: MaterialApp(theme: AppTheme.light, home: screen),
            ),
          );
          expect(find.byType(AuthEntranceHost), findsOneWidget);
          final scopeElement = tester.element(find.byType(AuthPageLayout));
          final startScope = scopeElement
              .findAncestorWidgetOfExactType<AuthEntranceScope>();
          expect(startScope, isNull);
          final innerScope = tester.widget<AuthEntranceScope>(
            find.byType(AuthEntranceScope),
          );
          expect(innerScope.reducedMotion, isFalse);

          await _pumpBounded(tester);
          expect(innerScope.progress.value, 1.0);
          expect(tester.takeException(), isNull);

          // Reduced motion renders final state immediately.
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: MaterialApp(
                key: ValueKey('reduced_${screen.runtimeType}'),
                theme: AppTheme.dark,
                home: screen,
              ),
            ),
          );
          await tester.pump();
          final reducedScope = tester.widget<AuthEntranceScope>(
            find.byType(AuthEntranceScope),
          );
          expect(reducedScope.reducedMotion, isTrue);
          expect(reducedScope.progress.value, 1.0);
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.dark, home: const PasswordUpdatePage()),
        );
        expect(find.byType(AuthEntranceHost), findsNothing);

        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.dark, home: const ChangePasswordPage()),
        );
        expect(find.byType(AuthEntranceHost), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'AuthAnimatedVisibility reveals and dismisses notices without duplicate '
      'live-region semantics',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          Widget harness({required bool visible}) => MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthAnimatedVisibility(
                visible: visible,
                child: const AuthStatusCard(
                  key: Key('test_auth_notice'),
                  tone: AuthStatusTone.error,
                  message: 'Something went wrong',
                  liveRegion: true,
                ),
              ),
            ),
          );

          await tester.pumpWidget(harness(visible: true));
          await _pumpBounded(tester);
          expect(find.byKey(const Key('test_auth_notice')), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
            findsOneWidget,
          );

          // Mid-exit transition excludes departing notice from semantics.
          await tester.pumpWidget(harness(visible: false));
          await tester.pump(const Duration(milliseconds: 60));
          expect(
            find.descendant(
              of: find.byType(ExcludeSemantics),
              matching: find.byKey(const Key('test_auth_notice')),
            ),
            findsOneWidget,
          );

          // Once settled, notice is fully removed.
          await _pumpBounded(tester);
          expect(find.byKey(const Key('test_auth_notice')), findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'LoginPage animates error notice, password toggle crossfade, and '
      'authPageRoute navigation cleanly',
      (tester) async {
        final repo = FakeAuthRepository(
          loginResult: const AuthOperationFailed(
            AuthFailure(AuthFailureKind.invalidCredentials),
          ),
        );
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
        await _pumpBounded(tester);

        expect(find.byType(AuthIconCrossfade), findsOneWidget);
        expect(find.byType(AuthSubmitFeedback), findsOneWidget);
        await tester.tap(find.byTooltip('Show password'));
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byTooltip('Hide password'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('login_email')),
          'alex@example.com',
        );
        await tester.enterText(
          find.byKey(const Key('login_password')),
          'WrongPass1',
        );
        await tester.tap(find.byKey(const Key('login_submit')));
        await _pumpBounded(tester);
        expect(find.byKey(const Key('login_error_notice')), findsOneWidget);

        // Clearing error animates removal cleanly.
        await tester.enterText(
          find.byKey(const Key('login_email')),
          'alex2@example.com',
        );
        await _pumpBounded(tester);
        expect(find.byKey(const Key('login_error_notice')), findsNothing);

        // Push ForgotPasswordPage via authPageRoute and pop cleanly.
        await tester.ensureVisible(find.text('Forgot password?'));
        await tester.tap(find.text('Forgot password?'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(ForgotPasswordPage), findsOneWidget);
        await _pumpBounded(tester);
        expect(tester.takeException(), isNull);

        Navigator.of(tester.element(find.byType(ForgotPasswordPage))).pop();
        await _pumpBounded(tester);
        expect(find.byType(LoginPage), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'ForgotPasswordPage and SignUpPage switch smoothly to success with '
      'no duplicate GlobalKeys or live regions and collapsed footers',
      (tester) async {
        const testSignupRedirect =
            'https://fittrack-test.example/auth/callback';
        final repo = FakeAuthRepository();
        final session = AuthSessionController(repo);
        await session.start();
        addTearDown(() {
          session.dispose();
          repo.changes.close();
        });

        // ForgotPasswordPage form -> success transition.
        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repo,
            sessionController: session,
            recoveryRedirectUri: 'com.fittrack.testing:/auth-callback',
            child: MaterialApp(
              theme: AppTheme.light,
              home: const ForgotPasswordPage(),
            ),
          ),
        );
        await _pumpBounded(tester);
        await tester.enterText(
          find.byKey(const Key('recovery_email')),
          'alex@example.com',
        );
        await tester.tap(find.byKey(const Key('send_reset_link')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(
          find.byKey(const Key('recovery_success_notice')),
          findsOneWidget,
        );
        expect(find.byType(AuthSuccessIconReveal), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _pumpBounded(tester);
        expect(find.byKey(const Key('recovery_form_card')), findsNothing);
        expect(
          find.byKey(const Key('recovery_back_to_sign_in')),
          findsOneWidget,
        );

        // SignUpPage form -> success transition, plus counter style animation.
        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repo,
            sessionController: session,
            signupRedirectUri: testSignupRedirect,
            child: MaterialApp(theme: AppTheme.dark, home: const SignUpPage()),
          ),
        );
        await _pumpBounded(tester);
        expect(find.byType(AuthIconCrossfade), findsNWidgets(2));
        expect(find.byType(AnimatedDefaultTextStyle), findsWidgets);

        await tester.enterText(
          find.byKey(const Key('sign_up_full_name')),
          'Alex Morgan',
        );
        await tester.enterText(
          find.byKey(const Key('sign_up_email')),
          'alex@example.com',
        );
        await tester.enterText(
          find.byKey(const Key('sign_up_password')),
          'StrongPass1',
        );
        await tester.enterText(
          find.byKey(const Key('sign_up_confirm_password')),
          'StrongPass1',
        );
        await tester.ensureVisible(find.byKey(const Key('sign_up_submit')));
        await tester.tap(find.byKey(const Key('sign_up_submit')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(find.byKey(const Key('sign_up_success_notice')), findsOneWidget);
        expect(find.byType(AuthSuccessIconReveal), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _pumpBounded(tester);
        expect(find.byKey(const Key('sign_up_form_card')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'complete brand header cards (including top strip), desktop brand panels, and form cards animate as cohesive units without conflicting nested entrance wrappers',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;

        final cases = <({String name, Widget page, Key formCardKey})>[
          (
            name: 'LoginPage',
            page: const LoginPage(),
            formCardKey: const Key('login_form_card'),
          ),
          (
            name: 'SignUpPage',
            page: const SignUpPage(),
            formCardKey: const Key('sign_up_form_card'),
          ),
          (
            name: 'ForgotPasswordPage',
            page: const ForgotPasswordPage(),
            formCardKey: const Key('recovery_form_card'),
          ),
        ];

        for (final entry in cases) {
          // Mobile: complete AuthBrandHeader (top accent strip included) and
          // complete form AppCard each enter as one cohesive unit.
          tester.view.physicalSize = const Size(360, 800);
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: MaterialApp(theme: AppTheme.light, home: entry.page),
            ),
          );
          await tester.pump();

          final headerSurface = find.byKey(
            const Key('auth_brand_header_surface'),
          );
          final accentBar = find.byKey(const Key('auth_brand_accent_bar'));
          final formCard = find.byKey(entry.formCardKey);

          expect(
            find.ancestor(
              of: headerSurface,
              matching: find.byType(AuthEntranceItem),
            ),
            findsOneWidget,
            reason: '${entry.name} mobile brand header card wrapper',
          );
          expect(
            find.ancestor(
              of: accentBar,
              matching: find.byType(AuthEntranceItem),
            ),
            findsOneWidget,
            reason: '${entry.name} mobile top strip shares header entrance',
          );
          expect(
            find.descendant(
              of: headerSurface,
              matching: find.byType(AuthEntranceItem),
            ),
            findsNothing,
            reason: '${entry.name} mobile brand header avoids nested entrance',
          );
          expect(
            find.ancestor(
              of: formCard,
              matching: find.byType(AuthEntranceItem),
            ),
            findsOneWidget,
            reason: '${entry.name} mobile form card wrapper',
          );
          expect(
            find.descendant(
              of: formCard,
              matching: find.byType(AuthEntranceItem),
            ),
            findsNothing,
            reason: '${entry.name} mobile form card avoids nested entrance',
          );

          // Mid-entrance snapshot verifies active cohesive translation/fade.
          final headerEntrance = find.ancestor(
            of: headerSurface,
            matching: find.byType(AuthEntranceItem),
          );
          final formEntrance = find.ancestor(
            of: formCard,
            matching: find.byType(AuthEntranceItem),
          );
          await tester.pump(const Duration(milliseconds: 120));
          final headerFade = tester.widget<FadeTransition>(
            find
                .descendant(
                  of: headerEntrance,
                  matching: find.byType(FadeTransition),
                )
                .first,
          );
          expect(headerFade.opacity.value, greaterThan(0.0));
          expect(headerFade.opacity.value, lessThan(1.0));
          expect(headerFade.alwaysIncludeSemantics, isTrue);

          final formFade = tester.widget<FadeTransition>(
            find
                .descendant(
                  of: formEntrance,
                  matching: find.byType(FadeTransition),
                )
                .first,
          );
          expect(formFade.opacity.value, greaterThan(0.0));
          expect(formFade.opacity.value, lessThan(headerFade.opacity.value));
          expect(formFade.alwaysIncludeSemantics, isTrue);

          await _pumpBounded(tester);
          expect(headerFade.opacity.value, 1.0);
          expect(formFade.opacity.value, 1.0);
          expect(tester.takeException(), isNull);

          // Desktop: complete Midnight Navy panel enters as one cohesive unit.
          tester.view.physicalSize = const Size(1280, 900);
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: MaterialApp(
                key: ValueKey('desktop_cohesive_${entry.name}'),
                theme: AppTheme.dark,
                home: entry.page,
              ),
            ),
          );
          await tester.pump();

          final brandPanel = find.byKey(const Key('auth_brand_panel'));
          expect(
            find.ancestor(
              of: brandPanel,
              matching: find.byType(AuthEntranceItem),
            ),
            findsOneWidget,
            reason: '${entry.name} desktop brand panel wrapper',
          );
          expect(
            find.descendant(
              of: brandPanel,
              matching: find.byType(AuthEntranceItem),
            ),
            findsNothing,
            reason: '${entry.name} desktop brand panel avoids nested entrance',
          );
          await _pumpBounded(tester);
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'AuthEntranceHost defers entrance while TickerMode is disabled, plays '
      'once on activation, and does not replay on subsequent toggles',
      (tester) async {
        final statusEvents = <AnimationStatus>[];
        Animation<double>? attachedProgress;

        Widget buildHarness({
          required bool tickerEnabled,
          bool disableAnimations = false,
          int rebuildToken = 0,
        }) {
          return MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: TickerMode(
                  enabled: tickerEnabled,
                  child: AuthEntranceHost(
                    child: AuthEntranceItem(
                      offsetY: 16,
                      child: SizedBox(
                        key: ValueKey('entrance_child_$rebuildToken'),
                        width: 120,
                        height: 48,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        void attachStatusListener(Animation<double> progress) {
          if (!identical(attachedProgress, progress)) {
            attachedProgress?.removeStatusListener(statusEvents.add);
            attachedProgress = progress;
            progress.addStatusListener(statusEvents.add);
          }
        }

        // 1. Initially disabled TickerMode leaves entrance at 0.0 without
        // marking reduced motion or starting playback.
        await tester.pumpWidget(
          buildHarness(tickerEnabled: false, rebuildToken: 0),
        );
        final initialScope = tester.widget<AuthEntranceScope>(
          find.byType(AuthEntranceScope),
        );
        attachStatusListener(initialScope.progress);

        expect(initialScope.reducedMotion, isFalse);
        expect(initialScope.progress.value, 0.0);
        expect(initialScope.progress.status, AnimationStatus.dismissed);
        expect(initialScope.progress.isAnimating, isFalse);
        expect(statusEvents, isEmpty);

        final initialFade = tester.widget<FadeTransition>(
          find.descendant(
            of: find.byType(AuthEntranceItem),
            matching: find.byType(FadeTransition),
          ),
        );
        expect(initialFade.opacity.value, 0.0);

        // 2. Repeated rebuilds and elapsed time while disabled never start or
        // falsely complete the one-shot entrance.
        for (var i = 1; i <= 3; i++) {
          await tester.pumpWidget(
            buildHarness(tickerEnabled: false, rebuildToken: i),
          );
          await tester.pump(const Duration(milliseconds: 200));
          final disabledScope = tester.widget<AuthEntranceScope>(
            find.byType(AuthEntranceScope),
          );
          expect(disabledScope.reducedMotion, isFalse);
          expect(disabledScope.progress.value, 0.0);
          expect(disabledScope.progress.status, AnimationStatus.dismissed);
          expect(disabledScope.progress.isAnimating, isFalse);
          expect(statusEvents, isEmpty);
        }

        // 3. Enabling TickerMode starts the entrance immediately and completes
        // smoothly within the 350 ms window.
        await tester.pumpWidget(
          buildHarness(tickerEnabled: true, rebuildToken: 4),
        );
        final activeScope = tester.widget<AuthEntranceScope>(
          find.byType(AuthEntranceScope),
        );
        expect(activeScope.progress.status, AnimationStatus.forward);
        expect(activeScope.progress.isAnimating, isTrue);
        expect(
          statusEvents.where((s) => s == AnimationStatus.forward),
          hasLength(1),
        );

        await tester.pump(const Duration(milliseconds: 140));
        expect(activeScope.progress.value, greaterThan(0.0));
        expect(activeScope.progress.value, lessThan(1.0));
        final midFade = tester.widget<FadeTransition>(
          find.descendant(
            of: find.byType(AuthEntranceItem),
            matching: find.byType(FadeTransition),
          ),
        );
        expect(midFade.opacity.value, greaterThan(0.0));
        expect(midFade.opacity.value, lessThan(1.0));

        await _pumpBounded(tester);
        expect(activeScope.progress.value, 1.0);
        expect(activeScope.progress.status, AnimationStatus.completed);
        expect(activeScope.progress.isAnimating, isFalse);
        expect(
          statusEvents.where((s) => s == AnimationStatus.forward),
          hasLength(1),
        );
        expect(
          statusEvents.where((s) => s == AnimationStatus.completed),
          hasLength(1),
        );

        // 4. Subsequent TickerMode toggles (false -> true) do not replay.
        await tester.pumpWidget(
          buildHarness(tickerEnabled: false, rebuildToken: 5),
        );
        await tester.pump();
        expect(activeScope.progress.value, 1.0);
        expect(activeScope.progress.isAnimating, isFalse);

        await tester.pumpWidget(
          buildHarness(tickerEnabled: true, rebuildToken: 6),
        );
        await _pumpBounded(tester);
        expect(activeScope.progress.value, 1.0);
        expect(activeScope.progress.isAnimating, isFalse);
        expect(
          statusEvents.where((s) => s == AnimationStatus.forward),
          hasLength(1),
        );
        expect(tester.takeException(), isNull);

        attachedProgress?.removeStatusListener(statusEvents.add);
        attachedProgress = null;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'AuthEntranceHost settles without replaying when TickerMode disables '
      'mid-entrance, handles reduced motion, disposes cleanly before '
      'activation, and starts immediately when initially enabled',
      (tester) async {
        Widget buildHarness({
          required bool tickerEnabled,
          bool disableAnimations = false,
          Widget child = const AuthEntranceItem(
            offsetY: 16,
            child: SizedBox(
              key: Key('lifecycle_child'),
              width: 100,
              height: 40,
            ),
          ),
        }) {
          return MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: MaterialApp(
              theme: AppTheme.dark,
              home: Scaffold(
                body: TickerMode(
                  enabled: tickerEnabled,
                  child: AuthEntranceHost(child: child),
                ),
              ),
            ),
          );
        }

        // 1. Normal enabled initial mount begins forwarding on first frame.
        await tester.pumpWidget(buildHarness(tickerEnabled: true));
        final enabledScope = tester.widget<AuthEntranceScope>(
          find.byType(AuthEntranceScope),
        );
        final statusEvents = <AnimationStatus>[];
        enabledScope.progress.addStatusListener(statusEvents.add);

        expect(enabledScope.reducedMotion, isFalse);
        expect(enabledScope.progress.status, AnimationStatus.forward);
        expect(enabledScope.progress.isAnimating, isTrue);

        await tester.pump(const Duration(milliseconds: 100));
        expect(enabledScope.progress.value, greaterThan(0.0));
        expect(enabledScope.progress.value, lessThan(1.0));

        // Disabling TickerMode mid-entrance settles progress to 1.0 and
        // re-enabling does not replay.
        await tester.pumpWidget(buildHarness(tickerEnabled: false));
        expect(enabledScope.progress.value, 1.0);
        expect(enabledScope.progress.isAnimating, isFalse);

        await tester.pumpWidget(buildHarness(tickerEnabled: true));
        await _pumpBounded(tester);
        expect(enabledScope.progress.value, 1.0);
        expect(
          statusEvents.where((s) => s == AnimationStatus.forward),
          isEmpty,
        );
        enabledScope.progress.removeStatusListener(statusEvents.add);

        // 2. Genuine reduced motion skips entrance immediately even on mount
        // (and wraps zero FadeTransition on AuthEntranceItem).
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              key: const ValueKey('reduced_motion_host'),
              theme: AppTheme.dark,
              home: const Scaffold(
                body: TickerMode(
                  enabled: true,
                  child: AuthEntranceHost(
                    child: AuthEntranceItem(
                      offsetY: 16,
                      child: SizedBox(
                        key: Key('reduced_child'),
                        width: 100,
                        height: 40,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final reducedScope = tester.widget<AuthEntranceScope>(
          find.byType(AuthEntranceScope),
        );
        expect(reducedScope.reducedMotion, isTrue);
        expect(reducedScope.progress.value, 1.0);
        expect(reducedScope.progress.isAnimating, isFalse);
        expect(
          find.descendant(
            of: find.byType(AuthEntranceItem),
            matching: find.byType(FadeTransition),
          ),
          findsNothing,
        );
        expect(find.byKey(const Key('reduced_child')), findsOneWidget);

        // 3. Disposal while TickerMode is still disabled drops no errors and
        // leaves no active frames.
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: false),
            child: MaterialApp(
              key: const ValueKey('dispose_before_activation'),
              theme: AppTheme.light,
              home: const TickerMode(enabled: false, child: LoginPage()),
            ),
          ),
        );
        final deferredScope = tester.widget<AuthEntranceScope>(
          find.byType(AuthEntranceScope),
        );
        expect(deferredScope.progress.value, 0.0);
        expect(deferredScope.reducedMotion, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
