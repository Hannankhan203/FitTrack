import 'dart:async';

import '../../cardio/domain/cardio_activity_repository.dart';
import '../../cardio/domain/cardio_activity.dart';
import '../../cardio/domain/cardio_analytics.dart';
import '../../hydration/domain/hydration_repository.dart';
import '../../hydration/domain/hydration_entry.dart';
import '../../hydration/domain/hydration_goal.dart';
import '../../nutrition/domain/daily_nutrition_summary.dart';
import '../../nutrition/domain/meal_entry.dart';
import '../../nutrition/domain/meal_repository.dart';
import '../../nutrition/domain/nutrition_goals.dart';
import '../../nutrition/domain/nutrition_goals_repository.dart';
import '../../profile/domain/fitness_targets.dart';
import '../../profile/domain/fitness_targets_repository.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../steps/domain/daily_step_record.dart';
import '../../steps/domain/daily_steps_repository.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../../steps/domain/step_goal.dart';
import '../../weight/domain/weight_goal.dart';
import '../../weight/domain/weight_record.dart';
import '../../weight/domain/weight_repository.dart';
import '../../workouts/domain/workout_analytics.dart';
import '../../workouts/domain/workout_models.dart';
import '../../workouts/domain/workout_repositories.dart';
import 'home_dashboard.dart';

sealed class HomeDashboardLoadResult {
  const HomeDashboardLoadResult();
}

final class HomeDashboardLoaded extends HomeDashboardLoadResult {
  const HomeDashboardLoaded(this.summary);
  final HomeDashboardDailySummary summary;
}

final class HomeDashboardLoadFailure extends HomeDashboardLoadResult {
  const HomeDashboardLoadFailure(this.reason);
  final HomeDashboardLoadFailureReason reason;
}

final class HomeDashboardSuperseded extends HomeDashboardLoadResult {
  const HomeDashboardSuperseded();
}

sealed class HomeDashboardWeeklyLoadResult {
  const HomeDashboardWeeklyLoadResult();
}

final class HomeDashboardWeeklyLoaded extends HomeDashboardWeeklyLoadResult {
  const HomeDashboardWeeklyLoaded(this.summary);
  final HomeDashboardWeeklySummary summary;
}

final class HomeDashboardWeeklyFailure extends HomeDashboardWeeklyLoadResult {
  const HomeDashboardWeeklyFailure(this.reason);
  final HomeDashboardLoadFailureReason reason;
}

final class HomeDashboardWeeklySuperseded
    extends HomeDashboardWeeklyLoadResult {
  const HomeDashboardWeeklySuperseded();
}

enum HomeDashboardLoadFailureReason { invalidDate, unauthenticated, unexpected }

/// Composes existing owner-scoped feature repositories without accepting an
/// owner ID for data access. The callback is only an identity guard against
/// stale results; every feature repository remains the authorization boundary.
final class HomeDashboardRepository {
  HomeDashboardRepository({
    required this.currentUserId,
    this.workouts,
    this.workoutAnalytics,
    this.cardio,
    this.meals,
    this.nutritionGoals,
    this.hydrationEntries,
    this.hydrationGoals,
    this.steps,
    this.weight,
    this.fitnessTargets,
    this.authenticatedUserChanges,
    this.clock,
  }) : _knownOwner = currentUserId() {
    _ownerSubscription = authenticatedUserChanges?.listen(
      _handleAuthenticatedUserChanged,
    );
  }

  final String? Function() currentUserId;
  final WorkoutHistoryRepository? workouts;
  final WorkoutAnalyticsRepository? workoutAnalytics;
  final CardioActivityRepository? cardio;
  final MealRepository? meals;
  final NutritionGoalsRepository? nutritionGoals;
  final HydrationEntryRepository? hydrationEntries;
  final HydrationGoalRepository? hydrationGoals;
  final DailyStepsRepository? steps;
  final WeightRepositories? weight;
  final FitnessTargetsRepository? fitnessTargets;
  final Stream<String?>? authenticatedUserChanges;
  final DateTime Function()? clock;
  StreamSubscription<String?>? _ownerSubscription;
  String? _knownOwner;

  WorkoutAnalyticsRepository? get _analyticsRepository {
    final explicit = workoutAnalytics;
    if (explicit != null) return explicit;
    final history = workouts;
    return history is WorkoutAnalyticsRepository
        ? history as WorkoutAnalyticsRepository
        : null;
  }

  int _generation = 0;
  int _weeklyGeneration = 0;
  Future<HydrationResult<HydrationGoal?>>? _hydrationGoalRead;
  Future<DailyStepsResult<StepGoal?>>? _stepsGoalRead;
  String? _hydrationGoalReadOwner;
  String? _stepsGoalReadOwner;

  static bool _sameOwner(String? left, String? right) {
    if (left == null && right == null) return true;
    if (left == null || right == null) return false;
    return left.toLowerCase() == right.toLowerCase();
  }

  void _handleAuthenticatedUserChanged(String? owner) {
    if (_sameOwner(owner, _knownOwner)) return;
    _knownOwner = owner;
    invalidate();
  }

  void invalidate() {
    _generation++;
    _weeklyGeneration++;
  }

  void dispose() {
    invalidate();
    unawaited(_ownerSubscription?.cancel());
    _ownerSubscription = null;
  }

  Future<HydrationResult<HydrationGoal?>> _readHydrationGoal() async {
    final owner = currentUserId();
    final pending =
        _hydrationGoalRead != null && _hydrationGoalReadOwner == owner
        ? _hydrationGoalRead!
        : Future.sync(
            () =>
                hydrationGoals?.getCurrent() ??
                Future.value(const HydrationSuccess<HydrationGoal?>(null)),
          );
    _hydrationGoalRead = pending;
    _hydrationGoalReadOwner = owner;
    try {
      return await pending;
    } finally {
      if (identical(_hydrationGoalRead, pending)) {
        _hydrationGoalRead = null;
        _hydrationGoalReadOwner = null;
      }
    }
  }

  Future<DailyStepsResult<StepGoal?>> _readStepsGoal() async {
    final owner = currentUserId();
    final pending = _stepsGoalRead != null && _stepsGoalReadOwner == owner
        ? _stepsGoalRead!
        : Future.sync(
            () =>
                steps?.getGoal() ??
                Future.value(const DailyStepsSuccess<StepGoal?>(null)),
          );
    _stepsGoalRead = pending;
    _stepsGoalReadOwner = owner;
    try {
      return await pending;
    } finally {
      if (identical(_stepsGoalRead, pending)) {
        _stepsGoalRead = null;
        _stepsGoalReadOwner = null;
      }
    }
  }

