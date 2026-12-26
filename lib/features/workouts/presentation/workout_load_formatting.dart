/// Pure presentation helpers for formatting and validating canonical workout
/// load metadata and duration provenance without inventing conversions or
/// inferring load bases from exercise names.
library;

import '../domain/exercise.dart';
import '../domain/workout_models.dart';

String formatCompactWorkoutNumber(double value) {
  if (!value.isFinite) return '';
  final rounded = value.abs() <= maxWorkoutLoadValue && value >= 0
      ? WorkoutLoadNormalizer.roundTo3Decimals(value)
      : value;
  return rounded.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
}

String formatWorkoutLoadType(WorkoutLoadType type) => switch (type) {
  WorkoutLoadType.mass => 'Mass',
  WorkoutLoadType.plateCount => 'Plate count',
  WorkoutLoadType.resistanceLevel => 'Resistance level',
  WorkoutLoadType.bodyweight => 'Bodyweight',
};

String formatWorkoutLoadUnit(WorkoutLoadUnit unit) => switch (unit) {
  WorkoutLoadUnit.kg => 'kg',
  WorkoutLoadUnit.lb => 'lb',
  WorkoutLoadUnit.plate => 'plate',
  WorkoutLoadUnit.level => 'level',
  WorkoutLoadUnit.none => 'none',
};

String formatWorkoutLoadBasis(WorkoutLoadBasis basis) => switch (basis) {
  WorkoutLoadBasis.total => 'total',
  WorkoutLoadBasis.perHand => 'per hand',
  WorkoutLoadBasis.notApplicable => 'not applicable',
  WorkoutLoadBasis.legacyUnspecified => 'legacy unspecified',
};

String formatWorkoutDurationValue(int seconds) {
  if (seconds <= 0) return '0s';
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remainingSeconds = seconds % 60;
  if (hours > 0) {
    if (minutes == 0 && remainingSeconds == 0) return '${hours}h';
    if (remainingSeconds == 0) return '${hours}h ${minutes}m';
    return '${hours}h ${minutes}m ${remainingSeconds}s';
  }
  if (minutes > 0) {
    return remainingSeconds == 0
        ? '${minutes}m'
        : '${minutes}m ${remainingSeconds}s';
  }
  return '${remainingSeconds}s';
}

String formatWorkoutDurationSourceLabel(WorkoutDurationSource source) =>
    switch (source) {
      WorkoutDurationSource.activeTimer => 'Active timer',
      WorkoutDurationSource.userEntered => 'User-entered',
      WorkoutDurationSource.estimated => 'Estimated',
      WorkoutDurationSource.legacyUnspecified => 'Legacy (unspecified)',
      WorkoutDurationSource.none => 'Not recorded',
    };

/// Formats a session's duration alongside its provenance so estimated and
/// legacy-unspecified rows are never presented as measured or recorded.
String formatWorkoutSessionDuration(WorkoutSession session) {
  final seconds = session.recordedDurationSeconds;
  if (seconds == null || session.durationSource == WorkoutDurationSource.none) {
    return 'Duration not recorded';
  }
  final value = formatWorkoutDurationValue(seconds);
  return '${formatWorkoutDurationSourceLabel(session.durationSource)} $value';
}

String formatWorkoutDurationTileLabel(WorkoutSession session) {
  final seconds = session.recordedDurationSeconds;
  if (seconds == null || session.durationSource == WorkoutDurationSource.none) {
    return 'Duration';
  }
  return switch (session.durationSource) {
    WorkoutDurationSource.activeTimer => 'Active-timer duration',
    WorkoutDurationSource.userEntered => 'User-entered duration',
    WorkoutDurationSource.estimated => 'Estimated duration',
    WorkoutDurationSource.legacyUnspecified => 'Legacy duration',
    WorkoutDurationSource.none => 'Duration',
  };
}

