import 'dart:async';

import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_accumulator.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/pending_step_sync_batch.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/step_sync_retry_policy.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

class _MemCheckpointKv implements StepCheckpointKeyValueStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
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

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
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

  /// Simulates a stale timer callback firing even after cancellation.
  void fireEvenIfCancelled() {
    _active = false;
    _callback();
  }
}

class _FakeStepsRepo implements DailyStepsRepository {
  _FakeStepsRepo({required this.clock});

  final DateTime Function() clock;

  String activeOwner = _ownerA;
  final Map<String, DailyStepRecord> records = <String, DailyStepRecord>{};
  final List<DailyStepRecordDraft> savedDrafts = <DailyStepRecordDraft>[];

  DailyStepsFailureKind? persistentSaveFailure;
  DailyStepsFailureKind? nextSaveFailure;
  DailyStepsFailureKind? Function(DailyStepRecordDraft draft)? saveFailureFor;
  Completer<void>? saveBlocker;
  void Function()? onSaveEntered;

  int saveCalls = 0;
  int activeSaveCalls = 0;
  int maxConcurrentSaveCalls = 0;
  int _idCounter = 1;

  String _key(String owner, DateTime date) =>
      '${owner.toLowerCase()}|${formatStepsDate(date)}';

  DailyStepRecord seedRemote({
    required String owner,
    required DateTime date,
    required int steps,
    required StepRecordingSource source,
    DateTime? updatedAt,
  }) {
    final normalizedDate = stepsCalendarDate(date);
    final ts = (updatedAt ?? clock()).toUtc();
    final record = DailyStepRecord(
      id: '00000000-0000-4000-8000-${(_idCounter++).toString().padLeft(12, '0')}',
      ownerUserId: owner,
      calendarDate: normalizedDate,
      stepCount: steps,
      source: source,
      recordedAt: ts,
      updatedAt: ts,
    );
    records[_key(owner, normalizedDate)] = record;
    return record;
  }

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async {
    return DailyStepsSuccess<DailyStepRecord?>(
      records[_key(activeOwner, calendarDate)],
    );
  }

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

      final failure =
          saveFailureFor?.call(draft) ??
          nextSaveFailure ??
          persistentSaveFailure;
      nextSaveFailure = null;
      if (failure != null) {
        return DailyStepsFailure<DailyStepRecord>(failure);
      }

      final key = _key(activeOwner, draft.calendarDate);
      final existing = records[key];
      if (existing != null) {
        if (updateRecordId == null || existing.id != updateRecordId) {
          return const DailyStepsFailure<DailyStepRecord>(
            DailyStepsFailureKind.conflict,
          );
        }
        if (expectedUpdatedAt != null &&
            existing.updatedAt != expectedUpdatedAt.toUtc()) {
          return const DailyStepsFailure<DailyStepRecord>(
            DailyStepsFailureKind.conflict,
          );
        }
      }

      final now = clock().toUtc();
      final saved = DailyStepRecord(
        id:
            existing?.id ??
            '00000000-0000-4000-8000-${(_idCounter++).toString().padLeft(12, '0')}',
        ownerUserId: activeOwner,
        calendarDate: draft.calendarDate,
        stepCount: draft.stepCount,
        source: draft.source,
        recordedAt: existing?.recordedAt ?? now,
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
  }) async => const DailyStepsSuccess<List<DailyStepRecord>>(<DailyStepRecord>[]);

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

DailyStepAccumulatorState _accState({
  required DateTime date,
  required int steps,
  required int lastCounter,
  DateTime? timestamp,
}) {
  final ts = (timestamp ?? DateTime.utc(date.year, date.month, date.day, 12, 0))
      .toUtc();
  return DailyStepAccumulatorState(
    calendarDate: stepsCalendarDate(date),
    accumulatedSteps: steps,
    sensorKind: StepSensorKind.stepCounter,
    lastCounterValue: lastCounter,
    lastEventTimestamp: ts,
    lastElapsedRealtimeMs: 60000,
    isManualBaseline: false,
  );
}

