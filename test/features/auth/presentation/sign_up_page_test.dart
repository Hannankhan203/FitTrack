import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/domain/registration.dart';
import 'package:fittrack/features/auth/data/supabase_auth_repository.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/auth/presentation/login_page.dart';
import 'package:fittrack/features/auth/presentation/sign_up_page.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';

const _nameKey = Key('sign_up_full_name');
const _emailKey = Key('sign_up_email');
const _passwordKey = Key('sign_up_password');
const _confirmPasswordKey = Key('sign_up_confirm_password');
const _submitKey = Key('sign_up_submit');

void main() {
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
      await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();

    expect(repository.calls, 1);
    expect(repository.lastRequest?.fullName, 'Alex Morgan');
    expect(repository.lastRequest?.email, 'Alex@Example.com');
    expect(repository.lastRequest?.password, 'strongpass1');
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining('If an account can be created'), findsOneWidget);
    expect(find.text('Alex@Example.com'), findsNothing);
  });

  testWidgets('passes the configured callback into registration', (
    tester,
  ) async {
    const redirectUri = 'test-app://callback/confirm';
    final repository = FakeAuthRepository();
    await _pumpSignUp(tester, repository, redirectUri: redirectUri);
    await _fillForm(tester);
    await _submit(tester);
    await tester.pumpAndSettle();

    expect(repository.lastRequest?.emailRedirectTo, redirectUri);
    expect(find.text('Check your email'), findsOneWidget);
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
    await tester.pumpAndSettle();

    expect(find.text('Account created'), findsOneWidget);
    expect(find.textContaining('you are signed in'), findsOneWidget);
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
    await tester.pumpAndSettle();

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
    expect(
      tester.widget<FilledButton>(find.byKey(_submitKey)).onPressed,
      isNull,
    );
    await tester.tap(find.byKey(_submitKey));
    await tester.pump();
    expect(repository.calls, 1);

    pending.complete(
      const RegistrationSuccess(RegistrationStatus.emailConfirmationRequired),
    );
    await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('login_create_account')));
    await tester.tap(find.byKey(const Key('login_create_account')));
    await tester.pumpAndSettle();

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
    await tester.pumpAndSettle();
    expect(find.byType(SignUpPage), findsOneWidget);

    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(observer.pushes, 2);
    expect(observer.pops, 1);
    expect(find.byType(SignUpPage), findsNothing);
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('direct signup entry safely pushes Login as a fallback', (
    tester,
  ) async {
    await _pumpSignUp(tester, FakeAuthRepository());
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(SignUpPage), findsNothing);

    Navigator.of(tester.element(find.byType(LoginPage))).pop();
    await tester.pumpAndSettle();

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
    await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();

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
    await tester.pumpAndSettle();
    final submit = find.byKey(_submitKey);
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();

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
    await tester.pumpAndSettle();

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
    await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();

      expect(signUpCalled, isTrue);
      expect(find.text('Check your email'), findsOneWidget);
    },
  );
}

Future<void> _pumpSignUp(
  WidgetTester tester,
  AuthRepository? repository, {
  ThemeData? theme,
  String? redirectUri,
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
  FakeAuthRepository({this.failure, this.pending, this.result});

  final RegistrationFailure? failure;
  final Completer<RegistrationResult>? pending;
  final RegistrationResult? result;
  int calls = 0;
  RegistrationRequest? lastRequest;
  @override
  Future<AuthSession> restoreSession() async =>
      const AuthSession(AuthSessionStatus.unauthenticated);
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

bool _obscureText(WidgetTester tester, Key fieldKey) => tester
    .widget<EditableText>(
      find.descendant(
        of: find.byKey(fieldKey),
        matching: find.byType(EditableText),
      ),
    )
    .obscureText;
