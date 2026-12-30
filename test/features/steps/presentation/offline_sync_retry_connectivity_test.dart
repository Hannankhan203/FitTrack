import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/data/method_channel_step_connectivity_source.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_connectivity_source.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

class _MemCheckpointKv implements StepCheckpointKeyValueStore {
  final Map<String, String> values = <String, String>{};
  final List<String> events = <String>[];

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    events.add('checkpoint_write');
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _MemQueueKv implements StepSyncQueueKeyValueStore {
  final Map<String, String> values = <String, String>{};
  final List<String> events = <String>[];

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    events.add('queue_write');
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

class _FakeConnectivitySource implements StepConnectivitySource {
  int activeListeners = 0;
  int totalListenCount = 0;
  int totalCancelCount = 0;
  bool networkAvailable = false;

  late final StreamController<StepConnectivityRestoredEvent> _controller =
      StreamController<StepConnectivityRestoredEvent>.broadcast(
        onListen: () {
          activeListeners++;
          totalListenCount++;
        },
        onCancel: () {
          activeListeners--;
          totalCancelCount++;
        },
      );

  @override
  Stream<StepConnectivityRestoredEvent> get onConnectivityRestored =>
      _controller.stream;

  @override
  Future<bool> isUsableNetworkAvailable() async => networkAvailable;

  void emitRestored([DateTime? at]) {
    networkAvailable = true;
    _controller.add(StepConnectivityRestoredEvent(occurredAt: at));
  }

  Future<void> close() => _controller.close();
}

class _ControllableTimer implements Timer {
  _ControllableTimer(this.duration, this._callback);

  final Duration duration;
  final void Function() _callback;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;

  @override
  void cancel() {
    _active = false;
  }

  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }
}

class _FakeStepsRepository implements DailyStepsRepository {
  _FakeStepsRepository({required this.clock});

  final DateTime Function() clock;
  String activeOwner = _ownerA;
  DailyStepsFailureKind? saveFailure;
  Completer<void>? saveBlocker;
  void Function()? onSaveEntered;

  final Map<String, DailyStepRecord> records = <String, DailyStepRecord>{};
  final List<DailyStepRecordDraft> savedDrafts = <DailyStepRecordDraft>[];
  int saveCalls = 0;
  int activeSaveCalls = 0;
  int maxConcurrentSaveCalls = 0;
  int _idCounter = 1;

  String _key(String owner, DateTime date) =>
      '${owner.toLowerCase()}|${formatStepsDate(date)}';

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async => DailyStepsSuccess<DailyStepRecord?>(
    records[_key(activeOwner, calendarDate)],
  );

  @override
  Future<DailyStepsResult<DailyStepRecord>> saveForDate(
    DailyStepRecordDraft draft, {
    String? updateRecordId,
    DateTime? expectedUpdatedAt,
  }) async {
    saveCalls++;
    activeSaveCalls++;
    if (activeSaveCalls > maxConcurrentSaveCalls) {
      maxConcurrentSaveCalls = activeSaveCalls;
    }
    try {
      onSaveEntered?.call();
      if (saveBlocker != null) {
        await saveBlocker!.future;
      }
      if (saveFailure != null) {
        return DailyStepsFailure<DailyStepRecord>(saveFailure!);
      }
      final key = _key(activeOwner, draft.calendarDate);
      final existing = records[key];
      final now = clock().toUtc();
      final saved = DailyStepRecord(
        id:
            existing?.id ??
            '00000000-0000-4000-8000-${(_idCounter++).toString().padLeft(12, '0')}',
        ownerUserId: activeOwner,
        calendarDate: draft.calendarDate,
        stepCount: draft.stepCount,
        source: draft.source,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );
      records[key] = saved;
      savedDrafts.add(draft);
      return DailyStepsSuccess<DailyStepRecord>(saved);
    } finally {
      activeSaveCalls--;
    }
  }

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) async =>
      const DailyStepsSuccess<List<DailyStepRecord>>(<DailyStepRecord>[]);