  Future<HomeDashboardLoadResult> loadDaily(DateTime selectedDate) async {
    late final DateTime date;
    try {
      date = stepsCalendarDate(selectedDate);
    } on Exception {
      return const HomeDashboardLoadFailure(
        HomeDashboardLoadFailureReason.invalidDate,
      );
    }
    if (date.isAfter(todayCalendarDate(now: (clock ?? DateTime.now)()))) {
      return const HomeDashboardLoadFailure(
        HomeDashboardLoadFailureReason.invalidDate,
      );
    }
    final request = ++_generation;
    final owner = currentUserId();
    _knownOwner = owner;
    if (owner == null) {
      return HomeDashboardLoaded(
        _unavailableDailySummary(
          date,
          HomeDashboardUnavailableReason.unauthenticated,
        ),
      );
    }
    final localStart = DateTime(date.year, date.month, date.day);
    final nextLocalStart = DateTime(date.year, date.month, date.day + 1);
    final localEndInclusive = nextLocalStart.subtract(
      const Duration(microseconds: 1),
    );

    final results = await Future.wait<Object?>([
      _loadWorkouts(localStart, localEndInclusive, nextLocalStart),
      _loadNutrition(date),
      _loadHydration(date),
      _loadSteps(date),
      _loadWeight(),
      _loadFitnessTargets(),
    ]);
    if (request != _generation || owner != currentUserId()) {
      return const HomeDashboardSuperseded();
    }
    return HomeDashboardLoaded(
      HomeDashboardDailySummary(
        date: date,
        workouts:
            results[0] as HomeDashboardSection<HomeDashboardWorkoutSummary>,
        nutrition:
            results[1] as HomeDashboardSection<HomeDashboardNutritionSummary>,
        hydration:
            results[2] as HomeDashboardSection<HomeDashboardHydrationSummary>,
        steps: results[3] as HomeDashboardSection<HomeDashboardStepsSummary>,
        weight: results[4] as HomeDashboardSection<HomeDashboardWeightSummary>,
        fitnessTargets: results[5] as HomeDashboardSection<FitnessTargets?>,
      ),
    );
  }

