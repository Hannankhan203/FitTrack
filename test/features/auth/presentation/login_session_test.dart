import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/data/supabase_auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_callback.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/login_page.dart';
import 'package:fittrack/features/auth/presentation/sign_up_page.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';
import '../../../fakes/fake_appearance_preference_repository.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('login shows the sanitized startup failure reason', (
    tester,
  ) async {
    const reason =
        'Browser authentication storage could not initialize. Allow site storage and run FitTrack on HTTPS or localhost.';
    await tester.pumpWidget(
      FitTrackApp(
        authUnavailableMessage: reason,
        appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
      ),
    );
    await _pumpSettleSafe(tester);

    expect(find.text(reason), findsOneWidget);
    expect(find.textContaining('PlatformException'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('validates required fields and malformed email', (tester) async {
    final repo = FakeAuthRepository();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('login_submit')));
    await _pumpSettleSafe(tester);
    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('login_email')), 'wrong');
    await tester.enterText(find.byKey(const Key('login_password')), 'x');
    await tester.tap(find.byKey(const Key('login_submit')));
    await _pumpSettleSafe(tester);
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(repo.loginCalls, 0);
  });

  testWidgets('successful sign-in opens the existing five-tab shell', (
    tester,
  ) async {
    final repo = FakeAuthRepository();
    await _pump(tester, repo);
    await tester.enterText(
      find.byKey(const Key('login_email')),
      '  alex@example.com ',
    );
    await tester.enterText(find.byKey(const Key('login_password')), 'secret');
    await tester.tap(find.byKey(const Key('login_submit')));
    await _pumpSettleSafe(tester);
    expect(repo.loginCalls, 1);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
  });

  testWidgets('configured Supabase repository handles login without redirect', (
    tester,
  ) async {
    var signInCalled = false;
    const user = User(
      id: 'test-user',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-12-07T00:00:00Z',
    );
    final session = Session(
      accessToken: 'test_access_token',
      tokenType: 'bearer',
      user: user,
    );
    final repository = SupabaseAuthRepository.withOperations(
      signUp: ({
        required email,
        required password,
        data,
        emailRedirectTo,
      }) async => AuthResponse(),
      signIn: ({required email, required password}) async {
        signInCalled = true;
        return AuthResponse(session: session, user: user);
      },
      signOut: () async {},
      restore: () async => AuthSessionStatus.unauthenticated,
      authChanges: const Stream.empty(),
    );
    final controller = AuthSessionController(repository);
    final profiles = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      FitTrackApp(
        authRepository: repository,
        profileRepositories: profiles.bundle,
        sessionController: controller,
        appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
      ),
    );
    await _pumpSettleSafe(tester);
    await tester.enterText(
      find.byKey(const Key('login_email')),
      'alex@example.com',
    );
    await tester.enterText(find.byKey(const Key('login_password')), 'secret');
    await tester.tap(find.byKey(const Key('login_submit')));
    await _pumpSettleSafe(tester);

    expect(signInCalled, isTrue);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets(
    'invalid credentials are safe and registration can return to login',
    (tester) async {
      final repo = FakeAuthRepository(
        loginResult: const AuthOperationFailed(
          AuthFailure(AuthFailureKind.invalidCredentials),
        ),
      );
      await _pump(tester, repo);
      await tester.enterText(
        find.byKey(const Key('login_email')),
        'alex@example.com',
      );
      await tester.enterText(find.byKey(const Key('login_password')), 'secret');
      await tester.tap(find.byKey(const Key('login_submit')));
      await _pumpSettleSafe(tester);
      expect(
        find.text(
          'Email or password is incorrect. Check your details and try again.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('AuthException'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('login_create_account')));
      await tester.tap(find.byKey(const Key('login_create_account')));
      await _pumpSettleSafe(tester);
      expect(find.byType(SignUpPage), findsOneWidget);
      final signInButton = find.descendant(
        of: find.byType(SignUpPage),
        matching: find.widgetWithText(TextButton, 'Sign in'),
      );
      await tester.ensureVisible(signInButton);
      await tester.tap(signInButton);
      await _pumpSettleSafe(tester);
      expect(find.byType(LoginPage), findsOneWidget);
    },
  );

  testWidgets('confirmed logout removes protected shell and failure keeps it', (
    tester,
  ) async {
    final repo = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    await _pump(tester, repo);
    await tester.tap(find.text('Profile').last);
    await _pumpSettleSafe(tester);
    await tester.ensureVisible(find.text('Sign out').first);
    await tester.tap(find.text('Sign out').first);
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Sign out').last);
    await _pumpSettleSafe(tester);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Welcome back'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpSettleSafe(tester);
    final failed = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
      logoutResult: const AuthOperationFailed(
        AuthFailure(AuthFailureKind.unexpected),
      ),
    );
    await _pump(tester, failed);
    await tester.tap(find.text('Profile').last);
    await _pumpSettleSafe(tester);
    await tester.ensureVisible(find.text('Sign out').first);
    await tester.tap(find.text('Sign out').first);
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Sign out').last);
    await _pumpSettleSafe(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
  });

  testWidgets('login respects light and dark themes and narrow layouts', (
    tester,
  ) async {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(theme.brightness),
          theme: theme,
          home: const LoginPage(),
        ),
      );
      expect(
        Theme.of(tester.element(find.byType(LoginPage))).brightness,
        theme.brightness,
      );
      await _pumpSettleSafe(tester);
    }
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const LoginPage()),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('login remains usable at 200 percent text scale on mobile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const LoginPage(),
      ),
    );
    await _pumpSettleSafe(tester);
    await tester.ensureVisible(find.byKey(const Key('login_submit')));

    expect(find.byKey(const Key('login_email')), findsOneWidget);
    expect(find.byKey(const Key('login_password')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'login keeps keyboard focus order and submit reachable above IME',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const LoginPage()),
      );
      await tester.ensureVisible(find.byKey(const Key('login_email')));
      await tester.tap(find.byKey(const Key('login_email')));
      final emailFocus = tester.binding.focusManager.primaryFocus;
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      final passwordFocus = tester.binding.focusManager.primaryFocus;
      expect(passwordFocus, isNot(same(emailFocus)));
      expect(passwordFocus?.hasPrimaryFocus, isTrue);

      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await _pumpSettleSafe(tester);
      final submit = find.byKey(const Key('login_submit'));
      await tester.ensureVisible(submit);
      await _pumpSettleSafe(tester);

      expect(tester.getRect(submit).bottom, lessThanOrEqualTo(360));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('password visibility icon exposes its changing semantic label', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const LoginPage()),
      );
      await tester.enterText(
        find.byKey(const Key('login_password')),
        'unchanged-secret',
      );

      final showPassword = find.byTooltip('Show password');
      expect(tester.getSemantics(showPassword).tooltip, 'Show password');
      expect(
        tester.getSemantics(showPassword).flagsCollection.isButton,
        isTrue,
      );
      await tester.tap(showPassword);
      await _pumpSettleSafe(tester);
      expect(
        tester.getSemantics(find.byTooltip('Hide password')).tooltip,
        'Hide password',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('login_password')))
            .controller
            ?.text,
        'unchanged-secret',
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('login uses a constrained brand and form layout on desktop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const LoginPage()),
    );
    await _pumpSettleSafe(tester);

    expect(find.byKey(const Key('auth_brand_panel')), findsOneWidget);
    expect(find.byKey(const Key('login_email')), findsOneWidget);
    expect(find.byKey(const Key('login_password')), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byKey(const Key('login_email'))).width,
      lessThan(600),
    );
  });

  testWidgets('login authentication errors are announced as a live region', (
    tester,
  ) async {
    final repo = FakeAuthRepository(
      loginResult: const AuthOperationFailed(
        AuthFailure(AuthFailureKind.emailNotConfirmed),
      ),
    );
    final semantics = tester.ensureSemantics();
    try {
      await _pump(tester, repo);
      await tester.enterText(
        find.byKey(const Key('login_email')),
        'alex@example.com',
      );
      await tester.enterText(find.byKey(const Key('login_password')), 'secret');
      await tester.tap(find.byKey(const Key('login_submit')));
      await _pumpSettleSafe(tester);

      final notice = find.byKey(const Key('login_error_notice'));
      expect(notice, findsOneWidget);
      expect(tester.getSemantics(notice).flagsCollection.isLiveRegion, isTrue);
      expect(find.textContaining('check your email'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'recoverable callback notice stays dismissible without disabling login or signup',
    (tester) async {
      final repo = FakeAuthRepository();
      final controller = AuthSessionController(
        repo,
        initialCallbackNotice: AuthCallbackNotice.fromKind(
          AuthCallbackKind.localDevPortMismatch,
        ),
      );
      final profiles = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      addTearDown(() {
        controller.dispose();
        repo.changes.close();
      });

      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          FitTrackApp(
            authRepository: repo,
            profileRepositories: profiles.bundle,
            sessionController: controller,
            appearancePreferenceRepository:
                FakeAppearancePreferenceRepository(),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(find.byKey(const Key('login_unavailable_notice')), findsNothing);
        final notice = find.byKey(const Key('login_callback_notice'));
        expect(notice, findsOneWidget);
        expect(
          tester.getSemantics(notice).flagsCollection.isLiveRegion,
          isTrue,
        );
        expect(find.text('Local callback address changed'), findsOneWidget);
        expect(
          tester
              .widget<AppActionButton>(find.byKey(const Key('login_submit')))
              .onPressed,
          isNotNull,
        );

        await tester.tap(
          find.byKey(const Key('login_callback_notice_dismiss')),
        );
        await _pumpSettleSafe(tester);
        expect(find.byKey(const Key('login_callback_notice')), findsNothing);

        await tester.enterText(
          find.byKey(const Key('login_email')),
          'alex@example.com',
        );
        await tester.enterText(
          find.byKey(const Key('login_password')),
          'secret',
        );
        await tester.tap(find.byKey(const Key('login_submit')));
        await _pumpSettleSafe(tester);
        expect(find.byType(NavigationBar), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'authoritative signup verification displays dismissible success banner',
    (tester) async {
      final repo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final controller = AuthSessionController(
        repo,
        initialCallbackFlow: AuthCallbackFlow.signup,
      );
      final profiles = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      addTearDown(() {
        controller.dispose();
        repo.changes.close();
      });

      await tester.pumpWidget(
        FitTrackApp(
          authRepository: repo,
          profileRepositories: profiles.bundle,
          sessionController: controller,
          appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(
        find.byKey(const Key('auth_callback_success_notice')),
        findsOneWidget,
      );
      expect(find.text('Email verified'), findsOneWidget);
      await tester.tap(find.byKey(const Key('auth_callback_success_dismiss')));
      await _pumpSettleSafe(tester);
      expect(
        find.byKey(const Key('auth_callback_success_notice')),
        findsNothing,
      );
      expect(find.byType(NavigationBar), findsOneWidget);
    },
  );
}

Future<void> _pump(WidgetTester tester, FakeAuthRepository repo) async {
  final controller = AuthSessionController(repo);
  final profiles = FakeProfileRepositories(
    existingProfile: existingPersonalProfile(),
    existingFitnessProfile: existingFitnessProfile(),
  );
  addTearDown(() {
    controller.dispose();
    repo.changes.close();
  });
  await tester.pumpWidget(
    FitTrackApp(
      authRepository: repo,
      profileRepositories: profiles.bundle,
      sessionController: controller,
      appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
    ),
  );
  await _pumpSettleSafe(tester);
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump();
}
