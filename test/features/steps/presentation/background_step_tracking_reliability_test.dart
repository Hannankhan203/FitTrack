import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_notification_service.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:fittrack/features/steps/presentation/step_notification_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_daily_steps_repository.dart';

const _ownerA = fakeStepsOwner;
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

class _MemCheckpointKv implements StepCheckpointKeyValueStore {
  _MemCheckpointKv({List<String>? eventLog}) : events = eventLog ?? <String>[];

  final Map<String, String> values = <String, String>{};
  final List<String> events;
  bool failWrite = false;

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    events.add('checkpoint_write');
    if (failWrite) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _MemPrefsKv implements StepTrackingPreferenceKeyValueStore {
  final Map<String, Object> values = <String, Object>{};

  @override
  Future<Object?> read(String key) async => values[key];

  @override
  Future<bool> writeBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _FakeBgStepSensorSource implements StepSensorSource {
  _FakeBgStepSensorSource({List<String>? eventLog})
    : events = eventLog ?? <String>[];

  final StreamController<StepSensorReading> _stream =
      StreamController<StepSensorReading>.broadcast();
  final List<String> events;

  StepSensorCapabilities capabilities = const StepSensorCapabilities(
    isSupported: true,
    hasStepCounter: true,
    hasStepDetector: false,
    preferredSensor: StepSensorKind.stepCounter,
  );
  StepPermissionState permission = StepPermissionState.granted;

  int startListeningCalls = 0;
  int stopListeningCalls = 0;
  int startBackgroundCalls = 0;
  int stopBackgroundCalls = 0;
  int clearOwnerCalls = 0;
  int drainCalls = 0;
  int ackCalls = 0;
  int updateNotificationCalls = 0;
  int syncBootRestoreCalls = 0;
  int clearBootRestoreCalls = 0;

  final List<String?> stopBackgroundOwners = <String?>[];
  final List<bool> stopBackgroundForceFlags = <bool>[];
  final List<String?> clearOwnerTargets = <String?>[];
  final List<(String owner, int seq)> ackHistory = <(String, int)>[];
  final List<(String owner, String title, String body)> notificationUpdates =
      <(String, String, String)>[];
  final List<
    ({
      String ownerUserId,
      bool trackingEnabled,
      bool hasPendingPriorDayBlock,
      String? lastKnownStepDate,
    })
  >
  syncBootRestoreHistory =
      <
        ({
          String ownerUserId,
          bool trackingEnabled,
          bool hasPendingPriorDayBlock,
          String? lastKnownStepDate,
        })
      >[];
  final List<String> clearBootRestoreTargets = <String>[];

  BackgroundTrackingState backgroundState =
      const BackgroundTrackingState.inactive();
  Future<BackgroundTrackingStartResult> Function(
    String ownerUserId,
    bool trackingEnabled,
    String? title,
    String? body,
  )?
  onStartBackground;
  Future<BackgroundTrackingState> Function()? onGetBackgroundState;
  Future<BufferedReadingsDrainResult> Function(String ownerUserId)?
  onDrainBuffered;
  Future<BufferedReadingsAckResult> Function(
    String ownerUserId,
    int upToSequence,
  )?
  onAckBuffered;
  Future<BackgroundTrackingStopResult> Function(
    String? ownerUserId,
    bool forceStop,
  )?
  onStopBackground;
  Future<BootRestoreSyncResult> Function({
    required String ownerUserId,
    required bool trackingEnabled,
    required bool hasPendingPriorDayBlock,
    String? lastKnownStepDate,
  })?
  onSyncBootRestore;
  Future<BootRestoreSyncResult> Function(String ownerUserId)?
  onClearBootRestore;
  Future<BackgroundNotificationUpdateResult> Function({
    required String ownerUserId,
    required String title,
    required String body,
  })?
  onUpdateBackgroundNotification;

  Future<StepSensorCapabilities> Function()? onGetCapabilities;
  Future<StepPermissionState> Function()? onCheckPermission;
  Future<StepSensorStartResult> Function()? onStartListening;

  bool failAck = false;
  bool throwOnAck = false;
  BufferedReadingsDrainResult? nextDrainResult;

  @override
  Future<StepSensorCapabilities> getCapabilities() async {
    final handler = onGetCapabilities;
    if (handler != null) return handler();
    return capabilities;
  }

  @override
  Future<StepPermissionState> checkPermission() async {
    final handler = onCheckPermission;
    if (handler != null) return handler();
    return permission;
  }

  @override
  Future<StepPermissionState> requestPermission() async => permission;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<StepSensorStartResult> startListening() async {
    startListeningCalls++;
    events.add('startListening');
    final handler = onStartListening;
    if (handler != null) return handler();
    if (!capabilities.isSupported) {
      return const StepSensorStartResult.unsupported();
    }
    if (!permission.isAllowed) {
      return StepSensorStartResult(
        started: false,
        status: permission == StepPermissionState.permanentlyDenied
            ? StepTrackingStatus.permissionPermanentlyDenied
            : StepTrackingStatus.permissionRequired,
        activeSensor: StepSensorKind.none,
        permissionState: permission,
      );
    }
    return StepSensorStartResult(
      started: true,
      status: StepTrackingStatus.listening,
      activeSensor: capabilities.preferredSensor,
      permissionState: permission,
    );
  }

  @override
  Future<void> stopListening() async {
    stopListeningCalls++;
    events.add('stopListening');
  }

  @override
  Stream<StepSensorReading> get readings => _stream.stream;

  @override
  Future<BackgroundTrackingStartResult> startBackgroundTracking({
    required String ownerUserId,
    required bool trackingEnabled,
    String? notificationTitle,
    String? notificationBody,
  }) async {
    startBackgroundCalls++;
    events.add('startBg:$ownerUserId');
    final handler = onStartBackground;
    if (handler != null) {
      return handler(
        ownerUserId,
        trackingEnabled,
        notificationTitle,
        notificationBody,
      );
    }
    return BackgroundTrackingStartResult(
      started: true,
      status: BackgroundTrackingStartStatus.started,
      sensorOwnership: StepSensorOwnership.backgroundService,
      activeSensor: capabilities.preferredSensor,
      permissionState: permission,
      servicePhase: BackgroundServiceStartPhase.dispatched,
      isReady: false,
    );
  }

  @override
  Future<BackgroundTrackingStopResult> stopBackgroundTracking({
    String? ownerUserId,
    bool forceStop = false,
  }) async {
    stopBackgroundCalls++;
    stopBackgroundOwners.add(ownerUserId);
    stopBackgroundForceFlags.add(forceStop);
    events.add('stopBg:$ownerUserId');
    final handler = onStopBackground;
    if (handler != null) return handler(ownerUserId, forceStop);
    if (backgroundState.activeOwnerUserId == ownerUserId || forceStop) {
      backgroundState = const BackgroundTrackingState.inactive();
      return const BackgroundTrackingStopResult(
        stopped: true,
        status: BackgroundTrackingStopStatus.stopped,
        sensorOwnership: StepSensorOwnership.stopped,
      );
    }
    if (backgroundState.activeOwnerUserId != null &&
        backgroundState.activeOwnerUserId != ownerUserId) {
      return const BackgroundTrackingStopResult(
        stopped: false,
        status: BackgroundTrackingStopStatus.ownerMismatch,
        sensorOwnership: StepSensorOwnership.backgroundService,
      );
    }
    return const BackgroundTrackingStopResult.notActive();
  }

  @override
  Future<BackgroundTrackingState> getBackgroundTrackingState() async {
    final handler = onGetBackgroundState;
    if (handler != null) return handler();
    return backgroundState;
  }

  @override
  Future<BufferedReadingsDrainResult> drainBufferedReadings({
    required String ownerUserId,
  }) async {
    drainCalls++;
    events.add('drain:$ownerUserId');
    final handler = onDrainBuffered;
    if (handler != null) return handler(ownerUserId);
    return nextDrainResult ??
        BufferedReadingsDrainResult.empty(ownerUserId: ownerUserId);
  }

  @override
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadings({
    required String ownerUserId,
    required int upToSequence,
  }) async {
    ackCalls++;
    ackHistory.add((ownerUserId, upToSequence));
    events.add('ack:$ownerUserId:$upToSequence');
    final handler = onAckBuffered;
    if (handler != null) return handler(ownerUserId, upToSequence);
    if (throwOnAck) throw StateError('ack failed');
    if (failAck) {
      return const BufferedReadingsAckResult.error(
        status: BufferedReadingsAckStatus.error,
      );
    }
    return BufferedReadingsAckResult(
      acknowledged: true,
      status: BufferedReadingsAckStatus.ok,
      acknowledgedCount: 1,
      lastAcknowledgedSequence: upToSequence,
    );
  }

  @override
  Future<BackgroundTrackingStopResult> clearBackgroundOwnerState({
    String? ownerUserId,
    bool forceStop = false,
  }) async {
    clearOwnerCalls++;
    clearOwnerTargets.add(ownerUserId);
    events.add('clear:$ownerUserId');
    return stopBackgroundTracking(
      ownerUserId: ownerUserId,
      forceStop: forceStop,
    );
  }

  @override
  Future<BackgroundNotificationUpdateResult> updateBackgroundNotification({
    required String ownerUserId,
    required String title,
    required String body,
  }) async {
    updateNotificationCalls++;
    notificationUpdates.add((ownerUserId, title, body));
    events.add('notif:$ownerUserId:$body');
    final handler = onUpdateBackgroundNotification;
    if (handler != null) {
      return handler(ownerUserId: ownerUserId, title: title, body: body);
    }
    if (!backgroundState.isAuthoritativelyReadyForOwner(ownerUserId)) {
      return const BackgroundNotificationUpdateResult.notActive();
    }
    return const BackgroundNotificationUpdateResult(
      updated: true,
      deduplicated: false,
      notificationsEnabled: true,
      status: BackgroundNotificationUpdateStatus.ok,
    );
  }

  @override
  Future<BootRestoreSyncResult> syncBootRestoreState({
    required String ownerUserId,
    required bool trackingEnabled,
    required bool hasPendingPriorDayBlock,
    String? lastKnownStepDate,
  }) async {
    syncBootRestoreCalls++;
    syncBootRestoreHistory.add((
      ownerUserId: ownerUserId,
      trackingEnabled: trackingEnabled,
      hasPendingPriorDayBlock: hasPendingPriorDayBlock,
      lastKnownStepDate: lastKnownStepDate,
    ));
    events.add(
      'syncBootRestore:$ownerUserId:$trackingEnabled:$hasPendingPriorDayBlock',
    );
    final handler = onSyncBootRestore;
    if (handler != null) {
      return handler(
        ownerUserId: ownerUserId,
        trackingEnabled: trackingEnabled,
        hasPendingPriorDayBlock: hasPendingPriorDayBlock,
        lastKnownStepDate: lastKnownStepDate,
      );
    }
    return BootRestoreSyncResult(
      succeeded: true,
      status: BootRestoreSyncStatus.ok,
      eligible: trackingEnabled && !hasPendingPriorDayBlock,
    );
  }

  @override
  Future<BootRestoreSyncResult> clearBootRestoreState({
    required String ownerUserId,
  }) async {
    clearBootRestoreCalls++;
    clearBootRestoreTargets.add(ownerUserId);
    events.add('clearBootRestore:$ownerUserId');
    final handler = onClearBootRestore;
    if (handler != null) return handler(ownerUserId);
    return const BootRestoreSyncResult(
      succeeded: true,
      status: BootRestoreSyncStatus.cleared,
      eligible: false,
    );
  }

  void emitLive(StepSensorReading reading) => _stream.add(reading);

  void emitStreamError(Object error) => _stream.addError(error);

  Future<void> close() => _stream.close();
}

class _FakeNotificationService implements StepNotificationService {
  StepNotificationPermissionResult permission =
      const StepNotificationPermissionResult(
        state: StepNotificationPermissionState.granted,
        notificationsEnabled: true,
        runtimePermissionGranted: true,
        canShowNotification: true,
      );
  int showCalls = 0;
  int cancelCalls = 0;
  final List<String> shownBodies = <String>[];

  @override
  Future<StepNotificationPermissionResult> checkPermission() async =>
      permission;

  @override
  Future<StepNotificationPermissionResult> requestPermission() async =>
      permission;

  @override
  Future<StepNotificationUpdateResult> showOrUpdate(
    StepNotificationPayload payload,
  ) async {
    showCalls++;
    shownBodies.add(payload.body);
    return StepNotificationUpdateResult(
      shown: permission.canShowNotification,
      deduplicated: false,
      notificationsEnabled: permission.notificationsEnabled,
      permissionState: permission.state,
    );
  }

  @override
  Future<bool> cancel() async {
    cancelCalls++;
    return true;
  }
}

BackgroundTrackingState _readyState({
  required String owner,
  StepSensorKind sensor = StepSensorKind.stepCounter,
  bool hasBuffered = false,
  int bufferedCount = 0,
  int lastBufferedSeq = 0,
  int lastAckedSeq = 0,
  bool isListening = true,
  bool restoredFromBoot = false,
  bool bootRestorePending = false,
  BootRestoreStatus? lastBootRestoreStatus,
  String? lastBootRestoreMessage,
}) => BackgroundTrackingState(
  isServiceRunning: true,
  isTrackingEnabled: true,
  isListening: isListening,
  activeOwnerUserId: owner,
  sensorOwnership: StepSensorOwnership.backgroundService,
  activeSensor: sensor,
  hasBufferedReadings: hasBuffered,
  bufferedReadingCount: bufferedCount,
  lastBufferedSequence: lastBufferedSeq,
  lastAcknowledgedSequence: lastAckedSeq,
  servicePhase: BackgroundServiceStartPhase.ready,
  isReady: true,
  restoredFromBoot: restoredFromBoot,
  bootRestorePending: bootRestorePending,
  lastBootRestoreStatus: lastBootRestoreStatus,
  lastBootRestoreMessage: lastBootRestoreMessage,
);

BackgroundTrackingState _dispatchedState(String owner) =>
    BackgroundTrackingState(
      isServiceRunning: false,
      isTrackingEnabled: true,
      isListening: false,
      activeOwnerUserId: owner,
      sensorOwnership: StepSensorOwnership.foregroundActivity,
      activeSensor: StepSensorKind.stepCounter,
      hasBufferedReadings: false,
      bufferedReadingCount: 0,
      lastBufferedSequence: 0,
      lastAcknowledgedSequence: 0,
      servicePhase: BackgroundServiceStartPhase.dispatched,
      isReady: false,
    );

BackgroundTrackingState _failedState(
  String owner, {
  String status = 'registration_failed',
  String message = 'Sensor registration failed',
}) => BackgroundTrackingState(
  isServiceRunning: false,
  isTrackingEnabled: false,
  isListening: false,
  activeOwnerUserId: owner,
  sensorOwnership: StepSensorOwnership.stopped,
  activeSensor: StepSensorKind.none,
  hasBufferedReadings: false,
  bufferedReadingCount: 0,
  lastBufferedSequence: 0,
  lastAcknowledgedSequence: 0,
  servicePhase: BackgroundServiceStartPhase.failed,
  isReady: false,
  lastStartFailureStatus: status,
  lastStartFailureMessage: message,
);

StepSensorReading _counterReading(
  int rawValue,
  DateTime timestamp,
  int elapsedMs,
) => StepSensorReading(
  sensorKind: StepSensorKind.stepCounter,
  rawValue: rawValue.toDouble(),
  timestamp: timestamp,
  elapsedRealtimeMs: elapsedMs,
);

StepSensorReading _detectorReading(DateTime timestamp, int elapsedMs) =>
    StepSensorReading(
      sensorKind: StepSensorKind.stepDetector,
      rawValue: 1.0,
      timestamp: timestamp,
      elapsedRealtimeMs: elapsedMs,
    );

BufferedStepReading _buffered(
  int sequence,
  String owner,
  StepSensorReading reading,
) => BufferedStepReading(
  sequence: sequence,
  ownerUserId: owner,
  reading: reading,
);

final class _Fixture {
  _Fixture({
    DateTime? now,
    bool initialEnabled = true,
    String owner = _ownerA,
    Duration pollInterval = const Duration(milliseconds: 5),
    Duration readinessTimeout = const Duration(milliseconds: 80),
  }) : currentNow = now ?? DateTime(2026, 12, 28, 12, 0) {
    events = <String>[];
    checkpointKv = _MemCheckpointKv(eventLog: events);
    prefsKv = _MemPrefsKv();
    sensor = _FakeBgStepSensorSource(eventLog: events);
    stepsRepo = FakeDailyStepsRepository(now: currentNow);
    checkpointStore = LocalStepCheckpointStore(store: checkpointKv);
    prefsStore = LocalStepTrackingPreferencesStore(store: prefsKv);
    sync = AutomaticStepSyncCoordinator(
      repository: stepsRepo,
      checkpointStore: checkpointStore,
      policy: const AutomaticStepSyncPolicy(
        stepThreshold: 500,
        debounceInterval: Duration(minutes: 5),
      ),
      clock: () => currentNow,
    );
    controller = AutomaticStepTrackerController(
      sensorSource: sensor,
      preferencesStore: prefsStore,
      syncCoordinator: sync,
      clock: () => currentNow,
      backgroundStartPollInterval: pollInterval,
      backgroundStartReadinessTimeout: readinessTimeout,
    );
    if (initialEnabled) {
      unawaited(prefsStore.setEnabled(ownerUserId: owner, enabled: true));
    }
    addTearDown(sensor.close);
    addTearDown(controller.dispose);
  }

  DateTime currentNow;
  late final List<String> events;
  late final _MemCheckpointKv checkpointKv;
  late final _MemPrefsKv prefsKv;
  late final _FakeBgStepSensorSource sensor;
  late final FakeDailyStepsRepository stepsRepo;
  late final LocalStepCheckpointStore checkpointStore;
  late final LocalStepTrackingPreferencesStore prefsStore;
  late final AutomaticStepSyncCoordinator sync;
  late final AutomaticStepTrackerController controller;

  Future<void> signIn({String owner = _ownerA, int generation = 1}) =>
      controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: owner,
        generation: generation,
      );
}

void main() {
  group('Service readiness transitions', () {
    test('remains false while dispatched and turns true only after READY for current owner', () async {
      final f = _Fixture();
      var pollCount = 0;
      f.sensor.onGetBackgroundState = () async {
        pollCount++;
        if (pollCount < 3) return _dispatchedState(_ownerA);
        f.sensor.backgroundState = _readyState(owner: _ownerA);
        return f.sensor.backgroundState;
      };

      final observed = <bool>[];
      f.controller.addListener(
        () => observed.add(f.controller.snapshot.isBackgroundTrackingActive),
      );

      await f.signIn(owner: _ownerA);

      expect(pollCount, greaterThanOrEqualTo(3));
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(observed, contains(false));
    });

    test('fails fast on synchronous Android rejection and keeps foreground tracking alive', () async {
      final f = _Fixture();
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: false,
            status: BackgroundTrackingStartStatus.startNotAllowed,
            sensorOwnership: StepSensorOwnership.foregroundActivity,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.failed,
            isReady: false,
          );

      await f.signIn(owner: _ownerA);

      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.controller.snapshot.isListening, isTrue);
      expect(f.controller.snapshot.errorMessage, isNotNull);
    });

    test(
      'fails fast on asynchronous service failure without waiting for timeout',
      () async {
        final f = _Fixture(
          pollInterval: const Duration(milliseconds: 5),
          readinessTimeout: const Duration(milliseconds: 500),
        );
        var polls = 0;
        f.sensor.onGetBackgroundState = () async {
          polls++;
          if (polls == 1) return _dispatchedState(_ownerA);
          return _failedState(_ownerA, status: 'registration_failed');
        };

        await f.signIn(owner: _ownerA);

        expect(polls, lessThanOrEqualTo(3));
        expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
        expect(f.controller.snapshot.isListening, isTrue);
        expect(f.controller.snapshot.errorMessage, isNotNull);
      },
    );

    test('readiness timeout keeps foreground listening alive and never falsely sets active', () async {
      final f = _Fixture(
        pollInterval: const Duration(milliseconds: 5),
        readinessTimeout: const Duration(milliseconds: 20),
      );
      f.sensor.onGetBackgroundState = () async => _dispatchedState(_ownerA);

      await f.signIn(owner: _ownerA);

      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.controller.snapshot.isListening, isTrue);
      expect(f.controller.snapshot.errorMessage, contains('did not finish'));
    });

