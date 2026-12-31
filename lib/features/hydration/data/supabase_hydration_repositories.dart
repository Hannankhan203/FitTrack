import '../domain/hydration_entry.dart';
import '../domain/hydration_goal.dart';
import '../domain/hydration_repository.dart';
import '../domain/hydration_values.dart';
import 'hydration_gateway.dart';

/// Owner-scoped hydration adapters. The authenticated session is the source of
/// the owner ID, and is rechecked after every asynchronous database operation.
class SupabaseHydrationEntryRepository implements HydrationEntryRepository {
  const SupabaseHydrationEntryRepository(this._gateway);
  final HydrationGateway _gateway;

  String? get _owner => _validUser(_gateway.authenticatedUserId);

  String? get currentUserId => _owner;

  @override
  Future<HydrationResult<HydrationEntry>> create(
    HydrationEntryDraft draft,
  ) async {
    final owner = _owner;
    if (owner == null) return _failure(HydrationFailureKind.unauthenticated);
    final result = await _capture(
      owner,
      () => _gateway.insertEntry(owner, draft.toDatabaseJson()),
    );
    if (result case HydrationFailure<HydrationDataRow>(:final kind)) {
      return _failure(kind);
    }
    return _decode(
      (result as HydrationSuccess<HydrationDataRow>).value,
      owner,
      date: draft.consumedDate,
    );
  }

  @override
  Future<HydrationResult<HydrationEntry>> update(
    String id,
    HydrationEntryDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    final owner = _owner;
    if (owner == null) return _failure(HydrationFailureKind.unauthenticated);
    if (!_validUuid(id)) return _failure(HydrationFailureKind.invalidData);
    final result = await _capture(
      owner,
      () => _gateway.updateEntry(
        owner,
        id,
        draft.toDatabaseJson(),
        expectedUpdatedAt: expectedUpdatedAt,
      ),
    );
    if (result case HydrationFailure<HydrationDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as HydrationSuccess<HydrationDataRow?>).value;
    if (row == null) return _failure(HydrationFailureKind.conflict);
    return _decode(row, owner, id: id, date: draft.consumedDate);
  }

