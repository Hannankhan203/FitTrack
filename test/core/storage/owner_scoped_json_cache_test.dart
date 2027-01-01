import 'package:fittrack/core/storage/owner_scoped_json_cache.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemKv implements LocalJsonKeyValueStore {
  final Map<String, String> values = <String, String>{};
  bool throwOnRead = false;
  bool throwOnWrite = false;
  bool throwOnRemove = false;

  @override
  Future<String?> readString(String key) async {
    if (throwOnRead) throw StateError('read failure');
    return values[key];
  }

  @override
  Future<bool> writeString(String key, String value) async {
    if (throwOnWrite) throw StateError('write failure');
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (throwOnRemove) throw StateError('remove failure');
    values.remove(key);
    return true;
  }
}

void main() {
  const ownerA = '123e4567-e89b-42d3-a456-426614174000';
  const ownerAUpper = '123E4567-E89B-42D3-A456-426614174000';
  const ownerB = '123e4567-e89b-42d3-a456-426614174001';

  group('OwnerScopedJsonCache', () {
    test('normalizes valid UUIDs and fails closed on invalid IDs', () {
      expect(OwnerScopedJsonCache.canonicalOwnerId(ownerAUpper), ownerA);
      expect(OwnerScopedJsonCache.canonicalOwnerId('  $ownerA  '), ownerA);
      expect(OwnerScopedJsonCache.canonicalOwnerId('not-a-uuid'), isNull);
      expect(OwnerScopedJsonCache.canonicalOwnerId(null), isNull);
    });

    test(
      'parses valid YYYY-MM-DD dates and rejects invalid calendar dates',
      () {
        expect(
          OwnerScopedJsonCache.parseCalendarDate('2026-02-28'),
          DateTime.utc(2026, 2, 28),
        );
        expect(OwnerScopedJsonCache.parseCalendarDate('2026-02-29'), isNull);
        expect(OwnerScopedJsonCache.parseCalendarDate('2026-13-01'), isNull);
        expect(
          OwnerScopedJsonCache.parseCalendarDate('2026-04-06T12:00Z'),
          isNull,
        );
        expect(
          OwnerScopedJsonCache.formatCalendarDate(DateTime(2026, 4, 6, 23, 55)),
          '2026-04-06',
        );
      },
    );

    test(
      'writes and reads envelope with canonical owner and UTC timestamp',
      () async {
        final store = _MemKv();
        final ts = DateTime(2026, 4, 6, 10, 30);

        final written = await OwnerScopedJsonCache.writeEnvelope(
          store: store,
          key: 'cache.key.1',
          ownerUserId: ownerAUpper,
          schemaVersion: 1,
          cachedAt: ts,
          payload: {'count': 42},
        );
        expect(written, isTrue);

        final restored = await OwnerScopedJsonCache.readEnvelope(
          store: store,
          key: 'cache.key.1',
          ownerUserId: ownerA,
          schemaVersion: 1,
        );
        expect(restored, isNotNull);
        expect(restored!.payload['count'], 42);
        expect(restored.cachedAt, ts.toUtc());
      },
    );

    test(
      'rejects foreign owner, wrong schema version, and malformed JSON',
      () async {
        final store = _MemKv();
        await OwnerScopedJsonCache.writeEnvelope(
          store: store,
          key: 'cache.key.1',
          ownerUserId: ownerA,
          schemaVersion: 1,
          cachedAt: DateTime.utc(2026, 4, 6, 9, 0),
          payload: {'count': 7},
        );

        expect(
          await OwnerScopedJsonCache.readEnvelope(
            store: store,
            key: 'cache.key.1',
            ownerUserId: ownerB,
            schemaVersion: 1,
          ),
          isNull,
        );
        expect(
          await OwnerScopedJsonCache.readEnvelope(
            store: store,
            key: 'cache.key.1',
            ownerUserId: ownerA,
            schemaVersion: 2,
          ),
          isNull,
        );

        store.values['cache.key.bad'] = '{not-valid-json';
        expect(
          await OwnerScopedJsonCache.readEnvelope(
            store: store,
            key: 'cache.key.bad',
            ownerUserId: ownerA,
            schemaVersion: 1,
          ),
          isNull,
        );
      },
    );

    test(
      'fails safely without throwing when underlying store errors',
      () async {
        final store = _MemKv()
          ..throwOnRead = true
          ..throwOnWrite = true
          ..throwOnRemove = true;

        expect(
          await OwnerScopedJsonCache.writeEnvelope(
            store: store,
            key: 'k',
            ownerUserId: ownerA,
            schemaVersion: 1,
            cachedAt: DateTime.utc(2026, 4, 6),
            payload: {'a': 1},
          ),
          isFalse,
        );
        expect(
          await OwnerScopedJsonCache.readEnvelope(
            store: store,
            key: 'k',
            ownerUserId: ownerA,
            schemaVersion: 1,
          ),
          isNull,
        );
        await OwnerScopedJsonCache.removeKey(store: store, key: 'k');
      },
    );
  });
}
