import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_callback.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/forgot_password_page.dart';
import 'package:fittrack/features/auth/presentation/login_page.dart';
import 'package:fittrack/features/auth/presentation/password_update_page.dart';
import 'package:fittrack/features/profile/presentation/profile_page.dart';
import 'package:fittrack/features/settings/presentation/settings_page.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';
import '../../../fakes/fake_appearance_preference_repository.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'recovery validates email, normalizes it, and keeps success generic',
    (tester) async {
      final repo = FakeAuthRepository();
      await _pump(
        tester,
        repo,
        redirectUri: 'com.fittrack.testing:/auth-callback',
      );
      await tester.ensureVisible(find.text('Forgot password?'));
      await tester.tap(find.text('Forgot password?'));
      await _pumpSettleSafe(tester);
      expect(find.byType(ForgotPasswordPage), findsOneWidget);
      await tester.tap(find.byKey(const Key('send_reset_link')));
      await _pumpSettleSafe(tester);
      expect(find.text('Enter your email address.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('recovery_email')),
        'not-an-email',
      );
      await tester.tap(find.byKey(const Key('send_reset_link')));
      await _pumpSettleSafe(tester);
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('recovery_email')),
        '  Alex@Example.com  ',
      );
      await tester.tap(find.byKey(const Key('send_reset_link')));
      await _pumpSettleSafe(tester);
      expect(repo.recoveryCalls, 1);
      expect(repo.recoveryEmail, 'Alex@Example.com');
      expect(repo.recoveryRedirect, 'com.fittrack.testing:/auth-callback');
      expect(find.textContaining('If the address is eligible'), findsOneWidget);
      expect(find.textContaining('Alex@Example.com'), findsNothing);
    },
  );

  testWidgets(
    'recovery without configured redirect explains unavailable configuration',
    (tester) async {
      final repo = FakeAuthRepository();
      await _pump(tester, repo);
      await tester.ensureVisible(find.text('Forgot password?'));
      await tester.tap(find.text('Forgot password?'));
      await _pumpSettleSafe(tester);
      await tester.enterText(
        find.byKey(const Key('recovery_email')),
        'alex@example.com',
      );
      await tester.tap(find.byKey(const Key('send_reset_link')));
      await _pumpSettleSafe(tester);
      expect(repo.recoveryCalls, 0);
      expect(
        find.textContaining('Password recovery is not configured yet'),
        findsOneWidget,
      );
    },
  );

  testWidgets('password update validates rules, confirmation, and visibility', (
    tester,
  ) async {
    final repo = FakeAuthRepository(
      initialStatus: AuthSessionStatus.passwordRecovery,
    );
    await _pump(tester, repo);
    expect(find.byType(PasswordUpdatePage), findsOneWidget);
    await tester.tap(find.byKey(const Key('update_password')));
    await _pumpSettleSafe(tester);
    expect(find.text('Enter a new password.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('new_password')), 'short');
    await tester.enterText(
      find.byKey(const Key('confirm_new_password')),
      'no-match',
    );
    await tester.tap(find.byKey(const Key('update_password')));
    await _pumpSettleSafe(tester);
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('new_password')),
      'Strongpass1',
    );
    await tester.enterText(
      find.byKey(const Key('confirm_new_password')),
      'Strongpass2',
    );
    await tester.tap(find.byKey(const Key('update_password')));
    await _pumpSettleSafe(tester);
    expect(find.text('Passwords do not match.'), findsOneWidget);
    await tester.tap(find.byTooltip('Show password').first);
    await tester.pump();
    expect(_isObscured(tester, 'new_password'), isFalse);
    expect(_isObscured(tester, 'confirm_new_password'), isTrue);
  });

  testWidgets(
    'password update requires recovery state and successful operation',
    (tester) async {
      final repo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.passwordRecovery,
      );
      await _pump(tester, repo);
      await tester.enterText(
        find.byKey(const Key('new_password')),
        'Strongpass1',
      );
      await tester.enterText(
        find.byKey(const Key('confirm_new_password')),
        'Strongpass1',
      );
      await tester.tap(find.byKey(const Key('update_password')));
      await _pumpSettleSafe(tester);
      expect(repo.passwordUpdateCalls, 1);
      expect(repo.updatedPassword, 'Strongpass1');
      expect(find.byType(NavigationBar), findsOneWidget);

      final failedUpdate = FakeAuthRepository(
        initialStatus: AuthSessionStatus.passwordRecovery,
        passwordResult: const AuthOperationFailed(
          AuthFailure(AuthFailureKind.weakPassword),
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester, failedUpdate);
      await tester.enterText(
        find.byKey(const Key('new_password')),
        'Strongpass1',
      );
      await tester.enterText(
        find.byKey(const Key('confirm_new_password')),
        'Strongpass1',
      );
      await tester.tap(find.byKey(const Key('update_password')));
      await _pumpSettleSafe(tester);
      expect(find.byType(PasswordUpdatePage), findsOneWidget);
      expect(
        find.text('Choose a stronger password and try again.'),
        findsOneWidget,
      );
      expect(find.byType(NavigationBar), findsNothing);

      final expired = FakeAuthRepository(
        initialStatus: AuthSessionStatus.recoveryUnavailable,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester, expired);
      expect(find.byType(PasswordRecoveryUnavailablePage), findsOneWidget);
      expect(find.textContaining('invalid or has expired'), findsOneWidget);
      expect(expired.passwordUpdateCalls, 0);
    },
  );

  testWidgets('canceling recovery clears its session and returns to login', (
    tester,
  ) async {
    final repo = FakeAuthRepository(
      initialStatus: AuthSessionStatus.passwordRecovery,
    );
    await _pump(tester, repo);
    await tester.enterText(
      find.byKey(const Key('new_password')),
      'Strongpass1',
    );
    await tester.enterText(
      find.byKey(const Key('confirm_new_password')),
      'Strongpass1',
    );
    await tester.tap(find.byKey(const Key('cancel_password_recovery')));
    await _pumpSettleSafe(tester);

    expect(repo.logoutCalls, 1);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(PasswordUpdatePage), findsNothing);
  });

  testWidgets(
    'profile shows and updates metadata safely without deletion affordance',
    (tester) async {
      final repo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      await _pump(tester, repo);
      await tester.tap(find.text('Profile').last);
      await _pumpSettleSafe(tester);
      expect(find.byType(ProfilePage), findsOneWidget);
      expect(find.text('alex@example.com'), findsOneWidget);
      expect(find.text('Alex Morgan'), findsWidgets);
      expect(find.text('Delete account'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('profile_edit')));
      await tester.tap(find.byKey(const Key('profile_edit')));
      await _pumpSettleSafe(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        '  Alex M.  ',
      );
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await _pumpSettleSafe(tester);
      expect(repo.updatedName, 'Alex M.');
      expect(find.text('Display name saved.'), findsOneWidget);
      expect(find.byKey(const Key('profile_sign_out')), findsOneWidget);
    },
  );

  testWidgets(
    'account profile update failure stays on Profile with a safe message',
    (tester) async {
      final repo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        profileUpdateResult: const AuthOperationFailed(
          AuthFailure(AuthFailureKind.accountUnavailable),
        ),
      );
      await _pump(tester, repo);
      await tester.tap(find.text('Profile').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_edit')));
      await tester.tap(find.byKey(const Key('profile_edit')));
      await _pumpSettleSafe(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Alex M.',
      );
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await _pumpSettleSafe(tester);
      expect(
        find.textContaining('account display name was not'),
        findsOneWidget,
      );
      expect(find.byType(NavigationBar), findsOneWidget);
    },
  );

  testWidgets(
    'missing profile metadata stays blank and is clearly unavailable',
    (tester) async {
      final repo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        accountProfile: const AuthAccountProfile(email: null, fullName: null),
      );
      await _pump(tester, repo);
      await tester.tap(find.text('Profile').last);
      await _pumpSettleSafe(tester);
      expect(find.text('Email address unavailable.'), findsOneWidget);
      expect(find.text('Not provided'), findsWidgets);
      expect(find.text('Alex Morgan'), findsWidgets);
      await tester.ensureVisible(find.byKey(const Key('profile_edit')));
      await tester.tap(find.byKey(const Key('profile_edit')));
      await _pumpSettleSafe(tester);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('profile_display_name')),
            )
            .controller!
            .text,
        'Alex Morgan',
      );
    },
  );

  testWidgets(
    'reset and recovery screens support both themes and narrow view',
    (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(theme.brightness),
            theme: theme,
            home: const ForgotPasswordPage(),
          ),
        );
        expect(
          Theme.of(tester.element(find.byType(ForgotPasswordPage))).brightness,
          theme.brightness,
        );
        await _pumpSettleSafe(tester);
      }
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.dark, home: const PasswordUpdatePage()),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'same-user recovery and expired links dismiss pushed routes cleanly',
    (tester) async {
      final signedOutRepo = FakeAuthRepository();
      await _pump(tester, signedOutRepo);
      await tester.ensureVisible(find.text('Forgot password?'));
      await tester.tap(find.text('Forgot password?'));
      await _pumpSettleSafe(tester);
      expect(find.byType(ForgotPasswordPage), findsOneWidget);

      signedOutRepo.emitSession(AuthSessionStatus.recoveryUnavailable);
      await tester.pumpAndSettle();
      expect(find.byType(ForgotPasswordPage), findsNothing);
      expect(find.byType(PasswordRecoveryUnavailablePage), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpSettleSafe(tester);

      final signedInRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      await _pump(tester, signedInRepo);
      await tester.tap(find.text('Profile').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(
        find.byKey(const Key('profile_open_settings')),
      );
      await tester.tap(find.byKey(const Key('profile_open_settings')));
      await _pumpSettleSafe(tester);
      expect(find.byType(SettingsPage), findsOneWidget);

      signedInRepo.emitSession(
        AuthSessionStatus.passwordRecovery,
        userId: 'test-user',
      );
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.byType(PasswordUpdatePage), findsOneWidget);
    },
  );

  testWidgets(
    'unscoped recovery and login pages handle actions without throwing',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: ForgotPasswordPage()));
      await tester.enterText(
        find.byKey(const Key('recovery_email')),
        'alex@example.com',
      );
      await tester.tap(find.byKey(const Key('send_reset_link')));
      await _pumpSettleSafe(tester);
      expect(tester.takeException(), isNull);
      expect(
        find.text('We could not send the reset request. Please try again.'),
        findsOneWidget,
      );

      await tester.pumpWidget(const MaterialApp(home: PasswordUpdatePage()));
      await tester.enterText(
        find.byKey(const Key('new_password')),
        'Strongpass1',
      );
      await tester.enterText(
        find.byKey(const Key('confirm_new_password')),
        'Strongpass1',
      );
      await tester.tap(find.byKey(const Key('update_password')));
      await _pumpSettleSafe(tester);
      expect(tester.takeException(), isNull);
      expect(
        find.textContaining('We could not update your password.'),
        findsOneWidget,
      );

      await tester.pumpWidget(const MaterialApp(home: LoginPage()));
      await _pumpSettleSafe(tester);
      await tester.enterText(
        find.byKey(const Key('login_email')),
        'alex@example.com',
      );
      await tester.enterText(find.byKey(const Key('login_password')), 'secret');
      await tester.ensureVisible(find.byKey(const Key('login_submit')));
      await tester.tap(find.byKey(const Key('login_submit')));
      await _pumpSettleSafe(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('login_error_notice')), findsOneWidget);
    },
  );

  testWidgets(
    'recovery unavailable displays tailored cross-device notice and opens forgot password',
    (tester) async {
      final repo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.recoveryUnavailable,
      );
      final controller = AuthSessionController(
        repo,
        initialCallbackNotice: AuthCallbackNotice.fromKind(
          AuthCallbackKind.recoveryCrossDevice,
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

      await tester.pumpWidget(
        FitTrackApp(
          authRepository: repo,
          profileRepositories: profiles.bundle,
          sessionController: controller,
          appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(PasswordRecoveryUnavailablePage), findsOneWidget);
      expect(find.text('Open this link on the same device'), findsOneWidget);
      expect(
        find.textContaining('same browser or device where you requested'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('recovery_unavailable_request_new')),
      );
      // Execute returnToLogin() rebuild and post-frame push callbacks.
      await tester.pump();
      // Mount ForgotPasswordPage and start its route transition (ambient motion
      // on AuthMotionConfig.recovery runs continuously, so pumpAndSettle hangs).
      await tester.pump();
      // Advance past the default 300ms MaterialPageRoute transition.
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
      expect(find.byType(ForgotPasswordPage), findsOneWidget);
      expect(controller.callbackNotice, isNull);
    },
  );
}

Future<void> _pump(
  WidgetTester tester,
  FakeAuthRepository repo, {
  String? redirectUri,
}) async {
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
      recoveryRedirectUri: redirectUri,
      appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
    ),
  );
  await _pumpSettleSafe(tester);
}

bool _isObscured(WidgetTester tester, String key) => tester
    .widget<EditableText>(
      find.descendant(
        of: find.byKey(Key(key)),
        matching: find.byType(EditableText),
      ),
    )
    .obscureText;

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}
