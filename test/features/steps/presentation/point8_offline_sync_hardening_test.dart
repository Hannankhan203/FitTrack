import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/pending_step_sync_batch.dart';
import 'package:fittrack/features/steps/domain/step_connectivity_source.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_sync_diagnostics.dart';
import 'package:fittrack/features/steps/domain/step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_scope.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/pump_until_complete.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

class _MemCheckpointKv implements StepCheckpointKeyValueStore {
  final Map<String, String> values = <String, String>{};
  final List<String> events = <String>[];
  bool failWrites = false;

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    events.add('checkpoint_write');
    if (failWrites) return false;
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
  bool failWrites = false;

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    events.add('queue_write');
    if (failWrites) return false;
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
  bool networkAvailable = true;

  late final StreamController<StepConnectivityRestoredEvent> _controller =
      StreamController<StepConnectivityRestoredEvent>.broadcast(
        onListen: () => activeListeners++,
        onCancel: () => activeListeners--,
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

class _HardeningStepsRepository implements DailyStepsRepository {
  _HardeningStepsRepository({required this.clock});

  final DateTime Function() clock;
  String activeOwner = _ownerA;
  DailyStepsFailureKind? saveFailure;
  DailyStepsFailureKind? getForDateFailure;
  Completer<void>? saveBlocker;
  void Function()? onSaveEntered;

  final Map<String, DailyStepRecord> records = <String, DailyStepRecord>{};
  final List<DailyStepRecordDraft> savedDrafts = <DailyStepRecordDraft>[];
  int saveCalls = 0;
  int getForDateCalls = 0;
  int activeSaveCalls = 0;
  int maxConcurrentSaveCalls = 0;
  int _nextRecordSuffix = 1000;

  String _nextRecordId() {
    final suffix = (_nextRecordSuffix++).toString().padLeft(12, '0');
    return '123e4567-e89b-42d3-a456-$suffix';
  }

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async {
    getForDateCalls++;
    if (getForDateFailure != null) {
      return DailyStepsFailure<DailyStepRecord?>(getForDateFailure!);
    }
    return DailyStepsSuccess<DailyStepRecord?>(
      records[formatStepsDate(calendarDate)],
    );
  }

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) async {
    final items = records.values.toList()
      ..sort((a, b) => b.calendarDate.compareTo(a.calendarDate));
    return DailyStepsSuccess<List<DailyStepRecord>>(items);
  }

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
    savedDrafts.add(draft);
    onSaveEntered?.call();
    try {
      final blocker = saveBlocker;
      if (blocker != null) {
        await blocker.future;
      }
      if (saveFailure != null) {
        return DailyStepsFailure<DailyStepRecord>(saveFailure!);
      }

      final dateKey = formatStepsDate(draft.calendarDate);
      final existing = records[dateKey];
      if (existing != null) {
        if (updateRecordId == null || existing.id != updateRecordId) {
          return const DailyStepsFailure<DailyStepRecord>(
            DailyStepsFailureKind.conflict,
          );
        }
        if (expectedUpdatedAt != null &&
            !existing.updatedAt.isAtSameMomentAs(expectedUpdatedAt.toUtc())) {
          return const DailyStepsFailure<DailyStepRecord>(
            DailyStepsFailureKind.conflict,
          );
        }
        final updated = DailyStepRecord(
          id: existing.id,
          ownerUserId: existing.ownerUserId,
          calendarDate: draft.calendarDate,
          stepCount: draft.stepCount,
          source: draft.source,
          createdAt: existing.createdAt,
          updatedAt: clock().toUtc(),
        );
        records[dateKey] = updated;
        return DailyStepsSuccess<DailyStepRecord>(updated);
      }

      if (updateRecordId != null) {
        return const DailyStepsFailure<DailyStepRecord>(
          DailyStepsFailureKind.notFound,
        );
      }

      final now = clock().toUtc();
      final created = DailyStepRecord(
        id: _nextRecordId(),
        ownerUserId: activeOwner,
        calendarDate: draft.calendarDate,
        stepCount: draft.stepCount,
        source: draft.source,
        createdAt: now,
        updatedAt: now,
      );
      records[dateKey] = created;
      return DailyStepsSuccess<DailyStepRecord>(created);
    } finally {
      activeSaveCalls--;
    }
  }

