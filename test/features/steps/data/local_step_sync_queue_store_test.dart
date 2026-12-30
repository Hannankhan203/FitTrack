import 'dart:convert';

import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/pending_step_sync_batch.dart';
import 'package:fittrack/features/steps/domain/step_sync_queue_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerB = '123e4567-e89b-42d3-a456-426614174002';
const _recordId = '123e4567-e89b-42d3-a456-426614174099';

class _InMemoryQueueKvStore implements StepSyncQueueKeyValueStore {
  final Map<String, String> values = <String, String>{};
  bool failRead = false;
  bool failWriteReturnFalse = false;
  bool throwOnWrite = false;
  bool failRemoveReturnFalse = false;

  @override
  Future<String?> readString(String key) async {
    if (failRead) throw StateError('queue storage read failure');
    return values[key];
  }

  @override
  Future<bool> writeString(String key, String value) async {
    if (throwOnWrite) throw StateError('queue storage write failure');
    if (failWriteReturnFalse) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (failRemoveReturnFalse) return false;
    values.remove(key);
    return true;
  }
}

PendingStepSyncBatch _batch({
  String owner = _ownerA,
  DateTime? date,
  int targetSteps = 1200,
  int revision = 1,
  int? lastSyncedSteps,
  String? lastSyncedRecordId,
  DateTime? lastSyncedUpdatedAt,
  bool isManualBaseline = false,
  DateTime? manualBaselineUpdatedAt,
  int attemptCount = 0,
  DateTime? firstQueuedAt,
  DateTime? lastUpdatedAt,
  DateTime? lastAttemptAt,
  DateTime? nextRetryAt,
  DailyStepsFailureKind? lastFailureKind,
}) {
  final effectiveDate = date ?? DateTime(2026, 12, 28);
  final queued = firstQueuedAt ?? DateTime.utc(2026, 12, 28, 10, 0);
  return PendingStepSyncBatch(
    batchId: PendingStepSyncBatch.buildBatchId(
      ownerUserId: owner,
      calendarDate: effectiveDate,
      revision: revision,
    ),
    ownerUserId: owner,
    calendarDate: effectiveDate,
    targetStepCount: targetSteps,
    lastSyncedSteps: lastSyncedSteps,
    lastSyncedRecordId: lastSyncedRecordId,
    lastSyncedUpdatedAt: lastSyncedUpdatedAt,
    isManualBaseline: isManualBaseline,
    manualBaselineUpdatedAt: manualBaselineUpdatedAt,
    attemptCount: attemptCount,
    firstQueuedAt: queued,
    lastUpdatedAt: lastUpdatedAt ?? queued,
    lastAttemptAt: lastAttemptAt,
    nextRetryAt: nextRetryAt,
    lastFailureKind: lastFailureKind,
  );
}

