import 'package:fittrack/features/steps/data/method_channel_step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';

DisplayProjectionSeedPayload _validCounterPayload({
  String ownerUserId = _ownerA,
  int sessionEpoch = 4,
  String activeLocalDate = '2026-12-29',
  int baseAccumulatedSteps = 5420,
  StepSensorKind sensorMode = StepSensorKind.stepCounter,
  double? baseCounterValue = 10000.0,
  int? baseElapsedRealtimeMs = 120000,
  double? heightCm = 175.0,
  double? weightKg = 70.25,
  String measurementUnit = 'metric',
}) => DisplayProjectionSeedPayload(
  ownerUserId: ownerUserId,
  sessionEpoch: sessionEpoch,
  activeLocalDate: activeLocalDate,
  baseAccumulatedSteps: baseAccumulatedSteps,
  sensorMode: sensorMode,
  baseCounterValue: baseCounterValue,
  baseElapsedRealtimeMs: baseElapsedRealtimeMs,
  heightCm: heightCm,
  weightKg: weightKg,
  measurementUnit: measurementUnit,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel(
    MethodChannelStepSensorSource.methodChannelName,
  );

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
  });

  group('MethodChannelStepSensorSource.seedDisplayProjection', () {
    test('encodes STEP_COUNTER payload with paired counter/elapsed baseline and normalizes owner/unit', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            calls.add(call);
            return <String, Object?>{
              'seeded': true,
              'status': 'accepted',
              'sessionEpoch': 4,
            };
          });

      final source = MethodChannelStepSensorSource(isAndroidOverride: true);
      final result = await source.seedDisplayProjection(
        _validCounterPayload(
          ownerUserId: '  ${_ownerA.toUpperCase()}  ',
          measurementUnit: '  IMPERIAL ',
        ),
      );

      expect(result.seeded, isTrue);
      expect(result.status, DisplayProjectionSeedStatus.accepted);
      expect(result.sessionEpoch, 4);
      expect(calls, hasLength(1));
      expect(
        calls.single.method,
        MethodChannelStepSensorSource.methodSeedDisplayProjection,
      );
      expect(calls.single.arguments, <String, Object?>{
        'ownerUserId': _ownerA,
        'sessionEpoch': 4,
        'activeLocalDate': '2026-12-29',
        'baseAccumulatedSteps': 5420,
        'sensorMode': 'step_counter',
        'baseCounterValue': 10000.0,
        'baseElapsedRealtimeMs': 120000,
        'heightCm': 175.0,
        'weightKg': 70.25,
        'measurementUnit': 'imperial',
      });
    });

    test('forces counter/elapsed baseline to null in STEP_DETECTOR mode and preserves null optional metrics', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            calls.add(call);
            return <String, Object?>{
              'seeded': true,
              'status': 'accepted',
              'sessionEpoch': 2,
            };
          });

      final source = MethodChannelStepSensorSource(isAndroidOverride: true);
      final result = await source.seedDisplayProjection(
        _validCounterPayload(
          sessionEpoch: 2,
          sensorMode: StepSensorKind.stepDetector,
          baseCounterValue: 9999.0,
          baseElapsedRealtimeMs: 55555,
          heightCm: null,
          weightKg: null,
          measurementUnit: 'metric',
        ),
      );

      expect(result.seeded, isTrue);
      expect(result.status, DisplayProjectionSeedStatus.accepted);
      final args = calls.single.arguments as Map<Object?, Object?>;
      expect(args['sensorMode'], 'step_detector');
      expect(args['baseCounterValue'], isNull);
      expect(args['baseElapsedRealtimeMs'], isNull);
      expect(args['heightCm'], isNull);
      expect(args['weightKg'], isNull);
      expect(args['measurementUnit'], 'metric');
    });

    test(
      'allows STEP_COUNTER with missing counter/elapsed baseline (both null)',
      () async {
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
              calls.add(call);
              return <String, Object?>{
                'seeded': true,
                'status': 'accepted',
                'sessionEpoch': 5,
              };
            });

        final source = MethodChannelStepSensorSource(isAndroidOverride: true);
        final result = await source.seedDisplayProjection(
          _validCounterPayload(
            sessionEpoch: 5,
            baseCounterValue: null,
            baseElapsedRealtimeMs: null,
          ),
        );

        expect(result.seeded, isTrue);
        final args = calls.single.arguments as Map<Object?, Object?>;
        expect(args['baseCounterValue'], isNull);
        expect(args['baseElapsedRealtimeMs'], isNull);
      },
    );

    test('rejects invalid payloads client-side without invoking the method channel', () async {
      var invocations = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            invocations++;
            return null;
          });

      final source = MethodChannelStepSensorSource(isAndroidOverride: true);

      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(ownerUserId: 'not-a-uuid'),
        )).status,
        DisplayProjectionSeedStatus.invalidOwner,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(sessionEpoch: 0),
        )).status,
        DisplayProjectionSeedStatus.staleSession,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(activeLocalDate: '2026-02-30'),
        )).status,
        DisplayProjectionSeedStatus.invalidDate,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(activeLocalDate: '1969-12-31'),
        )).status,
        DisplayProjectionSeedStatus.invalidDate,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(baseAccumulatedSteps: -1),
        )).status,
        DisplayProjectionSeedStatus.invalidStepBaseline,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(baseAccumulatedSteps: 1000001),
        )).status,
        DisplayProjectionSeedStatus.invalidStepBaseline,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(sensorMode: StepSensorKind.none),
        )).status,
        DisplayProjectionSeedStatus.invalidCounterBaseline,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(
            baseCounterValue: 500.0,
            baseElapsedRealtimeMs: null,
          ),
        )).status,
        DisplayProjectionSeedStatus.invalidCounterBaseline,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(
            baseCounterValue: null,
            baseElapsedRealtimeMs: 5000,
          ),
        )).status,
        DisplayProjectionSeedStatus.invalidCounterBaseline,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(
            baseCounterValue: 500.5,
            baseElapsedRealtimeMs: 5000,
          ),
        )).status,
        DisplayProjectionSeedStatus.invalidCounterBaseline,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(
            baseCounterValue: -1.0,
            baseElapsedRealtimeMs: 5000,
          ),
        )).status,
        DisplayProjectionSeedStatus.invalidCounterBaseline,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(
            baseCounterValue: 500.0,
            baseElapsedRealtimeMs: -1,
          ),
        )).status,
        DisplayProjectionSeedStatus.invalidCounterBaseline,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(heightCm: 29.9),
        )).status,
        DisplayProjectionSeedStatus.invalidMeasurement,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(heightCm: 300.1),
        )).status,
        DisplayProjectionSeedStatus.invalidMeasurement,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(weightKg: 0.0),
        )).status,
        DisplayProjectionSeedStatus.invalidMeasurement,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(weightKg: 1000.01),
        )).status,
        DisplayProjectionSeedStatus.invalidMeasurement,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(weightKg: 70.123),
        )).status,
        DisplayProjectionSeedStatus.invalidMeasurement,
      );
      expect(
        (await source.seedDisplayProjection(
          _validCounterPayload(measurementUnit: 'yards'),
        )).status,
        DisplayProjectionSeedStatus.invalidMeasurement,
      );

      expect(invocations, 0);
    });

    test('handles non-Android unsupported, MissingPluginException, PlatformException, and stale_session epoch', () async {
      final nonAndroid = MethodChannelStepSensorSource(
        isAndroidOverride: false,
      );
      expect(
        (await nonAndroid.seedDisplayProjection(_validCounterPayload())).status,
        DisplayProjectionSeedStatus.unsupported,
      );

      final android = MethodChannelStepSensorSource(isAndroidOverride: true);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            throw MissingPluginException('missing');
          });
      expect(
        (await android.seedDisplayProjection(_validCounterPayload())).status,
        DisplayProjectionSeedStatus.unsupported,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            throw PlatformException(code: 'ERR', message: 'boom');
          });
      final errResult = await android.seedDisplayProjection(
        _validCounterPayload(),
      );
      expect(errResult.seeded, isFalse);
      expect(errResult.status, DisplayProjectionSeedStatus.error);
      expect(errResult.message, 'boom');

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            return <String, Object?>{
              'seeded': false,
              'status': 'stale_session',
              'sessionEpoch': 9,
              'message': 'Epoch advanced',
            };
          });
      final staleResult = await android.seedDisplayProjection(
        _validCounterPayload(sessionEpoch: 4),
      );
      expect(staleResult.seeded, isFalse);
      expect(staleResult.status, DisplayProjectionSeedStatus.staleSession);
      expect(staleResult.sessionEpoch, 9);
    });

    test('parses sessionEpoch strictly on BackgroundTrackingStartResult and BackgroundTrackingState', () {
      final startWithEpoch = BackgroundTrackingStartResult.fromChannelMap(
        <String, Object?>{
          'started': true,
          'status': 'started',
          'servicePhase': 'ready',
          'isReady': true,
          'sensorOwnership': 'background_service',
          'activeSensorType': 'step_counter',
          'permissionStatus': 'granted',
          'sessionEpoch': 6,
        },
      );
      expect(startWithEpoch.sessionEpoch, 6);

      final startZeroEpoch = BackgroundTrackingStartResult.fromChannelMap(
        <String, Object?>{
          'started': true,
          'status': 'started',
          'servicePhase': 'ready',
          'isReady': true,
          'sensorOwnership': 'background_service',
          'activeSensorType': 'step_counter',
          'permissionStatus': 'granted',
          'sessionEpoch': 0,
        },
      );
      expect(startZeroEpoch.sessionEpoch, isNull);

      Map<String, Object?> baseState() => <String, Object?>{
        'isServiceRunning': true,
        'isTrackingEnabled': true,
        'isListening': true,
        'isReady': true,
        'servicePhase': 'ready',
        'activeOwnerUserId': _ownerA,
        'sensorOwnership': 'background_service',
        'activeSensorType': 'step_counter',
        'hasBufferedReadings': false,
        'bufferedReadingCount': 0,
        'lastBufferedSequence': 0,
        'lastAcknowledgedSequence': 0,
      };

      expect(
        BackgroundTrackingState.tryFromChannelMap(
          baseState()..['sessionEpoch'] = 8,
        )?.sessionEpoch,
        8,
      );
      expect(
        BackgroundTrackingState.tryFromChannelMap(baseState())?.sessionEpoch,
        isNull,
      );
      expect(
        BackgroundTrackingState.tryFromChannelMap(
          baseState()..['sessionEpoch'] = 0,
        )?.sessionEpoch,
        0,
      );
      expect(
        BackgroundTrackingState.tryFromChannelMap(
          baseState()..['sessionEpoch'] = -1,
        ),
        isNull,
      );
      expect(
        BackgroundTrackingState.tryFromChannelMap(
          baseState()..['sessionEpoch'] = '8',
        ),
        isNull,
      );
    });
  });
}