Future<List<PendingStepSyncBatch>> _loadPersistedQueue(
  LocalStepSyncQueueStore store,
  String owner,
) async {
  final res = await store.load(ownerUserId: owner);
  return (res as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value;
}

void main() {
  group('StepSyncRetryPolicy', () {
    test('default backoff schedule progresses 5s -> 15s -> 45s -> 2m -> 5m -> 15m and caps at 15m', () {
      const policy = StepSyncRetryPolicy();
      expect(policy.delayForAttempt(1), const Duration(seconds: 5));
      expect(policy.delayForAttempt(2), const Duration(seconds: 15));
      expect(policy.delayForAttempt(3), const Duration(seconds: 45));
      expect(policy.delayForAttempt(4), const Duration(minutes: 2));
      expect(policy.delayForAttempt(5), const Duration(minutes: 5));
      expect(policy.delayForAttempt(6), const Duration(minutes: 15));
      expect(policy.delayForAttempt(7), const Duration(minutes: 15));
      expect(policy.delayForAttempt(20), const Duration(minutes: 15));
    });

    test('classifies every DailyStepsFailureKind accurately', () {
      expect(
        StepSyncRetryPolicy.classifyFailure(DailyStepsFailureKind.unavailable),
        StepSyncFailureClass.transient,
      );
      expect(
        StepSyncRetryPolicy.classifyFailure(DailyStepsFailureKind.unexpected),
        StepSyncFailureClass.transient,
      );
      expect(
        StepSyncRetryPolicy.classifyFailure(DailyStepsFailureKind.notFound),
        StepSyncFailureClass.transient,
      );
      expect(
        StepSyncRetryPolicy.classifyFailure(
          DailyStepsFailureKind.unauthenticated,
        ),
        StepSyncFailureClass.authentication,
      );
      expect(
        StepSyncRetryPolicy.classifyFailure(
          DailyStepsFailureKind.permissionDenied,
        ),
        StepSyncFailureClass.permissionOrOwnership,
      );
      expect(
        StepSyncRetryPolicy.classifyFailure(
          DailyStepsFailureKind.ownershipMismatch,
        ),
        StepSyncFailureClass.permissionOrOwnership,
      );
      expect(
        StepSyncRetryPolicy.classifyFailure(DailyStepsFailureKind.conflict),
        StepSyncFailureClass.authoritativeConflict,
      );
      expect(
        StepSyncRetryPolicy.classifyFailure(DailyStepsFailureKind.invalidData),
        StepSyncFailureClass.permanentInvalidData,
      );
    });
  });

  group('Durable retry scheduling and backoff', () {
    late DateTime fakeNow;
    late _MemCheckpointKv checkpointKv;
    late _MemQueueKv queueKv;
    late LocalStepCheckpointStore checkpointStore;
    late LocalStepSyncQueueStore queueStore;
    late _FakeStepsRepo repository;
    late List<_ControllableTimer> timers;
    late AutomaticStepSyncCoordinator coordinator;

    final day1 = DateTime.utc(2026, 12, 26);
    final day2 = DateTime.utc(2026, 12, 27);
    final day3 = DateTime.utc(2026, 12, 28);

    AutomaticStepSyncCoordinator createCoordinator() =>
        AutomaticStepSyncCoordinator(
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
        );

    setUp(() {
      fakeNow = DateTime.utc(2026, 12, 28, 12, 0, 0);
      checkpointKv = _MemCheckpointKv();
      queueKv = _MemQueueKv();
      checkpointStore = LocalStepCheckpointStore(store: checkpointKv);
      queueStore = LocalStepSyncQueueStore(store: queueKv);
      repository = _FakeStepsRepo(clock: () => fakeNow);
      timers = <_ControllableTimer>[];
      coordinator = createCoordinator();
    });

    tearDown(() {
      coordinator.dispose();
    });

    test('persists exponential backoff delays (5s -> 15s -> 45s -> 2m -> 5m -> 15m cap) and never retries early', () async {
      await coordinator.attachOwner(_ownerA);
      repository.persistentSaveFailure = DailyStepsFailureKind.unavailable;

      // Attempt 1 fails immediately -> schedules 5s backoff.
      final first = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day3, steps: 500, lastCounter: 500),
      );
      expect(first.outcome, StepSyncOutcome.failed);
      expect(repository.saveCalls, 1);

      final expectedDelays = <Duration>[
        const Duration(seconds: 5),
        const Duration(seconds: 15),
        const Duration(seconds: 45),
        const Duration(minutes: 2),
        const Duration(minutes: 5),
        const Duration(minutes: 15),
        const Duration(minutes: 15),
      ];

      for (var i = 0; i < expectedDelays.length; i++) {
        final expectedDelay = expectedDelays[i];
        final attemptNumber = i + 1;

        final persisted = (await _loadPersistedQueue(queueStore, _ownerA))
            .single;
        expect(persisted.attemptCount, attemptNumber);
        expect(persisted.lastAttemptAt, fakeNow);
        expect(persisted.nextRetryAt, fakeNow.add(expectedDelay));
        expect(persisted.lastFailureKind, DailyStepsFailureKind.unavailable);
        expect(coordinator.hasScheduledRetry, isTrue);
        expect(coordinator.nextScheduledRetryAt, fakeNow.add(expectedDelay));
        expect(timers.where((t) => t.isActive).length, 1);

        // Before nextRetryAt: manual flush / connectivity restore must NOT retry.
        final callsBeforeEarly = repository.saveCalls;
        fakeNow = fakeNow.add(expectedDelay - const Duration(seconds: 1));
        final earlyFlush = await coordinator.flush(ownerUserId: _ownerA);
        expect(earlyFlush.outcome, StepSyncOutcome.deferredLocalOnly);
        final earlyConn = await coordinator.onConnectivityRestored(
          ownerUserId: _ownerA,
        );
        expect(earlyConn.outcome, StepSyncOutcome.deferredLocalOnly);
        expect(repository.saveCalls, callsBeforeEarly);

        // Advance to exact nextRetryAt and fire the single active timer.
        fakeNow = fakeNow.add(const Duration(seconds: 1));
        if (i < expectedDelays.length - 1) {
          final activeTimer = timers.where((t) => t.isActive).single;
          activeTimer.fire();
          await Future<void>.delayed(Duration.zero);
          expect(repository.saveCalls, callsBeforeEarly + 1);
        }
      }

      // Now connectivity succeeds on the final scheduled attempt.
      repository.persistentSaveFailure = null;
      final finalTimer = timers.where((t) => t.isActive).single;
      finalTimer.fire();
      await Future<void>.delayed(Duration.zero);

      expect(coordinator.pendingBatches, isEmpty);
      expect(coordinator.hasScheduledRetry, isFalse);
      expect(coordinator.nextScheduledRetryAt, isNull);
    });

    test('persisted nextRetryAt survives application restart and prevents premature retry', () async {
      await coordinator.attachOwner(_ownerA);
      repository.persistentSaveFailure = DailyStepsFailureKind.unavailable;

      await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day3, steps: 900, lastCounter: 900),
      );
      expect(repository.saveCalls, 1);
      final expectedNextRetry = fakeNow.add(const Duration(seconds: 5));

      // Dispose coordinator (simulating process death/restart) and recreate 2s later.
      coordinator.dispose();
      timers.clear();
      fakeNow = fakeNow.add(const Duration(seconds: 2));

      repository.persistentSaveFailure = null;
      coordinator = createCoordinator();
      await coordinator.attachOwner(_ownerA);

      // Timer should be armed for remaining 3s, and immediate flush must NOT hit remote.
      expect(coordinator.hasScheduledRetry, isTrue);
      expect(coordinator.nextScheduledRetryAt, expectedNextRetry);
      expect(timers.single.duration, const Duration(seconds: 3));

      final premature = await coordinator.drainEligiblePendingBatches(
        ownerUserId: _ownerA,
      );
      expect(premature.outcome, StepSyncOutcome.deferredLocalOnly);
      expect(repository.saveCalls, 1);

      // Advance remaining 3s and fire scheduled timer -> syncs cleanly.
      fakeNow = fakeNow.add(const Duration(seconds: 3));
      timers.where((t) => t.isActive).single.fire();
      await Future<void>.delayed(Duration.zero);

      expect(repository.saveCalls, 2);
      expect(coordinator.pendingBatches, isEmpty);
      expect(coordinator.hasScheduledRetry, isFalse);
    });

    test('recalculates next scheduled retry when head batch is removed by manual mutation', () async {
      // Seed Day 1 (backed off for 5m) and Day 2 (backed off for 10s).
      await queueStore.enqueueOrCoalesce(
        batch: PendingStepSyncBatch(
          batchId: PendingStepSyncBatch.buildBatchId(
            ownerUserId: _ownerA,
            calendarDate: day1,
          ),
          ownerUserId: _ownerA,
          calendarDate: day1,
          targetStepCount: 1000,
          attemptCount: 5,
          firstQueuedAt: fakeNow.subtract(const Duration(minutes: 10)),
          lastUpdatedAt: fakeNow,
          lastAttemptAt: fakeNow,
          nextRetryAt: fakeNow.add(const Duration(minutes: 5)),
          lastFailureKind: DailyStepsFailureKind.unavailable,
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
          attemptCount: 1,
          firstQueuedAt: fakeNow.subtract(const Duration(minutes: 2)),
          lastUpdatedAt: fakeNow,
          lastAttemptAt: fakeNow,
          nextRetryAt: fakeNow.add(const Duration(seconds: 10)),
          lastFailureKind: DailyStepsFailureKind.unavailable,
        ),
      );

      await coordinator.attachOwner(_ownerA);
      // Chronological head Day 1 governs retry schedule (5m).
      expect(
        coordinator.nextScheduledRetryAt,
        fakeNow.add(const Duration(minutes: 5)),
      );

      // User manually deletes Day 1 -> Day 2 becomes head and schedule tightens to 10s.
      await coordinator.reanchorFromManualMutation(
        StepManualDeletedMutation(ownerUserId: _ownerA, calendarDate: day1),
      );
      expect(
        coordinator.nextScheduledRetryAt,
        fakeNow.add(const Duration(seconds: 10)),
      );
      expect(timers.where((t) => t.isActive).length, 1);
      expect(
        timers.where((t) => t.isActive).single.duration,
        const Duration(seconds: 10),
      );
    });

    test('cancels retry timer and rejects stale callbacks on sign-out, owner switch, and dispose', () async {
      await coordinator.attachOwner(_ownerA);
      repository.persistentSaveFailure = DailyStepsFailureKind.unavailable;

      await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day3, steps: 400, lastCounter: 400),
      );
      expect(coordinator.hasScheduledRetry, isTrue);
      final ownerATimer = timers.where((t) => t.isActive).single;

      // Sign out Owner A -> timer cancelled immediately.
      await coordinator.detachOwner(flushPending: false);
      expect(ownerATimer.isActive, isFalse);
      expect(coordinator.hasScheduledRetry, isFalse);

      // Even if a stale callback fires after sign-out or after Owner B attaches,
      // it must never touch the repository.
      repository.persistentSaveFailure = null;
      final callsBeforeStale = repository.saveCalls;
      fakeNow = fakeNow.add(const Duration(seconds: 10));
      ownerATimer.fireEvenIfCancelled();
      await Future<void>.delayed(Duration.zero);
      expect(repository.saveCalls, callsBeforeStale);

      repository.activeOwner = _ownerB;
      await coordinator.attachOwner(_ownerB);
      ownerATimer.fireEvenIfCancelled();
      await Future<void>.delayed(Duration.zero);
      expect(repository.saveCalls, callsBeforeStale);

      // Re-attach Owner A, fail again, then dispose -> timer cancelled and ignored.
      repository.activeOwner = _ownerA;
      repository.persistentSaveFailure = DailyStepsFailureKind.unavailable;
      await coordinator.attachOwner(_ownerA);
      await coordinator.flush(ownerUserId: _ownerA);
      final timerBeforeDispose = timers.where((t) => t.isActive).single;

      coordinator.dispose();
      expect(timerBeforeDispose.isActive, isFalse);
      repository.persistentSaveFailure = null;
      fakeNow = fakeNow.add(const Duration(minutes: 1));
      final callsAtDispose = repository.saveCalls;
      timerBeforeDispose.fireEvenIfCancelled();
      await Future<void>.delayed(Duration.zero);
      expect(repository.saveCalls, callsAtDispose);
    });

    test('serializes concurrent timer, resume, and connectivity drain triggers with no overlap', () async {
      await coordinator.attachOwner(_ownerA);
      repository.persistentSaveFailure = DailyStepsFailureKind.unavailable;

      await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day3, steps: 600, lastCounter: 600),
      );
      expect(repository.saveCalls, 1);

      // Advance past 5s backoff and block the repository call in flight.
      fakeNow = fakeNow.add(const Duration(seconds: 5));
      repository.persistentSaveFailure = null;
      final blocker = Completer<void>();
      final entered = Completer<void>();
      repository.saveBlocker = blocker;
      repository.onSaveEntered = () {
        if (!entered.isCompleted) entered.complete();
      };

      // Fire timer, connectivity restore, and app resume concurrently.
      final activeTimer = timers.where((t) => t.isActive).single;
      activeTimer.fire();
      await entered.future;

      final connFuture = coordinator.onConnectivityRestored(
        ownerUserId: _ownerA,
      );
      final resumeFuture = coordinator.onAppResumed(ownerUserId: _ownerA);

      repository.saveBlocker = null;
      blocker.complete();
      final results = await Future.wait([connFuture, resumeFuture]);

      expect(results[0].outcome, StepSyncOutcome.synced);
      expect(results[1].outcome, StepSyncOutcome.synced);
      expect(repository.maxConcurrentSaveCalls, 1);
      expect(repository.saveCalls, 2);
      expect(coordinator.pendingBatches, isEmpty);
    });
  });

  group('Failure classification and non-transient recovery', () {
    late DateTime fakeNow;
    late _MemCheckpointKv checkpointKv;
    late _MemQueueKv queueKv;
    late LocalStepCheckpointStore checkpointStore;
    late LocalStepSyncQueueStore queueStore;
    late _FakeStepsRepo repository;
    late List<_ControllableTimer> timers;
    late AutomaticStepSyncCoordinator coordinator;

    final day1 = DateTime.utc(2026, 12, 26);
    final day2 = DateTime.utc(2026, 12, 27);
    final day3 = DateTime.utc(2026, 12, 28);

    setUp(() {
      fakeNow = DateTime.utc(2026, 12, 28, 12, 0, 0);
      checkpointKv = _MemCheckpointKv();
      queueKv = _MemQueueKv();
      checkpointStore = LocalStepCheckpointStore(store: checkpointKv);
      queueStore = LocalStepSyncQueueStore(store: queueKv);
      repository = _FakeStepsRepo(clock: () => fakeNow);
      timers = <_ControllableTimer>[];
      coordinator = AutomaticStepSyncCoordinator(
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
      );
    });

    tearDown(() {
      coordinator.dispose();
    });

    test('unauthenticated failure pauses retries without backoff timer until authenticated session restores', () async {
      await coordinator.attachOwner(_ownerA);
      repository.persistentSaveFailure = DailyStepsFailureKind.unauthenticated;

      final failed = await coordinator.recordAutomaticUpdate(
        ownerUserId: _ownerA,
        accumulatorState: _accState(date: day3, steps: 800, lastCounter: 800),
      );
      expect(failed.outcome, StepSyncOutcome.failed);
      expect(failed.failureKind, DailyStepsFailureKind.unauthenticated);
      expect(repository.saveCalls, 1);

      // Persisted failure metadata with NO nextRetryAt and NO active retry timer.
      final persisted = (await _loadPersistedQueue(queueStore, _ownerA)).single;
      expect(persisted.attemptCount, 1);
      expect(persisted.lastFailureKind, DailyStepsFailureKind.unauthenticated);
      expect(persisted.nextRetryAt, isNull);
      expect(coordinator.hasScheduledRetry, isFalse);
      expect(coordinator.isWaitingForAuthSession, isTrue);
      expect(coordinator.blockedState?.requiresAuthRestoration, isTrue);

      // Even after time passes and connectivity restores, remote is NOT hammered.
      fakeNow = fakeNow.add(const Duration(minutes: 10));
      final connAttempt = await coordinator.onConnectivityRestored(
        ownerUserId: _ownerA,
      );
      expect(connAttempt.outcome, StepSyncOutcome.failed);
      expect(connAttempt.failureKind, DailyStepsFailureKind.unauthenticated);
      expect(repository.saveCalls, 1);

      // Session restored -> drains cleanly and clears blocked state.
      repository.persistentSaveFailure = null;
      final restored = await coordinator.notifyAuthenticatedSessionRestored(
        ownerUserId: _ownerA,
      );
      expect(restored.outcome, StepSyncOutcome.synced);
      expect(repository.saveCalls, 2);
      expect(coordinator.pendingBatches, isEmpty);
      expect(coordinator.isWaitingForAuthSession, isFalse);
      expect(coordinator.blockedState, isNull);
    });

    test('permissionDenied and ownershipMismatch stay blocked without retry loop until explicit reconciliation', () async {
      for (final kind in <DailyStepsFailureKind>[
        DailyStepsFailureKind.permissionDenied,
        DailyStepsFailureKind.ownershipMismatch,
      ]) {
        queueKv.values.clear();
        checkpointKv.values.clear();
        repository.records.clear();
        repository.saveCalls = 0;

        await coordinator.detachOwner(flushPending: false);
        await coordinator.attachOwner(_ownerA);
        repository.persistentSaveFailure = kind;

        final failed = await coordinator.recordAutomaticUpdate(
          ownerUserId: _ownerA,
          accumulatorState: _accState(date: day3, steps: 650, lastCounter: 650),
        );
        expect(failed.outcome, StepSyncOutcome.failed);
        expect(failed.failureKind, kind);
        expect(coordinator.hasScheduledRetry, isFalse);
        expect(coordinator.hasPermissionOrOwnershipBlock, isTrue);
        expect(
          coordinator.blockedState?.requiresPermissionReconciliation,
          isTrue,
        );
        expect(coordinator.blockedState?.failureKind, kind);

        final persisted = (await _loadPersistedQueue(queueStore, _ownerA))
            .single;
        expect(persisted.nextRetryAt, isNull);
        expect(persisted.lastFailureKind, kind);

        // Connectivity restore and resume do NOT loop on permission errors.
        fakeNow = fakeNow.add(const Duration(minutes: 5));
        await coordinator.onConnectivityRestored(ownerUserId: _ownerA);
        await coordinator.onAppResumed(ownerUserId: _ownerA);
        expect(repository.saveCalls, 1);

        // Explicit reconciliation re-evaluates once and succeeds when fixed.
        repository.persistentSaveFailure = null;
        final reconciled = await coordinator
            .notifyPermissionOrAccountReconciled(ownerUserId: _ownerA);
        expect(reconciled.outcome, StepSyncOutcome.synced);
        expect(repository.saveCalls, 2);
        expect(coordinator.hasPermissionOrOwnershipBlock, isFalse);
        expect(coordinator.pendingBatches, isEmpty);
      }
    });

    test('invalidData batch is preserved without deletion or retry loop while eligible later dates still sync', () async {
      await queueStore.enqueueOrCoalesce(
        batch: PendingStepSyncBatch(
          batchId: PendingStepSyncBatch.buildBatchId(
            ownerUserId: _ownerA,
            calendarDate: day1,
          ),
          ownerUserId: _ownerA,
          calendarDate: day1,
          targetStepCount: 1500,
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
          targetStepCount: 2500,
          firstQueuedAt: fakeNow,
          lastUpdatedAt: fakeNow,
        ),
      );

      await coordinator.attachOwner(_ownerA);
      repository.saveFailureFor = (draft) =>
          draft.calendarDate == stepsCalendarDate(day1)
          ? DailyStepsFailureKind.invalidData
          : null;

      final pass1 = await coordinator.flush(ownerUserId: _ownerA);
      expect(pass1.outcome, StepSyncOutcome.failed);
      expect(pass1.failureKind, DailyStepsFailureKind.invalidData);

      // Day 2 synced cleanly despite Day 1 failing with invalidData!
      final remoteDay2 =
          (await repository.getForDate(day2)
                  as DailyStepsSuccess<DailyStepRecord?>)
              .value;
      expect(remoteDay2?.stepCount, 2500);

      // Day 1 is preserved in durable storage with diagnosable blocked state,
      // NO remote overwrite, NO silent deletion, and NO retry timer.
      final persisted = await _loadPersistedQueue(queueStore, _ownerA);
      expect(persisted, hasLength(1));
      expect(persisted.single.calendarDate, stepsCalendarDate(day1));
      expect(persisted.single.targetStepCount, 1500);
      expect(persisted.single.lastFailureKind, DailyStepsFailureKind.invalidData);
      expect(persisted.single.nextRetryAt, isNull);
      expect(coordinator.hasScheduledRetry, isFalse);
      expect(coordinator.hasPermanentInvalidDataBlock, isTrue);
      expect(coordinator.blockedState?.requiresDataRecovery, isTrue);

      // Subsequent flushes / connectivity restores do NOT retry Day 1 repeatedly.
      final callsAfterPass1 = repository.saveCalls;
      fakeNow = fakeNow.add(const Duration(minutes: 30));
      await coordinator.flush(ownerUserId: _ownerA);
      await coordinator.onConnectivityRestored(ownerUserId: _ownerA);
      expect(repository.saveCalls, callsAfterPass1);
    });

    test('manual and health_integration authority remain unchanged without spinning retry timers', () async {
      repository.seedRemote(
        owner: _ownerA,
        date: day1,
        steps: 400,
        source: StepRecordingSource.manual,
      );
      repository.seedRemote(
        owner: _ownerA,
        date: day2,
        steps: 700,
        source: StepRecordingSource.healthIntegration,
      );

      for (final entry in <(DateTime, int)>[(day1, 3000), (day2, 4000), (day3, 1800)]) {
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

      await coordinator.attachOwner(_ownerA);
      final result = await coordinator.flush(ownerUserId: _ownerA);
      expect(result.outcome, StepSyncOutcome.failed);
      expect(result.failureKind, DailyStepsFailureKind.conflict);

      // Manual Day 1 preserved at 400 and removed from queue; health_integration
      // Day 2 preserved at 700 with conflict metadata and NO retry timer; Day 3 synced.
      expect(
        (await repository.getForDate(day1) as DailyStepsSuccess<DailyStepRecord?>)
            .value
            ?.stepCount,
        400,
      );
      expect(
        (await repository.getForDate(day2) as DailyStepsSuccess<DailyStepRecord?>)
            .value
            ?.stepCount,
        700,
      );
      expect(
        (await repository.getForDate(day3) as DailyStepsSuccess<DailyStepRecord?>)
            .value
            ?.stepCount,
        1800,
      );
      expect(coordinator.pendingBatches, hasLength(1));
      expect(
        coordinator.pendingBatches.single.calendarDate,
        stepsCalendarDate(day2),
      );
      expect(coordinator.pendingBatches.single.nextRetryAt, isNull);
      expect(coordinator.hasScheduledRetry, isFalse);

      // Subsequent connectivity restore does NOT loop on the health_integration conflict.
      final callsAfter = repository.saveCalls;
      fakeNow = fakeNow.add(const Duration(minutes: 10));
      await coordinator.onConnectivityRestored(ownerUserId: _ownerA);
      expect(repository.saveCalls, callsAfter);
    });
  });
}