void main() {
  late _InMemoryQueueKvStore kvStore;
  late LocalStepSyncQueueStore store;

  setUp(() {
    kvStore = _InMemoryQueueKvStore();
    store = LocalStepSyncQueueStore(store: kvStore);
  });

  group('PendingStepSyncBatch validation and identity', () {
    test(
      'roundtrips full serialization including retry and baseline metadata',
      () {
        final original = _batch(
          owner: _ownerA.toUpperCase(),
          date: DateTime(2026, 12, 28, 15, 45),
          targetSteps: 3450,
          lastSyncedSteps: 3000,
          lastSyncedRecordId: _recordId,
          lastSyncedUpdatedAt: DateTime.utc(2026, 12, 28, 9, 30),
          isManualBaseline: true,
          manualBaselineUpdatedAt: DateTime.utc(2026, 12, 28, 9, 0),
          attemptCount: 2,
          firstQueuedAt: DateTime.utc(2026, 12, 28, 10, 0),
          lastUpdatedAt: DateTime.utc(2026, 12, 28, 10, 15),
          lastAttemptAt: DateTime.utc(2026, 12, 28, 10, 15),
          nextRetryAt: DateTime.utc(2026, 12, 28, 10, 20),
          lastFailureKind: DailyStepsFailureKind.unavailable,
        );

        final decoded = PendingStepSyncBatch.fromJson(original.toJson());
        expect(decoded, original);
        expect(decoded.ownerUserId, _ownerA);
        expect(decoded.calendarDate, DateTime.utc(2026, 12, 28));
        expect(
          decoded.schemaVersion,
          PendingStepSyncBatch.currentSchemaVersion,
        );
      },
    );

    test('rejects invalid owner UUIDs, negative counts, partial sync metadata, and bad schema versions', () {
      final validJson = _batch().toJson();

      expect(
        () =>
            PendingStepSyncBatch.fromJson({...validJson, 'schema_version': 99}),
        throwsA(isA<DailyStepsValidationException>()),
      );
      expect(
        () => PendingStepSyncBatch.fromJson({
          ...validJson,
          'owner_user_id': 'bad-id',
        }),
        throwsA(isA<DailyStepsValidationException>()),
      );
      expect(
        () => PendingStepSyncBatch.fromJson({
          ...validJson,
          'target_step_count': -1,
        }),
        throwsA(isA<DailyStepsValidationException>()),
      );
      expect(
        () =>
            PendingStepSyncBatch.fromJson({...validJson, 'attempt_count': -2}),
        throwsA(isA<DailyStepsValidationException>()),
      );
      expect(
        () => PendingStepSyncBatch.fromJson({
          ...validJson,
          'last_synced_record_id': _recordId,
          'last_synced_updated_at': null,
          'last_synced_steps': 500,
        }),
        throwsA(isA<DailyStepsValidationException>()),
      );
      expect(
        () => PendingStepSyncBatch.fromJson({
          ...validJson,
          'first_queued_at': DateTime.utc(
            2026,
            12,
            28,
            12,
            0,
          ).toIso8601String(),
          'last_updated_at': DateTime.utc(
            2026,
            12,
            28,
            11,
            0,
          ).toIso8601String(),
        }),
        throwsA(isA<DailyStepsValidationException>()),
      );
      expect(
        PendingStepSyncBatch.tryFromJson({
          ...validJson,
          'owner_user_id': _ownerB,
        }, expectedOwnerUserId: _ownerA),
        isNull,
      );
    });

    test('keeps batchId stable across retries and bumps revision only when target increases', () {
      final initial = _batch(targetSteps: 1200);
      final failed = initial.recordAttemptFailure(
        failureKind: DailyStepsFailureKind.unavailable,
        attemptedAt: DateTime.utc(2026, 12, 28, 10, 5),
      );
      expect(failed.batchId, initial.batchId);
      expect(failed.attemptCount, 1);
      expect(failed.lastFailureKind, DailyStepsFailureKind.unavailable);

      final coalescedSame = failed.coalesceWith(
        _batch(
          targetSteps: 1100,
          firstQueuedAt: DateTime.utc(2026, 12, 28, 10, 6),
        ),
      );
      expect(coalescedSame.targetStepCount, 1200);
      expect(coalescedSame.batchId, initial.batchId);
      expect(coalescedSame.attemptCount, 1);

      final coalescedHigher = failed.coalesceWith(
        _batch(
          targetSteps: 1230,
          firstQueuedAt: DateTime.utc(2026, 12, 28, 10, 7),
        ),
      );
      expect(coalescedHigher.targetStepCount, 1230);
      expect(coalescedHigher.batchId, '$_ownerA:2026-12-28:r2');
      expect(coalescedHigher.attemptCount, 0);
      expect(coalescedHigher.lastFailureKind, isNull);

      final withBaseline = coalescedHigher.withConfirmedBaseline(
        record: DailyStepRecord(
          id: _recordId,
          ownerUserId: _ownerA,
          calendarDate: DateTime(2026, 12, 28),
          stepCount: 1200,
          source: StepRecordingSource.device,
          createdAt: DateTime.utc(2026, 12, 28, 10, 8),
          updatedAt: DateTime.utc(2026, 12, 28, 10, 8),
        ),
        updatedAt: DateTime.utc(2026, 12, 28, 10, 8),
      );
      expect(withBaseline.batchId, coalescedHigher.batchId);
      expect(withBaseline.targetStepCount, 1230);
      expect(withBaseline.lastSyncedSteps, 1200);
      expect(withBaseline.lastSyncedRecordId, _recordId);
    });
  });

  group('LocalStepSyncQueueStore persistence, ordering, coalescing, and isolation', () {
    test(
      'loads chronologically ascending and coalesces duplicate calendar dates',
      () async {
        final day3 = _batch(date: DateTime(2026, 12, 30), targetSteps: 800);
        final day1 = _batch(date: DateTime(2026, 12, 28), targetSteps: 1500);
        final day2Initial = _batch(
          date: DateTime(2026, 12, 29),
          targetSteps: 600,
        );
        final day2Higher = _batch(
          date: DateTime(2026, 12, 29),
          targetSteps: 950,
          firstQueuedAt: DateTime.utc(2026, 12, 29, 12, 0),
        );

        expect(
          await store.enqueueOrCoalesce(batch: day3),
          isA<StepSyncQueueStoreSuccess<PendingStepSyncBatch>>(),
        );
        expect(
          await store.enqueueOrCoalesce(batch: day1),
          isA<StepSyncQueueStoreSuccess<PendingStepSyncBatch>>(),
        );
        expect(
          await store.enqueueOrCoalesce(batch: day2Initial),
          isA<StepSyncQueueStoreSuccess<PendingStepSyncBatch>>(),
        );
        final coalesced = await store.enqueueOrCoalesce(batch: day2Higher);
        expect(
          (coalesced as StepSyncQueueStoreSuccess<PendingStepSyncBatch>)
              .value
              .targetStepCount,
          950,
        );

        final loaded = (await store.load(
          ownerUserId: _ownerA,
        ) as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value;
        expect(loaded.map((b) => formatStepsDate(b.calendarDate)).toList(), [
          '2026-12-28',
          '2026-12-29',
          '2026-12-30',
        ]);
        expect(loaded[1].targetStepCount, 950);
        expect(loaded[1].batchId, '$_ownerA:2026-12-29:r2');
      },
    );

    test(
      'isolates queues across accounts and clears only the requested owner',
      () async {
        kvStore.values['fittrack.appearance'] = 'dark';
        await store.enqueueOrCoalesce(
          batch: _batch(
            owner: _ownerA,
            date: DateTime(2026, 12, 28),
            targetSteps: 1111,
          ),
        );
        await store.enqueueOrCoalesce(
          batch: _batch(
            owner: _ownerB,
            date: DateTime(2026, 12, 28),
            targetSteps: 2222,
          ),
        );

        final clearA = await store.clear(ownerUserId: _ownerA);
        expect(clearA, isA<StepSyncQueueStoreSuccess<void>>());

        final loadedA = (await store.load(
          ownerUserId: _ownerA,
        ) as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value;
        final loadedB = (await store.load(
          ownerUserId: _ownerB,
        ) as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value;

        expect(loadedA, isEmpty);
        expect(loadedB.single.ownerUserId, _ownerB);
        expect(loadedB.single.targetStepCount, 2222);
        expect(kvStore.values['fittrack.appearance'], 'dark');
      },
    );

    test('enforces capacity limit without silently truncating unsynchronized dates', () async {
      final boundedStore = LocalStepSyncQueueStore(
        store: kvStore,
        maxPendingBatches: 2,
      );
      await boundedStore.enqueueOrCoalesce(
        batch: _batch(date: DateTime(2026, 12, 28), targetSteps: 1000),
      );
      await boundedStore.enqueueOrCoalesce(
        batch: _batch(date: DateTime(2026, 12, 29), targetSteps: 2000),
      );

      // Coalescing an existing date still succeeds at capacity.
      final sameDate = await boundedStore.enqueueOrCoalesce(
        batch: _batch(date: DateTime(2026, 12, 29), targetSteps: 2400),
      );
      expect(sameDate, isA<StepSyncQueueStoreSuccess<PendingStepSyncBatch>>());

      // Adding a 3rd distinct date fails explicitly with capacityExceeded.
      final overflow = await boundedStore.enqueueOrCoalesce(
        batch: _batch(date: DateTime(2026, 12, 30), targetSteps: 500),
      );
      expect(
        (overflow as StepSyncQueueStoreFailure<PendingStepSyncBatch>).kind,
        StepSyncQueueStoreFailureKind.capacityExceeded,
      );

      final persisted = (await boundedStore.load(
        ownerUserId: _ownerA,
      ) as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value;
      expect(persisted.length, 2);
      expect(persisted[0].targetStepCount, 1000);
      expect(persisted[1].targetStepCount, 2400);
    });

    test('fails with corruptStorage and preserves raw JSON byte-for-byte when an envelope contains a malformed batch', () async {
      final keyA = LocalStepSyncQueueStore.storageKeyForOwner(_ownerA);
      final existingValidBatch = _batch(
        owner: _ownerA,
        date: DateTime(2026, 12, 28),
        targetSteps: 1800,
      );
      final incomingValidBatch = _batch(
        owner: _ownerA,
        date: DateTime(2026, 12, 29),
        targetSteps: 2400,
      );
      final malformedBatchJson = <String, Object?>{
        ...existingValidBatch.toJson(),
        'calendar_date': '2026-12-27',
        'target_step_count': -50,
      };

      final originalRaw = jsonEncode(<String, Object?>{
        'schema_version': LocalStepSyncQueueStore.currentEnvelopeSchemaVersion,
        'owner_user_id': _ownerA,
        'batches': <Object?>[existingValidBatch.toJson(), malformedBatchJson],
      });
      kvStore.values[keyA] = originalRaw;

      // Load must fail closed rather than returning a partial queue.
      final loadResult = await store.load(ownerUserId: _ownerA);
      expect(
        (loadResult as StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>)
            .kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      expect(kvStore.values[keyA], originalRaw);

      // Enqueueing a valid batch must not overwrite the corrupt envelope.
      final enqueueResult = await store.enqueueOrCoalesce(
        batch: incomingValidBatch,
      );
      expect(
        (enqueueResult as StepSyncQueueStoreFailure<PendingStepSyncBatch>).kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      expect(kvStore.values[keyA], originalRaw);

      // Updating an existing valid date must fail without invoking transform or
      // modifying stored JSON.
      var transformCalled = false;
      final updateResult = await store.updateBatch(
        ownerUserId: _ownerA,
        calendarDate: existingValidBatch.calendarDate,
        transform: (existing) {
          transformCalled = true;
          return existing;
        },
      );
      expect(
        (updateResult as StepSyncQueueStoreFailure<PendingStepSyncBatch?>).kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      expect(transformCalled, isFalse);
      expect(kvStore.values[keyA], originalRaw);

      // Removing a valid date must also fail without modifying stored JSON.
      final removeResult = await store.removeBatch(
        ownerUserId: _ownerA,
        calendarDate: existingValidBatch.calendarDate,
        expectedBatchId: existingValidBatch.batchId,
      );
      expect(
        (removeResult as StepSyncQueueStoreFailure<bool>).kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      expect(kvStore.values[keyA], originalRaw);

      // saveAll must also refuse to overwrite an envelope with malformed items.
      final saveAllResult = await store.saveAll(
        ownerUserId: _ownerA,
        batches: <PendingStepSyncBatch>[incomingValidBatch],
      );
      expect(
        (saveAllResult as StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>)
            .kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      expect(kvStore.values[keyA], originalRaw);
    });

    test('fails with corruptStorage and preserves raw JSON when batch ownership cannot be safely established', () async {
      final keyA = LocalStepSyncQueueStore.storageKeyForOwner(_ownerA);
      final validBatch = _batch(
        owner: _ownerA,
        date: DateTime(2026, 12, 28),
        targetSteps: 1500,
      );
      final unidentifiableCases = <Object?>[
        <String, Object?>{'corrupt': true},
        <String, Object?>{
          ...validBatch.toJson(),
          'owner_user_id': 'not-a-uuid',
        },
        'unexpected-string-entry',
        null,
      ];

      for (final badEntry in unidentifiableCases) {
        final raw = jsonEncode(<String, Object?>{
          'schema_version':
              LocalStepSyncQueueStore.currentEnvelopeSchemaVersion,
          'owner_user_id': _ownerA,
          'batches': <Object?>[validBatch.toJson(), badEntry],
        });
        kvStore.values[keyA] = raw;

        final loaded = await store.load(ownerUserId: _ownerA);
        expect(
          (loaded as StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>)
              .kind,
          StepSyncQueueStoreFailureKind.corruptStorage,
        );
        expect(kvStore.values[keyA], raw);

        final enqueued = await store.enqueueOrCoalesce(
          batch: _batch(
            owner: _ownerA,
            date: DateTime(2026, 12, 30),
            targetSteps: 900,
          ),
        );
        expect(
          (enqueued as StepSyncQueueStoreFailure<PendingStepSyncBatch>).kind,
          StepSyncQueueStoreFailureKind.corruptStorage,
        );
        expect(kvStore.values[keyA], raw);
      }
    });

    test('never exposes, synchronizes, or modifies foreign-owner data embedded in an owner envelope', () async {
      final keyA = LocalStepSyncQueueStore.storageKeyForOwner(_ownerA);
      final keyB = LocalStepSyncQueueStore.storageKeyForOwner(_ownerB);
      final ownerABatch = _batch(
        owner: _ownerA,
        date: DateTime(2026, 12, 28),
        targetSteps: 1800,
      );
      final ownerBStoredBatch = _batch(
        owner: _ownerB,
        date: DateTime(2026, 12, 28),
        targetSteps: 4300,
      );
      final foreignBatchInOwnerA = _batch(
        owner: _ownerB,
        date: DateTime(2026, 12, 29),
        targetSteps: 9999,
      );

      // Persist owner B's legitimate queue under owner B's key.
      expect(
        await store.enqueueOrCoalesce(batch: ownerBStoredBatch),
        isA<StepSyncQueueStoreSuccess<PendingStepSyncBatch>>(),
      );
      final originalOwnerBRaw = kvStore.values[keyB]!;

      // Inject a clearly identifiable foreign-owner batch inside owner A's
      // envelope alongside owner A's valid batch.
      final originalOwnerARaw = jsonEncode(<String, Object?>{
        'schema_version': LocalStepSyncQueueStore.currentEnvelopeSchemaVersion,
        'owner_user_id': _ownerA,
        'batches': <Object?>[
          ownerABatch.toJson(),
          foreignBatchInOwnerA.toJson(),
        ],
      });
      kvStore.values[keyA] = originalOwnerARaw;

      // Owner A must never receive owner B's batch and must fail closed.
      final loadA = await store.load(ownerUserId: _ownerA);
      expect(
        (loadA as StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>).kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      expect(kvStore.values[keyA], originalOwnerARaw);

      // No read-modify-write by owner A may overwrite or discard the stored
      // foreign entry or touch owner B's own queue.
      final enqueueA = await store.enqueueOrCoalesce(
        batch: _batch(
          owner: _ownerA,
          date: DateTime(2026, 12, 30),
          targetSteps: 500,
        ),
      );
      expect(
        (enqueueA as StepSyncQueueStoreFailure<PendingStepSyncBatch>).kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      final updateA = await store.updateBatch(
        ownerUserId: _ownerA,
        calendarDate: ownerABatch.calendarDate,
        transform: (existing) => existing,
      );
      expect(
        (updateA as StepSyncQueueStoreFailure<PendingStepSyncBatch?>).kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      final removeA = await store.removeBatch(
        ownerUserId: _ownerA,
        calendarDate: ownerABatch.calendarDate,
      );
      expect(
        (removeA as StepSyncQueueStoreFailure<bool>).kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      final saveAllA = await store.saveAll(
        ownerUserId: _ownerA,
        batches: <PendingStepSyncBatch>[ownerABatch],
      );
      expect(
        (saveAllA as StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>)
            .kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );

      expect(kvStore.values[keyA], originalOwnerARaw);
      expect(kvStore.values[keyB], originalOwnerBRaw);

      // Owner B's own queue remains completely intact and loadable.
      final loadB = await store.load(ownerUserId: _ownerB);
      expect(
        (loadB as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value,
        [ownerBStoredBatch],
      );
    });

    test('fails with corruptStorage and preserves raw JSON on unreadable or mismatched envelopes', () async {
      final keyA = LocalStepSyncQueueStore.storageKeyForOwner(_ownerA);
      final validBatch = _batch(
        owner: _ownerA,
        date: DateTime(2026, 12, 28),
        targetSteps: 1800,
      );

      const rawCorrupt = '{broken-json';
      kvStore.values[keyA] = rawCorrupt;
      final corruptLoad = await store.load(ownerUserId: _ownerA);
      expect(
        (corruptLoad as StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>)
            .kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      expect(kvStore.values[keyA], rawCorrupt);

      final corruptEnqueue = await store.enqueueOrCoalesce(batch: validBatch);
      expect(
        (corruptEnqueue as StepSyncQueueStoreFailure<PendingStepSyncBatch>)
            .kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      expect(kvStore.values[keyA], rawCorrupt);

      // Mismatched envelope owner also fails closed without modifying raw JSON.
      final wrongOwnerEnvelope = jsonEncode(<String, Object?>{
        'schema_version': LocalStepSyncQueueStore.currentEnvelopeSchemaVersion,
        'owner_user_id': _ownerB,
        'batches': <Object?>[validBatch.toJson()],
      });
      kvStore.values[keyA] = wrongOwnerEnvelope;
      final wrongOwnerLoad = await store.load(ownerUserId: _ownerA);
      expect(
        (wrongOwnerLoad
                as StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>)
            .kind,
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
      expect(kvStore.values[keyA], wrongOwnerEnvelope);
    });

    test('removeBatch honors expectedBatchId and failed writes never falsely report success', () async {
      final initial = _batch(date: DateTime(2026, 12, 28), targetSteps: 1200);
      await store.enqueueOrCoalesce(batch: initial);
      final grown = (await store.enqueueOrCoalesce(
        batch: _batch(date: DateTime(2026, 12, 28), targetSteps: 1230),
      ) as StepSyncQueueStoreSuccess<PendingStepSyncBatch>).value;

      // Old batchId must NOT remove the newer revision.
      final staleRemove = await store.removeBatch(
        ownerUserId: _ownerA,
        calendarDate: DateTime(2026, 12, 28),
        expectedBatchId: initial.batchId,
      );
      expect((staleRemove as StepSyncQueueStoreSuccess<bool>).value, isFalse);

      // Matching batchId removes it.
      final exactRemove = await store.removeBatch(
        ownerUserId: _ownerA,
        calendarDate: DateTime(2026, 12, 28),
        expectedBatchId: grown.batchId,
      );
      expect((exactRemove as StepSyncQueueStoreSuccess<bool>).value, isTrue);

      // Storage write/read/remove failures surface honestly.
      kvStore.failWriteReturnFalse = true;
      final writeFail = await store.enqueueOrCoalesce(batch: initial);
      expect(
        (writeFail as StepSyncQueueStoreFailure<PendingStepSyncBatch>).kind,
        StepSyncQueueStoreFailureKind.storageUnavailable,
      );

      kvStore.failWriteReturnFalse = false;
      kvStore.throwOnWrite = true;
      final writeThrow = await store.enqueueOrCoalesce(batch: initial);
      expect(
        (writeThrow as StepSyncQueueStoreFailure<PendingStepSyncBatch>).kind,
        StepSyncQueueStoreFailureKind.storageUnavailable,
      );

      kvStore.throwOnWrite = false;
      kvStore.failRead = true;
      final readFail = await store.load(ownerUserId: _ownerA);
      expect(
        (readFail as StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>)
            .kind,
        StepSyncQueueStoreFailureKind.storageUnavailable,
      );

      kvStore.failRead = false;
      kvStore.failRemoveReturnFalse = true;
      final clearFail = await store.clear(ownerUserId: _ownerA);
      expect(
        (clearFail as StepSyncQueueStoreFailure<void>).kind,
        StepSyncQueueStoreFailureKind.storageUnavailable,
      );
    });

    test('SharedPreferences adapter persists, isolates, and clears per-owner queues', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'fittrack.appearance': 'system',
      });

      final prefsStore = LocalStepSyncQueueStore(
        store: SharedPreferencesStepSyncQueueKeyValueStore(),
      );
      final batchA = _batch(owner: _ownerA, targetSteps: 4100);
      final batchB = _batch(owner: _ownerB, targetSteps: 5200);

      expect(
        await prefsStore.enqueueOrCoalesce(batch: batchA),
        isA<StepSyncQueueStoreSuccess<PendingStepSyncBatch>>(),
      );
      expect(
        await prefsStore.enqueueOrCoalesce(batch: batchB),
        isA<StepSyncQueueStoreSuccess<PendingStepSyncBatch>>(),
      );

      expect(
        (await prefsStore.load(
          ownerUserId: _ownerA,
        ) as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value,
        [batchA],
      );

      expect(
        await prefsStore.clear(ownerUserId: _ownerA),
        isA<StepSyncQueueStoreSuccess<void>>(),
      );
      expect(
        (await prefsStore.load(
          ownerUserId: _ownerA,
        ) as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value,
        isEmpty,
      );
      expect(
        (await prefsStore.load(
          ownerUserId: _ownerB,
        ) as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value,
        [batchB],
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('fittrack.appearance'), 'system');
    });
  });
}
