import '../../../core/storage/owner_scoped_json_cache.dart';
import '../domain/exercise.dart';
import 'exercise_catalog.dart';

/// Owner-scoped read-through cache for authenticated users' custom exercises.
///
/// Stores a versioned JSON envelope keyed by canonical lowercase user UUID via
/// [OwnerScopedJsonCache] so previously loaded custom exercises remain
/// available offline without leaking records across accounts or signed-out
/// sessions.
class LocalCustomExerciseCache {
  LocalCustomExerciseCache({
    LocalJsonKeyValueStore? store,
    DateTime Function()? nowUtc,
  }) : _store = store ?? SharedPreferencesJsonKeyValueStore(),
       _nowUtc = nowUtc ?? _defaultNowUtc;

  static const int schemaVersion = 1;
  static const String _keyPrefix = 'fittrack.workouts.custom_exercises.v1.';

  final LocalJsonKeyValueStore _store;
  final DateTime Function() _nowUtc;

  /// Reads and validates cached custom exercises for [ownerUserId].
  /// Returns `null` when absent, malformed, schema-mismatched, tampered, or
  /// belonging to a different owner.
  Future<CachedValue<List<Exercise>>?> readExercises(String ownerUserId) async {
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonicalOwner == null) return null;

    final envelope = await OwnerScopedJsonCache.readEnvelope(
      store: _store,
      key: _key(canonicalOwner),
      ownerUserId: canonicalOwner,
      schemaVersion: schemaVersion,
    );
    if (envelope == null) return null;

    final rawExercises = envelope.payload['exercises'];
    if (rawExercises is! List) return null;

    final exercises = <Exercise>[];
    final seenIds = <String>{};
    for (final rawItem in rawExercises) {
      if (rawItem is! Map) return null;
      final Exercise exercise;
      try {
        exercise = Exercise.fromJson(Map<String, dynamic>.from(rawItem));
      } on Object {
        return null;
      }
      if (!_isValidOwnedCustomExercise(exercise, canonicalOwner)) {
        return null;
      }
      if (!seenIds.add(exercise.id.toLowerCase())) {
        return null;
      }
      exercises.add(exercise);
    }

    return CachedValue(
      value: List.unmodifiable(exercises),
      cachedAt: envelope.cachedAt,
    );
  }

  /// Persists [exercises] for [ownerUserId]. Returns `false` and skips writing
  /// if any entry is not a valid custom exercise owned by [ownerUserId] or if
  /// local storage fails.
  Future<bool> writeExercises(
    String ownerUserId, {
    required List<Exercise> exercises,
    DateTime? cachedAt,
  }) async {
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonicalOwner == null) return false;

    final seenIds = <String>{};
    final encodedExercises = <Map<String, Object?>>[];
    for (final exercise in exercises) {
      if (!_isValidOwnedCustomExercise(exercise, canonicalOwner)) {
        return false;
      }
      if (!seenIds.add(exercise.id.toLowerCase())) {
        return false;
      }
      encodedExercises.add(exercise.toJson());
    }

    return OwnerScopedJsonCache.writeEnvelope(
      store: _store,
      key: _key(canonicalOwner),
      ownerUserId: canonicalOwner,
      schemaVersion: schemaVersion,
      cachedAt: (cachedAt ?? _nowUtc()).toUtc(),
      payload: {'exercises': encodedExercises},
    );
  }

  Future<void> clearExercises(String ownerUserId) async {
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonicalOwner == null) return;
    await OwnerScopedJsonCache.removeKey(
      store: _store,
      key: _key(canonicalOwner),
    );
  }

  static bool _isValidOwnedCustomExercise(
    Exercise exercise,
    String canonicalOwner,
  ) =>
      exercise.source == ExerciseSource.custom &&
      OwnerScopedJsonCache.sameOwner(exercise.ownerUserId, canonicalOwner) &&
      ExerciseCatalog.categories.any(
        (category) => category.id == exercise.categoryId,
      );

  static String _key(String canonicalOwner) => '$_keyPrefix$canonicalOwner';

  static DateTime _defaultNowUtc() => DateTime.now().toUtc();
}
