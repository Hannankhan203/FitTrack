import 'dart:async';

import 'package:fittrack/app/presentation/app_shell.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/hydration/data/method_channel_hydration_reminder_service.dart';
import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_settings.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_controller.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_scope.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_settings_page.dart';
import 'package:fittrack/features/nutrition/data/method_channel_nutrition_reminder_service.dart';
import 'package:fittrack/features/steps/data/method_channel_step_notification_service.dart';
import 'package:fittrack/features/workout_reminders/data/method_channel_workout_reminder_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../support/fake_motivational_notification_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';

class _DelayedRestoreAuthRepository extends FakeAuthRepository {
  _DelayedRestoreAuthRepository(this.restoreCompleter);

  final Completer<AuthSession> restoreCompleter;

  @override
  Future<AuthSession> restoreSession() async {
    final session = await restoreCompleter.future;
    currentUserId = session.userId;
    return session;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channels = <MethodChannel>[
    MethodChannel(MethodChannelStepNotificationService.methodChannelName),
    MethodChannel(MethodChannelHydrationReminderService.methodChannelName),
    MethodChannel(MethodChannelNutritionReminderService.methodChannelName),
    MethodChannel(MethodChannelWorkoutReminderService.methodChannelName),
  ];

  tearDown(() {
    for (final channel in channels) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
  });

  group('MotivationalNotificationScope & AppShell routing', () {
    testWidgets('exposes controller, settings, permission, and state', (
      tester,
    ) async {
      final repo = FakeMotivationalNotificationRepository();
      final controller = MotivationalNotificationController(repository: repo);
      addTearDown(controller.dispose);
      await controller.syncOwner(_ownerA);

      MotivationalNotificationController? seenController;
      MotivationalNotificationSettings? seenSettings;
      MotivationalNotificationPermissionSnapshot? seenPermission;
      MotivationalNotificationState? seenState;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MotivationalNotificationScope(
            controller: controller,
            child: Builder(
              builder: (context) {
                seenController = MotivationalNotificationScope.of(context);
                seenSettings = MotivationalNotificationScope.settingsOf(
                  context,
                );
                seenPermission = MotivationalNotificationScope.permissionOf(
                  context,
                );
                seenState = MotivationalNotificationScope.stateOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(seenController, same(controller));
      expect(seenSettings, equals(controller.settings));
      expect(seenPermission, equals(controller.permission));
      expect(seenState, equals(controller.notificationState));
    });

    testWidgets(
      'AppShell defers motivation destination while auth initializes and opens MotivationalNotificationSettingsPage when authenticated',
      (tester) async {
        final restoreCompleter = Completer<AuthSession>();
        final authRepo = _DelayedRestoreAuthRepository(restoreCompleter);
        final authController = AuthSessionController(authRepo);
        final repo = FakeMotivationalNotificationRepository()
          ..pendingDestination = const MotivationalNotificationDestination(
            destination: MotivationalNotificationDestination.destinationMotivation,
          );
        final motivationalController = MotivationalNotificationController(
          repository: repo,
        );
        addTearDown(() {
          motivationalController.dispose();
          authController.dispose();
          authRepo.changes.close();
        });

        motivationalController.bindAuthController(authController);
        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: authRepo,
            sessionController: authController,
            child: MotivationalNotificationScope(
              controller: motivationalController,
              child: const MaterialApp(home: AppShell()),
            ),
          ),
        );
        await tester.pump();

        // Destination must remain pending while auth is initializing.
        expect(motivationalController.pendingDestination?.isMotivation, isTrue);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsNothing,
        );

        // Complete auth restore as owner A -> controller activates while
        // preserving the cold-start destination, and AppShell pushes the
        // dedicated MotivationalNotificationSettingsPage.
        final startFuture = authController.start();
        restoreCompleter.complete(
          const AuthSession(AuthSessionStatus.authenticated, userId: _ownerA),
        );
        await startFuture;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();

        expect(motivationalController.pendingDestination, isNull);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsOneWidget,
        );
      },
    );
  });
}
