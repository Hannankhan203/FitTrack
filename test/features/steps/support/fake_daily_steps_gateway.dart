import 'package:fittrack/features/steps/data/daily_steps_gateway.dart';

const stepsTestOwner = '123e4567-e89b-42d3-a456-426614174099';
const stepsOtherOwner = '123e4567-e89b-42d3-a456-426614174098';
final stepsTestNow = DateTime.utc(2026, 12, 8, 12);

class FakeDailyStepsGateway implements DailyStepGoalHistoryGateway {
  String? userId = stepsTestOwner;
  final records = <String, DailyStepsDataRow>{};
  final goals = <String, DailyStepsDataRow>{};
  final goalHistory = <String, DailyStepsDataRow>{};
  final ownerArguments = <String>[];
  List<DailyStepsDataRow>? unorderedRangeRows;
  bool returnForeignRowForDate = false;
  bool skipRangeSorting = false;
  DailyStepsGatewayException? failure;
  bool switchUserAfterNextCall = false;
  int sequence = 0;

  @override
  String? get authenticatedUserId => userId;

  void _before(String owner) {
    ownerArguments.add(owner);
    final currentFailure = failure;
    if (currentFailure != null) throw currentFailure;
    if (userId != owner) {
      throw const DailyStepsGatewayException(
        DailyStepsGatewayFailureKind.permissionDenied,
      );
    }
  }

  void _after() {
    if (!switchUserAfterNextCall) return;
    userId = stepsOtherOwner;
    switchUserAfterNextCall = false;
  }

  DailyStepsDataRow _persist(
    String owner,
    String id,
    DailyStepsDataRow values, {
    DateTime? createdAt,
  }) => {
    ...values,
    'id': id,
    'owner_user_id': owner,
    'created_at': (createdAt ?? stepsTestNow).toIso8601String(),
    'updated_at': stepsTestNow.toIso8601String(),
  };

  @override
  Future<DailyStepsDataRow?> selectDate(String ownerId, String date) async {
    _before(ownerId);
    DailyStepsDataRow? row;
    for (final value in records.values) {
      if ((value['owner_user_id'] == ownerId || returnForeignRowForDate) &&
          value['record_date'] == date) {
        row = Map.of(value);
        break;
      }
    }
    _after();
    return row;
  }

  @override
  Future<DailyStepsDataRow> insertRecord(
    String ownerId,
    DailyStepsDataRow values,
  ) async {
    _before(ownerId);
    if (records.values.any(
      (row) =>
          row['owner_user_id'] == ownerId &&
          row['record_date'] == values['record_date'],
    )) {
      throw const DailyStepsGatewayException(
        DailyStepsGatewayFailureKind.conflict,
      );
    }
    final id = '123e4567-e89b-42d3-a456-426614174${100 + sequence++}';
    final row = _persist(ownerId, id, values);
    records[id] = row;
    _after();
    return Map.of(row);
  }

  @override
  Future<DailyStepsDataRow?> updateRecord(
    String ownerId,
    String id,
    DailyStepsDataRow values, {
    DateTime? expectedUpdatedAt,
  }) async {
    _before(ownerId);
    final current = records[id];
    if (current == null || current['owner_user_id'] != ownerId) {
      _after();
      return null;
    }
    if (expectedUpdatedAt != null &&
        DateTime.parse(current['updated_at'] as String).toUtc() !=
            expectedUpdatedAt.toUtc()) {
      _after();
      return null;
    }
    final duplicate = records.values.any(
      (row) =>
          row['id'] != id &&
          row['owner_user_id'] == ownerId &&
          row['record_date'] == values['record_date'],
    );
    if (duplicate) {
      throw const DailyStepsGatewayException(
        DailyStepsGatewayFailureKind.conflict,
      );
    }
    final row = _persist(ownerId, id, {
      ...current,
      ...values,
    }, createdAt: DateTime.parse(current['created_at'] as String));
    records[id] = row;
    _after();
    return Map.of(row);
  }

  @override
  Future<bool> deleteRecord(
    String ownerId,
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    _before(ownerId);
    final owned = records[id]?['owner_user_id'] == ownerId;
    final updatedAt = records[id]?['updated_at'];
    final matchesVersion =
        expectedUpdatedAt == null ||
        (updatedAt is String &&
            DateTime.parse(updatedAt).toUtc() == expectedUpdatedAt.toUtc());
    if (owned && matchesVersion) records.remove(id);
    _after();
    return owned && matchesVersion;
  }

  @override
  Future<List<DailyStepsDataRow>> selectRange(
    String ownerId, {
    required String from,
    required String through,
    String? beforeDate,
    required int limit,
  }) async {
    _before(ownerId);
    final rows = (unorderedRangeRows ?? records.values.toList())
        .where((row) => row['owner_user_id'] == ownerId)
        .where((row) {
          final date = row['record_date'] as String;
          return date.compareTo(from) >= 0 &&
              date.compareTo(through) <= 0 &&
              (beforeDate == null || date.compareTo(beforeDate) < 0);
        })
        .toList();
    if (!skipRangeSorting) {
      rows.sort((a, b) {
        final date = (b['record_date'] as String).compareTo(
          a['record_date'] as String,
        );
        return date == 0
            ? (b['id'] as String).compareTo(a['id'] as String)
            : date;
      });
    }
    _after();
    return rows.take(limit).map(Map.of).toList();
  }

  @override
  Future<DailyStepsDataRow?> selectGoal(String ownerId) async {
    _before(ownerId);
    final row = goals[ownerId];
    _after();
    return row == null ? null : Map.of(row);
  }

  @override
  Future<DailyStepsDataRow> saveGoal(
    String ownerId,
    DailyStepsDataRow values,
  ) async {
    _before(ownerId);
    final prior = goals[ownerId];
    final row = _persist(
      ownerId,
      ownerId,
      {'user_id': ownerId, ...values},
      createdAt: prior == null
          ? stepsTestNow
          : DateTime.parse(prior['created_at'] as String),
    );
    row['user_id'] = ownerId;
    goals[ownerId] = row;
    _after();
    return Map.of(row);
  }

  @override
  Future<List<DailyStepsDataRow>> selectGoalHistory(
    String ownerId, {
    String? through,
  }) async {
    _before(ownerId);
    final rows =
        goalHistory.values
            .where((row) => row['owner_user_id'] == ownerId)
            .where((row) {
              if (through == null) return true;
              final date = row['effective_date'] as String;
              return date.compareTo(through) <= 0;
            })
            .toList()
          ..sort(
            (a, b) => (a['effective_date'] as String).compareTo(
              b['effective_date'] as String,
            ),
          );
    _after();
    return rows.map(Map.of).toList();
  }

  @override
  Future<DailyStepsDataRow> upsertGoalHistory(
    String ownerId,
    DailyStepsDataRow values,
  ) async {
    _before(ownerId);
    final effectiveDate = values['effective_date'] as String;
    final existingKey = goalHistory.entries
        .where(
          (entry) =>
              entry.value['owner_user_id'] == ownerId &&
              entry.value['effective_date'] == effectiveDate,
        )
        .map((entry) => entry.key)
        .firstOrNull;
    final id =
        existingKey ?? '123e4567-e89b-42d3-a456-426614174${500 + sequence++}';
    final prior = existingKey == null ? null : goalHistory[existingKey];
    final row = _persist(
      ownerId,
      id,
      values,
      createdAt: prior == null
          ? stepsTestNow
          : DateTime.parse(prior['created_at'] as String),
    );
    goalHistory[id] = row;
    _after();
    return Map.of(row);
  }
}
