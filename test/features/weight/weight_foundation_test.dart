import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/weight/data/supabase_weight_repositories.dart';
import 'package:fittrack/features/weight/data/weight_gateway.dart';
import 'package:fittrack/features/weight/domain/bmi_calculator.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/domain/weight_values.dart';
import 'package:flutter_test/flutter_test.dart';

const ownerId = '123e4567-e89b-42d3-a456-426614174099';
const secondOwnerId = '123e4567-e89b-42d3-a456-426614174098';
const firstRecordId = '123e4567-e89b-42d3-a456-426614174001';
const secondRecordId = '123e4567-e89b-42d3-a456-426614174002';
final _localToday = DateTime.now();
DateTime _date(int offset) =>
    DateTime(_localToday.year, _localToday.month, _localToday.day + offset);
String _dateText(int offset) {
  final value = _date(offset);
  return '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}

final now = DateTime.now().toUtc();
final measuredToday = _date(0);

WeightRecord _record({
  String id = firstRecordId,
  String owner = ownerId,
  double kg = 72.35,
  DateTime? day,
}) => WeightRecord(
  id: id,
  ownerUserId: owner,
  weightKg: kg,
  measuredOn: day ?? _date(-2),
  createdAt: now.subtract(const Duration(days: 1)),
  updatedAt: now.subtract(const Duration(days: 1)),
);

Map<String, dynamic> _profileJson({double? height}) => {
  'user_id': ownerId,
  'full_name': 'Alex',
  'preferred_measurement_unit': 'metric',
  'height_cm': height,
};

void main() {
  group('weight models', () {
    test(
      'record and draft round-trip fractional kilograms and date-only values',
      () {
        final value = _record(
          day: _date(-2).add(const Duration(hours: 23, minutes: 45)),
        );
        final json = value.toJson();
        expect(json['weight_kg'], 72.35);
        expect(json['measured_on'], _dateText(-2));
        expect(WeightRecord.fromJson({...json, 'weight_kg': '72.35'}), value);
        expect(value.measuredOn.isUtc, isTrue);

        final draft = WeightRecordDraft.editing(value, weightKg: 73.1);
        expect(draft.measuredOn, value.measuredOn);
        expect(draft.toDatabaseJson(), {
          'weight_kg': 73.1,
          'measured_on': _dateText(-2),
        });
        expect(draft.toDatabaseJson().containsKey('owner_user_id'), isFalse);
      },
    );

    test(
      'record and goal reject invalid IDs, weights, dates and timestamps',
      () {
        for (final weight in [
          0.0,
          -1.0,
          double.nan,
          double.infinity,
          1000.01,
          60.123,
        ]) {
          expect(
            () =>
                WeightRecordDraft(weightKg: weight, measuredOn: measuredToday),
            throwsA(isA<WeightValidationException>()),
          );
          expect(
            () => WeightGoalDraft(
              targetWeightKg: weight,
              goalCreatedOn: measuredToday,
            ),
            throwsA(isA<WeightValidationException>()),
          );
        }
        expect(
          () => _record(id: 'invalid'),
          throwsA(isA<WeightValidationException>()),
        );
        expect(
          () => _record(day: _date(1)),
          throwsA(isA<WeightValidationException>()),
        );
        expect(
          () => WeightRecordDraft(weightKg: 70, measuredOn: _date(1)),
          throwsA(isA<WeightValidationException>()),
        );
        expect(
          () => WeightGoalDraft(targetWeightKg: 70, goalCreatedOn: _date(1)),
          throwsA(isA<WeightValidationException>()),
        );
        expect(
          () => WeightRecord.fromJson({
            ..._record().toJson(),
            'measured_on': '2026-02-30',
          }),
          throwsA(isA<WeightValidationException>()),
        );
      },
    );

    test('goal serialization preserves explicit target and goal date', () {
      final draft = WeightGoalDraft(
        targetWeightKg: 64.25,
        goalCreatedOn: _date(-2),
      );
      expect(draft.toDatabaseJson(), {
        'target_weight_kg': 64.25,
        'goal_created_on': _dateText(-2),
      });
      final goal = WeightGoal(
        id: firstRecordId,
        ownerUserId: ownerId,
        targetWeightKg: draft.targetWeightKg,
        goalCreatedOn: draft.goalCreatedOn,
        createdAt: now,
        updatedAt: now,
      );
      final parsed = WeightGoal.fromJson(goal.toJson());
      expect(parsed.targetWeightKg, 64.25);
      expect(parsed.startingWeightKg, isNull);
      expect(parsed.startingWeightSource, isNull);
    });

    test(
      'goal snapshot validates paired fields and round-trips provenance',
      () {
        final draft = WeightGoalDraft(
          targetWeightKg: 80,
          goalCreatedOn: _date(-2),
          startingWeightKg: 96.7,
          startingWeightSource:
              WeightGoalStartingWeightSource.profileCurrentWeight,
        );
        expect(draft.toDatabaseJson(), {
          'target_weight_kg': 80.0,
          'goal_created_on': _dateText(-2),
          'starting_weight_kg': 96.7,
          'starting_weight_source': 'profile_current_weight',
        });

        final goal = WeightGoal.fromJson({
          'id': firstRecordId,
          'owner_user_id': ownerId,
          'target_weight_kg': 80,
          'goal_created_on': _dateText(-2),
          'starting_weight_kg': '96.70',
          'starting_weight_source': 'weight_record',
          'created_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        });
        expect(goal.startingWeightKg, 96.7);
        expect(
          goal.startingWeightSource,
          WeightGoalStartingWeightSource.weightRecord,
        );
        expect(goal.toJson()['starting_weight_source'], 'weight_record');

        expect(
          () => WeightGoalDraft(
            targetWeightKg: 80,
            goalCreatedOn: _date(-2),
            startingWeightKg: 96.7,
          ),
          throwsA(isA<WeightValidationException>()),
        );
        expect(
          () => WeightGoalDraft(
            targetWeightKg: 80,
            goalCreatedOn: _date(-2),
            startingWeightSource:
                WeightGoalStartingWeightSource.profileCurrentWeight,
          ),
          throwsA(isA<WeightValidationException>()),
        );
        expect(
          () =>
              WeightGoal.fromJson({...goal.toJson(), 'starting_weight_kg': 0}),
          throwsA(isA<WeightValidationException>()),
        );
        expect(
          () => WeightGoal.fromJson({
            ...goal.toJson(),
            'starting_weight_source': 'unknown_source',
          }),
          throwsA(isA<WeightValidationException>()),
        );
      },
    );
  });

  group('BMI calculation', () {
    test('uses latest canonical weight and existing profile height', () {
      final result = BmiCalculator.forProfile(
        latestWeight: _record(kg: 72),
        profile: PersonalProfile.fromJson(_profileJson(height: 180)),
      );
      expect(result, isA<BmiAvailable>());
      expect((result as BmiAvailable).value, closeTo(22.222222, 0.00001));
    });

    test('missing and invalid measurements return unavailable reasons', () {
      expect(
        BmiCalculator.calculate(weightKg: null, heightCm: 180),
        const BmiUnavailable(BmiUnavailableReason.missingWeight),
      );
      expect(
        BmiCalculator.calculate(weightKg: 70, heightCm: null),
        const BmiUnavailable(BmiUnavailableReason.missingHeight),
      );
      expect(
        BmiCalculator.calculate(weightKg: 70, heightCm: double.nan),
        const BmiUnavailable(BmiUnavailableReason.invalidMeasurement),
      );
      expect(
        BmiCalculator.calculate(weightKg: 70, heightCm: 20),
        const BmiUnavailable(BmiUnavailableReason.invalidMeasurement),
      );
      expect(
        BmiCalculator.calculate(weightKg: 70.001, heightCm: 180),
        const BmiUnavailable(BmiUnavailableReason.invalidMeasurement),
      );
    });
  });

  group('owner-scoped repositories', () {
    late _FakeWeightGateway gateway;
    late SupabaseWeightRecordRepository records;
    late SupabaseWeightGoalRepository goals;
    setUp(() {
      gateway = _FakeWeightGateway()..authenticatedUserId = ownerId;
      records = SupabaseWeightRecordRepository(gateway);
      goals = SupabaseWeightGoalRepository(gateway);
    });

    test(
      'create derives owner; get, latest and paginated history are stable',
      () async {
        final created = await records.create(
          WeightRecordDraft(weightKg: 71.25, measuredOn: _date(-2)),
        );
        expect(created, isA<WeightSuccess<WeightRecord>>());
        expect(gateway.rows.single['owner_user_id'], ownerId);
        expect(gateway.rows.single['weight_kg'], 71.25);
        expect(gateway.rows.single['created_at'], now.toIso8601String());

        gateway.rows
          ..add(_row(id: secondRecordId, day: _dateText(-3), kg: 69.5))
          ..add(
            _row(
              id: '123e4567-e89b-42d3-a456-426614174003',
              day: _dateText(-4),
              kg: 69,
            ),
          );
        final page = await records.listHistory(limit: 2);
        expect(page, isA<WeightSuccess<List<WeightRecord>>>());
        final values = (page as WeightSuccess<List<WeightRecord>>).value;
        expect(values.map((e) => e.measuredOn.day), [
          _date(-2).day,
          _date(-3).day,
        ]);
        expect(values.first.weightKg, 71.25);
        final next = await records.listHistory(
          beforeDate: values.last.measuredOn,
          beforeId: values.last.id,
          limit: 2,
        );
        expect(
          (next as WeightSuccess<List<WeightRecord>>)
              .value
              .single
              .measuredOn
              .day,
          _date(-4).day,
        );
        expect(
          (await records.get(values.first.id)),
          isA<WeightSuccess<WeightRecord?>>(),
        );
        expect(
          (await records.getLatest()),
          isA<WeightSuccess<WeightRecord?>>(),
        );
      },
    );

    test(
      'unique measurement date conflicts and invalid cursor is rejected',
      () async {
        gateway.rows.add(_row(day: _dateText(-2)));
        final duplicate = await records.create(
          WeightRecordDraft(weightKg: 71, measuredOn: _date(-2)),
        );
        expect(
          duplicate,
          isA<WeightFailure<WeightRecord>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.conflict,
          ),
        );
        expect(
          await records.listHistory(beforeDate: _date(-2), limit: 101),
          isA<WeightFailure<List<WeightRecord>>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.invalidData,
          ),
        );
      },
    );

    test(
      'returned foreign owner, conflict versions and gateway errors stay typed',
      () async {
        gateway.rows.add(_row(owner: secondOwnerId));
        gateway.returnForeignOwnerRows = true;
        final foreign = await records.get(firstRecordId);
        expect(
          foreign,
          isA<WeightFailure<WeightRecord?>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.ownershipMismatch,
          ),
        );

        gateway.rows
          ..clear()
          ..add(_row());
        gateway.returnForeignOwnerRows = false;
        final stale = await records.update(
          firstRecordId,
          WeightRecordDraft(weightKg: 72, measuredOn: _date(-2)),
          expectedUpdatedAt: now.subtract(const Duration(days: 2)),
        );
        expect(
          stale,
          isA<WeightFailure<WeightRecord>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.conflict,
          ),
        );
        gateway.failure = WeightGatewayFailureKind.permissionDenied;
        expect(
          await records.get(firstRecordId),
          isA<WeightFailure<WeightRecord?>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.permissionDenied,
          ),
        );
      },
    );

    test(
      'record delete uses optimistic version and distinguishes missing rows',
      () async {
        gateway.rows.add(_row());
        expect(
          await records.delete(
            firstRecordId,
            expectedUpdatedAt: now.subtract(const Duration(days: 1)),
          ),
          const WeightSuccess<void>(null),
        );
        expect(
          await records.delete(secondRecordId, expectedUpdatedAt: now),
          isA<WeightFailure<void>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.notFound,
          ),
        );
      },
    );

    test(
      'goal can be created and updated without an implicit target',
      () async {
        expect(
          await goals.getCurrent(),
          const WeightSuccess<WeightGoal?>(null),
        );
        final draft = WeightGoalDraft(
          targetWeightKg: 68.5,
          goalCreatedOn: _date(-2),
        );
        final created = await goals.create(draft);
        expect(created, isA<WeightSuccess<WeightGoal>>());
        expect(gateway.goalRow?['owner_user_id'], ownerId);
        expect(gateway.goalRow?['target_weight_kg'], 68.5);
        final goal = (created as WeightSuccess<WeightGoal>).value;
        gateway.clock = now.add(const Duration(minutes: 1));
        final updated = await goals.update(
          goal.id,
          WeightGoalDraft(targetWeightKg: 69.25, goalCreatedOn: _date(-1)),
          expectedUpdatedAt: goal.updatedAt,
        );
        expect(
          (updated as WeightSuccess<WeightGoal>).value.targetWeightKg,
          69.25,
        );
        expect(
          await goals.create(draft),
          isA<WeightFailure<WeightGoal>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.conflict,
          ),
        );
      },
    );

    test('session changes during a request reject the result', () async {
      gateway.rows.add(_row());
      gateway.afterRead = () => gateway.authenticatedUserId = secondOwnerId;
      expect(
        await records.get(firstRecordId),
        isA<WeightFailure<WeightRecord?>>().having(
          (failure) => failure.kind,
          'kind',
          WeightFailureKind.ownershipMismatch,
        ),
      );
    });

    test(
      'listHistory returns invalidData for out-of-range calendar years',
      () async {
        final result = await records.listHistory(
          from: DateTime.utc(10000, 1, 1),
        );
        expect(
          result,
          isA<WeightFailure<List<WeightRecord>>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.invalidData,
          ),
        );
      },
    );

    test(
      'goal update rejects session change before fallback getCurrent lookup',
      () async {
        final created = (await goals.create(
          WeightGoalDraft(targetWeightKg: 68.5, goalCreatedOn: _date(-2)),
        )) as WeightSuccess<WeightGoal>;
        gateway.onUpdateGoalNull = () =>
            gateway.authenticatedUserId = secondOwnerId;

        final result = await goals.update(
          created.value.id,
          WeightGoalDraft(targetWeightKg: 69.0, goalCreatedOn: _date(-1)),
          expectedUpdatedAt: now.subtract(const Duration(days: 5)),
        );
        expect(
          result,
          isA<WeightFailure<WeightGoal>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.ownershipMismatch,
          ),
        );
      },
    );

    test(
      'non-Exception throws from weight gateway map to unexpected',
      () async {
        gateway.thrownError = StateError('boom');
        expect(
          await records.getLatest(),
          isA<WeightFailure<WeightRecord?>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.unexpected,
          ),
        );
        expect(
          await goals.getCurrent(),
          isA<WeightFailure<WeightGoal?>>().having(
            (failure) => failure.kind,
            'kind',
            WeightFailureKind.unexpected,
          ),
        );
      },
    );
  });
}