  /// One bounded week window per source. Entries at the API page cap keep the
  /// known data usable and mark the summary partial rather than implying total coverage.
  Future<HomeDashboardWeeklyLoadResult> loadWeekly(
    DateTime selectedDate,
  ) async {
    late final ({DateTime from, DateTime through}) bounds;
    try {
      bounds = homeDashboardWeekBounds(
        selectedDate,
        now: (clock ?? DateTime.now)(),
      );
    } on ArgumentError {
      return const HomeDashboardWeeklyFailure(
        HomeDashboardLoadFailureReason.invalidDate,
      );
    }
    final request = ++_weeklyGeneration;
    final owner = currentUserId();
    _knownOwner = owner;
    if (owner == null) {
      return const HomeDashboardWeeklyFailure(
        HomeDashboardLoadFailureReason.unauthenticated,
      );
    }
    final localStart = DateTime(
      bounds.from.year,
      bounds.from.month,
      bounds.from.day,
    );
    final localEndExclusive = DateTime(
      bounds.through.year,
      bounds.through.month,
      bounds.through.day + 1,
    );
    final endInclusive = localEndExclusive.subtract(
      const Duration(microseconds: 1),
    );
    final analyticsRepository = _analyticsRepository;
    final results = await Future.wait<Object?>([
      _readWeeklyPages<WorkoutSession>(
        fetch: (before) => _asObject(
          () => workouts?.history(
            status: WorkoutSessionStatus.completed,
            from: localStart,
            through: endInclusive,
            before: before,
            limit: 100,
          ),
        ),
        extract: (raw) =>
            raw is WorkoutSuccess<List<WorkoutSession>> ? raw.value : null,
        id: (row) => row.id,
        compare: (a, b) => _compareTuple(a.startedAt, a.id, b.startedAt, b.id),
      ),
      _readWeeklyPages<CardioActivity>(
        fetch: (before) => _asObject(
          () => cardio?.list(
            from: localStart,
            through: localEndExclusive,
            before: before,
            limit: 100,
          ),
        ),
        extract: (raw) =>
            raw is CardioSuccess<List<CardioActivity>> ? raw.value : null,
        id: (row) => row.id,
        compare: (a, b) =>
            _compareTuple(a.activityAt, a.id, b.activityAt, b.id),
      ),
      _readWeeklyPages<MealEntry>(
        fetch: (before) => _asObject(
          () => meals?.listHistory(
            from: bounds.from,
            through: bounds.through,
            before: before,
            limit: 100,
          ),
        ),
        extract: (raw) =>
            raw is MealRepositorySuccess<List<MealEntry>> ? raw.value : null,
        id: (row) => row.id,
        compare: (a, b) => _compareMeal(a, b),
      ),
      _readWeeklyPages<HydrationEntry>(
        fetch: (before) => _asObject(
          () => hydrationEntries?.listHistory(
            from: bounds.from,
            through: bounds.through,
            beforeDate: before?.consumedDate,
            beforeId: before?.id,
            limit: 100,
          ),
        ),
        extract: (raw) =>
            raw is HydrationSuccess<List<HydrationEntry>> ? raw.value : null,
        id: (row) => row.id,
        compare: (a, b) =>
            _compareTuple(a.consumedDate, a.id, b.consumedDate, b.id),
      ),
      _readWeeklyPages<DailyStepRecord>(
        fetch: (before) => _asObject(
          () => steps?.list(
            from: bounds.from,
            through: bounds.through,
            beforeDate: before?.calendarDate,
            limit: 100,
          ),
        ),
        extract: (raw) =>
            raw is DailyStepsSuccess<List<DailyStepRecord>> ? raw.value : null,
        id: (row) => row.id,
        compare: (a, b) => a.calendarDate.compareTo(b.calendarDate),
      ),
      _readWeeklyPages<WeightRecord>(
        fetch: (before) => _asObject(
          () => weight?.records.listHistory(
            from: bounds.from,
            through: bounds.through,
            beforeDate: before?.measuredOn,
            beforeId: before?.id,
            limit: 100,
          ),
        ),
        extract: (raw) =>
            raw is WeightSuccess<List<WeightRecord>> ? raw.value : null,
        id: (row) => row.id,
        compare: (a, b) =>
            _compareTuple(a.measuredOn, a.id, b.measuredOn, b.id),
      ),
      _asObject(_readHydrationGoal),
      _asObject(_readStepsGoal),
      _asObject(
        () => analyticsRepository?.analytics(
          from: localStart,
          through: localEndExclusive,
        ),
      ),
    ]);
    if (request != _weeklyGeneration || owner != currentUserId()) {
      return const HomeDashboardWeeklySuperseded();
    }
    final sessions = results[0] as _WeeklyRows<WorkoutSession>;
    final cardioResult = results[1] as _WeeklyRows<CardioActivity>;
    final mealResult = results[2] as _WeeklyRows<MealEntry>;
    final hydrationResult = results[3] as _WeeklyRows<HydrationEntry>;
    final stepResult = results[4] as _WeeklyRows<DailyStepRecord>;
    final weightResult = results[5] as _WeeklyRows<WeightRecord>;
    final hydrationGoalResult = results[6] as HydrationResult<HydrationGoal?>?;
    final stepGoalResult = results[7] as DailyStepsResult<StepGoal?>?;
    final workoutAnalyticsResult =
        results[8] as WorkoutResult<WorkoutAnalyticsData>?;
    final validSessions =
        sessions.available &&
        sessions.rows.every((r) {
          final local = r.startedAt.toLocal();
          return r.ownerId == owner &&
              r.status == WorkoutSessionStatus.completed &&
              !local.isBefore(localStart) &&
              local.isBefore(localEndExclusive);
        });
    final rawAnalyticsData =
        workoutAnalyticsResult is WorkoutSuccess<WorkoutAnalyticsData>
        ? workoutAnalyticsResult.value
        : null;
    final validAnalyticsData =
        analyticsRepository != null &&
            rawAnalyticsData != null &&
            rawAnalyticsData.records.every(
              (record) => record.session.ownerId == owner,
            )
        ? rawAnalyticsData
        : null;
    final workoutExercisesPartial =
        (analyticsRepository != null &&
            (validAnalyticsData == null || validAnalyticsData.isPartial)) ||
        (analyticsRepository == null &&
            validSessions &&
            sessions.rows.isNotEmpty);
    final validCardio =
        cardioResult.available &&
        cardioResult.rows.every(
          (r) =>
              r.ownerUserId == owner &&
              !r.activityAt.isBefore(localStart.toUtc()) &&
              r.activityAt.isBefore(localEndExclusive.toUtc()),
        );
    final validMeals =
        mealResult.available &&
        mealResult.rows.every(
          (r) =>
              r.ownerUserId == owner &&
              !r.calendarDate.isBefore(bounds.from) &&
              !r.calendarDate.isAfter(bounds.through),
        );
    final validHydration =
        hydrationResult.available &&
        hydrationResult.rows.every(
          (r) =>
              r.userId == owner &&
              !r.consumedDate.isBefore(bounds.from) &&
              !r.consumedDate.isAfter(bounds.through),
        );
    final validSteps =
        stepResult.available &&
        stepResult.rows.every(
          (r) =>
              r.ownerUserId == owner &&
              !r.calendarDate.isBefore(bounds.from) &&
              !r.calendarDate.isAfter(bounds.through),
        ) &&
        stepResult.rows.map((row) => row.calendarDate).toSet().length ==
            stepResult.rows.length;
    final validWeights =
        weightResult.available &&
        weightResult.rows.every(
          (r) =>
              r.ownerUserId == owner &&
              !r.measuredOn.isBefore(bounds.from) &&
              !r.measuredOn.isAfter(bounds.through),
        );
    final validHydrationGoal =
        hydrationGoals != null &&
        hydrationGoalResult is HydrationSuccess<HydrationGoal?> &&
        (hydrationGoalResult.value == null ||
            hydrationGoalResult.value!.userId == owner);
    final validStepGoal =
        steps != null &&
        stepGoalResult is DailyStepsSuccess<StepGoal?> &&
        (stepGoalResult.value == null || stepGoalResult.value!.userId == owner);
    final days = <HomeDashboardWeeklyDay>[];
    for (
      var day = bounds.from;
      !day.isAfter(bounds.through);
      day = day.add(const Duration(days: 1))
    ) {
      final sessionsForDay = validSessions
          ? sessions.rows
                .where(
                  (r) =>
                      r.startedAt.toLocal().year == day.year &&
                      r.startedAt.toLocal().month == day.month &&
                      r.startedAt.toLocal().day == day.day,
                )
                .toList()
          : null;
      final cardioForDay = validCardio
          ? cardioResult.rows.where((r) {
              final local = r.activityAt.toLocal();
              return local.year == day.year &&
                  local.month == day.month &&
                  local.day == day.day;
            }).toList()
          : null;
      final mealsForDay = validMeals
          ? mealResult.rows.where((r) => r.calendarDate == day).toList()
          : null;
      final waterForDay = validHydration
          ? hydrationResult.rows.where((r) => r.consumedDate == day).toList()
          : null;
      final stepForDay = validSteps
          ? stepResult.rows.where((r) => r.calendarDate == day).toList()
          : null;
      final weightForDay = validWeights
          ? weightResult.rows.where((r) => r.measuredOn == day).toList()
          : null;
      final distinctSessions = sessionsForDay?.map((r) => r.id).toSet().length;
      final distinctCardio = cardioForDay?.map((r) => r.id).toSet().length;
      final distinctMeals = mealsForDay?.toSet().length;
      final nutrition = mealsForDay == null
          ? null
          : DailyNutritionSummary.calculate(day, mealsForDay);
      final distinctWater = waterForDay?.map((r) => r.id).toSet().toList();
      final water = waterForDay == null
          ? null
          : hydrationResult.rows
                .where(
                  (r) => r.consumedDate == day && distinctWater!.contains(r.id),
                )
                .fold<int>(0, (sum, r) => sum + r.amountMl);
      final distanceRecords = cardioForDay
          ?.where((activity) => activity.distanceKm != null)
          .toList();
      final records = stepForDay;
      final weightRecords = weightForDay == null
          ? null
          : ([...weightForDay]
              ..sort((a, b) => a.createdAt.compareTo(b.createdAt)));
      final strengthDurations = sessionsForDay == null
          ? null
          : _strengthDurationTotals(sessionsForDay);
      final recordedCardioDurations = cardioForDay
          ?.map((activity) => activity.durationSeconds)
          .toList(growable: false);
      final knownDurations = [
        if (strengthDurations?.recordedSeconds != null)
          strengthDurations!.recordedSeconds!,
        ...?recordedCardioDurations,
      ];
      final dayLocalStart = DateTime(day.year, day.month, day.day);
      final nextDayLocalStart = DateTime(day.year, day.month, day.day + 1);
      final completedExercisesForDay = validAnalyticsData != null
          ? const WorkoutAnalyticsCalculator()
                .calculate(
                  validAnalyticsData.records,
                  periodStart: dayLocalStart,
                  periodEndExclusive: nextDayLocalStart,
                  allHistory: false,
                  isPartial: validAnalyticsData.isPartial,
                  now: nextDayLocalStart,
                )
                .completedExercises
          : (analyticsRepository == null &&
                    validSessions &&
                    sessionsForDay != null &&
                    sessionsForDay.isEmpty
                ? 0
                : null);
      days.add(
        HomeDashboardWeeklyDay(
          date: day,
          completedStrengthWorkouts: distinctSessions,
          completedStrengthExercises: completedExercisesForDay,
          cardioActivities: distinctCardio,
          workoutDurationSeconds: sessionsForDay == null || cardioForDay == null
              ? null
              : knownDurations.isEmpty
              ? null
              : knownDurations.fold<int>(0, (sum, seconds) => sum + seconds),
          strengthDurationSeconds: strengthDurations?.recordedSeconds,
          estimatedStrengthDurationSeconds: strengthDurations?.estimatedSeconds,
          cardioDurationSeconds:
              recordedCardioDurations == null || recordedCardioDurations.isEmpty
              ? null
              : recordedCardioDurations.fold<int>(
                  0,
                  (sum, seconds) => sum + seconds,
                ),
          cardioDistanceKm: distanceRecords == null || distanceRecords.isEmpty
              ? null
              : distanceRecords.fold<double>(
                  0,
                  (sum, activity) => sum + activity.distanceKm!,
                ),
          cardioDistanceRecordedActivities: distanceRecords?.length,
          consumedCaloriesKcal: nutrition?.entryCount == 0
              ? null
              : nutrition?.caloriesKcal,
          proteinG: nutrition?.entryCount == 0 ? null : nutrition?.proteinG,
          carbohydratesG: nutrition?.entryCount == 0
              ? null
              : nutrition?.carbohydratesG,
          fatG: nutrition?.entryCount == 0 ? null : nutrition?.fatG,
          nutritionEntries: mealsForDay == null ? null : distinctMeals,
          hydrationMl: water == 0 ? null : water,
          steps: records == null || records.isEmpty
              ? null
              : records.fold<int>(0, (sum, r) => sum + r.stepCount),
          weightMeasurements: weightRecords?.length,
          firstWeightKg: weightRecords == null || weightRecords.isEmpty
              ? null
              : weightRecords.first.weightKg,
          latestWeightKg: weightRecords == null || weightRecords.isEmpty
              ? null
              : weightRecords.last.weightKg,
          minimumWeightKg: weightRecords == null || weightRecords.isEmpty
              ? null
              : weightRecords
                    .map((r) => r.weightKg)
                    .reduce((a, b) => a < b ? a : b),
          maximumWeightKg: weightRecords == null || weightRecords.isEmpty
              ? null
              : weightRecords
                    .map((r) => r.weightKg)
                    .reduce((a, b) => a > b ? a : b),
        ),
      );
    }
    final hasFailure =
        !validSessions ||
        !validCardio ||
        !validMeals ||
        !validHydration ||
        !validSteps ||
        !validWeights ||
        !validHydrationGoal ||
        !validStepGoal ||
        sessions.partial ||
        workoutExercisesPartial ||
        cardioResult.partial ||
        mealResult.partial ||
        hydrationResult.partial ||
        stepResult.partial ||
        weightResult.partial;
    if (request != _weeklyGeneration || owner != currentUserId()) {
      return const HomeDashboardWeeklySuperseded();
    }
    return HomeDashboardWeeklyLoaded(
      HomeDashboardWeeklySummary(
        from: bounds.from,
        through: bounds.through,
        days: days,
        partial: hasFailure,
        hydrationGoalMl: validHydrationGoal
            ? hydrationGoalResult.value?.targetMl
            : null,
        stepsGoal: validStepGoal ? stepGoalResult.value?.dailyTarget : null,
        hydrationGoalAvailable: validHydrationGoal,
        stepsGoalAvailable: validStepGoal,
        workoutsAvailable: validSessions,
        cardioAvailable: validCardio,
        nutritionAvailable: validMeals,
        hydrationAvailable: validHydration,
        stepsAvailable: validSteps,
        weightAvailable: validWeights,
        workoutsPartial: sessions.partial || workoutExercisesPartial,
        cardioPartial: cardioResult.partial,
        nutritionPartial: mealResult.partial,
        hydrationPartial: hydrationResult.partial,
        stepsPartial: stepResult.partial,
        weightPartial: weightResult.partial,
      ),
    );
  }

