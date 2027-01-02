/// Deterministic, pure-Dart approximation of completed strength-exercise
/// duration from exercise metadata, set counts, repetitions, and optional
/// canonical total mass loads.
///
/// This is a heuristic estimate only — not a measurement of actual workout
/// time. Actual duration varies substantially with tempo, rest habits, warmup
/// sets, equipment availability, and exercise complexity.
library;

import 'exercise.dart';
import 'workout_models.dart';

/// Broad exercise-duration profile derived from existing [Exercise] metadata.
///
/// Profiles govern setup overhead, per-rep tempo, bounded load rest
/// adjustments, and deterministic fallback rest intervals whenever an
/// [Exercise] does not define an explicit `defaultRestSeconds`.
enum StrengthExerciseProfile {
  /// Multi-joint free-weight or heavy primary lifts (e.g., squats, barbell
  /// presses, dumbbell presses, rows).
  compound,

  /// Machine- or cable-based resistance movements without a barbell.
  machineOrCable,

  /// Single-joint free-weight or band movements.
  isolation,

  /// Bodyweight movements (`ExerciseType.bodyweight`).
  bodyweight,

  /// Fallback profile when no exercise metadata is available.
  general,
}

const Set<String> _multiJointCategories = {
  'chest',
  'back',
  'legs',
  'glutes',
  'full_body',
};

const Set<String> _singleJointCategories = {
  'biceps',
  'triceps',
  'forearms',
  'calves',
};

const Set<MuscleGroup> _majorMultiJointSynergists = {
  MuscleGroup.chest,
  MuscleGroup.upperChest,
  MuscleGroup.lats,
  MuscleGroup.upperBack,
  MuscleGroup.midBack,
  MuscleGroup.anteriorDeltoids,
  MuscleGroup.quadriceps,
  MuscleGroup.hamstrings,
  MuscleGroup.glutes,
};

/// Resolves a [StrengthExerciseProfile] from existing [Exercise] metadata.
///
/// Returns [StrengthExerciseProfile.general] when [exercise] is `null`.
/// No exercise IDs are hardcoded.
StrengthExerciseProfile resolveStrengthExerciseProfile(Exercise? exercise) {
  if (exercise == null) {
    return StrengthExerciseProfile.general;
  }
  if (exercise.type == ExerciseType.bodyweight) {
    return StrengthExerciseProfile.bodyweight;
  }

  final equipment = exercise.equipment;
  final usesMachineOrCable =
      equipment.contains(Equipment.machine) ||
      equipment.contains(Equipment.cableMachine);
  final usesBarbell = equipment.contains(Equipment.barbell);

  if (usesMachineOrCable && !usesBarbell) {
    return StrengthExerciseProfile.machineOrCable;
  }

  final secondaryGroups = exercise.secondaryMuscleGroups;
  final isSingleJointCategory = _singleJointCategories.contains(
    exercise.categoryId,
  );
  final hasMultipleSecondaries = exercise.secondaryMuscles.length >= 2;

  if (exercise.categoryId == 'shoulders' &&
      (usesBarbell || secondaryGroups.contains(MuscleGroup.triceps))) {
    return StrengthExerciseProfile.compound;
  }
  if (!isSingleJointCategory && hasMultipleSecondaries) {
    return StrengthExerciseProfile.compound;
  }
  if (usesBarbell && _multiJointCategories.contains(exercise.categoryId)) {
    return StrengthExerciseProfile.compound;
  }
  if (usesBarbell &&
      secondaryGroups.any(_majorMultiJointSynergists.contains)) {
    return StrengthExerciseProfile.compound;
  }
  if (usesBarbell ||
      equipment.contains(Equipment.dumbbell) ||
      equipment.contains(Equipment.kettlebell) ||
      equipment.contains(Equipment.resistanceBand)) {
    return StrengthExerciseProfile.isolation;
  }
  return StrengthExerciseProfile.general;
}