String formatWorkoutSetLoad(WorkoutSet set, {bool includeCanonicalKg = true}) {
  return _formatResolvedLoad(
    loadType: set.loadType,
    loadValue: set.loadValue,
    loadUnit: set.loadUnit,
    loadBasis: set.loadBasis,
    weightKg: set.weightKg,
    includeCanonicalKg: includeCanonicalKg,
  );
}

String? formatWorkoutTargetLoad({
  double? targetWeightKg,
  WorkoutLoadType? targetLoadType,
  double? targetLoadValue,
  WorkoutLoadUnit? targetLoadUnit,
  WorkoutLoadBasis? targetLoadBasis,
  bool includeCanonicalKg = true,
}) {
  if (targetLoadType == null) {
    if (targetWeightKg == null) return null;
    final basis = targetLoadBasis ?? WorkoutLoadBasis.legacyUnspecified;
    return _formatResolvedLoad(
      loadType: WorkoutLoadType.mass,
      loadValue: targetWeightKg,
      loadUnit: targetLoadUnit ?? WorkoutLoadUnit.kg,
      loadBasis: basis,
      weightKg: targetWeightKg,
      includeCanonicalKg: includeCanonicalKg,
    );
  }
  if (targetLoadType == WorkoutLoadType.bodyweight) {
    return 'Bodyweight';
  }
  final value = targetLoadValue;
  final unit = targetLoadUnit;
  final basis = targetLoadBasis;
  if (value == null || unit == null || basis == null) {
    if (targetWeightKg != null) {
      return '${formatCompactWorkoutNumber(targetWeightKg)} kg (legacy unspecified)';
    }
    return null;
  }
  return _formatResolvedLoad(
    loadType: targetLoadType,
    loadValue: value,
    loadUnit: unit,
    loadBasis: basis,
    weightKg: targetWeightKg,
    includeCanonicalKg: includeCanonicalKg,
  );
}

String _formatResolvedLoad({
  required WorkoutLoadType loadType,
  required double loadValue,
  required WorkoutLoadUnit loadUnit,
  required WorkoutLoadBasis loadBasis,
  required double? weightKg,
  required bool includeCanonicalKg,
}) {
  switch (loadType) {
    case WorkoutLoadType.mass:
      final valueText = formatCompactWorkoutNumber(loadValue);
      final unitText = formatWorkoutLoadUnit(loadUnit);
      if (loadBasis == WorkoutLoadBasis.legacyUnspecified) {
        final legacyKg = weightKg == null
            ? '$valueText $unitText'
            : '${formatCompactWorkoutNumber(weightKg)} kg';
        return '$legacyKg (legacy unspecified)';
      }
      final basisText = formatWorkoutLoadBasis(loadBasis);
      final base = '$valueText $unitText $basisText';
      if (includeCanonicalKg &&
          weightKg != null &&
          (loadUnit == WorkoutLoadUnit.lb ||
              loadBasis == WorkoutLoadBasis.perHand)) {
        return '$base (${formatCompactWorkoutNumber(weightKg)} kg total)';
      }
      return base;
    case WorkoutLoadType.plateCount:
      final valueText = formatCompactWorkoutNumber(loadValue);
      final noun = loadValue == 1 ? 'plate' : 'plates';
      return '$valueText $noun';
    case WorkoutLoadType.resistanceLevel:
      return 'Level ${formatCompactWorkoutNumber(loadValue)}';
    case WorkoutLoadType.bodyweight:
      return 'Bodyweight';
  }
}

