import '../../../core/storage/owner_scoped_json_cache.dart';
import '../domain/weight_record.dart';

/// Owner-scoped read-through cache storing the latest authoritative remote
/// [WeightRecord] (or explicit `null` when the account has zero measurements).
///
/// Latest weight is not restricted to today's calendar date because a user's
/// most recent measurement may have been logged on an earlier day. Authoritative
/// `null` ("No weight recorded") is persisted with `has_record: false` so it
/// remains strictly distinct from a cache miss.
class LocalLatestWeightCache {
  LocalLatestWeightCache({LocalJsonKeyValueStore? store, DateTime Function()? clock})
    : _store = store ?? SharedPreferencesJsonKeyValueStore(),
      _clock = clock ?? DateTime.now;

  static const int schemaVersion = 1;
  static const String keyPrefix = 'fittrack.weight.latest.v1.';

  final LocalJsonKeyValueStore _store;
  final DateTime Function() _clock;

  static String? storageKeyForOwner(String ownerUserId) {
    final canonical = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonical == null) return null;
    return '$keyPrefix$canonical';
  }

  Future<CachedValue<WeightRecord?>?> read(String ownerUserId) async {
    final key = storageKeyForOwner(ownerUserId);
    if (key == null) return null;

    final envelope = await OwnerScopedJsonCache.readEnvelope(
      store: _store,
      key: key,
      ownerUserId: ownerUserId,
      schemaVersion: schemaVersion,
    );
    if (envelope == null) return null;

    final payload = envelope.payload;
    final hasRecord = payload['has_record'];
    if (hasRecord is! bool) return null;

    final rawRecord = payload['record'];
    if (!hasRecord) {
      if (rawRecord != null) return null;
      return CachedValue<WeightRecord?>(
        value: null,
        cachedAt: envelope.cachedAt,
      );
    }

    if (rawRecord is! Map) return null;
    try {
      final record = WeightRecord.fromJson(
        Map<String, dynamic>.from(rawRecord),
      );
      if (!OwnerScopedJsonCache.sameOwner(record.ownerUserId, ownerUserId)) {
        return null;
      }
      return CachedValue<WeightRecord?>(
        value: record,
        cachedAt: envelope.cachedAt,
      );
    } on Object {
      return null;
    }
  }

  Future<bool> write(
    String ownerUserId, {
    required WeightRecord? latest,
    DateTime? cachedAt,
  }) async {
    final key = storageKeyForOwner(ownerUserId);
    if (key == null) return false;
    if (latest != null &&
        !OwnerScopedJsonCache.sameOwner(latest.ownerUserId, ownerUserId)) {
      return false;
    }

    return OwnerScopedJsonCache.writeEnvelope(
      store: _store,
      key: key,
      ownerUserId: ownerUserId,
      schemaVersion: schemaVersion,
      cachedAt: (cachedAt ?? _clock()).toUtc(),
      payload: {
        'has_record': latest != null,
        'record': latest?.toJson(),
      },
    );
  }

  Future<void> clear(String ownerUserId) async {
    final key = storageKeyForOwner(ownerUserId);
    if (key == null) return;
    await OwnerScopedJsonCache.removeKey(store: _store, key: key);
  }
}
