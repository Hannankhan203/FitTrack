import 'package:flutter/foundation.dart';

import '../../cardio/domain/cardio_analytics.dart';
import '../../hydration/domain/hydration_goal.dart';
import '../../nutrition/domain/daily_nutrition_summary.dart';
import '../../nutrition/domain/nutrition_goals.dart';
import '../../profile/domain/fitness_targets.dart';
import '../../progress/domain/goal_completion_analytics.dart';
import '../../steps/domain/daily_step_record.dart';
import '../../steps/domain/step_goal.dart';
import '../../steps/domain/step_goal_progress.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../../weight/domain/weight_goal.dart';
import '../../weight/domain/weight_record.dart';

enum HomeDashboardUnavailableReason {
  notConfigured,
  unauthenticated,
  permissionDenied,
  ownershipMismatch,
  invalidData,
  conflict,
  unavailable,
  unexpected,
}

/// A successful nullable value means the read worked and no row/goal exists.
/// Unavailable and not-configured states remain distinct from valid zeroes.
@immutable
sealed class HomeDashboardSection<T> {
  const HomeDashboardSection();

  bool get isAvailable => this is HomeDashboardAvailable<T>;
  bool get isPartial =>
      this is HomeDashboardAvailable<T> &&
      (this as HomeDashboardAvailable<T>).partial;
}

@immutable
final class HomeDashboardAvailable<T> extends HomeDashboardSection<T> {
  const HomeDashboardAvailable(this.value, {this.partial = false});
  final T value;
  final bool partial;
}

@immutable
final class HomeDashboardUnavailable<T> extends HomeDashboardSection<T> {
  const HomeDashboardUnavailable(this.reason);
  final HomeDashboardUnavailableReason reason;
}

@immutable
final class HomeDashboardWorkoutSummary {
  const HomeDashboardWorkoutSummary({
    required this.completedStrengthSessions,
    this.completedStrengthExercises = const HomeDashboardAvailable<int>(0),
    required this.completedStrengthDurationSeconds,
    this.estimatedStrengthDurationSeconds = const HomeDashboardAvailable<int?>(
      null,
    ),
    required this.recentStrengthWorkoutName,
    required this.cardio,
  });

  final HomeDashboardSection<int> completedStrengthSessions;

  /// Count of distinct completed strength exercise entries
  /// (`workout_session_exercises` inside completed sessions with at least one
  /// completed set). Kept strictly separate from [completedStrengthSessions]
  /// and [cardio].
  final HomeDashboardSection<int> completedStrengthExercises;
  final HomeDashboardSection<int?> completedStrengthDurationSeconds;

  /// Sum of completed strength sessions with [WorkoutDurationSource.estimated],
  /// kept strictly separate from [completedStrengthDurationSeconds].
  final HomeDashboardSection<int?> estimatedStrengthDurationSeconds;
  final HomeDashboardSection<String?> recentStrengthWorkoutName;
  final HomeDashboardSection<CardioAnalytics> cardio;
}

@immutable
final class HomeDashboardNutritionSummary {
  const HomeDashboardNutritionSummary({
    required this.intake,
    required this.goals,
  });

  final DailyNutritionSummary intake;
  final HomeDashboardSection<NutritionGoals?> goals;

  NutritionProgress get calories => NutritionProgress(
    consumed: intake.caloriesKcal,
    target: switch (goals) {
      HomeDashboardAvailable<NutritionGoals?>(value: final value?) =>
        value.dailyCaloriesKcal,
      _ => null,
    },
    metric: DailyProgressGoalMetric.calories,
  );
}

@immutable
final class HomeDashboardHydrationSummary {
  const HomeDashboardHydrationSummary({
    required this.consumedMl,
    required this.goal,
  });

  final int consumedMl;
  final HomeDashboardSection<HydrationGoal?> goal;
}

@immutable
final class HomeDashboardStepsSummary {
  const HomeDashboardStepsSummary({required this.record, required this.goal});

