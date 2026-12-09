import 'package:flutter/foundation.dart';

import '../../cardio/domain/cardio_analytics.dart';
import '../../hydration/domain/hydration_goal.dart';
import '../../hydration/domain/hydration_values.dart';
import '../../nutrition/domain/daily_nutrition_summary.dart';
import '../../nutrition/domain/nutrition_goals.dart';
import '../../profile/domain/fitness_targets.dart';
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
    required this.completedStrengthDurationSeconds,
    required this.recentStrengthWorkoutName,
    required this.cardio,
  });

  final HomeDashboardSection<int> completedStrengthSessions;
  final HomeDashboardSection<int> completedStrengthDurationSeconds;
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
              (goals.dailyCaloriesKcal, value.intake.caloriesKcal),
              (goals.dailyProteinG, value.intake.proteinG),
              (goals.dailyCarbohydratesG, value.intake.carbohydratesG),
              (goals.dailyFatG, value.intake.fatG),
            ];
            for (final (target, actual) in goalValues) {
              if (target == null) continue;
              final progress = NutritionProgress(
                consumed: actual,
                target: target,
              );
              addGoal(
                actualAvailable: !partial,
                isAchieved: progress.consumed >= target,
              );
            }
          case HomeDashboardAvailable<NutritionGoals?>(value: null):
            break;
        }
    }

    switch (hydration) {
      case HomeDashboardUnavailable<HomeDashboardHydrationSummary>():
        hasUnavailableData = true;
      case HomeDashboardAvailable<HomeDashboardHydrationSummary>(:final value):
        switch (value.goal) {
          case HomeDashboardUnavailable<HydrationGoal?>():
            hasUnavailableData = true;
          case HomeDashboardAvailable<HydrationGoal?>(value: final goal?):
            final progress = HydrationGoalProgress.calculate(
              consumedMl: value.consumedMl,
              targetMl: goal.targetMl,
            );
            addGoal(actualAvailable: true, isAchieved: progress.isAchieved);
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
            final record = value.record;
            if (record == null) {
              addGoal(actualAvailable: false, isAchieved: false);
            } else {
              final progress = StepGoalProgress.calculate(
                recordedSteps: record.stepCount,
                goal: goal.dailyTarget,
              );
              addGoal(actualAvailable: true, isAchieved: progress.goalReached);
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
        !workout.cardio.isAvailable) {
      return false;
    }
    final completed =
        (workout.completedStrengthSessions as HomeDashboardAvailable<int>)
            .value;
    final cardio =
        (workout.cardio as HomeDashboardAvailable<CardioAnalytics>).value;
    return completed == 0 &&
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
    this.cardioActivities,
    this.consumedCaloriesKcal,
    this.hydrationMl,
    this.steps,
    this.weightMeasurements,
    this.latestWeightKg,
  }) : date = stepsCalendarDate(date) {
    if ((completedStrengthWorkouts != null && completedStrengthWorkouts! < 0) ||
        (cardioActivities != null && cardioActivities! < 0) ||
        (consumedCaloriesKcal != null &&
            (!consumedCaloriesKcal!.isFinite || consumedCaloriesKcal! < 0)) ||
        (hydrationMl != null && hydrationMl! < 0) ||
        (steps != null && steps! < 0) ||
        (weightMeasurements != null && weightMeasurements! < 0) ||
        (latestWeightKg != null &&
            (!latestWeightKg!.isFinite || latestWeightKg! <= 0))) {
      throw ArgumentError('Weekly dashboard values must be non-negative.');
    }
  }

  final DateTime date;
  final int? completedStrengthWorkouts;
  final int? cardioActivities;
  final double? consumedCaloriesKcal;
  final int? hydrationMl;
  final int? steps;
  final int? weightMeasurements;
  final double? latestWeightKg;
}

@immutable
final class HomeDashboardWeeklySummary {
  HomeDashboardWeeklySummary({
    required DateTime from,
    required DateTime through,
    required List<HomeDashboardWeeklyDay> days,
  }) : from = _date(from),
       through = _date(through),
       days = List.unmodifiable(days) {
    if (this.from.isAfter(this.through) || days.isEmpty) {
      throw ArgumentError(
        'A dashboard week must contain an ordered day range.',
      );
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

  int? get completedStrengthWorkouts =>
      _sumKnown(days.map((day) => day.completedStrengthWorkouts));
  int? get cardioActivities =>
      _sumKnown(days.map((day) => day.cardioActivities));
  int? get hydrationMl => _sumKnown(days.map((day) => day.hydrationMl));
  int? get steps => _sumKnown(days.map((day) => day.steps));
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
  int? get weightMeasurements =>
      _sumKnown(days.map((day) => day.weightMeasurements));

  bool get isPartial => days.any(
    (day) =>
        day.completedStrengthWorkouts == null ||
        day.cardioActivities == null ||
        day.consumedCaloriesKcal == null ||
        day.hydrationMl == null ||
        day.steps == null ||
        day.weightMeasurements == null,
  );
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

DateTime _date(DateTime value) => stepsCalendarDate(value);
