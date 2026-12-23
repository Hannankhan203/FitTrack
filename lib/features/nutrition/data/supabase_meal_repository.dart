import 'dart:math';

import '../../steps/domain/daily_steps_values.dart';
import '../domain/meal_entry.dart';
import '../domain/meal_repository.dart';
import 'meal_gateway.dart';

class SupabaseMealRepository implements MealRepository {
  const SupabaseMealRepository(this._gateway);
  final MealGateway _gateway;
  String? get _owner => _validUuid(_gateway.authenticatedUserId)
      ? _gateway.authenticatedUserId
      : null;

  @override
  String? get currentUserId => _owner;

  @override
  Future<MealRepositoryResult<MealEntry>> add(MealEntryDraft draft) async {
    final owner = _owner;
    if (owner == null) {
      return _failure(MealRepositoryFailureKind.unauthenticated);
    }
    final now = DateTime.now().toUtc();
    final MealEntry proposed;
    try {
      proposed = MealEntry(
        id: _uuid(),
        ownerUserId: owner,
        foodId: draft.foodId,
        foodName: draft.foodName,
        mealType: draft.mealType,
        calendarDate: draft.calendarDate,
        quantityGrams: draft.quantityGrams,
        nutrition: draft.nutrition,
        createdAt: now,
        updatedAt: now,
      );
    } on Object {
      return _failure(MealRepositoryFailureKind.invalidData);
    }
    final result = await _capture(
      owner,
      () => _gateway.insert(owner, proposed.toDatabaseJson()),
    );
    if (result case MealRepositoryFailure<MealDataRow>(:final kind)) {
      return _failure(kind);
    }
    return _decode(
      (result as MealRepositorySuccess<MealDataRow>).value,
      owner,
    );
  }

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listForDate(
    DateTime date, {
    MealType? mealType,
    int limit = 100,
  }) async {
    final owner = _owner;
    if (owner == null) {
      return _failure(MealRepositoryFailureKind.unauthenticated);
    }
    if (limit < 1 || limit > 200) {
      return _failure(MealRepositoryFailureKind.invalidData);
    }
    final calendarDate = stepsCalendarDate(date);
    if (calendarDate.isAfter(_today())) {
      return _failure(MealRepositoryFailureKind.invalidData);
    }
    final rows = await _capture(
      owner,
      () => _gateway.selectDate(
        owner,
        formatStepsDate(calendarDate),
        mealType: mealType?.id,
        limit: limit,
      ),
    );
    if (rows case MealRepositoryFailure<List<MealDataRow>>(:final kind)) {
      return _failure(kind);
    }
    return _decodeList(
      (rows as MealRepositorySuccess<List<MealDataRow>>).value,
      owner,
      orderedAscending: true,
    );
  }

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async {
    final owner = _owner;
    if (owner == null) {
      return _failure(MealRepositoryFailureKind.unauthenticated);
    }
    if (limit < 1 || limit > 100) {
      return _failure(MealRepositoryFailureKind.invalidData);
    }
    final start = stepsCalendarDate(from), end = stepsCalendarDate(through);
    if (start.isAfter(end) || end.isAfter(_today())) {
      return _failure(MealRepositoryFailureKind.invalidData);
    }
    if (before != null &&
        (!_sameUuid(before.ownerUserId, owner) ||
            before.calendarDate.isBefore(start) ||
            before.calendarDate.isAfter(end))) {
      return _failure(MealRepositoryFailureKind.invalidData);
    }
    final rows = await _capture(
      owner,
      () => _gateway.selectHistory(
        owner,
        from: formatStepsDate(start),
        through: formatStepsDate(end),
        mealType: mealType?.id,
        beforeDate: before == null
            ? null
            : formatStepsDate(before.calendarDate),
        beforeCreatedAt: before?.createdAt.toIso8601String(),
        beforeId: before?.id,
        limit: limit,
      ),
    );
    if (rows case MealRepositoryFailure<List<MealDataRow>>(:final kind)) {
      return _failure(kind);
    }
    return _decodeList(
      (rows as MealRepositorySuccess<List<MealDataRow>>).value,
      owner,
      orderedAscending: false,
    );
  }