/// Resolves the base inter-set rest interval in seconds for an exercise.
///
/// Prefers [Exercise.defaultRestSeconds] when explicitly defined on [exercise],
/// falling back deterministically to [StrengthDurationHeuristic.baseRestSeconds]
/// for legacy or custom exercises without an explicit rest default.
int resolveBaseRestSeconds({
  Exercise? exercise,
  StrengthExerciseProfile? profile,
}) {
  final explicitRestSeconds = exercise?.defaultRestSeconds;
  if (explicitRestSeconds != null) {
    return explicitRestSeconds;
  }
  final effectiveProfile = profile ?? resolveStrengthExerciseProfile(exercise);
  return StrengthDurationHeuristic.baseRestSeconds(effectiveProfile);
}

/// Lightweight input for estimating duration of a single completed strength set.
///
/// Unlike [WorkoutSetDraft], this allows missing weights (`null`) and does not
/// throw on invalid repetition counts so live previews can handle partial or
/// invalid entries safely.
final class StrengthSetDurationInput {
  const StrengthSetDurationInput({required this.repetitions, this.weightKg});

  final int repetitions;

  /// Canonical total external mass in kilograms (already converted from pounds
  /// and multiplied across both hands for per-hand dumbbell entries).
  final double? weightKg;
}

/// Calibrated heuristic constants and helpers used by
/// [estimateStrengthDurationSeconds].
abstract final class StrengthDurationHeuristic {
  /// Upper bound on active repetition time counted for any single set (5 min)
  /// so extreme repetition entries cannot produce unrealistic totals.
  static const int maxActiveSecondsPerSet = 300;

  /// Minimum non-null estimate returned when at least one valid set is given.
  static const int minEstimatedDurationSeconds = 30;

  /// Upper bound on any single estimated duration (4 hours). Safely below
  /// JavaScript's exact-integer range (`2^53 - 1`) and PostgreSQL `bigint`.
  static const int maxEstimatedDurationSeconds = 14400;

  /// Total-mass thresholds (kg) for bounded inter-set rest adjustments.
  static const double lightLoadThresholdKg = 20;
  static const double moderateLoadThresholdKg = 40;
  static const double heavyLoadThresholdKg = 80;
  static const double veryHeavyLoadThresholdKg = 120;

  /// One-time exercise setup and transition overhead in seconds, added once
  /// per exercise when at least one valid set is present.
  static int setupSeconds(StrengthExerciseProfile profile) => switch (profile) {
    StrengthExerciseProfile.compound => 120,
    StrengthExerciseProfile.machineOrCable => 90,
    StrengthExerciseProfile.isolation => 60,
    StrengthExerciseProfile.bodyweight => 45,
    StrengthExerciseProfile.general => 60,
  };

  /// Approximate active time per repetition in seconds (controlled eccentric
  /// + concentric tempo plus brief inter-rep bracing/reset).
  static int secondsPerRep(StrengthExerciseProfile profile) =>
      switch (profile) {
        StrengthExerciseProfile.compound => 5,
        StrengthExerciseProfile.machineOrCable => 4,
        StrengthExerciseProfile.isolation => 4,
        StrengthExerciseProfile.bodyweight => 4,
        StrengthExerciseProfile.general => 4,
      };

  /// Base rest interval in seconds inserted between consecutive completed sets.
  /// No rest interval is added after the final completed set.
  static int baseRestSeconds(StrengthExerciseProfile profile) =>
      switch (profile) {
        StrengthExerciseProfile.compound => 165,
        StrengthExerciseProfile.machineOrCable => 120,
        StrengthExerciseProfile.isolation => 90,
        StrengthExerciseProfile.bodyweight => 90,
        StrengthExerciseProfile.general => 120,
      };