/// Concise load summary for a set list without mixing incompatible load types
/// or presenting non-mass resistance values as kilograms.
String summarizeStrengthSetsLoad(List<WorkoutSet> sets) {
  if (sets.isEmpty) return 'No sets logged';
  final labels = <String>{
    for (final set in sets)
      formatWorkoutSetLoad(set, includeCanonicalKg: false),
  };
  if (labels.length == 1) return labels.first;
  final types = <WorkoutLoadType>{for (final set in sets) set.loadType};
  if (types.length > 1) {
    return 'Mixed load types (${labels.length} values)';
  }
  final hasLegacy = sets.any(
    (set) => set.loadBasis == WorkoutLoadBasis.legacyUnspecified,
  );
  if (hasLegacy) {
    return 'Mixed legacy & explicit loads';
  }
  final type = types.first;
  switch (type) {
    case WorkoutLoadType.bodyweight:
      return 'Bodyweight';
    case WorkoutLoadType.plateCount:
      final values = sets.map((s) => s.loadValue).toList()..sort();
      return '${formatCompactWorkoutNumber(values.first)}–${formatCompactWorkoutNumber(values.last)} plates';
    case WorkoutLoadType.resistanceLevel:
      final values = sets.map((s) => s.loadValue).toList()..sort();
      return 'Levels ${formatCompactWorkoutNumber(values.first)}–${formatCompactWorkoutNumber(values.last)}';
    case WorkoutLoadType.mass:
      final units = <WorkoutLoadUnit>{for (final set in sets) set.loadUnit};
      final bases = <WorkoutLoadBasis>{for (final set in sets) set.loadBasis};
      if (units.length == 1 && bases.length == 1) {
        final values = sets.map((s) => s.loadValue).toList()..sort();
        final unitText = formatWorkoutLoadUnit(units.first);
        final basisText = formatWorkoutLoadBasis(bases.first);
        return '${formatCompactWorkoutNumber(values.first)}–${formatCompactWorkoutNumber(values.last)} $unitText $basisText';
      }
      final weights = sets.map((s) => s.weightKg).whereType<double>().toList()
        ..sort();
      if (weights.isNotEmpty) {
        final min = formatCompactWorkoutNumber(weights.first);
        final max = formatCompactWorkoutNumber(weights.last);
        return weights.first == weights.last
            ? '$min kg total'
            : '$min–$max kg total';
      }
      return 'Mass load';
  }
}

typedef ExerciseDefaultLoad = ({
  WorkoutLoadType loadType,
  WorkoutLoadUnit loadUnit,
  WorkoutLoadBasis? loadBasis,
});

/// Returns catalog-defined load defaults ONLY when explicitly declared on the
/// [Exercise]. Never infers `per_hand` or `total` from an exercise name.
ExerciseDefaultLoad? resolveDefaultLoadForExercise(Exercise? exercise) {
  final type = exercise?.defaultLoadType;
  if (type == null) return null;
  final basis = exercise?.defaultLoadBasis;
  if (basis == WorkoutLoadBasis.legacyUnspecified) return null;
  return switch (type) {
    WorkoutLoadType.mass => (
      loadType: WorkoutLoadType.mass,
      loadUnit: WorkoutLoadUnit.kg,
      loadBasis:
          (basis == WorkoutLoadBasis.total || basis == WorkoutLoadBasis.perHand)
          ? basis
          : null,
    ),
    WorkoutLoadType.plateCount => (
      loadType: WorkoutLoadType.plateCount,
      loadUnit: WorkoutLoadUnit.plate,
      loadBasis: WorkoutLoadBasis.notApplicable,
    ),
    WorkoutLoadType.resistanceLevel => (
      loadType: WorkoutLoadType.resistanceLevel,
      loadUnit: WorkoutLoadUnit.level,
      loadBasis: WorkoutLoadBasis.notApplicable,
    ),
    WorkoutLoadType.bodyweight => (
      loadType: WorkoutLoadType.bodyweight,
      loadUnit: WorkoutLoadUnit.none,
      loadBasis: WorkoutLoadBasis.notApplicable,
    ),
  };
}

