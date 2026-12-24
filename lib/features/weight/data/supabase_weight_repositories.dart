import '../domain/weight_goal.dart';
import '../domain/weight_record.dart';
import '../domain/weight_repository.dart';
import '../domain/weight_values.dart';
import 'weight_gateway.dart';

class SupabaseWeightRecordRepository implements WeightRecordRepository {
  const SupabaseWeightRecordRepository(this._gateway);
  final WeightGateway _gateway;

  String? get _owner => _validOwner(_gateway.authenticatedUserId);

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) async {
    final owner = _owner;
    if (owner == null) return _failure(WeightFailureKind.unauthenticated);
    final result = await _capture(
      owner,
      () => _gateway.insertRecord(owner, draft.toDatabaseJson()),
    );
    if (result case WeightFailure<WeightDataRow>(:final kind)) {
      return _failure(kind);
    }
    return _decode(
      (result as WeightSuccess<WeightDataRow>).value,
      owner,
      expectedDate: draft.measuredOn,
    );
  }

  @override
  Future<WeightResult<WeightRecord?>> get(String id) async {
    final owner = _owner;
    if (owner == null) return _failure(WeightFailureKind.unauthenticated);
    if (!_isUuid(id)) return _failure(WeightFailureKind.invalidData);
    final result = await _capture(
      owner,
      () => _gateway.selectRecord(owner, id),
    );
    if (result case WeightFailure<WeightDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as WeightSuccess<WeightDataRow?>).value;
    if (row == null) return const WeightSuccess(null);
    final decoded = _decode(row, owner, expectedId: id);
    if (decoded case WeightFailure<WeightRecord>(:final kind)) {
      return _failure(kind);
    }
    return WeightSuccess((decoded as WeightSuccess<WeightRecord>).value);
  }

  @override
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    final owner = _owner;
    if (owner == null) return _failure(WeightFailureKind.unauthenticated);
    if (!_isUuid(id)) return _failure(WeightFailureKind.invalidData);
    final result = await _capture(
      owner,
      () => _gateway.updateRecord(
        owner,
        id,
        draft.toDatabaseJson(),
        expectedUpdatedAt: expectedUpdatedAt,
      ),
    );
    if (result case WeightFailure<WeightDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as WeightSuccess<WeightDataRow?>).value;
    if (row == null) return _failure(await _missingOrConflict(owner, id));
    return _decode(row, owner, expectedId: id, expectedDate: draft.measuredOn);
  }

  @override
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    final owner = _owner;
    if (owner == null) return _failure(WeightFailureKind.unauthenticated);
    if (!_isUuid(id)) return _failure(WeightFailureKind.invalidData);
    final result = await _capture(
      owner,
      () => _gateway.deleteRecord(
        owner,
        id,
        expectedUpdatedAt: expectedUpdatedAt,
      ),
    );
    if (result case WeightFailure<bool>(:final kind)) return _failure(kind);
    if ((result as WeightSuccess<bool>).value) return const WeightSuccess(null);
    return _failure(await _missingOrConflict(owner, id));
  }

  Future<WeightFailureKind> _missingOrConflict(String owner, String id) async {
    final current = await get(id);
    if (!_sameUser(owner)) return WeightFailureKind.ownershipMismatch;
    if (current case WeightSuccess<WeightRecord?>(value: final value?)
        when _sameUuid(value.ownerUserId, owner)) {
      return WeightFailureKind.conflict;
    }
    if (current case WeightFailure<WeightRecord?>(:final kind)) return kind;
    return WeightFailureKind.notFound;
  }

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async {
    final owner = _owner;
    if (owner == null) return _failure(WeightFailureKind.unauthenticated);
    final DateTime? start;
    final DateTime? end;
    final DateTime? cursor;
    try {
      start = from == null ? null : weightCalendarDate(from);
      end = through == null ? null : weightCalendarDate(through);
      cursor = beforeDate == null ? null : weightCalendarDate(beforeDate);
    } on WeightValidationException {
      return _failure(WeightFailureKind.invalidData);
    }
    final invalidCursor =
        ((cursor == null) != (beforeId == null)) ||
        (cursor != null &&
            (!_isUuid(beforeId ?? '') ||
                (start != null && cursor.isBefore(start)) ||
                (end != null && cursor.isAfter(end))));
    if (limit < 1 ||
        limit > 100 ||
        (start != null && end != null && start.isAfter(end)) ||
        invalidCursor) {
      return _failure(WeightFailureKind.invalidData);
    }
    final result = await _capture(
      owner,
      () => _gateway.selectHistory(
        owner,
        from: start == null ? null : formatWeightDate(start),
        through: end == null ? null : formatWeightDate(end),
        beforeDate: cursor == null ? null : formatWeightDate(cursor),
        beforeId: beforeId,
        limit: limit,
      ),
    );
    if (result case WeightFailure<List<WeightDataRow>>(:final kind)) {
      return _failure(kind);
    }
    try {
      final rows = (result as WeightSuccess<List<WeightDataRow>>).value;
      final records = rows.map((row) => _decodeValue(row, owner)).toList();
      for (var index = 0; index < records.length; index++) {
        final record = records[index];
        if ((start != null && record.measuredOn.isBefore(start)) ||
            (end != null && record.measuredOn.isAfter(end)) ||
            (cursor != null &&
                (record.measuredOn.isAfter(cursor) ||
                    (record.measuredOn == cursor &&
                        record.id.compareTo(beforeId!) >= 0)))) {
          return _failure(WeightFailureKind.invalidData);
        }
        if (index > 0) {
          final prior = records[index - 1];
          if (!prior.measuredOn.isAfter(record.measuredOn)) {
            return _failure(WeightFailureKind.invalidData);
          }
        }
      }
      return WeightSuccess(List.unmodifiable(records));
    } on _WeightOwnershipException {
      return _failure(WeightFailureKind.ownershipMismatch);
    } on WeightValidationException {
      return _failure(WeightFailureKind.invalidData);
    }
  }

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async {
    final owner = _owner;
    if (owner == null) return _failure(WeightFailureKind.unauthenticated);
    final result = await _capture(owner, () => _gateway.selectLatest(owner));
    if (result case WeightFailure<WeightDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as WeightSuccess<WeightDataRow?>).value;
    if (row == null) return const WeightSuccess(null);
    final decoded = _decode(row, owner);
    if (decoded case WeightFailure<WeightRecord>(:final kind)) {
      return _failure(kind);
    }
    return WeightSuccess((decoded as WeightSuccess<WeightRecord>).value);
  }

  WeightResult<WeightRecord> _decode(
    WeightDataRow row,
    String owner, {
    String? expectedId,
    DateTime? expectedDate,
  }) {
    try {
      final record = _decodeValue(row, owner);
      if ((expectedId != null && record.id != expectedId) ||
          (expectedDate != null && record.measuredOn != expectedDate)) {
        return _failure(WeightFailureKind.invalidData);
      }
      return WeightSuccess(record);
    } on _WeightOwnershipException {
      return _failure(WeightFailureKind.ownershipMismatch);
    } on WeightValidationException {
      return _failure(WeightFailureKind.invalidData);
    }
  }

  WeightRecord _decodeValue(WeightDataRow row, String owner) {
    final record = WeightRecord.fromJson(row);
    if (!_sameUuid(record.ownerUserId, owner)) {
      throw const _WeightOwnershipException();
    }
    return record;
  }

  bool _sameUser(String owner) =>
      _sameUuid(_gateway.authenticatedUserId, owner);
  bool _sameUuid(Object? left, String right) =>
      left is String && left.toLowerCase() == right.toLowerCase();
  String? _validOwner(String? id) => id != null && _isUuid(id) ? id : null;
  bool _isUuid(String value) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(value);

  Future<WeightResult<T>> _capture<T>(
    String owner,
    Future<T> Function() action,
  ) async {
    try {
      final value = await action();
      return _sameUser(owner)
          ? WeightSuccess(value)
          : _failure(WeightFailureKind.ownershipMismatch);
    } on WeightGatewayException catch (error) {
      return _failure(_map(error.kind));
    } on WeightValidationException {
      return _failure(WeightFailureKind.invalidData);
    } on Object {
      return _failure(
        _sameUser(owner)
            ? WeightFailureKind.unexpected
            : WeightFailureKind.ownershipMismatch,
      );
    }
  }

  WeightFailureKind _map(WeightGatewayFailureKind kind) => switch (kind) {
    WeightGatewayFailureKind.permissionDenied =>
      WeightFailureKind.permissionDenied,
    WeightGatewayFailureKind.notFound => WeightFailureKind.notFound,
    WeightGatewayFailureKind.invalidData => WeightFailureKind.invalidData,
    WeightGatewayFailureKind.conflict => WeightFailureKind.conflict,
    WeightGatewayFailureKind.unavailable => WeightFailureKind.unavailable,
  };
  WeightFailure<T> _failure<T>(WeightFailureKind kind) => WeightFailure(kind);
}

