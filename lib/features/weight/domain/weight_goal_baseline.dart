import 'weight_goal.dart';
import 'weight_record.dart';
import 'weight_values.dart';

/// Runtime provenance for the starting baseline used in goal progress.
enum WeightGoalBaselineSource {
  goalSnapshot,
  weightRecord,
  profileCurrentWeight,
  fitnessTargetsCurrentWeight,
}

final class WeightGoalBaselineResolution {
  const WeightGoalBaselineResolution({
    required this.startingWeightKg,
    required this.source,
    required this.snapshotSource,
    required this.baselineRecord,
    required this.latestComparisonRecord,
    required this.latestRecordedRecord,
    required this.baselineUnavailable,
    required this.insufficientMeasurementHistory,
  });

  final double? startingWeightKg;
  final WeightGoalBaselineSource? source;
  final WeightGoalStartingWeightSource? snapshotSource;
  final WeightRecord? baselineRecord;
  final WeightRecord? latestComparisonRecord;
  final WeightRecord? latestRecordedRecord;
  final bool baselineUnavailable;
  final bool insufficientMeasurementHistory;
}

/// Resolves the baseline weight and comparison measurement using the explicit
/// priority policy:
/// 1. Valid persisted starting-weight snapshot on [goal].
/// 2. Most recent valid actual [WeightRecord] recorded on or before
///    [goal.goalCreatedOn].
/// 3. Valid existing [profileWeightKg] (`FitnessProfile.currentWeightKg`) or
///    [fitnessTargetsWeightKg] (`FitnessTargets.currentWeightKg`).
WeightGoalBaselineResolution resolveWeightGoalBaseline({
  required WeightGoal? goal,
  required Iterable<WeightRecord> records,
  double? profileWeightKg,
  double? fitnessTargetsWeightKg,
  bool isPartial = false,
  DateTime? now,
}) {
  final today = _calendarDate(now ?? DateTime.now());
  final unique = <String, WeightRecord>{};
  for (final record in records) {
    if (!record.measuredOn.isAfter(today) &&
        record.weightKg.isFinite &&
        record.weightKg >= minWeightKg &&
        record.weightKg <= maxWeightKg) {
      unique.putIfAbsent(record.id, () => record);
    }
  }
  final all = unique.values.toList()..sort(_compareWeightChronological);
  final latestRecorded = all.isEmpty ? null : all.last;

  if (goal == null) {
    return WeightGoalBaselineResolution(
      startingWeightKg: null,
      source: null,
      snapshotSource: null,
      baselineRecord: null,
      latestComparisonRecord: latestRecorded,
      latestRecordedRecord: latestRecorded,
      baselineUnavailable: false,
      insufficientMeasurementHistory: false,
    );
  }

  // Priority 1: Valid persisted snapshot on the goal itself.
  if (goal.startingWeightKg != null) {
    final snapshotSource = goal.startingWeightSource;
    final onlySingleRecordUsedAsSnapshot =
        snapshotSource == WeightGoalStartingWeightSource.weightRecord &&
        all.length == 1 &&
        !all.first.measuredOn.isAfter(_calendarDate(goal.goalCreatedOn));
    final insufficient = all.isEmpty || onlySingleRecordUsedAsSnapshot;
    return WeightGoalBaselineResolution(
      startingWeightKg: goal.startingWeightKg,
      source: WeightGoalBaselineSource.goalSnapshot,
      snapshotSource: snapshotSource,
      baselineRecord: null,
      latestComparisonRecord: all.isEmpty ? null : all.last,
      latestRecordedRecord: latestRecorded,
      baselineUnavailable: false,
      insufficientMeasurementHistory: insufficient,
    );
  }

  final goalDate = _calendarDate(goal.goalCreatedOn);
  final preGoal = <WeightRecord>[];
  final onGoal = <WeightRecord>[];
  final afterGoal = <WeightRecord>[];
  for (final record in all) {
    if (record.measuredOn.isBefore(goalDate)) {
      preGoal.add(record);
    } else if (record.measuredOn == goalDate) {
      onGoal.add(record);
    } else {
      afterGoal.add(record);
    }
  }

  // Priority 2: Most recent actual weight measurement on or before goal date.
  // When measurements exist strictly on goalDate with no earlier/later rows,
  // use the earliest on-day entry as the baseline so same-day updates still
  // compare earliest -> latest cleanly.
  if (preGoal.isNotEmpty || onGoal.isNotEmpty) {
    final WeightRecord baselineRecord;
    if (preGoal.isEmpty && afterGoal.isEmpty && onGoal.length >= 2) {
      baselineRecord = onGoal.first;
    } else if (onGoal.isNotEmpty) {
      baselineRecord = onGoal.last;
    } else {
      baselineRecord = preGoal.last;
    }
    final latestComparison = all.last;
    final insufficient = latestComparison.id == baselineRecord.id;
    return WeightGoalBaselineResolution(
      startingWeightKg: baselineRecord.weightKg,
      source: WeightGoalBaselineSource.weightRecord,
      snapshotSource: WeightGoalStartingWeightSource.weightRecord,
      baselineRecord: baselineRecord,
      latestComparisonRecord: latestComparison,
      latestRecordedRecord: latestRecorded,
      baselineUnavailable: false,
      insufficientMeasurementHistory: insufficient,
    );
  }

  // When history is partial and no snapshot or loaded record on/before the goal
  // date exists, older weight_records before the goal date may be missing.
  if (isPartial) {
    return WeightGoalBaselineResolution(
      startingWeightKg: null,
      source: null,
      snapshotSource: null,
      baselineRecord: null,
      latestComparisonRecord: latestRecorded,
      latestRecordedRecord: latestRecorded,
      baselineUnavailable: true,
      insufficientMeasurementHistory: all.isEmpty,
    );
  }

  // Priority 3: Valid existing profile or fitness-target current weight.
  final validProfileWeight = _validCanonicalWeight(profileWeightKg);
  if (validProfileWeight != null) {
    return WeightGoalBaselineResolution(
      startingWeightKg: validProfileWeight,
      source: WeightGoalBaselineSource.profileCurrentWeight,
      snapshotSource: WeightGoalStartingWeightSource.profileCurrentWeight,
      baselineRecord: null,
      latestComparisonRecord: latestRecorded,
      latestRecordedRecord: latestRecorded,
      baselineUnavailable: false,
      insufficientMeasurementHistory: latestRecorded == null,
    );
  }

  final validTargetWeight = _validCanonicalWeight(fitnessTargetsWeightKg);
  if (validTargetWeight != null) {
    return WeightGoalBaselineResolution(
      startingWeightKg: validTargetWeight,
      source: WeightGoalBaselineSource.fitnessTargetsCurrentWeight,
      snapshotSource:
          WeightGoalStartingWeightSource.fitnessTargetsCurrentWeight,
      baselineRecord: null,
      latestComparisonRecord: latestRecorded,
      latestRecordedRecord: latestRecorded,
      baselineUnavailable: false,
      insufficientMeasurementHistory: latestRecorded == null,
    );
  }

  return WeightGoalBaselineResolution(
    startingWeightKg: null,
    source: null,
    snapshotSource: null,
    baselineRecord: null,
    latestComparisonRecord: latestRecorded,
    latestRecordedRecord: latestRecorded,
    baselineUnavailable: true,
    insufficientMeasurementHistory: all.isEmpty,
  );
}

