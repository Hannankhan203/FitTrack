import '../../../core/storage/owner_scoped_json_cache.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../domain/daily_nutrition_summary.dart';
import '../domain/nutrition_goals.dart';

/// Owner-scoped read-through cache for Nutrition:
/// - Date-scoped [DailyNutritionSummary] keyed by canonical `(owner, YYYY-MM-DD)`
///   so viewing yesterday never overwrites or impersonates today's cache.
/// - Account-level [NutritionGoals?] preserving authoritative `null` ("No daily
///   goal set") distinctly from a cache miss via `has_goals`.
class LocalNutritionCache {
  LocalNutritionCache({LocalJsonKeyValueStore? store, DateTime Function()? clock})
    : _store = store ?? SharedPreferencesJsonKeyValueStore(),
      _clock = clock ?? DateTime.now;

  static const int schemaVersion = 1;
  static const String summaryKeyPrefix = 'fittrack.nutrition.summary.v1.';
  static const String goalsKeyPrefix = 'fittrack.nutrition.goals.v1.';

  final LocalJsonKeyValueStore _store;
  final DateTime Function() _clock;

  static String? summaryStorageKeyForOwnerAndDate(
    String ownerUserId,
    DateTime date,
  ) {
    final canonical = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonical == null) return null;
    final day = stepsCalendarDate(date);
    return '$summaryKeyPrefix$canonical.${OwnerScopedJsonCache.formatCalendarDate(day)}';
  }

  static String? goalsStorageKeyForOwner(String ownerUserId) {
    final canonical = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonical == null) return null;
    return '$goalsKeyPrefix$canonical';
  }

  Future<CachedValue<DailyNutritionSummary>?> readDailySummary(
    String ownerUserId, {
    required DateTime date,
  }) async {
    final key = summaryStorageKeyForOwnerAndDate(ownerUserId, date);
    if (key == null) return null;

    final expectedDay = stepsCalendarDate(date);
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
    if (storedDay == null || storedDay != expectedDay) return null;

    final rawSummary = payload['summary'];
    if (rawSummary is! Map) return null;

    try {
      final summary = DailyNutritionSummary.fromJson(
        Map<String, dynamic>.from(rawSummary),
      );
      if (summary.date != expectedDay) return null;
      return CachedValue<DailyNutritionSummary>(
        value: summary,
        cachedAt: envelope.cachedAt,
      );
    } on Object {
      return null;
    }
  }

  Future<bool> writeDailySummary(
    String ownerUserId, {
    required DailyNutritionSummary summary,
    DateTime? cachedAt,
  }) async {
    final day = stepsCalendarDate(summary.date);
    final key = summaryStorageKeyForOwnerAndDate(ownerUserId, day);
    if (key == null) return false;

    return OwnerScopedJsonCache.writeEnvelope(
      store: _store,
      key: key,
      ownerUserId: ownerUserId,
      schemaVersion: schemaVersion,
      cachedAt: (cachedAt ?? _clock()).toUtc(),
      payload: {
        'calendar_date': OwnerScopedJsonCache.formatCalendarDate(day),
        'summary': summary.toJson(),
      },
    );
  }

  Future<void> clearDailySummary(String ownerUserId, DateTime date) async {
    final key = summaryStorageKeyForOwnerAndDate(ownerUserId, date);
    if (key == null) return;
    await OwnerScopedJsonCache.removeKey(store: _store, key: key);
  }

  Future<CachedValue<NutritionGoals?>?> readGoals(String ownerUserId) async {
    final key = goalsStorageKeyForOwner(ownerUserId);
    if (key == null) return null;

    final envelope = await OwnerScopedJsonCache.readEnvelope(
      store: _store,
      key: key,
      ownerUserId: ownerUserId,
      schemaVersion: schemaVersion,
    );
    if (envelope == null) return null;

    final payload = envelope.payload;
    final hasGoals = payload['has_goals'];
    if (hasGoals is! bool) return null;

    final rawGoals = payload['goals'];
    if (!hasGoals) {
      if (rawGoals != null) return null;
      return CachedValue<NutritionGoals?>(
        value: null,
        cachedAt: envelope.cachedAt,
      );
    }

    if (rawGoals is! Map) return null;
    try {
      final goals = NutritionGoals.fromJson(
        Map<String, dynamic>.from(rawGoals),
      );
      if (!OwnerScopedJsonCache.sameOwner(goals.userId, ownerUserId)) {
        return null;
      }
      return CachedValue<NutritionGoals?>(
        value: goals,
        cachedAt: envelope.cachedAt,
      );
    } on Object {
      return null;
    }
  }

  Future<bool> writeGoals(
    String ownerUserId, {
    required NutritionGoals? goals,
    DateTime? cachedAt,
  }) async {
    final key = goalsStorageKeyForOwner(ownerUserId);
    if (key == null) return false;
    if (goals != null &&
        !OwnerScopedJsonCache.sameOwner(goals.userId, ownerUserId)) {
      return false;
    }

    return OwnerScopedJsonCache.writeEnvelope(
      store: _store,
      key: key,
      ownerUserId: ownerUserId,
      schemaVersion: schemaVersion,
      cachedAt: (cachedAt ?? _clock()).toUtc(),
      payload: {
        'has_goals': goals != null,
        'goals': goals?.toJson(),
      },
    );
  }

  Future<void> clearGoals(String ownerUserId) async {
    final key = goalsStorageKeyForOwner(ownerUserId);
    if (key == null) return;
    await OwnerScopedJsonCache.removeKey(store: _store, key: key);
  }
}
