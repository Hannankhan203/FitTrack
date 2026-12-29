import 'package:fittrack/features/steps/data/method_channel_step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel(
    MethodChannelStepSensorSource.methodChannelName,
  );

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
  });

  group('MethodChannelStepSensorSource — background contract', () {
    test('encodes start, state, drain, ack, clear, update, and stop calls', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            calls.add(call);
            return switch (call.method) {
              'startBackgroundTracking' => <String, Object?>{
                'started': true,
                'status': 'started',
                'servicePhase': 'dispatched',
                'isReady': false,
                'sensorOwnership': 'foreground_activity',
                'activeSensorType': 'step_counter',
                'permissionStatus': 'granted',
                'message': null,
              },
              'getBackgroundTrackingState' => <String, Object?>{
                'isServiceRunning': true,
                'isTrackingEnabled': true,
                'isListening': true,
                'isReady': true,
                'servicePhase': 'ready',
                'lastStartFailureStatus': null,
                'lastStartFailureMessage': null,
                'activeOwnerUserId': _ownerA,
                'sensorOwnership': 'background_service',
                'activeSensorType': 'step_counter',
                'hasBufferedReadings': true,
                'bufferedReadingCount': 1,
                'lastBufferedSequence': 3,
                'lastAcknowledgedSequence': 2,
              },
              'drainBufferedReadings' => <String, Object?>{
                'status': 'ok',
                'ownerUserId': _ownerA,
                'lastBufferedSequence': 3,
                'lastAcknowledgedSequence': 2,
                'readings': <Object>[
                  <String, Object>{
                    'sequence': 3,
                    'ownerUserId': _ownerA,
                    'sensorType': 'step_counter',
                    'rawValue': 1050.0,
                    'timestampMs': 1735387200000,
                    'receivedAtMs': 1735387200100,
                    'elapsedRealtimeMs': 10000,
                    'sensorEventTimestampNs': 10000000000,
                  },
                ],
              },
              'acknowledgeBufferedReadings' => <String, Object>{
                'acknowledged': true,
                'status': 'ok',
                'acknowledgedCount': 1,
                'lastAcknowledgedSequence': 3,
              },
              'updateBackgroundNotification' => <String, Object?>{
                'updated': true,
                'deduplicated': false,
                'notificationsEnabled': true,
                'status': 'ok',
                'message': null,
              },
              'clearBackgroundOwnerState' => <String, Object?>{
                'stopped': true,
                'status': 'stopped',
                'sensorOwnership': 'stopped',
                'message': null,
              },
              'stopBackgroundTracking' => <String, Object?>{
                'stopped': true,
                'status': 'stopped',
                'sensorOwnership': 'stopped',
                'message': null,
              },
              _ => null,
            };
          });

      final source = MethodChannelStepSensorSource(isAndroidOverride: true);

      final start = await source.startBackgroundTracking(
        ownerUserId: _ownerA,
        trackingEnabled: true,
        notificationTitle: 'FitTrack step tracking active',
        notificationBody: '1,050 steps today',
      );
      expect(start.started, isTrue);
      expect(start.status, BackgroundTrackingStartStatus.started);
      expect(start.servicePhase, BackgroundServiceStartPhase.dispatched);
      expect(start.isReady, isFalse);

      final state = await source.getBackgroundTrackingState();
      expect(state.isAuthoritativelyReadyForOwner(_ownerA), isTrue);
      expect(state.isAuthoritativelyReadyForOwner(_ownerB), isFalse);
      expect(state.hasBufferedReadings, isTrue);
      expect(state.bufferedReadingCount, 1);

      final drained = await source.drainBufferedReadings(ownerUserId: _ownerA);
      expect(drained.status, BufferedReadingsDrainStatus.ok);
      expect(drained.readings, hasLength(1));
      expect(drained.readings.single.sequence, 3);
      expect(drained.readings.single.reading.rawValue, 1050.0);

      final ack = await source.acknowledgeBufferedReadings(
        ownerUserId: _ownerA,
        upToSequence: 3,
      );
      expect(ack.acknowledged, isTrue);
      expect(ack.status, BufferedReadingsAckStatus.ok);
      expect(ack.acknowledgedCount, 1);
      expect(ack.lastAcknowledgedSequence, 3);

      final notif = await source.updateBackgroundNotification(
        ownerUserId: _ownerA,
        title: 'FitTrack step tracking active',
        body: '1,050 steps today',
      );
      expect(notif.updated, isTrue);
      expect(notif.status, BackgroundNotificationUpdateStatus.ok);

      final clear = await source.clearBackgroundOwnerState(
        ownerUserId: _ownerA,
      );
      expect(clear.stopped, isTrue);
      expect(clear.status, BackgroundTrackingStopStatus.stopped);

      final stop = await source.stopBackgroundTracking(ownerUserId: _ownerA);
      expect(stop.stopped, isTrue);
      expect(stop.status, BackgroundTrackingStopStatus.stopped);

      expect(calls.map((c) => c.method).toList(), <String>[
        'startBackgroundTracking',
        'getBackgroundTrackingState',
        'drainBufferedReadings',
        'acknowledgeBufferedReadings',
        'updateBackgroundNotification',
        'clearBackgroundOwnerState',
        'stopBackgroundTracking',
      ]);
    });

    test('fails closed on non-Android platforms and rejects blank owners', () async {
      final source = MethodChannelStepSensorSource(isAndroidOverride: false);

      final startUnsupported = await source.startBackgroundTracking(
        ownerUserId: _ownerA,
        trackingEnabled: true,
      );
      expect(startUnsupported.started, isFalse);
      expect(
        startUnsupported.status,
        BackgroundTrackingStartStatus.unsupported,
      );

      final startBlank = await source.startBackgroundTracking(
        ownerUserId: '   ',
        trackingEnabled: true,
      );
      expect(startBlank.status, BackgroundTrackingStartStatus.invalidOwner);

      final state = await source.getBackgroundTrackingState();
      expect(state.isReady, isFalse);
      expect(state.isServiceRunning, isFalse);

      final drainInvalid = await source.drainBufferedReadings(ownerUserId: '');
      expect(drainInvalid.status, BufferedReadingsDrainStatus.invalidOwner);

      final ackInvalid = await source.acknowledgeBufferedReadings(
        ownerUserId: _ownerA,
        upToSequence: 0,
      );
      expect(ackInvalid.acknowledged, isFalse);
      expect(ackInvalid.status, BufferedReadingsAckStatus.invalidSequence);

      final stopInvalid = await source.stopBackgroundTracking(ownerUserId: '');
      expect(stopInvalid.stopped, isFalse);
      expect(stopInvalid.status, BackgroundTrackingStopStatus.invalidOwner);
    });

    test('handles MissingPluginException and PlatformException gracefully', () async {
      var throwMissing = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            if (throwMissing) {
              throw MissingPluginException('not registered');
            }
            throw PlatformException(code: 'native_error', message: 'boom');
          });

      final source = MethodChannelStepSensorSource(isAndroidOverride: true);

      final missingStart = await source.startBackgroundTracking(
        ownerUserId: _ownerA,
        trackingEnabled: true,
      );
      expect(missingStart.status, BackgroundTrackingStartStatus.unsupported);

      throwMissing = false;
      final failedStart = await source.startBackgroundTracking(
        ownerUserId: _ownerA,
        trackingEnabled: true,
      );
      expect(failedStart.started, isFalse);
      expect(failedStart.status, BackgroundTrackingStartStatus.error);
      expect(failedStart.message, 'boom');

      final failedState = await source.getBackgroundTrackingState();
      expect(failedState.isReady, isFalse);
      expect(failedState.isServiceRunning, isFalse);

      final failedAck = await source.acknowledgeBufferedReadings(
        ownerUserId: _ownerA,
        upToSequence: 1,
      );
      expect(failedAck.acknowledged, isFalse);
      expect(failedAck.status, BufferedReadingsAckStatus.error);
    });
  });

  group('Point 6 model parsing — fail-closed invariants', () {
    test('start result requires started, active status, ready phase, and isReady == true', () {
      final dispatched = BackgroundTrackingStartResult.fromChannelMap(
        <String, Object?>{
          'started': true,
          'status': 'started',
          'servicePhase': 'dispatched',
          'isReady': true,
          'sensorOwnership': 'background_service',
          'activeSensorType': 'step_counter',
          'permissionStatus': 'granted',
        },
      );
      expect(dispatched.isReady, isFalse);

      final ready = BackgroundTrackingStartResult.fromChannelMap(
        <String, Object?>{
          'started': true,
          'status': 'already_running',
          'servicePhase': 'ready',
          'isReady': true,
          'sensorOwnership': 'background_service',
          'activeSensorType': 'step_counter',
          'permissionStatus': 'granted',
        },
      );
      expect(ready.isReady, isTrue);

      final missingIsReady = BackgroundTrackingStartResult.fromChannelMap(
        <String, Object?>{
          'started': true,
          'status': 'already_running',
          'servicePhase': 'ready',
          'sensorOwnership': 'background_service',
          'activeSensorType': 'step_counter',
          'permissionStatus': 'granted',
        },
      );
      expect(missingIsReady.isReady, isFalse);
    });

    test('BackgroundTrackingState rejects malformed phase, readiness, or failure fields', () {
      Map<String, Object?> base() => <String, Object?>{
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

      expect(BackgroundTrackingState.tryFromChannelMap(base()), isNotNull);

      final badPhase = base()..['servicePhase'] = 'bogus_phase';
      expect(BackgroundTrackingState.tryFromChannelMap(badPhase), isNull);

      final badReady = base()..['isReady'] = 'yes';
      expect(BackgroundTrackingState.tryFromChannelMap(badReady), isNull);

      final badFailure = base()..['lastStartFailureStatus'] = 42;
      expect(BackgroundTrackingState.tryFromChannelMap(badFailure), isNull);

      final legacy = base()
        ..remove('servicePhase')
        ..remove('isReady');
      final parsedLegacy = BackgroundTrackingState.tryFromChannelMap(legacy);
      expect(parsedLegacy, isNotNull);
      expect(parsedLegacy!.isReady, isFalse);
      expect(parsedLegacy.isAuthoritativelyReadyForOwner(_ownerA), isFalse);
    });

    test('BufferedReadingsDrainResult rejects wrong owner, duplicates, out-of-order, and malformed entries', () {
      Map<String, Object> entry({
        required int sequence,
        String owner = _ownerA,
        String sensorType = 'step_counter',
        double rawValue = 100.0,
      }) => <String, Object>{
        'sequence': sequence,
        'ownerUserId': owner,
        'sensorType': sensorType,
        'rawValue': rawValue,
        'timestampMs': 1735387200000,
        'elapsedRealtimeMs': 1000,
      };

      final wrongOwner = BufferedReadingsDrainResult.fromChannelMap(
        expectedOwnerUserId: _ownerA,
        payload: <String, Object>{
          'status': 'ok',
          'ownerUserId': _ownerA,
          'lastBufferedSequence': 2,
          'lastAcknowledgedSequence': 0,
          'readings': <Object>[
            entry(sequence: 1, owner: _ownerA),
            entry(sequence: 2, owner: _ownerB),
          ],
        },
      );
      expect(wrongOwner.status, BufferedReadingsDrainStatus.ownerMismatch);
      expect(wrongOwner.readings, isEmpty);

      final duplicateSeq = BufferedReadingsDrainResult.fromChannelMap(
        expectedOwnerUserId: _ownerA,
        payload: <String, Object>{
          'status': 'ok',
          'ownerUserId': _ownerA,
          'lastBufferedSequence': 2,
          'lastAcknowledgedSequence': 0,
          'readings': <Object>[
            entry(sequence: 2),
            entry(sequence: 2),
          ],
        },
      );
      expect(duplicateSeq.status, BufferedReadingsDrainStatus.error);
      expect(duplicateSeq.readings, isEmpty);

      final outOfOrder = BufferedReadingsDrainResult.fromChannelMap(
        expectedOwnerUserId: _ownerA,
        payload: <String, Object>{
          'status': 'ok',
          'ownerUserId': _ownerA,
          'lastBufferedSequence': 3,
          'lastAcknowledgedSequence': 0,
          'readings': <Object>[
            entry(sequence: 3),
            entry(sequence: 1),
          ],
        },
      );
      expect(outOfOrder.status, BufferedReadingsDrainStatus.error);
      expect(outOfOrder.readings, isEmpty);

      final badSensor = BufferedReadingsDrainResult.fromChannelMap(
        expectedOwnerUserId: _ownerA,
        payload: <String, Object>{
          'status': 'ok',
          'ownerUserId': _ownerA,
          'lastBufferedSequence': 1,
          'lastAcknowledgedSequence': 0,
          'readings': <Object>[entry(sequence: 1, sensorType: 'unknown')],
        },
      );
      expect(badSensor.status, BufferedReadingsDrainStatus.error);
      expect(badSensor.readings, isEmpty);
    });

    test('BufferedReadingsAckResult requires acknowledged == true and status == ok', () {
      final inconsistent = BufferedReadingsAckResult.fromChannelMap(
        <String, Object>{
          'acknowledged': true,
          'status': 'owner_mismatch',
          'acknowledgedCount': 0,
          'lastAcknowledgedSequence': 0,
        },
      );
      expect(inconsistent.acknowledged, isFalse);
      expect(inconsistent.status, BufferedReadingsAckStatus.ownerMismatch);
    });
  });

  group('Point 7 Prompt 4 — boot-restore channel & model contract', () {
    test('encodes syncBootRestoreState and clearBootRestoreState with canonical lowercase UUID', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            calls.add(call);
            return switch (call.method) {
              'syncBootRestoreState' => <String, Object?>{
                'synced': true,
                'status': 'ok',
                'eligible': true,
              },
              'clearBootRestoreState' => <String, Object?>{
                'cleared': true,
                'status': 'cleared',
                'eligible': false,
              },
              _ => null,
            };
          });

      final source = MethodChannelStepSensorSource(isAndroidOverride: true);
      final upperOwnerA = _ownerA.toUpperCase();

      final synced = await source.syncBootRestoreState(
        ownerUserId: upperOwnerA,
        trackingEnabled: true,
        hasPendingPriorDayBlock: false,
        lastKnownStepDate: '2026-12-28',
      );
      expect(synced.succeeded, isTrue);
      expect(synced.status, BootRestoreSyncStatus.ok);
      expect(synced.eligible, isTrue);

      final cleared = await source.clearBootRestoreState(
        ownerUserId: upperOwnerA,
      );
      expect(cleared.succeeded, isTrue);
      expect(cleared.status, BootRestoreSyncStatus.cleared);
      expect(cleared.eligible, isFalse);

      expect(calls, hasLength(2));
      expect(calls[0].method, 'syncBootRestoreState');
      expect(calls[0].arguments, <String, Object?>{
        'ownerUserId': _ownerA,
        'trackingEnabled': true,
        'hasPendingPriorDayBlock': false,
        'lastKnownStepDate': '2026-12-28',
      });
      expect(calls[1].method, 'clearBootRestoreState');
      expect(calls[1].arguments, <String, Object?>{'ownerUserId': _ownerA});
    });

    test('rejects invalid owner UUID, invalid ISO date, and non-Android platforms before channel call', () async {
      var invoked = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            invoked = true;
            return null;
          });

      final androidSource = MethodChannelStepSensorSource(
        isAndroidOverride: true,
      );
      final badOwnerSync = await androidSource.syncBootRestoreState(
        ownerUserId: 'not-a-uuid',
        trackingEnabled: true,
        hasPendingPriorDayBlock: false,
      );
      expect(badOwnerSync.succeeded, isFalse);
      expect(badOwnerSync.status, BootRestoreSyncStatus.invalidOwner);

      final badOwnerClear = await androidSource.clearBootRestoreState(
        ownerUserId: '   ',
      );
      expect(badOwnerClear.succeeded, isFalse);
      expect(badOwnerClear.status, BootRestoreSyncStatus.invalidOwner);

      final badDate = await androidSource.syncBootRestoreState(
        ownerUserId: _ownerA,
        trackingEnabled: true,
        hasPendingPriorDayBlock: false,
        lastKnownStepDate: '2026-02-30',
      );
      expect(badDate.succeeded, isFalse);
      expect(badDate.status, BootRestoreSyncStatus.invalidDate);

      final nonAndroid = MethodChannelStepSensorSource(
        isAndroidOverride: false,
      );
      final unsupportedSync = await nonAndroid.syncBootRestoreState(
        ownerUserId: _ownerA,
        trackingEnabled: true,
        hasPendingPriorDayBlock: false,
      );
      expect(unsupportedSync.succeeded, isFalse);
      expect(unsupportedSync.status, BootRestoreSyncStatus.unsupported);

      final unsupportedClear = await nonAndroid.clearBootRestoreState(
        ownerUserId: _ownerA,
      );
      expect(unsupportedClear.succeeded, isFalse);
      expect(unsupportedClear.status, BootRestoreSyncStatus.unsupported);

      expect(invoked, isFalse);
    });

    test('handles MissingPluginException and PlatformException on boot-restore calls', () async {
      var throwMissing = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
            if (throwMissing) {
              throw MissingPluginException('missing');
            }
            throw PlatformException(code: 'native_err', message: 'failed');
          });

      final source = MethodChannelStepSensorSource(isAndroidOverride: true);

      final missingSync = await source.syncBootRestoreState(
        ownerUserId: _ownerA,
        trackingEnabled: true,
        hasPendingPriorDayBlock: false,
      );
      expect(missingSync.succeeded, isFalse);
      expect(missingSync.status, BootRestoreSyncStatus.unsupported);

      final missingClear = await source.clearBootRestoreState(
        ownerUserId: _ownerA,
      );
      expect(missingClear.succeeded, isFalse);
      expect(missingClear.status, BootRestoreSyncStatus.unsupported);

      throwMissing = false;
      final errorSync = await source.syncBootRestoreState(
        ownerUserId: _ownerA,
        trackingEnabled: true,
        hasPendingPriorDayBlock: false,
      );
      expect(errorSync.succeeded, isFalse);
      expect(errorSync.status, BootRestoreSyncStatus.error);

      final errorClear = await source.clearBootRestoreState(
        ownerUserId: _ownerA,
      );
      expect(errorClear.succeeded, isFalse);
      expect(errorClear.status, BootRestoreSyncStatus.error);
    });

    test('BackgroundTrackingState parses boot fields with legacy defaults, strict types, and redacted diagnostics', () {
      Map<String, Object?> base() => <String, Object?>{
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

      final legacy = BackgroundTrackingState.tryFromChannelMap(base());
      expect(legacy, isNotNull);
      expect(legacy!.restoredFromBoot, isFalse);
      expect(legacy.bootRestorePending, isFalse);
      expect(legacy.lastBootRestoreStatus, isNull);
      expect(legacy.lastBootRestoreMessage, isNull);

      final longMsg =
          'Boot restore for $_ownerA failed:\n${'details ' * 30}';
      final full = BackgroundTrackingState.tryFromChannelMap(
        base()
          ..['restoredFromBoot'] = true
          ..['bootRestorePending'] = true
          ..['lastBootRestoreStatus'] = 'start_not_allowed'
          ..['lastBootRestoreMessage'] = longMsg,
      );
      expect(full, isNotNull);
      expect(full!.restoredFromBoot, isTrue);
      expect(full.bootRestorePending, isTrue);
      expect(full.lastBootRestoreStatus, BootRestoreStatus.startNotAllowed);
      expect(full.lastBootRestoreMessage, isNotNull);
      expect(full.lastBootRestoreMessage, contains('[redacted]'));
      expect(full.lastBootRestoreMessage, isNot(contains(_ownerA)));
      expect(full.lastBootRestoreMessage!.length, lessThanOrEqualTo(160));

      final unknownStatus = BackgroundTrackingState.tryFromChannelMap(
        base()..['lastBootRestoreStatus'] = 'future_unknown_status',
      );
      expect(unknownStatus, isNotNull);
      expect(unknownStatus!.lastBootRestoreStatus, isNull);

      expect(
        BackgroundTrackingState.tryFromChannelMap(
          base()..['restoredFromBoot'] = 'true',
        ),
        isNull,
      );
      expect(
        BackgroundTrackingState.tryFromChannelMap(
          base()..['bootRestorePending'] = 1,
        ),
        isNull,
      );
      expect(
        BackgroundTrackingState.tryFromChannelMap(
          base()..['lastBootRestoreStatus'] = 99,
        ),
        isNull,
      );
      expect(
        BackgroundTrackingState.tryFromChannelMap(
          base()..['lastBootRestoreMessage'] = false,
        ),
        isNull,
      );
    });

    test('BootRestoreSyncResult safely rejects malformed sync and clear channel payloads', () {
      for (final raw in <Object?>[null, 'invalid', 42, <Object?>[]]) {
        final syncResult = BootRestoreSyncResult.fromSyncChannelMap(raw);
        expect(syncResult.succeeded, isFalse);
        expect(syncResult.status, BootRestoreSyncStatus.error);
        expect(syncResult.eligible, isFalse);

        final clearResult = BootRestoreSyncResult.fromClearChannelMap(raw);
        expect(clearResult.succeeded, isFalse);
        expect(clearResult.status, BootRestoreSyncStatus.error);
        expect(clearResult.eligible, isFalse);
      }

      // Inconsistent synced:true paired with a failure status must fail closed.
      final mismatchSync = BootRestoreSyncResult.fromSyncChannelMap(
        const <String, Object?>{
          'synced': true,
          'status': 'owner_mismatch',
          'eligible': true,
        },
      );
      expect(mismatchSync.succeeded, isFalse);
      expect(mismatchSync.status, BootRestoreSyncStatus.ownerMismatch);
      expect(mismatchSync.eligible, isFalse);

      // Unknown status maps to error and never marks succeeded or eligible.
      final unknownSync = BootRestoreSyncResult.fromSyncChannelMap(
        const <String, Object?>{
          'synced': true,
          'status': 'future_unknown_status',
          'eligible': true,
        },
      );
      expect(unknownSync.succeeded, isFalse);
      expect(unknownSync.status, BootRestoreSyncStatus.error);
      expect(unknownSync.eligible, isFalse);

      // Cleared sync status succeeds but never reports eligible:true.
      final clearedSync = BootRestoreSyncResult.fromSyncChannelMap(
        const <String, Object?>{
          'synced': true,
          'status': 'cleared',
          'eligible': true,
        },
      );
      expect(clearedSync.succeeded, isTrue);
      expect(clearedSync.status, BootRestoreSyncStatus.cleared);
      expect(clearedSync.eligible, isFalse);

      // Inconsistent clear responses fail closed.
      final mismatchClear = BootRestoreSyncResult.fromClearChannelMap(
        const <String, Object?>{
          'cleared': true,
          'status': 'owner_mismatch',
        },
      );
      expect(mismatchClear.succeeded, isFalse);
      expect(mismatchClear.status, BootRestoreSyncStatus.ownerMismatch);
      expect(mismatchClear.eligible, isFalse);

      final falseClear = BootRestoreSyncResult.fromClearChannelMap(
        const <String, Object?>{
          'cleared': false,
          'status': 'cleared',
        },
      );
      expect(falseClear.succeeded, isFalse);
      expect(falseClear.status, BootRestoreSyncStatus.cleared);

      final notActiveClear = BootRestoreSyncResult.fromClearChannelMap(
        const <String, Object?>{
          'cleared': true,
          'status': 'not_active',
        },
      );
      expect(notActiveClear.succeeded, isTrue);
      expect(notActiveClear.status, BootRestoreSyncStatus.notActive);
      expect(notActiveClear.eligible, isFalse);
    });
  });
}