Map<String, dynamic> _row({
  String id = firstRecordId,
  String owner = ownerId,
  String day = '',
  double kg = 72.35,
}) => {
  'id': id,
  'owner_user_id': owner,
  'weight_kg': kg,
  'measured_on': day.isEmpty ? _dateText(-2) : day,
  'created_at': now.subtract(const Duration(days: 1)).toIso8601String(),
  'updated_at': now.subtract(const Duration(days: 1)).toIso8601String(),
};

class _FakeWeightGateway implements WeightGateway {
  @override
  String? authenticatedUserId;
  final rows = <Map<String, dynamic>>[];
  Map<String, dynamic>? goalRow;
  WeightGatewayFailureKind? failure;
  Object? thrownError;
  void Function()? afterRead;
  void Function()? onUpdateGoalNull;
  bool returnForeignOwnerRows = false;
  DateTime clock = now;
  int _id = 10;
  String _newId() =>
      '123e4567-e89b-42d3-a456-${(_id++).toString().padLeft(12, '0')}';

  void _throwIfFailed() {
    if (thrownError case final error?) throw error;
    if (failure != null) throw WeightGatewayException(failure!);
  }

  @override
  Future<WeightDataRow> insertRecord(
    String ownerId,
    WeightDataRow values,
  ) async {
    _throwIfFailed();
    if (rows.any(
      (row) =>
          row['owner_user_id'] == ownerId &&
          row['measured_on'] == values['measured_on'],
    )) {
      throw const WeightGatewayException(WeightGatewayFailureKind.conflict);
    }
    final row = {
      'id': _newId(),
      'owner_user_id': ownerId,
      'created_at': clock.toIso8601String(),
      'updated_at': clock.toIso8601String(),
      ...values,
    };
    rows.add(row);
    return row;
  }

