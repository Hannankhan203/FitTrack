import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/pending_step_sync_batch.dart';
import 'package:fittrack/features/steps/domain/step_checkpoint_store.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_daily_steps_repository.dart';

const _ownerA = fakeStepsOwner;
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

class _MemCheckpointKv implements StepCheckpointKeyValueStore {
  _MemCheckpointKv({required this.events});

  final List<String> events;
  final Map<String, String> values = <String, String>{};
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
    events.add('checkpoint_remove');
    values.remove(key);
    return true;
  }
}

class _MemQueueKv implements StepSyncQueueKeyValueStore {
  _MemQueueKv({required this.events});

  final List<String> events;
  final Map<String, String> values = <String, String>{};
  bool failWrite = false;

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    events.add('queue_write');
    if (failWrite) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    events.add('queue_remove');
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

/// Owner-isolated durable native spool simulator backed by per-owner lists so
/// readings persist across controller recreations, sign-outs, and reboots until
/// explicitly acknowledged.
class _SimulatedDurableSpoolSensorSource implements StepSensorSource {
  _SimulatedDurableSpoolSensorSource({
    required this.events,
    StepSensorCapabilities? capabilities,
  }) : capabilities =
           capabilities ??
           const StepSensorCapabilities(
             isSupported: true,
             hasStepCounter: true,
             hasStepDetector: true,
             preferredSensor: StepSensorKind.stepCounter,
           );

  final List<String> events;
  final StreamController<StepSensorReading> _stream =
      StreamController<StepSensorReading>.broadcast();

  StepSensorCapabilities capabilities;
  StepPermissionState permission = StepPermissionState.granted;

  final Map<String, List<BufferedStepReading>> _spools =
      <String, List<BufferedStepReading>>{};
  final Map<String, int> _lastSeq = <String, int>{};
  final Map<String, int> _lastAckSeq = <String, int>{};

  BackgroundTrackingState backgroundState =
      const BackgroundTrackingState.inactive();

  int startBackgroundCalls = 0;
  int stopBackgroundCalls = 0;
  int drainCalls = 0;
  int ackCalls = 0;
  final List<(String owner, int seq)> ackHistory = <(String, int)>[];
  final List<String> drainedOwners = <String>[];

  bool failNextAck = false;
  BufferedReadingsDrainStatus? forcedDrainFailureStatus;
  String? forcedDrainFailureMessage;

  void seedSpoolReading({
    required String ownerUserId,
    required StepSensorReading reading,
    int? bootEpochMs,
  }) {
    final owner = ownerUserId.trim().toLowerCase();
    final seq = (_lastSeq[owner] ?? 0) + 1;
    _lastSeq[owner] = seq;
    final list = _spools.putIfAbsent(owner, () => <BufferedStepReading>[]);
    list.add(
      BufferedStepReading(
        sequence: seq,
        ownerUserId: owner,
        reading: reading,
        readingId: '$owner:$seq',
        bootEpochMs:
            bootEpochMs ??
            (reading.timestamp.millisecondsSinceEpoch -
                reading.elapsedRealtimeMs),
      ),
    );
  }

  List<BufferedStepReading> spoolFor(String ownerUserId) =>
      List<BufferedStepReading>.unmodifiable(
        _spools[ownerUserId.trim().toLowerCase()] ??
            const <BufferedStepReading>[],
      );

  @override
  Future<StepSensorCapabilities> getCapabilities() async => capabilities;

  @override
  Future<StepPermissionState> checkPermission() async => permission;

  @override
  Future<StepPermissionState> requestPermission() async => permission;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<StepSensorStartResult> startListening() async => StepSensorStartResult(
    started: true,
    status: StepTrackingStatus.listening,
    activeSensor: capabilities.preferredSensor,
    permissionState: permission,
  );