  @override
  Future<DailyStepsResult<DailyStepRecord>> create(
    DailyStepRecordDraft draft,
  ) => saveForDate(draft);

  @override
  Future<DailyStepsResult<DailyStepRecord>> update(
    String id,
    DailyStepRecordDraft draft, {
    DateTime? expectedUpdatedAt,
  }) => saveForDate(
    draft,
    updateRecordId: id,
    expectedUpdatedAt: expectedUpdatedAt,
  );

  @override
  Future<DailyStepsResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async => const DailyStepsSuccess<void>(null);

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async =>
      const DailyStepsSuccess<StepGoal?>(null);

  @override
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft) async =>
      const DailyStepsFailure<StepGoal>(DailyStepsFailureKind.unavailable);
}

class _FakeSensorSource implements StepSensorSource {
  final StreamController<StepSensorReading> _stream =
      StreamController<StepSensorReading>.broadcast();
  final Map<String, List<BufferedStepReading>> _spools =
      <String, List<BufferedStepReading>>{};
  final Map<String, int> _lastSeq = <String, int>{};
  final List<String> events = <String>[];

  BackgroundTrackingState backgroundState =
      const BackgroundTrackingState.inactive();
  int startBackgroundCalls = 0;

  void emitLive(StepSensorReading reading) => _stream.add(reading);

  void seedSpool({
    required String ownerUserId,
    required StepSensorReading reading,
  }) {
    final owner = ownerUserId.toLowerCase();
    final seq = (_lastSeq[owner] ?? 0) + 1;
    _lastSeq[owner] = seq;
    _spools
        .putIfAbsent(owner, () => <BufferedStepReading>[])
        .add(
          BufferedStepReading(
            sequence: seq,
            ownerUserId: owner,
            reading: reading,
            readingId: '$owner:$seq',
          ),
        );
  }

  List<BufferedStepReading> spoolFor(String ownerUserId) =>
      List<BufferedStepReading>.unmodifiable(
        _spools[ownerUserId.toLowerCase()] ?? const <BufferedStepReading>[],
      );

  @override
  Future<StepSensorCapabilities> getCapabilities() async =>
      const StepSensorCapabilities(
        isSupported: true,
        hasStepCounter: true,
        hasStepDetector: true,
        preferredSensor: StepSensorKind.stepCounter,
      );

  @override
  Future<StepPermissionState> checkPermission() async =>
      StepPermissionState.granted;

  @override
  Future<StepPermissionState> requestPermission() async =>
      StepPermissionState.granted;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<StepSensorStartResult> startListening() async =>
      const StepSensorStartResult(
        started: true,
        status: StepTrackingStatus.listening,
        activeSensor: StepSensorKind.stepCounter,
        permissionState: StepPermissionState.granted,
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
    backgroundState = BackgroundTrackingState(
      isServiceRunning: true,
      isTrackingEnabled: true,
      isListening: true,
      activeOwnerUserId: ownerUserId.toLowerCase(),
      sensorOwnership: StepSensorOwnership.backgroundService,
      activeSensor: StepSensorKind.stepCounter,
      hasBufferedReadings: false,
      bufferedReadingCount: 0,
      lastBufferedSequence: 0,
      lastAcknowledgedSequence: 0,
      servicePhase: BackgroundServiceStartPhase.ready,
      isReady: true,
    );
    return const BackgroundTrackingStartResult(
      started: true,
      status: BackgroundTrackingStartStatus.started,
      sensorOwnership: StepSensorOwnership.backgroundService,
      activeSensor: StepSensorKind.stepCounter,
      permissionState: StepPermissionState.granted,
      servicePhase: BackgroundServiceStartPhase.ready,
      isReady: true,
    );
  }

