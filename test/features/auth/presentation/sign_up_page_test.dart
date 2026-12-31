import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/app/presentation/app_shell.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/domain/registration.dart';
import 'package:fittrack/features/auth/data/supabase_auth_repository.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/auth/presentation/login_page.dart';
import 'package:fittrack/features/auth/presentation/sign_up_page.dart';
import 'package:fittrack/features/nutrition/data/unavailable_food_repository.dart';
import 'package:fittrack/features/nutrition/presentation/food_repository_scope.dart';
import 'package:fittrack/features/profile/presentation/profile_completion_gate.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/fit_track_logo_mark.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';

const _nameKey = Key('sign_up_full_name');
const _emailKey = Key('sign_up_email');
const _passwordKey = Key('sign_up_password');
const _confirmPasswordKey = Key('sign_up_confirm_password');
const _submitKey = Key('sign_up_submit');
const _testSignupRedirectUri = 'https://fittrack-test.example/auth/callback';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('SignUpPage validation', () {
    testWidgets('requires a full name', (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());
      await _fillForm(tester, name: ' ', email: 'alex@example.com');
      await _submit(tester);

      expect(find.text('Enter your full name.'), findsOneWidget);
    });

    testWidgets('accepts names at the 80-character boundary', (tester) async {
      final accepted = FakeAuthRepository();
      await _pumpSignUp(tester, accepted);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(_nameKey),
          matching: find.byType(TextField),
        ),
      );
      expect(field.maxLength, 80);
      await _fillForm(
        tester,
        name: List.filled(80, 'A').join(),
        email: 'alex@example.com',
      );
      await _submit(tester);
      await _pumpSettleSafe(tester);
      expect(accepted.calls, 1);
      expect(accepted.lastRequest?.fullName.length, 80);
    });

    testWidgets('rejects names beyond the 80-character boundary', (
      tester,
    ) async {
      final rejected = FakeAuthRepository();
      await _pumpSignUp(tester, rejected);
      final rejectedField = tester.widget<TextFormField>(find.byKey(_nameKey));
      rejectedField.controller!.text = List.filled(81, 'B').join();
      await _submit(tester);
      expect(find.text('Name must be 80 characters or fewer.'), findsOneWidget);
      expect(rejected.calls, 0);
    });

    testWidgets('rejects an invalid email address', (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());
      await _fillForm(tester, email: 'not-an-email');
      await _submit(tester);

      expect(find.text('Enter a valid email address.'), findsOneWidget);
    });

    testWidgets('requires a password', (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());
      await _fillForm(
        tester,
        email: 'alex@example.com',
        password: '',
        confirmation: '',
      );
      await _submit(tester);

      expect(find.text('Enter a password.'), findsOneWidget);
      expect(find.text('Confirm your password.'), findsOneWidget);
    });

    testWidgets('rejects passwords shorter than eight characters', (
      tester,
    ) async {
      await _pumpSignUp(tester, FakeAuthRepository());
      await _fillForm(
        tester,
        email: 'alex@example.com',
        password: 'a1short',
        confirmation: 'a1short',
      );
      await _submit(tester);

      expect(find.text('Use at least 8 characters.'), findsOneWidget);
    });

    testWidgets('requires a password with letters and numbers', (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());
      await _fillForm(
        tester,
        email: 'alex@example.com',
        password: 'longpassword',
        confirmation: 'longpassword',
      );
      await _submit(tester);

      expect(
        find.text('Include at least one letter and one number.'),
        findsOneWidget,
      );
    });

    testWidgets('requires an exact password confirmation', (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());
      await _fillForm(
        tester,
        email: 'alex@example.com',
        password: 'strongpass1',
        confirmation: 'strongpass2',
      );
      await _submit(tester);

      expect(find.text('Passwords do not match.'), findsOneWidget);
    });
  });

  testWidgets('submits normalized data and shows email verification state', (
    tester,
  ) async {
    final repository = FakeAuthRepository();
    await _pumpSignUp(tester, repository);
    await _fillForm(
      tester,
      name: '  Alex Morgan  ',
      email: '  Alex@Example.com  ',
      password: 'strongpass1',
      confirmation: 'strongpass1',
    );
    await _submit(tester);
    await _pumpSettleSafe(tester);

    expect(repository.calls, 1);
    expect(repository.lastRequest?.fullName, 'Alex Morgan');
    expect(repository.lastRequest?.email, 'Alex@Example.com');
    expect(repository.lastRequest?.password, 'strongpass1');
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining('If an account can be created'), findsOneWidget);
    expect(find.text('Alex@Example.com'), findsNothing);
    expect(find.byKey(const Key('sign_up_back_to_sign_in')), findsOneWidget);
    expect(find.text('Back to Sign in'), findsOneWidget);
  });

  testWidgets('passes the configured callback into registration', (
    tester,
  ) async {
    const redirectUri = 'https://fittrack-test.example/auth/callback';
    final repository = FakeAuthRepository();
    await _pumpSignUp(tester, repository, redirectUri: redirectUri);
    await _fillForm(tester);
    await _submit(tester);
    await _pumpSettleSafe(tester);

    expect(repository.lastRequest?.emailRedirectTo, redirectUri);
    expect(find.text('Check your email'), findsOneWidget);
  });

  testWidgets('fails closed when signup redirect is missing or unsupported', (
    tester,
  ) async {
    final missingRepo = FakeAuthRepository();
    await _pumpSignUp(tester, missingRepo, redirectUri: null);
    await _fillForm(tester);
    await _submit(tester);
    await _pumpSettleSafe(tester);

    expect(missingRepo.calls, 0);
    expect(
      find.textContaining('Account verification is not configured yet'),
      findsOneWidget,
    );

    final invalidRepo = FakeAuthRepository();
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpSignUp(tester, invalidRepo, redirectUri: 'test-app://callback');
    await _fillForm(tester);
    await _submit(tester);
    await _pumpSettleSafe(tester);

    expect(invalidRepo.calls, 0);
    expect(
      find.textContaining('Account verification is not configured yet'),
      findsOneWidget,
    );
  });

  testWidgets('shows success when registration returns an active session', (
    tester,
  ) async {
    final repository = FakeAuthRepository(
      result: const RegistrationSuccess(
        RegistrationStatus.accountCreatedAndSignedIn,
      ),
    );
    await _pumpSignUp(tester, repository);
    await _fillForm(tester, email: 'alex@example.com');
    await _submit(tester);
    await _pumpSettleSafe(tester);

    expect(find.text('Account created'), findsOneWidget);
    expect(find.textContaining('you are signed in'), findsOneWidget);
    expect(find.byKey(const Key('sign_up_continue')), findsOneWidget);
    expect(find.text('Continue to FitTrack'), findsOneWidget);
    expect(find.text('Back to Sign in'), findsNothing);
  });

  testWidgets('shows safe registration failures without raw exception text', (
    tester,
  ) async {
    final repository = FakeAuthRepository(
      failure: const RegistrationFailure(
        RegistrationFailureKind.registrationRejected,
      ),
    );
    await _pumpSignUp(tester, repository);
    await _fillForm(tester, email: 'alex@example.com');
    await _submit(tester);
    await _pumpSettleSafe(tester);

    expect(
      find.text(
        'We could not create an account with those details. Review them or try again later.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('already registered'), findsNothing);
  });

  testWidgets('prevents duplicate submissions while a request is pending', (
    tester,
  ) async {
    final pending = Completer<RegistrationResult>();
    final repository = FakeAuthRepository(pending: pending);
    await _pumpSignUp(tester, repository);
    await _fillForm(tester, email: 'alex@example.com');

    await _submit(tester);
    await tester.pump();
    final actionButton = tester.widget<AppActionButton>(find.byKey(_submitKey));
    expect(actionButton.isLoading, isTrue);
    expect(actionButton.onPressed, isNull);
    expect(actionButton.label, 'Creating account…');
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(
              of: find.byKey(_submitKey),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(_submitKey));
    await tester.pump();
    expect(repository.calls, 1);

    pending.complete(
      const RegistrationSuccess(RegistrationStatus.emailConfirmationRequired),
    );
    await _pumpSettleSafe(tester);
    expect(find.text('Check your email'), findsOneWidget);
  });

  testWidgets('toggles password visibility with accessible controls', (
    tester,
  ) async {
    await _pumpSignUp(tester, FakeAuthRepository());
    await tester.ensureVisible(find.byKey(_passwordKey));
    await tester.enterText(find.byKey(_passwordKey), 'preserved-secret1');

    expect(_obscureText(tester, _passwordKey), isTrue);
    expect(_obscureText(tester, _confirmPasswordKey), isTrue);
    await tester.tap(find.byTooltip('Show password').first);
    await tester.pump();

    expect(_obscureText(tester, _passwordKey), isFalse);
    expect(_obscureText(tester, _confirmPasswordKey), isTrue);
    expect(find.byTooltip('Hide password'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(find.byKey(_passwordKey)).controller?.text,
      'preserved-secret1',
    );
  });

  testWidgets(
    'validation works without config and submit explains it is unavailable',
    (tester) async {
      await _pumpSignUp(tester, null);
      await _fillForm(tester, email: 'alex@example.com');
      await _submit(tester);

      expect(
        find.text(
          'Supabase authentication is currently unavailable. Check your Supabase configuration and try again.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('unavailable signup explains the sanitized startup category', (
    tester,
  ) async {
    const reason =
        'Browser authentication storage could not initialize. Allow site storage and run FitTrack on HTTPS or localhost.';
    await _pumpSignUp(tester, null, unavailableMessage: reason);
    await _fillForm(tester, email: 'alex@example.com');
    await _submit(tester);

    expect(find.text(reason), findsOneWidget);
    expect(find.textContaining('PlatformException'), findsNothing);
  });

  testWidgets('login screen opens registration', (tester) async {
    await tester.pumpWidget(
      FitTrackApp(
        appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
      ),
    );
    await _pumpSettleSafe(tester);
    await tester.ensureVisible(find.byKey(const Key('login_create_account')));
    await tester.tap(find.byKey(const Key('login_create_account')));
    await _pumpSettleSafe(tester);

    expect(find.byKey(_nameKey), findsOneWidget);
  });

  testWidgets('Sign in returns to the existing Login route', (tester) async {
    final repository = FakeAuthRepository();
    final controller = AuthSessionController(repository);
    final observer = _CountingNavigatorObserver();
    addTearDown(() {
      controller.dispose();
    });

    await tester.pumpWidget(
      AuthRepositoryScope(
        repository: repository,
        sessionController: controller,
        child: MaterialApp(
          navigatorObservers: [observer],
          home: const LoginPage(),
        ),
      ),
    );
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

    expect(observer.pushes, 2);
    expect(observer.pops, 1);
    expect(find.byType(SignUpPage), findsNothing);
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('direct signup entry safely pushes Login as a fallback', (
    tester,
  ) async {
    await _pumpSignUp(tester, FakeAuthRepository());
    final signInButton = find.descendant(
      of: find.byType(SignUpPage),
      matching: find.widgetWithText(TextButton, 'Sign in'),
    );
    await tester.ensureVisible(signInButton);
    await tester.tap(signInButton);
    await _pumpSettleSafe(tester);

    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(SignUpPage), findsNothing);

    Navigator.of(tester.element(find.byType(LoginPage))).pop();
    await _pumpSettleSafe(tester);

    expect(find.byType(SignUpPage), findsOneWidget);
    expect(find.byType(LoginPage), findsNothing);
  });

  testWidgets('registration screen honors light and dark themes', (
    tester,
  ) async {
    await _pumpSignUp(tester, null, theme: AppTheme.light);
    expect(
      Theme.of(tester.element(find.byType(SignUpPage))).brightness,
      Brightness.light,
    );

    await _pumpSignUp(tester, null, theme: AppTheme.dark);
    await _pumpSettleSafe(tester);
    expect(
      Theme.of(tester.element(find.byType(SignUpPage))).brightness,
      Brightness.dark,
    );
  });

  testWidgets(
    'registration uses a constrained brand and form layout on desktop',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pumpSignUp(tester, FakeAuthRepository(), theme: AppTheme.dark);
      await _pumpSettleSafe(tester);

      expect(find.byKey(const Key('auth_brand_panel')), findsOneWidget);
      expect(find.byKey(_nameKey), findsOneWidget);
      expect(find.byKey(_emailKey), findsOneWidget);
      expect(find.byKey(_passwordKey), findsOneWidget);
      expect(find.byKey(_confirmPasswordKey), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(_nameKey)).width, lessThan(600));
    },
  );

  testWidgets('registration actions remain reachable above the keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await _pumpSignUp(tester, FakeAuthRepository());
    final fields = [_nameKey, _emailKey, _passwordKey, _confirmPasswordKey];
    for (final field in fields) {
      await tester.ensureVisible(find.byKey(field));
      await tester.tap(find.byKey(field));
      await tester.pump();
      await tester.testTextInput.receiveAction(
        field == _confirmPasswordKey
            ? TextInputAction.done
            : TextInputAction.next,
      );
    }

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await _pumpSettleSafe(tester);
    final submit = find.byKey(_submitKey);
    await tester.ensureVisible(submit);
    await _pumpSettleSafe(tester);

    expect(tester.getRect(submit).bottom, lessThanOrEqualTo(400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('registration form remains usable at a narrow screen size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpSignUp(tester, null);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(_submitKey));
    await _pumpSettleSafe(tester);

    expect(find.byKey(_nameKey), findsOneWidget);
    expect(find.byKey(_submitKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signup remains usable at 200 percent text scale on mobile', (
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
        home: const SignUpPage(),
      ),
    );
    await _pumpSettleSafe(tester);
    await tester.ensureVisible(find.byKey(_submitKey));

    expect(find.byKey(_nameKey), findsOneWidget);
    expect(find.byKey(_submitKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signup remains usable when the form has only 102 pixels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(150, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpSignUp(tester, null);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(_submitKey));
    await _pumpSettleSafe(tester);
    expect(find.byKey(_nameKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'configured Supabase repository handles signup without redirect',
    (tester) async {
      var signUpCalled = false;
      final repository = SupabaseAuthRepository.withSignUp(({
        required email,
        required password,
        data,
        emailRedirectTo,
      }) async {
        signUpCalled = true;
        return AuthResponse();
      });
      await _pumpSignUp(tester, repository);
      await _fillForm(tester, email: 'alex@example.com');
      await _submit(tester);
      await _pumpSettleSafe(tester);

      expect(signUpCalled, isTrue);
      expect(find.text('Check your email'), findsOneWidget);
    },
  );

  testWidgets(
    'Back to Sign in returns to an existing LoginPage route after confirmation-required signup',
    (tester) async {
      final repository = FakeAuthRepository();
      final controller = AuthSessionController(repository);
      final observer = _CountingNavigatorObserver();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: repository,
          sessionController: controller,
          signupRedirectUri: _testSignupRedirectUri,
          child: MaterialApp(
            theme: AppTheme.light,
            navigatorObservers: [observer],
            home: const LoginPage(),
          ),
        ),
      );

      await tester.ensureVisible(find.byKey(const Key('login_create_account')));
      await tester.tap(find.byKey(const Key('login_create_account')));
      await _pumpSettleSafe(tester);
      expect(find.byType(SignUpPage), findsOneWidget);

      await _fillForm(tester, email: 'alex@example.com');
      await _submit(tester);
      await _pumpSettleSafe(tester);

      final backToSignIn = find.byKey(const Key('sign_up_back_to_sign_in'));
      expect(backToSignIn, findsOneWidget);
      expect(find.text('Back to Sign in'), findsOneWidget);
      expect(find.text('alex@example.com'), findsNothing);

      await tester.ensureVisible(backToSignIn);
      await tester.tap(backToSignIn);
      await _pumpSettleSafe(tester);

      expect(observer.pushes, 2);
      expect(observer.pops, 1);
      expect(find.byType(SignUpPage), findsNothing);
      expect(find.byType(LoginPage), findsOneWidget);
    },
  );

  testWidgets(
    'Back to Sign in navigates to LoginPage when no reusable Login route exists',
    (tester) async {
      final repository = FakeAuthRepository();
      await _pumpSignUp(tester, repository);
      await _fillForm(tester, email: 'alex@example.com');
      await _submit(tester);
      await _pumpSettleSafe(tester);

      final backToSignIn = find.byKey(const Key('sign_up_back_to_sign_in'));
      expect(backToSignIn, findsOneWidget);
      await tester.ensureVisible(backToSignIn);
      await tester.tap(backToSignIn);
      await _pumpSettleSafe(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(SignUpPage), findsNothing);
    },
  );

  testWidgets(
    'Continue to FitTrack returns to the existing authenticated AppShell without duplicating it',
    (tester) async {
      final repository = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: fakeProfileUserId,
        result: const RegistrationSuccess(
          RegistrationStatus.accountCreatedAndSignedIn,
        ),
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
          signupRedirectUri: _testSignupRedirectUri,
          appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.byType(AppShell), findsOneWidget);

      Navigator.of(
        tester.element(find.byType(AppShell)),
      ).push<void>(MaterialPageRoute<void>(builder: (_) => const SignUpPage()));
      await _pumpSettleSafe(tester);
      expect(find.byType(SignUpPage), findsOneWidget);

      await _fillForm(tester, email: 'alex@example.com');
      await _submit(tester);
      await _pumpSettleSafe(tester);

      final continueButton = find.byKey(const Key('sign_up_continue'));
      expect(find.text('Account created'), findsOneWidget);
      expect(continueButton, findsOneWidget);
      expect(find.text('Continue to FitTrack'), findsOneWidget);

      await tester.ensureVisible(continueButton);
      await tester.tap(continueButton);
      await _pumpSettleSafe(tester);

      expect(find.byType(AppShell), findsOneWidget);
      expect(find.byType(SignUpPage), findsNothing);
      expect(find.byType(LoginPage), findsNothing);
    },
  );

  testWidgets(
    'Continue to FitTrack enters authenticated ProfileCompletionGate when no previous route exists',
    (tester) async {
      final repository = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: fakeProfileUserId,
        result: const RegistrationSuccess(
          RegistrationStatus.accountCreatedAndSignedIn,
        ),
      );
      final controller = AuthSessionController(repository);
      await controller.start();
      final profiles = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        FoodRepositoryScope(
          repository: const UnavailableFoodRepository(),
          child: ExerciseRepositoryScope(
            repository: const LocalExerciseRepository(),
            child: ProfileRepositoryScope(
              repositories: profiles.bundle,
              child: AuthRepositoryScope(
                repository: repository,
                sessionController: controller,
                signupRedirectUri: _testSignupRedirectUri,
                child: MaterialApp(
                  theme: AppTheme.light,
                  home: const SignUpPage(),
                ),
              ),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      await _fillForm(tester, email: 'alex@example.com');
      await _submit(tester);
      await _pumpSettleSafe(tester);

      final continueButton = find.byKey(const Key('sign_up_continue'));
      expect(continueButton, findsOneWidget);
      await tester.ensureVisible(continueButton);
      await tester.tap(continueButton);
      await _pumpSettleSafe(tester);

      expect(find.byType(ProfileCompletionGate), findsOneWidget);
      expect(find.byType(AppShell), findsOneWidget);
      expect(find.byType(SignUpPage), findsNothing);
      expect(find.byType(LoginPage), findsNothing);
    },
  );

  testWidgets(
    'registration success actions remain accessible in light and dark themes',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          for (final status in RegistrationStatus.values) {
            final repository = FakeAuthRepository(
              result: RegistrationSuccess(status),
            );
            await _pumpSignUp(tester, repository, theme: theme);
            await _fillForm(tester, email: 'alex@example.com');
            await _submit(tester);
            await _pumpSettleSafe(tester);

            final expectedKey =
                status == RegistrationStatus.emailConfirmationRequired
                ? const Key('sign_up_back_to_sign_in')
                : const Key('sign_up_continue');
            final expectedLabel =
                status == RegistrationStatus.emailConfirmationRequired
                ? 'Back to Sign in'
                : 'Continue to FitTrack';

            final button = find.byKey(expectedKey);
            expect(button, findsOneWidget);
            expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
            expect(tester.getSize(button).width, greaterThanOrEqualTo(48));

            final data = tester.getSemantics(button).getSemanticsData();
            expect(data.label, expectedLabel);
            expect(data.flagsCollection.isButton, isTrue);

            await tester.pumpWidget(const SizedBox.shrink());
            await _pumpSettleSafe(tester);
          }
        }
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'registration success content and actions fit a 320px viewport at 200 percent text scale',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final status in RegistrationStatus.values) {
        final repository = FakeAuthRepository(
          result: RegistrationSuccess(status),
        );
        final controller = AuthSessionController(repository);
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repository,
            sessionController: controller,
            signupRedirectUri: _testSignupRedirectUri,
            child: MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: const SignUpPage(),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        await _fillForm(tester, email: 'alex@example.com');
        await _submit(tester);
        await _pumpSettleSafe(tester);

        final actionKey = status == RegistrationStatus.emailConfirmationRequired
            ? const Key('sign_up_back_to_sign_in')
            : const Key('sign_up_continue');
        final action = find.byKey(actionKey);
        await tester.ensureVisible(action);
        await _pumpSettleSafe(tester);

        expect(action, findsOneWidget);
        expect(tester.getSize(action).width, lessThanOrEqualTo(320));
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpSettleSafe(tester);
      }
    },
  );

  testWidgets(
    'loading submit button remains readable without horizontal overflow at 320px and 200 percent text scale',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pending = Completer<RegistrationResult>();
      final repository = FakeAuthRepository(pending: pending);
      final controller = AuthSessionController(repository);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: repository,
          sessionController: controller,
          signupRedirectUri: _testSignupRedirectUri,
          child: MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const SignUpPage(),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      await _fillForm(tester, email: 'alex@example.com');
      await _submit(tester);
      await tester.pump();
      await tester.ensureVisible(find.byKey(_submitKey));
      await tester.pump();

      final submitFinder = find.byKey(_submitKey);
      expect(submitFinder, findsOneWidget);
      expect(
        find.descendant(
          of: submitFinder,
          matching: find.text('Creating account…'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: submitFinder,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(tester.widget<AppActionButton>(submitFinder).isLoading, isTrue);
      expect(tester.getSize(submitFinder).width, lessThanOrEqualTo(320));
      expect(tester.getSize(submitFinder).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);

      pending.complete(
        const RegistrationSuccess(RegistrationStatus.emailConfirmationRequired),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('Check your email'), findsOneWidget);
    },
  );

  testWidgets(
    'password requirements stay visible before and during typing without premature first-keystroke errors',
    (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());

      const requirementsText =
          'At least 8 characters with at least one letter and one number.';
      expect(
        find.byKey(const Key('sign_up_password_requirements')),
        findsOneWidget,
      );
      expect(find.text(requirementsText), findsOneWidget);

      await tester.ensureVisible(find.byKey(_passwordKey));
      await tester.enterText(find.byKey(_passwordKey), 'a');
      await tester.pump();

      expect(find.text('Use at least 8 characters.'), findsNothing);
      expect(
        find.text('Include at least one letter and one number.'),
        findsNothing,
      );
      expect(find.text(requirementsText), findsOneWidget);

      await tester.enterText(find.byKey(_passwordKey), 'abcdefgh');
      await tester.pump();
      expect(
        find.text('Include at least one letter and one number.'),
        findsNothing,
      );

      await tester.ensureVisible(find.byKey(_confirmPasswordKey));
      await tester.tap(find.byKey(_confirmPasswordKey));
      await tester.pump();

      expect(
        find.text('Include at least one letter and one number.'),
        findsOneWidget,
      );
      expect(find.text(requirementsText), findsOneWidget);

      await tester.ensureVisible(find.byKey(_passwordKey));
      await tester.enterText(find.byKey(_passwordKey), 'strongpass1');
      await tester.pump();

      expect(
        find.text('Include at least one letter and one number.'),
        findsNothing,
      );
      expect(find.text(requirementsText), findsOneWidget);
    },
  );

  testWidgets(
    'first keystroke in name or email waits for blur or submit before showing errors',
    (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());

      await tester.ensureVisible(find.byKey(_emailKey));
      await tester.enterText(find.byKey(_emailKey), 'a');
      await tester.pump();
      expect(find.text('Enter a valid email address.'), findsNothing);

      await tester.ensureVisible(find.byKey(_nameKey));
      await tester.tap(find.byKey(_nameKey));
      await tester.pump();
      expect(find.text('Enter a valid email address.'), findsOneWidget);

      await tester.enterText(find.byKey(_nameKey), 'A');
      await tester.pump();
      expect(find.text('Enter your full name.'), findsNothing);
    },
  );

  testWidgets(
    'SignUpPage keeps the form inside AppCard across 320px, 360px, and 390px viewports',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final size in const [
        Size(320, 720),
        Size(360, 800),
        Size(390, 844),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;

        await _pumpSignUp(tester, FakeAuthRepository());
        await _pumpSettleSafe(tester);

        final formCard = find.byKey(const Key('sign_up_form_card'));
        expect(formCard, findsOneWidget);
        expect(
          find.ancestor(
            of: find.byKey(_nameKey),
            matching: find.byType(AppCard),
          ),
          findsOneWidget,
        );
        expect(tester.getSize(formCard).width, lessThanOrEqualTo(size.width));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpSettleSafe(tester);
      }
    },
  );

  testWidgets(
    'static info notice omits live region while dynamic error and success statuses announce as live regions with error icon',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _pumpSignUp(
          tester,
          FakeAuthRepository(
            failure: const RegistrationFailure(
              RegistrationFailureKind.unexpected,
            ),
          ),
        );

        final infoNotice = find.byKey(const Key('sign_up_info_notice'));
        expect(infoNotice, findsOneWidget);
        expect(
          tester.getSemantics(infoNotice).flagsCollection.isLiveRegion,
          isFalse,
        );

        await _fillForm(tester);
        await _submit(tester);
        await _pumpSettleSafe(tester);

        final errorNotice = find.byKey(const Key('sign_up_error_notice'));
        expect(errorNotice, findsOneWidget);
        expect(
          tester.getSemantics(errorNotice).flagsCollection.isLiveRegion,
          isTrue,
        );
        expect(
          find.descendant(
            of: errorNotice,
            matching: find.byIcon(Icons.error_outline_rounded),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: errorNotice,
            matching: find.byIcon(Icons.info_outline_rounded),
          ),
          findsNothing,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpSettleSafe(tester);

        await _pumpSignUp(
          tester,
          FakeAuthRepository(
            result: const RegistrationSuccess(
              RegistrationStatus.accountCreatedAndSignedIn,
            ),
          ),
        );
        await _fillForm(tester);
        await _submit(tester);
        await _pumpSettleSafe(tester);

        final successNotice = find.byKey(const Key('sign_up_success_notice'));
        expect(successNotice, findsOneWidget);
        expect(
          tester.getSemantics(successNotice).flagsCollection.isLiveRegion,
          isTrue,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'editing password revalidates entered confirmation without premature error when confirmation is empty',
    (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());

      await tester.ensureVisible(find.byKey(_passwordKey));
      await tester.enterText(find.byKey(_passwordKey), 'strongpass1');
      await tester.pump();
      expect(find.text('Confirm your password.'), findsNothing);
      expect(find.text('Passwords do not match.'), findsNothing);

      await tester.ensureVisible(find.byKey(_confirmPasswordKey));
      await tester.enterText(find.byKey(_confirmPasswordKey), 'strongpass1');
      await tester.pump();
      await tester.ensureVisible(find.byKey(_nameKey));
      await tester.tap(find.byKey(_nameKey));
      await tester.pump();
      expect(find.text('Passwords do not match.'), findsNothing);

      await tester.ensureVisible(find.byKey(_passwordKey));
      await tester.enterText(find.byKey(_passwordKey), 'strongpass2');
      await tester.pump();
      expect(find.text('Passwords do not match.'), findsOneWidget);

      await tester.enterText(find.byKey(_passwordKey), 'strongpass1');
      await tester.pump();
      expect(find.text('Passwords do not match.'), findsNothing);
    },
  );

  testWidgets(
    'disables inputs, visibility toggles, and Sign in link while submitting and restores them on failure',
    (tester) async {
      final pending = Completer<RegistrationResult>();
      final repository = FakeAuthRepository(pending: pending);
      await _pumpSignUp(tester, repository);
      await _fillForm(tester);

      await _submit(tester);
      await tester.pump();

      for (final key in [
        _nameKey,
        _emailKey,
        _passwordKey,
        _confirmPasswordKey,
      ]) {
        expect(tester.widget<TextFormField>(find.byKey(key)).enabled, isFalse);
      }

      final passwordToggleFinder = find.widgetWithIcon(
        IconButton,
        Icons.visibility_outlined,
      );
      expect(passwordToggleFinder, findsNWidgets(2));
      for (final button in tester.widgetList<IconButton>(
        passwordToggleFinder,
      )) {
        expect(button.onPressed, isNull);
      }
      expect(_obscureText(tester, _passwordKey), isTrue);

      final signInButton = find.widgetWithText(TextButton, 'Sign in');
      expect(tester.widget<TextButton>(signInButton).onPressed, isNull);

      pending.complete(
        const RegistrationFailed(
          RegistrationFailure(RegistrationFailureKind.unexpected),
        ),
      );
      await _pumpSettleSafe(tester);

      for (final key in [
        _nameKey,
        _emailKey,
        _passwordKey,
        _confirmPasswordKey,
      ]) {
        expect(tester.widget<TextFormField>(find.byKey(key)).enabled, isTrue);
      }
      for (final button in tester.widgetList<IconButton>(
        passwordToggleFinder,
      )) {
        expect(button.onPressed, isNotNull);
      }
      expect(tester.widget<TextButton>(signInButton).onPressed, isNotNull);

      await tester.ensureVisible(find.byTooltip('Show password'));
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(_obscureText(tester, _passwordKey), isFalse);
    },
  );

  testWidgets(
    'SignUpPage displays FitTrackLogoMark branding cleanly across mobile, desktop, and dark mode',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final repository = FakeAuthRepository();
        final controller = AuthSessionController(repository);
        addTearDown(controller.dispose);

        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: repository,
            sessionController: controller,
            child: MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: const SignUpPage(),
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byType(FitTrackLogoMark), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpSettleSafe(tester);

        tester.view.physicalSize = const Size(1280, 900);
        await _pumpSignUp(tester, FakeAuthRepository(), theme: theme);
        await _pumpSettleSafe(tester);
        expect(find.byKey(const Key('auth_brand_panel')), findsOneWidget);
        expect(find.byType(FitTrackLogoMark), findsOneWidget);
        expect(
          find.text('Log workouts and track personal progress'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpSettleSafe(tester);
      }
    },
  );

  testWidgets(
    'full name shows visible character counter and validates over-limit input without silent truncation',
    (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());

      expect(
        find.byKey(const Key('sign_up_full_name_counter')),
        findsOneWidget,
      );
      expect(find.text('0/80 characters'), findsOneWidget);

      final overLimitName = List.filled(81, 'B').join();
      await tester.enterText(find.byKey(_nameKey), overLimitName);
      await tester.pump();

      expect(
        tester.widget<TextFormField>(find.byKey(_nameKey)).controller?.text,
        overLimitName,
      );
      expect(find.text('81/80 characters'), findsOneWidget);

      await tester.ensureVisible(find.byKey(_emailKey));
      await tester.tap(find.byKey(_emailKey));
      await tester.pump();

      expect(find.text('Name must be 80 characters or fewer.'), findsOneWidget);
    },
  );

  testWidgets(
    'password and confirm password visibility toggles expose distinct tooltips and accessible tap targets',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _pumpSignUp(tester, FakeAuthRepository());

        final showPassword = find.byTooltip('Show password');
        final showConfirm = find.byTooltip('Show confirm password');
        expect(showPassword, findsOneWidget);
        expect(showConfirm, findsOneWidget);
        expect(tester.getSemantics(showPassword).tooltip, 'Show password');
        expect(
          tester.getSemantics(showConfirm).tooltip,
          'Show confirm password',
        );

        final passwordButtonSize = tester.getSize(showPassword);
        final confirmButtonSize = tester.getSize(showConfirm);
        expect(
          passwordButtonSize.width,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          passwordButtonSize.height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          confirmButtonSize.width,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          confirmButtonSize.height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );

        await tester.ensureVisible(showPassword);
        await tester.tap(showPassword);
        await tester.pump();
        expect(_obscureText(tester, _passwordKey), isFalse);
        expect(_obscureText(tester, _confirmPasswordKey), isTrue);
        expect(find.byTooltip('Hide password'), findsOneWidget);
        expect(
          tester.getSemantics(find.byTooltip('Hide password')).tooltip,
          'Hide password',
        );
        expect(find.byTooltip('Show confirm password'), findsOneWidget);

        await tester.ensureVisible(showConfirm);
        await tester.tap(showConfirm);
        await tester.pump();
        expect(_obscureText(tester, _confirmPasswordKey), isFalse);
        expect(find.byTooltip('Hide confirm password'), findsOneWidget);
        expect(
          tester.getSemantics(find.byTooltip('Hide confirm password')).tooltip,
          'Hide confirm password',
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'confirm password displays re-entry hint without conflicting with validation or visibility controls',
    (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());

      final confirmField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(_confirmPasswordKey),
          matching: find.byType(TextField),
        ),
      );
      expect(confirmField.decoration?.hintText, 'Re-enter your password');
      expect(find.text('Re-enter your password'), findsOneWidget);

      await tester.ensureVisible(find.byKey(_passwordKey));
      await tester.enterText(find.byKey(_passwordKey), 'strongpass1');
      await tester.ensureVisible(find.byKey(_confirmPasswordKey));
      await tester.enterText(find.byKey(_confirmPasswordKey), 'mismatch1');
      await tester.pump();

      await tester.ensureVisible(find.byKey(_nameKey));
      await tester.tap(find.byKey(_nameKey));
      await tester.pump();

      expect(find.text('Passwords do not match.'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Show confirm password'));
      await tester.tap(find.byTooltip('Show confirm password'));
      await tester.pump();
      expect(_obscureText(tester, _confirmPasswordKey), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'full name uses name keyboard configuration and advances focus cleanly on Next',
    (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());

      final nameField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(_nameKey),
          matching: find.byType(TextField),
        ),
      );
      expect(nameField.keyboardType, TextInputType.name);
      expect(nameField.textInputAction, TextInputAction.next);
      expect(nameField.textCapitalization, TextCapitalization.words);
      expect(nameField.autofillHints, contains(AutofillHints.name));

      await tester.ensureVisible(find.byKey(_nameKey));
      await tester.tap(find.byKey(_nameKey));
      await tester.pump();
      final nameFocus = tester.binding.focusManager.primaryFocus;

      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      final emailFocus = tester.binding.focusManager.primaryFocus;
      expect(emailFocus, isNot(same(nameFocus)));
      expect(emailFocus?.hasPrimaryFocus, isTrue);
      expect(
        find.descendant(
          of: find.byKey(_emailKey),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is EditableText && widget.focusNode == emailFocus,
          ),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'SignUpPage uses consistent action labels across form and success states',
    (tester) async {
      await _pumpSignUp(tester, FakeAuthRepository());
      expect(find.text('Create account'), findsOneWidget);
      expect(find.text('Create Account'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Sign in'), findsOneWidget);

      await _fillForm(tester);
      await _submit(tester);
      await _pumpSettleSafe(tester);
      expect(find.text('Back to Sign in'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpSettleSafe(tester);

      await _pumpSignUp(
        tester,
        FakeAuthRepository(
          result: const RegistrationSuccess(
            RegistrationStatus.accountCreatedAndSignedIn,
          ),
        ),
      );
      await _fillForm(tester);
      await _submit(tester);
      await _pumpSettleSafe(tester);
      expect(find.text('Continue to FitTrack'), findsOneWidget);
    },
  );

  testWidgets(
    'unavailable session status and thrown registration errors present safe feedback without duplicate notices',
    (tester) async {
      final unavailableRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.unavailable,
      );
      final unavailableController = AuthSessionController(unavailableRepo);
      await unavailableController.start();
      addTearDown(unavailableController.dispose);

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: unavailableRepo,
          sessionController: unavailableController,
          child: MaterialApp(theme: AppTheme.light, home: const SignUpPage()),
        ),
      );
      await _pumpSettleSafe(tester);

      await _fillForm(tester);
      await _submit(tester);
      await _pumpSettleSafe(tester);

      expect(unavailableRepo.calls, 0);
      expect(find.byKey(const Key('sign_up_error_notice')), findsOneWidget);
      expect(
        find.text(
          'Supabase authentication is currently unavailable. Check your Supabase configuration and try again.',
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpSettleSafe(tester);

      await _pumpSignUp(tester, _ThrowingAuthRepository());
      await _fillForm(tester);
      await _submit(tester);
      await _pumpSettleSafe(tester);

      expect(find.byKey(const Key('sign_up_error_notice')), findsOneWidget);
      expect(
        find.text(
          'Something went wrong while creating your account. Please try again.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('socket closed'), findsNothing);
    },
  );

  testWidgets(
    'SignUpPage adapts cleanly across 320px to 1440px viewports in light and dark themes',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const viewports = [
        Size(320, 720),
        Size(360, 800),
        Size(390, 844),
        Size(720, 900),
        Size(1024, 900),
        Size(1440, 900),
      ];

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final size in viewports) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;

          await _pumpSignUp(tester, FakeAuthRepository(), theme: theme);
          await _pumpSettleSafe(tester);

          expect(
            Theme.of(tester.element(find.byType(SignUpPage))).brightness,
            theme.brightness,
          );
          final formCard = find.byKey(const Key('sign_up_form_card'));
          expect(formCard, findsOneWidget);
          expect(tester.getSize(formCard).width, lessThanOrEqualTo(size.width));
          expect(
            find.byKey(const Key('auth_brand_panel')),
            size.width >= 960 ? findsOneWidget : findsNothing,
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await _pumpSettleSafe(tester);
        }
      }
    },
  );

  testWidgets(
    'full name counter and validation remain consistent with leading and trailing whitespace',
    (tester) async {
      final repository = FakeAuthRepository();
      await _pumpSignUp(tester, repository);

      final theme = Theme.of(tester.element(find.byKey(_nameKey)));
      final counterFinder = find.byKey(const Key('sign_up_full_name_counter'));

      // Leading whitespace only should count as 0 effective characters.
      await tester.enterText(find.byKey(_nameKey), '   ');
      await tester.pump();
      expect(find.text('0/80 characters'), findsOneWidget);
      expect(
        tester.widget<Text>(counterFinder).style?.color,
        theme.colorScheme.onSurfaceVariant,
      );

      // Leading whitespace pushing raw length to 82 while effective length is 79.
      final leadingPadded = '   ${List.filled(79, 'A').join()}';
      await tester.enterText(find.byKey(_nameKey), leadingPadded);
      await tester.pump();
      expect(find.text('79/80 characters'), findsOneWidget);
      expect(
        tester.widget<Text>(counterFinder).style?.color,
        theme.colorScheme.onSurfaceVariant,
      );

      await tester.ensureVisible(find.byKey(_emailKey));
      await tester.tap(find.byKey(_emailKey));
      await tester.pump();
      expect(find.text('Name must be 80 characters or fewer.'), findsNothing);

      // Trailing whitespace pushing raw length to 83 while effective length is exactly 80.
      final trailingPadded = '${List.filled(80, 'A').join()}   ';
      await _fillForm(tester, name: trailingPadded, email: 'alex@example.com');
      await tester.pump();
      expect(find.text('80/80 characters'), findsOneWidget);
      expect(
        tester.widget<Text>(counterFinder).style?.color,
        theme.colorScheme.onSurfaceVariant,
      );

      await _submit(tester);
      await _pumpSettleSafe(tester);
      expect(repository.calls, 1);
      expect(repository.lastRequest?.fullName.length, 80);

      // More than 80 effective characters with surrounding whitespace shows error counter and rejects.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpSettleSafe(tester);
      final rejected = FakeAuthRepository();
      await _pumpSignUp(tester, rejected);

      final overLimitPadded = '  ${List.filled(81, 'B').join()}  ';
      await tester.enterText(find.byKey(_nameKey), overLimitPadded);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      expect(
        tester.widget<TextFormField>(find.byKey(_nameKey)).controller?.text,
        overLimitPadded,
      );
      expect(find.text('81/80 characters'), findsOneWidget);
      expect(
        tester.widget<Text>(counterFinder).style?.color,
        theme.colorScheme.error,
      );

      await tester.ensureVisible(find.byKey(_emailKey));
      await tester.tap(find.byKey(_emailKey));
      await tester.pump();
      expect(find.text('Name must be 80 characters or fewer.'), findsOneWidget);
      expect(rejected.calls, 0);
    },
  );
}

Future<void> _pumpSignUp(
  WidgetTester tester,
  AuthRepository? repository, {
  ThemeData? theme,
  String? redirectUri = _testSignupRedirectUri,
  String? unavailableMessage,
}) async {
  await tester.pumpWidget(
    AuthRepositoryScope(
      repository: repository,
      sessionController: AuthSessionController(repository),
      signupRedirectUri: redirectUri,
      unavailableMessage: unavailableMessage,
      child: MaterialApp(
        theme: theme ?? AppTheme.light,
        home: const SignUpPage(),
      ),
    ),
  );
}

class _CountingNavigatorObserver extends NavigatorObserver {
  int pushes = 0;
  int pops = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pops++;
  }
}

Future<void> _fillForm(
  WidgetTester tester, {
  String name = 'Alex Morgan',
  String email = 'alex@example.com',
  String password = 'strongpass1',
  String confirmation = 'strongpass1',
}) async {
  await tester.enterText(find.byKey(_nameKey), name);
  await tester.enterText(find.byKey(_emailKey), email);
  if (password.isNotEmpty) {
    await tester.enterText(find.byKey(_passwordKey), password);
  }
  if (confirmation.isNotEmpty) {
    await tester.enterText(find.byKey(_confirmPasswordKey), confirmation);
  }
}

Future<void> _submit(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(_submitKey));
  await tester.tap(find.byKey(_submitKey));
  await tester.pump();
}

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    this.failure,
    this.pending,
    this.result,
    this.initialStatus = AuthSessionStatus.unauthenticated,
    this.initialUserId,
  });

  final RegistrationFailure? failure;
  final Completer<RegistrationResult>? pending;
  final RegistrationResult? result;
  final AuthSessionStatus initialStatus;
  final String? initialUserId;
  int calls = 0;
  RegistrationRequest? lastRequest;
  @override
  Future<AuthSession> restoreSession() async =>
      AuthSession(initialStatus, userId: initialUserId);
  @override
  Stream<AuthSession> get authStateChanges => const Stream.empty();
  @override
  Future<AuthOperationResult> signInWithPassword(
    String email,
    String password,
  ) async => const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected));
  @override
  Future<AuthOperationResult> signOut() async => const AuthOperationSuccess();
  @override
  Future<AuthOperationResult> sendPasswordRecovery(
    String email,
    String redirectTo,
  ) async => const AuthOperationSuccess();
  @override
  Future<AuthOperationResult> updatePassword(String password) async =>
      const AuthOperationSuccess();
  @override
  Future<AuthOperationResult> changeSignedInPassword({
    required String expectedUserId,
    required String currentPassword,
    required String newPassword,
  }) async => const AuthOperationSuccess();
  @override
  Future<AuthAccountResult> getAccountProfile() async =>
      const AuthAccountLoaded(AuthAccountProfile(email: null, fullName: null));
  @override
  Future<AuthOperationResult> updateDisplayName(String fullName) async =>
      const AuthOperationSuccess();

  @override
  Future<RegistrationResult> register(RegistrationRequest request) {
    calls++;
    lastRequest = request;
    if (pending != null) return pending!.future;
    if (failure != null) return Future.value(RegistrationFailed(failure!));
    return Future.value(
      result ??
          const RegistrationSuccess(
            RegistrationStatus.emailConfirmationRequired,
          ),
    );
  }
}

class _ThrowingAuthRepository extends FakeAuthRepository {
  @override
  Future<RegistrationResult> register(RegistrationRequest request) async {
    calls++;
    throw StateError('backend detail: socket closed');
  }
}

bool _obscureText(WidgetTester tester, Key fieldKey) => tester
    .widget<EditableText>(
      find.descendant(
        of: find.byKey(fieldKey),
        matching: find.byType(EditableText),
      ),
    )
    .obscureText;

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump();
}