  HomeDashboardDailySummary _unavailableDailySummary(
    DateTime date,
    HomeDashboardUnavailableReason reason,
  ) => HomeDashboardDailySummary(
    date: date,
    workouts: HomeDashboardUnavailable(reason),
    nutrition: HomeDashboardUnavailable(reason),
    hydration: HomeDashboardUnavailable(reason),
    steps: HomeDashboardUnavailable(reason),
    weight: HomeDashboardUnavailable(reason),
    fitnessTargets: HomeDashboardUnavailable(reason),
  );

  Future<HomeDashboardSection<HomeDashboardWorkoutSummary>> _loadWorkouts(
    DateTime from,
    DateTime throughInclusive,
    DateTime throughExclusive,
  ) async {
    final sessionsRepository = workouts;
    final analyticsRepository = _analyticsRepository;
    final cardioRepository = cardio;
    if (sessionsRepository == null &&
        analyticsRepository == null &&
        cardioRepository == null) {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      );
    }
    try {
      final results = await Future.wait<Object?>([
        if (sessionsRepository != null)
          sessionsRepository.history(
            status: WorkoutSessionStatus.completed,
            from: from,
            through: throughInclusive,
            limit: 100,
          )
        else
          Future<Object?>.value(),
        if (analyticsRepository != null)
          analyticsRepository.analytics(from: from, through: throughExclusive)
        else
          Future<Object?>.value(),
        if (cardioRepository != null)
          cardioRepository.analytics(from: from, through: throughExclusive)
        else
          Future<Object?>.value(),
      ]);
      final sessionResult = results[0] as WorkoutResult<List<WorkoutSession>>?;
      final analyticsResult =
          results[1] as WorkoutResult<WorkoutAnalyticsData>?;
      final cardioResult = results[2] as CardioResult<CardioAnalytics>?;
      HomeDashboardSection<int> strength;
      HomeDashboardSection<int> strengthExercises;
      HomeDashboardSection<int?> strengthDuration;
      HomeDashboardSection<int?> estimatedStrengthDuration;
      HomeDashboardSection<String?> recentStrengthWorkout;
      List<WorkoutSession>? loadedSessions;
      var sessionsPartial = false;
      final owner = currentUserId();
      if (sessionsRepository == null) {
        strength = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        );
        strengthDuration = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        );
        estimatedStrengthDuration = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        );
        recentStrengthWorkout = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        );
      } else if (sessionResult is WorkoutFailure<List<WorkoutSession>>) {
        final reason = _workoutReason(sessionResult.kind);
        strength = HomeDashboardUnavailable(reason);
        strengthDuration = HomeDashboardUnavailable(reason);
        estimatedStrengthDuration = HomeDashboardUnavailable(reason);
        recentStrengthWorkout = HomeDashboardUnavailable(reason);
      } else {
        final sessions =
            (sessionResult as WorkoutSuccess<List<WorkoutSession>>).value;
        if (sessions.any(
          (session) =>
              session.status != WorkoutSessionStatus.completed ||
              session.ownerId != owner,
        )) {
          strength = const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.ownershipMismatch,
          );
          strengthDuration = const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.ownershipMismatch,
          );
          estimatedStrengthDuration = const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.ownershipMismatch,
          );
          recentStrengthWorkout = const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.ownershipMismatch,
          );
        } else {
          loadedSessions = sessions;
          final latest = sessions.isEmpty
              ? null
              : sessions.reduce(
                  (left, right) =>
                      left.startedAt.isAfter(right.startedAt) ? left : right,
                );
          sessionsPartial = sessions.length == 100;
          strength = HomeDashboardAvailable<int>(
            sessions.length,
            partial: sessionsPartial,
          );
          final durationTotals = _strengthDurationTotals(sessions);
          strengthDuration = HomeDashboardAvailable<int?>(
            durationTotals.recordedSeconds,
          );
          estimatedStrengthDuration = HomeDashboardAvailable<int?>(
            durationTotals.estimatedSeconds,
          );
          recentStrengthWorkout = HomeDashboardAvailable<String?>(
            latest?.name,
            partial: sessionsPartial,
          );
        }
      }
      if (analyticsRepository != null) {
        if (analyticsResult is WorkoutFailure<WorkoutAnalyticsData>) {
          strengthExercises = HomeDashboardUnavailable(
            _workoutReason(analyticsResult.kind),
          );
        } else {
          final analyticsData =
              (analyticsResult as WorkoutSuccess<WorkoutAnalyticsData>).value;
          if (analyticsData.records.any(
            (record) => record.session.ownerId != owner,
          )) {
            strengthExercises = const HomeDashboardUnavailable(
              HomeDashboardUnavailableReason.ownershipMismatch,
            );
          } else {
            final summary = const WorkoutAnalyticsCalculator().calculate(
              analyticsData.records,
              periodStart: from,
              periodEndExclusive: throughExclusive,
              allHistory: false,
              isPartial: analyticsData.isPartial,
              now: throughExclusive,
            );
            strengthExercises = HomeDashboardAvailable<int>(
              summary.completedExercises,
              partial: analyticsData.isPartial || sessionsPartial,
            );
          }
        }
      } else if (sessionsRepository == null) {
        strengthExercises = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        );
      } else if (sessionResult is WorkoutFailure<List<WorkoutSession>>) {
        strengthExercises = HomeDashboardUnavailable(
          _workoutReason(sessionResult.kind),
        );
      } else if (loadedSessions == null) {
        strengthExercises = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.ownershipMismatch,
        );
      } else if (loadedSessions.isEmpty) {
        strengthExercises = HomeDashboardAvailable<int>(
          0,
          partial: sessionsPartial,
        );
      } else {
        strengthExercises = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        );
      }
      HomeDashboardSection<CardioAnalytics> cardioSection;
      if (cardioRepository == null) {
        cardioSection = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        );
      } else if (cardioResult is CardioFailure<CardioAnalytics>) {
        cardioSection = HomeDashboardUnavailable(
          _cardioReason(cardioResult.kind),
        );
      } else {
        cardioSection = HomeDashboardAvailable(
          (cardioResult as CardioSuccess<CardioAnalytics>).value,
        );
      }
      return HomeDashboardAvailable(
        HomeDashboardWorkoutSummary(
          completedStrengthSessions: strength,
          completedStrengthExercises: strengthExercises,
          completedStrengthDurationSeconds: strengthDuration,
          estimatedStrengthDurationSeconds: estimatedStrengthDuration,
          recentStrengthWorkoutName: recentStrengthWorkout,
          cardio: cardioSection,
        ),
        partial:
            !strength.isAvailable ||
            strength.isPartial ||
            !strengthExercises.isAvailable ||
            strengthExercises.isPartial ||
            !strengthDuration.isAvailable ||
            strengthDuration.isPartial ||
            !estimatedStrengthDuration.isAvailable ||
            estimatedStrengthDuration.isPartial ||
            !recentStrengthWorkout.isAvailable ||
            recentStrengthWorkout.isPartial ||
            !cardioSection.isAvailable ||
            cardioSection.isPartial,
      );
    } on Object {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unexpected,
      );
    }
  }

  Future<HomeDashboardSection<HomeDashboardNutritionSummary>> _loadNutrition(
    DateTime date,
  ) async {
    final mealRepository = meals;
    if (mealRepository == null) {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      );
    }
    try {
      final results = await Future.wait<Object?>([
        mealRepository.listForDate(date, limit: 200),
        nutritionGoals?.loadCurrent() ??
            Future.value(const NutritionGoalsSuccess<NutritionGoals?>(null)),
      ]);
      final mealResult = results[0] as MealRepositoryResult<List<MealEntry>>;
      final goalResult = results[1] as NutritionGoalsResult<NutritionGoals?>;
      if (mealResult is MealRepositoryFailure<List<MealEntry>>) {
        return HomeDashboardUnavailable(_mealReason(mealResult.kind));
      }
      final entries =
          (mealResult as MealRepositorySuccess<List<MealEntry>>).value;
      final owner = currentUserId();
      if (entries.any(
        (entry) => entry.calendarDate != date || entry.ownerUserId != owner,
      )) {
        return const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.invalidData,
        );
      }
      final goalSection = nutritionGoals == null
          ? const HomeDashboardUnavailable<NutritionGoals?>(
              HomeDashboardUnavailableReason.notConfigured,
            )
          : switch (goalResult) {
              NutritionGoalsSuccess<NutritionGoals?>(value: final value) =>
                value != null && value.userId != owner
                    ? const HomeDashboardUnavailable<NutritionGoals?>(
                        HomeDashboardUnavailableReason.ownershipMismatch,
                      )
                    : HomeDashboardAvailable<NutritionGoals?>(value),
              NutritionGoalsFailure<NutritionGoals?>(:final kind) =>
                HomeDashboardUnavailable<NutritionGoals?>(
                  _nutritionGoalReason(kind),
                ),
            };
      return HomeDashboardAvailable(
        HomeDashboardNutritionSummary(
          intake: DailyNutritionSummary.calculate(date, entries),
          goals: goalSection,
        ),
        partial: entries.length == 200 || !goalSection.isAvailable,
      );
    } on Object {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unexpected,
      );
    }
  }

  Future<HomeDashboardSection<HomeDashboardHydrationSummary>> _loadHydration(
    DateTime date,
  ) async {
    final entries = hydrationEntries;
    if (entries == null) {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      );
    }
    try {
      final results = await Future.wait<Object?>([
        entries.totalForDate(date),
        _readHydrationGoal(),
      ]);
      final total = results[0] as HydrationResult<int>;
      final goal = results[1] as HydrationResult<HydrationGoal?>;
      if (total is HydrationFailure<int>) {
        return HomeDashboardUnavailable(_hydrationReason(total.kind));
      }
      final owner = currentUserId();
      final goalSection = hydrationGoals == null
          ? const HomeDashboardUnavailable<HydrationGoal?>(
              HomeDashboardUnavailableReason.notConfigured,
            )
          : switch (goal) {
              HydrationSuccess<HydrationGoal?>(:final value) =>
                value != null && value.userId != owner
                    ? const HomeDashboardUnavailable<HydrationGoal?>(
                        HomeDashboardUnavailableReason.ownershipMismatch,
                      )
                    : HomeDashboardAvailable<HydrationGoal?>(value),
              HydrationFailure<HydrationGoal?>(:final kind) =>
                HomeDashboardUnavailable<HydrationGoal?>(
                  _hydrationReason(kind),
                ),
            };
      return HomeDashboardAvailable(
        HomeDashboardHydrationSummary(
          consumedMl: (total as HydrationSuccess<int>).value,
          goal: goalSection,
        ),
        partial: !goalSection.isAvailable,
      );
    } on Object {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unexpected,
      );
    }
  }

  Future<HomeDashboardSection<HomeDashboardStepsSummary>> _loadSteps(
    DateTime date,
  ) async {
    final repository = steps;
    if (repository == null) {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      );
    }
    try {
      final results = await Future.wait<Object?>([
        repository.getForDate(date),
        _readStepsGoal(),
      ]);
      final record = results[0] as DailyStepsResult<DailyStepRecord?>;
      final goal = results[1] as DailyStepsResult<StepGoal?>;
      if (record is DailyStepsFailure<DailyStepRecord?>) {
        return HomeDashboardUnavailable(_stepsReason(record.kind));
      }
      final value = (record as DailyStepsSuccess<DailyStepRecord?>).value;
      final owner = currentUserId();
      final savedGoal = goal is DailyStepsSuccess<StepGoal?>
          ? goal.value
          : null;
      if ((value != null &&
              (value.calendarDate != date || value.ownerUserId != owner)) ||
          (savedGoal != null && savedGoal.userId != owner)) {
        return const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.ownershipMismatch,
        );
      }
      final goalSection = switch (goal) {
        DailyStepsSuccess<StepGoal?>(:final value) =>
          value != null && value.userId != owner
              ? const HomeDashboardUnavailable<StepGoal?>(
                  HomeDashboardUnavailableReason.ownershipMismatch,
                )
              : HomeDashboardAvailable<StepGoal?>(value),
        DailyStepsFailure<StepGoal?>(:final kind) =>
          HomeDashboardUnavailable<StepGoal?>(_stepsReason(kind)),
      };
      return HomeDashboardAvailable(
        HomeDashboardStepsSummary(record: value, goal: goalSection),
        partial: !goalSection.isAvailable,
      );
    } on Object {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unexpected,
      );
    }
  }

  Future<HomeDashboardSection<HomeDashboardWeightSummary>> _loadWeight() async {
    final repositories = weight;
    if (repositories == null) {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      );
    }
    try {
      final results = await Future.wait<Object>([
        repositories.records.getLatest(),
        repositories.goals.getCurrent(),
      ]);
      final record = results[0] as WeightResult<WeightRecord?>;
      final goal = results[1] as WeightResult<WeightGoal?>;
      if (record is WeightFailure<WeightRecord?>) {
        return HomeDashboardUnavailable(_weightReason(record.kind));
      }
      final latest = (record as WeightSuccess<WeightRecord?>).value;
      if (latest != null && latest.ownerUserId != currentUserId()) {
        return const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.ownershipMismatch,
        );
      }
      final goalSection = switch (goal) {
        WeightSuccess<WeightGoal?>(:final value) =>
          value != null && value.ownerUserId != currentUserId()
              ? const HomeDashboardUnavailable<WeightGoal?>(
                  HomeDashboardUnavailableReason.ownershipMismatch,
                )
              : HomeDashboardAvailable<WeightGoal?>(value),
        WeightFailure<WeightGoal?>(:final kind) =>
          HomeDashboardUnavailable<WeightGoal?>(_weightReason(kind)),
      };
      return HomeDashboardAvailable(
        HomeDashboardWeightSummary(latest: latest, goal: goalSection),
        partial: !goalSection.isAvailable,
      );
    } on Object {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unexpected,
      );
    }
  }

  Future<HomeDashboardSection<FitnessTargets?>> _loadFitnessTargets() async {
    final repository = fitnessTargets;
    if (repository == null) {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.notConfigured,
      );
    }
    try {
      final result = await repository.loadCurrentFitnessTargets();
      return switch (result) {
        ProfileDataSuccess<FitnessTargets?>(:final value) =>
          value != null && value.userId != currentUserId()
              ? const HomeDashboardUnavailable<FitnessTargets?>(
                  HomeDashboardUnavailableReason.ownershipMismatch,
                )
              : HomeDashboardAvailable<FitnessTargets?>(value),
        ProfileDataFailure<FitnessTargets?>(:final kind) =>
          HomeDashboardUnavailable<FitnessTargets?>(_profileReason(kind)),
      };
    } on Object {
      return const HomeDashboardUnavailable(
        HomeDashboardUnavailableReason.unexpected,
      );
    }
  }
}

