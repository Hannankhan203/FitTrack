import 'workout_models.dart';
import 'workout_repositories.dart';

class WorkoutMetricPoint {
  const WorkoutMetricPoint(this.date, this.value);
  final DateTime date;
  final double value;
}

class WorkoutRecordValue {
  const WorkoutRecordValue({
    required this.value,
    required this.date,
    required this.workoutName,
  });
  final double value;
  final DateTime date;
  final String workoutName;
}

class ExercisePerformanceSummary {
  const ExercisePerformanceSummary({
    required this.identity,
    required this.sessions,
    required this.loggedSets,
    required this.repetitions,
    required this.mostRecent,
    required this.heaviest,
    required this.highestRepetitions,
    required this.bestEstimatedOneRepMax,
    required this.trend,
    this.hasNonMassSets = false,
    this.hasLegacyUnspecifiedLoad = false,
    this.hasPerHandMassSets = false,
  });
  final String identity;
  final int sessions, loggedSets, repetitions;
  final WorkoutSession? mostRecent;
  final WorkoutRecordValue? heaviest,
      highestRepetitions,
      bestEstimatedOneRepMax;
  final List<WorkoutMetricPoint> trend;
  final bool hasNonMassSets;
  final bool hasLegacyUnspecifiedLoad;
  final bool hasPerHandMassSets;
}

class WorkoutAnalyticsSummary {
  const WorkoutAnalyticsSummary({
    required this.completedWorkouts,
    this.completedExercises = 0,
    required this.duration,
    required this.averageDuration,
    required this.durationRecords,
    required this.activeWorkoutDays,
    required this.isPartial,
    required this.completedSets,
    required this.repetitions,
    required this.weightedVolumeKgReps,
    required this.averageWorkoutsPerWeek,
    required this.frequency,
    required this.volume,
    required this.categoryFrequency,
    required this.exerciseFrequency,
    required this.recentSessions,
    required this.performanceByIdentity,
    this.activeTimerDuration = Duration.zero,
    this.activeTimerDurationRecords = 0,
    this.userEnteredDuration = Duration.zero,
    this.userEnteredDurationRecords = 0,
    this.estimatedDuration = Duration.zero,
    this.estimatedDurationRecords = 0,
    this.legacyUnspecifiedDuration = Duration.zero,
    this.legacyUnspecifiedDurationRecords = 0,
    this.unrecordedDurationRecords = 0,
    this.massCompletedSets = 0,
    this.nonMassCompletedSets = 0,
    this.sessionFrequency = const [],
    this.weightedVolume = const [],
  });
  final int completedWorkouts, completedSets, repetitions;

  /// Count of distinct `workout_session_exercises` entries inside completed
  /// workout sessions that have at least one completed set
  /// (`is_completed == true`). Kept separate from [completedWorkouts].
  final int completedExercises;

  /// Sum of measured ([WorkoutDurationSource.activeTimer]) and user-entered
  /// ([WorkoutDurationSource.userEntered]) workout durations only.
  /// Estimated and legacy-unspecified rows are tracked separately and never
  /// combined into [duration] or [durationRecords].
  final Duration duration;
  final Duration? averageDuration;
  final int durationRecords;
  final Duration activeTimerDuration;
  final int activeTimerDurationRecords;
  final Duration userEnteredDuration;
  final int userEnteredDurationRecords;
  final Duration estimatedDuration;
  final int estimatedDurationRecords;
  final Duration legacyUnspecifiedDuration;
  final int legacyUnspecifiedDurationRecords;
  final int unrecordedDurationRecords;
  final int massCompletedSets;
  final int nonMassCompletedSets;
  final int activeWorkoutDays;
  final bool isPartial;
  final double weightedVolumeKgReps;

  /// Average completed strength workouts per week across the reporting span,
  /// or `null` when [isPartial] is `true`.
  ///
  /// For bounded ranges (`allHistory == false`), divides [completedWorkouts]
  /// by `(windowDays / 7).clamp(1.0, infinity)`. For `allHistory == true`,
  /// divides by elapsed inclusive local calendar days from the earliest
  /// completed strength workout through `now` (`days / 7`, minimum `1.0` week).
  final double? averageWorkoutsPerWeek;
  final List<WorkoutMetricPoint> frequency, volume;

  /// Non-zero-filled points representing only buckets with completed sessions.
  final List<WorkoutMetricPoint> sessionFrequency;

