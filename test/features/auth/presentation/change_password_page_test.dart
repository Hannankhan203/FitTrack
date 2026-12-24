import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/auth/presentation/change_password_page.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';

import '../../../fakes/fake_auth_repository.dart';

const _userId = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  testWidgets(
    'validates current password, policy, confirmation, and difference',
    (tester) async {
      final harness = await _pumpChangePassword(tester);
      addTearDown(harness.dispose);

      await tester.enterText(
        find.byKey(const Key('current_password')),
        'Samepass123',
      );
      await tester.enterText(
        find.byKey(const Key('signed_in_new_password')),
        'Samepass123',
      );
      await tester.enterText(
        find.byKey(const Key('signed_in_confirm_password')),
        'Samepass123',
      );
      await tester.tap(find.byKey(const Key('change_password_submit')));
      await tester.pump();
      expect(
        find.text(
          'Choose a new password that differs from your current password.',
        ),
        findsOneWidget,
      );
      expect(harness.auth.changePasswordCalls, 0);

      await tester.enterText(
        find.byKey(const Key('signed_in_new_password')),
        'short',
      );
      await tester.tap(find.byKey(const Key('change_password_submit')));
      await tester.pump();
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
    },
  );

  testWidgets('prevents duplicate submission and clears fields after success', (
    tester,
  ) async {
    final harness = await _pumpChangePassword(tester);
    addTearDown(harness.dispose);
    final completion = Completer<AuthOperationResult>();
    harness.auth.changePasswordCompleter = completion;
    await _fillValidForm(tester);

    await tester.tap(find.byKey(const Key('change_password_submit')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('change_password_submit')));
    await tester.pump();
    expect(harness.auth.changePasswordCalls, 1);
    final submitButton = tester.widget<AppActionButton>(
      find.byKey(const Key('change_password_submit')),
    );
    expect(submitButton.onPressed, isNull);
    expect(submitButton.isLoading, isTrue);
    expect(
      find.descendant(
        of: find.byKey(const Key('change_password_submit')),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.liveRegion == true &&
              w.properties.label == 'Updating password…',
        ),
      ),
      findsOneWidget,
    );
    for (final key in const [
      Key('current_password'),
      Key('signed_in_new_password'),
      Key('signed_in_confirm_password'),
    ]) {
      expect(tester.widget<TextFormField>(find.byKey(key)).enabled, isFalse);
    }

    completion.complete(const AuthOperationSuccess());
    await tester.pumpAndSettle();
    expect(
      find.text('Your password was updated successfully.'),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.byKey(const Key('change_password_success')),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      ),
      findsOneWidget,
    );
    for (final key in const [
      Key('current_password'),
      Key('signed_in_new_password'),
      Key('signed_in_confirm_password'),
    ]) {
      final field = tester.widget<TextFormField>(find.byKey(key));
      expect(field.controller!.text, isEmpty);
    }
  });

  testWidgets(
    'shows safe reauthentication failure and retains fields for retry',
    (tester) async {
      final harness = await _pumpChangePassword(
        tester,
        auth: FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _userId,
          changePasswordResult: const AuthOperationFailed(
            AuthFailure(AuthFailureKind.invalidCurrentPassword),
          ),
        ),
      );
      addTearDown(harness.dispose);
      await _fillValidForm(tester);
      await tester.tap(find.byKey(const Key('change_password_submit')));
      await tester.pumpAndSettle();
      expect(
        find.text('The current password is incorrect. Check it and try again.'),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.byKey(const Key('change_password_error')),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('current_password')))
            .controller!
            .text,
        'Currentpass123',
      );
    },
  );

  testWidgets(
    'uses compact shared content width and semantic containers for error and success feedback',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final harness = await _pumpChangePassword(
        tester,
        auth: FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _userId,
          changePasswordResult: const AuthOperationFailed(
            AuthFailure(AuthFailureKind.invalidCurrentPassword),
          ),
        ),
        theme: AppTheme.light,
      );
      addTearDown(harness.dispose);

      expect(
        tester.getSize(find.byKey(const Key('change_password_submit'))).width,
        lessThanOrEqualTo(AppSizes.pageContentCompact),
      );

      await _fillValidForm(tester);
      await tester.tap(find.byKey(const Key('change_password_submit')));
      await tester.pumpAndSettle();

      final errorBox = tester.widget<DecoratedBox>(
        find
            .ancestor(
              of: find.byKey(const Key('change_password_error')),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(
        (errorBox.decoration as BoxDecoration).color,
        AppTheme.light.colorScheme.errorContainer,
      );
      expect(find.byIcon(Icons.error_outline), findsOneWidget);

      final successCompleter = Completer<AuthOperationResult>();
      harness.auth.changePasswordCompleter = successCompleter;
      await tester.tap(find.byKey(const Key('change_password_submit')));
      await tester.pump();
      successCompleter.complete(const AuthOperationSuccess());
      await tester.pumpAndSettle();

      final successBox = tester.widget<DecoratedBox>(
        find
            .ancestor(
              of: find.byKey(const Key('change_password_success')),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(
        (successBox.decoration as BoxDecoration).color,
        AppTheme.light.extension<AppSemanticColors>()!.successContainer,
      );
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    },
  );

  testWidgets(
    'unscoped ChangePasswordPage handles submit safely without throwing',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: ChangePasswordPage()));
      await _fillValidForm(tester);
      await tester.tap(find.byKey(const Key('change_password_submit')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('change_password_error')), findsOneWidget);
      expect(
        find.text('We could not update your password. Please try again.'),
        findsOneWidget,
      );
    },
  );
}

Future<void> _fillValidForm(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const Key('current_password')),
    'Currentpass123',
  );
  await tester.enterText(
    find.byKey(const Key('signed_in_new_password')),
    'Newpass456',
  );
  await tester.enterText(
    find.byKey(const Key('signed_in_confirm_password')),
    'Newpass456',
  );
}

Future<_Harness> _pumpChangePassword(
  WidgetTester tester, {
  FakeAuthRepository? auth,
  ThemeData? theme,
}) async {
  auth ??= FakeAuthRepository(
    initialStatus: AuthSessionStatus.authenticated,
    initialUserId: _userId,
  );
  final session = AuthSessionController(auth);
  await session.start();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: AuthRepositoryScope(
        repository: auth,
        sessionController: session,
        child: const ChangePasswordPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(auth, session);
}

class _Harness {
  const _Harness(this.auth, this.session);
  final FakeAuthRepository auth;
  final AuthSessionController session;
  void dispose() {
    session.dispose();
    auth.changes.close();
  }
}