    test('stale start completion for owner A after switching to owner B stops A and never activates B', () async {
      final f = _Fixture(initialEnabled: false);
      await f.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      await f.prefsStore.setEnabled(ownerUserId: _ownerB, enabled: false);

      final startEnteredA = Completer<void>();
      final startGateA = Completer<BackgroundTrackingStartResult>();
      f.sensor.onStartBackground = (owner, _, _, _) async {
        if (owner == _ownerA) {
          if (!startEnteredA.isCompleted) startEnteredA.complete();
          return startGateA.future;
        }
        return const BackgroundTrackingStartResult.unsupported();
      };

      final signInA = f.signIn(owner: _ownerA, generation: 1);
      await startEnteredA.future;

      await f.signIn(owner: _ownerB, generation: 2);
      startGateA.complete(
        const BackgroundTrackingStartResult(
          started: true,
          status: BackgroundTrackingStartStatus.started,
          sensorOwnership: StepSensorOwnership.backgroundService,
          activeSensor: StepSensorKind.stepCounter,
          permissionState: StepPermissionState.granted,
          servicePhase: BackgroundServiceStartPhase.ready,
          isReady: true,
        ),
      );
      await signInA;

      expect(f.controller.snapshot.ownerUserId, _ownerB);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.sensor.stopBackgroundOwners, contains(_ownerA));
    });

    test('disable during in-flight background start aborts readiness and stops owner cleanly', () async {
      final f = _Fixture();
      final pollGate = Completer<void>();
      var enteredPoll = false;
      final enteredCompleter = Completer<void>();

      f.sensor.onGetBackgroundState = () async {
        if (!enteredPoll) {
          enteredPoll = true;
          enteredCompleter.complete();
          await pollGate.future;
        }
        return _readyState(owner: _ownerA);
      };

      final signInFuture = f.signIn(owner: _ownerA);
      await enteredCompleter.future;

      await f.controller.disable();
      pollGate.complete();
      await signInFuture;

      expect(f.controller.snapshot.isEnabled, isFalse);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.sensor.stopBackgroundOwners, contains(_ownerA));
    });

    test(
      'disposal while readiness polling is in progress exits without throwing',
      () async {
        final f = _Fixture();
        final pollGate = Completer<void>();
        final entered = Completer<void>();
        f.sensor.onGetBackgroundState = () async {
          if (!entered.isCompleted) entered.complete();
          await pollGate.future;
          return _readyState(owner: _ownerA);
        };

        final signInFuture = f.signIn(owner: _ownerA);
        await entered.future;
        f.controller.dispose();
        pollGate.complete();
        await signInFuture;

        expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      },
    );

    test('duplicate already_running ready start does not register another foreground listener', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(owner: _ownerA);
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: true,
            status: BackgroundTrackingStartStatus.alreadyRunning,
            sensorOwnership: StepSensorOwnership.backgroundService,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.ready,
            isReady: true,
          );

      await f.signIn(owner: _ownerA);
      final initialStarts = f.sensor.startListeningCalls;

      await f.controller.refreshCapabilities();
      expect(f.sensor.startListeningCalls, initialStarts);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
    });

    test('delayed start during paused transition waits for readiness instead of stopping prematurely', () async {
      final f = _Fixture(
        pollInterval: const Duration(milliseconds: 5),
        readinessTimeout: const Duration(milliseconds: 200),
      );
      final enteredPoll = Completer<void>();
      final readyGate = Completer<void>();
      f.sensor.onGetBackgroundState = () async {
        if (f.sensor.startBackgroundCalls == 0) {
          return f.sensor.backgroundState;
        }
        if (!readyGate.isCompleted) {
          if (!enteredPoll.isCompleted) enteredPoll.complete();
          return _dispatchedState(_ownerA);
        }
        f.sensor.backgroundState = _readyState(owner: _ownerA);
        return f.sensor.backgroundState;
      };

      final signInFuture = f.signIn(owner: _ownerA);
      await enteredPoll.future;

      final pauseFuture = f.controller.handleAppLifecycleState(
        AppLifecycleState.paused,
      );
      readyGate.complete();
      await Future.wait(<Future<void>>[signInFuture, pauseFuture]);

      expect(f.sensor.stopListeningCalls, 0);
      expect(f.controller.snapshot.isForeground, isFalse);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
    });

    test(
      'revoking permission while polling aborts and stops tracking',
      () async {
        final f = _Fixture();
        var polls = 0;
        f.sensor.onGetBackgroundState = () async {
          polls++;
          if (polls == 1) return _dispatchedState(_ownerA);
          return _failedState(_ownerA, status: 'permission_denied');
        };

        await f.signIn(owner: _ownerA);

        expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
        expect(f.controller.snapshot.isListening, isFalse);
        expect(
          f.controller.snapshot.permissionState,
          StepPermissionState.denied,
        );
      },
    );
  });

  group('Lifecycle and sensor ownership transitions', () {
    test(
      'inactive transient keeps tracking and accepts live step readings',
      () async {
        final f = _Fixture();
        f.sensor.backgroundState = _readyState(owner: _ownerA);
        f.sensor.onStartBackground = (_, _, _, _) async =>
            const BackgroundTrackingStartResult(
              started: true,
              status: BackgroundTrackingStartStatus.alreadyRunning,
              sensorOwnership: StepSensorOwnership.backgroundService,
              activeSensor: StepSensorKind.stepCounter,
              permissionState: StepPermissionState.granted,
              servicePhase: BackgroundServiceStartPhase.ready,
              isReady: true,
            );
        await f.signIn(owner: _ownerA);

        await f.controller.handleAppLifecycleState(AppLifecycleState.inactive);
        final t0 = f.currentNow;
        f.sensor.emitLive(_counterReading(1000, t0, 1000));
        f.sensor.emitLive(
          _counterReading(1042, t0.add(const Duration(seconds: 10)), 11000),
        );
        await f.controller.waitForPendingReadings();

        expect(f.controller.snapshot.todaySteps, 42);
        expect(f.sensor.stopListeningCalls, 0);

        await f.controller.handleAppLifecycleState(AppLifecycleState.resumed);
        expect(f.controller.snapshot.isForeground, isTrue);
        expect(f.controller.snapshot.todaySteps, 42);
      },
    );

    test('paused, hidden, and detached retain active background service without resetting baseline', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(owner: _ownerA);
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: true,
            status: BackgroundTrackingStartStatus.alreadyRunning,
            sensorOwnership: StepSensorOwnership.backgroundService,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.ready,
            isReady: true,
          );
      await f.signIn(owner: _ownerA);

      final t0 = f.currentNow;
      f.sensor.emitLive(_counterReading(500, t0, 1000));
      f.sensor.emitLive(
        _counterReading(520, t0.add(const Duration(seconds: 5)), 6000),
      );
      await f.controller.waitForPendingReadings();

      await f.controller.handleAppLifecycleState(AppLifecycleState.paused);
      await f.controller.handleAppLifecycleState(AppLifecycleState.hidden);
      await f.controller.handleAppLifecycleState(AppLifecycleState.detached);

      expect(f.sensor.stopListeningCalls, 0);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(f.controller.snapshot.todaySteps, 20);
    });

    test('stream error clears active flag when native service is unexpectedly gone', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(owner: _ownerA);
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: true,
            status: BackgroundTrackingStartStatus.alreadyRunning,
            sensorOwnership: StepSensorOwnership.backgroundService,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.ready,
            isReady: true,
          );
      await f.signIn(owner: _ownerA);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);

      // Service destroyed externally.
      f.sensor.backgroundState = const BackgroundTrackingState.inactive();
      f.sensor.emitStreamError(StateError('stream lost'));
      await Future<void>.delayed(Duration.zero);

      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.controller.snapshot.status, StepTrackingStatus.error);
    });

    test('stream error preserves isBackgroundTrackingActive when native service remains ready', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(owner: _ownerA);
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: true,
            status: BackgroundTrackingStartStatus.alreadyRunning,
            sensorOwnership: StepSensorOwnership.backgroundService,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.ready,
            isReady: true,
          );
      await f.signIn(owner: _ownerA);

      f.sensor.emitStreamError(StateError('transient channel glitch'));
      await Future<void>.delayed(Duration.zero);

      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(f.controller.snapshot.status, StepTrackingStatus.error);
    });
  });

  group('Buffered recovery and acknowledgement safety', () {
    test('persists checkpoint before acknowledging and replays counter readings in sequence', () async {
      final f = _Fixture();
      final t0 = f.currentNow;
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        hasBuffered: true,
        bufferedCount: 2,
        lastBufferedSeq: 2,
      );
      f.sensor.nextDrainResult = BufferedReadingsDrainResult(
        status: BufferedReadingsDrainStatus.ok,
        ownerUserId: _ownerA,
        lastBufferedSequence: 2,
        lastAcknowledgedSequence: 0,
        readings: <BufferedStepReading>[
          _buffered(1, _ownerA, _counterReading(1000, t0, 1000)),
          _buffered(
            2,
            _ownerA,
            _counterReading(1035, t0.add(const Duration(seconds: 15)), 16000),
          ),
        ],
      );
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: true,
            status: BackgroundTrackingStartStatus.alreadyRunning,
            sensorOwnership: StepSensorOwnership.backgroundService,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.ready,
            isReady: true,
          );

      await f.signIn(owner: _ownerA);

      expect(f.controller.snapshot.todaySteps, 35);
      expect(f.sensor.ackHistory, <(String, int)>[(_ownerA, 2)]);
      final ackIndex = f.events.indexOf('ack:$_ownerA:2');
      final lastWriteIndex = f.events.lastIndexOf('checkpoint_write');
      expect(ackIndex, greaterThan(-1));
      expect(lastWriteIndex, greaterThan(-1));
      expect(lastWriteIndex, lessThan(ackIndex));
    });

    test(
      'checkpoint persistence failure retains unacknowledged buffered entries',
      () async {
        final f = _Fixture();
        f.checkpointKv.failWrite = true;
        final t0 = f.currentNow;
        f.sensor.backgroundState = _readyState(
          owner: _ownerA,
          hasBuffered: true,
          bufferedCount: 1,
          lastBufferedSeq: 1,
        );
        f.sensor.nextDrainResult = BufferedReadingsDrainResult(
          status: BufferedReadingsDrainStatus.ok,
          ownerUserId: _ownerA,
          lastBufferedSequence: 1,
          lastAcknowledgedSequence: 0,
          readings: <BufferedStepReading>[
            _buffered(1, _ownerA, _counterReading(1000, t0, 1000)),
          ],
        );

        final observedErrors = <String>[];
        f.controller.addListener(() {
          final msg = f.controller.snapshot.errorMessage;
          if (msg != null) observedErrors.add(msg);
        });

        await f.signIn(owner: _ownerA);

        expect(f.sensor.ackCalls, 0);
        expect(
          observedErrors,
          contains('Could not save step progress locally.'),
        );
      },
    );

    test(
      'ack failure retry does not inflate step count on subsequent recovery',
      () async {
        final f = _Fixture();
        final t0 = f.currentNow;
        f.sensor.throwOnAck = true;
        f.sensor.backgroundState = _readyState(
          owner: _ownerA,
          hasBuffered: true,
          bufferedCount: 2,
          lastBufferedSeq: 2,
        );
        f.sensor.nextDrainResult = BufferedReadingsDrainResult(
          status: BufferedReadingsDrainStatus.ok,
          ownerUserId: _ownerA,
          lastBufferedSequence: 2,
          lastAcknowledgedSequence: 0,
          readings: <BufferedStepReading>[
            _buffered(1, _ownerA, _counterReading(1000, t0, 1000)),
            _buffered(
              2,
              _ownerA,
              _counterReading(1025, t0.add(const Duration(seconds: 5)), 6000),
            ),
          ],
        );
        f.sensor.onStartBackground = (_, _, _, _) async =>
            const BackgroundTrackingStartResult(
              started: true,
              status: BackgroundTrackingStartStatus.alreadyRunning,
              sensorOwnership: StepSensorOwnership.backgroundService,
              activeSensor: StepSensorKind.stepCounter,
              permissionState: StepPermissionState.granted,
              servicePhase: BackgroundServiceStartPhase.ready,
              isReady: true,
            );

        await f.signIn(owner: _ownerA);
        expect(f.controller.snapshot.todaySteps, 25);

        f.sensor.throwOnAck = false;
        await f.controller.refreshCapabilities();

        expect(f.controller.snapshot.todaySteps, 25);
        expect(f.sensor.ackHistory.last, (_ownerA, 2));
      },
    );

    test('rejects batch with invalid detector value, duplicate sequence, or wrong owner without acknowledging', () async {
      final f = _Fixture();
      final t0 = f.currentNow;
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        hasBuffered: true,
        bufferedCount: 2,
        lastBufferedSeq: 2,
      );
      // Malformed detector value (rawValue != 1.0) in entry 2 must reject batch atomically.
      f.sensor.nextDrainResult = BufferedReadingsDrainResult(
        status: BufferedReadingsDrainStatus.ok,
        ownerUserId: _ownerA,
        lastBufferedSequence: 2,
        lastAcknowledgedSequence: 0,
        readings: <BufferedStepReading>[
          _buffered(1, _ownerA, _detectorReading(t0, 1000)),
          _buffered(
            2,
            _ownerA,
            StepSensorReading(
              sensorKind: StepSensorKind.stepDetector,
              rawValue: 4.0,
              timestamp: t0.add(const Duration(seconds: 2)),
              elapsedRealtimeMs: 3000,
            ),
          ),
        ],
      );

      await f.signIn(owner: _ownerA);
      expect(f.controller.snapshot.todaySteps, isNull);
      expect(f.sensor.ackCalls, 0);

      // Duplicate sequence in batch must be rejected atomically.
      f.sensor.nextDrainResult = BufferedReadingsDrainResult(
        status: BufferedReadingsDrainStatus.ok,
        ownerUserId: _ownerA,
        lastBufferedSequence: 2,
        lastAcknowledgedSequence: 0,
        readings: <BufferedStepReading>[
          _buffered(2, _ownerA, _detectorReading(t0, 1000)),
          _buffered(
            2,
            _ownerA,
            _detectorReading(t0.add(const Duration(seconds: 1)), 2000),
          ),
        ],
      );
      await f.controller.refreshCapabilities();
      expect(f.controller.snapshot.todaySteps, isNull);
      expect(f.sensor.ackCalls, 0);

      // Wrong owner entry in batch must be rejected atomically.
      f.sensor.nextDrainResult = BufferedReadingsDrainResult(
        status: BufferedReadingsDrainStatus.ok,
        ownerUserId: _ownerA,
        lastBufferedSequence: 2,
        lastAcknowledgedSequence: 0,
        readings: <BufferedStepReading>[
          _buffered(1, _ownerA, _detectorReading(t0, 1000)),
          _buffered(
            2,
            _ownerB,
            _detectorReading(t0.add(const Duration(seconds: 1)), 2000),
          ),
        ],
      );
      await f.controller.refreshCapabilities();
      expect(f.controller.snapshot.todaySteps, isNull);
      expect(f.sensor.ackCalls, 0);
    });

    test('manual baseline stays authoritative and skips pre-manual buffered readings', () async {
      final f = _Fixture();
      final t0 = f.currentNow;
      final manualTime = t0.add(const Duration(minutes: 10));
      await f.checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: stepsCalendarDate(t0),
          accumulatedSteps: 2500,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: null,
          updatedAt: manualTime,
          pendingSync: false,
          isManualBaseline: true,
          manualBaselineUpdatedAt: manualTime,
        ),
      );
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        hasBuffered: true,
        bufferedCount: 2,
        lastBufferedSeq: 2,
      );
      f.sensor.nextDrainResult = BufferedReadingsDrainResult(
        status: BufferedReadingsDrainStatus.ok,
        ownerUserId: _ownerA,
        lastBufferedSequence: 2,
        lastAcknowledgedSequence: 0,
        readings: <BufferedStepReading>[
          _buffered(
            1,
            _ownerA,
            _counterReading(500, t0.add(const Duration(minutes: 5)), 1000),
          ),
          _buffered(
            2,
            _ownerA,
            _counterReading(550, t0.add(const Duration(minutes: 9)), 2000),
          ),
        ],
      );

      await f.signIn(owner: _ownerA);

      expect(f.controller.snapshot.todaySteps, 2500);
      expect(f.sensor.ackHistory, <(String, int)>[(_ownerA, 2)]);
    });

    test('pending prior-day checkpoint blocks rollover on sign-in without acknowledging buffered readings', () async {
      final f = _Fixture();
      final today = f.currentNow;
      final yesterday = today.subtract(const Duration(days: 1));
      f.stepsRepo.saveRecordFailure = DailyStepsFailureKind.unavailable;
      await f.checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: stepsCalendarDate(yesterday),
          accumulatedSteps: 1200,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 1200,
          lastElapsedRealtimeMs: 5000,
          lastEventTimestamp: yesterday,
          updatedAt: yesterday,
          pendingSync: true,
        ),
      );
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        hasBuffered: true,
        bufferedCount: 1,
        lastBufferedSeq: 1,
      );
      f.sensor.nextDrainResult = BufferedReadingsDrainResult(
        status: BufferedReadingsDrainStatus.ok,
        ownerUserId: _ownerA,
        lastBufferedSequence: 1,
        lastAcknowledgedSequence: 0,
        readings: <BufferedStepReading>[
          _buffered(1, _ownerA, _counterReading(1300, today, 9000)),
        ],
      );

      await f.signIn(owner: _ownerA);

      expect(f.controller.snapshot.isRolloverBlocked, isTrue);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.controller.snapshot.isListening, isFalse);
      expect(f.sensor.ackCalls, 0);
      expect(f.sensor.stopBackgroundCalls, 0);
    });

    test('pending prior-day checkpoint with empty buffer stops owner service on sign-in and resumes after sync succeeds', () async {
      final f = _Fixture();
      final today = f.currentNow;
      final yesterday = today.subtract(const Duration(days: 1));
      f.stepsRepo.saveRecordFailure = DailyStepsFailureKind.unavailable;
      await f.checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: stepsCalendarDate(yesterday),
          accumulatedSteps: 1200,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 1200,
          lastElapsedRealtimeMs: 5000,
          lastEventTimestamp: yesterday,
          updatedAt: yesterday,
          pendingSync: true,
        ),
      );
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        hasBuffered: false,
      );

      await f.signIn(owner: _ownerA);

      expect(f.controller.snapshot.isRolloverBlocked, isTrue);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.controller.snapshot.isListening, isFalse);
      expect(f.controller.snapshot.pendingPriorDaySteps, 1200);
      expect(f.controller.snapshot.errorMessage, contains('1200'));
      expect(f.sensor.stopBackgroundOwners, <String?>[_ownerA]);
      expect(f.sensor.stopBackgroundForceFlags, <bool>[false]);

      f.stepsRepo.saveRecordFailure = null;
      await f.controller.refreshCapabilities();

      expect(f.controller.snapshot.isRolloverBlocked, isFalse);
      expect(f.controller.snapshot.isListening, isTrue);
      expect(f.stepsRepo.saveForDateCalls, greaterThanOrEqualTo(1));
    });

    test('pending prior-day checkpoint on sign-in never stops another active native owner', () async {
      final f = _Fixture();
      final today = f.currentNow;
      final yesterday = today.subtract(const Duration(days: 1));
      f.stepsRepo.saveRecordFailure = DailyStepsFailureKind.unavailable;
      await f.checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: stepsCalendarDate(yesterday),
          accumulatedSteps: 1200,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 1200,
          lastElapsedRealtimeMs: 5000,
          lastEventTimestamp: yesterday,
          updatedAt: yesterday,
          pendingSync: true,
        ),
      );
      f.sensor.backgroundState = _readyState(
        owner: _ownerB,
        hasBuffered: false,
      );

      await f.signIn(owner: _ownerA);

      expect(f.controller.snapshot.isRolloverBlocked, isTrue);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.sensor.stopBackgroundCalls, 0);
      expect(f.sensor.clearOwnerCalls, 0);
    });

    test('owner switch during drain never mutates new owner checkpoint or acknowledges old owner', () async {
      final f = _Fixture();
      final drainEntered = Completer<void>();
      final drainGate = Completer<BufferedReadingsDrainResult>();
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        hasBuffered: true,
        bufferedCount: 1,
        lastBufferedSeq: 1,
      );
      f.sensor.onDrainBuffered = (_) {
        if (!drainEntered.isCompleted) drainEntered.complete();
        return drainGate.future;
      };

      final signInA = f.signIn(owner: _ownerA, generation: 1);
      await drainEntered.future;

      await f.signIn(owner: _ownerB, generation: 2);
      drainGate.complete(
        BufferedReadingsDrainResult(
          status: BufferedReadingsDrainStatus.ok,
          ownerUserId: _ownerA,
          lastBufferedSequence: 1,
          lastAcknowledgedSequence: 0,
          readings: <BufferedStepReading>[
            _buffered(1, _ownerA, _counterReading(2000, f.currentNow, 5000)),
          ],
        ),
      );
      await signInA;

      expect(f.controller.snapshot.ownerUserId, _ownerB);
      expect(f.controller.snapshot.todaySteps, isNull);
      expect(f.sensor.ackCalls, 0);
    });

    test(
      'coalesces concurrent recovery requests on resume and refresh',
      () async {
        final f = _Fixture();
        final drainEntered = Completer<void>();
        final drainGate = Completer<BufferedReadingsDrainResult>();
        f.sensor.backgroundState = _readyState(
          owner: _ownerA,
          hasBuffered: true,
          bufferedCount: 1,
          lastBufferedSeq: 1,
        );
        f.sensor.onDrainBuffered = (_) {
          if (!drainEntered.isCompleted) drainEntered.complete();
          return drainGate.future;
        };

        final first = f.signIn(owner: _ownerA);
        await drainEntered.future;
        final second = f.controller.refreshCapabilities();
        await Future<void>.delayed(const Duration(milliseconds: 5));

        drainGate.complete(
          BufferedReadingsDrainResult(
            status: BufferedReadingsDrainStatus.ok,
            ownerUserId: _ownerA,
            lastBufferedSequence: 1,
            lastAcknowledgedSequence: 0,
            readings: <BufferedStepReading>[
              _buffered(1, _ownerA, _detectorReading(f.currentNow, 1000)),
            ],
          ),
        );
        await Future.wait(<Future<void>>[first, second]);

        expect(f.sensor.drainCalls, 1);
        expect(f.controller.snapshot.todaySteps, 1);
      },
    );
  });

  group('Account isolation and notification coordination', () {
    test('sign-out clears active owner background state and ignores late operations', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(owner: _ownerA);
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: true,
            status: BackgroundTrackingStartStatus.alreadyRunning,
            sensorOwnership: StepSensorOwnership.backgroundService,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.ready,
            isReady: true,
          );
      await f.signIn(owner: _ownerA);

      await f.controller.syncWithAuthSession(
        status: AuthSessionStatus.unauthenticated,
        userId: null,
        generation: 2,
      );

      expect(f.controller.snapshot.ownerUserId, isNull);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.sensor.clearOwnerTargets, contains(_ownerA));
    });

    test('StepNotificationCoordinator keeps notification alive on transient error while background service owns it and on dispose', () async {
      final f = _Fixture();
      final notifService = _FakeNotificationService();
      final coordinator = StepNotificationCoordinator(
        tracker: f.controller,
        notificationService: notifService,
      );

      f.sensor.backgroundState = _readyState(owner: _ownerA);
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: true,
            status: BackgroundTrackingStartStatus.alreadyRunning,
            sensorOwnership: StepSensorOwnership.backgroundService,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.ready,
            isReady: true,
          );
      await f.signIn(owner: _ownerA);
      await coordinator.waitForPendingUpdates();
      final cancelsBeforeError = notifService.cancelCalls;

      f.sensor.emitStreamError(StateError('transient'));
      await Future<void>.delayed(Duration.zero);
      await coordinator.waitForPendingUpdates();

      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(notifService.cancelCalls, cancelsBeforeError);

      coordinator.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(notifService.cancelCalls, cancelsBeforeError);
    });
  });

  group('Boot-restored cold-start reconciliation', () {
    test('Case A: adopts same-owner boot-restored service without duplicate start, drains after checkpoint save, refreshes notification, and syncs eligibility', () async {
      final f = _Fixture();
      final t0 = f.currentNow;
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        hasBuffered: true,
        bufferedCount: 2,
        lastBufferedSeq: 2,
        restoredFromBoot: true,
        lastBootRestoreStatus: BootRestoreStatus.started,
      );
      f.sensor.nextDrainResult = BufferedReadingsDrainResult(
        status: BufferedReadingsDrainStatus.ok,
        ownerUserId: _ownerA,
        lastBufferedSequence: 2,
        lastAcknowledgedSequence: 0,
        readings: <BufferedStepReading>[
          _buffered(1, _ownerA, _counterReading(1000, t0, 1000)),
          _buffered(
            2,
            _ownerA,
            _counterReading(1250, t0.add(const Duration(seconds: 30)), 31000),
          ),
        ],
      );
      f.events.clear();

      await f.signIn(owner: _ownerA);

      expect(f.sensor.startBackgroundCalls, 0);
      expect(f.sensor.drainCalls, 1);
      expect(f.sensor.ackCalls, 1);
      expect(f.sensor.ackHistory, <(String, int)>[(_ownerA, 2)]);
      final checkpointIdx = f.events.indexOf('checkpoint_write');
      final ackIdx = f.events.indexOf('ack:$_ownerA:2');
      expect(checkpointIdx, greaterThanOrEqualTo(0));
      expect(ackIdx, greaterThan(checkpointIdx));
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(f.controller.snapshot.todaySteps, 250);
      expect(f.sensor.updateNotificationCalls, greaterThanOrEqualTo(1));
      expect(f.sensor.notificationUpdates.last.$3, '250 steps · Est. 0.18 km');
      expect(f.sensor.syncBootRestoreCalls, greaterThanOrEqualTo(1));
      expect(f.sensor.syncBootRestoreHistory.last.ownerUserId, _ownerA);
      expect(f.sensor.syncBootRestoreHistory.last.trackingEnabled, isTrue);
      expect(
        f.sensor.syncBootRestoreHistory.last.hasPendingPriorDayBlock,
        isFalse,
      );
    });

    test('Case A: pushes neutral fallback notification when adopted boot-restored service has no validated steps today', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        restoredFromBoot: true,
        lastBootRestoreStatus: BootRestoreStatus.started,
      );

      await f.signIn(owner: _ownerA);

      expect(f.sensor.startBackgroundCalls, 0);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(f.controller.snapshot.todaySteps, isNull);
      expect(f.sensor.updateNotificationCalls, greaterThanOrEqualTo(1));
      expect(
        f.sensor.notificationUpdates.last.$3,
        StepNotificationPayload.fallbackBody,
      );
    });

    test('Case A: pending prior-day rollover prevents adoption and marks boot eligibility blocked without draining', () async {
      final f = _Fixture();
      final today = f.currentNow;
      final yesterday = today.subtract(const Duration(days: 1));
      f.stepsRepo.saveRecordFailure = DailyStepsFailureKind.unavailable;
      await f.checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: stepsCalendarDate(yesterday),
          accumulatedSteps: 1200,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 1200,
          lastElapsedRealtimeMs: 5000,
          lastEventTimestamp: yesterday,
          updatedAt: yesterday,
          pendingSync: true,
        ),
      );
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        hasBuffered: true,
        bufferedCount: 1,
        lastBufferedSeq: 1,
        restoredFromBoot: true,
      );

      await f.signIn(owner: _ownerA);

      expect(f.controller.snapshot.isRolloverBlocked, isTrue);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.sensor.startBackgroundCalls, 0);
      expect(f.sensor.drainCalls, 0);
      expect(f.sensor.ackCalls, 0);
      expect(f.sensor.stopBackgroundCalls, 0);
      expect(f.sensor.syncBootRestoreHistory.last.trackingEnabled, isTrue);
      expect(
        f.sensor.syncBootRestoreHistory.last.hasPendingPriorDayBlock,
        isTrue,
      );
    });

    test('Case B: signed-out cold start stops stale boot-restored service and clears eligibility without draining or acknowledging', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        hasBuffered: true,
        bufferedCount: 3,
        lastBufferedSeq: 3,
        restoredFromBoot: true,
      );

      await f.controller.syncWithAuthSession(
        status: AuthSessionStatus.unauthenticated,
        userId: null,
        generation: 1,
      );

      expect(f.sensor.stopBackgroundOwners, <String?>[_ownerA]);
      expect(f.sensor.stopBackgroundForceFlags, <bool>[false]);
      expect(f.sensor.clearBootRestoreTargets, <String>[_ownerA]);
      expect(f.sensor.drainCalls, 0);
      expect(f.sensor.ackCalls, 0);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
    });

    test('Case B: different-owner sign-in stops stale owner A service and clears A eligibility without draining A readings', () async {
      final f = _Fixture(initialEnabled: false);
      await f.prefsStore.setEnabled(ownerUserId: _ownerB, enabled: false);
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        hasBuffered: true,
        bufferedCount: 2,
        lastBufferedSeq: 2,
        restoredFromBoot: true,
      );

      await f.signIn(owner: _ownerB, generation: 1);

      expect(f.sensor.stopBackgroundOwners, contains(_ownerA));
      expect(f.sensor.clearBootRestoreTargets, contains(_ownerA));
      expect(f.sensor.drainCalls, 0);
      expect(f.sensor.ackCalls, 0);
      expect(f.controller.snapshot.ownerUserId, _ownerB);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
    });

    test('Case C: bootRestorePending retries start at most once per auth generation when eligible', () async {
      final f = _Fixture();
      f.sensor.backgroundState = const BackgroundTrackingState(
        isServiceRunning: false,
        isTrackingEnabled: true,
        isListening: false,
        activeOwnerUserId: _ownerA,
        sensorOwnership: StepSensorOwnership.stopped,
        activeSensor: StepSensorKind.none,
        hasBufferedReadings: false,
        bufferedReadingCount: 0,
        lastBufferedSequence: 0,
        lastAcknowledgedSequence: 0,
        bootRestorePending: true,
        lastBootRestoreStatus: BootRestoreStatus.startNotAllowed,
      );
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: false,
            status: BackgroundTrackingStartStatus.startNotAllowed,
            sensorOwnership: StepSensorOwnership.foregroundActivity,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.failed,
            isReady: false,
          );

      await f.signIn(owner: _ownerA, generation: 1);
      expect(f.sensor.startBackgroundCalls, 1);

      await f.signIn(owner: _ownerA, generation: 1);
      expect(f.sensor.startBackgroundCalls, 1);
    });

    test('Case C: bootRestorePending does not retry when disabled, permission denied, or rollover-blocked', () async {
      // Disabled
      final fDisabled = _Fixture(initialEnabled: false);
      fDisabled.sensor.backgroundState = const BackgroundTrackingState(
        isServiceRunning: false,
        isTrackingEnabled: false,
        isListening: false,
        activeOwnerUserId: _ownerA,
        sensorOwnership: StepSensorOwnership.stopped,
        activeSensor: StepSensorKind.none,
        hasBufferedReadings: false,
        bufferedReadingCount: 0,
        lastBufferedSequence: 0,
        lastAcknowledgedSequence: 0,
        bootRestorePending: true,
      );
      await fDisabled.signIn(owner: _ownerA, generation: 1);
      expect(fDisabled.sensor.startBackgroundCalls, 0);
      expect(fDisabled.sensor.clearBootRestoreTargets, contains(_ownerA));

      // Permission denied
      final fDenied = _Fixture();
      fDenied.sensor.permission = StepPermissionState.denied;
      fDenied.sensor.backgroundState = const BackgroundTrackingState(
        isServiceRunning: false,
        isTrackingEnabled: true,
        isListening: false,
        activeOwnerUserId: _ownerA,
        sensorOwnership: StepSensorOwnership.stopped,
        activeSensor: StepSensorKind.none,
        hasBufferedReadings: false,
        bufferedReadingCount: 0,
        lastBufferedSequence: 0,
        lastAcknowledgedSequence: 0,
        bootRestorePending: true,
      );
      await fDenied.signIn(owner: _ownerA, generation: 1);
      expect(fDenied.sensor.startBackgroundCalls, 0);
      expect(fDenied.sensor.clearBootRestoreTargets, contains(_ownerA));

      // Rollover blocked
      final fBlocked = _Fixture();
      final yesterday = fBlocked.currentNow.subtract(const Duration(days: 1));
      fBlocked.stepsRepo.saveRecordFailure = DailyStepsFailureKind.unavailable;
      await fBlocked.checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: stepsCalendarDate(yesterday),
          accumulatedSteps: 500,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 500,
          lastElapsedRealtimeMs: 2000,
          lastEventTimestamp: yesterday,
          updatedAt: yesterday,
          pendingSync: true,
        ),
      );
      fBlocked.sensor.backgroundState = const BackgroundTrackingState(
        isServiceRunning: false,
        isTrackingEnabled: true,
        isListening: false,
        activeOwnerUserId: _ownerA,
        sensorOwnership: StepSensorOwnership.stopped,
        activeSensor: StepSensorKind.none,
        hasBufferedReadings: false,
        bufferedReadingCount: 0,
        lastBufferedSequence: 0,
        lastAcknowledgedSequence: 0,
        bootRestorePending: true,
      );
      await fBlocked.signIn(owner: _ownerA, generation: 1);
      expect(fBlocked.sensor.startBackgroundCalls, 0);
      expect(
        fBlocked.sensor.syncBootRestoreHistory.last.hasPendingPriorDayBlock,
        isTrue,
      );
    });

    test(
      'disable clears boot-restore eligibility while dispose does not clear it',
      () async {
        final f = _Fixture();
        f.sensor.backgroundState = _readyState(
          owner: _ownerA,
          restoredFromBoot: true,
        );
        await f.signIn(owner: _ownerA);
        final clearsBeforeDispose = f.sensor.clearBootRestoreCalls;

        f.controller.dispose();
        await Future<void>.delayed(Duration.zero);
        expect(f.sensor.clearBootRestoreCalls, clearsBeforeDispose);

        final f2 = _Fixture();
        f2.sensor.backgroundState = _readyState(
          owner: _ownerA,
          restoredFromBoot: true,
        );
        await f2.signIn(owner: _ownerA);
        await f2.controller.disable();
        expect(f2.sensor.clearBootRestoreTargets, contains(_ownerA));
      },
    );

    test('account switch during cold-start reconciliation ignores stale response and protects new owner', () async {
      final f = _Fixture(initialEnabled: false);
      await f.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      await f.prefsStore.setEnabled(ownerUserId: _ownerB, enabled: false);

      final stateEntered = Completer<void>();
      final stateGate = Completer<BackgroundTrackingState>();
      var calls = 0;
      f.sensor.onGetBackgroundState = () async {
        calls++;
        if (calls == 1) {
          if (!stateEntered.isCompleted) stateEntered.complete();
          return stateGate.future;
        }
        return const BackgroundTrackingState.inactive();
      };

      final signInA = f.signIn(owner: _ownerA, generation: 1);
      await stateEntered.future;

      await f.signIn(owner: _ownerB, generation: 2);
      stateGate.complete(_readyState(owner: _ownerA, restoredFromBoot: true));
      await signInA;

      expect(f.controller.snapshot.ownerUserId, _ownerB);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.sensor.drainCalls, 0);
      expect(f.sensor.ackCalls, 0);
    });

    test(
      'disposal during cold-start reconciliation exits without throwing',
      () async {
        final f = _Fixture();
        final entered = Completer<void>();
        final gate = Completer<BackgroundTrackingState>();
        f.sensor.onGetBackgroundState = () async {
          if (!entered.isCompleted) entered.complete();
          return gate.future;
        };

        final signInFuture = f.signIn(owner: _ownerA);
        await entered.future;
        f.controller.dispose();
        gate.complete(_readyState(owner: _ownerA, restoredFromBoot: true));
        await signInFuture;

        expect(f.sensor.drainCalls, 0);
        expect(f.sensor.clearBootRestoreCalls, 0);
      },
    );

    test('boot-restore sync and clear channel failures do not disable active tracking', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        restoredFromBoot: true,
      );
      f.sensor.onSyncBootRestore = ({
        required ownerUserId,
        required trackingEnabled,
        required hasPendingPriorDayBlock,
        lastKnownStepDate,
      }) async => throw StateError('sync unavailable');
      f.sensor.onClearBootRestore = (_) async =>
          throw StateError('clear unavailable');

      await f.signIn(owner: _ownerA);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(f.controller.snapshot.isEnabled, isTrue);

      await f.controller.disable();
      expect(f.controller.snapshot.isEnabled, isFalse);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
    });

    test('disable during in-flight startBackgroundTracking cannot reactivate tracking and stops stale start', () async {
      final f = _Fixture();
      final startEntered = Completer<void>();
      final startGate = Completer<BackgroundTrackingStartResult>();
      f.sensor.onStartBackground = (_, _, _, _) async {
        if (!startEntered.isCompleted) startEntered.complete();
        return startGate.future;
      };

      final signInFuture = f.signIn(owner: _ownerA, generation: 1);
      await startEntered.future;

      await f.controller.disable();
      expect(f.controller.snapshot.isEnabled, isFalse);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.sensor.clearBootRestoreTargets, contains(_ownerA));
      final stopsAfterDisable = f.sensor.stopBackgroundCalls;

      // Late resolution of the superseded start call must not reactivate
      // tracking and must issue an owner-scoped cleanup stop.
      startGate.complete(
        const BackgroundTrackingStartResult(
          started: true,
          status: BackgroundTrackingStartStatus.started,
          sensorOwnership: StepSensorOwnership.backgroundService,
          activeSensor: StepSensorKind.stepCounter,
          permissionState: StepPermissionState.granted,
          servicePhase: BackgroundServiceStartPhase.ready,
          isReady: true,
        ),
      );
      await signInFuture;
      await Future<void>.delayed(Duration.zero);

      expect(f.controller.snapshot.isEnabled, isFalse);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.sensor.stopBackgroundCalls, greaterThan(stopsAfterDisable));
      expect(f.sensor.stopBackgroundOwners.last, _ownerA);
    });

    test('disable then explicit re-enable while stale start is in flight keeps newer session active', () async {
      final f = _Fixture();
      final firstStartEntered = Completer<void>();
      final firstStartGate = Completer<BackgroundTrackingStartResult>();
      var startAttempt = 0;
      f.sensor.onStartBackground = (owner, _, _, _) async {
        startAttempt++;
        if (startAttempt == 1) {
          if (!firstStartEntered.isCompleted) firstStartEntered.complete();
          return firstStartGate.future;
        }
        f.sensor.backgroundState = _readyState(owner: owner);
        return const BackgroundTrackingStartResult(
          started: true,
          status: BackgroundTrackingStartStatus.started,
          sensorOwnership: StepSensorOwnership.backgroundService,
          activeSensor: StepSensorKind.stepCounter,
          permissionState: StepPermissionState.granted,
          servicePhase: BackgroundServiceStartPhase.ready,
          isReady: true,
        );
      };

      final initialSignIn = f.signIn(owner: _ownerA, generation: 1);
      await firstStartEntered.future;

      await f.controller.disable();
      await f.controller.enable();

      expect(f.controller.snapshot.isEnabled, isTrue);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      final stopsAfterReEnable = f.sensor.stopBackgroundCalls;

      // Completing the stale first start must NOT stop the newly enabled session.
      firstStartGate.complete(
        const BackgroundTrackingStartResult(
          started: true,
          status: BackgroundTrackingStartStatus.started,
          sensorOwnership: StepSensorOwnership.backgroundService,
          activeSensor: StepSensorKind.stepCounter,
          permissionState: StepPermissionState.granted,
          servicePhase: BackgroundServiceStartPhase.ready,
          isReady: true,
        ),
      );
      await initialSignIn;
      await Future<void>.delayed(Duration.zero);

      expect(f.controller.snapshot.isEnabled, isTrue);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(f.sensor.stopBackgroundCalls, stopsAfterReEnable);
      expect(f.sensor.backgroundState.activeOwnerUserId, _ownerA);
    });

    test('permission revocation during boot-restored startListening stops background and clears boot-restore eligibility', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(
        owner: _ownerA,
        restoredFromBoot: true,
      );
      f.sensor.onStartListening = () async => const StepSensorStartResult(
        started: false,
        status: StepTrackingStatus.permissionRequired,
        activeSensor: StepSensorKind.none,
        permissionState: StepPermissionState.denied,
      );

      await f.signIn(owner: _ownerA, generation: 1);

      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.controller.snapshot.isListening, isFalse);
      expect(
        f.controller.snapshot.status,
        StepTrackingStatus.permissionRequired,
      );
      expect(f.sensor.stopBackgroundOwners, contains(_ownerA));
      expect(f.sensor.clearBootRestoreTargets, contains(_ownerA));
      expect(
        f.sensor.syncBootRestoreHistory.any((entry) => entry.trackingEnabled),
        isFalse,
      );
    });

    test('permission revocation during Case C pending-restore retry clears boot-restore eligibility', () async {
      final f = _Fixture();
      f.sensor.backgroundState = const BackgroundTrackingState(
        isServiceRunning: false,
        isTrackingEnabled: true,
        isListening: false,
        activeOwnerUserId: _ownerA,
        sensorOwnership: StepSensorOwnership.stopped,
        activeSensor: StepSensorKind.none,
        hasBufferedReadings: false,
        bufferedReadingCount: 0,
        lastBufferedSequence: 0,
        lastAcknowledgedSequence: 0,
        bootRestorePending: true,
        lastBootRestoreStatus: BootRestoreStatus.startNotAllowed,
      );
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: false,
            status: BackgroundTrackingStartStatus.permissionDenied,
            sensorOwnership: StepSensorOwnership.stopped,
            activeSensor: StepSensorKind.none,
            permissionState: StepPermissionState.denied,
          );

      await f.signIn(owner: _ownerA, generation: 1);

      expect(f.sensor.startBackgroundCalls, 1);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(
        f.controller.snapshot.status,
        StepTrackingStatus.permissionRequired,
      );
      expect(f.sensor.stopBackgroundOwners, contains(_ownerA));
      expect(f.sensor.clearBootRestoreTargets, contains(_ownerA));
    });

    test('transient native channel errors during cold-start reconciliation do not clear valid boot-restore eligibility', () async {
      // 1) getBackgroundTrackingState throws transiently.
      final fStateErr = _Fixture();
      fStateErr.sensor.onGetBackgroundState = () async =>
          throw StateError('transient state channel error');
      await fStateErr.signIn(owner: _ownerA, generation: 1);
      expect(fStateErr.sensor.clearBootRestoreCalls, 0);

      // 2) checkPermission returns unknown transiently (not denied).
      final fUnknownPerm = _Fixture();
      fUnknownPerm.sensor.onCheckPermission = () async =>
          StepPermissionState.unknown;
      await fUnknownPerm.signIn(owner: _ownerA, generation: 1);
      expect(fUnknownPerm.sensor.clearBootRestoreCalls, 0);

      // 3) getCapabilities throws transiently.
      final fCapErr = _Fixture();
      fCapErr.sensor.onGetCapabilities = () async =>
          throw StateError('transient capabilities channel error');
      await fCapErr.signIn(owner: _ownerA, generation: 1);
      expect(fCapErr.sensor.clearBootRestoreCalls, 0);
    });

    test('sign-out during cold-start reconciliation discards stale native response and blocks drain/ack', () async {
      final f = _Fixture();
      final stateEntered = Completer<void>();
      final stateGate = Completer<BackgroundTrackingState>();
      var calls = 0;
      f.sensor.onGetBackgroundState = () async {
        calls++;
        if (calls == 1) {
          if (!stateEntered.isCompleted) stateEntered.complete();
          return stateGate.future;
        }
        return const BackgroundTrackingState.inactive();
      };

      final signInFuture = f.signIn(owner: _ownerA, generation: 1);
      await stateEntered.future;

      await f.controller.syncWithAuthSession(
        status: AuthSessionStatus.unauthenticated,
        userId: null,
        generation: 2,
      );

      stateGate.complete(
        _readyState(
          owner: _ownerA,
          restoredFromBoot: true,
          hasBuffered: true,
          bufferedCount: 2,
          lastBufferedSeq: 2,
        ),
      );
      await signInFuture;

      expect(f.controller.snapshot.ownerUserId, isNull);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isFalse);
      expect(f.sensor.drainCalls, 0);
      expect(f.sensor.ackCalls, 0);
      expect(f.sensor.clearBootRestoreTargets, contains(_ownerA));
    });

    test('stale Owner A startBackgroundTracking resolving after Owner B sign-in cannot stop or mutate Owner B session', () async {
      final f = _Fixture(initialEnabled: false);
      await f.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      await f.prefsStore.setEnabled(ownerUserId: _ownerB, enabled: true);

      final ownerAStartEntered = Completer<void>();
      final ownerAStartGate = Completer<BackgroundTrackingStartResult>();
      f.sensor.onStartBackground = (owner, _, _, _) async {
        if (owner == _ownerA) {
          if (!ownerAStartEntered.isCompleted) ownerAStartEntered.complete();
          return ownerAStartGate.future;
        }
        f.sensor.backgroundState = _readyState(owner: owner);
        return const BackgroundTrackingStartResult(
          started: true,
          status: BackgroundTrackingStartStatus.started,
          sensorOwnership: StepSensorOwnership.backgroundService,
          activeSensor: StepSensorKind.stepCounter,
          permissionState: StepPermissionState.granted,
          servicePhase: BackgroundServiceStartPhase.ready,
          isReady: true,
        );
      };

      final signInA = f.signIn(owner: _ownerA, generation: 1);
      await ownerAStartEntered.future;

      await f.signIn(owner: _ownerB, generation: 2);
      expect(f.controller.snapshot.ownerUserId, _ownerB);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);

      ownerAStartGate.complete(
        const BackgroundTrackingStartResult(
          started: true,
          status: BackgroundTrackingStartStatus.started,
          sensorOwnership: StepSensorOwnership.backgroundService,
          activeSensor: StepSensorKind.stepCounter,
          permissionState: StepPermissionState.granted,
          servicePhase: BackgroundServiceStartPhase.ready,
          isReady: true,
        ),
      );
      await signInA;
      await Future<void>.delayed(Duration.zero);

      expect(f.controller.snapshot.ownerUserId, _ownerB);
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(f.sensor.stopBackgroundOwners, isNot(contains(_ownerB)));
      expect(f.sensor.backgroundState.activeOwnerUserId, _ownerB);
    });
  });

  group('Background notification live update serialization', () {
    test('serializes background notification calls, coalesces rapid emissions to latest step count, and avoids out-of-order completion bugs', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(owner: _ownerA);
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: true,
            status: BackgroundTrackingStartStatus.alreadyRunning,
            sensorOwnership: StepSensorOwnership.backgroundService,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.ready,
            isReady: true,
          );

      final t0 = f.currentNow;
      await f.signIn(owner: _ownerA);
      f.sensor.emitLive(_counterReading(1000, t0, 1000));
      await f.controller.waitForPendingReadings();
      await f.controller.waitForPendingBackgroundNotifications();
      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);

      final firstEntered = Completer<void>();
      final firstGate = Completer<BackgroundNotificationUpdateResult>();
      var inFlightCalls = 0;
      var maxConcurrentCalls = 0;
      var callIndex = 0;

      f.sensor.onUpdateBackgroundNotification =
          ({required ownerUserId, required title, required body}) async {
            callIndex++;
            inFlightCalls++;
            if (inFlightCalls > maxConcurrentCalls) {
              maxConcurrentCalls = inFlightCalls;
            }
            try {
              if (callIndex == 1) {
                if (!firstEntered.isCompleted) firstEntered.complete();
                return await firstGate.future;
              }
              return const BackgroundNotificationUpdateResult(
                updated: true,
                deduplicated: false,
                notificationsEnabled: true,
                status: BackgroundNotificationUpdateStatus.ok,
              );
            } finally {
              inFlightCalls--;
            }
          };

      f.sensor.notificationUpdates.clear();
      // First step delta starts the single-flight dispatch.
      f.sensor.emitLive(
        _counterReading(1010, t0.add(const Duration(seconds: 2)), 3000),
      );
      await f.controller.waitForPendingReadings();
      await firstEntered.future;

      // Rapid updates while the first channel call is in flight coalesce in place.
      f.sensor.emitLive(
        _counterReading(1015, t0.add(const Duration(seconds: 3)), 4000),
      );
      f.sensor.emitLive(
        _counterReading(1025, t0.add(const Duration(seconds: 4)), 5000),
      );
      f.sensor.emitLive(
        _counterReading(1040, t0.add(const Duration(seconds: 5)), 6000),
      );
      await f.controller.waitForPendingReadings();

      expect(maxConcurrentCalls, 1);
      expect(
        f.sensor.notificationUpdates.map((entry) => entry.$3).toList(),
        <String>['10 steps · Est. 0.01 km'],
      );

      firstGate.complete(
        const BackgroundNotificationUpdateResult(
          updated: true,
          deduplicated: false,
          notificationsEnabled: true,
          status: BackgroundNotificationUpdateStatus.ok,
        ),
      );
      await f.controller.waitForPendingBackgroundNotifications();

      expect(maxConcurrentCalls, 1);
      expect(
        f.sensor.notificationUpdates.map((entry) => entry.$3).toList(),
        <String>['10 steps · Est. 0.01 km', '40 steps · Est. 0.03 km'],
      );
    });

    test('clears deduplication state on transient notActive or error so subsequent retry or update is never suppressed', () async {
      final f = _Fixture();
      f.sensor.backgroundState = _readyState(owner: _ownerA);
      f.sensor.onStartBackground = (_, _, _, _) async =>
          const BackgroundTrackingStartResult(
            started: true,
            status: BackgroundTrackingStartStatus.alreadyRunning,
            sensorOwnership: StepSensorOwnership.backgroundService,
            activeSensor: StepSensorKind.stepCounter,
            permissionState: StepPermissionState.granted,
            servicePhase: BackgroundServiceStartPhase.ready,
            isReady: true,
          );

      final t0 = f.currentNow;
      await f.signIn(owner: _ownerA);
      f.sensor.emitLive(_counterReading(200, t0, 1000));
      await f.controller.waitForPendingReadings();
      await f.controller.waitForPendingBackgroundNotifications();

      var failNextUpdate = true;
      f.sensor.onUpdateBackgroundNotification =
          ({required ownerUserId, required title, required body}) async {
            if (failNextUpdate) {
              return const BackgroundNotificationUpdateResult.notActive();
            }
            return const BackgroundNotificationUpdateResult(
              updated: true,
              deduplicated: false,
              notificationsEnabled: true,
              status: BackgroundNotificationUpdateStatus.ok,
            );
          };

      f.sensor.notificationUpdates.clear();

      // Emit steps -> triggers failed notActive result, which must NOT lock dedup to "12 steps · Est. 0.01 km".
      f.sensor.emitLive(
        _counterReading(212, t0.add(const Duration(seconds: 2)), 3000),
      );
      await f.controller.waitForPendingReadings();
      await f.controller.waitForPendingBackgroundNotifications();
      expect(
        f.sensor.notificationUpdates.map((entry) => entry.$3).toList(),
        <String>['12 steps · Est. 0.01 km'],
      );

      // Even with the same step count (12), next sync retries because failure cleared dedup.
      failNextUpdate = false;
      await f.controller.handleAppLifecycleState(AppLifecycleState.resumed);
      await f.controller.waitForPendingBackgroundNotifications();
      expect(
        f.sensor.notificationUpdates.map((entry) => entry.$3).toList(),
        <String>['12 steps · Est. 0.01 km', '12 steps · Est. 0.01 km'],
      );

      // A subsequent resume with the same confirmed notification emits no duplicate.
      await f.controller.handleAppLifecycleState(AppLifecycleState.resumed);
      await f.controller.waitForPendingBackgroundNotifications();
      expect(
        f.sensor.notificationUpdates.map((entry) => entry.$3).toList(),
        <String>['12 steps · Est. 0.01 km', '12 steps · Est. 0.01 km'],
      );

      // Subsequent step increment also dispatches normally.
      f.sensor.emitLive(
        _counterReading(218, t0.add(const Duration(seconds: 4)), 5000),
      );
      await f.controller.waitForPendingReadings();
      await f.controller.waitForPendingBackgroundNotifications();
      expect(f.sensor.notificationUpdates.last.$3, '18 steps · Est. 0.01 km');
    });

    test('steps arriving during readiness polling trigger a background notification refresh with the latest count', () async {
      final f = _Fixture();
      final t0 = f.currentNow;
      final pollEntered = Completer<void>();
      final pollGate = Completer<void>();

      f.sensor.onGetBackgroundState = () async {
        if (f.sensor.startBackgroundCalls == 0) {
          return _dispatchedState(_ownerA);
        }
        if (!pollEntered.isCompleted) {
          pollEntered.complete();
          await pollGate.future;
        }
        f.sensor.backgroundState = _readyState(owner: _ownerA);
        return f.sensor.backgroundState;
      };

      final signInFuture = f.signIn(owner: _ownerA);
      await pollEntered.future;

      // Accumulate steps while readiness polling is waiting (after startBackgroundTracking
      // already captured the stale fallback payload and after live stream subscription).
      f.sensor.emitLive(_counterReading(500, t0, 1000));
      f.sensor.emitLive(
        _counterReading(533, t0.add(const Duration(seconds: 3)), 4000),
      );
      await f.controller.waitForPendingReadings();

      pollGate.complete();
      await signInFuture;
      await f.controller.waitForPendingBackgroundNotifications();

      expect(f.controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(f.controller.snapshot.todaySteps, 33);
      expect(
        f.sensor.notificationUpdates.map((entry) => entry.$3),
        contains('33 steps · Est. 0.02 km'),
      );
    });
  });
}