  @override
  Future<WeightDataRow?> selectRecord(String ownerId, String id) async {
    _throwIfFailed();
    final row = rows
        .where(
          (r) =>
              r['id'] == id &&
              (returnForeignOwnerRows || r['owner_user_id'] == ownerId),
        )
        .firstOrNull;
    afterRead?.call();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  @override
  Future<WeightDataRow?> updateRecord(
    String ownerId,
    String id,
    WeightDataRow values, {
    required DateTime expectedUpdatedAt,
  }) async {
    _throwIfFailed();
    final row = rows
        .where((r) => r['id'] == id && r['owner_user_id'] == ownerId)
        .firstOrNull;
    if (row == null ||
        DateTime.parse(row['updated_at'] as String) !=
            expectedUpdatedAt.toUtc()) {
      return null;
    }
    if (rows.any(
      (r) =>
          !identical(r, row) &&
          r['owner_user_id'] == ownerId &&
          r['measured_on'] == values['measured_on'],
    )) {
      throw const WeightGatewayException(WeightGatewayFailureKind.conflict);
    }
    row
      ..addAll(values)
      ..['updated_at'] = clock
          .add(const Duration(minutes: 1))
          .toIso8601String();
    return Map<String, dynamic>.from(row);
  }

  @override
  Future<bool> deleteRecord(
    String ownerId,
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    _throwIfFailed();
    final index = rows.indexWhere(
      (r) =>
          r['id'] == id &&
          r['owner_user_id'] == ownerId &&
          DateTime.parse(r['updated_at'] as String) ==
              expectedUpdatedAt.toUtc(),
    );
    if (index < 0) return false;
    rows.removeAt(index);
    return true;
  }

  @override
  Future<List<WeightDataRow>> selectHistory(
    String ownerId, {
    String? from,
    String? through,
    String? beforeDate,
    String? beforeId,
    required int limit,
  }) async {
    _throwIfFailed();
    final selected =
        rows.where((r) {
          final date = r['measured_on'] as String;
          return r['owner_user_id'] == ownerId &&
              (from == null || date.compareTo(from) >= 0) &&
              (through == null || date.compareTo(through) <= 0) &&
              (beforeDate == null ||
                  date.compareTo(beforeDate) < 0 ||
                  (date == beforeDate &&
                      (r['id'] as String).compareTo(beforeId!) < 0));
        }).toList()..sort((a, b) {
          final date = (b['measured_on'] as String).compareTo(
            a['measured_on'] as String,
          );
          return date != 0
              ? date
              : (b['id'] as String).compareTo(a['id'] as String);
        });
    return selected.take(limit).toList();
  }

  @override
  Future<WeightDataRow?> selectLatest(String ownerId) async {
    final result = await selectHistory(ownerId, limit: 1);
    return result.firstOrNull;
  }

  @override
  Future<WeightDataRow?> selectGoal(String ownerId) async {
    _throwIfFailed();
    return goalRow != null && goalRow!['owner_user_id'] == ownerId
        ? Map<String, dynamic>.from(goalRow!)
        : null;
  }

  @override
  Future<WeightDataRow> insertGoal(String ownerId, WeightDataRow values) async {
    _throwIfFailed();
    if (goalRow != null) {
      throw const WeightGatewayException(WeightGatewayFailureKind.conflict);
    }
    goalRow = {
      'id': _newId(),
      'owner_user_id': ownerId,
      'created_at': clock.toIso8601String(),
      'updated_at': clock.toIso8601String(),
      ...values,
    };
    return Map<String, dynamic>.from(goalRow!);
  }

  @override
  Future<WeightDataRow?> updateGoal(
    String ownerId,
    String id,
    WeightDataRow values, {
    required DateTime expectedUpdatedAt,
  }) async {
    _throwIfFailed();
    final row = goalRow;
    if (row == null ||
        row['owner_user_id'] != ownerId ||
        row['id'] != id ||
        DateTime.parse(row['updated_at'] as String) !=
            expectedUpdatedAt.toUtc()) {
      onUpdateGoalNull?.call();
      return null;
    }
    row
      ..addAll(values)
      ..['updated_at'] = clock
          .add(const Duration(minutes: 1))
          .toIso8601String();
    return Map<String, dynamic>.from(row);
  }
}
