import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import '../domain/step_goal.dart';
import '../domain/step_goal_history_entry.dart';
import 'daily_steps_gateway.dart';

/// Owner-scoped Daily Steps adapter. The current user is always derived from
/// the gateway's authenticated Supabase session.
class SupabaseDailyStepsRepository implements StepGoalHistoryRepository {
  const SupabaseDailyStepsRepository(this._gateway);
  final DailyStepsGateway _gateway;

  String? get _userId {
    final value = _gateway.authenticatedUserId;
    if (value == null) return null;
    try {
      return stepsUuid(value, 'owner_user_id');
    } on DailyStepsValidationException {
      return null;
    }
  }

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async {
    final ownerId = _userId;
    if (ownerId == null) return _failure(DailyStepsFailureKind.unauthenticated);
    final DateTime date;
    try {
      date = stepsCalendarDate(calendarDate);
    } on DailyStepsValidationException {
      return _failure(DailyStepsFailureKind.invalidData);
    }
    return _getForDate(ownerId, date);
  }

  Future<DailyStepsResult<DailyStepRecord?>> _getForDate(
    String ownerId,
    DateTime date,
  ) async {
    final result = await _capture(
      ownerId,
      () => _gateway.selectDate(ownerId, formatStepsDate(date)),
    );
    if (result case DailyStepsFailure<DailyStepsDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as DailyStepsSuccess<DailyStepsDataRow?>).value;
    if (row == null) return const DailyStepsSuccess(null);
    try {
      return DailyStepsSuccess(_decode(row, ownerId));
    } on DailyStepsValidationException {
      return _failure(DailyStepsFailureKind.invalidData);
    }
  }

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) async {
    final ownerId = _userId;
    if (ownerId == null) return _failure(DailyStepsFailureKind.unauthenticated);
    final DateTime start;
    final DateTime end;
    final DateTime? before;
    try {
      start = stepsCalendarDate(from);
      end = stepsCalendarDate(through);
      before = beforeDate == null ? null : stepsCalendarDate(beforeDate);
    } on DailyStepsValidationException {
      return _failure(DailyStepsFailureKind.invalidData);
    }
    if (limit < 1 ||
        limit > 100 ||
        start.isAfter(end) ||
        (before != null && (before.isBefore(start) || before.isAfter(end)))) {
      return _failure(DailyStepsFailureKind.invalidData);
    }
    final result = await _capture(
      ownerId,
      () => _gateway.selectRange(
        ownerId,
        from: formatStepsDate(start),
        through: formatStepsDate(end),
        beforeDate: before == null ? null : formatStepsDate(before),
        limit: limit,
      ),
    );
    if (result case DailyStepsFailure<List<DailyStepsDataRow>>(:final kind)) {
      return _failure(kind);
    }
    try {
      final rows = (result as DailyStepsSuccess<List<DailyStepsDataRow>>).value;
      final records = rows.map((row) => _decode(row, ownerId)).toList();
      for (var i = 1; i < records.length; i++) {
        if (!records[i - 1].calendarDate.isAfter(records[i].calendarDate)) {
          return _failure(DailyStepsFailureKind.invalidData);
        }
      }
      return DailyStepsSuccess(List.unmodifiable(records));
    } on DailyStepsValidationException {
      return _failure(DailyStepsFailureKind.invalidData);
    }
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> create(
    DailyStepRecordDraft draft,
  ) async {
    final ownerId = _userId;
    if (ownerId == null) return _failure(DailyStepsFailureKind.unauthenticated);
    return _createForOwner(ownerId, draft);
  }

  Future<DailyStepsResult<DailyStepRecord>> _createForOwner(
    String ownerId,
    DailyStepRecordDraft draft,
  ) async {
    final result = await _capture(
      ownerId,
      () => _gateway.insertRecord(ownerId, draft.toDatabaseJson()),
    );
    if (result case DailyStepsFailure<DailyStepsDataRow>(:final kind)) {
      return _failure(kind);
    }
    try {
      final record = _decode(
        (result as DailyStepsSuccess<DailyStepsDataRow>).value,
        ownerId,
      );
      if (record.calendarDate != draft.calendarDate) {
        return _failure(DailyStepsFailureKind.invalidData);
      }
      return DailyStepsSuccess(record);
    } on DailyStepsValidationException {
      return _failure(DailyStepsFailureKind.invalidData);
    }
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> update(
    String id,
    DailyStepRecordDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async {
    final ownerId = _userId;
    if (ownerId == null) return _failure(DailyStepsFailureKind.unauthenticated);
    return _updateForOwner(
      ownerId,
      id,
      draft,
      expectedUpdatedAt: expectedUpdatedAt,
    );
  }

  Future<DailyStepsResult<DailyStepRecord>> _updateForOwner(
    String ownerId,
    String id,
    DailyStepRecordDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async {
    if (!_isUuid(id)) return _failure(DailyStepsFailureKind.invalidData);
    final result = await _capture(
      ownerId,
      () => _gateway.updateRecord(
        ownerId,
        id,
        draft.toDatabaseJson(),
        expectedUpdatedAt: expectedUpdatedAt,
      ),
    );
    if (result case DailyStepsFailure<DailyStepsDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as DailyStepsSuccess<DailyStepsDataRow?>).value;
    if (row == null) {
      if (expectedUpdatedAt != null) {
        final latest = await _getForDate(ownerId, draft.calendarDate);
        if (latest case DailyStepsSuccess<DailyStepRecord?>(:final value)
            when value?.id == id) {
          return _failure(DailyStepsFailureKind.conflict);
        }
      }
      return _failure(DailyStepsFailureKind.notFound);
    }
    try {
      final record = _decode(row, ownerId);
      if (record.id != id || record.calendarDate != draft.calendarDate) {
        return _failure(DailyStepsFailureKind.invalidData);
      }
      return DailyStepsSuccess(record);
    } on DailyStepsValidationException {
      return _failure(DailyStepsFailureKind.invalidData);
    }
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> saveForDate(
    DailyStepRecordDraft draft, {
    String? updateRecordId,
    DateTime? expectedUpdatedAt,
  }) async {
    final ownerId = _userId;
    if (ownerId == null) return _failure(DailyStepsFailureKind.unauthenticated);
    if (updateRecordId != null && !_isUuid(updateRecordId)) {
      return _failure(DailyStepsFailureKind.invalidData);
    }
    final existing = await _getForDate(ownerId, draft.calendarDate);
    if (existing case DailyStepsFailure<DailyStepRecord?>(:final kind)) {
      return _failure(kind);
    }
    final record = (existing as DailyStepsSuccess<DailyStepRecord?>).value;
    if (record == null) {
      if (updateRecordId != null) {
        return _failure(DailyStepsFailureKind.notFound);
      }
      return _createForOwner(ownerId, draft);
    }
    if (updateRecordId != record.id) {
      return _failure(DailyStepsFailureKind.conflict);
    }
    if (expectedUpdatedAt != null &&
        !record.updatedAt.isAtSameMomentAs(expectedUpdatedAt.toUtc())) {
      return _failure(DailyStepsFailureKind.conflict);
    }
    return _updateForOwner(
      ownerId,
      record.id,
      draft,
      expectedUpdatedAt: expectedUpdatedAt,
    );
  }

  @override
  Future<DailyStepsResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    final ownerId = _userId;
    if (ownerId == null) return _failure(DailyStepsFailureKind.unauthenticated);
    if (!_isUuid(id)) return _failure(DailyStepsFailureKind.invalidData);
    final result = await _capture(
      ownerId,
      () => _gateway.deleteRecord(
        ownerId,
        id,
        expectedUpdatedAt: expectedUpdatedAt,
      ),
    );
    if (result case DailyStepsFailure<bool>(:final kind)) {
      return _failure(kind);
    }
    if ((result as DailyStepsSuccess<bool>).value) {
      return const DailyStepsSuccess(null);
    }
    return _failure(
      expectedUpdatedAt == null
          ? DailyStepsFailureKind.notFound
          : DailyStepsFailureKind.conflict,
    );
  }

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async {
    final ownerId = _userId;
    if (ownerId == null) return _failure(DailyStepsFailureKind.unauthenticated);
    final result = await _capture(ownerId, () => _gateway.selectGoal(ownerId));
    if (result case DailyStepsFailure<DailyStepsDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as DailyStepsSuccess<DailyStepsDataRow?>).value;
    if (row == null) return const DailyStepsSuccess(null);
    try {
      final goal = StepGoal.fromJson(row);
      if (goal.userId != ownerId) {
        return _failure(DailyStepsFailureKind.ownershipMismatch);
      }
      return DailyStepsSuccess(goal);
    } on DailyStepsValidationException {
      return _failure(DailyStepsFailureKind.invalidData);
    }
  }

  @override
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft) async {
    final ownerId = _userId;
    if (ownerId == null) return _failure(DailyStepsFailureKind.unauthenticated);
    final result = await _capture(
      ownerId,
      () => _gateway.saveGoal(ownerId, {'daily_target': draft.dailyTarget}),
    );
    if (result case DailyStepsFailure<DailyStepsDataRow>(:final kind)) {
      return _failure(kind);
    }
    try {
      final goal = StepGoal.fromJson(
        (result as DailyStepsSuccess<DailyStepsDataRow>).value,
      );
      return goal.userId == ownerId
          ? DailyStepsSuccess(goal)
          : _failure(DailyStepsFailureKind.ownershipMismatch);
    } on DailyStepsValidationException {
      return _failure(DailyStepsFailureKind.invalidData);
    }
  }

  @override
  Future<DailyStepsResult<List<StepGoalHistoryEntry>>> listGoalHistory({
    DateTime? through,
  }) async {
    final ownerId = _userId;
    if (ownerId == null) return _failure(DailyStepsFailureKind.unauthenticated);
    final gateway = _gateway;
    if (gateway is! DailyStepGoalHistoryGateway) {
      return _failure(DailyStepsFailureKind.unavailable);
    }
    final String? throughString;
    if (through == null) {
      throughString = null;
    } else {
      try {
        throughString = formatStepsDate(stepsCalendarDate(through));
      } on DailyStepsValidationException {
        return _failure(DailyStepsFailureKind.invalidData);
      }
    }
    final result = await _capture(
      ownerId,
      () => gateway.selectGoalHistory(ownerId, through: throughString),
    );
    if (result case DailyStepsFailure<List<DailyStepsDataRow>>(:final kind)) {
      return _failure(kind);
    }
    try {
      final rows = (result as DailyStepsSuccess<List<DailyStepsDataRow>>).value;
      final entries = <StepGoalHistoryEntry>[];
      for (final row in rows) {
        final entry = StepGoalHistoryEntry.fromJson(row);
        if (entry.ownerUserId != ownerId) {
          return _failure(DailyStepsFailureKind.ownershipMismatch);
        }
        entries.add(entry);
      }
      entries.sort((a, b) => a.effectiveDate.compareTo(b.effectiveDate));
      return DailyStepsSuccess(
        List<StepGoalHistoryEntry>.unmodifiable(entries),
      );
    } on DailyStepsValidationException {
      return _failure(DailyStepsFailureKind.invalidData);
    }
  }

  @override
  Future<DailyStepsResult<StepGoalHistoryEntry>> saveGoalHistory(
    StepGoalHistoryDraft draft,
  ) async {
    final ownerId = _userId;
    if (ownerId == null) return _failure(DailyStepsFailureKind.unauthenticated);
    final gateway = _gateway;
    if (gateway is! DailyStepGoalHistoryGateway) {
      return _failure(DailyStepsFailureKind.unavailable);
    }
    final result = await _capture(
      ownerId,
      () => gateway.upsertGoalHistory(ownerId, draft.toDatabaseJson()),
    );
    if (result case DailyStepsFailure<DailyStepsDataRow>(:final kind)) {
      return _failure(kind);
    }
    try {
      final entry = StepGoalHistoryEntry.fromJson(
        (result as DailyStepsSuccess<DailyStepsDataRow>).value,
      );
      if (entry.ownerUserId != ownerId) {
        return _failure(DailyStepsFailureKind.ownershipMismatch);
      }
      return DailyStepsSuccess(entry);
    } on DailyStepsValidationException {
      return _failure(DailyStepsFailureKind.invalidData);
    }
  }

  DailyStepRecord _decode(DailyStepsDataRow row, String ownerId) {
    final record = DailyStepRecord.fromJson(row);
    if (record.ownerUserId != ownerId) {
      throw const DailyStepsValidationException('owner_user_id');
    }
    return record;
  }

  Future<DailyStepsResult<T>> _capture<T>(
    String ownerId,
    Future<T> Function() operation,
  ) async {
    try {
      final value = await operation();
      if (_gateway.authenticatedUserId != ownerId) {
        return _failure(DailyStepsFailureKind.ownershipMismatch);
      }
      return DailyStepsSuccess(value);
    } on DailyStepsGatewayException catch (error) {
      return _failure(_map(error.kind));
    } on Object {
      return _failure(
        _gateway.authenticatedUserId == ownerId
            ? DailyStepsFailureKind.unexpected
            : DailyStepsFailureKind.ownershipMismatch,
      );
    }
  }

  bool _isUuid(String value) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(value);

  DailyStepsFailureKind _map(DailyStepsGatewayFailureKind kind) =>
      switch (kind) {
        DailyStepsGatewayFailureKind.permissionDenied =>
          DailyStepsFailureKind.permissionDenied,
        DailyStepsGatewayFailureKind.notFound => DailyStepsFailureKind.notFound,
        DailyStepsGatewayFailureKind.invalidData =>
          DailyStepsFailureKind.invalidData,
        DailyStepsGatewayFailureKind.conflict => DailyStepsFailureKind.conflict,
        DailyStepsGatewayFailureKind.unavailable =>
          DailyStepsFailureKind.unavailable,
      };

  DailyStepsFailure<T> _failure<T>(DailyStepsFailureKind kind) =>
      DailyStepsFailure(kind);
}