  /// Null means no record was saved for the date; a record with count 0 is valid.
  final DailyStepRecord? record;
  final HomeDashboardSection<StepGoal?> goal;
}

@immutable
final class HomeDashboardWeightSummary {
  const HomeDashboardWeightSummary({required this.latest, required this.goal});

  final WeightRecord? latest;
  final HomeDashboardSection<WeightGoal?> goal;
}

@immutable
final class HomeDashboardDailySummary {
  HomeDashboardDailySummary({
    required DateTime date,
    required this.workouts,
    required this.nutrition,
    required this.hydration,
    required this.steps,
    required this.weight,
    required this.fitnessTargets,
  }) : date = stepsCalendarDate(date);

  /// Date-only UTC carrier retaining the selected local calendar components.
  final DateTime date;
  final HomeDashboardSection<HomeDashboardWorkoutSummary> workouts;
  final HomeDashboardSection<HomeDashboardNutritionSummary> nutrition;
  final HomeDashboardSection<HomeDashboardHydrationSummary> hydration;
  final HomeDashboardSection<HomeDashboardStepsSummary> steps;
  final HomeDashboardSection<HomeDashboardWeightSummary> weight;
  final HomeDashboardSection<FitnessTargets?> fitnessTargets;

  /// Counts explicitly configured daily targets only when today's actual
  /// intake/activity is available. Weight remains a separate long-term goal.
  HomeDailyGoalCompletion get dailyGoalCompletion {
    var configured = 0;
    var evaluable = 0;
    var achieved = 0;
    var awaitingData = 0;
    var hasUnavailableData = false;

    void addGoal({required bool actualAvailable, required bool isAchieved}) {
      configured++;
      if (!actualAvailable) {
        awaitingData++;
        return;
      }
      evaluable++;
      if (isAchieved) achieved++;
    }

    switch (nutrition) {
      case HomeDashboardUnavailable<HomeDashboardNutritionSummary>():
        hasUnavailableData = true;
      case HomeDashboardAvailable<HomeDashboardNutritionSummary>(
        :final value,
        :final partial,
      ):
        switch (value.goals) {
          case HomeDashboardUnavailable<NutritionGoals?>():
            hasUnavailableData = true;
          case HomeDashboardAvailable<NutritionGoals?>(value: final goals?):
            final goalValues = [
              (
                DailyProgressGoalMetric.calories,
                goals.dailyCaloriesKcal,
                value.intake.caloriesKcal,
              ),
              (
                DailyProgressGoalMetric.protein,
                goals.dailyProteinG,
                value.intake.proteinG,
              ),
              (
                DailyProgressGoalMetric.carbohydrates,
                goals.dailyCarbohydratesG,
                value.intake.carbohydratesG,
              ),
              (DailyProgressGoalMetric.fat, goals.dailyFatG, value.intake.fatG),
            ];
            for (final (metric, target, actual) in goalValues) {
              if (target == null || !target.isFinite || target <= 0) continue;
              addGoal(
                actualAvailable: !partial && value.intake.entryCount > 0,
                isAchieved: metric.isMet(actual: actual, target: target),
              );
            }
          case HomeDashboardAvailable<NutritionGoals?>(value: null):
            break;
        }
    }

    switch (hydration) {
      case HomeDashboardUnavailable<HomeDashboardHydrationSummary>():
        hasUnavailableData = true;
      case HomeDashboardAvailable<HomeDashboardHydrationSummary>(
        :final value,
        :final partial,
      ):
        switch (value.goal) {
          case HomeDashboardUnavailable<HydrationGoal?>():
            hasUnavailableData = true;
          case HomeDashboardAvailable<HydrationGoal?>(value: final goal?):
            if (goal.targetMl <= 0) break;
            // Hydration entries must have a positive amount, so a total of
            // zero means the user has not logged today's intake yet.
            addGoal(
              actualAvailable: !partial && value.consumedMl > 0,
              isAchieved: DailyProgressGoalMetric.hydration.isMet(
                actual: value.consumedMl.toDouble(),
                target: goal.targetMl.toDouble(),
              ),
            );
          case HomeDashboardAvailable<HydrationGoal?>(value: null):
            break;
        }
    }

    switch (steps) {
      case HomeDashboardUnavailable<HomeDashboardStepsSummary>():
        hasUnavailableData = true;
      case HomeDashboardAvailable<HomeDashboardStepsSummary>(:final value):
        switch (value.goal) {
          case HomeDashboardUnavailable<StepGoal?>():
            hasUnavailableData = true;
          case HomeDashboardAvailable<StepGoal?>(value: final goal?):
            if (goal.dailyTarget <= 0) break;
            final record = value.record;
            if (record == null) {
              addGoal(actualAvailable: false, isAchieved: false);
            } else {
              addGoal(
                actualAvailable: true,
                isAchieved: DailyProgressGoalMetric.steps.isMet(
                  actual: record.stepCount.toDouble(),
                  target: goal.dailyTarget.toDouble(),
                ),
              );
            }
          case HomeDashboardAvailable<StepGoal?>(value: null):
            break;
        }
    }

    return HomeDailyGoalCompletion(
      configuredGoals: configured,
      evaluableGoals: evaluable,
      achievedGoals: achieved,
      awaitingDataGoals: awaitingData,
      hasUnavailableData: hasUnavailableData,
    );
  }

