import 'package:fittrack/features/steps/data/method_channel_step_notification_service.dart';
import 'package:fittrack/features/steps/domain/step_notification_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel(
    MethodChannelStepNotificationService.methodChannelName,
  );

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
  });

  group('MethodChannelStepNotificationService — channel contract', () {
    test('uses dedicated channel name, exact method names, and expected payload map', () async {
      expect(
        MethodChannelStepNotificationService.methodChannelName,
        'com.example.fittrack/step_notification',
      );

      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            calls.add(call);
            return switch (call.method) {
              'checkPermission' => const <String, Object>{
                'status': 'granted',
                'notificationsEnabled': true,
                'runtimePermissionGranted': true,
                'canShowNotification': true,
              },
              'requestPermission' => const <String, Object>{
                'status': 'not_required',
                'notificationsEnabled': true,
                'runtimePermissionGranted': true,
                'canShowNotification': true,
              },
              'showOrUpdate' => const <String, Object>{
                'shown': true,
                'deduplicated': false,
                'notificationsEnabled': true,
                'permissionStatus': 'granted',
              },
              'cancel' => true,
              _ => null,
            };
          });

      final service = MethodChannelStepNotificationService(
        isAndroidOverride: true,
      );

      final checked = await service.checkPermission();
      expect(checked.state, StepNotificationPermissionState.granted);
      expect(checked.notificationsEnabled, isTrue);
      expect(checked.runtimePermissionGranted, isTrue);
      expect(checked.canShowNotification, isTrue);

      final requested = await service.requestPermission();
      expect(requested.state, StepNotificationPermissionState.notRequired);
      expect(requested.canShowNotification, isTrue);

      final payload = StepNotificationPayload(
        title: StepNotificationPayload.defaultTitle,
        body: '2,400 steps today',
        stepCount: 2400,
      );
      final updated = await service.showOrUpdate(payload);
      expect(updated.shown, isTrue);
      expect(updated.deduplicated, isFalse);
      expect(updated.notificationsEnabled, isTrue);
      expect(updated.permissionState, StepNotificationPermissionState.granted);

      expect(await service.cancel(), isTrue);

      expect(calls.map((call) => call.method).toList(), const <String>[
        'checkPermission',
        'requestPermission',
        'showOrUpdate',
        'cancel',
      ]);
      expect(calls[0].arguments, isNull);
      expect(calls[1].arguments, isNull);
      expect(calls[2].arguments, const <String, String>{
        'title': StepNotificationPayload.defaultTitle,
        'body': '2,400 steps today',
      });
      expect(calls[3].arguments, isNull);
    });

    test(
      'parses all permission states including unrecognized status safely',
      () async {
        final statuses = <String>[
          'granted',
          'not_required',
          'denied',
          'permanently_denied',
          'unexpected_status',
        ];
        var index = 0;

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
              final status = statuses[index++];
              final allowed = status == 'granted' || status == 'not_required';
              return <String, Object>{
                'status': status,
                'notificationsEnabled': true,
                'runtimePermissionGranted': allowed,
                'canShowNotification': allowed,
              };
            });

        final service = MethodChannelStepNotificationService(
          isAndroidOverride: true,
        );

        expect(
          (await service.checkPermission()).state,
          StepNotificationPermissionState.granted,
        );
        expect(
          (await service.checkPermission()).state,
          StepNotificationPermissionState.notRequired,
        );
        expect(
          (await service.checkPermission()).state,
          StepNotificationPermissionState.denied,
        );
        expect(
          (await service.checkPermission()).state,
          StepNotificationPermissionState.permanentlyDenied,
        );

        final unknown = await service.checkPermission();
        expect(unknown.state, StepNotificationPermissionState.unavailable);
        expect(unknown.canShowNotification, isFalse);
      },
    );

    test('parses deduplicated and blocked showOrUpdate responses', () async {
      var callCount = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            callCount++;
            if (callCount == 1) {
              return const <String, Object>{
                'shown': false,
                'deduplicated': true,
                'notificationsEnabled': true,
                'permissionStatus': 'granted',
              };
            }
            return const <String, Object>{
              'shown': false,
              'deduplicated': false,
              'notificationsEnabled': false,
              'permissionStatus': 'denied',
            };
          });

      final service = MethodChannelStepNotificationService(
        isAndroidOverride: true,
      );
      final payload = StepNotificationPayload(
        title: StepNotificationPayload.defaultTitle,
        body: StepNotificationPayload.fallbackBody,
      );

      final deduped = await service.showOrUpdate(payload);
      expect(deduped.shown, isFalse);
      expect(deduped.deduplicated, isTrue);
      expect(deduped.notificationsEnabled, isTrue);
      expect(deduped.permissionState, StepNotificationPermissionState.granted);

      final blocked = await service.showOrUpdate(payload);
      expect(blocked.shown, isFalse);
      expect(blocked.deduplicated, isFalse);
      expect(blocked.notificationsEnabled, isFalse);
      expect(blocked.permissionState, StepNotificationPermissionState.denied);
    });

    test(
      'cancel returns false for false, null, or non-bool responses',
      () async {
        final responses = <Object?>[false, null, 'true'];
        var index = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
              return responses[index++];
            });

        final service = MethodChannelStepNotificationService(
          isAndroidOverride: true,
        );

        expect(await service.cancel(), isFalse);
        expect(await service.cancel(), isFalse);
        expect(await service.cancel(), isFalse);
      },
    );
  });

  group('MethodChannelStepNotificationService — error and platform safety', () {
    test(
      'handles MissingPluginException gracefully without granting permission',
      () async {
        final service = MethodChannelStepNotificationService(
          isAndroidOverride: true,
        );
        final payload = StepNotificationPayload(
          title: StepNotificationPayload.defaultTitle,
          body: StepNotificationPayload.fallbackBody,
        );

        final checked = await service.checkPermission();
        expect(checked, const StepNotificationPermissionResult.unavailable());
        expect(checked.canShowNotification, isFalse);

        final requested = await service.requestPermission();
        expect(requested, const StepNotificationPermissionResult.unavailable());
        expect(requested.canShowNotification, isFalse);

        final updated = await service.showOrUpdate(payload);
        expect(updated, const StepNotificationUpdateResult.unavailable());
        expect(updated.shown, isFalse);

        expect(await service.cancel(), isFalse);
      },
    );

    test(
      'handles PlatformException safely and never reports permission granted',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
              throw PlatformException(
                code: 'notification_error',
                message: 'Sensitive detail must not grant access.',
              );
            });

        final service = MethodChannelStepNotificationService(
          isAndroidOverride: true,
        );
        final payload = StepNotificationPayload(
          title: StepNotificationPayload.defaultTitle,
          body: '500 steps today',
          stepCount: 500,
        );

        final checked = await service.checkPermission();
        expect(checked.state, StepNotificationPermissionState.unavailable);
        expect(checked.canShowNotification, isFalse);
        expect(checked.errorCode, 'notification_error');

        final requested = await service.requestPermission();
        expect(requested.state, StepNotificationPermissionState.unavailable);
        expect(requested.canShowNotification, isFalse);
        expect(requested.errorCode, 'notification_error');

        final updated = await service.showOrUpdate(payload);
        expect(updated.shown, isFalse);
        expect(
          updated.permissionState,
          StepNotificationPermissionState.unavailable,
        );
        expect(updated.errorCode, 'notification_error');

        expect(await service.cancel(), isFalse);
      },
    );

    test(
      'handles malformed maps, null values, and wrong field types safely',
      () async {
        final responses = <Object?>[
          'not-a-map',
          null,
          const <String, Object>{
            'status': 'granted',
            'notificationsEnabled': 'true',
            'runtimePermissionGranted': true,
            'canShowNotification': true,
          },
          const <String, Object>{
            'status': 'granted',
            'notificationsEnabled': false,
            'runtimePermissionGranted': true,
            'canShowNotification': true,
          },
          const <String, Object>{'shown': 'yes'},
          null,
        ];
        var index = 0;

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
              return responses[index++];
            });

        final service = MethodChannelStepNotificationService(
          isAndroidOverride: true,
        );
        final payload = StepNotificationPayload(
          title: StepNotificationPayload.defaultTitle,
          body: StepNotificationPayload.fallbackBody,
        );

        final nonMapPermission = await service.checkPermission();
        expect(
          nonMapPermission,
          const StepNotificationPermissionResult.unavailable(),
        );

        final nullPermission = await service.requestPermission();
        expect(
          nullPermission,
          const StepNotificationPermissionResult.unavailable(),
        );

        final wrongTypePermission = await service.checkPermission();
        expect(
          wrongTypePermission,
          const StepNotificationPermissionResult.unavailable(),
        );
        expect(wrongTypePermission.canShowNotification, isFalse);

        final contradictoryPermission = await service.checkPermission();
        expect(
          contradictoryPermission.state,
          StepNotificationPermissionState.denied,
        );
        expect(contradictoryPermission.canShowNotification, isFalse);

        final malformedUpdate = await service.showOrUpdate(payload);
        expect(
          malformedUpdate,
          const StepNotificationUpdateResult.unavailable(),
        );
        expect(malformedUpdate.shown, isFalse);

        final nullUpdate = await service.showOrUpdate(payload);
        expect(nullUpdate, const StepNotificationUpdateResult.unavailable());
        expect(nullUpdate.shown, isFalse);
      },
    );

    test('returns unavailable/false on non-Android platforms without invoking channel', () async {
      var invoked = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            invoked = true;
            return null;
          });

      final service = MethodChannelStepNotificationService(
        isAndroidOverride: false,
      );
      final payload = StepNotificationPayload(
        title: StepNotificationPayload.defaultTitle,
        body: StepNotificationPayload.fallbackBody,
      );

      expect(
        await service.checkPermission(),
        const StepNotificationPermissionResult.unavailable(),
      );
      expect(
        await service.requestPermission(),
        const StepNotificationPermissionResult.unavailable(),
      );
      expect(
        await service.showOrUpdate(payload),
        const StepNotificationUpdateResult.unavailable(),
      );
      expect(await service.cancel(), isFalse);
      expect(invoked, isFalse);
    });

    test(
      'serializes displaySnapshot when present and handles destination handoff',
      () async {
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
              calls.add(call);
              return switch (call.method) {
                'showOrUpdate' => const <String, Object>{
                  'shown': true,
                  'deduplicated': false,
                  'notificationsEnabled': true,
                  'permissionStatus': 'granted',
                },
                'consumePendingDestination' => 'daily_steps',
                _ => null,
              };
            });

        final service = MethodChannelStepNotificationService(
          isAndroidOverride: true,
        );
        final snapshot = StepNotificationDisplaySnapshot.create(
          stepCount: 5420,
          distanceText: '3.90 km',
          caloriesText: '140 kcal',
          measurementUnit: 'metric',
          dailyGoal: 10000,
        );
        final payload = StepNotificationPayload(
          title: StepNotificationPayload.defaultTitle,
          body: '5,420 steps · Est. 3.90 km · ~140 kcal',
          stepCount: 5420,
          displaySnapshot: snapshot,
        );
        await service.showOrUpdate(payload);
        expect(calls.single.method, 'showOrUpdate');
        final sentArgs = calls.single.arguments as Map<Object?, Object?>;
        expect(sentArgs['displaySnapshot'], snapshot.toChannelMap());

        expect(await service.consumePendingDestination(), 'daily_steps');

        String? receivedWarmDestination;
        service.setDestinationHandler((dest) {
          receivedWarmDestination = dest;
        });
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              MethodChannelStepNotificationService.methodChannelName,
              const StandardMethodCodec().encodeMethodCall(
                const MethodCall('onOpenDestination', 'daily_steps'),
              ),
              (_) {},
            );
        expect(receivedWarmDestination, 'daily_steps');
        service.setDestinationHandler(null);
      },
    );
  });
}