  @override
  Future<BackgroundTrackingStopResult> stopBackgroundTracking({
    String? ownerUserId,
    bool forceStop = false,
  }) async {
    backgroundState = const BackgroundTrackingState.inactive();
    return const BackgroundTrackingStopResult(
      stopped: true,
      status: BackgroundTrackingStopStatus.stopped,
      sensorOwnership: StepSensorOwnership.stopped,
    );
  }

  @override
  Future<BackgroundTrackingStopResult> clearBackgroundOwnerState({
    String? ownerUserId,
    bool forceStop = false,
  }) => stopBackgroundTracking(ownerUserId: ownerUserId, forceStop: forceStop);

  @override
  Future<BackgroundTrackingState> getBackgroundTrackingState() async =>
      backgroundState;

  @override
  Future<BufferedReadingsDrainResult> drainBufferedReadings({
    required String ownerUserId,
  }) async {
    final owner = ownerUserId.toLowerCase();
    events.add('drain:$owner');
    final list = List<BufferedStepReading>.unmodifiable(
      _spools[owner] ?? const <BufferedStepReading>[],
    );
    return BufferedReadingsDrainResult(
      status: BufferedReadingsDrainStatus.ok,
      ownerUserId: owner,
      readings: list,
      lastBufferedSequence: _lastSeq[owner] ?? 0,
      lastAcknowledgedSequence: 0,
    );
  }

