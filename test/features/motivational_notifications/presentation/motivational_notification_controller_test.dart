import 'dart:async';

import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_repository.dart';
import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_settings.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../support/fake_motivational_notification_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerB = '123e4567-e89b-42d3-a456-426614174002';

void main() {
  group('MotivationalNotificationController', () {
    test(
      'binds auth session, switches owners safely, preserves dormant owner settings, and signs out',
      () async {
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final authController = AuthSessionController(authRepo);
        final repo = FakeMotivationalNotificationRepository();
        final controller = MotivationalNotificationController(repository: repo);
        addTearDown(() {
          controller.dispose();
          authController.dispose();
          authRepo.changes.close();
        });

        await authController.start();
        controller.bindAuthController(authController);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(controller.activeOwnerUserId, _ownerA);
        expect(controller.status, MotivationalNotificationControllerStatus.ready);

        final savedA = await controller.saveSettings(
          const MotivationalNotificationSettings(
            enabled: true,
            startMinuteOfDay: 8 * 60,
            endMinuteOfDay: 19 * 60,
            notificationsPerDay: 4,
            minSpacingMinutes: 90,
          ),
        );
        expect(
          savedA,
          isA<MotivationalNotificationSuccess<MotivationalNotificationState>>(),
        );
        expect(controller.settings.enabled, isTrue);
        expect(controller.settings.notificationsPerDay, 4);

        // Transient unavailable status must not clear active owner.
        authRepo.emitSession(AuthSessionStatus.unavailable, userId: _ownerA);
        await Future<void>.delayed(Duration.zero);
        expect(controller.activeOwnerUserId, _ownerA);
        expect(controller.settings.enabled, isTrue);

        // Switching to owner B isolates state without erasing owner A on disk.
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(controller.activeOwnerUserId, _ownerB);
        expect(controller.settings.enabled, isFalse);
        expect(repo.settingsByOwner[_ownerA]?.enabled, isTrue);

        // Sign out clears runtime state while preserving dormant settings.
        authRepo.emitSession(AuthSessionStatus.unauthenticated);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(controller.activeOwnerUserId, isNull);
        expect(controller.notificationState, isNull);
        expect(repo.settingsByOwner[_ownerA]?.enabled, isTrue);
      },
    );

    test('drops stale async results after owner switch', () async {
      final completerA =
          Completer<
            MotivationalNotificationResult<MotivationalNotificationState>
          >();
      final repo = FakeMotivationalNotificationRepository()
        ..onActivateOwner = (owner) {
          if (owner == _ownerA) return completerA.future;
          return Future<
            MotivationalNotificationResult<MotivationalNotificationState>
          >.value(
            MotivationalNotificationSuccess<MotivationalNotificationState>(
              MotivationalNotificationState(
                ok: true,
                isSchemaSupported: true,
                hasActiveOwner: true,
                activeOwnerUserId: _ownerB,
                settings: const MotivationalNotificationSettings(
                  enabled: true,
                  notificationsPerDay: 2,
                ),
              ),
            ),
          );
        };

      final controller = MotivationalNotificationController(repository: repo);
      addTearDown(controller.dispose);

      final futureA = controller.syncOwner(_ownerA);
      final futureB = controller.syncOwner(_ownerB);

      completerA.complete(
        const MotivationalNotificationSuccess<MotivationalNotificationState>(
          MotivationalNotificationState(
            ok: true,
            isSchemaSupported: true,
            hasActiveOwner: true,
            activeOwnerUserId: _ownerA,
            settings: MotivationalNotificationSettings(
              enabled: true,
              notificationsPerDay: 5,
            ),
          ),
        ),
      );

      await Future.wait(<Future<void>>[futureA, futureB]);
      expect(controller.activeOwnerUserId, _ownerB);
      expect(controller.settings.notificationsPerDay, 2);
    });

    test(
      'handles permission refresh, explicit request coalescing, resume, and destination gating',
      () async {
        final permCompleter =
            Completer<
              MotivationalNotificationResult<
                MotivationalNotificationPermissionSnapshot
              >
            >();
        final repo = FakeMotivationalNotificationRepository()
          ..pendingDestination = const MotivationalNotificationDestination(
            destination: MotivationalNotificationDestination.destinationMotivation,
          )
          ..onRequestPermission = () => permCompleter.future;

        final controller = MotivationalNotificationController(repository: repo);
        addTearDown(controller.dispose);

        await controller.startDestinationListening();
        await controller.startDestinationListening();
        expect(repo.setDestinationHandlerCalls, 1);
        expect(repo.consumePendingDestinationCalls, 1);
        expect(controller.pendingDestination?.isMotivation, isTrue);

        // Initial owner activation preserves the buffered cold-start destination.
        await controller.syncOwner(_ownerA);
        expect(controller.pendingDestination?.isMotivation, isTrue);

        // Wrong owner must not consume the destination.
        expect(
          controller.takePendingDestinationIfReady(
            expectedOwnerUserId: _ownerB,
          ),
          isNull,
        );
        expect(
          controller
              .takePendingDestinationIfReady(
                expectedOwnerUserId: _ownerA.toUpperCase(),
              )
              ?.isMotivation,
          isTrue,
        );
        expect(controller.pendingDestination, isNull);

        // Concurrent explicit permission requests coalesce into a single native call.
        final req1 = controller.requestPermission();
        final req2 = controller.requestPermission();
        expect(repo.requestPermissionCalls, 1);
        permCompleter.complete(
          const MotivationalNotificationSuccess<
            MotivationalNotificationPermissionSnapshot
          >(
            MotivationalNotificationPermissionSnapshot(
              status: MotivationalNotificationPermissionStatus.granted,
              notificationsEnabled: true,
              channelEnabled: true,
              channelState: MotivationalNotificationChannelState.enabled,
              runtimePermissionGranted: true,
              canShowNotification: true,
              hasRequestedPermission: true,
              notificationManagerAvailable: true,
            ),
          ),
        );
        await Future.wait(<Future<Object?>>[req1, req2]);
        expect(controller.permission.isGranted, isTrue);

        await controller.handleAppResumed();
        expect(repo.getStateCalls, 1);
      },
    );
  });
}