DateTime todayCalendarDate({DateTime? now}) {
  final local = now ?? DateTime.now();
  return stepsCalendarDate(local);
}

({DateTime from, DateTime through}) homeDashboardWeekBounds(
  DateTime selectedDate, {
  DateTime? now,
}) {
  final selected = stepsCalendarDate(selectedDate);
  final today = todayCalendarDate(now: now);
  if (selected.isAfter(today)) {
    throw ArgumentError('A dashboard week cannot be selected in the future.');
  }
  final monday = selected.subtract(Duration(days: selected.weekday - 1));
  final sunday = monday.add(const Duration(days: 6));
  return (from: monday, through: sunday.isAfter(today) ? today : sunday);
}

HomeDashboardUnavailableReason _workoutReason(
  WorkoutFailureKind kind,
) => switch (kind) {
  WorkoutFailureKind.unauthenticated =>
    HomeDashboardUnavailableReason.unauthenticated,
  WorkoutFailureKind.permissionDenied =>
    HomeDashboardUnavailableReason.permissionDenied,
  WorkoutFailureKind.ownershipMismatch =>
    HomeDashboardUnavailableReason.ownershipMismatch,
  WorkoutFailureKind.invalidData => HomeDashboardUnavailableReason.invalidData,
  WorkoutFailureKind.referenceConflict ||
  WorkoutFailureKind.conflict => HomeDashboardUnavailableReason.conflict,
  WorkoutFailureKind.notFound ||
  WorkoutFailureKind.unavailable => HomeDashboardUnavailableReason.unavailable,
  WorkoutFailureKind.unexpected => HomeDashboardUnavailableReason.unexpected,
};

