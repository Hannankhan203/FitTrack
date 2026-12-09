import 'package:fittrack/features/hydration/data/hydration_gateway.dart';

const hydrationOwner = '123e4567-e89b-42d3-a456-426614174099';
const hydrationOtherOwner = '123e4567-e89b-42d3-a456-426614174098';
final hydrationNow = DateTime.utc(2026, 12, 9, 12);

class FakeHydrationGateway implements HydrationGateway {
  String? userId = hydrationOwner;
  final entries = <String, HydrationDataRow>{};
  HydrationDataRow? goal;
  HydrationGatewayException? failure;
  bool switchUserAfterCall = false;
  int _sequence = 0;

  @override
  String? get authenticatedUserId => userId;

  void _check(String owner) {
    if (failure case final error?) throw error;
    if (userId != owner) {
      throw const HydrationGatewayException(
        HydrationGatewayFailureKind.permissionDenied,
      );
    }
  }

  void _after() {
    if (switchUserAfterCall) {
      userId = hydrationOtherOwner;
      switchUserAfterCall = false;
    }
  }

  HydrationDataRow _entry(
    String owner,
    Map<String, dynamic> values, {
    String? id,
  }) => {
    ...values,
    'id': id ?? '123e4567-e89b-42d3-a456-426614174${100 + _sequence++}',
    'user_id': owner,
    'created_at': hydrationNow.toIso8601String(),
    'updated_at': hydrationNow.toIso8601String(),
  };

  @override
  Future<HydrationDataRow> insertEntry(
    String ownerId,
    HydrationDataRow values,
  ) async {
    _check(ownerId);
    final row = _entry(ownerId, values);
    entries[row['id'] as String] = row;
    _after();
    return Map.of(row);
  }

  @override
  Future<HydrationDataRow?> updateEntry(
    String ownerId,
    String id,
    HydrationDataRow values, {
    required DateTime expectedUpdatedAt,
  }) async {
    _check(ownerId);
    final current = entries[id];
    if (current == null ||
        current['user_id'] != ownerId ||
        DateTime.parse(current['updated_at'] as String).toUtc() !=
            expectedUpdatedAt.toUtc()) {
      _after();
      return null;
    }
    final row = {
      ...current,
      ...values,
      'id': id,
      'user_id': ownerId,
      'created_at': current['created_at'],
      'updated_at': hydrationNow
          .add(const Duration(minutes: 1))
          .toIso8601String(),
    };
    entries[id] = row;
    _after();
    return Map.of(row);
  }

  @override
  Future<bool> deleteEntry(
    String ownerId,
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    _check(ownerId);
    final row = entries[id];
    final removed =
        row != null &&
        row['user_id'] == ownerId &&
        DateTime.parse(row['updated_at'] as String).toUtc() ==
            expectedUpdatedAt.toUtc();
    if (removed) entries.remove(id);
    _after();
    return removed;
  }

  @override
  Future<List<HydrationDataRow>> selectDate(String ownerId, String date) async {
    _check(ownerId);
    final rows =
        entries.values
            .where(
              (row) =>
                  row['user_id'] == ownerId && row['consumed_date'] == date,
            )
            .toList()
          ..sort(
            (a, b) => (a['consumed_at'] as String).compareTo(
              b['consumed_at'] as String,
            ),
          );
    _after();
    return rows.map(Map.of).toList();
  }

  @override
  Future<List<HydrationDataRow>> selectHistory(
    String ownerId, {
    String? from,
    String? through,
    String? beforeDate,
    String? beforeId,
    required int limit,
  }) async {
    _check(ownerId);
    final rows =
        entries.values.where((row) {
          final date = row['consumed_date'] as String;
          if (row['user_id'] != ownerId ||
              (from != null && date.compareTo(from) < 0) ||
              (through != null && date.compareTo(through) > 0)) {
            return false;
          }
          return beforeDate == null ||
              date.compareTo(beforeDate) < 0 ||
              (date == beforeDate &&
                  (row['id'] as String).compareTo(beforeId!) < 0);
        }).toList()..sort((a, b) {
          final byDate = (b['consumed_date'] as String).compareTo(
            a['consumed_date'] as String,
          );
          return byDate == 0
              ? (b['id'] as String).compareTo(a['id'] as String)
              : byDate;
        });
    _after();
    return rows.take(limit).map(Map.of).toList();
  }

  @override
  Future<HydrationDataRow?> selectGoal(String ownerId) async {
    _check(ownerId);
    final result = goal == null ? null : Map<String, dynamic>.of(goal!);
    _after();
    return result;
  }

  @override
  Future<HydrationDataRow> insertGoal(
    String ownerId,
    HydrationDataRow values,
  ) async {
    _check(ownerId);
    if (goal != null) {
      throw const HydrationGatewayException(
        HydrationGatewayFailureKind.conflict,
      );
    }
    goal = {
      ...values,
      'user_id': ownerId,
      'created_at': hydrationNow.toIso8601String(),
      'updated_at': hydrationNow.toIso8601String(),
    };
    _after();
    return Map.of(goal!);
  }

  @override
  Future<HydrationDataRow?> updateGoal(
    String ownerId,
    HydrationDataRow values, {
    required DateTime expectedUpdatedAt,
  }) async {
    _check(ownerId);
    if (goal == null ||
        DateTime.parse(goal!['updated_at'] as String).toUtc() !=
            expectedUpdatedAt.toUtc()) {
      _after();
      return null;
    }
    goal = {
      ...goal!,
      ...values,
      'updated_at': hydrationNow
          .add(const Duration(minutes: 1))
          .toIso8601String(),
    };
    _after();
    return Map.of(goal!);
  }
}