  @override
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadings({
    required String ownerUserId,
    required int upToSequence,
  }) async {
    final owner = ownerUserId.toLowerCase();
    events.add('ack:$owner:$upToSequence');
    final list = _spools[owner];
    final before = list?.length ?? 0;
    list?.removeWhere((e) => e.sequence <= upToSequence);
    final removed = before - (list?.length ?? 0);
    return BufferedReadingsAckResult(
      acknowledged: true,
      status: BufferedReadingsAckStatus.ok,
      acknowledgedCount: removed,
      lastAcknowledgedSequence: upToSequence,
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

StepSensorReading _counter(int rawValue, DateTime ts, int elapsedMs) =>
    StepSensorReading(
      sensorKind: StepSensorKind.stepCounter,
      rawValue: rawValue.toDouble(),
      timestamp: ts,
      elapsedRealtimeMs: elapsedMs,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AutomaticStepTrackerController — connectivity restoration and lifecycle', () {
    late DateTime fakeNow;
    late _MemCheckpointKv checkpointKv;
    late _MemQueueKv queueKv;
    late _MemPrefsKv prefsKv;
    late LocalStepCheckpointStore checkpointStore;
    late LocalStepSyncQueueStore queueStore;
    late LocalStepTrackingPreferencesStore prefsStore;
    late _FakeStepsRepository repository;
    late _FakeSensorSource sensor;
    late _FakeConnectivitySource connectivity;
    late List<_ControllableTimer> timers;
    late AutomaticStepSyncCoordinator coordinator;
    late AutomaticStepTrackerController controller;

    setUp(() async {
      fakeNow = DateTime(2026, 12, 28, 12, 0, 0);
      checkpointKv = _MemCheckpointKv();
      queueKv = _MemQueueKv();
      prefsKv = _MemPrefsKv();
      checkpointStore = LocalStepCheckpointStore(store: checkpointKv);
      queueStore = LocalStepSyncQueueStore(store: queueKv);
      prefsStore = LocalStepTrackingPreferencesStore(store: prefsKv);
      await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      await prefsStore.setEnabled(ownerUserId: _ownerB, enabled: true);
      repository = _FakeStepsRepository(clock: () => fakeNow);
      sensor = _FakeSensorSource();
      connectivity = _FakeConnectivitySource();
      timers = <_ControllableTimer>[];
      coordinator = AutomaticStepSyncCoordinator(
        repository: repository,
        checkpointStore: checkpointStore,
        syncQueueStore: queueStore,
        policy: const AutomaticStepSyncPolicy(
          stepThreshold: 25,
          debounceInterval: Duration(minutes: 5),
        ),
        clock: () => fakeNow,
        timerFactory: (duration, callback) {
          final timer = _ControllableTimer(duration, callback);
          timers.add(timer);
          return timer;
        },
      );
      controller = AutomaticStepTrackerController(
        sensorSource: sensor,
        connectivitySource: connectivity,
        preferencesStore: prefsStore,
        syncCoordinator: coordinator,
        clock: () => fakeNow,
        backgroundStartPollInterval: const Duration(milliseconds: 5),
        backgroundStartReadinessTimeout: const Duration(milliseconds: 60),
      );
    });

    tearDown(() async {
      controller.dispose();
      await sensor.close();
      await connectivity.close();
    });

    test('connectivity restoration respects persisted nextRetryAt and drains once eligible without duplicate flushes', () async {
      repository.saveFailure = DailyStepsFailureKind.unavailable;
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      expect(connectivity.activeListeners, 1);

      // Accumulate 100 steps offline -> fails once and schedules 5s backoff.
      sensor.emitLive(_counter(1000, fakeNow, 10000));
      sensor.emitLive(
        _counter(1100, fakeNow.add(const Duration(seconds: 2)), 12000),
      );
      await controller.waitForPendingReadings();

      expect(controller.snapshot.todaySteps, 100);
      expect(controller.snapshot.hasPendingSync, isTrue);
      expect(controller.snapshot.nextSyncRetryAt, isNotNull);
      expect(repository.saveCalls, 1);

      // Network flaps back 2s later (BEFORE 5s nextRetryAt): must NOT bypass backoff.
      fakeNow = fakeNow.add(const Duration(seconds: 2));
      repository.saveFailure = null;
      connectivity.emitRestored(fakeNow);
      await controller.waitForPendingConnectivityDrain();
      expect(repository.saveCalls, 1);
      expect(coordinator.pendingBatchCount, 1);

      // Advance past 5s backoff and fire burst connectivity events while save is in flight.
      fakeNow = fakeNow.add(const Duration(seconds: 3));
      final blocker = Completer<void>();
      final entered = Completer<void>();
      repository.saveBlocker = blocker;
      repository.onSaveEntered = () {
        if (!entered.isCompleted) entered.complete();
      };

      connectivity.emitRestored(fakeNow);
      await entered.future;
      connectivity.emitRestored(fakeNow);
      connectivity.emitRestored(fakeNow);

      repository.saveBlocker = null;
      blocker.complete();
      await controller.waitForPendingConnectivityDrain();

      expect(repository.maxConcurrentSaveCalls, 1);
      expect(repository.saveCalls, 2);
      expect(coordinator.pendingBatches, isEmpty);
      expect(controller.snapshot.hasPendingSync, isFalse);
      expect(controller.snapshot.nextSyncRetryAt, isNull);
    });

    test('detaching, signing out, and disposing cancel connectivity subscriptions cleanly and resume restores subscription', () async {
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      expect(connectivity.activeListeners, 1);

      // Detached lifecycle cancels connectivity subscription immediately.
      await controller.handleAppLifecycleState(AppLifecycleState.detached);
      expect(connectivity.activeListeners, 0);

      // App resume re-attaches connectivity subscription and recalculates retry schedule.
      await controller.handleAppLifecycleState(AppLifecycleState.resumed);
      expect(connectivity.activeListeners, 1);

      // Sign-out cancels connectivity subscription with zero leaked listeners.
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.unauthenticated,
        userId: null,
        generation: 2,
      );
      expect(connectivity.activeListeners, 0);

      // Re-sign in and dispose -> zero active listeners.
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 3,
      );
      expect(connectivity.activeListeners, 1);
      controller.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(connectivity.activeListeners, 0);
    });

    test('owner switch isolates connectivity triggers and auth/permission reconciliation hooks update snapshot', () async {
      repository.saveFailure = DailyStepsFailureKind.unauthenticated;
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );

      // Owner A accumulates steps and hits unauthenticated block.
      sensor.emitLive(_counter(2000, fakeNow, 10000));
      sensor.emitLive(
        _counter(2120, fakeNow.add(const Duration(seconds: 2)), 12000),
      );
      await controller.waitForPendingReadings();

      expect(controller.snapshot.hasBlockedSync, isTrue);
      expect(
        controller.snapshot.syncBlockedState?.requiresAuthRestoration,
        isTrue,
      );

      // Connectivity restore while unauthenticated must NOT retry.
      fakeNow = fakeNow.add(const Duration(minutes: 2));
      connectivity.emitRestored(fakeNow);
      await controller.waitForPendingConnectivityDrain();
      expect(repository.saveCalls, 1);

      // Switch to Owner B while online -> Owner B's connectivity restore never touches Owner A's queue.
      repository.activeOwner = _ownerB;
      repository.saveFailure = null;
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerB,
        generation: 2,
      );
      expect(connectivity.activeListeners, 1);
      expect(controller.snapshot.hasBlockedSync, isFalse);
      connectivity.emitRestored(fakeNow);
      await controller.waitForPendingConnectivityDrain();
      expect(repository.saveCalls, 1);

      // Switch back to Owner A and notify session restored -> drains Owner A's queued batch.
      repository.activeOwner = _ownerA;
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 3,
      );
      expect(coordinator.pendingBatches, isEmpty);
      expect(controller.snapshot.hasBlockedSync, isFalse);
      expect(controller.snapshot.hasPendingSync, isFalse);
      expect(repository.savedDrafts.single.stepCount, 120);
    });

    test('regressions: offline accumulation, native spool recovery before ack, multi-day rollover, and Point 7 boot adoption stay intact', () async {
      final yesterday = DateTime(fakeNow.year, fakeNow.month, fakeNow.day - 1);
      repository.saveFailure = DailyStepsFailureKind.unavailable;

      // Seed prior-day checkpoint and multi-day native spool + Point 7 boot-restored service.
      await checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: yesterday,
          accumulatedSteps: 300,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 1300,
          lastEventTimestamp: DateTime(
            yesterday.year,
            yesterday.month,
            yesterday.day,
            21,
            0,
          ),
          lastElapsedRealtimeMs: 100000,
          updatedAt: DateTime(
            yesterday.year,
            yesterday.month,
            yesterday.day,
            21,
            0,
          ),
          pendingSync: true,
        ),
      );
      sensor.seedSpool(
        ownerUserId: _ownerA,
        reading: _counter(
          1500,
          DateTime(yesterday.year, yesterday.month, yesterday.day, 22, 0),
          3700000,
        ),
      );
      sensor.seedSpool(
        ownerUserId: _ownerA,
        reading: _counter(
          1700,
          fakeNow.subtract(const Duration(hours: 2)),
          40000000,
        ),
      );
      sensor.seedSpool(
        ownerUserId: _ownerA,
        reading: _counter(
          1950,
          fakeNow.subtract(const Duration(hours: 1)),
          43600000,
        ),
      );
      sensor.backgroundState = const BackgroundTrackingState(
        isServiceRunning: true,
        isTrackingEnabled: true,
        isListening: true,
        activeOwnerUserId: _ownerA,
        sensorOwnership: StepSensorOwnership.backgroundService,
        activeSensor: StepSensorKind.stepCounter,
        hasBufferedReadings: true,
        bufferedReadingCount: 3,
        lastBufferedSequence: 3,
        lastAcknowledgedSequence: 0,
        servicePhase: BackgroundServiceStartPhase.ready,
        isReady: true,
        restoredFromBoot: true,
      );

      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );

      // Point 7 boot service adopted without duplicate start; multi-day rollover
      // stayed unblocked; native spool persisted locally and acknowledged offline!
      expect(sensor.startBackgroundCalls, 0);
      expect(controller.snapshot.isBackgroundTrackingActive, isTrue);
      expect(controller.snapshot.isRolloverBlocked, isFalse);
      expect(controller.snapshot.todaySteps, 250);
      expect(sensor.spoolFor(_ownerA), isEmpty);
      expect(coordinator.pendingBatchCount, 2);

      // Continued offline walking still accumulates locally while backed off.
      sensor.emitLive(
        _counter(2050, fakeNow.add(const Duration(seconds: 1)), 43601000),
      );
      await controller.waitForPendingReadings();
      expect(controller.snapshot.todaySteps, 350);

      // Connectivity restores after backoff -> both days drain chronologically.
      fakeNow = fakeNow.add(const Duration(seconds: 10));
      repository.saveFailure = null;
      connectivity.emitRestored(fakeNow);
      await controller.waitForPendingConnectivityDrain();

      expect(coordinator.pendingBatches, isEmpty);
      expect(controller.snapshot.hasPendingSync, isFalse);
      expect(
        repository.savedDrafts
            .map((d) => '${formatStepsDate(d.calendarDate)}:${d.stepCount}')
            .toList(),
        [
          '${formatStepsDate(yesterday)}:500',
          '${formatStepsDate(fakeNow)}:350',
        ],
      );
    });
  });

  group('MethodChannelStepConnectivitySource', () {
    test(
      'degrades safely on non-Android platforms without touching channels',
      () async {
        final source = MethodChannelStepConnectivitySource(
          isAndroidOverride: false,
        );
        expect(await source.isUsableNetworkAvailable(), isFalse);
        final events = await source.onConnectivityRestored.toList();
        expect(events, isEmpty);
      },
    );

    test('parses restored events, ignores malformed payloads, and handles MissingPluginException gracefully', () async {
      const methodChannelName =
          MethodChannelStepConnectivitySource.methodChannelName;
      const eventChannelName =
          MethodChannelStepConnectivitySource.eventChannelName;

      // Without registered handlers, MissingPluginException degrades safely.
      final unbacked = MethodChannelStepConnectivitySource(
        isAndroidOverride: true,
      );
      expect(await unbacked.isUsableNetworkAvailable(), isFalse);

      // Register mock Android method & event channel handlers.
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var cancelCalls = 0;
      messenger.setMockMethodCallHandler(
        const MethodChannel(methodChannelName),
        (call) async {
          if (call.method ==
              MethodChannelStepConnectivitySource.methodIsNetworkAvailable) {
            return true;
          }
          return null;
        },
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel(eventChannelName),
        (call) async {
          if (call.method == 'cancel') {
            cancelCalls++;
          }
          return null;
        },
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(
          const MethodChannel(methodChannelName),
          null,
        );
        messenger.setMockMethodCallHandler(
          const MethodChannel(eventChannelName),
          null,
        );
      });

      final source = MethodChannelStepConnectivitySource(
        isAndroidOverride: true,
      );
      expect(await source.isUsableNetworkAvailable(), isTrue);

      final received = <StepConnectivityRestoredEvent>[];
      final sub = source.onConnectivityRestored.listen(received.add);
      await Future<void>.delayed(Duration.zero);

      const codec = StandardMethodCodec();
      // Valid restored event.
      await messenger.handlePlatformMessage(
        eventChannelName,
        codec.encodeSuccessEnvelope(<String, Object?>{
          'event': 'restored',
          'timestampMs': 1798358400000,
        }),
        (_) {},
      );
      // Malformed / unrelated payloads are safely ignored.
      await messenger.handlePlatformMessage(
        eventChannelName,
        codec.encodeSuccessEnvelope(<String, Object?>{'event': 'unknown'}),
        (_) {},
      );
      await messenger.handlePlatformMessage(
        eventChannelName,
        codec.encodeSuccessEnvelope('not_a_map'),
        (_) {},
      );
      await Future<void>.delayed(Duration.zero);

      expect(received, hasLength(1));
      expect(
        received.single.occurredAt,
        DateTime.fromMillisecondsSinceEpoch(1798358400000, isUtc: true),
      );

      await sub.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(cancelCalls, 1);
    });
  });
}