HomeDashboardUnavailableReason _cardioReason(CardioFailureKind kind) =>
    switch (kind) {
      CardioFailureKind.unauthenticated =>
        HomeDashboardUnavailableReason.unauthenticated,
      CardioFailureKind.permissionDenied =>
        HomeDashboardUnavailableReason.permissionDenied,
      CardioFailureKind.ownershipMismatch =>
        HomeDashboardUnavailableReason.ownershipMismatch,
      CardioFailureKind.invalidData =>
        HomeDashboardUnavailableReason.invalidData,
      CardioFailureKind.conflict => HomeDashboardUnavailableReason.conflict,
      CardioFailureKind.notFound || CardioFailureKind.unavailable =>
        HomeDashboardUnavailableReason.unavailable,
      CardioFailureKind.unexpected => HomeDashboardUnavailableReason.unexpected,
    };

HomeDashboardUnavailableReason _mealReason(
  MealRepositoryFailureKind kind,
) => switch (kind) {
  MealRepositoryFailureKind.unauthenticated =>
    HomeDashboardUnavailableReason.unauthenticated,
  MealRepositoryFailureKind.permissionDenied =>
    HomeDashboardUnavailableReason.permissionDenied,
  MealRepositoryFailureKind.ownershipMismatch =>
    HomeDashboardUnavailableReason.ownershipMismatch,
  MealRepositoryFailureKind.invalidData =>
    HomeDashboardUnavailableReason.invalidData,
  MealRepositoryFailureKind.conflict => HomeDashboardUnavailableReason.conflict,
  MealRepositoryFailureKind.notFound || MealRepositoryFailureKind.unavailable =>
    HomeDashboardUnavailableReason.unavailable,
  MealRepositoryFailureKind.unexpected =>
    HomeDashboardUnavailableReason.unexpected,
};