  @override
  Future<MealRepositoryResult<MealEntry>> update(
    String id,
    MealEntryDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async {
    final owner = _owner;
    if (owner == null) {
      return _failure(MealRepositoryFailureKind.unauthenticated);
    }
    if (!_validUuid(id)) return _failure(MealRepositoryFailureKind.invalidData);
    final values = <String, Object?>{
      'food_id': draft.foodId,
      'food_name_snapshot': draft.foodName,
      'meal_type': draft.mealType.id,
      'calendar_date': formatStepsDate(draft.calendarDate),
      'quantity_grams': draft.quantityGrams,
      'calories_kcal': draft.nutrition.caloriesKcal,
      'protein_g': draft.nutrition.proteinG,
      'carbohydrates_g': draft.nutrition.carbohydratesG,
      'fat_g': draft.nutrition.fatG,
      'fiber_g': draft.nutrition.fiberG,
      'sugar_g': draft.nutrition.sugarG,
      'saturated_fat_g': draft.nutrition.saturatedFatG,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final result = await _capture(
      owner,
      () => _gateway.update(
        owner,
        id,
        values,
        expectedUpdatedAt: expectedUpdatedAt,
      ),
    );
    if (result case MealRepositoryFailure<MealDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as MealRepositorySuccess<MealDataRow?>).value;
    if (row == null) {
      return _failure(
        expectedUpdatedAt == null
            ? MealRepositoryFailureKind.notFound
            : MealRepositoryFailureKind.conflict,
      );
    }
    return _decode(row, owner, expectedId: id);
  }

  @override
  Future<MealRepositoryResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    final owner = _owner;
    if (owner == null) {
      return _failure(MealRepositoryFailureKind.unauthenticated);
    }
    if (!_validUuid(id)) return _failure(MealRepositoryFailureKind.invalidData);
    final result = await _capture(
      owner,
      () => _gateway.delete(owner, id, expectedUpdatedAt: expectedUpdatedAt),
    );
    if (result case MealRepositoryFailure<bool>(:final kind)) {
      return _failure(kind);
    }
    return (result as MealRepositorySuccess<bool>).value
        ? const MealRepositorySuccess(null)
        : _failure(
            expectedUpdatedAt == null
                ? MealRepositoryFailureKind.notFound
                : MealRepositoryFailureKind.conflict,
          );
  }

  Future<MealRepositoryResult<T>> _capture<T>(
    String owner,
    Future<T> Function() action,
  ) async {
    try {
      final value = await action();
      return _sameUuid(_gateway.authenticatedUserId, owner)
          ? MealRepositorySuccess(value)
          : _failure(MealRepositoryFailureKind.ownershipMismatch);
    } on MealGatewayException catch (error) {
      return _failure(error.kind);
    } on Object {
      return _failure(
        _sameUuid(_gateway.authenticatedUserId, owner)
            ? MealRepositoryFailureKind.unexpected
            : MealRepositoryFailureKind.ownershipMismatch,
      );
    }
  }

  MealRepositoryResult<MealEntry> _decode(
    MealDataRow row,
    String owner, {
    String? expectedId,
  }) {
    try {
      final entry = MealEntry.fromJson(row);
      if (!_sameUuid(entry.ownerUserId, owner) ||
          (expectedId != null && entry.id != expectedId)) {
        return _failure(MealRepositoryFailureKind.ownershipMismatch);
      }
      return MealRepositorySuccess(entry);
    } on Object {
      return _failure(MealRepositoryFailureKind.invalidData);
    }
  }

  MealRepositoryResult<List<MealEntry>> _decodeList(
    List<MealDataRow> rows,
    String owner, {
    required bool orderedAscending,
  }) {
    try {
      final entries = rows
          .map((row) => MealEntry.fromJson(row))
          .toList(growable: false);
      if (entries.any((entry) => !_sameUuid(entry.ownerUserId, owner))) {
        return _failure(MealRepositoryFailureKind.ownershipMismatch);
      }
      for (var i = 1; i < entries.length; i++) {
        final previous = entries[i - 1], current = entries[i];
        final cmp = previous.calendarDate.compareTo(current.calendarDate);
        if ((orderedAscending && cmp != 0) || (!orderedAscending && cmp < 0)) {
          return _failure(MealRepositoryFailureKind.invalidData);
        }
      }
      return MealRepositorySuccess(List.unmodifiable(entries));
    } on Object {
      return _failure(MealRepositoryFailureKind.invalidData);
    }
  }

  bool _sameUuid(Object? left, String right) =>
      left is String && left.toLowerCase() == right.toLowerCase();

  MealRepositoryFailure<T> _failure<T>(MealRepositoryFailureKind kind) =>
      MealRepositoryFailure(kind);
}

DateTime _today() {
  final now = DateTime.now();
  return stepsCalendarDate(now);
}

bool _validUuid(String? value) =>
    value != null &&
    RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    ).hasMatch(value);
String _uuid() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