/// Returns the canonical total external mass in kg for a valid mass entry, or
/// `null` for non-mass types, invalid inputs, or unspecified bases.
double? previewCanonicalTotalMassKg({
  required String rawValue,
  required WorkoutLoadType? loadType,
  required WorkoutLoadUnit loadUnit,
  required WorkoutLoadBasis? loadBasis,
}) {
  if (loadType != WorkoutLoadType.mass) return null;
  if (loadUnit != WorkoutLoadUnit.kg && loadUnit != WorkoutLoadUnit.lb) {
    return null;
  }
  if (loadBasis == null ||
      (loadBasis != WorkoutLoadBasis.total &&
          loadBasis != WorkoutLoadBasis.perHand)) {
    return null;
  }
  final parsed = double.tryParse(rawValue.trim());
  if (parsed == null || !parsed.isFinite || parsed < 0) return null;
  try {
    return WorkoutLoadNormalizer.normalizeMassKg(
      loadValue: parsed,
      unit: loadUnit,
      basis: loadBasis,
    );
  } on ArgumentError {
    return null;
  }
}

sealed class WorkoutLoadInputResult {
  const WorkoutLoadInputResult();
}

final class WorkoutLoadInputValid extends WorkoutLoadInputResult {
  const WorkoutLoadInputValid(this.load);
  final ResolvedWorkoutLoad? load;
}

final class WorkoutLoadInputInvalid extends WorkoutLoadInputResult {
  const WorkoutLoadInputInvalid(this.message);
  final String message;
}