HomeDashboardUnavailableReason _nutritionGoalReason(
  NutritionGoalsFailureKind kind,
) => switch (kind) {
  NutritionGoalsFailureKind.unauthenticated =>
    HomeDashboardUnavailableReason.unauthenticated,
  NutritionGoalsFailureKind.permissionDenied =>
    HomeDashboardUnavailableReason.permissionDenied,
  NutritionGoalsFailureKind.ownershipMismatch =>
    HomeDashboardUnavailableReason.ownershipMismatch,
  NutritionGoalsFailureKind.invalidData =>
    HomeDashboardUnavailableReason.invalidData,
  NutritionGoalsFailureKind.conflict => HomeDashboardUnavailableReason.conflict,
  NutritionGoalsFailureKind.unavailable =>
    HomeDashboardUnavailableReason.unavailable,
  NutritionGoalsFailureKind.unexpected =>
    HomeDashboardUnavailableReason.unexpected,
};

HomeDashboardUnavailableReason _hydrationReason(HydrationFailureKind kind) =>
    switch (kind) {
      HydrationFailureKind.unauthenticated =>
        HomeDashboardUnavailableReason.unauthenticated,
      HydrationFailureKind.permissionDenied =>
        HomeDashboardUnavailableReason.permissionDenied,
      HydrationFailureKind.ownershipMismatch =>
        HomeDashboardUnavailableReason.ownershipMismatch,
      HydrationFailureKind.invalidData =>
        HomeDashboardUnavailableReason.invalidData,
      HydrationFailureKind.conflict => HomeDashboardUnavailableReason.conflict,
      HydrationFailureKind.notFound || HydrationFailureKind.unavailable =>
        HomeDashboardUnavailableReason.unavailable,
      HydrationFailureKind.unexpected =>
        HomeDashboardUnavailableReason.unexpected,
    };