  @override
  Future<HydrationResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    final owner = _owner;
    if (owner == null) return _failure(HydrationFailureKind.unauthenticated);
    if (!_validUuid(id)) return _failure(HydrationFailureKind.invalidData);
    final result = await _capture(
      owner,
      () =>
          _gateway.deleteEntry(owner, id, expectedUpdatedAt: expectedUpdatedAt),
    );
    if (result case HydrationFailure<bool>(:final kind)) return _failure(kind);
    return (result as HydrationSuccess<bool>).value
        ? const HydrationSuccess(null)
        : _failure(HydrationFailureKind.conflict);
  }

  @override
  Future<HydrationResult<List<HydrationEntry>>> getForDate(
    DateTime date,
  ) async {
    final owner = _owner;
    if (owner == null) return _failure(HydrationFailureKind.unauthenticated);
    final calendarDate = hydrationCalendarDate(date);
    final result = await _capture(
      owner,
      () => _gateway.selectDate(owner, formatHydrationDate(calendarDate)),
    );
    if (result case HydrationFailure<List<HydrationDataRow>>(:final kind)) {
      return _failure(kind);
    }
    return _decodeList(
      (result as HydrationSuccess<List<HydrationDataRow>>).value,
      owner,
      expectedDate: calendarDate,
    );
  }

  @override
  Future<HydrationResult<List<HydrationEntry>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async {
    final owner = _owner;
    if (owner == null) return _failure(HydrationFailureKind.unauthenticated);
    final start = from == null ? null : hydrationCalendarDate(from);
    final end = through == null ? null : hydrationCalendarDate(through);
    final cursor = beforeDate == null
        ? null
        : hydrationCalendarDate(beforeDate);
    if (limit < 1 ||
        limit > 100 ||
        (start != null && end != null && start.isAfter(end)) ||
        ((cursor == null) != (beforeId == null)) ||
        (cursor != null && !_validUuid(beforeId!))) {
      return _failure(HydrationFailureKind.invalidData);
    }
    final result = await _capture(
      owner,
      () => _gateway.selectHistory(
        owner,
        from: start == null ? null : formatHydrationDate(start),
        through: end == null ? null : formatHydrationDate(end),
        beforeDate: cursor == null ? null : formatHydrationDate(cursor),
        beforeId: beforeId,
        limit: limit,
      ),
    );
    if (result case HydrationFailure<List<HydrationDataRow>>(:final kind)) {
      return _failure(kind);
    }
    return _decodeList(
      (result as HydrationSuccess<List<HydrationDataRow>>).value,
      owner,
    );
  }

  @override
  Future<HydrationResult<int>> totalForDate(DateTime date) async {
    final result = await getForDate(date);
    if (result case HydrationFailure<List<HydrationEntry>>(:final kind)) {
      return _failure(kind);
    }
    var total = 0;
    for (final entry
        in (result as HydrationSuccess<List<HydrationEntry>>).value) {
      if (total > 0x7fffffff - entry.amountMl) {
        return _failure(HydrationFailureKind.invalidData);
      }
      total += entry.amountMl;
    }
    return HydrationSuccess(total);
  }

  HydrationResult<List<HydrationEntry>> _decodeList(
    List<HydrationDataRow> rows,
    String owner, {
    DateTime? expectedDate,
  }) {
    try {
      final entries = rows.map((row) => HydrationEntry.fromJson(row)).toList();
      if (entries.any(
        (entry) =>
            !_sameUuid(entry.userId, owner) ||
            (expectedDate != null && entry.consumedDate != expectedDate),
      )) {
        return _failure(HydrationFailureKind.ownershipMismatch);
      }
      for (var i = 1; i < entries.length; i++) {
        final prior = entries[i - 1];
        final current = entries[i];
        if (prior.consumedDate.isBefore(current.consumedDate) ||
            (prior.consumedDate == current.consumedDate &&
                prior.id.compareTo(current.id) <= 0 &&
                expectedDate == null)) {
          return _failure(HydrationFailureKind.invalidData);
        }
      }
      return HydrationSuccess(List.unmodifiable(entries));
    } on HydrationValidationException {
      return _failure(HydrationFailureKind.invalidData);
    } on FormatException {
      return _failure(HydrationFailureKind.invalidData);
    } on ArgumentError {
      return _failure(HydrationFailureKind.invalidData);
    } on TypeError {
      return _failure(HydrationFailureKind.invalidData);
    }
  }

  HydrationResult<HydrationEntry> _decode(
    HydrationDataRow row,
    String owner, {
    String? id,
    DateTime? date,
  }) {
    try {
      final entry = HydrationEntry.fromJson(row);
      if (!_sameUuid(entry.userId, owner)) {
        return _failure(HydrationFailureKind.ownershipMismatch);
      }
      if ((id != null && entry.id != id) ||
          (date != null && entry.consumedDate != date)) {
        return _failure(HydrationFailureKind.invalidData);
      }
      return HydrationSuccess(entry);
    } on HydrationValidationException {
      return _failure(HydrationFailureKind.invalidData);
    } on FormatException {
      return _failure(HydrationFailureKind.invalidData);
    } on ArgumentError {
      return _failure(HydrationFailureKind.invalidData);
    } on TypeError {
      return _failure(HydrationFailureKind.invalidData);
    }
  }

  Future<HydrationResult<T>> _capture<T>(
    String owner,
    Future<T> Function() operation,
  ) async {
    try {
      final value = await operation();
      return _sameUuid(_gateway.authenticatedUserId, owner)
          ? HydrationSuccess(value)
          : _failure(HydrationFailureKind.ownershipMismatch);
    } on HydrationGatewayException catch (error) {
      return _failure(_map(error.kind));
    } on Object {
      return _failure(
        _sameUuid(_gateway.authenticatedUserId, owner)
            ? HydrationFailureKind.unexpected
            : HydrationFailureKind.ownershipMismatch,
      );
    }
  }

  bool _sameUuid(Object? left, String right) =>
      left is String && left.toLowerCase() == right.toLowerCase();

  String? _validUser(String? id) => id != null && _validUuid(id) ? id : null;
  bool _validUuid(String value) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(value);
  HydrationFailureKind _map(HydrationGatewayFailureKind kind) => switch (kind) {
    HydrationGatewayFailureKind.permissionDenied =>
      HydrationFailureKind.permissionDenied,
    HydrationGatewayFailureKind.notFound => HydrationFailureKind.notFound,
    HydrationGatewayFailureKind.invalidData => HydrationFailureKind.invalidData,
    HydrationGatewayFailureKind.conflict => HydrationFailureKind.conflict,
    HydrationGatewayFailureKind.unavailable => HydrationFailureKind.unavailable,
  };
  HydrationFailure<T> _failure<T>(HydrationFailureKind kind) =>
      HydrationFailure(kind);
}