  /// Returns a bounded rest adjustment in seconds based on the preceding set's
  /// canonical total mass in kilograms and exercise [profile].
  ///
  /// Missing, zero, negative, or non-finite weights contribute `0` seconds.
  /// Bodyweight exercises always return `0` seconds so stray load values do not
  /// inflate rest intervals.
  static int weightRestAdjustmentSeconds(
    double? weightKg, {
    StrengthExerciseProfile profile = StrengthExerciseProfile.general,
  }) {
    if (profile == StrengthExerciseProfile.bodyweight) {
      return 0;
    }
    if (weightKg == null || !weightKg.isFinite || weightKg <= 0) {
      return 0;
    }
    return switch (profile) {
      StrengthExerciseProfile.compound =>
        weightKg >= veryHeavyLoadThresholdKg
            ? 60
            : weightKg >= heavyLoadThresholdKg
            ? 45
            : weightKg >= moderateLoadThresholdKg
            ? 30
            : weightKg >= lightLoadThresholdKg
            ? 15
            : 0,
      StrengthExerciseProfile.machineOrCable ||
      StrengthExerciseProfile.general =>
        weightKg >= veryHeavyLoadThresholdKg
            ? 45
            : weightKg >= heavyLoadThresholdKg
            ? 30
            : weightKg >= moderateLoadThresholdKg
            ? 15
            : 0,
      StrengthExerciseProfile.isolation =>
        weightKg >= moderateLoadThresholdKg
            ? 20
            : weightKg >= lightLoadThresholdKg
            ? 10
            : 0,
      StrengthExerciseProfile.bodyweight => 0,
    };
  }
}

/// Estimates an approximate duration in seconds for completed strength sets.
///
/// Rules:
/// - Returns `null` when [sets] is empty or contains no set with
///   `repetitions >= 1`.
/// - Sets with `repetitions <= 0` are safely ignored.
/// - Profile is taken from [profile] when provided, otherwise derived from
///   [exercise] via [resolveStrengthExerciseProfile].
/// - Base inter-set rest prefers [Exercise.defaultRestSeconds] when defined on
///   [exercise], falling back deterministically to
///   [StrengthDurationHeuristic.baseRestSeconds] when `null`.
/// - One-time setup overhead is added once when at least one valid set exists.
/// - Each valid set contributes `repetitions * secondsPerRep(profile)`, capped
///   at `300s` active time per set.
/// - Each interval *between* consecutive valid sets contributes
///   `baseRestSeconds` plus a bounded weight adjustment based on the
///   preceding set's canonical total mass in kg. No rest is added after the
///   final valid set.
/// - Missing, zero, negative, or non-finite weights add `0s`.
/// - Non-null results are deterministically clamped to `[30, 14400]` seconds.
int? estimateStrengthDurationSeconds(
  Iterable<StrengthSetDurationInput> sets, {
  Exercise? exercise,
  StrengthExerciseProfile? profile,
}) {
  final effectiveProfile = profile ?? resolveStrengthExerciseProfile(exercise);
  final secondsPerRep = StrengthDurationHeuristic.secondsPerRep(
    effectiveProfile,
  );
  final maxRepsPerSet =
      StrengthDurationHeuristic.maxActiveSecondsPerSet ~/ secondsPerRep;
  final setupSeconds = StrengthDurationHeuristic.setupSeconds(effectiveProfile);
  final baseRestSeconds = resolveBaseRestSeconds(
    exercise: exercise,
    profile: effectiveProfile,
  );

  var validSetCount = 0;
  var totalSeconds = 0;
  double? previousWeightKg;

  for (final set in sets) {
    if (set.repetitions < 1) {
      continue;
    }
    if (validSetCount == 0) {
      totalSeconds += setupSeconds;
    } else {
      totalSeconds +=
          baseRestSeconds +
          StrengthDurationHeuristic.weightRestAdjustmentSeconds(
            previousWeightKg,
            profile: effectiveProfile,
          );
    }

    final effectiveReps = set.repetitions > maxRepsPerSet
        ? maxRepsPerSet
        : set.repetitions;
    totalSeconds += effectiveReps * secondsPerRep;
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
///
/// Delegates directly to [estimateStrengthDurationSeconds] so live form
/// previews and saved fallback estimates always use the identical calculation.
int? estimateStrengthDurationSecondsFromDrafts(
  Iterable<WorkoutSetDraft> sets, {
  Exercise? exercise,
  StrengthExerciseProfile? profile,
}) {
  return estimateStrengthDurationSeconds(
    sets
        .where((set) => set.isCompleted)
        .map(
          (set) => StrengthSetDurationInput(
            repetitions: set.repetitions,
            weightKg: set.weightKg,
          ),
        ),
    exercise: exercise,
    profile: profile,
  );
}
