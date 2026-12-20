/// Deterministic, pure-Dart approximation of completed strength-exercise
/// duration from set counts, repetitions, and optional recorded weights.
///
/// This is a heuristic estimate only — not a measurement of actual workout
/// time. Actual duration varies substantially with tempo, rest habits, warmup
/// sets, equipment setup, and exercise complexity.
library;

import 'workout_models.dart';

/// Lightweight input for estimating duration of a single completed strength set.
///
/// Unlike [WorkoutSetDraft], this allows missing weights (`null`) and does not
/// throw on invalid repetition counts so live previews can handle partial or
/// invalid entries safely.
final class StrengthSetDurationInput {
  const StrengthSetDurationInput({required this.repetitions, this.weightKg});

  final int repetitions;
  final double? weightKg;
}

/// Heuristic constants used by [estimateStrengthDurationSeconds].
abstract final class StrengthDurationHeuristic {
  /// Approximate active time per repetition in seconds (typical controlled
  /// eccentric + concentric tempo).
  static const int secondsPerRep = 3;

  /// Upper bound on active repetition time counted for any single set (5 min)
  /// so extreme repetition entries cannot produce unrealistic totals.
  static const int maxActiveSecondsPerSet = 300;

  /// Base rest interval in seconds inserted between consecutive completed sets.
  /// No rest interval is added after the final completed set.
  static const int baseRestSecondsBetweenSets = 60;

  /// Maximum additional rest seconds allowed per inter-set interval from
  /// recorded weight. Kept conservative because absolute load does not reliably
  /// represent relative effort across exercises or individuals.
  static const int maxWeightRestAdjustmentSeconds = 30;

  /// Minimum non-null estimate returned when at least one valid set is given.
  static const int minEstimatedDurationSeconds = 30;

  /// Upper bound on any single estimated duration (4 hours). Safely below
  /// JavaScript's exact-integer range (`2^53 - 1`) and PostgreSQL `bigint`.
  static const int maxEstimatedDurationSeconds = 14400;

  /// Weight thresholds (kg) for conservative inter-set rest adjustments.
  static const double moderateLoadThresholdKg = 40;
  static const double heavyLoadThresholdKg = 80;
  static const double veryHeavyLoadThresholdKg = 120;

  /// Returns a conservative, bounded rest adjustment in seconds (`0..30`) for
  /// a recorded load in kilograms. Missing, zero, negative, or non-finite
  /// weights contribute `0` seconds.
  static int weightRestAdjustmentSeconds(double? weightKg) {
    if (weightKg == null || !weightKg.isFinite || weightKg <= 0) {
      return 0;
    }
    if (weightKg >= veryHeavyLoadThresholdKg) {
      return maxWeightRestAdjustmentSeconds;
    }
    if (weightKg >= heavyLoadThresholdKg) {
      return 20;
    }
    if (weightKg >= moderateLoadThresholdKg) {
      return 10;
    }
    return 0;
  }
}

/// Estimates an approximate duration in seconds for completed strength sets.
///
/// Rules:
/// - Returns `null` when [sets] is empty or contains no set with
///   `repetitions >= 1`.
/// - Sets with `repetitions <= 0` are safely ignored.
/// - Each valid set contributes `repetitions * 3s`, capped at `300s` per set.
/// - Each interval *between* consecutive valid sets contributes `60s` base rest
///   plus a bounded weight adjustment (`0..30s`) based on the preceding set's
///   recorded weight in kg. No rest is added after the final valid set.
/// - Missing, zero, negative, or non-finite weights add `0s`.
/// - Non-null results are deterministically clamped to `[30, 14400]` seconds.
int? estimateStrengthDurationSeconds(Iterable<StrengthSetDurationInput> sets) {
  const maxRepsPerSet =
      StrengthDurationHeuristic.maxActiveSecondsPerSet ~/
      StrengthDurationHeuristic.secondsPerRep;

  var validSetCount = 0;
  var totalSeconds = 0;
  double? previousWeightKg;

  for (final set in sets) {
    if (set.repetitions < 1) {
      continue;
    }
    if (validSetCount > 0) {
      totalSeconds +=
          StrengthDurationHeuristic.baseRestSecondsBetweenSets +
          StrengthDurationHeuristic.weightRestAdjustmentSeconds(
            previousWeightKg,
          );
    }

    final effectiveReps = set.repetitions > maxRepsPerSet
        ? maxRepsPerSet
        : set.repetitions;
    totalSeconds += effectiveReps * StrengthDurationHeuristic.secondsPerRep;
    previousWeightKg = set.weightKg;
    validSetCount++;

    if (totalSeconds >= StrengthDurationHeuristic.maxEstimatedDurationSeconds) {
      return StrengthDurationHeuristic.maxEstimatedDurationSeconds;
    }
  }

  if (validSetCount == 0) {
    return null;
  }
  if (totalSeconds < StrengthDurationHeuristic.minEstimatedDurationSeconds) {
    return StrengthDurationHeuristic.minEstimatedDurationSeconds;
  }
  return totalSeconds;
}

/// Estimates an approximate duration in seconds from completed
/// [WorkoutSetDraft] entries. Incomplete drafts are excluded; non-mass loads
/// have `weightKg == null` and contribute `0` seconds of weight adjustment.
int? estimateStrengthDurationSecondsFromDrafts(Iterable<WorkoutSetDraft> sets) {
  return estimateStrengthDurationSeconds(
    sets
        .where((set) => set.isCompleted)
        .map(
          (set) => StrengthSetDurationInput(
            repetitions: set.repetitions,
            weightKg: set.weightKg,
          ),
        ),
  );
}
