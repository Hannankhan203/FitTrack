import 'dart:async';

import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_accumulator.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/pending_step_sync_batch.dart';
import 'package:fittrack/features/steps/domain/step_checkpoint_store.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

class _InMemoryKvStore implements StepCheckpointKeyValueStore {
  final Map<String, String> values = <String, String>{};
  bool failWrite = false;

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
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

class _InMemoryQueueKv implements StepSyncQueueKeyValueStore {
  final Map<String, String> values = <String, String>{};
  bool failWrite = false;
  bool failRemove = false;

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    if (failWrite) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (failRemove) return false;
    values.remove(key);
    return true;
  }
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

class _FakeDailyStepsRepository implements DailyStepsRepository {
  String activeOwner = _ownerA;
  final Map<String, DailyStepRecord> recordsByKey = <String, DailyStepRecord>{};
  final List<DailyStepRecordDraft> savedDrafts = <DailyStepRecordDraft>[];
  int saveForDateCallCount = 0;
  int getForDateCallCount = 0;
  int activeSaveCalls = 0;
  int maxConcurrentSaveCalls = 0;
  int _idSequence = 1;
  DateTime serverClock = DateTime.utc(2026, 12, 28, 12, 0);

  DailyStepsFailureKind? nextSaveFailure;
  bool alwaysConflictOnSave = false;
  Completer<void>? saveBlocker;
  void Function()? onSaveEntered;

  String _key(String owner, DateTime date) =>
      '${owner.toLowerCase()}::${formatStepsDate(date)}';

  DailyStepRecord seedRemote({
    required String owner,
    required DateTime date,
    required int steps,
    required StepRecordingSource source,
    String? id,
    DateTime? updatedAt,
  }) {
    final key = _key(owner, date);
    final existing = recordsByKey[key];
    final ts = (updatedAt ?? serverClock).toUtc();
    final createdAt = existing != null && !ts.isBefore(existing.createdAt)
        ? existing.createdAt
        : ts;
    if (ts.isAfter(serverClock)) {
      serverClock = ts;
    }
    final record = DailyStepRecord(
      id: id ?? '123e4567-e89b-42d3-a456-426614174${100 + _idSequence++}',
      ownerUserId: owner,
      calendarDate: date,
      stepCount: steps,
      source: source,
      createdAt: createdAt,
      updatedAt: ts,
    );
    recordsByKey[key] = record;
    return record;
  }

