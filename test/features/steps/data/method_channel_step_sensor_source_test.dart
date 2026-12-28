import 'package:fittrack/features/steps/data/method_channel_step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel(
    MethodChannelStepSensorSource.methodChannelName,
  );
  const eventChannel = EventChannel(
    MethodChannelStepSensorSource.eventChannelName,
  );

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(eventChannel, null);
  });

  group('MethodChannelStepSensorSource — MethodChannel contract', () {
    test(
      'invokes expected method names and decodes capabilities and start result',
      () async {
        final recordedCalls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
              recordedCalls.add(call.method);
              return switch (call.method) {
                'getCapabilities' => <String, Object>{
                  'isSupported': true,
                  'hasStepCounter': true,
                  'hasStepDetector': true,
                  'preferredSensorType': 'step_counter',
                },
                'checkPermission' => <String, Object>{'status': 'granted'},
                'requestPermission' => <String, Object>{
                  'status': 'not_required',
                },
                'openAppSettings' => true,
                'startListening' => <String, Object>{
                  'started': true,
                  'status': 'listening',
                  'sensorType': 'step_counter',
                  'permissionStatus': 'granted',
                },
                'stopListening' => true,
                _ => null,
              };
            });

        final source = MethodChannelStepSensorSource(isAndroidOverride: true);

        final capabilities = await source.getCapabilities();
        expect(capabilities.isSupported, isTrue);
        expect(capabilities.availability, StepSensorAvailability.supported);
        expect(capabilities.hasStepCounter, isTrue);
        expect(capabilities.hasStepDetector, isTrue);
        expect(capabilities.preferredSensor, StepSensorKind.stepCounter);

        expect(await source.checkPermission(), StepPermissionState.granted);
        expect(
          await source.requestPermission(),
          StepPermissionState.notRequired,
        );
        expect(await source.openAppSettings(), isTrue);

        final start = await source.startListening();
        expect(start.started, isTrue);
        expect(start.status, StepTrackingStatus.listening);
        expect(start.activeSensor, StepSensorKind.stepCounter);
        expect(start.permissionState, StepPermissionState.granted);

        await source.stopListening();

        expect(recordedCalls, <String>[
          'getCapabilities',
          'checkPermission',
          'requestPermission',
          'openAppSettings',
          'startListening',
          'stopListening',
        ]);
      },
    );

    test(
      'maps permission states accurately including permanent denial',
      () async {
        final responses = <String>[
          'granted',
          'denied',
          'permanently_denied',
          'not_required',
          'unrecognized_value',
        ];
        var index = 0;

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
              return <String, Object>{'status': responses[index++]};
            });

        final source = MethodChannelStepSensorSource(isAndroidOverride: true);

        expect(await source.checkPermission(), StepPermissionState.granted);
        expect(await source.checkPermission(), StepPermissionState.denied);
        expect(
          await source.checkPermission(),
          StepPermissionState.permanentlyDenied,
        );
        expect(await source.checkPermission(), StepPermissionState.notRequired);
        expect(await source.checkPermission(), StepPermissionState.unknown);
      },
    );

    test(
      'decodes detector fallback and unsupported hardware responses',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
              if (call.method == 'getCapabilities') {
                return <String, Object>{
                  'isSupported': true,
                  'hasStepCounter': false,
                  'hasStepDetector': true,
                  'preferredSensorType': 'step_detector',
                };
              }
              if (call.method == 'startListening') {
                return <String, Object>{
                  'started': false,
                  'status': 'permission_permanently_denied',
                  'sensorType': 'step_detector',
                  'permissionStatus': 'permanently_denied',
                };
              }
              return null;
            });

        final source = MethodChannelStepSensorSource(isAndroidOverride: true);
        final caps = await source.getCapabilities();
        expect(caps.isSupported, isTrue);
        expect(caps.hasStepCounter, isFalse);
        expect(caps.hasStepDetector, isTrue);
        expect(caps.preferredSensor, StepSensorKind.stepDetector);

        final start = await source.startListening();
        expect(start.started, isFalse);
        expect(start.status, StepTrackingStatus.permissionPermanentlyDenied);
        expect(start.permissionState, StepPermissionState.permanentlyDenied);
      },
    );
  });

  group('MethodChannelStepSensorSource — EventChannel decoding', () {
    test(
      'decodes valid sensor events and skips malformed payloads safely',
      () async {
        MockStreamHandlerEventSink? activeSink;
        var cancelled = false;

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(
              eventChannel,
              MockStreamHandler.inline(
                onListen:
                    (Object? arguments, MockStreamHandlerEventSink events) {
                      activeSink = events;
                    },
                onCancel: (Object? arguments) {
                  cancelled = true;
                  activeSink = null;
                },
              ),
            );

        final source = MethodChannelStepSensorSource(isAndroidOverride: true);
        final received = <StepSensorReading>[];
        final sub = source.readings.listen(received.add);

        final timestampMs = DateTime(
          2026,
          12,
          28,
          10,
          30,
        ).millisecondsSinceEpoch;
        final receivedAtMs = timestampMs + 25;

        // Valid counter event.
        activeSink!.success(<String, Object>{
          'sensorType': 'step_counter',
          'rawValue': 420.0,
          'timestampMs': timestampMs,
          'receivedAtMs': receivedAtMs,
          'elapsedRealtimeMs': 123456,
          'sensorEventTimestampNs': 123431000000,
        });

        // Malformed events should be silently skipped without breaking the stream.
        activeSink!.success('not-a-map');
        activeSink!.success(<String, Object>{
          'sensorType': 'unknown_sensor',
          'rawValue': 10.0,
          'timestampMs': timestampMs,
          'elapsedRealtimeMs': 123460,
        });
        activeSink!.success(<String, Object>{
          'sensorType': 'step_detector',
          'rawValue': 'bad-number',
          'timestampMs': timestampMs,
          'elapsedRealtimeMs': 123470,
        });

        // Valid detector event after malformed payloads.
        activeSink!.success(<String, Object>{
          'sensorType': 'step_detector',
          'rawValue': 1,
          'timestampMs': timestampMs + 1000,
          'elapsedRealtimeMs': 124456,
        });

        await Future<void>.delayed(Duration.zero);

        expect(received, hasLength(2));
        expect(received[0].sensorKind, StepSensorKind.stepCounter);
        expect(received[0].rawValue, 420.0);
        expect(received[0].elapsedRealtimeMs, 123456);
        expect(received[0].sensorEventTimestampNs, 123431000000);
        expect(received[0].timestamp.millisecondsSinceEpoch, timestampMs);
        expect(received[0].receivedAt?.millisecondsSinceEpoch, receivedAtMs);

        expect(received[1].sensorKind, StepSensorKind.stepDetector);
        expect(received[1].rawValue, 1.0);
        expect(received[1].elapsedRealtimeMs, 124456);

        await sub.cancel();
        expect(cancelled, isTrue);
      },
    );
  });

  group('MethodChannelStepSensorSource — Platform & MissingPluginException safety', () {
    test(
      'gracefully handles MissingPluginException without throwing',
      () async {
        // No mock handler registered -> DefaultBinaryMessenger throws MissingPluginException.
        final source = MethodChannelStepSensorSource(isAndroidOverride: true);

        final caps = await source.getCapabilities();
        expect(caps, const StepSensorCapabilities.unsupported());
        expect(await source.checkPermission(), StepPermissionState.unknown);
        expect(await source.requestPermission(), StepPermissionState.unknown);
        expect(await source.openAppSettings(), isFalse);

        final start = await source.startListening();
        expect(start, const StepSensorStartResult.unsupported());

        await expectLater(source.stopListening(), completes);

        final errors = <Object>[];
        final sub = source.readings.listen((_) {}, onError: errors.add);
        await Future<void>.delayed(Duration.zero);
        await sub.cancel();
        expect(errors, isEmpty);
      },
    );

    test(
      'reports unsupported on non-Android platforms without invoking channels',
      () async {
        var channelInvoked = false;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
              channelInvoked = true;
              return null;
            });

        final source = MethodChannelStepSensorSource(isAndroidOverride: false);

        expect(
          await source.getCapabilities(),
          const StepSensorCapabilities.unsupported(),
        );
        expect(await source.checkPermission(), StepPermissionState.unknown);
        expect(await source.requestPermission(), StepPermissionState.unknown);
        expect(await source.openAppSettings(), isFalse);
        expect(
          await source.startListening(),
          const StepSensorStartResult.unsupported(),
        );
        await source.stopListening();
        expect(await source.readings.isEmpty, isTrue);
        expect(channelInvoked, isFalse);
      },
    );
  });
}