  bool get isPartial =>
      [
        workouts,
        nutrition,
        hydration,
        steps,
        weight,
        fitnessTargets,
      ].any((section) => !section.isAvailable || section.isPartial) ||
      switch (nutrition) {
        HomeDashboardAvailable<HomeDashboardNutritionSummary>(
          value: final value,
        ) =>
          !value.goals.isAvailable || value.goals.isPartial,
        _ => false,
      };

  /// True only when all activity sources loaded and reported no activity.
  bool get isEmptyActivity {
    if (!workouts.isAvailable ||
        !nutrition.isAvailable ||
        !hydration.isAvailable ||
        !steps.isAvailable) {
      return false;
    }
    final workout =
        (workouts as HomeDashboardAvailable<HomeDashboardWorkoutSummary>).value;
    final meal =
        (nutrition as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
            .value
            .intake;
    final water =
        (hydration as HomeDashboardAvailable<HomeDashboardHydrationSummary>)
            .value;
    final step =
        (steps as HomeDashboardAvailable<HomeDashboardStepsSummary>).value;
    if (!workout.completedStrengthSessions.isAvailable ||
        !workout.completedStrengthExercises.isAvailable ||
        !workout.cardio.isAvailable) {
      return false;
    }
    final completed =
        (workout.completedStrengthSessions as HomeDashboardAvailable<int>)
            .value;
    final completedExercises =
        (workout.completedStrengthExercises as HomeDashboardAvailable<int>)
            .value;
    final cardio =
        (workout.cardio as HomeDashboardAvailable<CardioAnalytics>).value;
    return completed == 0 &&
        completedExercises == 0 &&
        cardio.activityCount == 0 &&
        meal.entryCount == 0 &&
        water.consumedMl == 0 &&
        (step.record == null || step.record!.stepCount == 0);
  }
}

@immutable
final class HomeDailyGoalCompletion {
  const HomeDailyGoalCompletion({
    required this.configuredGoals,
    required this.evaluableGoals,
    required this.achievedGoals,
    required this.awaitingDataGoals,
    required this.hasUnavailableData,
  });

  final int configuredGoals;
  final int evaluableGoals;
  final int achievedGoals;
  final int awaitingDataGoals;
  final bool hasUnavailableData;