/// Resolves a starting weight snapshot candidate when creating a goal draft for
/// [goalCreatedOn]. Prefers actual `weight_records` on or before the goal date,
/// falling back to saved profile or fitness-target current weight.
({double startingWeightKg, WeightGoalStartingWeightSource source})?
resolveWeightGoalDraftBaseline({
  required DateTime goalCreatedOn,
  required Iterable<WeightRecord> records,
  double? profileWeightKg,
  double? fitnessTargetsWeightKg,
  DateTime? now,
}) {
  final today = _calendarDate(now ?? DateTime.now());
  final goalDate = _calendarDate(goalCreatedOn);
  final candidates = <WeightRecord>[];
  for (final record in records) {
    if (!record.measuredOn.isAfter(today) &&
        !record.measuredOn.isAfter(goalDate) &&
        record.weightKg.isFinite &&
        record.weightKg >= minWeightKg &&
        record.weightKg <= maxWeightKg) {
      candidates.add(record);
    }
  }
  if (candidates.isNotEmpty) {
    candidates.sort(_compareWeightChronological);
    final selected = candidates.last;
    return (
      startingWeightKg: validateWeightKg(
        selected.weightKg,
        'starting_weight_kg',
      ),
      source: WeightGoalStartingWeightSource.weightRecord,
    );
  }
  final validProfileWeight = _validCanonicalWeight(profileWeightKg);
  if (validProfileWeight != null) {
    return (
      startingWeightKg: validProfileWeight,
      source: WeightGoalStartingWeightSource.profileCurrentWeight,
    );
  }
  final validTargetsWeight = _validCanonicalWeight(fitnessTargetsWeightKg);
  if (validTargetsWeight != null) {
    return (
      startingWeightKg: validTargetsWeight,
      source: WeightGoalStartingWeightSource.fitnessTargetsCurrentWeight,
    );
  }
  return null;
}

double? _validCanonicalWeight(double? value) {
  if (value == null ||
      !value.isFinite ||
      value < minWeightKg ||
      value > maxWeightKg) {
    return null;
  }
  final scaled = value * 100;
  return (scaled.round() / 100).clamp(minWeightKg, maxWeightKg).toDouble();
}

int _compareWeightChronological(WeightRecord a, WeightRecord b) {
  final date = a.measuredOn.compareTo(b.measuredOn);
  if (date != 0) return date;
  final created = a.createdAt.compareTo(b.createdAt);
  return created != 0 ? created : a.id.compareTo(b.id);
}

DateTime _calendarDate(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);
