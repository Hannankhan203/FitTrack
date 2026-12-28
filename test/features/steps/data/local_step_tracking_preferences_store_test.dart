import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/domain/step_tracking_preferences_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerB = '123e4567-e89b-42d3-a456-426614174002';

class _InMemoryPreferenceStore implements StepTrackingPreferenceKeyValueStore {
  final Map<String, Object> values = <String, Object>{};
  bool failRead = false;
  bool failWriteReturnFalse = false;
  bool throwOnWrite = false;
  bool failRemoveReturnFalse = false;
  bool throwOnRemove = false;

  @override
  Future<Object?> read(String key) async {
    if (failRead) throw StateError('read failure');
    return values[key];
  }

  @override
  Future<bool> writeBool(String key, bool value) async {
    if (throwOnWrite) throw StateError('write failure');
    if (failWriteReturnFalse) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (throwOnRemove) throw StateError('remove failure');
    if (failRemoveReturnFalse) return false;
    values.remove(key);
    return true;
  }
}

void main() {
  late _InMemoryPreferenceStore backing;
  late LocalStepTrackingPreferencesStore store;

  setUp(() {
    backing = _InMemoryPreferenceStore();
    store = LocalStepTrackingPreferencesStore(store: backing);
  });

  test('defaults unset account preference to disabled (false)', () async {
    final result = await store.loadEnabled(ownerUserId: _ownerA);
    expect(result, isA<StepTrackingPreferenceSuccess<bool>>());
    expect((result as StepTrackingPreferenceSuccess<bool>).value, isFalse);
  });

  test('persists explicit opt-in per owner and isolates accounts', () async {
    final saveA = await store.setEnabled(ownerUserId: _ownerA, enabled: true);
    expect(saveA, isA<StepTrackingPreferenceSuccess<void>>());

    final loadA = await store.loadEnabled(ownerUserId: _ownerA);
    expect((loadA as StepTrackingPreferenceSuccess<bool>).value, isTrue);

    final loadB = await store.loadEnabled(ownerUserId: _ownerB);
    expect((loadB as StepTrackingPreferenceSuccess<bool>).value, isFalse);

    final upperA = await store.loadEnabled(ownerUserId: _ownerA.toUpperCase());
    expect((upperA as StepTrackingPreferenceSuccess<bool>).value, isTrue);

    final disableA = await store.setEnabled(
      ownerUserId: _ownerA,
      enabled: false,
    );
    expect(disableA, isA<StepTrackingPreferenceSuccess<void>>());
    final reloadA = await store.loadEnabled(ownerUserId: _ownerA);
    expect((reloadA as StepTrackingPreferenceSuccess<bool>).value, isFalse);
  });

  test('clear removes only the target owner key', () async {
    await store.setEnabled(ownerUserId: _ownerA, enabled: true);
    await store.setEnabled(ownerUserId: _ownerB, enabled: true);

    final cleared = await store.clear(ownerUserId: _ownerA);
    expect(cleared, isA<StepTrackingPreferenceSuccess<void>>());

    final loadA = await store.loadEnabled(ownerUserId: _ownerA);
    final loadB = await store.loadEnabled(ownerUserId: _ownerB);
    expect((loadA as StepTrackingPreferenceSuccess<bool>).value, isFalse);
    expect((loadB as StepTrackingPreferenceSuccess<bool>).value, isTrue);
  });

  test('treats non-boolean corrupt stored value as disabled', () async {
    backing.values[LocalStepTrackingPreferencesStore.storageKeyForOwner(
          _ownerA,
        )] =
        'true';
    final result = await store.loadEnabled(ownerUserId: _ownerA);
    expect(result, isA<StepTrackingPreferenceSuccess<bool>>());
    expect((result as StepTrackingPreferenceSuccess<bool>).value, isFalse);
  });

  test('rejects invalid owner UUIDs without touching storage', () async {
    final load = await store.loadEnabled(ownerUserId: 'not-a-uuid');
    final save = await store.setEnabled(
      ownerUserId: 'not-a-uuid',
      enabled: true,
    );
    final clear = await store.clear(ownerUserId: 'not-a-uuid');

    expect(
      (load as StepTrackingPreferenceFailure<bool>).kind,
      StepTrackingPreferenceFailureKind.invalidOwner,
    );
    expect(
      (save as StepTrackingPreferenceFailure<void>).kind,
      StepTrackingPreferenceFailureKind.invalidOwner,
    );
    expect(
      (clear as StepTrackingPreferenceFailure<void>).kind,
      StepTrackingPreferenceFailureKind.invalidOwner,
    );
    expect(backing.values, isEmpty);
  });

  test(
    'reports storageUnavailable honestly on read, write, and remove failures',
    () async {
      backing.failRead = true;
      final load = await store.loadEnabled(ownerUserId: _ownerA);
      expect(
        (load as StepTrackingPreferenceFailure<bool>).kind,
        StepTrackingPreferenceFailureKind.storageUnavailable,
      );

      backing.failWriteReturnFalse = true;
      final writeFalse = await store.setEnabled(
        ownerUserId: _ownerA,
        enabled: true,
      );
      expect(
        (writeFalse as StepTrackingPreferenceFailure<void>).kind,
        StepTrackingPreferenceFailureKind.storageUnavailable,
      );

      backing.failWriteReturnFalse = false;
      backing.throwOnWrite = true;
      final writeThrow = await store.setEnabled(
        ownerUserId: _ownerA,
        enabled: true,
      );
      expect(
        (writeThrow as StepTrackingPreferenceFailure<void>).kind,
        StepTrackingPreferenceFailureKind.storageUnavailable,
      );

      backing.failRemoveReturnFalse = true;
      final removeFalse = await store.clear(ownerUserId: _ownerA);
      expect(
        (removeFalse as StepTrackingPreferenceFailure<void>).kind,
        StepTrackingPreferenceFailureKind.storageUnavailable,
      );

      backing.failRemoveReturnFalse = false;
      backing.throwOnRemove = true;
      final removeThrow = await store.clear(ownerUserId: _ownerA);
      expect(
        (removeThrow as StepTrackingPreferenceFailure<void>).kind,
        StepTrackingPreferenceFailureKind.storageUnavailable,
      );
    },
  );

  test('SharedPreferences adapter preserves unrelated keys when clearing one owner', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'unrelated_pref': 'keep_me',
    });
    final adapter = SharedPreferencesStepTrackingPreferenceKeyValueStore();
    final prefsBacked = LocalStepTrackingPreferencesStore(store: adapter);

    await prefsBacked.setEnabled(ownerUserId: _ownerA, enabled: true);
    await prefsBacked.setEnabled(ownerUserId: _ownerB, enabled: true);
    await prefsBacked.clear(ownerUserId: _ownerA);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('unrelated_pref'), 'keep_me');
    expect(
      (await prefsBacked.loadEnabled(
        ownerUserId: _ownerA,
      ) as StepTrackingPreferenceSuccess<bool>).value,
      isFalse,
    );
    expect(
      (await prefsBacked.loadEnabled(
        ownerUserId: _ownerB,
      ) as StepTrackingPreferenceSuccess<bool>).value,
      isTrue,
    );
  });
}
