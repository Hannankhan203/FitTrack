import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/account_data/domain/account_data_repository.dart';
import 'package:fittrack/features/account_data/domain/personal_data_export.dart';
import 'package:fittrack/features/account_data/domain/personal_data_report_common.dart';
import 'package:fittrack/features/account_data/domain/personal_data_restore.dart';
import 'package:fittrack/features/account_data/presentation/personal_data_archive_sharer.dart';
import 'package:fittrack/features/account_data/presentation/personal_data_page.dart';
import 'package:fittrack/features/account_data/presentation/personal_data_repository_scope.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/registration.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';

void main() {
  testWidgets(
    'deletion requires password and exact confirmation and prevents duplicates',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _AuthRepository();
      final session = AuthSessionController(auth);
      await session.start();
      final pending = Completer<AccountDeletionResult>();
      final data = _DataRepository()..pending = pending;
      await tester.pumpWidget(_app(session, auth, data));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('personal_data_delete_account')));
      await tester.pumpAndSettle();
      expect(find.byType(DeleteAccountPage), findsOneWidget);
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('account_deletion_submit')),
            )
            .variant,
        AppButtonVariant.destructive,
      );
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('account_deletion_submit')),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField).at(0), 'current-password');
      await tester.enterText(find.byType(TextField).at(1), 'DELETE ');
      await tester.pump();
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('account_deletion_submit')),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField).at(1), 'DELETE');
      await tester.pump();
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('account_deletion_submit')),
            )
            .onPressed,
        isNotNull,
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('account_deletion_submit')),
      );
      await tester.tap(find.byKey(const Key('account_deletion_submit')));
      await tester.pump();
      expect(data.deleteCalls, 1);
      final busySubmit = tester.widget<AppActionButton>(
        find.byKey(const Key('account_deletion_submit')),
      );
      expect(busySubmit.onPressed, isNull);
      expect(busySubmit.isLoading, isTrue);
      expect(
        tester.widget<TextField>(find.byType(TextField).at(0)).enabled,
        isFalse,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).enabled,
        isFalse,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('account_deletion_submit')),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.liveRegion == true &&
                w.properties.label == 'Processing deletion…',
          ),
        ),
        findsOneWidget,
      );
      pending.complete(
        const AccountDeletionFailure('Cleanup is incomplete.', retryable: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cleanup is incomplete.'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const Key('account_deletion_error')),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('Account deletion completed'), findsNothing);
      expect(data.lastOperationId, isNotEmpty);
      final firstOperation = data.lastOperationId;
      data.nextResult = const AccountDeletionProgress(
        AccountDeletionState.completed,
        operationId: 'backend-resolved-operation',
      );
      await tester.enterText(find.byType(TextField).at(0), 'current-password');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('account_deletion_submit')));
      await tester.pumpAndSettle();
      expect(data.deleteCalls, 2);
      expect(data.operationIds, [firstOperation, firstOperation]);
      expect(find.text('Account deletion completed'), findsOneWidget);
      expect(find.byKey(const Key('account_deletion_finish')), findsOneWidget);
      expect(
        tester.widget<AppActionButton>(
          find.byKey(const Key('account_deletion_finish')),
        ),
        isNotNull,
      );
      session.dispose();
      await auth.changes.close();
    },
  );

  testWidgets('only trusted completed response shows deletion success', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = _AuthRepository();
    final session = AuthSessionController(auth);
    await session.start();
    final data = _DataRepository()
      ..nextResult = const AccountDeletionProgress(
        AccountDeletionState.completed,
        operationId: 'op',
      );
    await tester.pumpWidget(_app(session, auth, data));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('personal_data_delete_account')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'current-password');
    await tester.enterText(find.byType(TextField).at(1), 'DELETE');
    await tester.pump();
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('account_deletion_submit')),
    );
    await tester.tap(find.byKey(const Key('account_deletion_submit')));
    await tester.pumpAndSettle();
    expect(find.text('Account deletion completed'), findsOneWidget);
    expect(
      find.text(
        'The trusted deletion service confirmed storage cleanup, database cleanup, and Auth identity deletion. This action is permanent.',
      ),
      findsOneWidget,
    );
    session.dispose();
    await auth.changes.close();
  });

  testWidgets('canceling the deletion route leaves the account untouched', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = _AuthRepository();
    final session = AuthSessionController(auth);
    await session.start();
    final data = _DataRepository();
    await tester.pumpWidget(_app(session, auth, data));
    await tester.pumpAndSettle();

    final deleteAction = find.byKey(const Key('personal_data_delete_account'));
    await tester.ensureVisible(deleteAction);
    await tester.tap(deleteAction);
    await tester.pumpAndSettle();
    expect(find.byType(DeleteAccountPage), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(DeleteAccountPage), findsNothing);
    expect(data.deleteCalls, 0);
    expect(find.byType(PersonalDataPage), findsOneWidget);
    session.dispose();
    await auth.changes.close();
  });

  testWidgets('account switch discards a pending deletion result', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = _AuthRepository();
    final session = AuthSessionController(auth);
    await session.start();
    final pending = Completer<AccountDeletionResult>();
    final data = _DataRepository()..pending = pending;
    await tester.pumpWidget(_app(session, auth, data));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('personal_data_delete_account')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'current-password');
    await tester.enterText(find.byType(TextField).at(1), 'DELETE');
    await tester.pump();
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account_deletion_submit')));
    await tester.pump();
    auth.emitSession('other-owner');
    pending.complete(
      const AccountDeletionProgress(
        AccountDeletionState.completed,
        operationId: 'old-account-operation',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Account deletion completed'), findsNothing);
    session.dispose();
    await auth.changes.close();
  });

  testWidgets(
    'completion screen shows live-region warning when local sign-out fails and allows retry',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _AuthRepository()
        ..nextSignOutResult = const AuthOperationFailed(
          AuthFailure(AuthFailureKind.connectionUnavailable),
        );
      final session = AuthSessionController(auth);
      await session.start();
      final data = _DataRepository()
        ..nextResult = const AccountDeletionProgress(
          AccountDeletionState.completed,
          operationId: 'op-complete',
        );
      await tester.pumpWidget(_app(session, auth, data));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('personal_data_delete_account')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'current-password');
      await tester.enterText(find.byType(TextField).at(1), 'DELETE');
      await tester.pump();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('account_deletion_submit')),
      );
      await tester.tap(find.byKey(const Key('account_deletion_submit')));
      await tester.pumpAndSettle();

      expect(find.text('Account deletion completed'), findsOneWidget);
      expect(find.byKey(const Key('account_deletion_message')), findsNothing);

      await tester.tap(find.byKey(const Key('account_deletion_finish')));
      await tester.pumpAndSettle();

      expect(find.byType(DeleteAccountPage), findsOneWidget);
      expect(find.text('Account deletion completed'), findsOneWidget);
      final warningFinder = find.byKey(const Key('account_deletion_message'));
      expect(warningFinder, findsOneWidget);
      expect(
        tester.widget<Text>(warningFinder).data,
        allOf(
          contains('permanently deleted'),
          contains('local sign-out could not be completed'),
          contains('cannot be restored'),
        ),
      );
      expect(
        find.ancestor(
          of: warningFinder,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('Retry sign out'), findsOneWidget);
      expect(auth.signOutCalls, 1);

      auth.nextSignOutResult = const AuthOperationSuccess(
        session: AuthSession(AuthSessionStatus.unauthenticated),
      );
      await tester.tap(find.byKey(const Key('account_deletion_finish')));
      await tester.pumpAndSettle();

      expect(auth.signOutCalls, 2);
      expect(find.byType(DeleteAccountPage), findsNothing);
      expect(find.byType(PersonalDataPage), findsOneWidget);
      session.dispose();
      await auth.changes.close();
    },
  );

  testWidgets(
    'blocks back navigation while deletion or sign-out is busy and restores it afterwards',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _AuthRepository();
      final session = AuthSessionController(auth);
      await session.start();
      final pendingDeletion = Completer<AccountDeletionResult>();
      final data = _DataRepository()..pending = pendingDeletion;
      await tester.pumpWidget(_app(session, auth, data));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('personal_data_delete_account')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'current-password');
      await tester.enterText(find.byType(TextField).at(1), 'DELETE');
      await tester.pump();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();

      expect(
        tester.widget<BackButton>(find.byType(BackButton)).onPressed,
        isNotNull,
      );

      await tester.ensureVisible(
        find.byKey(const Key('account_deletion_submit')),
      );
      await tester.tap(find.byKey(const Key('account_deletion_submit')));
      await tester.pump();

      expect(
        tester.widget<BackButton>(find.byType(BackButton)).onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(DeleteAccountPage), findsOneWidget);

      pendingDeletion.complete(
        const AccountDeletionFailure('Temporary error.', retryable: true),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<BackButton>(find.byType(BackButton)).onPressed,
        isNotNull,
      );
      expect(find.text('Check deletion status'), findsOneWidget);
      expect(find.text('Retry deletion'), findsOneWidget);

      data.nextStatusResult = const AccountDeletionProgress(
        AccountDeletionState.completed,
        operationId: 'op-status',
      );
      await tester.tap(find.text('Check deletion status'));
      await tester.pumpAndSettle();
      expect(find.text('Account deletion completed'), findsOneWidget);

      final pendingSignOut = Completer<AuthOperationResult>();
      auth.pendingSignOut = pendingSignOut;
      await tester.tap(find.byKey(const Key('account_deletion_finish')));
      await tester.pump();

      expect(
        tester.widget<BackButton>(find.byType(BackButton)).onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(DeleteAccountPage), findsOneWidget);

      pendingSignOut.complete(
        const AuthOperationFailed(
          AuthFailure(AuthFailureKind.connectionUnavailable),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<BackButton>(find.byType(BackButton)).onPressed,
        isNotNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(DeleteAccountPage), findsNothing);
      expect(find.byType(PersonalDataPage), findsOneWidget);
      session.dispose();
      await auth.changes.close();
    },
  );
  testWidgets(
    'PersonalDataPage reacts to session changes and exposes semantic section headers',
    (tester) async {
      final auth = _AuthRepository();
      final session = AuthSessionController(auth);
      await session.start();
      final data = _DataRepository();
      await tester.pumpWidget(_app(session, auth, data));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label == 'Export your data',
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label == 'Delete your account',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('personal_data_export')), findsOneWidget);
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('personal_data_delete_account')),
            )
            .onPressed,
        isNotNull,
      );

      auth.changes.add(const AuthSession(AuthSessionStatus.unauthenticated));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('personal_data_export')), findsNothing);
      expect(
        find.text('Sign in to access your personal data.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('personal_data_delete_account')),
            )
            .onPressed,
        isNull,
      );

      auth.emitSession('owner-1');
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('personal_data_export')), findsOneWidget);
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('personal_data_delete_account')),
            )
            .onPressed,
        isNotNull,
      );

      session.dispose();
      await auth.changes.close();
    },
  );

  testWidgets(
    'export cancellation disables duplicate taps, announces live-region status, and recovers on cancel failure',
    (tester) async {
      final auth = _AuthRepository();
      final session = AuthSessionController(auth);
      await session.start();
      final pendingExport = Completer<PersonalDataExport>();
      final data = _DataRepository()..pendingExport = pendingExport;
      final cancellation = _ControllableCancellation()..failNextCancel = true;

      await tester.pumpWidget(
        PersonalDataRepositoryScope(
          repository: data,
          child: AuthRepositoryScope(
            repository: auth,
            sessionController: session,
            child: MaterialApp(
              home: PersonalDataPage(
                exportCancellationFactory: () => cancellation,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('personal_data_export')));
      await tester.pump();

      data.lastProgress?.call(1, 20);
      await tester.pump();
      expect(
        find.ancestor(
          of: find.byKey(const Key('personal_data_export_status')),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('Exporting category 1 of 20…'), findsOneWidget);

      // First cancel fails: state recovers and exposes live-region error.
      await tester.tap(find.byKey(const Key('personal_data_export_cancel')));
      await tester.pump();
      expect(cancellation.cancelCalls, 1);
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('personal_data_export_cancel')),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        find.byKey(const Key('personal_data_export_error')),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.byKey(const Key('personal_data_export_error')),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );

      // Retry cancel succeeds: button disables and prevents duplicate calls.
      cancellation.failNextCancel = false;
      await tester.tap(find.byKey(const Key('personal_data_export_cancel')));
      await tester.pump();
      expect(cancellation.cancelCalls, 2);
      expect(cancellation.isCancelled, isTrue);
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('personal_data_export_cancel')),
            )
            .onPressed,
        isNull,
      );
      expect(find.text('Canceling export…'), findsWidgets);

      // Late progress does not overwrite canceling feedback.
      data.lastProgress?.call(2, 20);
      await tester.pump();
      expect(find.text('Exporting category 2 of 20…'), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('personal_data_export_status')))
            .data,
        'Canceling export…',
      );

      await tester.tap(find.byKey(const Key('personal_data_export_cancel')));
      await tester.pump();
      expect(cancellation.cancelCalls, 2);

      pendingExport.completeError(const PersonalDataExportCancelled());
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('personal_data_export_status')))
            .data,
        'Export canceled; partial data was cleared.',
      );

      session.dispose();
      await auth.changes.close();
    },
  );

  testWidgets(
    'DeleteAccountPage shows friendly deletion status labels and semantic headings',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _AuthRepository();
      final session = AuthSessionController(auth);
      await session.start();
      final data = _DataRepository()
        ..nextResult = const AccountDeletionProgress(
          AccountDeletionState.databaseCleanupInProgress,
          operationId: 'op-db',
        );
      await tester.pumpWidget(_app(session, auth, data));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('personal_data_delete_account')));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label == 'Permanent account deletion',
        ),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField).at(0), 'current-password');
      await tester.enterText(find.byType(TextField).at(1), 'DELETE');
      await tester.pump();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('account_deletion_submit')),
      );
      await tester.tap(find.byKey(const Key('account_deletion_submit')));
      await tester.pumpAndSettle();

      expect(
        find.text('Deletion status: Removing account records.'),
        findsOneWidget,
      );
      expect(find.textContaining('databaseCleanupInProgress'), findsNothing);

      data.nextStatusResult = const AccountDeletionProgress(
        AccountDeletionState.completed,
        operationId: 'op-db',
      );
      await tester.tap(find.text('Check deletion status'));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label == 'Account deletion completed',
        ),
        findsOneWidget,
      );

      session.dispose();
      await auth.changes.close();
    },
  );

  testWidgets(
    'PersonalDataPage constrains width on desktop and uses shared sections and actions without duplicate headings',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _AuthRepository();
      final session = AuthSessionController(auth);
      await session.start();
      final data = _DataRepository();
      await tester.pumpWidget(_app(session, auth, data));
      await tester.pumpAndSettle();

      expect(find.byType(SectionHeader), findsNWidgets(3));
      expect(find.text('Export your data'), findsOneWidget);
      expect(find.text('Restore from backup'), findsOneWidget);
      expect(find.text('Delete your account'), findsOneWidget);
      expect(find.byType(AppActionButton), findsNWidgets(3));
      expect(
        tester.getSize(find.byType(AppCard).first).width,
        lessThanOrEqualTo(AppSizes.pageContentReading),
      );

      session.dispose();
      await auth.changes.close();
    },
  );

  testWidgets(
    'DeleteAccountPage constrains width, validates confirmation mismatch inline, and scrolls completion at short height and large text scale',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _AuthRepository()
        ..nextSignOutResult = const AuthOperationFailed(
          AuthFailure(AuthFailureKind.connectionUnavailable),
        );
      final session = AuthSessionController(auth);
      await session.start();
      final data = _DataRepository()
        ..nextResult = const AccountDeletionProgress(
          AccountDeletionState.completed,
          operationId: 'op-scroll',
        );

      await tester.pumpWidget(
        PersonalDataRepositoryScope(
          repository: data,
          child: AuthRepositoryScope(
            repository: auth,
            sessionController: session,
            child: MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.8)),
                child: child!,
              ),
              home: const DeleteAccountPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getSize(find.byType(AppCard)).width,
        lessThanOrEqualTo(AppSizes.pageContentCompact),
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('account_deletion_password')),
            )
            .textInputAction,
        TextInputAction.next,
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('account_deletion_confirmation')),
            )
            .textInputAction,
        TextInputAction.done,
      );

      await tester.enterText(
        find.byKey(const Key('account_deletion_password')),
        'current-password',
      );
      await tester.enterText(
        find.byKey(const Key('account_deletion_confirmation')),
        'delete',
      );
      await tester.pump();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('account_deletion_confirmation')),
            )
            .decoration
            ?.errorText,
        'Type DELETE in capital letters to confirm.',
      );

      await tester.enterText(
        find.byKey(const Key('account_deletion_confirmation')),
        'DELETE',
      );
      await tester.pump();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('account_deletion_confirmation')),
            )
            .decoration
            ?.errorText,
        isNull,
      );

      tester.view.physicalSize = const Size(360, 480);
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('account_deletion_submit')),
      );
      await tester.tap(find.byKey(const Key('account_deletion_submit')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('account_deletion_complete_scroll')),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byType(AppCard)).width,
        lessThanOrEqualTo(AppSizes.pageContentCompact),
      );
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(
        find.byKey(const Key('account_deletion_finish')),
      );
      await tester.tap(find.byKey(const Key('account_deletion_finish')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('account_deletion_message')), findsOneWidget);
      expect(tester.takeException(), isNull);

      session.dispose();
      await auth.changes.close();
    },
  );

  testWidgets(
    'export handles unmodifiable archiveBytes and recovers cleanly when export throws an Error',
    (tester) async {
      final files = <String, List<int>>{};
      final writtenArchives = <List<int>>[];
      final auth = _AuthRepository();
      final session = AuthSessionController(auth);
      await session.start();
      final data = _DataRepository();
      final sharer = PersonalDataArchiveSharer(
        temporaryDirectory: Directory('fittrack_export_page_test'),
        writeFile: (file, bytes) async {
          writtenArchives.add(List<int>.of(bytes));
          files[file.path] = List<int>.of(bytes);
        },
        fileExists: (file) async => files.containsKey(file.path),
        deleteFile: (file) async {
          files.remove(file.path);
        },
        share: (file) async {
          expect(files.containsKey(file.path), isTrue);
          return ShareResultStatus.success;
        },
      );

      await tester.pumpWidget(
        PersonalDataRepositoryScope(
          repository: data,
          child: AuthRepositoryScope(
            repository: auth,
            sessionController: session,
            child: MaterialApp(home: PersonalDataPage(archiveSharer: sharer)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('personal_data_export')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(writtenArchives, [
        const [80, 75, 3, 4],
      ]);
      expect(files, isEmpty);
      expect(find.byKey(const Key('personal_data_export_error')), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('personal_data_export_status')))
            .data,
        'The share sheet closed. Check the destination you selected.',
      );

      data.exportError = StateError('private export failure');
      await tester.tap(find.byKey(const Key('personal_data_export')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('personal_data_export_error')))
            .data,
        'We could not prepare your export. Please retry.',
      );
      final button = tester.widget<AppActionButton>(
        find.byKey(const Key('personal_data_export')),
      );
      expect(button.onPressed, isNotNull);
      expect(button.isLoading, isFalse);

      session.dispose();
      await auth.changes.close();
    },
  );

  testWidgets(
    'DeleteAccountPage recovers busy state when signOut or status check throws and across identity change',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _AuthRepository();
      final session = AuthSessionController(auth);
      await session.start();
      final pendingStatus = Completer<AccountDeletionResult>();
      final data = _DataRepository()
        ..nextResult = const AccountDeletionFailure(
          'Temporary error.',
          retryable: true,
        )
        ..pendingStatus = pendingStatus;

      await tester.pumpWidget(_app(session, auth, data));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('personal_data_delete_account')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'current-password');
      await tester.enterText(find.byType(TextField).at(1), 'DELETE');
      await tester.pump();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('account_deletion_submit')),
      );
      await tester.tap(find.byKey(const Key('account_deletion_submit')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('account_deletion_check_status')));
      await tester.pump();
      auth.emitSession('other-owner');
      pendingStatus.completeError(StateError('status backend failed'));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('account_deletion_check_status')),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester.widget<BackButton>(find.byType(BackButton)).onPressed,
        isNotNull,
      );

      data.nextResult = const AccountDeletionProgress(
        AccountDeletionState.completed,
        operationId: 'op-finish-error',
      );
      await tester.enterText(find.byType(TextField).at(0), 'current-password');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('account_deletion_submit')));
      await tester.pumpAndSettle();

      auth.signOutError = StateError('storage locked');
      await tester.tap(find.byKey(const Key('account_deletion_finish')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('account_deletion_message')), findsOneWidget);
      final retryButton = tester.widget<AppActionButton>(
        find.byKey(const Key('account_deletion_finish')),
      );
      expect(retryButton.onPressed, isNotNull);
      expect(retryButton.isLoading, isFalse);
      expect(
        tester.widget<BackButton>(find.byType(BackButton)).onPressed,
        isNotNull,
      );

      auth.signOutError = null;
      await tester.tap(find.byKey(const Key('account_deletion_finish')));
      await tester.pumpAndSettle();
      expect(find.byType(DeleteAccountPage), findsNothing);
      expect(find.byType(PersonalDataPage), findsOneWidget);

      session.dispose();
      await auth.changes.close();
    },
  );

  testWidgets(
    'format selector reveals CSV/PDF category and date-range controls and blocks empty selection',
    (tester) async {
      final auth = _AuthRepository();
      final session = AuthSessionController(auth);
      await session.start();
      final data = _DataRepository();
      final sharer = PersonalDataArchiveSharer(
        shareWithMetadata: (
          file, {
          required filename,
          required mimeType,
          required title,
        }) async => ShareResultStatus.success,
      );

      await tester.pumpWidget(
        PersonalDataRepositoryScope(
          repository: data,
          child: AuthRepositoryScope(
            repository: auth,
            sessionController: session,
            child: MaterialApp(home: PersonalDataPage(archiveSharer: sharer)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('personal_data_export_format_csv')));
      await tester.pumpAndSettle();
      expect(find.text('Categories'), findsOneWidget);
      expect(find.text('Date range'), findsOneWidget);
      expect(find.text('Prepare and share CSV export'), findsOneWidget);

      await tester.tap(find.byKey(const Key('personal_data_export_format_pdf')));
      await tester.pumpAndSettle();
      expect(find.text('Prepare and share PDF report'), findsOneWidget);

      // Deselect all categories and verify inline validation.
      for (final category in PersonalDataReportCategory.values) {
        await tester.ensureVisible(
          find.byKey(Key('personal_data_export_category_${category.fileSlug}')),
        );
        await tester.tap(
          find.byKey(Key('personal_data_export_category_${category.fileSlug}')),
        );
      }
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('personal_data_export')));
      await tester.tap(find.byKey(const Key('personal_data_export')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('personal_data_export_error')),
        findsOneWidget,
      );

      session.dispose();
      await auth.changes.close();
    },
  );

  testWidgets(
    'restore card previews valid backup, blocks mismatched account, and reports restore outcome',
    (tester) async {
      List<int> buildBackup(String email) {
        final archive = Archive();
        final manifest = utf8.encode(
          jsonEncode({
            'format': 'fittrack-personal-data-zip-v1',
            'generated_at': '2026-12-20T12:00:00Z',
            'complete': true,
            'account': {'email': email},
            'categories': [
              {'category': 'auth_identity', 'status': 'exported', 'record_count': 1},
              {'category': 'weight_records', 'status': 'exported', 'record_count': 1},
            ],
          }),
        );
        final weights = utf8.encode(
          jsonEncode([
            {
              'id': '123e4567-e89b-42d3-a456-426614174099',
              'owner_user_id': 'owner-1',
              'weight_kg': 75.0,
              'measured_on': '2026-12-19',
            },
          ]),
        );
        archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
        archive.addFile(ArchiveFile('weight_records.json', weights.length, weights));
        return ZipEncoder().encode(archive)!;
      }

      final auth = _AuthRepository();
      final session = AuthSessionController(auth);
      await session.start();
      final data = _DataRepository()..accountEmail = 'owner@example.invalid';
      var nextBackup = buildBackup('other@example.invalid');

      await tester.pumpWidget(
        PersonalDataRepositoryScope(
          repository: data,
          child: AuthRepositoryScope(
            repository: auth,
            sessionController: session,
            child: MaterialApp(
              home: PersonalDataPage(backupFilePicker: () async => nextBackup),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('personal_data_restore_select')),
      );
      await tester.tap(find.byKey(const Key('personal_data_restore_select')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('personal_data_restore_summary')),
        findsOneWidget,
      );
      final blockedButton = tester.widget<AppActionButton>(
        find.byKey(const Key('personal_data_restore_confirm')),
      );
      expect(blockedButton.onPressed, isNull);

      await tester.tap(find.byKey(const Key('personal_data_restore_clear')));
      await tester.pumpAndSettle();

      nextBackup = buildBackup('owner@example.invalid');
      await tester.tap(find.byKey(const Key('personal_data_restore_select')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('personal_data_restore_confirm')),
      );
      await tester.tap(find.byKey(const Key('personal_data_restore_confirm')));
      await tester.pumpAndSettle();

      expect(data.restoreCalls, 1);
      expect(
        find.byKey(const Key('personal_data_restore_status')),
        findsOneWidget,
      );
      expect(find.textContaining('1 inserted'), findsOneWidget);

      session.dispose();
      await auth.changes.close();
    },
  );
}

Widget _app(
  AuthSessionController controller,
  _AuthRepository auth,
  _DataRepository data,
) => PersonalDataRepositoryScope(
  repository: data,
  child: AuthRepositoryScope(
    repository: auth,
    sessionController: controller,
    child: const MaterialApp(home: PersonalDataPage()),
  ),
);

class _AuthRepository implements AuthRepository {
  final changes = StreamController<AuthSession>.broadcast();
  int signOutCalls = 0;
  Completer<AuthOperationResult>? pendingSignOut;
  Object? signOutError;
  AuthOperationResult nextSignOutResult = const AuthOperationSuccess(
    session: AuthSession(AuthSessionStatus.unauthenticated),
  );
  void emitSession(String userId) =>
      changes.add(AuthSession(AuthSessionStatus.authenticated, userId: userId));
  @override
  Stream<AuthSession> get authStateChanges => changes.stream;
  @override
  Future<AuthSession> restoreSession() async =>
      const AuthSession(AuthSessionStatus.authenticated, userId: 'owner-1');
  @override
  Future<AuthOperationResult> signOut() async {
    signOutCalls++;
    final error = signOutError;
    if (error != null) throw error;
    final pending = pendingSignOut;
    pendingSignOut = null;
    if (pending != null) return pending.future;
    return nextSignOutResult;
  }

  @override
  Future<AuthOperationResult> signInWithPassword(
    String email,
    String password,
  ) async => const AuthOperationSuccess();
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
      const AuthAccountLoaded(
        AuthAccountProfile(email: 'x@example.invalid', fullName: null),
      );
  @override
  Future<AuthOperationResult> updateDisplayName(String fullName) async =>
      const AuthOperationSuccess();
  @override
  Future<RegistrationResult> register(RegistrationRequest request) async =>
      const RegistrationSuccess(RegistrationStatus.emailConfirmationRequired);
}

class _DataRepository implements PersonalDataRepository {
  @override
  String? currentUserId = 'owner-1';
  @override
  int identityRevision = 0;
  @override
  String? accountEmail = 'owner@example.invalid';
  int deleteCalls = 0;
  int csvCalls = 0;
  int pdfCalls = 0;
  int restoreCalls = 0;
  String? lastOperationId;
  final operationIds = <String>[];
  Completer<AccountDeletionResult>? pending;
  Completer<AccountDeletionResult>? pendingStatus;
  AccountDeletionResult nextResult = const AccountDeletionFailure(
    'Unavailable.',
    retryable: true,
  );
  Completer<PersonalDataExport>? pendingExport;
  Object? exportError;
  Object? restoreError;
  void Function(int completedCategories, int totalCategories)? lastProgress;
  @override
  Future<PersonalDataExport> exportPersonalData(
    String expectedUserId, {
    PersonalDataExportCancellation? cancellation,
    void Function(int completedCategories, int totalCategories)? onProgress,
  }) async {
    lastProgress = onProgress;
    if (exportError != null) throw exportError!;
    final pending = pendingExport;
    pendingExport = null;
    if (pending != null) return pending.future;
    return const PersonalDataExport(
      [80, 75, 3, 4],
      isComplete: true,
      unavailableCategories: [],
    );
  }

  @override
  Future<PersonalDataFormattedExport> exportPersonalDataCsv(
    String expectedUserId, {
    required Set<PersonalDataReportCategory> categories,
    PersonalDataDateRange? dateRange,
    PersonalDataExportCancellation? cancellation,
    void Function(int completed, int total)? onProgress,
  }) async {
    csvCalls++;
    if (exportError != null) throw exportError!;
    return const PersonalDataFormattedExport(
      bytes: [65, 66],
      filename: 'fittrack-export.csv',
      mimeType: 'text/csv',
      title: 'FitTrack CSV export',
      isComplete: true,
      unavailableCategories: [],
    );
  }

  @override
  Future<PersonalDataFormattedExport> exportPersonalDataPdf(
    String expectedUserId, {
    required Set<PersonalDataReportCategory> categories,
    PersonalDataDateRange? dateRange,
    PersonalDataExportCancellation? cancellation,
    void Function(int completed, int total)? onProgress,
  }) async {
    pdfCalls++;
    if (exportError != null) throw exportError!;
    return const PersonalDataFormattedExport(
      bytes: [37, 80, 68, 70],
      filename: 'fittrack-report.pdf',
      mimeType: 'application/pdf',
      title: 'FitTrack report PDF',
      isComplete: true,
      unavailableCategories: [],
    );
  }

  @override
  Future<PersonalDataRestoreResult> restorePersonalData(
    String expectedUserId,
    PersonalDataBackupValidationResult validation, {
    PersonalDataExportCancellation? cancellation,
    void Function(String stage)? onStage,
    void Function()? onCommitStarted,
  }) async {
    restoreCalls++;
    onCommitStarted?.call();
    if (restoreError != null) throw restoreError!;
    return const PersonalDataRestoreResult(
      categories: [
        PersonalDataRestoreCategoryResult(
          category: 'weight_records',
          inserted: 1,
          skipped: 0,
        ),
      ],
      photosUploaded: 0,
      warnings: [],
    );
  }

  @override
  Future<AccountDeletionResult> requestAccountDeletion({
    required String expectedUserId,
    required String currentPassword,
    required String operationId,
  }) {
    deleteCalls++;
    lastOperationId = operationId;
    operationIds.add(operationId);
    final operation = pending;
    pending = null;
    if (operation != null) return operation.future;
    if (nextResult case AccountDeletionProgress(:final state)) {
      return Future.value(
        AccountDeletionProgress(state, operationId: operationId),
      );
    }
    return Future.value(nextResult);
  }

  AccountDeletionResult? nextStatusResult;

  @override
  Future<AccountDeletionResult> getAccountDeletionStatus(
    String operationId,
  ) async {
    final pending = pendingStatus;
    pendingStatus = null;
    if (pending != null) return pending.future;
    return nextStatusResult ?? nextResult;
  }
}

class _ControllableCancellation extends PersonalDataExportCancellation {
  int cancelCalls = 0;
  bool failNextCancel = false;

  @override
  void cancel() {
    cancelCalls++;
    if (failNextCancel) {
      throw Exception('cancel failed');
    }
    super.cancel();
  }
}