  @override
  Future<void> stopListening() async {}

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
    final owner = ownerUserId.trim().toLowerCase();
    final spool = _spools[owner] ?? const <BufferedStepReading>[];
    backgroundState = BackgroundTrackingState(
      isServiceRunning: true,
      isTrackingEnabled: true,
      isListening: true,
      activeOwnerUserId: owner,
      sensorOwnership: StepSensorOwnership.backgroundService,
      activeSensor: capabilities.preferredSensor,
      hasBufferedReadings: spool.isNotEmpty,
      bufferedReadingCount: spool.length,
      lastBufferedSequence: _lastSeq[owner] ?? 0,
      lastAcknowledgedSequence: _lastAckSeq[owner] ?? 0,
      servicePhase: BackgroundServiceStartPhase.ready,
      isReady: true,
    );
    return BackgroundTrackingStartResult(
      started: true,
      status: BackgroundTrackingStartStatus.started,
      sensorOwnership: StepSensorOwnership.backgroundService,
      activeSensor: capabilities.preferredSensor,
      permissionState: permission,
      servicePhase: BackgroundServiceStartPhase.ready,
      isReady: true,
    );
  }

  @override
  Future<BackgroundTrackingStopResult> stopBackgroundTracking({
    String? ownerUserId,
    bool forceStop = false,
  }) async {
    stopBackgroundCalls++;
    // Stopping the native service NEVER deletes the durable on-disk spool!
    if (forceStop || backgroundState.activeOwnerUserId == ownerUserId) {
      backgroundState = const BackgroundTrackingState.inactive();
      return const BackgroundTrackingStopResult(
        stopped: true,
        status: BackgroundTrackingStopStatus.stopped,
        sensorOwnership: StepSensorOwnership.stopped,
      );
    }
    return const BackgroundTrackingStopResult.notActive();
  }

  @override
  Future<BackgroundTrackingStopResult> clearBackgroundOwnerState({
    String? ownerUserId,
    bool forceStop = false,
  }) => stopBackgroundTracking(ownerUserId: ownerUserId, forceStop: forceStop);

  @override
  Future<BackgroundTrackingState> getBackgroundTrackingState() async {
    final activeOwner = backgroundState.activeOwnerUserId;
    if (activeOwner == null) return backgroundState;
    final spool = _spools[activeOwner] ?? const <BufferedStepReading>[];
    return BackgroundTrackingState(
      isServiceRunning: backgroundState.isServiceRunning,
      isTrackingEnabled: backgroundState.isTrackingEnabled,
      isListening: backgroundState.isListening,
      activeOwnerUserId: activeOwner,
      sensorOwnership: backgroundState.sensorOwnership,
      activeSensor: backgroundState.activeSensor,
      hasBufferedReadings: spool.isNotEmpty,
      bufferedReadingCount: spool.length,
      lastBufferedSequence: _lastSeq[activeOwner] ?? 0,
      lastAcknowledgedSequence: _lastAckSeq[activeOwner] ?? 0,
      servicePhase: backgroundState.servicePhase,
      isReady: backgroundState.isReady,
      restoredFromBoot: backgroundState.restoredFromBoot,
      bootRestorePending: backgroundState.bootRestorePending,
      lastBootRestoreStatus: backgroundState.lastBootRestoreStatus,
      lastBootRestoreMessage: backgroundState.lastBootRestoreMessage,
      lastSpoolFailureStatus: backgroundState.lastSpoolFailureStatus,
      lastSpoolFailureMessage: backgroundState.lastSpoolFailureMessage,
    );
  }

  @override
  Future<BufferedReadingsDrainResult> drainBufferedReadings({
    required String ownerUserId,
  }) async {
    final owner = ownerUserId.trim().toLowerCase();
    drainCalls++;
    drainedOwners.add(owner);
    events.add('drain:$owner');
    if (forcedDrainFailureStatus case final status?) {
      return BufferedReadingsDrainResult.empty(
        status: status,
        ownerUserId: owner,
        message: forcedDrainFailureMessage,
      );
    }
    final list = List<BufferedStepReading>.unmodifiable(
      _spools[owner] ?? const <BufferedStepReading>[],
    );
    return BufferedReadingsDrainResult(
      status: BufferedReadingsDrainStatus.ok,
      ownerUserId: owner,
      readings: list,
      lastBufferedSequence: _lastSeq[owner] ?? 0,
      lastAcknowledgedSequence: _lastAckSeq[owner] ?? 0,
    );
  }