  /// Percentage over goals with both a valid target and today's actual data.
  double? get achievedPercent =>
      evaluableGoals == 0 ? null : achievedGoals / evaluableGoals * 100;
}

/// Day-level rollup contract for the later weekly dashboard prompt.
/// Null means unavailable/unrecorded; numeric zero is a loaded zero.
@immutable
final class HomeDashboardWeeklyDay {
  HomeDashboardWeeklyDay({
    required DateTime date,
    this.completedStrengthWorkouts,
    this.completedStrengthExercises,
    this.cardioActivities,
    this.workoutDurationSeconds,
    this.strengthDurationSeconds,
    this.estimatedStrengthDurationSeconds,
    this.cardioDurationSeconds,
    this.cardioDistanceKm,
    this.cardioDistanceRecordedActivities,
    this.consumedCaloriesKcal,
    this.proteinG,
    this.carbohydratesG,
    this.fatG,
    this.nutritionEntries,
    this.hydrationMl,
    this.steps,
    this.weightMeasurements,
    this.firstWeightKg,
    this.latestWeightKg,
    this.minimumWeightKg,
    this.maximumWeightKg,
  }) : date = stepsCalendarDate(date) {
    if ((completedStrengthWorkouts != null && completedStrengthWorkouts! < 0) ||
        (completedStrengthExercises != null &&
            completedStrengthExercises! < 0) ||
        (cardioActivities != null && cardioActivities! < 0) ||
        (workoutDurationSeconds != null && workoutDurationSeconds! < 0) ||
        (strengthDurationSeconds != null && strengthDurationSeconds! < 0) ||
        (estimatedStrengthDurationSeconds != null &&
            estimatedStrengthDurationSeconds! < 0) ||
        (cardioDurationSeconds != null && cardioDurationSeconds! < 0) ||
        (cardioDistanceKm != null &&
            (!cardioDistanceKm!.isFinite || cardioDistanceKm! < 0)) ||
        (cardioDistanceRecordedActivities != null &&
            cardioDistanceRecordedActivities! < 0) ||
        (consumedCaloriesKcal != null &&
            (!consumedCaloriesKcal!.isFinite || consumedCaloriesKcal! < 0)) ||
        [
          proteinG,
          carbohydratesG,
          fatG,
        ].any((value) => value != null && (!value.isFinite || value < 0)) ||
        (hydrationMl != null && hydrationMl! < 0) ||
        (steps != null && steps! < 0) ||
        (weightMeasurements != null && weightMeasurements! < 0) ||
        (nutritionEntries != null && nutritionEntries! < 0) ||
        (latestWeightKg != null &&
            (!latestWeightKg!.isFinite || latestWeightKg! <= 0)) ||
        [
          firstWeightKg,
          minimumWeightKg,
          maximumWeightKg,
        ].any((value) => value != null && (!value.isFinite || value <= 0))) {
      throw ArgumentError('Weekly dashboard values must be non-negative.');
    }
  }

  final DateTime date;
  final int? completedStrengthWorkouts;

  /// Count of distinct completed strength exercise entries for this day, kept
  /// strictly separate from [completedStrengthWorkouts] and [cardioActivities].
  final int? completedStrengthExercises;
  final int? cardioActivities;
  final int? workoutDurationSeconds;
  final int? strengthDurationSeconds;

