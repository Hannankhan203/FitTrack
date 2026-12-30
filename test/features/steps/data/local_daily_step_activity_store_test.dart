import 'dart:convert';

import 'package:fittrack/features/steps/data/local_daily_step_activity_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_activity.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

class _InMemoryActivityKv implements StepActivityKeyValueStore {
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

DailyStepActivity _sampleActivity({
  required String owner,
  required DateTime date,
  int hour = 9,
  int steps = 250,
  int durationMs = 150000,
}) {
  final hourly = List<int>.filled(24, 0)..[hour] = steps;
  return DailyStepActivity(
    ownerUserId: owner,
    calendarDate: date,
    hourlySteps: hourly,
    estimatedActiveDurationMs: durationMs,
    source: DailyStepActivitySource.sensorCounter,
    completeness: DailyStepActivityCompleteness.complete,
    lastEventTimestamp: DateTime.utc(date.year, date.month, date.day, hour, 30),
    lastElapsedRealtimeMs: 45000,
    lastSensorKind: StepSensorKind.stepCounter,
    boutOpen: false,
    updatedAt: DateTime.utc(date.year, date.month, date.day, hour, 30),
  );
}

void main() {
  test('persists and reloads owner activity across store instances', () async {
    final kv = _InMemoryActivityKv();
    final date = DateTime(2026, 12, 28);
    final activity = _sampleActivity(owner: _ownerA, date: date, steps: 420);

    final store1 = LocalDailyStepActivityStore(store: kv);
    final saved = await store1.save(activity);
    expect(saved, isA<StepActivityStoreSuccess<void>>());

    final store2 = LocalDailyStepActivityStore(store: kv);
    final loaded = await store2.loadForDate(
      ownerUserId: _ownerA,
      calendarDate: date,
    );
    expect(loaded, isA<StepActivityStoreSuccess<DailyStepActivity?>>());
    expect(
      (loaded as StepActivityStoreSuccess<DailyStepActivity?>).value,
      equals(activity),
    );
  });

  test(
    'strictly isolates activity between accounts and clearOwner is scoped',
    () async {
      final kv = _InMemoryActivityKv();
      final store = LocalDailyStepActivityStore(store: kv);
      final date = DateTime(2026, 12, 28);

      final activityA = _sampleActivity(owner: _ownerA, date: date, steps: 300);
      final activityB = _sampleActivity(owner: _ownerB, date: date, steps: 900);
      await store.save(activityA);
      await store.save(activityB);

      final loadedA = await store.loadForDate(
        ownerUserId: _ownerA,
        calendarDate: date,
      );
      final loadedB = await store.loadForDate(
        ownerUserId: _ownerB,
        calendarDate: date,
      );
      expect(
        (loadedA as StepActivityStoreSuccess<DailyStepActivity?>)
            .value
            ?.totalTrackedSteps,
        300,
      );
      expect(
        (loadedB as StepActivityStoreSuccess<DailyStepActivity?>)
            .value
            ?.totalTrackedSteps,
        900,
      );

      await store.clearOwner(ownerUserId: _ownerA);
      final afterClearA = await store.loadForDate(
        ownerUserId: _ownerA,
        calendarDate: date,
      );
      final afterClearB = await store.loadForDate(
        ownerUserId: _ownerB,
        calendarDate: date,
      );
      expect(
        (afterClearA as StepActivityStoreSuccess<DailyStepActivity?>).value,
        isNull,
      );
      expect(
        (afterClearB as StepActivityStoreSuccess<DailyStepActivity?>)
            .value
            ?.totalTrackedSteps,
        900,
      );
    },
  );

  test(
    'fails closed on corrupt JSON, wrong schema version, and owner mismatch',
    () async {
      final kv = _InMemoryActivityKv();
      final store = LocalDailyStepActivityStore(store: kv);
      final keyA = LocalDailyStepActivityStore.storageKeyForOwner(_ownerA);
      final date = DateTime(2026, 12, 28);

      kv.values[keyA] = '{not valid json';
      final corruptJson = await store.loadForDate(
        ownerUserId: _ownerA,
        calendarDate: date,
      );
      expect(
        (corruptJson as StepActivityStoreFailure<DailyStepActivity?>).kind,
        StepActivityStoreFailureKind.corruptStorage,
      );

      kv.values[keyA] = jsonEncode({
        'schema_version': 99,
        'owner_user_id': _ownerA,
        'days': {},
      });
      final badVersion = await store.loadForDate(
        ownerUserId: _ownerA,
        calendarDate: date,
      );
      expect(
        (badVersion as StepActivityStoreFailure<DailyStepActivity?>).kind,
        StepActivityStoreFailureKind.corruptStorage,
      );

      kv.values[keyA] = jsonEncode({
        'schema_version': 1,
        'owner_user_id': _ownerB, // Foreign owner inside owner A's key
        'days': {},
      });
      final wrongOwner = await store.loadForDate(
        ownerUserId: _ownerA,
        calendarDate: date,
      );
      expect(
        (wrongOwner as StepActivityStoreFailure<DailyStepActivity?>).kind,
        StepActivityStoreFailureKind.corruptStorage,
      );
    },
  );

  test('enforces maxStoredDays by retaining newest calendar dates', () async {
    final kv = _InMemoryActivityKv();
    final store = LocalDailyStepActivityStore(store: kv, maxStoredDays: 3);

    for (var day = 1; day <= 5; day++) {
      await store.save(
        _sampleActivity(
          owner: _ownerA,
          date: DateTime(2026, 12, day),
          steps: day * 100,
        ),
      );
    }

    final all = await store.loadAllForOwner(ownerUserId: _ownerA);
    final map =
        (all as StepActivityStoreSuccess<Map<DateTime, DailyStepActivity>>)
            .value;
    expect(map.length, 3);
    expect(map.keys.toList()..sort(), [
      DateTime.utc(2026, 12, 3),
      DateTime.utc(2026, 12, 4),
      DateTime.utc(2026, 12, 5),
    ]);
  });
}
