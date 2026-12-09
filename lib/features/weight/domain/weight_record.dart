import 'weight_values.dart';

/// One user-entered body-weight measurement. [measuredOn] is a date-only UTC
/// carrier; audit timestamps are UTC instants and are not used as that date.
final class WeightRecord {
  WeightRecord({
    required String id,
    required String ownerUserId,
    required double weightKg,
    required DateTime measuredOn,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : id = weightUuid(id, 'id'),
       ownerUserId = weightUuid(ownerUserId, 'owner_user_id'),
       weightKg = validateWeightKg(weightKg, 'weight_kg'),
       measuredOn = validateWeightMeasurementDate(measuredOn),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    validateWeightTimestamps(this.createdAt, this.updatedAt);
  }

  final String id;
  final String ownerUserId;
  final double weightKg;
  final DateTime measuredOn;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerUserId,
    'weight_kg': weightKg,
    'measured_on': formatWeightDate(measuredOn),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory WeightRecord.fromJson(Map<String, dynamic> json) => WeightRecord(
    id: weightRequiredString(json, 'id'),
    ownerUserId: weightRequiredString(json, 'owner_user_id'),
    weightKg: weightRequiredNumber(json, 'weight_kg'),
    measuredOn: parseWeightDate(json['measured_on']),
    createdAt: weightRequiredTimestamp(json, 'created_at'),
    updatedAt: weightRequiredTimestamp(json, 'updated_at'),
  );

  @override
  bool operator ==(Object other) =>
      other is WeightRecord &&
      id == other.id &&
      ownerUserId == other.ownerUserId &&
      weightKg == other.weightKg &&
      measuredOn == other.measuredOn &&
      createdAt == other.createdAt &&
      updatedAt == other.updatedAt;

  @override
  int get hashCode =>
      Object.hash(id, ownerUserId, weightKg, measuredOn, createdAt, updatedAt);
}

/// Input carries no owner or row identity. Edits preserve [measuredOn] and
/// [createdAt] by starting from [editing]; the repository preserves the row ID.
final class WeightRecordDraft {
  WeightRecordDraft({required double weightKg, required DateTime measuredOn})
    : weightKg = validateWeightKg(weightKg, 'weight_kg'),
      measuredOn = validateWeightMeasurementDate(measuredOn);

  final double weightKg;
  final DateTime measuredOn;

  factory WeightRecordDraft.editing(
    WeightRecord record, {
    required double weightKg,
  }) => WeightRecordDraft(weightKg: weightKg, measuredOn: record.measuredOn);

  Map<String, Object?> toDatabaseJson() => {
    'weight_kg': weightKg,
    'measured_on': formatWeightDate(measuredOn),
  };
}