  /// Sum of estimated-only strength durations for this day; never included in
  /// [strengthDurationSeconds] or [workoutDurationSeconds].
  final int? estimatedStrengthDurationSeconds;
  final int? cardioDurationSeconds;
  final double? cardioDistanceKm;
  final int? cardioDistanceRecordedActivities;
  final double? consumedCaloriesKcal;
  final double? proteinG;
  final double? carbohydratesG;
  final double? fatG;
  final int? nutritionEntries;
  final int? hydrationMl;
  final int? steps;
  final int? weightMeasurements;
  final double? firstWeightKg;
  final double? latestWeightKg;
  final double? minimumWeightKg;
  final double? maximumWeightKg;
}

@immutable
final class HomeDashboardWeeklySummary {
  HomeDashboardWeeklySummary({
    required DateTime from,
    required DateTime through,
    required List<HomeDashboardWeeklyDay> days,
    this.partial = false,
    this.hydrationGoalMl,
    this.stepsGoal,
    this.hydrationGoalAvailable = true,
    this.stepsGoalAvailable = true,
    this.workoutsAvailable = true,
    this.cardioAvailable = true,
    this.nutritionAvailable = true,
    this.hydrationAvailable = true,
    this.stepsAvailable = true,
    this.weightAvailable = true,
    this.workoutsPartial = false,
    this.cardioPartial = false,
    this.nutritionPartial = false,
    this.hydrationPartial = false,
    this.stepsPartial = false,
    this.weightPartial = false,
  }) : from = _date(from),
       through = _date(through),
       days = List.unmodifiable(days) {
    if (this.from.isAfter(this.through) || days.isEmpty) {
      throw ArgumentError(
        'A dashboard week must contain an ordered day range.',
      );
    }
    if ((hydrationGoalMl != null && hydrationGoalMl! <= 0) ||
        (stepsGoal != null && stepsGoal! <= 0)) {
      throw ArgumentError('Weekly dashboard goals must be positive.');
    }
    for (var index = 0; index < this.days.length; index++) {
      if (this.days[index].date != this.from.add(Duration(days: index)) ||
          this.days[index].date.isAfter(this.through)) {
        throw ArgumentError('Weekly dashboard days must be contiguous.');
      }
    }
    if (this.days.last.date != this.through) {
      throw ArgumentError('Weekly dashboard days must end at through.');
    }
  }

  final DateTime from;
  final DateTime through;
  final List<HomeDashboardWeeklyDay> days;
  final bool partial;
  final int? hydrationGoalMl;
  final int? stepsGoal;
  final bool hydrationGoalAvailable;
  final bool stepsGoalAvailable;
  final bool workoutsAvailable;
  final bool cardioAvailable;
  final bool nutritionAvailable;
  final bool hydrationAvailable;
  final bool stepsAvailable;
  final bool weightAvailable;
  final bool workoutsPartial;
  final bool cardioPartial;
  final bool nutritionPartial;
  final bool hydrationPartial;
  final bool stepsPartial;
  final bool weightPartial;

  int? get activeDays => _sumKnown(
    days.map(
      (day) =>
          day.completedStrengthWorkouts == null && day.cardioActivities == null
          ? null
          : ((day.completedStrengthWorkouts ?? 0) +
                        (day.cardioActivities ?? 0) >
                    0
                ? 1
                : 0),
    ),
  );