  /// Non-zero-filled points representing only buckets with weighted set volume.
  final List<WorkoutMetricPoint> weightedVolume;
  final Map<String, int> categoryFrequency, exerciseFrequency;
  final List<WorkoutSession> recentSessions;
  final Map<String, ExercisePerformanceSummary> performanceByIdentity;
}

/// Exact identity includes source, stable ID, and owner. Never group by name.
String exerciseIdentity(WorkoutExerciseReference reference) =>
    '${reference.isCustom ? 'custom' : 'built_in'}:${reference.exerciseId}:${reference.ownerUserId ?? ''}';

/// Pure deterministic aggregation over completed strength session records only.
class WorkoutAnalyticsCalculator {
  const WorkoutAnalyticsCalculator();

  /// Aggregates completed strength [WorkoutAnalyticsRecord] entries up to [now]
  /// (defaulting to the current UTC instant when omitted).
  WorkoutAnalyticsSummary calculate(
    List<WorkoutAnalyticsRecord> input, {
    required DateTime periodStart,
    required DateTime periodEndExclusive,
    required bool allHistory,
    bool isPartial = false,
    DateTime? now,
  }) {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    final rows = input
        .where(
          (r) =>
              r.session.status == WorkoutSessionStatus.completed &&
              !r.session.startedAt.isAfter(effectiveNow) &&
              (allHistory ||
                  !r.session.startedAt.isBefore(periodStart.toUtc())) &&
              (allHistory ||
                  r.session.startedAt.isBefore(periodEndExclusive.toUtc())),
        )
        .toList();
    final sessions = <String, WorkoutSession>{};
    final completedSessionExerciseKeys = <String>{};
    final performedSessionIdentities = <String, String>{};
    final exerciseCategories = <String, String>{};
    final qualifyingRowsByIdentity = <String, List<WorkoutAnalyticsRecord>>{};
    final completedSetsById = <String, WorkoutSet>{};
    for (final row in rows) {
      sessions[row.session.id] = row.session;
      if (!_isQualifyingCompletedExerciseRow(row)) continue;
      final exercise = row.exercise!;
      final set = row.set!;
      final identity = exerciseIdentity(exercise.exercise);
      completedSessionExerciseKeys.add('${row.session.id}:${exercise.id}');
      performedSessionIdentities['${row.session.id}:$identity'] = identity;
      if (row.categoryId != null) {
        exerciseCategories[identity] = row.categoryId!;
      }
      (qualifyingRowsByIdentity[identity] ??= <WorkoutAnalyticsRecord>[]).add(
        row,
      );
      completedSetsById[set.id] = set;
    }
    final sessionList = sessions.values.toList()
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    final completedSets = completedSetsById.values.toList();

    var activeTimerDuration = Duration.zero;
    var activeTimerDurationRecords = 0;
    var userEnteredDuration = Duration.zero;
    var userEnteredDurationRecords = 0;
    var estimatedDuration = Duration.zero;
    var estimatedDurationRecords = 0;
    var legacyUnspecifiedDuration = Duration.zero;
    var legacyUnspecifiedDurationRecords = 0;
    var unrecordedDurationRecords = 0;

    for (final session in sessionList) {
      final seconds = session.recordedDurationSeconds;
      if (seconds == null ||
          session.durationSource == WorkoutDurationSource.none) {
        unrecordedDurationRecords++;
        continue;
      }
      final span = Duration(seconds: seconds);
      switch (session.durationSource) {
        case WorkoutDurationSource.activeTimer:
          activeTimerDuration += span;
          activeTimerDurationRecords++;
        case WorkoutDurationSource.userEntered:
          userEnteredDuration += span;
          userEnteredDurationRecords++;
        case WorkoutDurationSource.estimated:
          estimatedDuration += span;
          estimatedDurationRecords++;
        case WorkoutDurationSource.legacyUnspecified:
          legacyUnspecifiedDuration += span;
          legacyUnspecifiedDurationRecords++;
        case WorkoutDurationSource.none:
          unrecordedDurationRecords++;
      }
    }

    final totalDuration = activeTimerDuration + userEnteredDuration;
    final durationRecords =
        activeTimerDurationRecords + userEnteredDurationRecords;
    final averageDuration = durationRecords == 0
        ? null
        : Duration(
            microseconds: totalDuration.inMicroseconds ~/ durationRecords,
          );
    final activeWorkoutDays = sessionList
        .map((session) {
          final local = session.startedAt.toLocal();
          return DateTime(local.year, local.month, local.day);
        })
        .toSet()
        .length;
    final categoryCounts = <String, int>{};
    final exerciseCounts = <String, int>{};
    for (final identity in performedSessionIdentities.values) {
      exerciseCounts[identity] = (exerciseCounts[identity] ?? 0) + 1;
      final category = exerciseCategories[identity];
      if (category != null) {
        categoryCounts[category] = (categoryCounts[category] ?? 0) + 1;
      }
    }
    final performance = <String, ExercisePerformanceSummary>{};
    for (final identity in exerciseCounts.keys) {
      final sessionExerciseRows =
          qualifyingRowsByIdentity[identity] ?? const [];
      final sessionIds = sessionExerciseRows.map((r) => r.session.id).toSet();
      final exerciseSetsById = <String, WorkoutSet>{};
      for (final row in sessionExerciseRows) {
        final set = row.set!;
        exerciseSetsById[set.id] = set;
      }
      final exerciseSets = exerciseSetsById.values.toList();
      WorkoutRecordValue? heaviest, highestReps, bestE1rm;
      final bestE1rmBySession = <String, WorkoutMetricPoint>{};
      var hasNonMassSets = false;
      var hasLegacyUnspecifiedLoad = false;
      var hasPerHandMassSets = false;
      final seenSetIds = <String>{};
      for (final row in sessionExerciseRows) {
        final set = row.set!;
        if (!seenSetIds.add(set.id)) continue;
        if (set.loadType != WorkoutLoadType.mass) {
          hasNonMassSets = true;
        } else {
          if (set.loadBasis == WorkoutLoadBasis.legacyUnspecified) {
            hasLegacyUnspecifiedLoad = true;
          } else if (set.loadBasis == WorkoutLoadBasis.perHand) {
            hasPerHandMassSets = true;
          }
        }
        if (highestReps == null || set.repetitions > highestReps.value) {
          highestReps = WorkoutRecordValue(
            value: set.repetitions.toDouble(),
            date: row.session.startedAt,
            workoutName: row.session.name,
          );
        }
        final massKg = _canonicalPositiveMassKg(set);
        if (massKg == null) continue;
        final value = WorkoutRecordValue(
          value: massKg,
          date: row.session.startedAt,
          workoutName: row.session.name,
        );
        if (heaviest == null || massKg > heaviest.value) {
          heaviest = value;
        }
        // Epley is used only for loaded mass sets of 1–12 repetitions; a
        // single completed repetition is already the recorded mass.
        if (set.repetitions >= 1 && set.repetitions <= 12) {
          final estimated = set.repetitions == 1
              ? massKg
              : massKg * (1 + set.repetitions / 30);
          final record = WorkoutRecordValue(
            value: estimated,
            date: row.session.startedAt,
            workoutName: row.session.name,
          );
          if (bestE1rm == null || estimated > bestE1rm.value) bestE1rm = record;
          final prior = bestE1rmBySession[row.session.id];
          if (prior == null || estimated > prior.value) {
            bestE1rmBySession[row.session.id] = WorkoutMetricPoint(
              row.session.startedAt,
              estimated,
            );
          }
        }
      }
      final latestSession = sessionList
          .where((s) => sessionIds.contains(s.id))
          .lastOrNull;
      final e1rmPoints = bestE1rmBySession.values.toList()
        ..sort((a, b) => a.date.compareTo(b.date));
      performance[identity] = ExercisePerformanceSummary(
        identity: identity,
        sessions: sessionIds.length,
        loggedSets: exerciseSets.length,
        repetitions: exerciseSets.fold(0, (sum, s) => sum + s.repetitions),
        mostRecent: latestSession,
        heaviest: heaviest,
        highestRepetitions: highestReps,
        bestEstimatedOneRepMax: bestE1rm,
        trend: List.unmodifiable(e1rmPoints),
        hasNonMassSets: hasNonMassSets,
        hasLegacyUnspecifiedLoad: hasLegacyUnspecifiedLoad,
        hasPerHandMassSets: hasPerHandMassSets,
      );
    }
    final freq = <DateTime, int>{};
    final vol = <DateTime, double>{};
    final daily =
        !allHistory &&
        periodEndExclusive.difference(periodStart) <= const Duration(days: 30);
    for (final session in sessionList) {
      final b = _bucket(session.startedAt, daily);
      freq[b] = (freq[b] ?? 0) + 1;
    }
    final volumeSetIds = <String>{};
    for (final row in rows) {
      if (!_isQualifyingCompletedExerciseRow(row)) continue;
      final set = row.set!;
      final massKg = _canonicalPositiveMassKg(set);
      if (massKg == null || !volumeSetIds.add(set.id)) {
        continue;
      }
      final b = _bucket(row.session.startedAt, daily);
      vol[b] = (vol[b] ?? 0) + massKg * set.repetitions;
    }
    final frequencyPoints = _fillBuckets(
      freq,
      periodStart,
      periodEndExclusive,
      daily,
      allHistory,
      !isPartial,
    );
    final volumePoints = _fillBuckets(
      vol,
      periodStart,
      periodEndExclusive,
      daily,
      allHistory,
      !isPartial,
    );
    final sessionFreqByDay = <DateTime, int>{};
    for (final session in sessionList) {
      final local = session.startedAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      sessionFreqByDay[day] = (sessionFreqByDay[day] ?? 0) + 1;
    }
    final weightedVolByDay = <DateTime, double>{};
    final dayVolSetIds = <String>{};
    for (final row in rows) {
      if (!_isQualifyingCompletedExerciseRow(row)) continue;
      final set = row.set!;
      final massKg = _canonicalPositiveMassKg(set);
      if (massKg == null || !dayVolSetIds.add(set.id)) continue;
      final local = row.session.startedAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      weightedVolByDay[day] =
          (weightedVolByDay[day] ?? 0) + massKg * set.repetitions;
    }
    final sessionFrequencyPoints = _fillBuckets(
      sessionFreqByDay,
      periodStart,
      periodEndExclusive,
      true,
      allHistory,
      false,
    );
    final weightedVolumePoints = _fillBuckets(
      weightedVolByDay,
      periodStart,
      periodEndExclusive,
      true,
      allHistory,
      false,
    );
    final denominator = allHistory
        ? _allHistoryWeeks(sessionList, effectiveNow)
        : (_boundedWindowDays(periodStart, periodEndExclusive) / 7).clamp(
            1.0,
            double.infinity,
          );
    final sortedRecent = sessionList.reversed.take(5).toList();
    var massCompletedSets = 0;
    var nonMassCompletedSets = 0;
    var weightedVolumeKgReps = 0.0;
    for (final set in completedSets) {
      if (set.loadType == WorkoutLoadType.mass) {
        massCompletedSets++;
        final massKg = _canonicalPositiveMassKg(set);
        if (massKg != null) {
          weightedVolumeKgReps += massKg * set.repetitions;
        }
      } else {
        nonMassCompletedSets++;
      }
    }
    return WorkoutAnalyticsSummary(
      completedWorkouts: sessionList.length,
      completedExercises: completedSessionExerciseKeys.length,
      duration: totalDuration,
      averageDuration: averageDuration,
      durationRecords: durationRecords,
      activeTimerDuration: activeTimerDuration,
      activeTimerDurationRecords: activeTimerDurationRecords,
      userEnteredDuration: userEnteredDuration,
      userEnteredDurationRecords: userEnteredDurationRecords,
      estimatedDuration: estimatedDuration,
      estimatedDurationRecords: estimatedDurationRecords,
      legacyUnspecifiedDuration: legacyUnspecifiedDuration,
      legacyUnspecifiedDurationRecords: legacyUnspecifiedDurationRecords,
      unrecordedDurationRecords: unrecordedDurationRecords,
      massCompletedSets: massCompletedSets,
      nonMassCompletedSets: nonMassCompletedSets,
      activeWorkoutDays: activeWorkoutDays,
      isPartial: isPartial,
      completedSets: completedSets.length,
      repetitions: completedSets.fold(0, (sum, s) => sum + s.repetitions),
      weightedVolumeKgReps: weightedVolumeKgReps,
      averageWorkoutsPerWeek: isPartial
          ? null
          : sessionList.length / denominator,
      frequency: frequencyPoints,
      volume: volumePoints,
      sessionFrequency: sessionFrequencyPoints,
      weightedVolume: weightedVolumePoints,
      categoryFrequency: Map.unmodifiable(categoryCounts),
      exerciseFrequency: Map.unmodifiable(exerciseCounts),
      recentSessions: List.unmodifiable(sortedRecent),
      performanceByIdentity: Map.unmodifiable(performance),
    );
  }

