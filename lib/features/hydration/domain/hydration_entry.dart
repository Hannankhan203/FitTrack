import 'hydration_values.dart';

/// One water-consumption event. [consumedDate] is a date-only UTC carrier;
/// [consumedAt] is an absolute UTC timestamp retained for editing/history.
final class HydrationEntry {
  HydrationEntry({
    required String id,
    required String userId,
    required this.amountMl,
    required DateTime consumedDate,
    required DateTime consumedAt,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : id = hydrationUuid(id, 'id'),
       userId = hydrationUuid(userId, 'user_id'),
       consumedDate = hydrationCalendarDate(consumedDate),
       consumedAt = consumedAt.toUtc(),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    validateHydrationAmount(amountMl, 'amount_ml');
    if (updatedAt.isBefore(createdAt)) {
      throw const HydrationValidationException('timestamps');
    }
  }

  final String id;
  final String userId;
  final int amountMl;
  final DateTime consumedDate;
  final DateTime consumedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'user_id': userId,
    'amount_ml': amountMl,
    'consumed_date': formatHydrationDate(consumedDate),
    'consumed_at': consumedAt.toIso8601String(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory HydrationEntry.fromJson(Map<String, dynamic> json) => HydrationEntry(
    id: hydrationRequiredString(json, 'id'),
    userId: hydrationRequiredString(json, 'user_id'),
    amountMl: hydrationRequiredInt(json, 'amount_ml'),
    consumedDate: parseHydrationDate(json['consumed_date']),
    consumedAt: hydrationRequiredTimestamp(json, 'consumed_at'),
    createdAt: hydrationRequiredTimestamp(json, 'created_at'),
    updatedAt: hydrationRequiredTimestamp(json, 'updated_at'),
  );

  HydrationEntry copyWith({int? amountMl}) => HydrationEntry(
    id: id,
    userId: userId,
    amountMl: amountMl ?? this.amountMl,
    consumedDate: consumedDate,
    consumedAt: consumedAt,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );

  @override
  bool operator ==(Object other) =>
      other is HydrationEntry &&
      id == other.id &&
      userId == other.userId &&
      amountMl == other.amountMl &&
      consumedDate == other.consumedDate &&
      consumedAt == other.consumedAt &&
      createdAt == other.createdAt &&
      updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    userId,
    amountMl,
    consumedDate,
    consumedAt,
    createdAt,
    updatedAt,
  );
}

/// Validated input has no owner field; the repository derives it from session.
final class HydrationEntryDraft {
  HydrationEntryDraft({
    required this.amountMl,
    required DateTime consumedDate,
    required DateTime consumedAt,
  }) : consumedDate = validateHydrationEntryDate(consumedDate),
       consumedAt = consumedAt.toUtc() {
    validateHydrationAmount(amountMl, 'amount_ml');
  }

  final int amountMl;
  final DateTime consumedDate;
  final DateTime consumedAt;

  Map<String, Object?> toDatabaseJson() => {
    'amount_ml': amountMl,
    'consumed_date': formatHydrationDate(consumedDate),
    'consumed_at': consumedAt.toIso8601String(),
  };

  factory HydrationEntryDraft.editing(
    HydrationEntry entry, {
    required int amountMl,
  }) => HydrationEntryDraft(
    amountMl: amountMl,
    consumedDate: entry.consumedDate,
    consumedAt: entry.consumedAt,
  );
}
