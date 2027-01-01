import 'package:fittrack/features/motivational_notifications/data/method_channel_motivational_notification_service.dart';
import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_repository.dart';
import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';

Map<String, Object?> _sampleStateMap({bool enabled = true}) =>
    <String, Object?>{
      'ok': true,
      'isSchemaSupported': true,
      'hasActiveOwner': true,
      'activeOwnerUserId': _ownerA,
      'scheduleStatus': enabled ? 'scheduled' : 'cancelled',
      'hasPendingAlarm': enabled,
      'planReason': enabled ? 'slot_today' : 'notifications_disabled',
      'nextTriggerEpochMs': enabled ? 1700000000000 : null,
      'nextTriggerDateKey': enabled ? '2026-12-31' : null,
      'settings': <String, Object?>{
        'enabled': enabled,
        'startMinuteOfDay': 540,
        'endMinuteOfDay': 1200,
        'notificationsPerDay': 3,
        'minSpacingMinutes': 90,
        'effectiveMaxNotificationsPerDay': 8,
        'scheduleRevision': 2,
      },
      'runtimeState': <String, Object?>{
        'dailySlotsEpochMs': <int>[],
        'recentMessageIds': <String>[],
      },
      'permission': <String, Object?>{
        'status': 'granted',
        'notificationsEnabled': true,
        'channelEnabled': true,
        'channelState': 'enabled',
        'runtimePermissionGranted': true,
        'canShowNotification': true,
        'hasRequestedPermission': true,
        'notificationManagerAvailable': true,
        'errorCategory': null,
      },
      'errorCategory': null,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(
    MethodChannelMotivationalNotificationService.methodChannelName,
  );

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('MethodChannelMotivationalNotificationService', () {
    test('returns unsupportedPlatform cleanly on non-Android', () async {
      final service = MethodChannelMotivationalNotificationService(
        methodChannel: channel,
        isAndroidOverride: false,
      );
      expect(service.isSupported, isFalse);
      final result = await service.activateOwner(_ownerA);
      expect(
        result,
        isA<MotivationalNotificationFailure<MotivationalNotificationState>>()
            .having(
              (f) => f.kind,
              'kind',
              MotivationalNotificationFailureKind.unsupportedPlatform,
            ),
      );
      expect(await service.consumePendingDestination(), isNull);
    });

    test('invokes exact native method names and payloads', () async {
      final recorded = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            recorded.add(call);
            switch (call.method) {
              case 'activateOwner':
              case 'signOut':
              case 'getState':
              case 'saveSettings':
                return _sampleStateMap();
              case 'requestPermission':
                return const <String, Object?>{
                  'status': 'granted',
                  'notificationsEnabled': true,
                  'channelEnabled': true,
                  'channelState': 'enabled',
                  'runtimePermissionGranted': true,
                  'canShowNotification': true,
                  'hasRequestedPermission': true,
                  'notificationManagerAvailable': true,
                };
              case 'openNotificationSettings':
                return true;
              case 'consumePendingDestination':
                return const <String, Object?>{'destination': 'motivation'};
              default:
                return null;
            }
          });

      final service = MethodChannelMotivationalNotificationService(
        methodChannel: channel,
        isAndroidOverride: true,
      );

      final activate = await service.activateOwner(_ownerA.toUpperCase());
      expect(
        activate,
        isA<MotivationalNotificationSuccess<MotivationalNotificationState>>(),
      );
      expect(
        await service.getState(ownerUserId: _ownerA),
        isA<MotivationalNotificationSuccess<MotivationalNotificationState>>(),
      );
      expect(
        await service.saveSettings(
          ownerUserId: _ownerA,
          settings: const MotivationalNotificationSettings(
            enabled: true,
            startMinuteOfDay: 540,
            endMinuteOfDay: 1200,
            notificationsPerDay: 3,
            minSpacingMinutes: 90,
          ),
        ),
        isA<MotivationalNotificationSuccess<MotivationalNotificationState>>(),
      );
      expect(
        await service.requestPermission(),
        isA<
          MotivationalNotificationSuccess<
            MotivationalNotificationPermissionSnapshot
          >
        >(),
      );
      expect(
        await service.openNotificationSettings(),
        isA<MotivationalNotificationSuccess<bool>>(),
      );
      expect(
        (await service.consumePendingDestination())?.isMotivation,
        isTrue,
      );
      expect(
        await service.signOut(),
        isA<MotivationalNotificationSuccess<MotivationalNotificationState>>(),
      );

      expect(recorded.map((c) => c.method).toList(), <String>[
        'activateOwner',
        'getState',
        'saveSettings',
        'requestPermission',
        'openNotificationSettings',
        'consumePendingDestination',
        'signOut',
      ]);
      expect(recorded[0].arguments, <String, Object?>{'ownerUserId': _ownerA});
      expect(recorded[2].arguments, <String, Object?>{
        'ownerUserId': _ownerA,
        'enabled': true,
        'startMinuteOfDay': 540,
        'endMinuteOfDay': 1200,
        'notificationsPerDay': 3,
        'minSpacingMinutes': 90,
      });
    });

    test(
      'maps PlatformException error codes and MissingPluginException safely',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              throw PlatformException(
                code: 'invalid_settings',
                message: 'Invalid settings.',
                details: const <String, Object?>{
                  'ok': false,
                  'validationErrors': <String>['invalid_time_window'],
                },
              );
            });

        final service = MethodChannelMotivationalNotificationService(
          methodChannel: channel,
          isAndroidOverride: true,
        );

        final failure = await service.getState(ownerUserId: _ownerA);
        expect(
          failure,
          isA<MotivationalNotificationFailure<MotivationalNotificationState>>()
              .having(
                (f) => f.kind,
                'kind',
                MotivationalNotificationFailureKind.invalidSettings,
              )
              .having(
                (f) => f.validationErrors,
                'validationErrors',
                const <MotivationalSettingsValidationError>[
                  MotivationalSettingsValidationError.invalidTimeWindow,
                ],
              ),
        );

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        final missing = await service.signOut();
        expect(
          missing,
          isA<MotivationalNotificationFailure<MotivationalNotificationState>>()
              .having(
                (f) => f.kind,
                'kind',
                MotivationalNotificationFailureKind.unavailable,
              ),
        );
      },
    );

    test(
      'avoids duplicate destination subscriptions and ignores unrelated targets',
      () async {
        final service = MethodChannelMotivationalNotificationService(
          methodChannel: channel,
          isAndroidOverride: true,
        );
        final received = <MotivationalNotificationDestination>[];

        service.setDestinationHandler(received.add);
        service.setDestinationHandler(received.add);

        final codec = const StandardMethodCodec();
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              MethodChannelMotivationalNotificationService.methodChannelName,
              codec.encodeMethodCall(
                const MethodCall('onOpenDestination', <String, Object?>{
                  'destination': 'workouts',
                }),
              ),
              (_) {},
            );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              MethodChannelMotivationalNotificationService.methodChannelName,
              codec.encodeMethodCall(
                const MethodCall('onOpenDestination', <String, Object?>{
                  'destination': 'motivation',
                }),
              ),
              (_) {},
            );

        expect(received, const <MotivationalNotificationDestination>[
          MotivationalNotificationDestination(destination: 'motivation'),
        ]);

        service.setDestinationHandler(null);
      },
    );
  });
}
