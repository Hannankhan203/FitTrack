import '../../../core/storage/owner_scoped_json_cache.dart';
import '../../cardio/domain/cardio_analytics.dart';
import '../../hydration/domain/hydration_goal.dart';
import '../../nutrition/domain/daily_nutrition_summary.dart';
import '../../nutrition/domain/nutrition_goals.dart';
import '../../profile/domain/fitness_targets.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../../weight/domain/weight_goal.dart';
import '../../weight/domain/weight_record.dart';
import '../domain/home_dashboard.dart';

/// Result returned when resolving non-Steps sections of [HomeDashboardDailySummary]
/// against cached data for an owner and calendar date.
final class HomeDailySummaryCacheRestoreResult {
  const HomeDailySummaryCacheRestoreResult({
    required this.summary,
    required this.usedCache,
    required this.oldestCachedAt,
  });

  final HomeDashboardDailySummary summary;
  final bool usedCache;
  final DateTime? oldestCachedAt;
}

/// Owner-scoped, date-scoped read-through cache for Home's non-Steps dashboard
/// sections (`workouts`, `nutrition`, `hydration`, `weight`, `fitnessTargets`).
///
/// Steps (`HomeDashboardStepsSummary`) is intentionally excluded so P1's
/// `LocalStepCheckpointStore` + `LocalStepSyncQueueStore` fallback remains the
/// single local source of truth for step totals and goals.
class LocalHomeDailySummaryCache {
  LocalHomeDailySummaryCache({
    LocalJsonKeyValueStore? store,
    DateTime Function()? clock,
  }) : _store = store ?? SharedPreferencesJsonKeyValueStore(),
       _clock = clock ?? DateTime.now;

  static const int schemaVersion = 1;
  static const String keyPrefix = 'fittrack.home.daily_summary.v1.';

  final LocalJsonKeyValueStore _store;
  final DateTime Function() _clock;