HomeDashboardUnavailableReason _stepsReason(DailyStepsFailureKind kind) =>
    switch (kind) {
      DailyStepsFailureKind.unauthenticated =>
        HomeDashboardUnavailableReason.unauthenticated,
      DailyStepsFailureKind.permissionDenied =>
        HomeDashboardUnavailableReason.permissionDenied,
      DailyStepsFailureKind.ownershipMismatch =>
        HomeDashboardUnavailableReason.ownershipMismatch,
      DailyStepsFailureKind.invalidData =>
        HomeDashboardUnavailableReason.invalidData,
      DailyStepsFailureKind.conflict => HomeDashboardUnavailableReason.conflict,
      DailyStepsFailureKind.notFound || DailyStepsFailureKind.unavailable =>
        HomeDashboardUnavailableReason.unavailable,
      DailyStepsFailureKind.unexpected =>
        HomeDashboardUnavailableReason.unexpected,
    };

HomeDashboardUnavailableReason _weightReason(WeightFailureKind kind) =>
    switch (kind) {
      WeightFailureKind.unauthenticated =>
        HomeDashboardUnavailableReason.unauthenticated,
      WeightFailureKind.permissionDenied =>
        HomeDashboardUnavailableReason.permissionDenied,
      WeightFailureKind.ownershipMismatch =>
        HomeDashboardUnavailableReason.ownershipMismatch,
      WeightFailureKind.invalidData =>
        HomeDashboardUnavailableReason.invalidData,
      WeightFailureKind.conflict => HomeDashboardUnavailableReason.conflict,
      WeightFailureKind.notFound || WeightFailureKind.unavailable =>
        HomeDashboardUnavailableReason.unavailable,
      WeightFailureKind.unexpected => HomeDashboardUnavailableReason.unexpected,
    };

HomeDashboardUnavailableReason _profileReason(
  ProfileFailureKind kind,
) => switch (kind) {
  ProfileFailureKind.unauthenticated =>
    HomeDashboardUnavailableReason.unauthenticated,
  ProfileFailureKind.permissionDenied =>
    HomeDashboardUnavailableReason.permissionDenied,
  ProfileFailureKind.ownershipMismatch =>
    HomeDashboardUnavailableReason.ownershipMismatch,
  ProfileFailureKind.invalidData => HomeDashboardUnavailableReason.invalidData,
  ProfileFailureKind.conflict => HomeDashboardUnavailableReason.conflict,
  ProfileFailureKind.unavailable => HomeDashboardUnavailableReason.unavailable,
  ProfileFailureKind.unexpected => HomeDashboardUnavailableReason.unexpected,
};

Future<Object?> _asObject<T>(Future<T>? Function() load) async {
  try {
    final future = load();
    if (future == null) return null;
    return await future;
  } on Object {
    return null;
  }
}

final class _WeeklyRows<T> {
  const _WeeklyRows(
    this.rows, {
    required this.available,
    required this.partial,
  });
  final List<T> rows;
  final bool available;
  final bool partial;
}

Future<_WeeklyRows<T>> _readWeeklyPages<T>({
  required Future<Object?> Function(T? cursor) fetch,
  required List<T>? Function(Object? result) extract,
  required String Function(T row) id,
  required int Function(T left, T right) compare,
}) async {
  const pageSize = 100;
  const maxPages = 5;
  final rows = <T>[];
  final seenIds = <String>{};
  T? cursor;
  var available = false;
  for (var pageNumber = 0; pageNumber < maxPages; pageNumber++) {
    Object? raw;
    try {
      raw = await fetch(cursor);
    } on Object {
      return _WeeklyRows(
        List.unmodifiable(rows),
        available: available,
        partial: true,
      );
    }
    final page = extract(raw);
    if (page == null) {
      return _WeeklyRows(
        List.unmodifiable(rows),
        available: available,
        partial: true,
      );
    }
    available = true;
    for (var index = 1; index < page.length; index++) {
      if (compare(page[index - 1], page[index]) < 0) {
        return _WeeklyRows(
          List.unmodifiable(rows),
          available: false,
          partial: true,
        );
      }
    }
    if (cursor != null && page.isNotEmpty && compare(cursor, page.first) <= 0) {
      return _WeeklyRows(
        List.unmodifiable(rows),
        available: false,
        partial: true,
      );
    }
    for (final row in page) {
      if (seenIds.add(id(row))) rows.add(row);
    }
    if (page.length < pageSize) {
      return _WeeklyRows(
        List.unmodifiable(rows),
        available: true,
        partial: false,
      );
    }
    final next = page.last;
    if (cursor != null && compare(cursor, next) <= 0) {
      return _WeeklyRows(
        List.unmodifiable(rows),
        available: true,
        partial: true,
      );
    }
    cursor = next;
  }
  return _WeeklyRows(
    List.unmodifiable(rows),
    available: available,
    partial: true,
  );
}

int _compareTuple(
  DateTime leftDate,
  String leftId,
  DateTime rightDate,
  String rightId,
) {
  final byDate = leftDate.compareTo(rightDate);
  return byDate == 0 ? leftId.compareTo(rightId) : byDate;
}

int _compareMeal(MealEntry left, MealEntry right) {
  final byDate = left.calendarDate.compareTo(right.calendarDate);
  if (byDate != 0) return byDate;
  final byCreated = left.createdAt.compareTo(right.createdAt);
  return byCreated == 0 ? left.id.compareTo(right.id) : byCreated;
}

({int? recordedSeconds, int? estimatedSeconds}) _strengthDurationTotals(
  Iterable<WorkoutSession> sessions,
) {
  var recorded = 0;
  var hasRecorded = false;
  var estimated = 0;
  var hasEstimated = false;
  for (final session in sessions) {
    if (session.hasMeasuredOrUserDuration) {
      recorded += session.recordedDurationSeconds!;
      hasRecorded = true;
    } else if (session.isEstimatedDuration) {
      estimated += session.recordedDurationSeconds!;
      hasEstimated = true;
    }
  }
  return (
    recordedSeconds: hasRecorded ? recorded : null,
    estimatedSeconds: hasEstimated ? estimated : null,
  );
}