  @override
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadings({
    required String ownerUserId,
    required int upToSequence,
  }) async {
    final owner = ownerUserId.trim().toLowerCase();
    ackCalls++;
    ackHistory.add((owner, upToSequence));
    events.add('ack:$owner:$upToSequence');
    if (failNextAck) {
      failNextAck = false;
      return BufferedReadingsAckResult(
        acknowledged: false,
        status: BufferedReadingsAckStatus.storageUnavailable,
        acknowledgedCount: 0,
        lastAcknowledgedSequence: _lastAckSeq[owner] ?? 0,
        message: 'Simulated process crash / ack write failure',
      );
    }
    final list = _spools[owner];
    if (list == null) {
      return BufferedReadingsAckResult(
        acknowledged: true,
        status: BufferedReadingsAckStatus.ok,
        acknowledgedCount: 0,
        lastAcknowledgedSequence: _lastAckSeq[owner] ?? 0,
      );
    }
    final before = list.length;
    list.removeWhere((entry) => entry.sequence <= upToSequence);
    final removed = before - list.length;
    final prevAck = _lastAckSeq[owner] ?? 0;
    if (upToSequence > prevAck) {
      _lastAckSeq[owner] = upToSequence;
    }
    return BufferedReadingsAckResult(
      acknowledged: true,
      status: BufferedReadingsAckStatus.ok,
      acknowledgedCount: removed,
      lastAcknowledgedSequence: _lastAckSeq[owner] ?? 0,
    );
  }

  @override
  Future<BackgroundNotificationUpdateResult> updateBackgroundNotification({
    required String ownerUserId,
    required String title,
    required String body,
  }) async => const BackgroundNotificationUpdateResult(
    updated: true,
    deduplicated: false,
    notificationsEnabled: true,
    status: BackgroundNotificationUpdateStatus.ok,
  );

  @override
  Future<BootRestoreSyncResult> syncBootRestoreState({
    required String ownerUserId,
    required bool trackingEnabled,
    required bool hasPendingPriorDayBlock,
    String? lastKnownStepDate,
  }) async => BootRestoreSyncResult(
    succeeded: true,
    status: BootRestoreSyncStatus.ok,
    eligible: trackingEnabled && !hasPendingPriorDayBlock,
  );

  @override
  Future<BootRestoreSyncResult> clearBootRestoreState({
    required String ownerUserId,
  }) async => const BootRestoreSyncResult(
    succeeded: true,
    status: BootRestoreSyncStatus.cleared,
    eligible: false,
  );

  Future<void> close() => _stream.close();
}

final class _RecoveryHarness {
  _RecoveryHarness({
    DateTime? now,
    StepSensorCapabilities? capabilities,
    List<String> enabledOwners = const <String>[_ownerA],
    bool offline = true,
  }) : currentNow = now ?? DateTime(2026, 12, 28, 12, 0) {
    events = <String>[];
    checkpointKv = _MemCheckpointKv(events: events);
    queueKv = _MemQueueKv(events: events);
    prefsKv = _MemPrefsKv();
    sensor = _SimulatedDurableSpoolSensorSource(
      events: events,
      capabilities: capabilities,
    );
    stepsRepo = FakeDailyStepsRepository(now: currentNow);
    if (offline) {
      stepsRepo.recordReadFailure = DailyStepsFailureKind.unavailable;
      stepsRepo.saveRecordFailure = DailyStepsFailureKind.unavailable;
    }
    checkpointStore = LocalStepCheckpointStore(store: checkpointKv);
    queueStore = LocalStepSyncQueueStore(store: queueKv);
    prefsStore = LocalStepTrackingPreferencesStore(store: prefsKv);
    for (final owner in enabledOwners) {
      unawaited(prefsStore.setEnabled(ownerUserId: owner, enabled: true));
    }
    _attachNewController();
    addTearDown(sensor.close);
    addTearDown(() => controller.dispose());
  }