  @override
  Future<DailyStepsResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    records.removeWhere((_, value) => value.id == id);
    return const DailyStepsSuccess<void>(null);
  }

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async =>
      const DailyStepsSuccess<StepGoal?>(null);

  @override
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft) async {
    final now = clock().toUtc();
    return DailyStepsSuccess<StepGoal>(
      StepGoal(
        userId: activeOwner,
        dailyTarget: draft.dailyTarget,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }
}

final class _RecordedVerifiedAck {
  const _RecordedVerifiedAck({
    required this.ownerUserId,
    required this.upToSequence,
    required this.expectedLastReadingId,
  });

  final String ownerUserId;
  final int upToSequence;
  final String? expectedLastReadingId;
}

class _VerifiedSpoolFakeSensorSource
    implements VerifiedSpoolAckStepSensorSource {
  final StreamController<StepSensorReading> _stream =
      StreamController<StepSensorReading>.broadcast();

  StepSensorCapabilities capabilities = const StepSensorCapabilities(
    isSupported: true,
    hasStepCounter: true,
    hasStepDetector: false,
    preferredSensor: StepSensorKind.stepCounter,
  );
  StepPermissionState permission = StepPermissionState.granted;

  final Map<String, List<BufferedStepReading>> spoolByOwner =
      <String, List<BufferedStepReading>>{};
  final List<_RecordedVerifiedAck> verifiedAcks = <_RecordedVerifiedAck>[];
  final List<String> events = <String>[];

  BufferedReadingsDrainStatus? forcedDrainStatus;
  BufferedReadingsAckStatus? forcedAckStatus;
  String? reportedNativeSpoolFailure;
  Completer<void>? drainBlocker;
  bool failNextAckWithException = false;

  void emitLive(StepSensorReading reading) => _stream.add(reading);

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
    started: capabilities.isSupported && permission.isAllowed,
    status: capabilities.isSupported && permission.isAllowed
        ? StepTrackingStatus.listening
        : StepTrackingStatus.idle,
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
  }) async => const BackgroundTrackingStartResult.unsupported();

  @override
  Future<BackgroundTrackingStopResult> stopBackgroundTracking({
    String? ownerUserId,
    bool forceStop = false,
  }) async => const BackgroundTrackingStopResult.notActive();

  @override
  Future<BackgroundTrackingState> getBackgroundTrackingState() async {
    if (reportedNativeSpoolFailure != null) {
      return BackgroundTrackingState(
        isServiceRunning: false,
        isTrackingEnabled: true,
        isListening: false,
        activeOwnerUserId: _ownerA,
        sensorOwnership: StepSensorOwnership.stopped,
        activeSensor: StepSensorKind.stepCounter,
        hasBufferedReadings: false,
        bufferedReadingCount: 0,
        lastBufferedSequence: 0,
        lastAcknowledgedSequence: 0,
        servicePhase: BackgroundServiceStartPhase.stopped,
        lastSpoolFailureStatus: reportedNativeSpoolFailure,
      );
    }
    return const BackgroundTrackingState.inactive();
  }

  @override
  Future<BufferedReadingsDrainResult> drainBufferedReadings({
    required String ownerUserId,
  }) async {
    final blocker = drainBlocker;
    if (blocker != null) {
      await blocker.future;
    }
    if (forcedDrainStatus != null) {
      return BufferedReadingsDrainResult.empty(
        status: forcedDrainStatus!,
        ownerUserId: ownerUserId,
      );
    }
    final normalized = ownerUserId.trim().toLowerCase();
    final entries = List<BufferedStepReading>.of(
      spoolByOwner[normalized] ?? const <BufferedStepReading>[],
    );
    if (entries.isEmpty) {
      return BufferedReadingsDrainResult.empty(
        status: BufferedReadingsDrainStatus.ok,
        ownerUserId: normalized,
      );
    }
    return BufferedReadingsDrainResult(
      status: BufferedReadingsDrainStatus.ok,
      ownerUserId: normalized,
      readings: entries,
      lastBufferedSequence: entries.last.sequence,
      lastAcknowledgedSequence: 0,
    );
  }

  @override
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadings({
    required String ownerUserId,
    required int upToSequence,
  }) => acknowledgeBufferedReadingsVerified(
    ownerUserId: ownerUserId,
    upToSequence: upToSequence,
  );

  @override
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadingsVerified({
    required String ownerUserId,
    required int upToSequence,
    String? expectedLastReadingId,
  }) async {
    events.add('native_ack:$upToSequence:${expectedLastReadingId ?? ""}');
    verifiedAcks.add(
      _RecordedVerifiedAck(
        ownerUserId: ownerUserId,
        upToSequence: upToSequence,
        expectedLastReadingId: expectedLastReadingId,
      ),
    );
    if (failNextAckWithException) {
      failNextAckWithException = false;
      throw StateError('Simulated crash before native ack completes');
    }
    if (forcedAckStatus != null) {
      return BufferedReadingsAckResult(
        acknowledged: forcedAckStatus == BufferedReadingsAckStatus.ok,
        status: forcedAckStatus!,
        acknowledgedCount: 0,
        lastAcknowledgedSequence: 0,
      );
    }
    final normalized = ownerUserId.trim().toLowerCase();
    final entries = spoolByOwner[normalized] ?? <BufferedStepReading>[];
    final matching = entries
        .where((e) => e.sequence == upToSequence)
        .cast<BufferedStepReading?>()
        .firstOrNull;
    if (expectedLastReadingId != null &&
        matching != null &&
        matching.readingId != expectedLastReadingId) {
      return const BufferedReadingsAckResult(
        acknowledged: false,
        status: BufferedReadingsAckStatus.invalidSequence,
        acknowledgedCount: 0,
        lastAcknowledgedSequence: 0,
      );
    }
    final before = entries.length;
    entries.removeWhere((e) => e.sequence <= upToSequence);
    spoolByOwner[normalized] = entries;
    return BufferedReadingsAckResult(
      acknowledged: true,
      status: BufferedReadingsAckStatus.ok,
      acknowledgedCount: before - entries.length,
      lastAcknowledgedSequence: upToSequence,
    );
  }

  @override
  Future<BackgroundTrackingStopResult> clearBackgroundOwnerState({
    String? ownerUserId,
    bool forceStop = false,
  }) async => const BackgroundTrackingStopResult.notActive();

  @override
  Future<BackgroundNotificationUpdateResult> updateBackgroundNotification({
    required String ownerUserId,
    required String title,
    required String body,
  }) async => const BackgroundNotificationUpdateResult.notActive();

  @override
  Future<BootRestoreSyncResult> syncBootRestoreState({
    required String ownerUserId,
    required bool trackingEnabled,
    required bool hasPendingPriorDayBlock,
    String? lastKnownStepDate,
  }) async => const BootRestoreSyncResult(
    succeeded: true,
    status: BootRestoreSyncStatus.ok,
    eligible: true,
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

class _HookedQueueStore implements StepSyncQueueStore {
  _HookedQueueStore(this._delegate);

  final StepSyncQueueStore _delegate;
  StepSyncQueueStoreFailureKind? forcedEnqueueFailure;
  StepSyncQueueStoreFailureKind? forcedUpdateFailure;
  Future<void> Function(String ownerUserId, DateTime calendarDate)?
  onBeforeUpdateBatch;

  @override
  int get maxPendingBatches => _delegate.maxPendingBatches;

  @override
  Future<StepSyncQueueStoreResult<List<PendingStepSyncBatch>>> load({
    required String ownerUserId,
  }) => _delegate.load(ownerUserId: ownerUserId);

  @override
  Future<StepSyncQueueStoreResult<List<PendingStepSyncBatch>>> saveAll({
    required String ownerUserId,
    required List<PendingStepSyncBatch> batches,
  }) => _delegate.saveAll(ownerUserId: ownerUserId, batches: batches);

  @override
  Future<StepSyncQueueStoreResult<PendingStepSyncBatch>> enqueueOrCoalesce({
    required PendingStepSyncBatch batch,
  }) async {
    final failure = forcedEnqueueFailure;
    if (failure != null) {
      return StepSyncQueueStoreFailure<PendingStepSyncBatch>(failure);
    }
    return _delegate.enqueueOrCoalesce(batch: batch);
  }

  @override
  Future<StepSyncQueueStoreResult<PendingStepSyncBatch?>> updateBatch({
    required String ownerUserId,
    required DateTime calendarDate,
    required PendingStepSyncBatch? Function(PendingStepSyncBatch existing)
    transform,
  }) async {
    final hook = onBeforeUpdateBatch;
    if (hook != null) {
      await hook(ownerUserId, calendarDate);
    }
    final failure = forcedUpdateFailure;
    if (failure != null) {
      return StepSyncQueueStoreFailure<PendingStepSyncBatch?>(failure);
    }
    return _delegate.updateBatch(
      ownerUserId: ownerUserId,
      calendarDate: calendarDate,
      transform: transform,
    );
  }

  @override
  Future<StepSyncQueueStoreResult<bool>> removeBatch({
    required String ownerUserId,
    required DateTime calendarDate,
    String? expectedBatchId,
  }) => _delegate.removeBatch(
    ownerUserId: ownerUserId,
    calendarDate: calendarDate,
    expectedBatchId: expectedBatchId,
  );

  @override
  Future<StepSyncQueueStoreResult<void>> clear({required String ownerUserId}) =>
      _delegate.clear(ownerUserId: ownerUserId);
}

class _HardeningHarness {
  _HardeningHarness({
    DateTime? initialTime,
    int maxPendingBatches = LocalStepSyncQueueStore.defaultMaxPendingBatches,
    bool includeConnectivity = true,
    int stepThreshold = 10,
    StepSyncQueueStore? Function(LocalStepSyncQueueStore delegate)?
    wrapQueueStore,
  }) : now = initialTime ?? DateTime(2026, 12, 29, 12, 0),
       checkpointKv = _MemCheckpointKv(),
       queueKv = _MemQueueKv(),
       prefsKv = _MemPrefsKv(),
       sensor = _VerifiedSpoolFakeSensorSource(),
       connectivity = includeConnectivity ? _FakeConnectivitySource() : null,
       timers = <_ControllableTimer>[] {
    repo = _HardeningStepsRepository(clock: () => now);
    checkpointStore = LocalStepCheckpointStore(store: checkpointKv);
    queueStore = LocalStepSyncQueueStore(
      store: queueKv,
      maxPendingBatches: maxPendingBatches,
    );
    effectiveQueueStore = wrapQueueStore == null
        ? queueStore
        : (wrapQueueStore(queueStore) ?? queueStore);
    prefsStore = LocalStepTrackingPreferencesStore(store: prefsKv);
    coordinator = AutomaticStepSyncCoordinator(
      repository: repo,
      checkpointStore: checkpointStore,
      syncQueueStore: effectiveQueueStore,
      policy: AutomaticStepSyncPolicy(
        stepThreshold: stepThreshold,
        debounceInterval: const Duration(seconds: 30),
      ),
      clock: () => now,
      timerFactory: (duration, callback) {
        final timer = _ControllableTimer(duration, callback);
        timers.add(timer);
        return timer;
      },
    );
    controller = AutomaticStepTrackerController(
      sensorSource: sensor,
      preferencesStore: prefsStore,
      syncCoordinator: coordinator,
      connectivitySource: connectivity,
      clock: () => now,
    );
  }

  DateTime now;
  final _MemCheckpointKv checkpointKv;
  final _MemQueueKv queueKv;
  final _MemPrefsKv prefsKv;
  final _VerifiedSpoolFakeSensorSource sensor;
  final _FakeConnectivitySource? connectivity;
  final List<_ControllableTimer> timers;

  late final _HardeningStepsRepository repo;
  late final LocalStepCheckpointStore checkpointStore;
  late final LocalStepSyncQueueStore queueStore;
  late final StepSyncQueueStore effectiveQueueStore;
  late final LocalStepTrackingPreferencesStore prefsStore;
  late final AutomaticStepSyncCoordinator coordinator;
  late final AutomaticStepTrackerController controller;

  Future<void> dispose() async {
    controller.dispose();
    await sensor.close();
    await connectivity?.close();
  }
}

Widget _wrapStepsPage({
  required AutomaticStepTrackerController controller,
  required DailyStepsRepository repository,
}) {
  return FitTrackMotionScope(
    config: const FitTrackMotionConfig(reducedMotion: true),
    child: MaterialApp(
      theme: AppTheme.light,
      home: AutomaticStepTrackerScope(
        controller: controller,
        child: DailyStepsPage(
          repository: repository,
          trackingController: controller,
        ),
      ),
    ),
  );
}

void main() {
  group('End-to-end durability & native spool verification', () {
    test(
      'forwards expectedLastReadingId on native ack only after checkpoint and queue persist, and never acks on queue write failure',
      () async {
        final h = _HardeningHarness(stepThreshold: 100);
        try {
          await h.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
          final t0 = DateTime(2026, 12, 29, 9, 0);
          h.sensor.spoolByOwner[_ownerA] = <BufferedStepReading>[
            BufferedStepReading(
              sequence: 1,
              readingId: 'rid-101',
              ownerUserId: _ownerA,
              reading: StepSensorReading(
                sensorKind: StepSensorKind.stepCounter,
                rawValue: 2000,
                timestamp: t0,
                elapsedRealtimeMs: 1000,
              ),
            ),
            BufferedStepReading(
              sequence: 2,
              readingId: 'rid-102',
              ownerUserId: _ownerA,
              reading: StepSensorReading(
                sensorKind: StepSensorKind.stepCounter,
                rawValue: 2045,
                timestamp: t0.add(const Duration(seconds: 20)),
                elapsedRealtimeMs: 21000,
              ),
            ),
          ];

          // 1) Queue write failure must prevent native spool acknowledgement.
          h.queueKv.failWrites = true;
          await h.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerA,
            generation: 1,
          );
          expect(h.sensor.verifiedAcks, isEmpty);
          expect(h.sensor.spoolByOwner[_ownerA], hasLength(2));
          expect(
            h.controller.snapshot.syncStatus,
            StepSyncDisplayStatus.actionRequired,
          );
          expect(
            h.controller.snapshot.syncActionRequiredReason,
            StepSyncActionReason.storageIssue,
          );

          // 2) Once queue storage recovers, recovery persists locally and
          //    acknowledges with exact sequence + expectedLastReadingId.
          h.queueKv.failWrites = false;
          h.checkpointKv.events.clear();
          h.queueKv.events.clear();
          h.sensor.events.clear();

          await h.controller.refreshCapabilities();
          expect(h.sensor.verifiedAcks, hasLength(1));
          expect(h.sensor.verifiedAcks.single.ownerUserId, _ownerA);
          expect(h.sensor.verifiedAcks.single.upToSequence, 2);
          expect(h.sensor.verifiedAcks.single.expectedLastReadingId, 'rid-102');
          expect(h.sensor.spoolByOwner[_ownerA], isEmpty);
          expect(h.controller.snapshot.todaySteps, 45);
          expect(h.checkpointKv.events, isNotEmpty);
          expect(h.queueKv.events, isNotEmpty);
        } finally {
          await h.dispose();
        }
      },
    );

    test(
      'crash between local persistence and native ack never double-counts redelivered readings on restart',
      () async {
        final checkpointKv = _MemCheckpointKv();
        final queueKv = _MemQueueKv();
        final prefsKv = _MemPrefsKv();
        final sensor = _VerifiedSpoolFakeSensorSource();
        final now = DateTime(2026, 12, 29, 10, 0);
        final repo = _HardeningStepsRepository(clock: () => now)
          ..saveFailure = DailyStepsFailureKind.unavailable;

        final prefsStore = LocalStepTrackingPreferencesStore(store: prefsKv);
        await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);

        sensor.spoolByOwner[_ownerA] = <BufferedStepReading>[
          BufferedStepReading(
            sequence: 1,
            readingId: 'crash-rid-1',
            ownerUserId: _ownerA,
            reading: StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 500,
              timestamp: now.subtract(const Duration(minutes: 5)),
              elapsedRealtimeMs: 5000,
            ),
          ),
          BufferedStepReading(
            sequence: 2,
            readingId: 'crash-rid-2',
            ownerUserId: _ownerA,
            reading: StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 560,
              timestamp: now.subtract(const Duration(minutes: 4)),
              elapsedRealtimeMs: 65000,
            ),
          ),
        ];

        // First run: local persistence succeeds, then native ack throws
        // (simulating crash right before native ack persists).
        sensor.failNextAckWithException = true;
        final coordinator1 = AutomaticStepSyncCoordinator(
          repository: repo,
          checkpointStore: LocalStepCheckpointStore(store: checkpointKv),
          syncQueueStore: LocalStepSyncQueueStore(store: queueKv),
          clock: () => now,
        );
        final controller1 = AutomaticStepTrackerController(
          sensorSource: sensor,
          preferencesStore: prefsStore,
          syncCoordinator: coordinator1,
          clock: () => now,
        );
        await controller1.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 1,
        );
        expect(controller1.snapshot.todaySteps, 60);
        // Spool still retains unacknowledged readings because ack threw.
        expect(sensor.spoolByOwner[_ownerA], hasLength(2));
        controller1.dispose();

        // Second run (cold restart): same unacknowledged spool entries are
        // redelivered; persisted lastAppliedSpoolSequence deduplicates them.
        final coordinator2 = AutomaticStepSyncCoordinator(
          repository: repo,
          checkpointStore: LocalStepCheckpointStore(store: checkpointKv),
          syncQueueStore: LocalStepSyncQueueStore(store: queueKv),
          clock: () => now.add(const Duration(minutes: 1)),
        );
        final controller2 = AutomaticStepTrackerController(
          sensorSource: sensor,
          preferencesStore: prefsStore,
          syncCoordinator: coordinator2,
          clock: () => now.add(const Duration(minutes: 1)),
        );
        await controller2.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 2,
        );

        expect(controller2.snapshot.todaySteps, 60);
        expect(sensor.spoolByOwner[_ownerA], isEmpty);

        // Now go online and verify remote receives exact 60 steps (no 120).
        repo.saveFailure = null;
        await coordinator2.flush(
          ownerUserId: _ownerA,
          respectRetrySchedule: false,
        );
        expect(repo.records['2026-12-29']?.stepCount, 60);

        controller2.dispose();
        await sensor.close();
      },
    );

    test(
      'queue capacity exhaustion during multi-day rollover preserves prior-day checkpoint and records diagnostic',
      () async {
        // Capacity = 1 batch so adding a second distinct offline day triggers
        // capacityExceeded safely without discarding prior-day data.
        final h = _HardeningHarness(
          initialTime: DateTime(2026, 12, 29, 10, 0),
          maxPendingBatches: 1,
        );
        try {
          h.repo.saveFailure = DailyStepsFailureKind.unavailable;
          await h.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);

          // Pre-seed 1 queued batch for Dec 27 (fills queue capacity of 1).
          final dec27 = DateTime.utc(2026, 12, 27);
          final seeded = await h.queueStore.enqueueOrCoalesce(
            batch: PendingStepSyncBatch(
              batchId: 'batch-dec27',
              ownerUserId: _ownerA,
              calendarDate: dec27,
              targetStepCount: 1200,
              firstQueuedAt: DateTime.utc(2026, 12, 27, 20, 0),
              lastUpdatedAt: DateTime.utc(2026, 12, 27, 20, 0),
            ),
          );
          expect(seeded, isA<StepSyncQueueStoreSuccess<PendingStepSyncBatch>>());

          // Pre-seed unsynchronized Dec 28 checkpoint.
          final dec28 = DateTime.utc(2026, 12, 28);
          await h.checkpointStore.save(
            DailyStepCheckpoint(
              ownerUserId: _ownerA,
              calendarDate: dec28,
              accumulatedSteps: 850,
              sensorKind: StepSensorKind.stepCounter,
              lastCounterValue: 3850,
              lastElapsedRealtimeMs: 90000,
              lastEventTimestamp: DateTime.utc(2026, 12, 28, 23, 50),
              updatedAt: DateTime.utc(2026, 12, 28, 23, 50),
              pendingSync: true,
            ),
          );

          await h.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerA,
            generation: 1,
          );

          // Prior-day Dec 28 checkpoint MUST be preserved (never silently dropped).
          expect(h.controller.snapshot.isRolloverBlocked, isTrue);
          expect(h.controller.snapshot.pendingPriorDaySteps, 850);
          expect(
            h.controller.snapshot.syncStatus,
            StepSyncDisplayStatus.actionRequired,
          );
          expect(
            h.controller.snapshot.syncActionRequiredReason,
            StepSyncActionReason.storageIssue,
          );
          expect(
            h.controller.syncDiagnostics.any(
              (d) =>
                  d.category ==
                  StepSyncDiagnosticCategory.pendingQueueCapacityExhausted,
            ),
            isTrue,
          );
        } finally {
          await h.dispose();
        }
      },
    );

    test(
      'corrupt queue storage and corrupt native spool never report Synced',
      () async {
        // 1) Corrupt durable queue storage.
        final hQueue = _HardeningHarness();
        try {
          await hQueue.prefsStore.setEnabled(
            ownerUserId: _ownerA,
            enabled: true,
          );
          final key = LocalStepSyncQueueStore.storageKeyForOwner(_ownerA);
          hQueue.queueKv.values[key] = '{"schemaVersion":1,"batches":[bad';

          await hQueue.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerA,
            generation: 1,
          );

          expect(hQueue.controller.snapshot.hasSyncStorageIssue, isTrue);
          expect(
            hQueue.controller.snapshot.syncStatus,
            StepSyncDisplayStatus.actionRequired,
          );
          expect(
            hQueue.controller.snapshot.syncActionRequiredReason,
            StepSyncActionReason.storageIssue,
          );
          expect(
            hQueue.controller.syncDiagnostics.any(
              (d) =>
                  d.category ==
                  StepSyncDiagnosticCategory.pendingQueueCorruption,
            ),
            isTrue,
          );
          // Original corrupt JSON is preserved untouched.
          expect(
            hQueue.queueKv.values[key],
            '{"schemaVersion":1,"batches":[bad',
          );
        } finally {
          await hQueue.dispose();
        }

        // 2) Corrupt native spool storage.
        final hSpool = _HardeningHarness();
        try {
          await hSpool.prefsStore.setEnabled(
            ownerUserId: _ownerA,
            enabled: true,
          );
          hSpool.sensor.forcedDrainStatus =
              BufferedReadingsDrainStatus.corruptStorage;

          await hSpool.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerA,
            generation: 1,
          );

          expect(hSpool.controller.snapshot.hasSyncStorageIssue, isTrue);
          expect(
            hSpool.controller.snapshot.syncStatus,
            StepSyncDisplayStatus.actionRequired,
          );
          expect(
            hSpool.controller.snapshot.syncActionRequiredReason,
            StepSyncActionReason.storageIssue,
          );
          expect(
            hSpool.controller.syncDiagnostics.any(
              (d) =>
                  d.category ==
                  StepSyncDiagnosticCategory.nativeSpoolPersistenceFailure,
            ),
            isTrue,
          );
        } finally {
          await hSpool.dispose();
        }
      },
    );
  });

  group('Conflict reconciliation hardening', () {
    test(
      'historical manual reconciliation does not clobber today active accumulator and preserves lastAppliedSpoolSequence',
      () async {
        final h = _HardeningHarness(
          initialTime: DateTime(2026, 12, 29, 12, 0),
          stepThreshold: 500,
        );
        try {
          await h.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);

          final yesterday = DateTime.utc(2026, 12, 28);
          // Remote already has an authoritative manual record for yesterday.
          h.repo.records['2026-12-28'] = DailyStepRecord(
            id: '123e4567-e89b-42d3-a456-426614174777',
            ownerUserId: _ownerA,
            calendarDate: yesterday,
            stepCount: 4100,
            source: StepRecordingSource.manual,
            createdAt: DateTime.utc(2026, 12, 28, 21, 0),
            updatedAt: DateTime.utc(2026, 12, 28, 21, 0),
          );

          // Queue has a delayed device batch for yesterday with higher count.
          await h.queueStore.enqueueOrCoalesce(
            batch: PendingStepSyncBatch(
              batchId: 'batch-yesterday',
              ownerUserId: _ownerA,
              calendarDate: yesterday,
              targetStepCount: 5200,
              firstQueuedAt: DateTime.utc(2026, 12, 28, 22, 0),
              lastUpdatedAt: DateTime.utc(2026, 12, 28, 22, 0),
            ),
          );

          // Today has an active checkpoint with lastAppliedSpoolSequence == 9.
          await h.checkpointStore.save(
            DailyStepCheckpoint(
              ownerUserId: _ownerA,
              calendarDate: DateTime.utc(2026, 12, 29),
              accumulatedSteps: 250,
              sensorKind: StepSensorKind.stepCounter,
              lastCounterValue: 10250,
              lastElapsedRealtimeMs: 50000,
              lastEventTimestamp: DateTime(2026, 12, 29, 11, 55),
              updatedAt: DateTime(2026, 12, 29, 11, 55),
              pendingSync: true,
              lastAppliedSpoolSequence: 9,
            ),
          );

          await h.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerA,
            generation: 1,
          );

          // Yesterday's manual record MUST remain authoritative (4100, not 5200).
          expect(h.repo.records['2026-12-28']?.stepCount, 4100);
          expect(
            h.repo.records['2026-12-28']?.source,
            StepRecordingSource.manual,
          );
          // Today's active checkpoint & lastAppliedSpoolSequence remain intact.
          expect(h.coordinator.currentCheckpoint?.lastAppliedSpoolSequence, 9);
          expect(h.controller.snapshot.todaySteps, 250);

          // Live reading on today's counter continues smoothly from 10250 -> 10275 (+25 = 275).
          h.sensor.emitLive(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 10275,
              timestamp: DateTime(2026, 12, 29, 12, 1),
              elapsedRealtimeMs: 110000,
            ),
          );
          await h.controller.waitForPendingReadings();
          expect(h.controller.snapshot.todaySteps, 275);
        } finally {
          await h.dispose();
        }
      },
    );

    test(
      'health_integration conflict preserves local batch safely without spinning and surfaces actionRequired',
      () async {
        final h = _HardeningHarness(
          initialTime: DateTime(2026, 12, 29, 12, 0),
        );
        try {
          await h.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);

          final dec28 = DateTime.utc(2026, 12, 28);
          h.repo.records['2026-12-28'] = DailyStepRecord(
            id: '123e4567-e89b-42d3-a456-426614174888',
            ownerUserId: _ownerA,
            calendarDate: dec28,
            stepCount: 7000,
            source: StepRecordingSource.healthIntegration,
            createdAt: DateTime.utc(2026, 12, 28, 18, 0),
            updatedAt: DateTime.utc(2026, 12, 28, 18, 0),
          );

          await h.queueStore.enqueueOrCoalesce(
            batch: PendingStepSyncBatch(
              batchId: 'batch-health-conflict',
              ownerUserId: _ownerA,
              calendarDate: dec28,
              targetStepCount: 7400,
              firstQueuedAt: DateTime.utc(2026, 12, 28, 19, 0),
              lastUpdatedAt: DateTime.utc(2026, 12, 28, 19, 0),
            ),
          );

          await h.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerA,
            generation: 1,
          );

          // Health integration record is NEVER overwritten.
          expect(h.repo.records['2026-12-28']?.stepCount, 7000);
          expect(
            h.repo.records['2026-12-28']?.source,
            StepRecordingSource.healthIntegration,
          );
          // Batch preserved durably with conflict failure and zero retry spin.
          expect(h.coordinator.pendingBatches, hasLength(1));
          expect(
            h.coordinator.pendingBatches.single.lastFailureKind,
            DailyStepsFailureKind.conflict,
          );
          expect(h.coordinator.nextScheduledRetryAt, isNull);
          expect(h.controller.snapshot.hasAuthoritativeSyncConflict, isTrue);
          expect(
            h.controller.snapshot.syncStatus,
            StepSyncDisplayStatus.actionRequired,
          );
          expect(
            h.controller.snapshot.syncActionRequiredReason,
            StepSyncActionReason.authoritativeConflict,
          );
          expect(
            h.controller.syncDiagnostics.any(
              (d) =>
                  d.category ==
                  StepSyncDiagnosticCategory.authoritativeRecordConflict,
            ),
            isTrue,
          );

          // Subsequent connectivity restore does not spin-retry the conflict.
          final savesBefore = h.repo.saveCalls;
          h.connectivity!.emitRestored(h.now.add(const Duration(minutes: 5)));
          await h.controller.waitForPendingConnectivityDrain();
          expect(h.repo.saveCalls, savesBefore);
        } finally {
          await h.dispose();
        }
      },
    );

    test(
      'device-vs-device higher remote reconciliation preserves lastAppliedSpoolSequence',
      () async {
        final h = _HardeningHarness(
          initialTime: DateTime(2026, 12, 29, 12, 0),
        );
        try {
          await h.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);

          final today = DateTime.utc(2026, 12, 29);
          h.repo.records['2026-12-29'] = DailyStepRecord(
            id: '123e4567-e89b-42d3-a456-426614174899',
            ownerUserId: _ownerA,
            calendarDate: today,
            stepCount: 3000,
            source: StepRecordingSource.device,
            createdAt: DateTime.utc(2026, 12, 29, 11, 0),
            updatedAt: DateTime.utc(2026, 12, 29, 11, 30),
          );

          await h.checkpointStore.save(
            DailyStepCheckpoint(
              ownerUserId: _ownerA,
              calendarDate: today,
              accumulatedSteps: 1200,
              sensorKind: StepSensorKind.stepCounter,
              lastCounterValue: 5200,
              lastElapsedRealtimeMs: 60000,
              lastEventTimestamp: DateTime.utc(2026, 12, 29, 11, 50),
              updatedAt: DateTime.utc(2026, 12, 29, 11, 50),
              pendingSync: true,
              lastAppliedSpoolSequence: 14,
            ),
          );

          await h.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerA,
            generation: 1,
          );
          await h.coordinator.flush(
            ownerUserId: _ownerA,
            respectRetrySchedule: false,
          );

          expect(h.controller.snapshot.todaySteps, 3000);
          expect(h.coordinator.currentCheckpoint?.lastAppliedSpoolSequence, 14);
          expect(
            h.controller.snapshot.syncStatus,
            StepSyncDisplayStatus.synced,
          );
        } finally {
          await h.dispose();
        }
      },
    );
  });

  group('Retry scheduling, concurrency & lifecycle safeguards', () {
    test(
      'connectivity restoration during active sync coalesces into at most one serialized follow-up pass without bypassing nextRetryAt',
      () async {
        final h = _HardeningHarness(
          initialTime: DateTime(2026, 12, 29, 12, 0),
          stepThreshold: 100,
        );
        try {
          await h.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);

          final dec27 = DateTime.utc(2026, 12, 27);
          final dec28 = DateTime.utc(2026, 12, 28);
          await h.queueStore.enqueueOrCoalesce(
            batch: PendingStepSyncBatch(
              batchId: 'batch-1',
              ownerUserId: _ownerA,
              calendarDate: dec27,
              targetStepCount: 500,
              firstQueuedAt: DateTime.utc(2026, 12, 27, 20, 0),
              lastUpdatedAt: DateTime.utc(2026, 12, 27, 20, 0),
            ),
          );

          final enteredFirst = Completer<void>();
          final releaseFirst = Completer<void>();
          h.repo.saveBlocker = releaseFirst;
          h.repo.onSaveEntered = () {
            if (!enteredFirst.isCompleted) {
              enteredFirst.complete();
            }
          };

          final initFuture = h.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerA,
            generation: 1,
          );
          await enteredFirst.future;
          expect(h.controller.snapshot.isSyncing, isTrue);
          expect(
            h.controller.snapshot.syncStatus,
            StepSyncDisplayStatus.syncing,
          );

          // While first sync is in flight, enqueue a second day and fire 3
          // burst connectivity restorations + an app resume.
          await h.queueStore.enqueueOrCoalesce(
            batch: PendingStepSyncBatch(
              batchId: 'batch-2',
              ownerUserId: _ownerA,
              calendarDate: dec28,
              targetStepCount: 800,
              firstQueuedAt: DateTime.utc(2026, 12, 28, 20, 0),
              lastUpdatedAt: DateTime.utc(2026, 12, 28, 20, 0),
            ),
          );
          // Re-load second batch into coordinator by calling recordAutomaticUpdate
          // via a live reading, and emit burst connectivity signals.
          h.connectivity!.emitRestored(h.now);
          h.connectivity!.emitRestored(h.now.add(const Duration(seconds: 1)));
          h.connectivity!.emitRestored(h.now.add(const Duration(seconds: 2)));

          // Release active upload; zero overlapping repository writes allowed.
          h.repo.saveBlocker = null;
          releaseFirst.complete();
          await initFuture;
          await h.controller.waitForPendingConnectivityDrain();

          expect(h.repo.maxConcurrentSaveCalls, 1);
          expect(h.repo.records['2026-12-27']?.stepCount, 500);
          expect(h.controller.snapshot.isSyncing, isFalse);

          // Now simulate transient failure with backoff and prove connectivity
          // burst respects persisted nextRetryAt instead of spinning.
          h.repo.saveFailure = DailyStepsFailureKind.unavailable;
          await h.coordinator.onConnectivityRestored(ownerUserId: _ownerA);
          // Seed a fresh pending reading so backoff applies.
          h.sensor.emitLive(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 1000,
              timestamp: h.now,
              elapsedRealtimeMs: 1000,
            ),
          );
          h.sensor.emitLive(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 1120,
              timestamp: h.now.add(const Duration(seconds: 2)),
              elapsedRealtimeMs: 3000,
            ),
          );
          await h.controller.waitForPendingReadings();
          final savesAfterFirstFailure = h.repo.saveCalls;
          expect(h.controller.snapshot.nextSyncRetryAt, isNotNull);
          expect(
            h.controller.snapshot.syncStatus,
            StepSyncDisplayStatus.retryScheduled,
          );

          // Connectivity burst BEFORE nextRetryAt must NOT trigger extra saves.
          h.connectivity!.emitRestored(h.now.add(const Duration(seconds: 1)));
          await h.controller.waitForPendingConnectivityDrain();
          expect(h.repo.saveCalls, savesAfterFirstFailure);
        } finally {
          await h.dispose();
        }
      },
    );

    test(
      'owner switch and disposal clear diagnostics, cancel timers, and isolate connectivity listeners',
      () async {
        final h = _HardeningHarness(
          initialTime: DateTime(2026, 12, 29, 12, 0),
          stepThreshold: 10,
        );
        try {
          h.repo.saveFailure = DailyStepsFailureKind.unavailable;
          await h.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);

          await h.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerA,
            generation: 1,
          );
          expect(h.connectivity!.activeListeners, 1);

          h.sensor.emitLive(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 500,
              timestamp: h.now,
              elapsedRealtimeMs: 1000,
            ),
          );
          h.sensor.emitLive(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 530,
              timestamp: h.now.add(const Duration(seconds: 5)),
              elapsedRealtimeMs: 6000,
            ),
          );
          await h.controller.waitForPendingReadings();
          expect(h.controller.syncDiagnostics, isNotEmpty);
          expect(h.timers.any((t) => t.isActive), isTrue);

          // Switch to Owner B: Owner A diagnostics & timers must be cleared.
          h.repo.activeOwner = _ownerB;
          await h.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerB,
            generation: 2,
          );
          expect(h.controller.syncDiagnostics, isEmpty);
          expect(h.controller.snapshot.ownerUserId, _ownerB);
          expect(
            h.controller.snapshot.syncStatus,
            StepSyncDisplayStatus.synced,
          );
          expect(h.connectivity!.activeListeners, 1);

          // Detached lifecycle cancels connectivity subscription cleanly.
          await h.controller.handleAppLifecycleState(AppLifecycleState.detached);
          expect(h.connectivity!.activeListeners, 0);

          // Disposing while resumed cancels timers and listeners cleanly.
          await h.controller.handleAppLifecycleState(AppLifecycleState.resumed);
          expect(h.connectivity!.activeListeners, 1);
          h.controller.dispose();
          await Future<void>.microtask(() {});
          expect(h.connectivity!.activeListeners, 0);
          expect(h.controller.syncDiagnostics, isEmpty);
        } finally {
          await h.sensor.close();
          await h.connectivity?.close();
        }
      },
    );
  });

  group('Bounded redacted diagnostics', () {
    test(
      'redacts UUIDs, JWTs, Bearer tokens, and emails and enforces ring buffer capacity',
      () {
        final buffer = StepSyncDiagnosticsBuffer(maxEntries: 3);
        final base = DateTime.utc(2026, 12, 29, 12, 0);

        for (var i = 0; i < 5; i++) {
          buffer.record(
            category: StepSyncDiagnosticCategory.remoteSyncFailure,
            occurredAt: base.add(Duration(seconds: i)),
            code:
                'err_$i owner=$_ownerA Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjMifQ.sig user@example.com',
          );
        }

        expect(buffer.entries, hasLength(3));
        expect(buffer.entries.first.code, startsWith('err_2'));
        expect(buffer.entries.last.code, startsWith('err_4'));
        for (final entry in buffer.entries) {
          expect(entry.code, isNot(contains(_ownerA)));
          expect(entry.code, isNot(contains('eyJhbGci')));
          expect(entry.code, isNot(contains('user@example.com')));
          expect(entry.code.length, lessThanOrEqualTo(80));
        }

        buffer.clear();
        expect(buffer.entries, isEmpty);
      },
    );
  });

  group('DailyStepsPage subtle sync status integration', () {
    testWidgets(
      'renders Synced, Offline, Syncing, Retry scheduled, and Action required truthfully without leaking sensitive data',
      (tester) async {
        final h = _HardeningHarness(
          initialTime: DateTime(2026, 12, 29, 12, 0),
          stepThreshold: 10,
        );
        try {
          await h.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
          await pumpUntilComplete(
            tester,
            h.controller.syncWithAuthSession(
              status: AuthSessionStatus.authenticated,
              userId: _ownerA,
              generation: 1,
            ),
            description: 'sync status widget auth init',
          );

          await tester.pumpWidget(
            _wrapStepsPage(controller: h.controller, repository: h.repo),
          );
          await tester.pumpAndSettle();

          // 1) Clean state -> Synced.
          final statusFinder = find.byKey(
            const Key('automatic_steps_sync_status'),
          );
          expect(statusFinder, findsOneWidget);
          expect(find.text('Synced'), findsOneWidget);

          // 2) Offline with pending steps -> Saved on device · Offline.
          h.connectivity!.networkAvailable = false;
          h.repo.saveFailure = DailyStepsFailureKind.unavailable;
          h.sensor.emitLive(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 2000,
              timestamp: h.now,
              elapsedRealtimeMs: 1000,
            ),
          );
          h.sensor.emitLive(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 2025,
              timestamp: h.now.add(const Duration(seconds: 5)),
              elapsedRealtimeMs: 6000,
            ),
          );
          await pumpUntilComplete(
            tester,
            h.controller.waitForPendingReadings(),
            description: 'offline reading accumulation',
          );
          await tester.pumpAndSettle();

          expect(find.text('Saved on device · Offline'), findsOneWidget);
          expect(find.text('Synced'), findsNothing);

          // 3) Network is available, waiting for nextRetryAt -> Retry scheduled
          //    (MUST NOT falsely claim Offline!).
          h.connectivity!.emitRestored(h.now.add(const Duration(seconds: 6)));
          await pumpUntilComplete(
            tester,
            h.controller.waitForPendingConnectivityDrain(),
            description: 'online while waiting for backoff',
          );
          await tester.pumpAndSettle();

          expect(
            find.text('Saved on device · Retry scheduled'),
            findsOneWidget,
          );
          expect(find.text('Saved on device · Offline'), findsNothing);

          // 4) Fire retry timer while repository save is blocked -> Syncing steps…,
          //    then completes -> Synced live without page reload!
          h.now = h.now.add(const Duration(seconds: 10));
          h.repo.saveFailure = null;
          final syncEntered = Completer<void>();
          final syncRelease = Completer<void>();
          h.repo.saveBlocker = syncRelease;
          h.repo.onSaveEntered = () {
            if (!syncEntered.isCompleted) syncEntered.complete();
          };
          final activeRetryTimer = h.timers.lastWhere((t) => t.isActive);
          activeRetryTimer.fire();
          await pumpUntilComplete(
            tester,
            syncEntered.future,
            description: 'retry timer enters saveForDate',
          );
          await tester.pump();

          expect(find.text('Syncing steps…'), findsOneWidget);

          h.repo.saveBlocker = null;
          syncRelease.complete();
          await tester.pumpAndSettle();

          expect(find.text('Synced'), findsOneWidget);

          // 5) Authentication pause -> Action required (non-technical, zero UUID/token leak).
          h.repo.saveFailure = DailyStepsFailureKind.unauthenticated;
          h.sensor.emitLive(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 2045,
              timestamp: h.now.add(const Duration(seconds: 5)),
              elapsedRealtimeMs: 21000,
            ),
          );
          await pumpUntilComplete(
            tester,
            h.controller.waitForPendingReadings(),
            description: 'unauthenticated reading sync failure',
          );
          await tester.pumpAndSettle();

          expect(
            find.text('Action required · Sign in again to sync steps'),
            findsOneWidget,
          );
          expect(find.textContaining(_ownerA), findsNothing);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await h.dispose();
        }
      },
    );
  });

  group('Point 8 Prompt 6 regression tests', () {
    test(
      'surfaces storageIssue and records pendingQueueCorruption diagnostic on invalidData queue failure',
      () async {
        late final _HookedQueueStore hookedQueue;
        final h = _HardeningHarness(
          stepThreshold: 100,
          wrapQueueStore: (delegate) {
            hookedQueue = _HookedQueueStore(delegate);
            return hookedQueue;
          },
        );
        try {
          await h.prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
          await h.controller.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _ownerA,
            generation: 1,
          );

          hookedQueue.forcedEnqueueFailure =
              StepSyncQueueStoreFailureKind.invalidData;

          h.sensor.emitLive(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 2000,
              timestamp: h.now,
              elapsedRealtimeMs: 1000,
            ),
          );
          h.sensor.emitLive(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 2050,
              timestamp: h.now.add(const Duration(seconds: 5)),
              elapsedRealtimeMs: 6000,
            ),
          );
          await h.controller.waitForPendingReadings();

          expect(h.controller.snapshot.hasSyncStorageIssue, isTrue);
          expect(
            h.controller.snapshot.syncStatus,
            StepSyncDisplayStatus.actionRequired,
          );
          expect(
            h.controller.snapshot.syncActionRequiredReason,
            StepSyncActionReason.storageIssue,
          );
          expect(
            h.controller.syncDiagnostics.any(
              (entry) =>
                  entry.category ==
                      StepSyncDiagnosticCategory.pendingQueueCorruption &&
                  entry.code == 'queue_record_enqueue_invalidData',
            ),
            isTrue,
          );
        } finally {
          await h.dispose();
        }
      },
    );

    test(
      'schedules debounce retry when steps grow in flight during remote device conflict adoption',
      () async {
        late final _HookedQueueStore hookedQueue;
        final h = _HardeningHarness(
          stepThreshold: 200,
          wrapQueueStore: (delegate) {
            hookedQueue = _HookedQueueStore(delegate);
            return hookedQueue;
          },
        );
        try {
          final today = stepsCalendarDate(h.now);
          h.repo.records[formatStepsDate(today)] = DailyStepRecord(
            id: '123e4567-e89b-42d3-a456-000000000200',
            ownerUserId: _ownerA,
            calendarDate: today,
            stepCount: 200,
            source: StepRecordingSource.device,
            createdAt: h.now,
            updatedAt: h.now,
          );

          await h.coordinator.attachOwner(_ownerA);
          await h.coordinator.recordAutomaticUpdate(
            ownerUserId: _ownerA,
            accumulatorState: DailyStepAccumulatorState(
              calendarDate: today,
              accumulatedSteps: 100,
              sensorKind: StepSensorKind.stepCounter,
            ),
            allowRemoteSync: false,
          );

          hookedQueue.onBeforeUpdateBatch = (ownerUserId, calendarDate) async {
            hookedQueue.onBeforeUpdateBatch = null;
            await h.coordinator.recordAutomaticUpdate(
              ownerUserId: ownerUserId,
              accumulatorState: DailyStepAccumulatorState(
                calendarDate: calendarDate,
                accumulatedSteps: 250,
                sensorKind: StepSensorKind.stepCounter,
              ),
              allowRemoteSync: false,
            );
          };

          final result = await h.coordinator.flush(ownerUserId: _ownerA);
          expect(result.outcome, StepSyncOutcome.reconciledRemoteDevice);
          expect(result.checkpoint?.lastSyncedSteps, 200);
          expect(result.checkpoint?.pendingSync, isTrue);
          expect(h.coordinator.pendingBatches.single.targetStepCount, 250);

          final activeTimers = h.timers.where((timer) => timer.isActive);
          expect(activeTimers, hasLength(1));

          h.now = h.now.add(const Duration(seconds: 30));
          activeTimers.single.fire();
          await Future<void>.delayed(const Duration(milliseconds: 10));

          expect(h.coordinator.pendingBatches, isEmpty);
          expect(h.repo.records[formatStepsDate(today)]?.stepCount, 250);
        } finally {
          await h.dispose();
        }
      },
    );

    test(
      'schedules debounce retry when steps grow in flight during remote deletion reconciliation',
      () async {
        late final _HookedQueueStore hookedQueue;
        final h = _HardeningHarness(
          stepThreshold: 200,
          wrapQueueStore: (delegate) {
            hookedQueue = _HookedQueueStore(delegate);
            return hookedQueue;
          },
        );
        try {
          final today = stepsCalendarDate(h.now);
          await h.coordinator.attachOwner(_ownerA);
          final initial = await h.coordinator.recordAutomaticUpdate(
            ownerUserId: _ownerA,
            accumulatorState: DailyStepAccumulatorState(
              calendarDate: today,
              accumulatedSteps: 100,
              sensorKind: StepSensorKind.stepCounter,
            ),
            forceFlush: true,
          );
          expect(initial.outcome, StepSyncOutcome.synced);

          // Remote record is deleted externally before next local flush.
          h.repo.records.clear();

          await h.coordinator.recordAutomaticUpdate(
            ownerUserId: _ownerA,
            accumulatorState: DailyStepAccumulatorState(
              calendarDate: today,
              accumulatedSteps: 120,
              sensorKind: StepSensorKind.stepCounter,
            ),
            allowRemoteSync: false,
          );

          hookedQueue.onBeforeUpdateBatch = (ownerUserId, calendarDate) async {
            hookedQueue.onBeforeUpdateBatch = null;
            await h.coordinator.recordAutomaticUpdate(
              ownerUserId: ownerUserId,
              accumulatorState: DailyStepAccumulatorState(
                calendarDate: calendarDate,
                accumulatedSteps: 130,
                sensorKind: StepSensorKind.stepCounter,
              ),
              allowRemoteSync: false,
            );
          };

          final result = await h.coordinator.flush(ownerUserId: _ownerA);
          expect(result.outcome, StepSyncOutcome.reconciledRemoteDeletion);
          expect(result.checkpoint?.lastSyncedSteps, isNull);
          expect(result.checkpoint?.pendingSync, isTrue);
          expect(h.coordinator.pendingBatches.single.targetStepCount, 130);
          expect(h.coordinator.pendingBatches.single.lastSyncedRecordId, isNull);

          final activeTimers = h.timers.where((timer) => timer.isActive);
          expect(activeTimers, hasLength(1));

          h.now = h.now.add(const Duration(seconds: 30));
          activeTimers.single.fire();
          await Future<void>.delayed(const Duration(milliseconds: 10));

          expect(h.coordinator.pendingBatches, isEmpty);
          expect(h.repo.records[formatStepsDate(today)]?.stepCount, 130);
        } finally {
          await h.dispose();
        }
      },
    );

    test(
      'legacy single-checkpoint mode records authoritativeRecordConflict diagnostic on healthIntegration conflict',
      () async {
        var now = DateTime(2026, 12, 29, 12, 0);
        final today = stepsCalendarDate(now);
        final repo = _HardeningStepsRepository(clock: () => now);
        repo.records[formatStepsDate(today)] = DailyStepRecord(
          id: '123e4567-e89b-42d3-a456-000000000500',
          ownerUserId: _ownerA,
          calendarDate: today,
          stepCount: 500,
          source: StepRecordingSource.healthIntegration,
          createdAt: now,
          updatedAt: now,
        );
        final coordinator = AutomaticStepSyncCoordinator(
          repository: repo,
          checkpointStore: LocalStepCheckpointStore(store: _MemCheckpointKv()),
          syncQueueStore: null,
          policy: const AutomaticStepSyncPolicy(stepThreshold: 10),
          clock: () => now,
        );
        try {
          await coordinator.attachOwner(_ownerA);
          final result = await coordinator.recordAutomaticUpdate(
            ownerUserId: _ownerA,
            accumulatorState: DailyStepAccumulatorState(
              calendarDate: today,
              accumulatedSteps: 100,
              sensorKind: StepSensorKind.stepCounter,
            ),
            forceFlush: true,
          );

          expect(result.outcome, StepSyncOutcome.failed);
          expect(result.failureKind, DailyStepsFailureKind.conflict);
          expect(
            repo.records[formatStepsDate(today)]?.source,
            StepRecordingSource.healthIntegration,
          );
          expect(
            coordinator.diagnostics.any(
              (entry) =>
                  entry.category ==
                      StepSyncDiagnosticCategory.authoritativeRecordConflict &&
                  entry.code == 'remote_health_integration_conflict',
            ),
            isTrue,
          );
        } finally {
          coordinator.dispose();
        }
      },
    );
  });
}
