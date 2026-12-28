import 'dart:convert';

import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/step_checkpoint_store.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerB = '123e4567-e89b-42d3-a456-426614174002';
const _recordId = '123e4567-e89b-42d3-a456-426614174099';

class _InMemoryKeyValueStore implements StepCheckpointKeyValueStore {
  final Map<String, String> values = <String, String>{};
  bool failRead = false;
  bool failWriteReturnFalse = false;
  bool throwOnWrite = false;
  bool failRemoveReturnFalse = false;

  @override
  Future<String?> readString(String key) async {
    if (failRead) throw StateError('storage read failure');
    return values[key];
  }

  @override
  Future<bool> writeString(String key, String value) async {
    if (throwOnWrite) throw StateError('storage write failure');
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

DailyStepCheckpoint _checkpoint({
  String owner = _ownerA,
  DateTime? date,
  int steps = 1250,
  StepSensorKind sensorKind = StepSensorKind.stepCounter,
  int? lastCounterValue = 18400,
  int? lastElapsedRealtimeMs = 950000,
  DateTime? lastEventTimestamp,
  DateTime? updatedAt,
  int? lastSyncedSteps = 1200,
  String? lastSyncedRecordId = _recordId,
  DateTime? lastSyncedUpdatedAt,
  bool pendingSync = true,
  bool isManualBaseline = false,
  DateTime? manualBaselineUpdatedAt,
}) => DailyStepCheckpoint(
  ownerUserId: owner,
  calendarDate: date ?? DateTime(2026, 12, 28),
  accumulatedSteps: steps,
  sensorKind: sensorKind,
  lastCounterValue: lastCounterValue,
  lastEventTimestamp: lastEventTimestamp ?? DateTime.utc(2026, 12, 28, 10, 15),
  lastElapsedRealtimeMs: lastElapsedRealtimeMs,
  updatedAt: updatedAt ?? DateTime.utc(2026, 12, 28, 10, 16),
  lastSyncedSteps: lastSyncedSteps,
  lastSyncedRecordId: lastSyncedRecordId,
  lastSyncedUpdatedAt:
      lastSyncedUpdatedAt ??
      (lastSyncedRecordId == null ? null : DateTime.utc(2026, 12, 28, 10, 10)),
  pendingSync: pendingSync,
  isManualBaseline: isManualBaseline,
  manualBaselineUpdatedAt: manualBaselineUpdatedAt,
);

void main() {
  late _InMemoryKeyValueStore kvStore;
  late LocalStepCheckpointStore store;

  setUp(() {
    kvStore = _InMemoryKeyValueStore();
    store = LocalStepCheckpointStore(store: kvStore);
  });

  test(
    'saves and loads a checkpoint with full accumulator and sync metadata',
    () async {
      final original = _checkpoint(
        isManualBaseline: true,
        manualBaselineUpdatedAt: DateTime.utc(2026, 12, 28, 9, 30),
      );

      final saveResult = await store.save(original);
      expect(saveResult, isA<StepCheckpointStoreSuccess<void>>());

      final loadResult = await store.load(ownerUserId: _ownerA);
      final loaded =
          (loadResult as StepCheckpointStoreSuccess<DailyStepCheckpoint?>)
              .value;
      expect(loaded, original);

      final accumulatorState = loaded!.toAccumulatorState();
      expect(accumulatorState.calendarDate, DateTime.utc(2026, 12, 28));
      expect(accumulatorState.accumulatedSteps, 1250);
      expect(accumulatorState.sensorKind, StepSensorKind.stepCounter);
      expect(accumulatorState.lastCounterValue, 18400);
      expect(accumulatorState.lastElapsedRealtimeMs, 950000);
      expect(
        accumulatorState.lastEventTimestamp,
        DateTime.utc(2026, 12, 28, 10, 15),
      );
      expect(accumulatorState.isManualBaseline, isTrue);
    },
  );

  test(
    'isolates checkpoints across different authenticated accounts',
    () async {
      final checkpointA = _checkpoint(owner: _ownerA, steps: 2400);
      final checkpointB = _checkpoint(
        owner: _ownerB,
        steps: 6100,
        lastSyncedSteps: 6000,
      );

      await store.save(checkpointA);
      await store.save(checkpointB);

      final loadedA = (await store.load(
        ownerUserId: _ownerA,
      ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
      final loadedB = (await store.load(
        ownerUserId: _ownerB,
      ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;

      expect(loadedA?.ownerUserId, _ownerA);
      expect(loadedA?.accumulatedSteps, 2400);
      expect(loadedB?.ownerUserId, _ownerB);
      expect(loadedB?.accumulatedSteps, 6100);
    },
  );

  test('clearing User A removes only User A and preserves User B and unrelated prefs', () async {
    kvStore.values['fittrack.appearance'] = 'dark';
    await store.save(_checkpoint(owner: _ownerA, steps: 500));
    await store.save(_checkpoint(owner: _ownerB, steps: 900));

    final clearResult = await store.clear(ownerUserId: _ownerA);
    expect(clearResult, isA<StepCheckpointStoreSuccess<void>>());

    final loadedA = (await store.load(
      ownerUserId: _ownerA,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
    final loadedB = (await store.load(
      ownerUserId: _ownerB,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;

    expect(loadedA, isNull);
    expect(loadedB?.accumulatedSteps, 900);
    expect(kvStore.values['fittrack.appearance'], 'dark');
  });

  test('handles missing checkpoint cleanly and validates owner UUID', () async {
    final missing = await store.load(ownerUserId: _ownerA);
    expect(
      (missing as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value,
      isNull,
    );

    final invalidOwner = await store.load(ownerUserId: 'not-a-uuid');
    expect(
      (invalidOwner as StepCheckpointStoreFailure<DailyStepCheckpoint?>).kind,
      StepCheckpointStoreFailureKind.invalidOwner,
    );
  });

  test(
    'handles malformed, outdated, partial, and foreign-owner payloads safely',
    () async {
      final keyA = LocalStepCheckpointStore.storageKeyForOwner(_ownerA);
      final validJson = _checkpoint(owner: _ownerA).toJson();

      final corruptPayloads = <String>[
        '{not-json',
        '[]',
        jsonEncode({...validJson, 'schema_version': 999}),
        jsonEncode({...validJson, 'accumulated_steps': -10}),
        jsonEncode({...validJson, 'sensor_kind': 'unknown_sensor'}),
        jsonEncode({
          ...validJson,
          'last_synced_steps': null,
        }), // partial sync metadata
        jsonEncode({
          ...validJson,
          'last_synced_updated_at': null,
        }), // missing optimistic-concurrency token
        jsonEncode({
          ...validJson,
          'last_synced_record_id': null,
        }), // missing record id with timestamp
        jsonEncode({...validJson, 'owner_user_id': _ownerB}), // foreign owner!
      ];

      for (final payload in corruptPayloads) {
        kvStore.values[keyA] = payload;
        final result = await store.load(ownerUserId: _ownerA);
        expect(
          (result as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value,
          isNull,
          reason: 'Payload should be rejected safely: $payload',
        );
      }
    },
  );

  test('updates an existing checkpoint atomically and rejects cross-owner transforms', () async {
    await store.save(
      _checkpoint(owner: _ownerA, steps: 300, pendingSync: true),
    );

    final updatedResult = await store.update(
      ownerUserId: _ownerA,
      transform: (existing) => existing!.copyWith(
        accumulatedSteps: 450,
        lastCounterValue: 18550,
        pendingSync: false,
        lastSyncedSteps: 450,
      ),
    );
    final updated =
        (updatedResult as StepCheckpointStoreSuccess<DailyStepCheckpoint>)
            .value;
    expect(updated.accumulatedSteps, 450);
    expect(updated.lastCounterValue, 18550);
    expect(updated.pendingSync, isFalse);

    final reloaded = (await store.load(
      ownerUserId: _ownerA,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
    expect(reloaded, updated);

    final foreignTransform = await store.update(
      ownerUserId: _ownerA,
      transform: (_) => _checkpoint(owner: _ownerB, steps: 999),
    );
    expect(
      (foreignTransform as StepCheckpointStoreFailure<DailyStepCheckpoint>)
          .kind,
      StepCheckpointStoreFailureKind.invalidOwner,
    );
  });

  test('failed persistence never falsely reports success', () async {
    kvStore.failWriteReturnFalse = true;
    final falseWrite = await store.save(_checkpoint(owner: _ownerA));
    expect(
      (falseWrite as StepCheckpointStoreFailure<void>).kind,
      StepCheckpointStoreFailureKind.storageUnavailable,
    );

    kvStore.failWriteReturnFalse = false;
    kvStore.throwOnWrite = true;
    final thrownWrite = await store.save(_checkpoint(owner: _ownerA));
    expect(
      (thrownWrite as StepCheckpointStoreFailure<void>).kind,
      StepCheckpointStoreFailureKind.storageUnavailable,
    );

    kvStore.throwOnWrite = false;
    kvStore.failRead = true;
    final thrownRead = await store.load(ownerUserId: _ownerA);
    expect(
      (thrownRead as StepCheckpointStoreFailure<DailyStepCheckpoint?>).kind,
      StepCheckpointStoreFailureKind.storageUnavailable,
    );

    kvStore.failRead = false;
    kvStore.failRemoveReturnFalse = true;
    final failedClear = await store.clear(ownerUserId: _ownerA);
    expect(
      (failedClear as StepCheckpointStoreFailure<void>).kind,
      StepCheckpointStoreFailureKind.storageUnavailable,
    );
  });

  test(
    'SharedPreferences adapter persists, isolates, and clears per-owner keys',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'fittrack.appearance': 'system',
      });

      final prefsStore = LocalStepCheckpointStore(
        store: SharedPreferencesStepCheckpointKeyValueStore(),
      );
      final checkpointA = _checkpoint(owner: _ownerA, steps: 3333);
      final checkpointB = _checkpoint(owner: _ownerB, steps: 7777);

      expect(
        await prefsStore.save(checkpointA),
        isA<StepCheckpointStoreSuccess<void>>(),
      );
      expect(
        await prefsStore.save(checkpointB),
        isA<StepCheckpointStoreSuccess<void>>(),
      );

      final loadedA = (await prefsStore.load(
        ownerUserId: _ownerA,
      ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
      expect(loadedA, checkpointA);

      expect(
        await prefsStore.clear(ownerUserId: _ownerA),
        isA<StepCheckpointStoreSuccess<void>>(),
      );
      final afterClearA = (await prefsStore.load(
        ownerUserId: _ownerA,
      ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
      final afterClearB = (await prefsStore.load(
        ownerUserId: _ownerB,
      ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
      final prefs = await SharedPreferences.getInstance();

      expect(afterClearA, isNull);
      expect(afterClearB, checkpointB);
      expect(prefs.getString('fittrack.appearance'), 'system');
    },
  );
}