  static bool _isQualifyingCompletedExerciseRow(WorkoutAnalyticsRecord row) {
    final exercise = row.exercise;
    final set = row.set;
    return row.session.status == WorkoutSessionStatus.completed &&
        exercise != null &&
        exercise.sessionId == row.session.id &&
        set != null &&
        set.isCompleted &&
        set.sessionExerciseId == exercise.id;
  }

  static double? _canonicalPositiveMassKg(WorkoutSet set) {
    if (set.loadType != WorkoutLoadType.mass) return null;
    final kg = set.weightKg;
    if (kg == null || !kg.isFinite || kg <= 0) return null;
    return kg;
  }

  int _boundedWindowDays(DateTime periodStart, DateTime periodEndExclusive) {
    final localStart = periodStart.toLocal();
    final localEnd = periodEndExclusive.toLocal();
    if (localStart.hour == 0 &&
        localStart.minute == 0 &&
        localEnd.hour == 0 &&
        localEnd.minute == 0) {
      return DateTime.utc(localEnd.year, localEnd.month, localEnd.day)
          .difference(
            DateTime.utc(localStart.year, localStart.month, localStart.day),
          )
          .inDays;
    }
    return periodEndExclusive.difference(periodStart).inDays;
  }

  double _allHistoryWeeks(
    List<WorkoutSession> sessions,
    DateTime effectiveNow,
  ) {
    if (sessions.isEmpty) return 1.0;
    final firstLocal = sessions.first.startedAt.toLocal();
    final nowLocal = effectiveNow.toLocal();
    final firstDay = DateTime.utc(
      firstLocal.year,
      firstLocal.month,
      firstLocal.day,
    );
    final nowDay = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);
    final days = nowDay.difference(firstDay).inDays + 1;
    return (days / 7).clamp(1.0, double.infinity);
  }

  List<WorkoutMetricPoint> _fillBuckets<T extends num>(
    Map<DateTime, T> values,
    DateTime start,
    DateTime end,
    bool daily,
    bool all,
    bool fillMissingBuckets,
  ) {
    if (values.isEmpty) return const [];
    if (!fillMissingBuckets) {
      final entries = values.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      return List.unmodifiable([
        for (final entry in entries)
          WorkoutMetricPoint(entry.key, entry.value.toDouble()),
      ]);
    }
    final keys = values.keys.toList()..sort();
    final current = all ? keys.first : _bucket(start, daily);
    final last = all
        ? keys.last
        : _bucket(end.subtract(const Duration(microseconds: 1)), daily);
    final daysPerBucket = daily ? 1 : 7;
    final calendarDays = DateTime.utc(
      last.year,
      last.month,
      last.day,
    ).difference(DateTime.utc(current.year, current.month, current.day)).inDays;
    final totalBuckets = calendarDays < 0
        ? 0
        : (calendarDays ~/ daysPerBucket) + 1;
    final step = totalBuckets == 0
        ? 1
        : (totalBuckets / 600).ceil().clamp(1, 10000);
    final orderedValues = values.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final result = <WorkoutMetricPoint>[];
    var valueIndex = 0;
    for (var offset = 0; offset < totalBuckets; offset += step) {
      final bucketStart = DateTime(
        current.year,
        current.month,
        current.day + offset * daysPerBucket,
      );
      final bucketEnd = DateTime(
        current.year,
        current.month,
        current.day + (offset + step) * daysPerBucket,
      );
      var aggregate = 0.0;
      while (valueIndex < orderedValues.length &&
          orderedValues[valueIndex].key.isBefore(bucketEnd)) {
        if (!orderedValues[valueIndex].key.isBefore(bucketStart)) {
          aggregate += orderedValues[valueIndex].value.toDouble();
        }
        valueIndex++;
      }
      result.add(WorkoutMetricPoint(bucketStart, aggregate));
    }
    return List.unmodifiable(result);
  }

  DateTime _bucket(DateTime value, bool daily) {
    final local = value.toLocal();
    return daily
        ? DateTime(local.year, local.month, local.day)
        : DateTime(local.year, local.month, local.day - (local.weekday - 1));
  }
}
