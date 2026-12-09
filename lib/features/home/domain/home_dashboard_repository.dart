import 'dart:async';

import '../../cardio/domain/cardio_activity_repository.dart';
import '../../cardio/domain/cardio_analytics.dart';
import '../../hydration/domain/hydration_repository.dart';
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

enum HomeDashboardLoadFailureReason { invalidDate }

/// Composes existing owner-scoped feature repositories without accepting an
/// owner ID for data access. The callback is only an identity guard against
/// stale results; every feature repository remains the authorization boundary.
final class HomeDashboardRepository {
  HomeDashboardRepository({
    required this.currentUserId,
    this.workouts,
    this.cardio,
    this.meals,
    this.nutritionGoals,
    this.hydrationEntries,
    this.hydrationGoals,
    this.steps,
    this.weight,
    this.fitnessTargets,
    this.authenticatedUserChanges,
  }) {
    _ownerSubscription = authenticatedUserChanges?.listen((_) => invalidate());
  }

  final String? Function() currentUserId;
  final WorkoutHistoryRepository? workouts;
  final CardioActivityRepository? cardio;
  final MealRepository? meals;
  final NutritionGoalsRepository? nutritionGoals;
  final HydrationEntryRepository? hydrationEntries;
  final HydrationGoalRepository? hydrationGoals;
  final DailyStepsRepository? steps;
  final WeightRepositories? weight;
  final FitnessTargetsRepository? fitnessTargets;
  final Stream<String?>? authenticatedUserChanges;
  StreamSubscription<String?>? _ownerSubscription;
  int _generation = 0;

  void invalidate() => _generation++;

  void dispose() {
    invalidate();
    unawaited(_ownerSubscription?.cancel());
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
    if (date.isAfter(todayCalendarDate())) {
      return const HomeDashboardLoadFailure(
        HomeDashboardLoadFailureReason.invalidDate,
      );
    }
    final request = ++_generation;
    final owner = currentUserId();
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
    final cardioRepository = cardio;
    if (sessionsRepository == null && cardioRepository == null) {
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
        if (cardioRepository != null)
          cardioRepository.analytics(from: from, through: throughExclusive)
        else
          Future<Object?>.value(),
      ]);
      final sessionResult = results[0] as WorkoutResult<List<WorkoutSession>>?;
      final cardioResult = results[1] as CardioResult<CardioAnalytics>?;
      HomeDashboardSection<int> strength;
      HomeDashboardSection<int> strengthDuration;
      HomeDashboardSection<String?> recentStrengthWorkout;
      if (sessionsRepository == null) {
        strength = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        );
        strengthDuration = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        );
        recentStrengthWorkout = const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        );
      } else if (sessionResult is WorkoutFailure<List<WorkoutSession>>) {
        final reason = _workoutReason(sessionResult.kind);
        strength = HomeDashboardUnavailable(reason);
        strengthDuration = HomeDashboardUnavailable(reason);
        recentStrengthWorkout = HomeDashboardUnavailable(reason);
      } else {
        final sessions =
            (sessionResult as WorkoutSuccess<List<WorkoutSession>>).value;
        final owner = currentUserId();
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
          recentStrengthWorkout = const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.ownershipMismatch,
          );
        } else {
          final latest = sessions.isEmpty
              ? null
              : sessions.reduce(
                  (left, right) =>
                      left.startedAt.isAfter(right.startedAt) ? left : right,
                );
          final partial = sessions.length == 100;
          strength = HomeDashboardAvailable<int>(
            sessions.length,
            partial: partial,
          );
          strengthDuration = HomeDashboardAvailable<int>(
            sessions.fold<int>(
              0,
              (sum, session) =>
                  sum +
                  session.completedAt!.difference(session.startedAt).inSeconds,
            ),
            partial: partial,
          );
          recentStrengthWorkout = HomeDashboardAvailable<String?>(
            latest?.name,
            partial: partial,
          );
        }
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
          completedStrengthDurationSeconds: strengthDuration,
          recentStrengthWorkoutName: recentStrengthWorkout,
          cardio: cardioSection,
        ),
        partial:
            !strength.isAvailable ||
            strength.isPartial ||
            !strengthDuration.isAvailable ||
            strengthDuration.isPartial ||
            !recentStrengthWorkout.isAvailable ||
            recentStrengthWorkout.isPartial ||
            !cardioSection.isAvailable ||
            cardioSection.isPartial,
      );
    } on Exception {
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
    } on Exception {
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
        hydrationGoals?.getCurrent() ??
            Future.value(const HydrationSuccess<HydrationGoal?>(null)),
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
    } on Exception {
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
        repository.getGoal(),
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
    } on Exception {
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
    } on Exception {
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
    } on Exception {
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