  DateTime currentNow;
  late final List<String> events;
  late final _MemCheckpointKv checkpointKv;
  late final _MemQueueKv queueKv;
  late final _MemPrefsKv prefsKv;
  late final _SimulatedDurableSpoolSensorSource sensor;
  late final FakeDailyStepsRepository stepsRepo;
  late final LocalStepCheckpointStore checkpointStore;
  late final LocalStepSyncQueueStore queueStore;
  late final LocalStepTrackingPreferencesStore prefsStore;
  late AutomaticStepSyncCoordinator sync;
  late AutomaticStepTrackerController controller;

  void _attachNewController() {
    sync = AutomaticStepSyncCoordinator(
      repository: stepsRepo,
      checkpointStore: checkpointStore,
      syncQueueStore: queueStore,
      policy: const AutomaticStepSyncPolicy(
        stepThreshold: 25,
        debounceInterval: Duration(minutes: 5),
      ),
      clock: () => currentNow,
    );
    controller = AutomaticStepTrackerController(
      sensorSource: sensor,
      preferencesStore: prefsStore,
      syncCoordinator: sync,
      clock: () => currentNow,
      backgroundStartPollInterval: const Duration(milliseconds: 5),
      backgroundStartReadinessTimeout: const Duration(milliseconds: 60),
    );
  }

  /// Disposes the current Dart controller & coordinator and creates fresh
  /// instances over the SAME persisted checkpoint store, pending sync queue,
  /// preferences store, and durable native spool (simulating cold process restart).
  void simulateProcessRestart() {
    controller.dispose();
    _attachNewController();
  }

  Future<void> signIn({
    String owner = _ownerA,
    int generation = 1,
  }) => controller.syncWithAuthSession(
    status: AuthSessionStatus.authenticated,
    userId: owner,
    generation: generation,
  );

  Future<void> signOut({int generation = 2}) => controller.syncWithAuthSession(
    status: AuthSessionStatus.unauthenticated,
    userId: null,
    generation: generation,
  );

  Future<List<PendingStepSyncBatch>> loadQueuedBatches(String owner) async {
    final result = await queueStore.load(ownerUserId: owner);
    return (result as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>)
        .value;
  }