  void deleteRemote({required String owner, required DateTime date}) {
    recordsByKey.remove(_key(owner, date));
  }

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async {
    getForDateCallCount++;
    return DailyStepsSuccess(recordsByKey[_key(activeOwner, calendarDate)]);
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> saveForDate(
    DailyStepRecordDraft draft, {
    String? updateRecordId,
    DateTime? expectedUpdatedAt,
  }) async {
    saveForDateCallCount++;
    savedDrafts.add(draft);
    activeSaveCalls++;
    if (activeSaveCalls > maxConcurrentSaveCalls) {
      maxConcurrentSaveCalls = activeSaveCalls;
    }
    onSaveEntered?.call();

    try {
      final blocker = saveBlocker;
      if (blocker != null) {
        await blocker.future;
      }

      if (alwaysConflictOnSave) {
        return const DailyStepsFailure(DailyStepsFailureKind.conflict);
      }
      final forcedFailure = nextSaveFailure;
      if (forcedFailure != null) {
        nextSaveFailure = null;
        return DailyStepsFailure(forcedFailure);
      }

      final key = _key(activeOwner, draft.calendarDate);
      final existing = recordsByKey[key];
      if (existing == null) {
        if (updateRecordId != null) {
          return const DailyStepsFailure(DailyStepsFailureKind.notFound);
        }
        serverClock = serverClock.add(const Duration(seconds: 1));
        final created = DailyStepRecord(
          id: '123e4567-e89b-42d3-a456-426614174${100 + _idSequence++}',
          ownerUserId: activeOwner,
          calendarDate: draft.calendarDate,
          stepCount: draft.stepCount,
          source: draft.source,
          createdAt: serverClock,
          updatedAt: serverClock,
        );
        recordsByKey[key] = created;
        return DailyStepsSuccess(created);
      }

      if (updateRecordId != existing.id) {
        return const DailyStepsFailure(DailyStepsFailureKind.conflict);
      }
      if (expectedUpdatedAt != null &&
          !existing.updatedAt.isAtSameMomentAs(expectedUpdatedAt.toUtc())) {
        return const DailyStepsFailure(DailyStepsFailureKind.conflict);
      }

      final baselineClock = existing.updatedAt.isAfter(serverClock)
          ? existing.updatedAt
          : serverClock;
      serverClock = baselineClock.add(const Duration(seconds: 1));
      final updated = DailyStepRecord(
        id: existing.id,
        ownerUserId: existing.ownerUserId,
        calendarDate: existing.calendarDate,
        stepCount: draft.stepCount,
        source: draft.source,
        createdAt: existing.createdAt,
        updatedAt: serverClock,
      );
      recordsByKey[key] = updated;
      return DailyStepsSuccess(updated);
    } finally {
      activeSaveCalls--;
    }
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> create(
    DailyStepRecordDraft draft,
  ) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<DailyStepRecord>> update(
    String id,
    DailyStepRecordDraft draft, {
    DateTime? expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() => throw UnimplementedError();

  @override
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft) =>
      throw UnimplementedError();
}

DateTime _todayLocal() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

DailyStepAccumulatorState _accState({
  required DateTime date,
  required int steps,
  int? lastCounter = 1000,
  int? lastElapsedMs = 60000,
  bool isManualBaseline = false,
}) => DailyStepAccumulatorState(
  calendarDate: date,
  accumulatedSteps: steps,
  sensorKind: StepSensorKind.stepCounter,
  lastCounterValue: lastCounter,
  lastElapsedRealtimeMs: lastElapsedMs,
  lastEventTimestamp: DateTime.utc(date.year, date.month, date.day, 10),
  isManualBaseline: isManualBaseline,
);

void main() {
  late _InMemoryKvStore kvStore;
  late LocalStepCheckpointStore checkpointStore;
  late _FakeDailyStepsRepository repository;
  late DateTime fakeNow;
  late List<_ControllableTimer> timers;
  late List<StepSyncResult> asyncResults;
  late AutomaticStepSyncCoordinator coordinator;
  late DateTime today;

  setUp(() {
    today = _todayLocal();
    kvStore = _InMemoryKvStore();
    checkpointStore = LocalStepCheckpointStore(store: kvStore);
    repository = _FakeDailyStepsRepository();
    fakeNow = DateTime(today.year, today.month, today.day, 12, 0, 0);
    timers = <_ControllableTimer>[];
    asyncResults = <StepSyncResult>[];
    coordinator = AutomaticStepSyncCoordinator(
      repository: repository,
      checkpointStore: checkpointStore,
      policy: const AutomaticStepSyncPolicy(
        stepThreshold: 25,
        debounceInterval: Duration(seconds: 30),
      ),
      clock: () => fakeNow,
      timerFactory: (duration, callback) {
        final timer = _ControllableTimer(duration, callback);
        timers.add(timer);
        return timer;
      },
      onSyncResult: asyncResults.add,
    );
  });

  tearDown(() {
    coordinator.dispose();
  });

  test('writes automatic records with StepRecordingSource.device and updates sync metadata', () async {
    await coordinator.attachOwner(_ownerA);

    final result = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 30, lastCounter: 1030),
    );

    expect(result.outcome, StepSyncOutcome.synced);
    expect(result.didSyncRemotely, isTrue);
    expect(result.syncedRecord?.source, StepRecordingSource.device);
    expect(result.syncedRecord?.stepCount, 30);
    expect(repository.savedDrafts.single.source, StepRecordingSource.device);

    final persisted = (await checkpointStore.load(
      ownerUserId: _ownerA,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
    expect(persisted?.lastSyncedSteps, 30);
    expect(persisted?.lastSyncedRecordId, result.syncedRecord?.id);
    expect(persisted?.lastSyncedUpdatedAt, result.syncedRecord?.updatedAt);
    expect(persisted?.pendingSync, isFalse);
  });

  test(
    'skips network writes for initial zero anchor and unchanged totals',
    () async {
      await coordinator.attachOwner(_ownerA);

      final zeroAnchor = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 0, lastCounter: 5000),
      );
      expect(zeroAnchor.outcome, StepSyncOutcome.skippedUnchanged);
      expect(repository.saveForDateCallCount, 0);

      final firstSync = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 25, lastCounter: 5025),
      );
      expect(firstSync.outcome, StepSyncOutcome.synced);
      expect(repository.saveForDateCallCount, 1);

      final unchanged = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 25, lastCounter: 5025),
      );
      expect(unchanged.outcome, StepSyncOutcome.skippedUnchanged);
      expect(repository.saveForDateCallCount, 1);
    },
  );

  test(
    'defers below step threshold and syncs once threshold is reached',
    () async {
      await coordinator.attachOwner(_ownerA);

      final deferred = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 10, lastCounter: 1010),
      );
      expect(deferred.outcome, StepSyncOutcome.deferredLocalOnly);
      expect(deferred.checkpoint?.pendingSync, isTrue);
      expect(repository.saveForDateCallCount, 0);
      expect(timers, hasLength(1));

      final thresholdReached = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 25, lastCounter: 1025),
      );
      expect(thresholdReached.outcome, StepSyncOutcome.synced);
      expect(repository.saveForDateCallCount, 1);
      expect(timers.single.isActive, isFalse);
    },
  );

  test(
    'debounces sub-threshold dirty checkpoints and syncs when timer fires',
    () async {
      await coordinator.attachOwner(_ownerA);

      final deferred = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 12, lastCounter: 1012),
      );
      expect(deferred.outcome, StepSyncOutcome.deferredLocalOnly);
      expect(repository.saveForDateCallCount, 0);
      expect(timers, hasLength(1));
      expect(timers.single.duration, const Duration(seconds: 30));

      fakeNow = fakeNow.add(const Duration(seconds: 30));
      timers.single.fire();
      await Future<void>.delayed(Duration.zero);

      expect(repository.saveForDateCallCount, 1);
      expect(asyncResults, hasLength(1));
      expect(asyncResults.single.outcome, StepSyncOutcome.synced);
      expect(asyncResults.single.syncedRecord?.stepCount, 12);
      expect(coordinator.currentCheckpoint?.pendingSync, isFalse);
    },
  );

  test(
    'explicit flush immediately synchronizes pending sub-threshold checkpoint',
    () async {
      await coordinator.attachOwner(_ownerA);

      await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 8, lastCounter: 1008),
      );
      expect(repository.saveForDateCallCount, 0);

      final flushed = await coordinator.flush(ownerUserId: _ownerA);
      expect(flushed.outcome, StepSyncOutcome.synced);
      expect(flushed.syncedRecord?.stepCount, 8);
      expect(repository.saveForDateCallCount, 1);
    },
  );

  test(
    'serializes concurrent writes so only one remote write is in flight',
    () async {
      await coordinator.attachOwner(_ownerA);

      final firstBlocker = Completer<void>();
      final firstEntered = Completer<void>();
      repository.saveBlocker = firstBlocker;
      repository.onSaveEntered = () {
        if (!firstEntered.isCompleted) firstEntered.complete();
      };

      final sync1 = coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 30, lastCounter: 1030),
      );
      await firstEntered.future;
      expect(coordinator.hasSyncInFlight, isTrue);

      // Second update arrives while first write is in flight.
      final sync2 = coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 65, lastCounter: 1065),
      );
      await Future<void>.delayed(Duration.zero);
      expect(repository.maxConcurrentSaveCalls, 1);
      expect(repository.saveForDateCallCount, 1);

      // Release first write; follow-up write runs sequentially afterward.
      repository.saveBlocker = null;
      firstBlocker.complete();

      final results = await Future.wait([sync1, sync2]);
      expect(results[0].outcome, StepSyncOutcome.synced);
      expect(results[1].outcome, StepSyncOutcome.synced);
      expect(repository.maxConcurrentSaveCalls, 1);
      expect(repository.saveForDateCallCount, 2);
      expect(coordinator.currentCheckpoint?.lastSyncedSteps, 65);
      expect(coordinator.currentCheckpoint?.pendingSync, isFalse);
    },
  );

  test(
    'keeps failed write pending locally and succeeds on subsequent retry',
    () async {
      await coordinator.attachOwner(_ownerA);
      repository.nextSaveFailure = DailyStepsFailureKind.unavailable;

      final failed = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 40, lastCounter: 1040),
      );
      expect(failed.outcome, StepSyncOutcome.failed);
      expect(failed.failureKind, DailyStepsFailureKind.unavailable);
      expect(failed.checkpoint?.pendingSync, isTrue);
      expect(failed.checkpoint?.lastSyncedSteps, isNull);

      final retry = await coordinator.flush(ownerUserId: _ownerA);
      expect(retry.outcome, StepSyncOutcome.synced);
      expect(retry.syncedRecord?.stepCount, 40);
      expect(retry.checkpoint?.pendingSync, isFalse);
    },
  );

  test('recovers safely from an optimistic concurrency conflict on a device record', () async {
    await coordinator.attachOwner(_ownerA);

    // Initial sync creates a device record at 100 steps.
    final initial = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 100, lastCounter: 2100),
    );
    expect(initial.outcome, StepSyncOutcome.synced);
    final recordId = initial.syncedRecord!.id;

    // Simulate another automatic write bumping remote updatedAt (still 120 device steps).
    repository.seedRemote(
      owner: _ownerA,
      date: today,
      id: recordId,
      steps: 120,
      source: StepRecordingSource.device,
      updatedAt: initial.syncedRecord!.updatedAt.add(
        const Duration(minutes: 2),
      ),
    );

    // Local automatic checkpoint has progressed to 160 steps -> triggers conflict,
    // fetches remote device row, retries once with latest updatedAt, writes 160 (NOT 280!).
    final resolved = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 160, lastCounter: 2160),
    );
    expect(resolved.outcome, StepSyncOutcome.synced);
    expect(resolved.syncedRecord?.stepCount, 160);
    expect(resolved.syncedRecord?.id, recordId);
    expect(
      repository.saveForDateCallCount,
      3,
    ); // 1 initial + 1 conflict + 1 retry
  });

  test(
    'newer remote manual edit wins over larger stale automatic checkpoint',
    () async {
      await coordinator.attachOwner(_ownerA);

      // Initial automatic sync at 4,000 steps.
      final initial = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(
          date: today,
          steps: 4000,
          lastCounter: 9000,
        ),
      );
      expect(initial.outcome, StepSyncOutcome.synced);

      // User manually corrects today's total downward to 3,200 steps.
      final manualRecord = repository.seedRemote(
        owner: _ownerA,
        date: today,
        id: initial.syncedRecord!.id,
        steps: 3200,
        source: StepRecordingSource.manual,
        updatedAt: initial.syncedRecord!.updatedAt.add(
          const Duration(minutes: 3),
        ),
      );

      // Stale automatic update tries to push 4,050 -> conflicts -> manual edit MUST win!
      final reconciled = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(
          date: today,
          steps: 4050,
          lastCounter: 9050,
        ),
      );
      expect(reconciled.outcome, StepSyncOutcome.reconciledManualAuthoritative);
      expect(reconciled.requiresAccumulatorReanchor, isTrue);
      expect(reconciled.checkpoint?.accumulatedSteps, 3200);
      expect(reconciled.checkpoint?.lastCounterValue, isNull);
      expect(reconciled.checkpoint?.lastSyncedSteps, 3200);
      expect(reconciled.checkpoint?.isManualBaseline, isTrue);

      // Remote manual record must NOT have been overwritten.
      final remoteNow = (await repository.getForDate(
        today,
      ) as DailyStepsSuccess<DailyStepRecord?>).value;
      expect(remoteNow?.stepCount, 3200);
      expect(remoteNow?.source, StepRecordingSource.manual);
      expect(remoteNow?.updatedAt, manualRecord.updatedAt);
    },
  );

  test('manual correction re-anchors baseline and subsequent walking adds only new sensor deltas', () async {
    await coordinator.attachOwner(_ownerA);
    final accumulator = DailyStepAccumulator();
    final baseTime = DateTime(today.year, today.month, today.day, 10, 0);

    // 1. Accumulate 4,000 automatic steps and sync.
    accumulator.processReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 10000,
        timestamp: baseTime,
        elapsedRealtimeMs: 100000,
      ),
    );
    final auto4000 = accumulator.processReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 14000,
        timestamp: baseTime.add(const Duration(minutes: 30)),
        elapsedRealtimeMs: 1900000,
      ),
    );
    final synced4000 = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: auto4000.state!,
    );
    expect(synced4000.syncedRecord?.stepCount, 4000);

    // 2. User manually corrects today's steps to 3,500.
    final manualRecord = repository.seedRemote(
      owner: _ownerA,
      date: today,
      id: synced4000.syncedRecord!.id,
      steps: 3500,
      source: StepRecordingSource.manual,
      updatedAt: synced4000.syncedRecord!.updatedAt.add(
        const Duration(minutes: 1),
      ),
    );
    final manualReanchor = await coordinator.reanchorFromManualMutation(
      StepManualSavedMutation(manualRecord),
    );
    expect(
      manualReanchor.outcome,
      StepSyncOutcome.reconciledManualAuthoritative,
    );
    expect(manualReanchor.checkpoint?.accumulatedSteps, 3500);
    expect(manualReanchor.checkpoint?.lastCounterValue, isNull);

    // Re-anchor Prompt 1 accumulator from checkpoint.
    accumulator.restoreState(manualReanchor.checkpoint!.toAccumulatorState());

    // 3. First sensor reading after manual correction establishes fresh anchor (+0).
    final anchorReading = accumulator.processReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 14010,
        timestamp: baseTime.add(const Duration(minutes: 35)),
        elapsedRealtimeMs: 2200000,
      ),
    );
    expect(anchorReading.outcome, StepAccumulationOutcome.baselineAnchored);
    expect(anchorReading.state!.accumulatedSteps, 3500);
    final anchorSync = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: anchorReading.state!,
    );
    expect(anchorSync.outcome, StepSyncOutcome.skippedUnchanged);

    // 4. User walks 100 new steps -> total becomes 3,600 (NOT 7,500 or 4,100).
    final walk100 = accumulator.processReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 14110,
        timestamp: baseTime.add(const Duration(minutes: 37)),
        elapsedRealtimeMs: 2320000,
      ),
    );
    expect(walk100.state!.accumulatedSteps, 3600);

    final synced3600 = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: walk100.state!,
    );
    expect(synced3600.outcome, StepSyncOutcome.synced);
    expect(synced3600.syncedRecord?.stepCount, 3600);
    expect(synced3600.syncedRecord?.source, StepRecordingSource.device);
  });

  test(
    'manual deletion resets baseline to zero and never resurrects stale steps',
    () async {
      await coordinator.attachOwner(_ownerA);

      final synced = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(
          date: today,
          steps: 2200,
          lastCounter: 8200,
        ),
      );
      expect(synced.outcome, StepSyncOutcome.synced);

      // Local manual delete via coordinator API.
      repository.deleteRemote(owner: _ownerA, date: today);
      final deleted = await coordinator.reanchorFromManualMutation(
        StepManualDeletedMutation(ownerUserId: _ownerA, calendarDate: today),
      );
      expect(deleted.outcome, StepSyncOutcome.reconciledManualDeletion);
      expect(deleted.requiresAccumulatorReanchor, isTrue);
      expect(deleted.checkpoint?.accumulatedSteps, 0);
      expect(deleted.checkpoint?.lastCounterValue, isNull);
      expect(deleted.checkpoint?.lastSyncedRecordId, isNull);
      expect(deleted.checkpoint?.pendingSync, isFalse);

      // Reloading checkpoint after simulated app restart must NOT resurrect 2,200.
      final reloaded = (await checkpointStore.load(
        ownerUserId: _ownerA,
      ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
      expect(reloaded?.accumulatedSteps, 0);
      expect(reloaded?.pendingSync, isFalse);

      // Flushing immediately does not resurrect the deleted remote row.
      final flushAfterDelete = await coordinator.flush(ownerUserId: _ownerA);
      expect(flushAfterDelete.outcome, StepSyncOutcome.skippedUnchanged);
      expect(
        (await repository.getForDate(
          today,
        ) as DailyStepsSuccess<DailyStepRecord?>).value,
        isNull,
      );

      // Also test remote deletion detected via DailyStepsFailureKind.notFound:
      final syncedAgain = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 50, lastCounter: 8350),
      );
      expect(syncedAgain.outcome, StepSyncOutcome.synced);
      repository.deleteRemote(owner: _ownerA, date: today);

      final remoteDeleteDetected = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 90, lastCounter: 8390),
      );
      expect(
        remoteDeleteDetected.outcome,
        StepSyncOutcome.reconciledRemoteDeletion,
      );
      expect(remoteDeleteDetected.checkpoint?.accumulatedSteps, 0);
      expect(
        (await repository.getForDate(
          today,
        ) as DailyStepsSuccess<DailyStepRecord?>).value,
        isNull,
      );
    },
  );

  test('account switching prevents cross-user writes and preserves User A checkpoint', () async {
    await coordinator.attachOwner(_ownerA);
    await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 15, lastCounter: 1015),
    );

    // Mismatched owner call is rejected without touching storage or repository.
    final wrongOwner = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerB,
      accumulatorState: _accState(date: today, steps: 50, lastCounter: 1050),
    );
    expect(wrongOwner.outcome, StepSyncOutcome.rejectedOwnerMismatch);
    expect(repository.saveForDateCallCount, 0);

    // Detach User A and attach User B.
    await coordinator.detachOwner();
    repository.activeOwner = _ownerB;
    final attachB = await coordinator.attachOwner(_ownerB);
    expect(
      (attachB as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value,
      isNull,
    );
    expect(coordinator.attachedOwnerId, _ownerB);

    // User B sync writes only for User B; User A's local checkpoint stays intact.
    final syncedB = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerB,
      accumulatorState: _accState(date: today, steps: 45, lastCounter: 3045),
    );
    expect(syncedB.outcome, StepSyncOutcome.synced);
    expect(syncedB.syncedRecord?.ownerUserId, _ownerB);

    final savedA = (await checkpointStore.load(
      ownerUserId: _ownerA,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
    expect(savedA?.ownerUserId, _ownerA);
    expect(savedA?.accumulatedSteps, 15);
  });

  test('conflict retry is strictly bounded to one retry and never duplicates records', () async {
    await coordinator.attachOwner(_ownerA);
    final existing = repository.seedRemote(
      owner: _ownerA,
      date: today,
      steps: 10,
      source: StepRecordingSource.device,
    );
    repository.alwaysConflictOnSave = true;

    final result = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 60, lastCounter: 1060),
    );

    expect(result.outcome, StepSyncOutcome.failed);
    expect(result.failureKind, DailyStepsFailureKind.conflict);
    expect(result.checkpoint?.pendingSync, isTrue);
    // Exactly 1 initial attempt + 1 bounded retry = 2 saveForDate calls total.
    expect(repository.saveForDateCallCount, 2);
    expect(repository.getForDateCallCount, 1);
    expect(repository.recordsByKey.values.single.id, existing.id);
  });

  test('manual mutation during an in-flight automatic sync supersedes stale automatic response', () async {
    await coordinator.attachOwner(_ownerA);

    final blocker = Completer<void>();
    final entered = Completer<void>();
    repository.saveBlocker = blocker;
    repository.onSaveEntered = () {
      if (!entered.isCompleted) entered.complete();
    };

    final inFlightAuto = coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 2000, lastCounter: 7000),
    );
    await entered.future;

    // While the automatic write is in flight, the user explicitly edits today's steps to 1,450.
    final manualRecord = repository.seedRemote(
      owner: _ownerA,
      date: today,
      steps: 1450,
      source: StepRecordingSource.manual,
      updatedAt: repository.serverClock.add(const Duration(minutes: 5)),
    );
    final manualResult = await coordinator.reanchorFromManualMutation(
      StepManualSavedMutation(manualRecord),
    );
    expect(manualResult.outcome, StepSyncOutcome.reconciledManualAuthoritative);

    // Release the stale in-flight automatic write.
    repository.saveBlocker = null;
    blocker.complete();
    final autoResult = await inFlightAuto;

    expect(autoResult.outcome, StepSyncOutcome.reconciledManualAuthoritative);
    expect(coordinator.currentCheckpoint?.accumulatedSteps, 1450);
    expect(coordinator.currentCheckpoint?.isManualBaseline, isTrue);
    expect(coordinator.currentCheckpoint?.lastCounterValue, isNull);

    // Verify remote repository state was not overwritten by the stale automatic write.
    final remoteAfter = (await repository.getForDate(
      today,
    ) as DailyStepsSuccess<DailyStepRecord?>).value;
    expect(remoteAfter?.id, manualRecord.id);
    expect(remoteAfter?.stepCount, 1450);
    expect(remoteAfter?.source, StepRecordingSource.manual);
    expect(remoteAfter?.updatedAt, manualRecord.updatedAt);
  });

  test('in-flight automatic update cannot overwrite a newer manual edit on server or locally', () async {
    await coordinator.attachOwner(_ownerA);

    final initial = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 1000, lastCounter: 5000),
    );
    expect(initial.outcome, StepSyncOutcome.synced);
    final recordId = initial.syncedRecord!.id;

    final blocker = Completer<void>();
    final entered = Completer<void>();
    repository.saveBlocker = blocker;
    repository.onSaveEntered = () {
      if (!entered.isCompleted) entered.complete();
    };

    // Start an automatic update (expectedUpdatedAt = initial.updatedAt) and pause mid-flight.
    final inFlightUpdate = coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 1500, lastCounter: 5500),
    );
    await entered.future;

    // Manual edit succeeds while the automatic update is in flight.
    final manualRecord = repository.seedRemote(
      owner: _ownerA,
      date: today,
      id: recordId,
      steps: 1200,
      source: StepRecordingSource.manual,
      updatedAt: initial.syncedRecord!.updatedAt.add(
        const Duration(minutes: 2),
      ),
    );
    final manualResult = await coordinator.reanchorFromManualMutation(
      StepManualSavedMutation(manualRecord),
    );
    expect(manualResult.outcome, StepSyncOutcome.reconciledManualAuthoritative);

    // Release the stale automatic update.
    repository.saveBlocker = null;
    blocker.complete();
    final autoResult = await inFlightUpdate;

    expect(autoResult.outcome, StepSyncOutcome.reconciledManualAuthoritative);
    expect(autoResult.requiresAccumulatorReanchor, isTrue);
    expect(coordinator.currentCheckpoint?.accumulatedSteps, 1200);
    expect(coordinator.currentCheckpoint?.lastSyncedSteps, 1200);
    expect(
      coordinator.currentCheckpoint?.lastSyncedUpdatedAt,
      manualRecord.updatedAt,
    );
    expect(coordinator.currentCheckpoint?.isManualBaseline, isTrue);
    expect(coordinator.currentCheckpoint?.lastCounterValue, isNull);
    expect(coordinator.currentCheckpoint?.pendingSync, isFalse);

    final remoteAfter = (await repository.getForDate(
      today,
    ) as DailyStepsSuccess<DailyStepRecord?>).value;
    expect(remoteAfter?.id, recordId);
    expect(remoteAfter?.stepCount, 1200);
    expect(remoteAfter?.source, StepRecordingSource.manual);
    expect(remoteAfter?.updatedAt, manualRecord.updatedAt);
  });

  test('in-flight automatic update cannot recreate a manually deleted record on server or locally', () async {
    await coordinator.attachOwner(_ownerA);

    final initial = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 2000, lastCounter: 6000),
    );
    expect(initial.outcome, StepSyncOutcome.synced);

    final blocker = Completer<void>();
    final entered = Completer<void>();
    repository.saveBlocker = blocker;
    repository.onSaveEntered = () {
      if (!entered.isCompleted) entered.complete();
    };

    // Start an automatic update (updateRecordId = initial.id) and pause mid-flight.
    final inFlightUpdate = coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 2500, lastCounter: 6500),
    );
    await entered.future;

    // Manual deletion succeeds while the automatic update is in flight.
    repository.deleteRemote(owner: _ownerA, date: today);
    final deleteResult = await coordinator.reanchorFromManualMutation(
      StepManualDeletedMutation(ownerUserId: _ownerA, calendarDate: today),
    );
    expect(deleteResult.outcome, StepSyncOutcome.reconciledManualDeletion);

    // Release the stale automatic update.
    repository.saveBlocker = null;
    blocker.complete();
    final autoResult = await inFlightUpdate;

    expect(autoResult.outcome, StepSyncOutcome.reconciledManualDeletion);
    expect(autoResult.requiresAccumulatorReanchor, isTrue);
    expect(coordinator.currentCheckpoint?.accumulatedSteps, 0);
    expect(coordinator.currentCheckpoint?.lastSyncedRecordId, isNull);
    expect(coordinator.currentCheckpoint?.lastSyncedUpdatedAt, isNull);
    expect(coordinator.currentCheckpoint?.isManualBaseline, isTrue);
    expect(coordinator.currentCheckpoint?.lastCounterValue, isNull);
    expect(coordinator.currentCheckpoint?.pendingSync, isFalse);

    final remoteAfter = (await repository.getForDate(
      today,
    ) as DailyStepsSuccess<DailyStepRecord?>).value;
    expect(remoteAfter, isNull);
  });

  test(
    'adopts higher remote device record on conflict without duplicating steps',
    () async {
      await coordinator.attachOwner(_ownerA);

      final initial = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 100, lastCounter: 4100),
      );
      expect(initial.outcome, StepSyncOutcome.synced);

      // Another device synced a higher automatic device total (500 steps).
      final remoteHigher = repository.seedRemote(
        owner: _ownerA,
        date: today,
        id: initial.syncedRecord!.id,
        steps: 500,
        source: StepRecordingSource.device,
        updatedAt: initial.syncedRecord!.updatedAt.add(
          const Duration(minutes: 4),
        ),
      );

      final result = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 200, lastCounter: 4200),
      );

      expect(result.outcome, StepSyncOutcome.reconciledRemoteDevice);
      expect(result.requiresAccumulatorReanchor, isTrue);
      expect(result.checkpoint?.accumulatedSteps, 500);
      expect(result.checkpoint?.lastCounterValue, isNull);
      expect(result.checkpoint?.lastSyncedSteps, 500);
      expect(result.checkpoint?.lastSyncedUpdatedAt, remoteHigher.updatedAt);
      expect(result.checkpoint?.pendingSync, isFalse);
    },
  );

  test('reports localSaveFailed honestly without calling remote repository when local persistence fails', () async {
    await coordinator.attachOwner(_ownerA);
    kvStore.failWrite = true;

    final result = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 55, lastCounter: 1055),
    );

    expect(result.outcome, StepSyncOutcome.localSaveFailed);
    expect(result.failureKind, DailyStepsFailureKind.unavailable);
    expect(repository.saveForDateCallCount, 0);
    expect(coordinator.currentCheckpoint, isNull);
  });

  test('pauseAndClearCounterAnchor cancels debounce timer and clears anchor without losing accumulated steps', () async {
    await coordinator.attachOwner(_ownerA);

    final deferred = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 14, lastCounter: 2014),
    );
    expect(deferred.outcome, StepSyncOutcome.deferredLocalOnly);
    expect(timers, hasLength(1));
    expect(timers.single.isActive, isTrue);

    final paused = await coordinator.pauseAndClearCounterAnchor(
      ownerUserId: _ownerA,
    );
    expect(paused.outcome, StepSyncOutcome.skippedUnchanged);
    expect(timers.single.isActive, isFalse);
    expect(paused.checkpoint?.accumulatedSteps, 14);
    expect(paused.checkpoint?.lastCounterValue, isNull);
    expect(paused.checkpoint?.lastEventTimestamp, isNull);
    expect(paused.checkpoint?.lastElapsedRealtimeMs, isNull);
    expect(repository.saveForDateCallCount, 0);

    final reloaded = (await checkpointStore.load(
      ownerUserId: _ownerA,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
    expect(reloaded?.accumulatedSteps, 14);
    expect(reloaded?.lastCounterValue, isNull);
  });

  test('refuses to overwrite an unsynchronized prior-day checkpoint until flushed cleanly', () async {
    await coordinator.attachOwner(_ownerA);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final pendingYesterday = DailyStepCheckpoint(
      ownerUserId: _ownerA,
      calendarDate: yesterday,
      accumulatedSteps: 42,
      sensorKind: StepSensorKind.stepCounter,
      lastCounterValue: 5042,
      lastElapsedRealtimeMs: 120000,
      lastEventTimestamp: DateTime.utc(
        yesterday.year,
        yesterday.month,
        yesterday.day,
        23,
        55,
      ),
      updatedAt: DateTime.utc(
        yesterday.year,
        yesterday.month,
        yesterday.day,
        23,
        55,
      ),
      pendingSync: true,
    );
    await checkpointStore.save(pendingYesterday);
    await coordinator.attachOwner(_ownerA);
    expect(coordinator.hasUnsynchronizedPriorDay(today), isTrue);

    // Direct rollover write must fail closed and preserve yesterday verbatim.
    final blocked = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 0, lastCounter: 5100),
    );
    expect(blocked.outcome, StepSyncOutcome.pendingPriorDaySync);
    expect(blocked.checkpoint?.calendarDate, stepsCalendarDate(yesterday));
    expect(blocked.checkpoint?.accumulatedSteps, 42);
    expect(blocked.checkpoint?.pendingSync, isTrue);
    expect(repository.saveForDateCallCount, 0);

    final persistedWhileBlocked = (await checkpointStore.load(
      ownerUserId: _ownerA,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
    expect(persistedWhileBlocked?.calendarDate, stepsCalendarDate(yesterday));
    expect(persistedWhileBlocked?.accumulatedSteps, 42);
    expect(persistedWhileBlocked?.pendingSync, isTrue);

    // Flush succeeds -> rollover proceeds with no spurious 0-step remote write.
    final flushed = await coordinator.flush(ownerUserId: _ownerA);
    expect(flushed.outcome, StepSyncOutcome.synced);
    expect(flushed.syncedRecord?.calendarDate, stepsCalendarDate(yesterday));
    expect(flushed.syncedRecord?.stepCount, 42);
    expect(coordinator.hasUnsynchronizedPriorDay(today), isFalse);

    final todayAnchor = await coordinator.recordAutomaticUpdate(
      ownerUserId: _ownerA,
      accumulatorState: _accState(date: today, steps: 0, lastCounter: 5100),
    );
    expect(todayAnchor.outcome, StepSyncOutcome.skippedUnchanged);
    expect(repository.saveForDateCallCount, 1);
  });

  group('durable pending sync queue', () {
    late _InMemoryQueueKv queueKv;
    late LocalStepSyncQueueStore queueStore;
    late AutomaticStepSyncCoordinator queuedCoordinator;

    setUp(() {
      queueKv = _InMemoryQueueKv();
      queueStore = LocalStepSyncQueueStore(store: queueKv);
      queuedCoordinator = AutomaticStepSyncCoordinator(
        repository: repository,
        checkpointStore: checkpointStore,
        syncQueueStore: queueStore,
        policy: const AutomaticStepSyncPolicy(
          stepThreshold: 25,
          debounceInterval: Duration(seconds: 30),
        ),
        clock: () => fakeNow,
        timerFactory: (duration, callback) {
          final timer = _ControllableTimer(duration, callback);
          timers.add(timer);
          return timer;
        },
        onSyncResult: asyncResults.add,
      );
    });

    tearDown(() {
      queuedCoordinator.dispose();
    });

    test('multi-day offline rollover enqueues prior days chronologically without losing data and drains in order', () async {
      final day1 = DateTime(today.year, today.month, today.day - 2);
      final day2 = DateTime(today.year, today.month, today.day - 1);
      final day3 = today;

      await queuedCoordinator.attachOwner(_ownerA);
      repository.nextSaveFailure = DailyStepsFailureKind.unavailable;

      // Day 1 offline: 1,200 steps.
      final day1Result = await queuedCoordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day1, steps: 1200, lastCounter: 1200),
      );
      expect(day1Result.outcome, StepSyncOutcome.failed);
      expect(queuedCoordinator.pendingBatchCount, 1);

      // Day 2 offline: rollover enqueues Day 1 first and moves active checkpoint to Day 2.
      fakeNow = fakeNow.add(const Duration(days: 1));
      repository.nextSaveFailure = DailyStepsFailureKind.unavailable;
      final day2Result = await queuedCoordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day2, steps: 2400, lastCounter: 3600),
      );
      expect(day2Result.outcome, StepSyncOutcome.failed);
      expect(
        queuedCoordinator.currentCheckpoint?.calendarDate,
        stepsCalendarDate(day2),
      );
      expect(queuedCoordinator.currentCheckpoint?.accumulatedSteps, 2400);
      expect(queuedCoordinator.pendingBatchCount, 2);

      // Day 3 offline: Day 1 and Day 2 stay queued while Day 3 accumulates.
      fakeNow = fakeNow.add(const Duration(days: 1));
      repository.nextSaveFailure = DailyStepsFailureKind.unavailable;
      final day3Result = await queuedCoordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day3, steps: 3600, lastCounter: 7200),
      );
      expect(day3Result.outcome, StepSyncOutcome.failed);
      expect(
        queuedCoordinator.pendingBatches
            .map((b) => formatStepsDate(b.calendarDate))
            .toList(),
        [formatStepsDate(day1), formatStepsDate(day2), formatStepsDate(day3)],
      );

      // Connectivity returns after backoff elapses: single flush drains Day 1 -> Day 2 -> Day 3 chronologically.
      fakeNow = fakeNow.add(const Duration(minutes: 1));
      repository.savedDrafts.clear();
      final flushed = await queuedCoordinator.flush(ownerUserId: _ownerA);
      expect(flushed.outcome, StepSyncOutcome.synced);
      expect(queuedCoordinator.pendingBatches, isEmpty);
      expect(
        queuedCoordinator.currentCheckpoint?.calendarDate,
        stepsCalendarDate(day3),
      );
      expect(queuedCoordinator.currentCheckpoint?.pendingSync, isFalse);
      expect(queuedCoordinator.currentCheckpoint?.lastSyncedSteps, 3600);

      expect(
        repository.savedDrafts
            .map((d) => '${formatStepsDate(d.calendarDate)}:${d.stepCount}')
            .toList(),
        [
          '${formatStepsDate(day1)}:1200',
          '${formatStepsDate(day2)}:2400',
          '${formatStepsDate(day3)}:3600',
        ],
      );
    });

    test('queue persistence failure during rollover falls back safely to pendingPriorDaySync', () async {
      final day1 = DateTime(today.year, today.month, today.day - 1);
      final priorCheckpoint = DailyStepCheckpoint(
        ownerUserId: _ownerA,
        calendarDate: day1,
        accumulatedSteps: 420,
        sensorKind: StepSensorKind.stepCounter,
        lastCounterValue: 5420,
        lastElapsedRealtimeMs: 120000,
        lastEventTimestamp: DateTime.utc(
          day1.year,
          day1.month,
          day1.day,
          23,
          50,
        ),
        updatedAt: DateTime.utc(day1.year, day1.month, day1.day, 23, 50),
        pendingSync: true,
      );
      await checkpointStore.save(priorCheckpoint);
      await queuedCoordinator.attachOwner(_ownerA);

      queueKv.failWrite = true;
      final blocked = await queuedCoordinator.rolloverPriorDayToQueue(
        ownerUserId: _ownerA,
        targetDate: today,
      );
      expect(blocked.outcome, StepSyncOutcome.pendingPriorDaySync);
      expect(queuedCoordinator.hasUnsynchronizedPriorDay(today), isTrue);
      expect(queuedCoordinator.currentCheckpoint?.accumulatedSteps, 420);
      expect(queuedCoordinator.pendingBatches, isEmpty);

      final directBlocked = await queuedCoordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: today, steps: 50, lastCounter: 5470),
      );
      expect(directBlocked.outcome, StepSyncOutcome.pendingPriorDaySync);
      expect(
        queuedCoordinator.currentCheckpoint?.calendarDate,
        stepsCalendarDate(day1),
      );
      expect(repository.saveForDateCallCount, 0);
    });

    test('in-flight target growth (1,200 -> 1,230) preserves 1,230 batch with confirmed 1,200 baseline', () async {
      final coordinatorHighThreshold = AutomaticStepSyncCoordinator(
        repository: repository,
        checkpointStore: checkpointStore,
        syncQueueStore: queueStore,
        policy: const AutomaticStepSyncPolicy(
          stepThreshold: 100,
          debounceInterval: Duration(seconds: 30),
        ),
        clock: () => fakeNow,
        timerFactory: (duration, callback) {
          final timer = _ControllableTimer(duration, callback);
          timers.add(timer);
          return timer;
        },
      );
      addTearDown(coordinatorHighThreshold.dispose);

      await coordinatorHighThreshold.attachOwner(_ownerA);

      // Seed an initial synced baseline of 1,190 so 1,200->1,230 delta stays below threshold 100.
      final seed = await coordinatorHighThreshold.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(
          date: today,
          steps: 1190,
          lastCounter: 1190,
        ),
        forceFlush: true,
      );
      expect(seed.outcome, StepSyncOutcome.synced);

      final blocker = Completer<void>();
      final entered = Completer<void>();
      repository.saveBlocker = blocker;
      repository.onSaveEntered = () {
        if (!entered.isCompleted) entered.complete();
      };

      // Start uploading 1,200 explicitly.
      final upload1200 = coordinatorHighThreshold.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(
          date: today,
          steps: 1200,
          lastCounter: 1200,
        ),
        forceFlush: true,
      );
      await entered.future;

      // While 1,200 is uploading, local count grows to 1,230 (below threshold 100).
      fakeNow = fakeNow.add(const Duration(seconds: 2));
      final growth1230 = await coordinatorHighThreshold.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(
          date: today,
          steps: 1230,
          lastCounter: 1230,
        ),
      );
      expect(growth1230.outcome, StepSyncOutcome.deferredLocalOnly);

      // Complete the 1,200 upload.
      repository.saveBlocker = null;
      blocker.complete();
      final result1200 = await upload1200;
      expect(result1200.outcome, StepSyncOutcome.synced);

      // The 1,230 pending batch MUST NOT have been deleted; it now holds the 1,200 baseline.
      expect(coordinatorHighThreshold.pendingBatches.length, 1);
      final remaining = coordinatorHighThreshold.pendingBatches.single;
      expect(remaining.targetStepCount, 1230);
      expect(remaining.lastSyncedSteps, 1200);
      expect(remaining.lastSyncedRecordId, isNotNull);
      expect(remaining.lastSyncedUpdatedAt, isNotNull);
      expect(
        coordinatorHighThreshold.currentCheckpoint?.accumulatedSteps,
        1230,
      );
      expect(coordinatorHighThreshold.currentCheckpoint?.lastSyncedSteps, 1200);
      expect(coordinatorHighThreshold.currentCheckpoint?.pendingSync, isTrue);

      // Follow-up flush uploads 1,230 and empties the durable queue.
      final followUp = await coordinatorHighThreshold.flush(
        ownerUserId: _ownerA,
      );
      expect(followUp.outcome, StepSyncOutcome.synced);
      expect(followUp.syncedRecord?.stepCount, 1230);
      expect(coordinatorHighThreshold.pendingBatches, isEmpty);
      expect(coordinatorHighThreshold.currentCheckpoint?.pendingSync, isFalse);
    });

    test('chronological drain stops on transient failure while preserving earlier synced batches', () async {
      final day1 = DateTime(today.year, today.month, today.day - 2);
      final day2 = DateTime(today.year, today.month, today.day - 1);
      final day3 = today;

      await queueStore.enqueueOrCoalesce(
        batch: PendingStepSyncBatch(
          batchId: PendingStepSyncBatch.buildBatchId(
            ownerUserId: _ownerA,
            calendarDate: day1,
          ),
          ownerUserId: _ownerA,
          calendarDate: day1,
          targetStepCount: 1000,
          firstQueuedAt: fakeNow,
          lastUpdatedAt: fakeNow,
        ),
      );
      await queueStore.enqueueOrCoalesce(
        batch: PendingStepSyncBatch(
          batchId: PendingStepSyncBatch.buildBatchId(
            ownerUserId: _ownerA,
            calendarDate: day2,
          ),
          ownerUserId: _ownerA,
          calendarDate: day2,
          targetStepCount: 2000,
          firstQueuedAt: fakeNow,
          lastUpdatedAt: fakeNow,
        ),
      );
      await queueStore.enqueueOrCoalesce(
        batch: PendingStepSyncBatch(
          batchId: PendingStepSyncBatch.buildBatchId(
            ownerUserId: _ownerA,
            calendarDate: day3,
          ),
          ownerUserId: _ownerA,
          calendarDate: day3,
          targetStepCount: 3000,
          firstQueuedAt: fakeNow,
          lastUpdatedAt: fakeNow,
        ),
      );
      await queuedCoordinator.attachOwner(_ownerA);
      final day2OriginalId = queuedCoordinator.pendingBatches[1].batchId;

      // Succeed on Day 1, then inject transient unavailable failure for Day 2.
      repository.onSaveEntered = () {
        if (repository.saveForDateCallCount == 2) {
          repository.nextSaveFailure = DailyStepsFailureKind.unavailable;
        }
      };

      final firstPass = await queuedCoordinator.flush(ownerUserId: _ownerA);
      expect(firstPass.outcome, StepSyncOutcome.failed);
      expect(firstPass.failureKind, DailyStepsFailureKind.unavailable);

      // Day 1 succeeded and was removed; Day 2 failed and halted pass before Day 3.
      expect(repository.saveForDateCallCount, 2);
      expect(
        queuedCoordinator.pendingBatches
            .map((b) => formatStepsDate(b.calendarDate))
            .toList(),
        [formatStepsDate(day2), formatStepsDate(day3)],
      );
      expect(queuedCoordinator.pendingBatches[0].batchId, day2OriginalId);
      expect(queuedCoordinator.pendingBatches[0].attemptCount, 1);
      expect(
        queuedCoordinator.pendingBatches[0].lastFailureKind,
        DailyStepsFailureKind.unavailable,
      );
      expect(queuedCoordinator.pendingBatches[1].attemptCount, 0);

      // Second pass after 5s backoff elapses drains Day 2 and Day 3 cleanly.
      fakeNow = fakeNow.add(const Duration(seconds: 5));
      repository.onSaveEntered = null;
      final secondPass = await queuedCoordinator.flush(ownerUserId: _ownerA);
      expect(secondPass.outcome, StepSyncOutcome.synced);
      expect(queuedCoordinator.pendingBatches, isEmpty);
    });

    test('preserves manual and health_integration authority on queued batches without starving later dates', () async {
      final day1 = DateTime(today.year, today.month, today.day - 2);
      final day2 = DateTime(today.year, today.month, today.day - 1);
      final day3 = today;

      repository.seedRemote(
        owner: _ownerA,
        date: day1,
        steps: 500,
        source: StepRecordingSource.manual,
      );
      repository.seedRemote(
        owner: _ownerA,
        date: day2,
        steps: 600,
        source: StepRecordingSource.healthIntegration,
      );

      for (final entry in <(DateTime, int)>[
        (day1, 3000),
        (day2, 4000),
        (day3, 1500),
      ]) {
        await queueStore.enqueueOrCoalesce(
          batch: PendingStepSyncBatch(
            batchId: PendingStepSyncBatch.buildBatchId(
              ownerUserId: _ownerA,
              calendarDate: entry.$1,
            ),
            ownerUserId: _ownerA,
            calendarDate: entry.$1,
            targetStepCount: entry.$2,
            firstQueuedAt: fakeNow,
            lastUpdatedAt: fakeNow,
          ),
        );
      }

      await queuedCoordinator.attachOwner(_ownerA);
      final result = await queuedCoordinator.flush(ownerUserId: _ownerA);
      expect(result.outcome, StepSyncOutcome.failed);
      expect(result.failureKind, DailyStepsFailureKind.conflict);

      // Day 1 manual record remained 500 and stale queued batch was removed.
      final remoteDay1 = (await repository.getForDate(
        day1,
      ) as DailyStepsSuccess<DailyStepRecord?>).value;
      expect(remoteDay1?.stepCount, 500);
      expect(remoteDay1?.source, StepRecordingSource.manual);

      // Day 2 health_integration record remained untouched and its batch stays recoverable.
      final remoteDay2 = (await repository.getForDate(
        day2,
      ) as DailyStepsSuccess<DailyStepRecord?>).value;
      expect(remoteDay2?.stepCount, 600);
      expect(remoteDay2?.source, StepRecordingSource.healthIntegration);

      // Day 3 still synced cleanly despite Day 2's health_integration conflict.
      final remoteDay3 = (await repository.getForDate(
        day3,
      ) as DailyStepsSuccess<DailyStepRecord?>).value;
      expect(remoteDay3?.stepCount, 1500);
      expect(remoteDay3?.source, StepRecordingSource.device);

      expect(queuedCoordinator.pendingBatches.length, 1);
      expect(
        queuedCoordinator.pendingBatches.single.calendarDate,
        stepsCalendarDate(day2),
      );
      expect(
        queuedCoordinator.pendingBatches.single.lastFailureKind,
        DailyStepsFailureKind.conflict,
      );
    });

    test('manual edit and deletion reconcile historical queued batches without overwriting today', () async {
      final day1 = DateTime(today.year, today.month, today.day - 2);
      final day2 = DateTime(today.year, today.month, today.day - 1);
      final day3 = today;

      await queuedCoordinator.attachOwner(_ownerA);
      repository.nextSaveFailure = DailyStepsFailureKind.unavailable;
      await queuedCoordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day1, steps: 1000, lastCounter: 1000),
      );
      repository.nextSaveFailure = DailyStepsFailureKind.unavailable;
      await queuedCoordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day2, steps: 2000, lastCounter: 3000),
      );
      repository.nextSaveFailure = DailyStepsFailureKind.unavailable;
      await queuedCoordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day3, steps: 750, lastCounter: 3750),
      );

      final manualDay1 = repository.seedRemote(
        owner: _ownerA,
        date: day1,
        steps: 4500,
        source: StepRecordingSource.manual,
      );
      final saveReconcile = await queuedCoordinator.reanchorFromManualMutation(
        StepManualSavedMutation(manualDay1),
      );
      expect(
        saveReconcile.outcome,
        StepSyncOutcome.reconciledManualAuthoritative,
      );
      expect(queuedCoordinator.hasPendingBatchForDate(day1), isFalse);
      expect(
        queuedCoordinator.currentCheckpoint?.calendarDate,
        stepsCalendarDate(day3),
      );
      expect(queuedCoordinator.currentCheckpoint?.accumulatedSteps, 750);

      final deleteReconcile = await queuedCoordinator
          .reanchorFromManualMutation(
            StepManualDeletedMutation(ownerUserId: _ownerA, calendarDate: day2),
          );
      expect(deleteReconcile.outcome, StepSyncOutcome.reconciledManualDeletion);
      expect(queuedCoordinator.hasPendingBatchForDate(day2), isFalse);
      expect(
        queuedCoordinator.currentCheckpoint?.calendarDate,
        stepsCalendarDate(day3),
      );
      expect(queuedCoordinator.currentCheckpoint?.accumulatedSteps, 750);
    });

    test('sign-out preserves Owner A queue, isolates Owner B, and serializes overlapping triggers', () async {
      final day1 = DateTime(today.year, today.month, today.day - 1);
      await queuedCoordinator.attachOwner(_ownerA);
      repository.nextSaveFailure = DailyStepsFailureKind.unavailable;
      await queuedCoordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day1, steps: 1400, lastCounter: 1400),
      );
      expect(queuedCoordinator.pendingBatchCount, 1);

      // Sign out Owner A -> in-memory queue cleared, durable queue preserved on disk.
      await queuedCoordinator.detachOwner(flushPending: false);
      expect(queuedCoordinator.pendingBatches, isEmpty);
      final persistedForA = (await queueStore.load(
        ownerUserId: _ownerA,
      ) as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value;
      expect(persistedForA.single.targetStepCount, 1400);

      // Sign in Owner B -> sees empty queue and cannot sync Owner A's data.
      repository.activeOwner = _ownerB;
      await queuedCoordinator.attachOwner(_ownerB);
      expect(queuedCoordinator.pendingBatches, isEmpty);
      final ownerBFlush = await queuedCoordinator.flush(ownerUserId: _ownerB);
      expect(ownerBFlush.outcome, StepSyncOutcome.skippedUnchanged);

      // Re-attach Owner A after backoff elapses -> restores Owner A's queued batch and serializes overlapping flushes.
      fakeNow = fakeNow.add(const Duration(seconds: 5));
      repository.activeOwner = _ownerA;
      await queuedCoordinator.attachOwner(_ownerA);
      expect(queuedCoordinator.pendingBatchCount, 1);

      final blocker = Completer<void>();
      final entered = Completer<void>();
      repository.saveBlocker = blocker;
      repository.onSaveEntered = () {
        if (!entered.isCompleted) entered.complete();
      };

      final flush1 = queuedCoordinator.flush(ownerUserId: _ownerA);
      await entered.future;
      final flush2 = queuedCoordinator.flush(ownerUserId: _ownerA);
      repository.saveBlocker = null;
      blocker.complete();

      final results = await Future.wait([flush1, flush2]);
      expect(results[0].outcome, StepSyncOutcome.synced);
      expect(results[1].outcome, StepSyncOutcome.synced);
      expect(repository.maxConcurrentSaveCalls, 1);
      expect(queuedCoordinator.pendingBatches, isEmpty);
    });
  });
}