class SupabaseWeightGoalRepository implements WeightGoalRepository {
  const SupabaseWeightGoalRepository(this._gateway);
  final WeightGateway _gateway;
  String? get _owner => _validOwner(_gateway.authenticatedUserId);

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async {
    final owner = _owner;
    if (owner == null) return _failure(WeightFailureKind.unauthenticated);
    final result = await _capture(owner, () => _gateway.selectGoal(owner));
    if (result case WeightFailure<WeightDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as WeightSuccess<WeightDataRow?>).value;
    if (row == null) return const WeightSuccess(null);
    return _decode(row, owner);
  }

  @override
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) async {
    final owner = _owner;
    if (owner == null) return _failure(WeightFailureKind.unauthenticated);
    final result = await _capture(
      owner,
      () => _gateway.insertGoal(owner, draft.toDatabaseJson()),
    );
    if (result case WeightFailure<WeightDataRow>(:final kind)) {
      return _failure(kind);
    }
    return _decode((result as WeightSuccess<WeightDataRow>).value, owner);
  }

  @override
  Future<WeightResult<WeightGoal>> update(
    String id,
    WeightGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    final owner = _owner;
    if (owner == null) return _failure(WeightFailureKind.unauthenticated);
    if (!_isUuid(id)) return _failure(WeightFailureKind.invalidData);
    final result = await _capture(
      owner,
      () => _gateway.updateGoal(
        owner,
        id,
        draft.toDatabaseJson(),
        expectedUpdatedAt: expectedUpdatedAt,
      ),
    );
    if (result case WeightFailure<WeightDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as WeightSuccess<WeightDataRow?>).value;
    if (row == null) {
      if (!_sameUuid(_gateway.authenticatedUserId, owner)) {
        return _failure(WeightFailureKind.ownershipMismatch);
      }
      final current = await getCurrent();
      if (!_sameUuid(_gateway.authenticatedUserId, owner)) {
        return _failure(WeightFailureKind.ownershipMismatch);
      }
      if (current case WeightSuccess<WeightGoal?>(value: final value?)
          when value.id == id) {
        return _failure(WeightFailureKind.conflict);
      }
      if (current case WeightFailure<WeightGoal?>(:final kind)) {
        return _failure(kind);
      }
      return _failure(WeightFailureKind.notFound);
    }
    final decoded = _decode(row, owner);
    if (decoded case WeightFailure<WeightGoal>(:final kind)) {
      return _failure(kind);
    }
    final goal = (decoded as WeightSuccess<WeightGoal>).value;
    return goal.id == id
        ? WeightSuccess(goal)
        : _failure(WeightFailureKind.invalidData);
  }

  WeightResult<WeightGoal> _decode(WeightDataRow row, String owner) {
    try {
      final goal = WeightGoal.fromJson(row);
      return _sameUuid(goal.ownerUserId, owner)
          ? WeightSuccess(goal)
          : _failure(WeightFailureKind.ownershipMismatch);
    } on WeightValidationException {
      return _failure(WeightFailureKind.invalidData);
    }
  }

  Future<WeightResult<T>> _capture<T>(
    String owner,
    Future<T> Function() action,
  ) async {
    try {
      final value = await action();
      return _sameUuid(_gateway.authenticatedUserId, owner)
          ? WeightSuccess(value)
          : _failure(WeightFailureKind.ownershipMismatch);
    } on WeightGatewayException catch (error) {
      return _failure(switch (error.kind) {
        WeightGatewayFailureKind.permissionDenied =>
          WeightFailureKind.permissionDenied,
        WeightGatewayFailureKind.notFound => WeightFailureKind.notFound,
        WeightGatewayFailureKind.invalidData => WeightFailureKind.invalidData,
        WeightGatewayFailureKind.conflict => WeightFailureKind.conflict,
        WeightGatewayFailureKind.unavailable => WeightFailureKind.unavailable,
      });
    } on WeightValidationException {
      return _failure(WeightFailureKind.invalidData);
    } on Object {
      return _failure(
        _sameUuid(_gateway.authenticatedUserId, owner)
            ? WeightFailureKind.unexpected
            : WeightFailureKind.ownershipMismatch,
      );
    }
  }

  bool _sameUuid(Object? left, String right) =>
      left is String && left.toLowerCase() == right.toLowerCase();

  String? _validOwner(String? id) => id != null && _isUuid(id) ? id : null;
  bool _isUuid(String value) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(value);
  WeightFailure<T> _failure<T>(WeightFailureKind kind) => WeightFailure(kind);
}

final class _WeightOwnershipException implements Exception {
  const _WeightOwnershipException();
}