class SupabaseHydrationGoalRepository implements HydrationGoalRepository {
  const SupabaseHydrationGoalRepository(this._gateway);
  final HydrationGateway _gateway;
  String? get _owner =>
      _gateway.authenticatedUserId != null &&
          RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
          ).hasMatch(_gateway.authenticatedUserId!)
      ? _gateway.authenticatedUserId
      : null;

  String? get currentUserId => _owner;

  @override
  Future<HydrationResult<HydrationGoal?>> getCurrent() async {
    final owner = _owner;
    if (owner == null) return _failure(HydrationFailureKind.unauthenticated);
    final result = await _capture(owner, () => _gateway.selectGoal(owner));
    if (result case HydrationFailure<HydrationDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as HydrationSuccess<HydrationDataRow?>).value;
    if (row == null) return const HydrationSuccess(null);
    return _decode((row), owner);
  }

  @override
  Future<HydrationResult<HydrationGoal>> create(
    HydrationGoalDraft draft,
  ) async {
    final owner = _owner;
    if (owner == null) return _failure(HydrationFailureKind.unauthenticated);
    final existing = await _capture(owner, () => _gateway.selectGoal(owner));
    if (existing case HydrationFailure<HydrationDataRow?>(:final kind)) {
      return _failure(kind);
    }
    if ((existing as HydrationSuccess<HydrationDataRow?>).value != null) {
      return _failure(HydrationFailureKind.conflict);
    }
    final result = await _capture(
      owner,
      () => _gateway.insertGoal(owner, draft.toJson()),
    );
    if (result case HydrationFailure<HydrationDataRow>(:final kind)) {
      return _failure(kind);
    }
    return _decode((result as HydrationSuccess<HydrationDataRow>).value, owner);
  }

  @override
  Future<HydrationResult<HydrationGoal>> update(
    HydrationGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    final owner = _owner;
    if (owner == null) return _failure(HydrationFailureKind.unauthenticated);
    final result = await _capture(
      owner,
      () => _gateway.updateGoal(
        owner,
        draft.toJson(),
        expectedUpdatedAt: expectedUpdatedAt,
      ),
    );
    if (result case HydrationFailure<HydrationDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as HydrationSuccess<HydrationDataRow?>).value;
    if (row == null) return _failure(HydrationFailureKind.conflict);
    return _decode(row, owner);
  }

  HydrationResult<HydrationGoal> _decode(HydrationDataRow row, String owner) {
    try {
      final goal = HydrationGoal.fromJson(row);
      return _sameUuid(goal.userId, owner)
          ? HydrationSuccess(goal)
          : _failure(HydrationFailureKind.ownershipMismatch);
    } on HydrationValidationException {
      return _failure(HydrationFailureKind.invalidData);
    } on FormatException {
      return _failure(HydrationFailureKind.invalidData);
    } on ArgumentError {
      return _failure(HydrationFailureKind.invalidData);
    } on TypeError {
      return _failure(HydrationFailureKind.invalidData);
    }
  }

  Future<HydrationResult<T>> _capture<T>(
    String owner,
    Future<T> Function() action,
  ) async {
    try {
      final value = await action();
      return _sameUuid(_gateway.authenticatedUserId, owner)
          ? HydrationSuccess(value)
          : _failure(HydrationFailureKind.ownershipMismatch);
    } on HydrationGatewayException catch (error) {
      return _failure(switch (error.kind) {
        HydrationGatewayFailureKind.permissionDenied =>
          HydrationFailureKind.permissionDenied,
        HydrationGatewayFailureKind.notFound => HydrationFailureKind.notFound,
        HydrationGatewayFailureKind.invalidData =>
          HydrationFailureKind.invalidData,
        HydrationGatewayFailureKind.conflict => HydrationFailureKind.conflict,
        HydrationGatewayFailureKind.unavailable =>
          HydrationFailureKind.unavailable,
      });
    } on Object {
      return _failure(
        _sameUuid(_gateway.authenticatedUserId, owner)
            ? HydrationFailureKind.unexpected
            : HydrationFailureKind.ownershipMismatch,
      );
    }
  }

  bool _sameUuid(Object? left, String right) =>
      left is String && left.toLowerCase() == right.toLowerCase();

  HydrationFailure<T> _failure<T>(HydrationFailureKind kind) =>
      HydrationFailure(kind);
}
