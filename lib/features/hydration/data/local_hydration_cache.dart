import '../../../core/storage/owner_scoped_json_cache.dart';
import '../domain/hydration_entry.dart';
import '../domain/hydration_goal.dart';
import '../domain/hydration_values.dart';

/// Owner-scoped read-through cache for Hydration:
/// - Today's [HydrationEntry] list (strictly date-scoped to exact [todayDate])
/// - Account-level [HydrationGoal?] (non-date-scoped, distinguishing
///   authoritative `null` "Not set" from a cache miss via `has_goal`).
class LocalHydrationCache {
  LocalHydrationCache({LocalJsonKeyValueStore? store, DateTime Function()? clock})
    : _store = store ?? SharedPreferencesJsonKeyValueStore(),
      _clock = clock ?? DateTime.now;

  static const int schemaVersion = 1;
  static const String entriesKeyPrefix = 'fittrack.hydration.today_entries.v1.';
  static const String goalKeyPrefix = 'fittrack.hydration.goal.v1.';

  final LocalJsonKeyValueStore _store;
  final DateTime Function() _clock;

  static String? entriesStorageKeyForOwner(String ownerUserId) {
    final canonical = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonical == null) return null;
    return '$entriesKeyPrefix$canonical';
  }

  static String? goalStorageKeyForOwner(String ownerUserId) {
    final canonical = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonical == null) return null;
    return '$goalKeyPrefix$canonical';
  }

  Future<CachedValue<List<HydrationEntry>>?> readTodayEntries(
    String ownerUserId, {
    required DateTime todayDate,
  }) async {
    final key = entriesStorageKeyForOwner(ownerUserId);
    if (key == null) return null;

    final expectedDay = hydrationCalendarDate(todayDate);
    final envelope = await OwnerScopedJsonCache.readEnvelope(
      store: _store,
      key: key,
      ownerUserId: ownerUserId,
      schemaVersion: schemaVersion,
    );
    if (envelope == null) return null;

    final payload = envelope.payload;
    final storedDay = OwnerScopedJsonCache.parseCalendarDate(
      payload['calendar_date'],
    );
    if (storedDay == null || storedDay != expectedDay) {
      return null;
    }

    final rawEntries = payload['entries'];
    if (rawEntries is! List) return null;

    final decodedEntries = <HydrationEntry>[];
    for (final raw in rawEntries) {
      if (raw is! Map) return null;
      try {
        final entry = HydrationEntry.fromJson(Map<String, dynamic>.from(raw));
        if (!OwnerScopedJsonCache.sameOwner(entry.userId, ownerUserId) ||
            entry.consumedDate != expectedDay) {
          return null;
        }
        decodedEntries.add(entry);
      } on Object {
        return null;
      }
    }

    return CachedValue<List<HydrationEntry>>(
      value: List.unmodifiable(decodedEntries),
      cachedAt: envelope.cachedAt,
    );
  }

  Future<bool> writeTodayEntries(
    String ownerUserId, {
    required DateTime todayDate,
    required List<HydrationEntry> entries,
    DateTime? cachedAt,
  }) async {
    final key = entriesStorageKeyForOwner(ownerUserId);
    if (key == null) return false;
    final expectedDay = hydrationCalendarDate(todayDate);

    for (final entry in entries) {
      if (!OwnerScopedJsonCache.sameOwner(entry.userId, ownerUserId) ||
          entry.consumedDate != expectedDay) {
        return false;
      }
    }

    return OwnerScopedJsonCache.writeEnvelope(
      store: _store,
      key: key,
      ownerUserId: ownerUserId,
      schemaVersion: schemaVersion,
      cachedAt: (cachedAt ?? _clock()).toUtc(),
      payload: {
        'calendar_date': OwnerScopedJsonCache.formatCalendarDate(expectedDay),
        'entries': [for (final entry in entries) entry.toJson()],
      },
    );
  }

  Future<void> clearTodayEntries(String ownerUserId) async {
    final key = entriesStorageKeyForOwner(ownerUserId);
    if (key == null) return;
    await OwnerScopedJsonCache.removeKey(store: _store, key: key);
  }

  Future<CachedValue<HydrationGoal?>?> readGoal(String ownerUserId) async {
    final key = goalStorageKeyForOwner(ownerUserId);
    if (key == null) return null;

    final envelope = await OwnerScopedJsonCache.readEnvelope(
      store: _store,
      key: key,
      ownerUserId: ownerUserId,
      schemaVersion: schemaVersion,
    );
    if (envelope == null) return null;

    final payload = envelope.payload;
    final hasGoal = payload['has_goal'];
    if (hasGoal is! bool) return null;

    final rawGoal = payload['goal'];
    if (!hasGoal) {
      if (rawGoal != null) return null;
      return CachedValue<HydrationGoal?>(
        value: null,
        cachedAt: envelope.cachedAt,
      );
    }

    if (rawGoal is! Map) return null;
    try {
      final goal = HydrationGoal.fromJson(Map<String, dynamic>.from(rawGoal));
      if (!OwnerScopedJsonCache.sameOwner(goal.userId, ownerUserId)) {
        return null;
      }
      return CachedValue<HydrationGoal?>(
        value: goal,
        cachedAt: envelope.cachedAt,
      );
    } on Object {
      return null;
    }
  }

  Future<bool> writeGoal(
    String ownerUserId, {
    required HydrationGoal? goal,
    DateTime? cachedAt,
  }) async {
    final key = goalStorageKeyForOwner(ownerUserId);
    if (key == null) return false;
    if (goal != null &&
        !OwnerScopedJsonCache.sameOwner(goal.userId, ownerUserId)) {
      return false;
    }

    return OwnerScopedJsonCache.writeEnvelope(
      store: _store,
      key: key,
      ownerUserId: ownerUserId,
      schemaVersion: schemaVersion,
      cachedAt: (cachedAt ?? _clock()).toUtc(),
      payload: {
        'has_goal': goal != null,
        'goal': goal?.toJson(),
      },
    );
  }

  Future<void> clearGoal(String ownerUserId) async {
    final key = goalStorageKeyForOwner(ownerUserId);
    if (key == null) return;
    await OwnerScopedJsonCache.removeKey(store: _store, key: key);
  }
}