  int? get completedStrengthWorkouts =>
      _sumKnown(days.map((day) => day.completedStrengthWorkouts));
  int? get completedStrengthExercises =>
      _sumKnown(days.map((day) => day.completedStrengthExercises));
  int? get cardioActivities =>
      _sumKnown(days.map((day) => day.cardioActivities));
  int? get workoutDurationSeconds =>
      _sumKnown(days.map((day) => day.workoutDurationSeconds));
  int? get strengthDurationSeconds =>
      _sumKnown(days.map((day) => day.strengthDurationSeconds));
  int? get estimatedStrengthDurationSeconds =>
      _sumKnown(days.map((day) => day.estimatedStrengthDurationSeconds));
  int? get cardioDurationSeconds =>
      _sumKnown(days.map((day) => day.cardioDurationSeconds));
  double? get cardioDistanceKm =>
      _sumKnownDouble(days.map((day) => day.cardioDistanceKm));
  int get cardioDistanceRecordedActivities => days
      .map((day) => day.cardioDistanceRecordedActivities ?? 0)
      .fold<int>(0, (sum, count) => sum + count);
  int? get hydrationMl => _sumKnown(days.map((day) => day.hydrationMl));
  int? get steps => _sumKnown(days.map((day) => day.steps));
  int? get bestSteps => days.map((day) => day.steps).whereType<int>().isEmpty
      ? null
      : days
            .map((day) => day.steps)
            .whereType<int>()
            .reduce((a, b) => a > b ? a : b);
  double? get averageStepsOnRecordedDays => _averageKnown(
    days.where((day) => day.steps != null).map((day) => day.steps!.toDouble()),
  );
  double? get averageHydrationOnRecordedDays => _averageKnown(
    days
        .where((day) => day.hydrationMl != null)
        .map((day) => day.hydrationMl!.toDouble()),
  );
  double? get averageCaloriesOnAvailableDays =>
      _averageKnown(days.map((day) => day.consumedCaloriesKcal));
  double? get consumedCaloriesKcal =>
      _sumKnownDouble(days.map((day) => day.consumedCaloriesKcal));
  int get nutritionRecordedDays =>
      days.where((day) => (day.nutritionEntries ?? 0) > 0).length;
  int get hydrationRecordedDays =>
      days.where((day) => day.hydrationMl != null).length;
  int get stepsRecordedDays => days.where((day) => day.steps != null).length;
  int get hydrationGoalAchievedDays => hydrationGoalMl == null
      ? 0
      : days
            .where(
              (day) =>
                  day.hydrationMl != null &&
                  DailyProgressGoalMetric.hydration.isMet(
                    actual: day.hydrationMl!.toDouble(),
                    target: hydrationGoalMl!.toDouble(),
                  ),
            )
            .length;
  int get hydrationGoalEvaluableDays => hydrationGoalMl == null
      ? 0
      : days.where((day) => day.hydrationMl != null).length;
  int get stepsGoalAchievedDays => stepsGoal == null
      ? 0
      : days
            .where(
              (day) =>
                  day.steps != null &&
                  StepGoalProgress.calculate(
                    recordedSteps: day.steps,
                    goal: stepsGoal,
                  ).goalReached,
            )
            .length;
  int get stepsGoalEvaluableDays =>
      stepsGoal == null ? 0 : days.where((day) => day.steps != null).length;
  DateTime? get bestStepsDay {
    final known = days.where((day) => day.steps != null).toList();
    if (known.isEmpty) return null;
    return known.reduce((a, b) => a.steps! > b.steps! ? a : b).date;
  }

  double? get proteinG => _sumKnownDouble(days.map((day) => day.proteinG));
  double? get carbohydratesG =>
      _sumKnownDouble(days.map((day) => day.carbohydratesG));
  double? get fatG => _sumKnownDouble(days.map((day) => day.fatG));
  int? get weightMeasurements =>
      _sumKnown(days.map((day) => day.weightMeasurements));
  List<double> get recordedWeights => [
    for (final day in days) ...[
      if (day.minimumWeightKg != null) day.minimumWeightKg!,
      if (day.maximumWeightKg != null &&
          day.maximumWeightKg != day.minimumWeightKg)
        day.maximumWeightKg!,
    ],
  ];
  double? get firstWeightKg {
    for (final day in days) {
      if (day.firstWeightKg != null) return day.firstWeightKg;
    }
    return null;
  }

  double? get latestWeightKg {
    for (final day in days.reversed) {
      if (day.latestWeightKg != null) return day.latestWeightKg;
    }
    return null;
  }

  double? get netWeightChangeKg =>
      firstWeightKg == null ? null : latestWeightKg! - firstWeightKg!;
  double? get minimumWeightKg => recordedWeights.isEmpty
      ? null
      : recordedWeights.reduce((a, b) => a < b ? a : b);
  double? get maximumWeightKg => recordedWeights.isEmpty
      ? null
      : recordedWeights.reduce((a, b) => a > b ? a : b);

  bool get isPartial => partial;
}

int? _sumKnown(Iterable<int?> values) {
  final known = values.whereType<int>().toList();
  return known.isEmpty ? null : known.fold<int>(0, (sum, value) => sum + value);
}

double? _averageKnown(Iterable<double?> values) {
  final known = values.whereType<double>().toList();
  if (known.isEmpty) return null;
  return known.reduce((a, b) => a + b) / known.length;
}

double? _sumKnownDouble(Iterable<double?> values) {
  final known = values.whereType<double>().toList();
  return known.isEmpty
      ? null
      : known.fold<double>(0, (sum, value) => sum + value);
}

DateTime _date(DateTime value) => stepsCalendarDate(value);