  static String? storageKeyForOwner(String ownerUserId) {
    final canonical = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonical == null) return null;
    return '$keyPrefix$canonical';
  }

  static bool isTransientReason(HomeDashboardUnavailableReason reason) =>
      reason == HomeDashboardUnavailableReason.unavailable ||
      reason == HomeDashboardUnavailableReason.unexpected;

  static bool hasTransientNonStepsFailure(HomeDashboardDailySummary summary) {
    bool isTransientSection<T>(HomeDashboardSection<T> section) =>
        section is HomeDashboardUnavailable<T> &&
        isTransientReason(section.reason);

    if (isTransientSection(summary.workouts) ||
        isTransientSection(summary.nutrition) ||
        isTransientSection(summary.hydration) ||
        isTransientSection(summary.weight) ||
        isTransientSection(summary.fitnessTargets)) {
      return true;
    }
    if (summary.workouts
        case HomeDashboardAvailable<HomeDashboardWorkoutSummary>(
          :final value,
        )) {
      if (isTransientSection(value.completedStrengthSessions) ||
          isTransientSection(value.completedStrengthExercises) ||
          isTransientSection(value.completedStrengthDurationSeconds) ||
          isTransientSection(value.estimatedStrengthDurationSeconds) ||
          isTransientSection(value.recentStrengthWorkoutName) ||
          isTransientSection(value.cardio)) {
        return true;
      }
    }
    if (summary.nutrition
        case HomeDashboardAvailable<HomeDashboardNutritionSummary>(
          :final value,
        )) {
      if (isTransientSection(value.goals)) return true;
    }
    if (summary.hydration
        case HomeDashboardAvailable<HomeDashboardHydrationSummary>(
          :final value,
        )) {
      if (isTransientSection(value.goal)) return true;
    }
    if (summary.weight case HomeDashboardAvailable<HomeDashboardWeightSummary>(
      :final value,
    )) {
      if (isTransientSection(value.goal)) return true;
    }
    return false;
  }

  /// Persists all authoritative non-Steps sections present in [summary].
  ///
  /// For the same `(ownerUserId, date)`, any existing cached section (or workout
  /// sub-section) is preserved rather than overwritten if its counterpart in
  /// [summary] is unavailable due to a transient failure. When switching dates,
  /// older dates are replaced so only the current date's daily summary remains
  /// cached under the owner's key.
  Future<void> writeAvailableSections(
    String ownerUserId, {
    required HomeDashboardDailySummary summary,
    DateTime? cachedAt,
  }) async {
    final key = storageKeyForOwner(ownerUserId);
    if (key == null) return;

    final day = stepsCalendarDate(summary.date);
    final timestamp = (cachedAt ?? _clock()).toUtc();
    final existing = await _readValidPayload(ownerUserId, expectedDate: day);
    final nextPayload = <String, Object?>{
      'calendar_date': OwnerScopedJsonCache.formatCalendarDate(day),
    };

    final workoutsJson = _encodeWorkoutsSection(
      summary.workouts,
      existingSection: existing?['workouts'],
      timestamp: timestamp,
    );
    if (workoutsJson != null) {
      nextPayload['workouts'] = workoutsJson;
    }

    final nutritionJson = _encodeNutritionSection(
      summary.nutrition,
      expectedDate: day,
      ownerUserId: ownerUserId,
      existingSection: existing?['nutrition'],
      timestamp: timestamp,
    );
    if (nutritionJson != null) {
      nextPayload['nutrition'] = nutritionJson;
    }

    final hydrationJson = _encodeHydrationSection(
      summary.hydration,
      ownerUserId: ownerUserId,
      existingSection: existing?['hydration'],
      timestamp: timestamp,
    );
    if (hydrationJson != null) {
      nextPayload['hydration'] = hydrationJson;
    }

    final weightJson = _encodeWeightSection(
      summary.weight,
      ownerUserId: ownerUserId,
      existingSection: existing?['weight'],
      timestamp: timestamp,
    );
    if (weightJson != null) {
      nextPayload['weight'] = weightJson;
    }

    final fitnessTargetsJson = _encodeFitnessTargetsSection(
      summary.fitnessTargets,
      ownerUserId: ownerUserId,
      existingSection: existing?['fitness_targets'],
      timestamp: timestamp,
    );
    if (fitnessTargetsJson != null) {
      nextPayload['fitness_targets'] = fitnessTargetsJson;
    }

    // Never overwrite valid existing same-day cache entries with an empty map
    // if every section in the incoming summary was unavailable.
    if (nextPayload.length <= 1) return;

    await OwnerScopedJsonCache.writeEnvelope(
      store: _store,
      key: key,
      ownerUserId: ownerUserId,
      schemaVersion: schemaVersion,
      cachedAt: timestamp,
      payload: nextPayload,
    );
  }

  /// Resolves transient section or sub-section failures inside [liveSummary]
  /// using cached same-owner, same-date entries.
  ///
  /// Authoritative failure reasons (`unauthenticated`, `ownershipMismatch`,
  /// `permissionDenied`, `invalidData`, `conflict`, `notConfigured`) are never
  /// replaced from cache.
  Future<HomeDailySummaryCacheRestoreResult> restoreTransientSections(
    String ownerUserId, {
    required HomeDashboardDailySummary liveSummary,
  }) async {
    final day = stepsCalendarDate(liveSummary.date);
    final payload = await _readValidPayload(ownerUserId, expectedDate: day);
    if (payload == null) {
      return HomeDailySummaryCacheRestoreResult(
        summary: liveSummary,
        usedCache: false,
        oldestCachedAt: null,
      );
    }

    var usedCache = false;
    DateTime? oldestCachedAt;

    void recordCachedAt(DateTime timestamp) {
      usedCache = true;
      if (oldestCachedAt == null || timestamp.isBefore(oldestCachedAt!)) {
        oldestCachedAt = timestamp;
      }
    }

    final workouts = _restoreWorkoutsSection(
      liveSummary.workouts,
      cachedRaw: payload['workouts'],
      onCacheUsed: recordCachedAt,
    );
    final nutrition = _restoreNutritionSection(
      liveSummary.nutrition,
      expectedDate: day,
      ownerUserId: ownerUserId,
      cachedRaw: payload['nutrition'],
      onCacheUsed: recordCachedAt,
    );
    final hydration = _restoreHydrationSection(
      liveSummary.hydration,
      ownerUserId: ownerUserId,
      cachedRaw: payload['hydration'],
      onCacheUsed: recordCachedAt,
    );
    final weight = _restoreWeightSection(
      liveSummary.weight,
      ownerUserId: ownerUserId,
      cachedRaw: payload['weight'],
      onCacheUsed: recordCachedAt,
    );
    final fitnessTargets = _restoreFitnessTargetsSection(
      liveSummary.fitnessTargets,
      ownerUserId: ownerUserId,
      cachedRaw: payload['fitness_targets'],
      onCacheUsed: recordCachedAt,
    );

    if (!usedCache) {
      return HomeDailySummaryCacheRestoreResult(
        summary: liveSummary,
        usedCache: false,
        oldestCachedAt: null,
      );
    }

    return HomeDailySummaryCacheRestoreResult(
      summary: HomeDashboardDailySummary(
        date: day,
        workouts: workouts,
        nutrition: nutrition,
        hydration: hydration,
        steps: liveSummary.steps,
        weight: weight,
        fitnessTargets: fitnessTargets,
      ),
      usedCache: true,
      oldestCachedAt: oldestCachedAt,
    );
  }

  /// Restores all valid cached non-Steps sections for [ownerUserId] on [date]
  /// when the entire remote `loadDaily` call failed transiently, leaving
  /// [stepsSection] untouched so P1 step fallback stays authoritative.
  Future<HomeDailySummaryCacheRestoreResult?> restoreForFullTransientFailure(
    String ownerUserId, {
    required DateTime date,
    required HomeDashboardSection<HomeDashboardStepsSummary> stepsSection,
  }) async {
    final day = stepsCalendarDate(date);
    final skeleton = HomeDashboardDailySummary(
      date: day,
      workouts: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unavailable,
      ),
      nutrition: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unavailable,
      ),
      hydration: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unavailable,
      ),
      steps: stepsSection,
      weight: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unavailable,
      ),
      fitnessTargets: const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unavailable,
      ),
    );
    final restored = await restoreTransientSections(
      ownerUserId,
      liveSummary: skeleton,
    );
    return restored.usedCache ? restored : null;
  }

  Future<void> clear(String ownerUserId) async {
    final key = storageKeyForOwner(ownerUserId);
    if (key == null) return;
    await OwnerScopedJsonCache.removeKey(store: _store, key: key);
  }

  Future<Map<String, dynamic>?> _readValidPayload(
    String ownerUserId, {
    required DateTime expectedDate,
  }) async {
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
    final storedDay = OwnerScopedJsonCache.parseCalendarDate(
      payload['calendar_date'],
    );
    if (storedDay == null || storedDay != expectedDate) return null;
    return payload;
  }

  // ---- Serialization Helpers ------------------------------------------------

  static DateTime? _parseTimestamp(Object? raw) {
    if (raw is! String) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  static Map<String, Object?>? _encodeSectionLeaf<T>({
    required HomeDashboardSection<T> section,
    required Object? existingRaw,
    required DateTime timestamp,
    required Map<String, Object?> Function(T value) encodeValue,
  }) {
    switch (section) {
      case HomeDashboardAvailable<T>(:final value, :final partial):
        return {
          'partial': partial,
          'cached_at': timestamp.toIso8601String(),
          ...encodeValue(value),
        };
      case HomeDashboardUnavailable<T>(:final reason):
        if (isTransientReason(reason) && existingRaw is Map) {
          return Map<String, Object?>.from(existingRaw);
        }
        return null;
    }
  }

  static HomeDashboardSection<T> _decodeSectionLeaf<T>({
    required HomeDashboardSection<T> live,
    required Object? cachedRaw,
    required T Function(Map<String, dynamic> json) decodeValue,
    required void Function(DateTime cachedAt) onCacheUsed,
  }) {
    if (live is! HomeDashboardUnavailable<T> ||
        !isTransientReason(live.reason) ||
        cachedRaw is! Map) {
      return live;
    }
    final map = Map<String, dynamic>.from(cachedRaw);
    final cachedAt = _parseTimestamp(map['cached_at']);
    final partial = map['partial'];
    if (cachedAt == null || partial is! bool) return live;
    try {
      final value = decodeValue(map);
      onCacheUsed(cachedAt);
      return HomeDashboardAvailable<T>(value, partial: partial);
    } on Object {
      return live;
    }
  }

  // Workouts
  Map<String, Object?>? _encodeWorkoutsSection(
    HomeDashboardSection<HomeDashboardWorkoutSummary> section, {
    required Object? existingSection,
    required DateTime timestamp,
  }) {
    switch (section) {
      case HomeDashboardUnavailable<HomeDashboardWorkoutSummary>(:final reason):
        if (isTransientReason(reason) && existingSection is Map) {
          return Map<String, Object?>.from(existingSection);
        }
        return null;
      case HomeDashboardAvailable<HomeDashboardWorkoutSummary>(
        :final value,
        :final partial,
      ):
        final existingMap = existingSection is Map
            ? Map<String, dynamic>.from(existingSection)
            : null;
        return {
          'partial': partial,
          'cached_at': timestamp.toIso8601String(),
          'completed_strength_sessions': _encodeSectionLeaf<int>(
            section: value.completedStrengthSessions,
            existingRaw: existingMap?['completed_strength_sessions'],
            timestamp: timestamp,
            encodeValue: (v) => {'value': v},
          ),
          'completed_strength_exercises': _encodeSectionLeaf<int>(
            section: value.completedStrengthExercises,
            existingRaw: existingMap?['completed_strength_exercises'],
            timestamp: timestamp,
            encodeValue: (v) => {'value': v},
          ),
          'completed_strength_duration_seconds': _encodeSectionLeaf<int?>(
            section: value.completedStrengthDurationSeconds,
            existingRaw: existingMap?['completed_strength_duration_seconds'],
            timestamp: timestamp,
            encodeValue: (v) => {'has_value': v != null, 'value': v},
          ),
          'estimated_strength_duration_seconds': _encodeSectionLeaf<int?>(
            section: value.estimatedStrengthDurationSeconds,
            existingRaw: existingMap?['estimated_strength_duration_seconds'],
            timestamp: timestamp,
            encodeValue: (v) => {'has_value': v != null, 'value': v},
          ),
          'recent_strength_workout_name': _encodeSectionLeaf<String?>(
            section: value.recentStrengthWorkoutName,
            existingRaw: existingMap?['recent_strength_workout_name'],
            timestamp: timestamp,
            encodeValue: (v) => {'has_value': v != null, 'value': v},
          ),
          'cardio': _encodeSectionLeaf<CardioAnalytics>(
            section: value.cardio,
            existingRaw: existingMap?['cardio'],
            timestamp: timestamp,
            encodeValue: (v) => {'value': v.toJson()},
          ),
        };
    }
  }

  HomeDashboardSection<HomeDashboardWorkoutSummary> _restoreWorkoutsSection(
    HomeDashboardSection<HomeDashboardWorkoutSummary> live, {
    required Object? cachedRaw,
    required void Function(DateTime cachedAt) onCacheUsed,
  }) {
    if (cachedRaw is! Map) return live;
    final map = Map<String, dynamic>.from(cachedRaw);

    int decodeNonNegInt(Map<String, dynamic> m) {
      final v = m['value'];
      if (v is! int || v < 0) throw const FormatException('int');
      return v;
    }

    int? decodeNullableNonNegInt(Map<String, dynamic> m) {
      final hasValue = m['has_value'];
      if (hasValue is! bool) throw const FormatException('has_value');
      final v = m['value'];
      if (!hasValue) {
        if (v != null) throw const FormatException('value');
        return null;
      }
      if (v is! int || v < 0) throw const FormatException('int');
      return v;
    }

    String? decodeNullableString(Map<String, dynamic> m) {
      final hasValue = m['has_value'];
      if (hasValue is! bool) throw const FormatException('has_value');
      final v = m['value'];
      if (!hasValue) {
        if (v != null) throw const FormatException('value');
        return null;
      }
      if (v is! String) throw const FormatException('string');
      return v;
    }

    CardioAnalytics decodeCardio(Map<String, dynamic> m) {
      final v = m['value'];
      if (v is! Map) throw const FormatException('cardio');
      return CardioAnalytics.fromJson(Map<String, dynamic>.from(v));
    }

    HomeDashboardWorkoutSummary restoreChildren(
      HomeDashboardWorkoutSummary base,
    ) => HomeDashboardWorkoutSummary(
      completedStrengthSessions: _decodeSectionLeaf<int>(
        live: base.completedStrengthSessions,
        cachedRaw: map['completed_strength_sessions'],
        decodeValue: decodeNonNegInt,
        onCacheUsed: onCacheUsed,
      ),
      completedStrengthExercises: _decodeSectionLeaf<int>(
        live: base.completedStrengthExercises,
        cachedRaw: map['completed_strength_exercises'],
        decodeValue: decodeNonNegInt,
        onCacheUsed: onCacheUsed,
      ),
      completedStrengthDurationSeconds: _decodeSectionLeaf<int?>(
        live: base.completedStrengthDurationSeconds,
        cachedRaw: map['completed_strength_duration_seconds'],
        decodeValue: decodeNullableNonNegInt,
        onCacheUsed: onCacheUsed,
      ),
      estimatedStrengthDurationSeconds: _decodeSectionLeaf<int?>(
        live: base.estimatedStrengthDurationSeconds,
        cachedRaw: map['estimated_strength_duration_seconds'],
        decodeValue: decodeNullableNonNegInt,
        onCacheUsed: onCacheUsed,
      ),
      recentStrengthWorkoutName: _decodeSectionLeaf<String?>(
        live: base.recentStrengthWorkoutName,
        cachedRaw: map['recent_strength_workout_name'],
        decodeValue: decodeNullableString,
        onCacheUsed: onCacheUsed,
      ),
      cardio: _decodeSectionLeaf<CardioAnalytics>(
        live: base.cardio,
        cachedRaw: map['cardio'],
        decodeValue: decodeCardio,
        onCacheUsed: onCacheUsed,
      ),
    );

    switch (live) {
      case HomeDashboardUnavailable<HomeDashboardWorkoutSummary>(:final reason):
        if (!isTransientReason(reason)) return live;
        final cachedAt = _parseTimestamp(map['cached_at']);
        final partial = map['partial'];
        if (cachedAt == null || partial is! bool) return live;
        const unavailableSkeleton = HomeDashboardWorkoutSummary(
          completedStrengthSessions: HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          completedStrengthExercises: HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          completedStrengthDurationSeconds: HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          estimatedStrengthDurationSeconds: HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          recentStrengthWorkoutName: HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          cardio: HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
        );
        var childRestored = false;
        final restoredSummary = restoreChildren(unavailableSkeleton);
        childRestored =
            restoredSummary.completedStrengthSessions.isAvailable ||
            restoredSummary.completedStrengthExercises.isAvailable ||
            restoredSummary.completedStrengthDurationSeconds.isAvailable ||
            restoredSummary.estimatedStrengthDurationSeconds.isAvailable ||
            restoredSummary.recentStrengthWorkoutName.isAvailable ||
            restoredSummary.cardio.isAvailable;
        if (!childRestored) return live;
        return HomeDashboardAvailable<HomeDashboardWorkoutSummary>(
          restoredSummary,
          partial: partial,
        );
      case HomeDashboardAvailable<HomeDashboardWorkoutSummary>(
        :final value,
        :final partial,
      ):
        return HomeDashboardAvailable<HomeDashboardWorkoutSummary>(
          restoreChildren(value),
          partial: partial,
        );
    }
  }

  // Nutrition
  Map<String, Object?>? _encodeNutritionSection(
    HomeDashboardSection<HomeDashboardNutritionSummary> section, {
    required DateTime expectedDate,
    required String ownerUserId,
    required Object? existingSection,
    required DateTime timestamp,
  }) {
    switch (section) {
      case HomeDashboardUnavailable<HomeDashboardNutritionSummary>(
        :final reason,
      ):
        if (isTransientReason(reason) && existingSection is Map) {
          return Map<String, Object?>.from(existingSection);
        }
        return null;
      case HomeDashboardAvailable<HomeDashboardNutritionSummary>(
        :final value,
        :final partial,
      ):
        if (value.intake.date != expectedDate) return null;
        if (value.goals case HomeDashboardAvailable<NutritionGoals?>(
          value: final g?,
        )) {
          if (!OwnerScopedJsonCache.sameOwner(g.userId, ownerUserId)) {
            return null;
          }
        }
        final existingMap = existingSection is Map
            ? Map<String, dynamic>.from(existingSection)
            : null;
        return {
          'partial': partial,
          'cached_at': timestamp.toIso8601String(),
          'intake': value.intake.toJson(),
          'goals': _encodeSectionLeaf<NutritionGoals?>(
            section: value.goals,
            existingRaw: existingMap?['goals'],
            timestamp: timestamp,
            encodeValue: (v) => {'has_value': v != null, 'value': v?.toJson()},
          ),
        };
    }
  }

  HomeDashboardSection<HomeDashboardNutritionSummary> _restoreNutritionSection(
    HomeDashboardSection<HomeDashboardNutritionSummary> live, {
    required DateTime expectedDate,
    required String ownerUserId,
    required Object? cachedRaw,
    required void Function(DateTime cachedAt) onCacheUsed,
  }) {
    if (cachedRaw is! Map) return live;
    final map = Map<String, dynamic>.from(cachedRaw);

    NutritionGoals? decodeGoals(Map<String, dynamic> m) {
      final hasValue = m['has_value'];
      if (hasValue is! bool) throw const FormatException('has_value');
      final rawGoal = m['value'];
      if (!hasValue) {
        if (rawGoal != null) throw const FormatException('value');
        return null;
      }
      if (rawGoal is! Map) throw const FormatException('goals');
      final decoded = NutritionGoals.fromJson(
        Map<String, dynamic>.from(rawGoal),
      );
      if (!OwnerScopedJsonCache.sameOwner(decoded.userId, ownerUserId)) {
        throw const FormatException('owner');
      }
      return decoded;
    }

    switch (live) {
      case HomeDashboardUnavailable<HomeDashboardNutritionSummary>(
        :final reason,
      ):
        if (!isTransientReason(reason)) return live;
        final cachedAt = _parseTimestamp(map['cached_at']);
        final partial = map['partial'];
        final rawIntake = map['intake'];
        if (cachedAt == null || partial is! bool || rawIntake is! Map) {
          return live;
        }
        try {
          final intake = DailyNutritionSummary.fromJson(
            Map<String, dynamic>.from(rawIntake),
          );
          if (intake.date != expectedDate) return live;
          final goals = _decodeSectionLeaf<NutritionGoals?>(
            live: const HomeDashboardUnavailable(
              HomeDashboardUnavailableReason.unavailable,
            ),
            cachedRaw: map['goals'],
            decodeValue: decodeGoals,
            onCacheUsed: onCacheUsed,
          );
          onCacheUsed(cachedAt);
          return HomeDashboardAvailable<HomeDashboardNutritionSummary>(
            HomeDashboardNutritionSummary(intake: intake, goals: goals),
            partial: partial,
          );
        } on Object {
          return live;
        }
      case HomeDashboardAvailable<HomeDashboardNutritionSummary>(
        :final value,
        :final partial,
      ):
        final restoredGoals = _decodeSectionLeaf<NutritionGoals?>(
          live: value.goals,
          cachedRaw: map['goals'],
          decodeValue: decodeGoals,
          onCacheUsed: onCacheUsed,
        );
        return HomeDashboardAvailable<HomeDashboardNutritionSummary>(
          HomeDashboardNutritionSummary(
            intake: value.intake,
            goals: restoredGoals,
          ),
          partial: partial,
        );
    }
  }

  // Hydration
  Map<String, Object?>? _encodeHydrationSection(
    HomeDashboardSection<HomeDashboardHydrationSummary> section, {
    required String ownerUserId,
    required Object? existingSection,
    required DateTime timestamp,
  }) {
    switch (section) {
      case HomeDashboardUnavailable<HomeDashboardHydrationSummary>(
        :final reason,
      ):
        if (isTransientReason(reason) && existingSection is Map) {
          return Map<String, Object?>.from(existingSection);
        }
        return null;
      case HomeDashboardAvailable<HomeDashboardHydrationSummary>(
        :final value,
        :final partial,
      ):
        if (value.consumedMl < 0) return null;
        if (value.goal case HomeDashboardAvailable<HydrationGoal?>(
          value: final g?,
        )) {
          if (!OwnerScopedJsonCache.sameOwner(g.userId, ownerUserId)) {
            return null;
          }
        }
        final existingMap = existingSection is Map
            ? Map<String, dynamic>.from(existingSection)
            : null;
        return {
          'partial': partial,
          'cached_at': timestamp.toIso8601String(),
          'consumed_ml': value.consumedMl,
          'goal': _encodeSectionLeaf<HydrationGoal?>(
            section: value.goal,
            existingRaw: existingMap?['goal'],
            timestamp: timestamp,
            encodeValue: (v) => {'has_value': v != null, 'value': v?.toJson()},
          ),
        };
    }
  }

  HomeDashboardSection<HomeDashboardHydrationSummary> _restoreHydrationSection(
    HomeDashboardSection<HomeDashboardHydrationSummary> live, {
    required String ownerUserId,
    required Object? cachedRaw,
    required void Function(DateTime cachedAt) onCacheUsed,
  }) {
    if (cachedRaw is! Map) return live;
    final map = Map<String, dynamic>.from(cachedRaw);

    HydrationGoal? decodeGoal(Map<String, dynamic> m) {
      final hasValue = m['has_value'];
      if (hasValue is! bool) throw const FormatException('has_value');
      final rawGoal = m['value'];
      if (!hasValue) {
        if (rawGoal != null) throw const FormatException('value');
        return null;
      }
      if (rawGoal is! Map) throw const FormatException('goal');
      final decoded = HydrationGoal.fromJson(
        Map<String, dynamic>.from(rawGoal),
      );
      if (!OwnerScopedJsonCache.sameOwner(decoded.userId, ownerUserId)) {
        throw const FormatException('owner');
      }
      return decoded;
    }

    switch (live) {
      case HomeDashboardUnavailable<HomeDashboardHydrationSummary>(
        :final reason,
      ):
        if (!isTransientReason(reason)) return live;
        final cachedAt = _parseTimestamp(map['cached_at']);
        final partial = map['partial'];
        final consumedMl = map['consumed_ml'];
        if (cachedAt == null ||
            partial is! bool ||
            consumedMl is! int ||
            consumedMl < 0) {
          return live;
        }
        final goal = _decodeSectionLeaf<HydrationGoal?>(
          live: const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          cachedRaw: map['goal'],
          decodeValue: decodeGoal,
          onCacheUsed: onCacheUsed,
        );
        onCacheUsed(cachedAt);
        return HomeDashboardAvailable<HomeDashboardHydrationSummary>(
          HomeDashboardHydrationSummary(consumedMl: consumedMl, goal: goal),
          partial: partial,
        );
      case HomeDashboardAvailable<HomeDashboardHydrationSummary>(
        :final value,
        :final partial,
      ):
        final restoredGoal = _decodeSectionLeaf<HydrationGoal?>(
          live: value.goal,
          cachedRaw: map['goal'],
          decodeValue: decodeGoal,
          onCacheUsed: onCacheUsed,
        );
        return HomeDashboardAvailable<HomeDashboardHydrationSummary>(
          HomeDashboardHydrationSummary(
            consumedMl: value.consumedMl,
            goal: restoredGoal,
          ),
          partial: partial,
        );
    }
  }

  // Weight
  Map<String, Object?>? _encodeWeightSection(
    HomeDashboardSection<HomeDashboardWeightSummary> section, {
    required String ownerUserId,
    required Object? existingSection,
    required DateTime timestamp,
  }) {
    switch (section) {
      case HomeDashboardUnavailable<HomeDashboardWeightSummary>(:final reason):
        if (isTransientReason(reason) && existingSection is Map) {
          return Map<String, Object?>.from(existingSection);
        }
        return null;
      case HomeDashboardAvailable<HomeDashboardWeightSummary>(
        :final value,
        :final partial,
      ):
        if (value.latest != null &&
            !OwnerScopedJsonCache.sameOwner(
              value.latest!.ownerUserId,
              ownerUserId,
            )) {
          return null;
        }
        if (value.goal case HomeDashboardAvailable<WeightGoal?>(
          value: final g?,
        )) {
          if (!OwnerScopedJsonCache.sameOwner(g.ownerUserId, ownerUserId)) {
            return null;
          }
        }
        final existingMap = existingSection is Map
            ? Map<String, dynamic>.from(existingSection)
            : null;
        return {
          'partial': partial,
          'cached_at': timestamp.toIso8601String(),
          'has_latest': value.latest != null,
          'latest': value.latest?.toJson(),
          'goal': _encodeSectionLeaf<WeightGoal?>(
            section: value.goal,
            existingRaw: existingMap?['goal'],
            timestamp: timestamp,
            encodeValue: (v) => {'has_value': v != null, 'value': v?.toJson()},
          ),
        };
    }
  }

  HomeDashboardSection<HomeDashboardWeightSummary> _restoreWeightSection(
    HomeDashboardSection<HomeDashboardWeightSummary> live, {
    required String ownerUserId,
    required Object? cachedRaw,
    required void Function(DateTime cachedAt) onCacheUsed,
  }) {
    if (cachedRaw is! Map) return live;
    final map = Map<String, dynamic>.from(cachedRaw);

    WeightGoal? decodeGoal(Map<String, dynamic> m) {
      final hasValue = m['has_value'];
      if (hasValue is! bool) throw const FormatException('has_value');
      final rawGoal = m['value'];
      if (!hasValue) {
        if (rawGoal != null) throw const FormatException('value');
        return null;
      }
      if (rawGoal is! Map) throw const FormatException('goal');
      final decoded = WeightGoal.fromJson(Map<String, dynamic>.from(rawGoal));
      if (!OwnerScopedJsonCache.sameOwner(decoded.ownerUserId, ownerUserId)) {
        throw const FormatException('owner');
      }
      return decoded;
    }

    switch (live) {
      case HomeDashboardUnavailable<HomeDashboardWeightSummary>(:final reason):
        if (!isTransientReason(reason)) return live;
        final cachedAt = _parseTimestamp(map['cached_at']);
        final partial = map['partial'];
        final hasLatest = map['has_latest'];
        if (cachedAt == null || partial is! bool || hasLatest is! bool) {
          return live;
        }
        final rawLatest = map['latest'];
        final WeightRecord? latest;
        if (!hasLatest) {
          if (rawLatest != null) return live;
          latest = null;
        } else {
          if (rawLatest is! Map) return live;
          try {
            latest = WeightRecord.fromJson(
              Map<String, dynamic>.from(rawLatest),
            );
            if (!OwnerScopedJsonCache.sameOwner(
              latest.ownerUserId,
              ownerUserId,
            )) {
              return live;
            }
          } on Object {
            return live;
          }
        }
        final goal = _decodeSectionLeaf<WeightGoal?>(
          live: const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          cachedRaw: map['goal'],
          decodeValue: decodeGoal,
          onCacheUsed: onCacheUsed,
        );
        onCacheUsed(cachedAt);
        return HomeDashboardAvailable<HomeDashboardWeightSummary>(
          HomeDashboardWeightSummary(latest: latest, goal: goal),
          partial: partial,
        );
      case HomeDashboardAvailable<HomeDashboardWeightSummary>(
        :final value,
        :final partial,
      ):
        final restoredGoal = _decodeSectionLeaf<WeightGoal?>(
          live: value.goal,
          cachedRaw: map['goal'],
          decodeValue: decodeGoal,
          onCacheUsed: onCacheUsed,
        );
        return HomeDashboardAvailable<HomeDashboardWeightSummary>(
          HomeDashboardWeightSummary(latest: value.latest, goal: restoredGoal),
          partial: partial,
        );
    }
  }

  // Fitness targets
  Map<String, Object?>? _encodeFitnessTargetsSection(
    HomeDashboardSection<FitnessTargets?> section, {
    required String ownerUserId,
    required Object? existingSection,
    required DateTime timestamp,
  }) {
    switch (section) {
      case HomeDashboardAvailable<FitnessTargets?>(value: final v?):
        if (!OwnerScopedJsonCache.sameOwner(v.userId, ownerUserId)) {
          return null;
        }
      default:
        break;
    }
    return _encodeSectionLeaf<FitnessTargets?>(
      section: section,
      existingRaw: existingSection,
      timestamp: timestamp,
      encodeValue: (v) => {'has_value': v != null, 'value': v?.toJson()},
    );
  }

  HomeDashboardSection<FitnessTargets?> _restoreFitnessTargetsSection(
    HomeDashboardSection<FitnessTargets?> live, {
    required String ownerUserId,
    required Object? cachedRaw,
    required void Function(DateTime cachedAt) onCacheUsed,
  }) => _decodeSectionLeaf<FitnessTargets?>(
    live: live,
    cachedRaw: cachedRaw,
    decodeValue: (m) {
      final hasValue = m['has_value'];
      if (hasValue is! bool) throw const FormatException('has_value');
      final rawTargets = m['value'];
      if (!hasValue) {
        if (rawTargets != null) throw const FormatException('value');
        return null;
      }
      if (rawTargets is! Map) throw const FormatException('targets');
      final decoded = FitnessTargets.fromJson(
        Map<String, dynamic>.from(rawTargets),
      );
      if (!OwnerScopedJsonCache.sameOwner(decoded.userId, ownerUserId)) {
        throw const FormatException('owner');
      }
      return decoded;
    },
    onCacheUsed: onCacheUsed,
  );
}