/// Validates and normalizes user-entered load input using
/// [WorkoutLoadNormalizer] and [resolveRequiredWorkoutLoad] /
/// [resolveOptionalWorkoutLoad]. Always forbids `legacy_unspecified` writes.
WorkoutLoadInputResult validateAndResolveLoadInput({
  required WorkoutLoadType? loadType,
  required String rawValue,
  required WorkoutLoadUnit loadUnit,
  required WorkoutLoadBasis? loadBasis,
  required bool optional,
}) {
  if (loadType == null) {
    if (optional) return const WorkoutLoadInputValid(null);
    return const WorkoutLoadInputInvalid('Select a load type.');
  }
  if (loadType == WorkoutLoadType.bodyweight) {
    final resolved = resolveRequiredWorkoutLoad(
      weightKg: null,
      loadType: WorkoutLoadType.bodyweight,
      loadValue: 0,
      loadUnit: WorkoutLoadUnit.none,
      loadBasis: WorkoutLoadBasis.notApplicable,
      allowLegacyUnspecified: false,
      weightField: 'weight_kg',
      loadField: 'load',
    );
    return WorkoutLoadInputValid(resolved);
  }

  final trimmed = rawValue.trim();
  if (trimmed.isEmpty) {
    if (optional) return const WorkoutLoadInputValid(null);
    return WorkoutLoadInputInvalid(switch (loadType) {
      WorkoutLoadType.mass => 'Enter a non-negative weight.',
      WorkoutLoadType.plateCount => 'Enter a non-negative plate count.',
      WorkoutLoadType.resistanceLevel =>
        'Enter a non-negative resistance level.',
      WorkoutLoadType.bodyweight => '',
    });
  }

  final parsed = double.tryParse(trimmed);
  if (parsed == null || !parsed.isFinite) {
    return const WorkoutLoadInputInvalid('Enter a valid number.');
  }
  if (parsed < 0) {
    return WorkoutLoadInputInvalid(switch (loadType) {
      WorkoutLoadType.mass => 'Weight must be 0 or more.',
      WorkoutLoadType.plateCount => 'Plate count must be 0 or more.',
      WorkoutLoadType.resistanceLevel => 'Resistance level must be 0 or more.',
      WorkoutLoadType.bodyweight => '',
    });
  }
  if (parsed > maxWorkoutLoadValue) {
    return WorkoutLoadInputInvalid(
      'Enter a value up to ${formatCompactWorkoutNumber(maxWorkoutLoadValue)}.',
    );
  }

  switch (loadType) {
    case WorkoutLoadType.mass:
      if (loadUnit != WorkoutLoadUnit.kg && loadUnit != WorkoutLoadUnit.lb) {
        return const WorkoutLoadInputInvalid('Select kg or lb for mass.');
      }
      if (loadBasis == WorkoutLoadBasis.legacyUnspecified) {
        return const WorkoutLoadInputInvalid(
          'Choose Total or Per hand before saving.',
        );
      }
      if (loadBasis == null ||
          (loadBasis != WorkoutLoadBasis.total &&
              loadBasis != WorkoutLoadBasis.perHand)) {
        return const WorkoutLoadInputInvalid(
          'Select Total or Per hand load basis.',
        );
      }
      try {
        final canonicalKg = WorkoutLoadNormalizer.normalizeMassKg(
          loadValue: parsed,
          unit: loadUnit,
          basis: loadBasis,
        );
        final resolved = resolveRequiredWorkoutLoad(
          weightKg: canonicalKg,
          loadType: WorkoutLoadType.mass,
          loadValue: parsed,
          loadUnit: loadUnit,
          loadBasis: loadBasis,
          allowLegacyUnspecified: false,
          weightField: 'weight_kg',
          loadField: 'load',
        );
        return WorkoutLoadInputValid(resolved);
      } on ArgumentError {
        return WorkoutLoadInputInvalid(
          'Normalized mass exceeds ${formatCompactWorkoutNumber(maxWorkoutMassKg)} kg.',
        );
      } on WorkoutValidationException {
        return const WorkoutLoadInputInvalid(
          'Check the load value, unit, and basis.',
        );
      }
    case WorkoutLoadType.plateCount:
      try {
        final resolved = resolveRequiredWorkoutLoad(
          weightKg: null,
          loadType: WorkoutLoadType.plateCount,
          loadValue: parsed,
          loadUnit: WorkoutLoadUnit.plate,
          loadBasis: WorkoutLoadBasis.notApplicable,
          allowLegacyUnspecified: false,
          weightField: 'weight_kg',
          loadField: 'load',
        );
        return WorkoutLoadInputValid(resolved);
      } on WorkoutValidationException {
        return const WorkoutLoadInputInvalid('Check the entered plate count.');
      }
    case WorkoutLoadType.resistanceLevel:
      try {
        final resolved = resolveRequiredWorkoutLoad(
          weightKg: null,
          loadType: WorkoutLoadType.resistanceLevel,
          loadValue: parsed,
          loadUnit: WorkoutLoadUnit.level,
          loadBasis: WorkoutLoadBasis.notApplicable,
          allowLegacyUnspecified: false,
          weightField: 'weight_kg',
          loadField: 'load',
        );
        return WorkoutLoadInputValid(resolved);
      } on WorkoutValidationException {
        return const WorkoutLoadInputInvalid(
          'Check the entered resistance level.',
        );
      }
    case WorkoutLoadType.bodyweight:
      return const WorkoutLoadInputInvalid('Bodyweight has no numeric value.');
  }
}

/// Default unit/basis helpers when a user switches load type in a form.
WorkoutLoadUnit defaultUnitForLoadType(
  WorkoutLoadType type, {
  WorkoutLoadUnit? currentMassUnit,
}) => switch (type) {
  WorkoutLoadType.mass =>
    (currentMassUnit == WorkoutLoadUnit.lb)
        ? WorkoutLoadUnit.lb
        : WorkoutLoadUnit.kg,
  WorkoutLoadType.plateCount => WorkoutLoadUnit.plate,
  WorkoutLoadType.resistanceLevel => WorkoutLoadUnit.level,
  WorkoutLoadType.bodyweight => WorkoutLoadUnit.none,
};

WorkoutLoadBasis? defaultBasisForLoadType(
  WorkoutLoadType type, {
  WorkoutLoadBasis? currentMassBasis,
}) => switch (type) {
  WorkoutLoadType.mass =>
    (currentMassBasis == WorkoutLoadBasis.total ||
            currentMassBasis == WorkoutLoadBasis.perHand)
        ? currentMassBasis
        : null,
  WorkoutLoadType.plateCount ||
  WorkoutLoadType.resistanceLevel ||
  WorkoutLoadType.bodyweight => WorkoutLoadBasis.notApplicable,
};