  Future<DailyStepCheckpoint?> loadCheckpoint(String owner) async {
    final result = await checkpointStore.load(ownerUserId: owner);
    return (result as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
  }
}

StepSensorReading _counter(int rawValue, DateTime ts, int elapsedMs) =>
    StepSensorReading(
      sensorKind: StepSensorKind.stepCounter,
      rawValue: rawValue.toDouble(),
      timestamp: ts,
      elapsedRealtimeMs: elapsedMs,
    );

StepSensorReading _detectorBucket(
  int eventCount,
  DateTime ts,
  int elapsedMs,
) => StepSensorReading(
  sensorKind: StepSensorKind.stepDetector,
  rawValue: 1.0,
  eventCount: eventCount,
  timestamp: ts,
  elapsedRealtimeMs: elapsedMs,
);

void main() {
  group('Durable native spool recovery — persistence before acknowledgement', () {
    test(
      'persists durable sync queue and checkpoint strictly before native ack while offline',
      () async {
        final h = _RecoveryHarness(now: DateTime(2026, 12, 28, 12, 0));
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(1000, DateTime(2026, 12, 28, 10, 0), 10000),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(1350, DateTime(2026, 12, 28, 10, 15), 910000),
        );

        await h.signIn(owner: _ownerA, generation: 1);

        final drainIdx = h.events.indexOf('drain:$_ownerA');
        final queueIdx = h.events.indexOf('queue_write');
        final checkpointIdx = h.events.lastIndexOf('checkpoint_write');
        final ackIdx = h.events.indexOf('ack:$_ownerA:2');

        expect(drainIdx, greaterThanOrEqualTo(0));
        expect(queueIdx, greaterThan(drainIdx));
        expect(checkpointIdx, greaterThan(queueIdx));
        expect(ackIdx, greaterThan(checkpointIdx));

        final checkpoint = await h.loadCheckpoint(_ownerA);
        expect(checkpoint, isNotNull);
        expect(checkpoint!.accumulatedSteps, 350);
        expect(checkpoint.lastAppliedSpoolSequence, 2);

        final batches = await h.loadQueuedBatches(_ownerA);
        expect(batches, hasLength(1));
        expect(batches.single.calendarDate, DateTime.utc(2026, 12, 28));
        expect(batches.single.targetStepCount, 350);
        expect(h.sensor.spoolFor(_ownerA), isEmpty);
      },
    );

    test(
      'retains unacknowledged native readings on checkpoint write failure and redelivers cleanly on resume',
      () async {
        final h = _RecoveryHarness(now: DateTime(2026, 12, 28, 12, 0));
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(500, DateTime(2026, 12, 28, 9, 0), 10000),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(720, DateTime(2026, 12, 28, 9, 10), 610000),
        );

        h.checkpointKv.failWrite = true;
        await h.signIn(owner: _ownerA, generation: 1);

        expect(h.sensor.ackCalls, 0);
        expect(h.sensor.spoolFor(_ownerA), hasLength(2));

        // Storage recovers; resume redelivers, persists, and acknowledges once.
        h.checkpointKv.failWrite = false;
        await h.controller.handleAppLifecycleState(AppLifecycleState.resumed);

        expect(h.sensor.ackCalls, 1);
        expect(h.sensor.ackHistory.single, (_ownerA, 2));
        expect(h.sensor.spoolFor(_ownerA), isEmpty);
        expect((await h.loadCheckpoint(_ownerA))!.accumulatedSteps, 220);
        expect((await h.loadQueuedBatches(_ownerA)).single.targetStepCount, 220);
      },
    );

    test(
      'retains unacknowledged native readings on durable queue write failure and redelivers cleanly on resume',
      () async {
        final h = _RecoveryHarness(now: DateTime(2026, 12, 28, 12, 0));
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(2000, DateTime(2026, 12, 28, 9, 0), 10000),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(2180, DateTime(2026, 12, 28, 9, 5), 310000),
        );

        // Baseline (seq 1) has 0 steps (no queue write), seq 2 has +180 steps
        // which requires queue persistence before checkpoint/ack.
        h.queueKv.failWrite = true;
        await h.signIn(owner: _ownerA, generation: 1);

        // Seq 2 was NOT acknowledged because durable queue write failed.
        expect(h.sensor.spoolFor(_ownerA).any((e) => e.sequence == 2), isTrue);

        h.queueKv.failWrite = false;
        await h.controller.handleAppLifecycleState(AppLifecycleState.resumed);

        expect(h.sensor.spoolFor(_ownerA), isEmpty);
        expect((await h.loadCheckpoint(_ownerA))!.accumulatedSteps, 180);
        expect((await h.loadQueuedBatches(_ownerA)).single.targetStepCount, 180);
      },
    );
  });

  group('Durable native spool recovery — crash & duplicate delivery safety', () {
    test(
      'prevents double-counting aggregated step_detector buckets across process crash before ack',
      () async {
        final h = _RecoveryHarness(
          now: DateTime(2026, 12, 28, 12, 0),
          capabilities: const StepSensorCapabilities(
            isSupported: true,
            hasStepCounter: false,
            hasStepDetector: true,
            preferredSensor: StepSensorKind.stepDetector,
          ),
        );

        // Compacted native detector bucket of 12 steps.
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _detectorBucket(12, DateTime(2026, 12, 28, 10, 0), 50000),
        );
        // Simulate crash right before native ack completes.
        h.sensor.failNextAck = true;

        await h.signIn(owner: _ownerA, generation: 1);

        expect((await h.loadCheckpoint(_ownerA))!.accumulatedSteps, 12);
        expect((await h.loadCheckpoint(_ownerA))!.lastAppliedSpoolSequence, 1);
        expect(h.sensor.spoolFor(_ownerA), hasLength(1));

        // While app is dead, 5 more detector steps arrive in a new post-seal bucket.
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _detectorBucket(5, DateTime(2026, 12, 28, 10, 5), 350000),
        );

        // Cold restart of Dart controller/coordinator over persisted stores.
        h.simulateProcessRestart();
        await h.signIn(owner: _ownerA, generation: 2);

        // Total MUST be 12 + 5 = 17 (never 12 + 12 + 5 = 29!).
        final checkpoint = await h.loadCheckpoint(_ownerA);
        expect(checkpoint, isNotNull);
        expect(checkpoint!.accumulatedSteps, 17);
        expect(checkpoint.lastAppliedSpoolSequence, 2);
        expect((await h.loadQueuedBatches(_ownerA)).single.targetStepCount, 17);
        expect(h.sensor.spoolFor(_ownerA), isEmpty);
      },
    );

    test(
      'prevents double-counting step_counter readings across process crash before ack',
      () async {
        final h = _RecoveryHarness(now: DateTime(2026, 12, 28, 12, 0));
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(1000, DateTime(2026, 12, 28, 10, 0), 10000),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(1400, DateTime(2026, 12, 28, 10, 10), 610000),
        );
        h.sensor.failNextAck = true;

        await h.signIn(owner: _ownerA, generation: 1);
        expect((await h.loadCheckpoint(_ownerA))!.accumulatedSteps, 400);
        expect(h.sensor.spoolFor(_ownerA), hasLength(2));

        // Additional walking before restart.
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(1550, DateTime(2026, 12, 28, 10, 20), 1210000),
        );

        h.simulateProcessRestart();
        await h.signIn(owner: _ownerA, generation: 2);

        expect((await h.loadCheckpoint(_ownerA))!.accumulatedSteps, 550);
        expect((await h.loadQueuedBatches(_ownerA)).single.targetStepCount, 550);
        expect(h.sensor.spoolFor(_ownerA), isEmpty);
      },
    );
  });

  group('Durable native spool recovery — owner isolation & account switching', () {
    test(
      'flushes previous owner spool locally without remote calls before switching to another owner',
      () async {
        final h = _RecoveryHarness(
          now: DateTime(2026, 12, 28, 12, 0),
          enabledOwners: const <String>[_ownerA, _ownerB],
          offline: false,
        );

        await h.signIn(owner: _ownerA, generation: 1);
        h.stepsRepo.saveForDateCalls = 0;

        // Owner A accumulates detached readings in native spool before switching to Owner B.
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(3000, DateTime(2026, 12, 28, 11, 0), 10000),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(3450, DateTime(2026, 12, 28, 11, 10), 610000),
        );

        // Switch directly from Owner A to Owner B.
        await h.signIn(owner: _ownerB, generation: 2);

        // Owner A's spool was persisted locally with ZERO remote network saves during handoff.
        expect(h.stepsRepo.saveForDateCalls, 0);
        expect(h.sensor.spoolFor(_ownerA), isEmpty);
        expect((await h.loadCheckpoint(_ownerA))!.accumulatedSteps, 450);
        expect((await h.loadQueuedBatches(_ownerA)).single.targetStepCount, 450);

        // Owner B has zero contamination from Owner A.
        expect(await h.loadCheckpoint(_ownerB), isNull);
        expect(await h.loadQueuedBatches(_ownerB), isEmpty);
        expect(h.controller.snapshot.ownerUserId, _ownerB);
        expect(h.controller.snapshot.todaySteps, isNull);
      },
    );

    test(
      'preserves previous owner native spool on handoff persistence failure and recovers when signing back in',
      () async {
        final h = _RecoveryHarness(
          now: DateTime(2026, 12, 28, 12, 0),
          enabledOwners: const <String>[_ownerA, _ownerB],
        );

        await h.signIn(owner: _ownerA, generation: 1);
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(1000, DateTime(2026, 12, 28, 11, 0), 10000),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(1260, DateTime(2026, 12, 28, 11, 5), 310000),
        );

        // Local persistence fails during switch away from Owner A.
        h.checkpointKv.failWrite = true;
        await h.signIn(owner: _ownerB, generation: 2);

        // Owner A's native spool remains unacknowledged and intact!
        expect(h.sensor.spoolFor(_ownerA), hasLength(2));

        // Storage recovers; Owner B records its own spool and operates cleanly.
        h.checkpointKv.failWrite = false;
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerB,
          reading: _counter(8000, DateTime(2026, 12, 28, 11, 30), 1810000),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerB,
          reading: _counter(8090, DateTime(2026, 12, 28, 11, 35), 2110000),
        );
        await h.controller.handleAppLifecycleState(AppLifecycleState.resumed);

        expect((await h.loadCheckpoint(_ownerB))!.accumulatedSteps, 90);
        expect(h.sensor.spoolFor(_ownerB), isEmpty);
        // Owner A's spool is STILL untouched while Owner B is active!
        expect(h.sensor.spoolFor(_ownerA), hasLength(2));

        // Sign back into Owner A -> Owner A's preserved spool recovers completely!
        await h.signIn(owner: _ownerA, generation: 3);

        expect(h.sensor.spoolFor(_ownerA), isEmpty);
        expect((await h.loadCheckpoint(_ownerA))!.accumulatedSteps, 260);
        expect((await h.loadQueuedBatches(_ownerA)).single.targetStepCount, 260);
      },
    );
  });

  group('Durable native spool recovery — multi-day offline rollover', () {
    test(
      'combines prior-day checkpoint with multi-day offline spool into Prompt 2 durable queue without blocking tracking',
      () async {
        final day1 = DateTime(2026, 12, 26);
        final day2 = DateTime(2026, 12, 27);
        final day3 = DateTime(2026, 12, 28);

        final h = _RecoveryHarness(now: DateTime(2026, 12, 28, 14, 0));

        // Existing unsynchronized Day 1 checkpoint (400 steps, counter at 1400).
        await h.checkpointStore.save(
          DailyStepCheckpoint(
            ownerUserId: _ownerA,
            calendarDate: day1,
            accumulatedSteps: 400,
            sensorKind: StepSensorKind.stepCounter,
            lastCounterValue: 1400,
            lastEventTimestamp: DateTime(2026, 12, 26, 18, 0),
            lastElapsedRealtimeMs: 100000,
            updatedAt: DateTime(2026, 12, 26, 18, 0),
            pendingSync: true,
          ),
        );

        // Day 1 late evening: +300 more steps -> Day 1 total = 700.
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(1700, DateTime(2026, 12, 26, 22, 0), 14500000),
        );
        // Day 2 offline: anchor 2000 -> 2600 -> Day 2 total = 600.
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(2000, DateTime(2026, 12, 27, 9, 0), 54100000),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(2600, DateTime(2026, 12, 27, 17, 0), 82900000),
        );
        // Day 3 offline: anchor 2900 -> 3350 -> Day 3 total = 450.
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(2900, DateTime(2026, 12, 28, 9, 0), 140500000),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(3350, DateTime(2026, 12, 28, 13, 30), 156700000),
        );

        await h.signIn(owner: _ownerA, generation: 1);

        // All 3 calendar dates are durably queued in chronological order.
        final batches = await h.loadQueuedBatches(_ownerA);
        expect(batches, hasLength(3));
        expect(batches[0].calendarDate, stepsCalendarDate(day1));
        expect(batches[0].targetStepCount, 700);
        expect(batches[1].calendarDate, stepsCalendarDate(day2));
        expect(batches[1].targetStepCount, 600);
        expect(batches[2].calendarDate, stepsCalendarDate(day3));
        expect(batches[2].targetStepCount, 450);

        // Today (Day 3) is active, NOT rollover-blocked, and native spool is acked.
        expect(h.controller.snapshot.isRolloverBlocked, isFalse);
        expect(h.controller.snapshot.todaySteps, 450);
        expect(h.controller.snapshot.activeDate, stepsCalendarDate(day3));
        expect(h.sensor.spoolFor(_ownerA), isEmpty);
        expect(h.sensor.ackHistory.single, (_ownerA, 5));
      },
    );
  });

  group('Durable native spool recovery — Point 7 boot compatibility & corruption handling', () {
    test(
      'adopts Point 7 boot-restored service without duplicate start and recovers pre/post-reboot spool',
      () async {
        final h = _RecoveryHarness(now: DateTime(2026, 12, 28, 12, 0));

        // Pre-reboot counter readings: 5000 -> 5300 (+300 steps).
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(5000, DateTime(2026, 12, 28, 8, 0), 600000),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(5300, DateTime(2026, 12, 28, 9, 0), 4200000),
        );
        // Post-reboot counter readings: elapsedRealtimeMs restarted, counter 100 -> 250 (+150 steps).
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 100.0,
            timestamp: DateTime(2026, 12, 28, 10, 0),
            elapsedRealtimeMs: 15000,
            isCounterReset: true,
          ),
        );
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(250, DateTime(2026, 12, 28, 11, 0), 3615000),
        );

        // Native service was restored at boot for Owner A and is already READY.
        h.sensor.backgroundState = const BackgroundTrackingState(
          isServiceRunning: true,
          isTrackingEnabled: true,
          isListening: true,
          activeOwnerUserId: _ownerA,
          sensorOwnership: StepSensorOwnership.backgroundService,
          activeSensor: StepSensorKind.stepCounter,
          hasBufferedReadings: true,
          bufferedReadingCount: 4,
          lastBufferedSequence: 4,
          lastAcknowledgedSequence: 0,
          servicePhase: BackgroundServiceStartPhase.ready,
          isReady: true,
          restoredFromBoot: true,
          bootRestorePending: false,
          lastBootRestoreStatus: BootRestoreStatus.started,
        );

        await h.signIn(owner: _ownerA, generation: 1);

        // Adopted in place without dispatching a duplicate startBackgroundTracking.
        expect(h.sensor.startBackgroundCalls, 0);
        expect(h.controller.snapshot.isBackgroundTrackingActive, isTrue);
        expect(h.controller.snapshot.todaySteps, 450);
        expect((await h.loadCheckpoint(_ownerA))!.accumulatedSteps, 450);
        expect((await h.loadQueuedBatches(_ownerA)).single.targetStepCount, 450);
        expect(h.sensor.spoolFor(_ownerA), isEmpty);
      },
    );

    test(
      'surfaces safe error on corruptStorage drain without acknowledging or clearing native spool',
      () async {
        final h = _RecoveryHarness(now: DateTime(2026, 12, 28, 12, 0));
        h.sensor.seedSpoolReading(
          ownerUserId: _ownerA,
          reading: _counter(1000, DateTime(2026, 12, 28, 10, 0), 10000),
        );
        h.sensor.forcedDrainFailureStatus =
            BufferedReadingsDrainStatus.corruptStorage;
        h.sensor.forcedDrainFailureMessage = 'Corrupt spool file preserved';

        await h.signIn(owner: _ownerA, generation: 1);

        expect(h.sensor.ackCalls, 0);
        expect(h.sensor.spoolFor(_ownerA), hasLength(1));
        expect(h.controller.snapshot.errorMessage, isNotNull);
        expect(
          h.controller.snapshot.errorMessage!.toLowerCase(),
          contains('preserved'),
        );
      },
    );
  });
}
