import 'package:fittrack/features/steps/data/daily_steps_gateway.dart';
import 'package:fittrack/features/steps/data/supabase_daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_daily_steps_gateway.dart';

DateTime _day(int daysAgo) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - daysAgo);
}

DailyStepRecordDraft _draft(
  int daysAgo,
  int count, {
  StepRecordingSource source = StepRecordingSource.manual,
}) => DailyStepRecordDraft(
  calendarDate: _day(daysAgo),
  stepCount: count,
  source: source,
);

void main() {
  late FakeDailyStepsGateway gateway;
  late SupabaseDailyStepsRepository repository;

  setUp(() {
    gateway = FakeDailyStepsGateway();
    repository = SupabaseDailyStepsRepository(gateway);
  });

  test(
    'create and retrieve use only the authenticated owner and date key',
    () async {
      final created = (await repository.create(
        _draft(0, 0),
      )) as DailyStepsSuccess<DailyStepRecord>;
      expect(created.value.ownerUserId, stepsTestOwner);
      expect(created.value.stepCount, 0);
      final loaded = await repository.getForDate(_day(0));
      expect(
        (loaded as DailyStepsSuccess<DailyStepRecord?>).value?.id,
        created.value.id,
      );
      expect(gateway.ownerArguments, everyElement(stepsTestOwner));
    },
  );

  test('duplicate date conflicts instead of overwriting; explicit upsert preserves identity', () async {
    final first = (await repository.saveForDate(
      _draft(1, 3200),
    )) as DailyStepsSuccess<DailyStepRecord>;
    final duplicate = await repository.saveForDate(_draft(1, 7600));
    expect(
      (duplicate as DailyStepsFailure).kind,
      DailyStepsFailureKind.conflict,
    );
    expect(
      (await repository.getForDate(
        _day(1),
      ) as DailyStepsSuccess<DailyStepRecord?>).value!.stepCount,
      3200,
    );

    final updated = await repository.saveForDate(
      _draft(1, 7600, source: StepRecordingSource.device),
      updateRecordId: first.value.id,
    );
    final record = (updated as DailyStepsSuccess<DailyStepRecord>).value;
    expect(record.id, first.value.id);
    expect(record.stepCount, 7600);
    expect(record.source, StepRecordingSource.device);
    expect(record.createdAt, first.value.createdAt);
    expect(
      (await repository.update(
        first.value.id,
        _draft(1, 8000),
      ) as DailyStepsSuccess<DailyStepRecord>).value.id,
      first.value.id,
    );
  });

  test('saveForDate creates absent dates and rejects stale or mismatched identities', () async {
    final noExistingId = await repository.saveForDate(
      _draft(2, 100),
      updateRecordId: '123e4567-e89b-42d3-a456-426614174010',
    );
    expect(
      (noExistingId as DailyStepsFailure).kind,
      DailyStepsFailureKind.notFound,
    );
    final created = (await repository.saveForDate(
      _draft(2, 100),
    )) as DailyStepsSuccess<DailyStepRecord>;
    final wrongId = await repository.saveForDate(
      _draft(2, 200),
      updateRecordId: '123e4567-e89b-42d3-a456-426614174010',
    );
    expect((wrongId as DailyStepsFailure).kind, DailyStepsFailureKind.conflict);
    expect(
      (await repository.getForDate(
        _day(2),
      ) as DailyStepsSuccess<DailyStepRecord?>).value!.stepCount,
      100,
    );
    expect(created.value.id, isNotEmpty);
  });

  test('saveForDate rejects an edit opened before the record was changed elsewhere', () async {
    final saved = (await repository.saveForDate(
      _draft(1, 100),
    )) as DailyStepsSuccess<DailyStepRecord>;
    gateway.records[saved.value.id]!['updated_at'] = stepsTestNow
        .add(const Duration(minutes: 1))
        .toIso8601String();

    final stale = await repository.saveForDate(
      _draft(1, 200),
      updateRecordId: saved.value.id,
      expectedUpdatedAt: saved.value.updatedAt,
    );

    expect((stale as DailyStepsFailure).kind, DailyStepsFailureKind.conflict);
    expect(
      (await repository.getForDate(
        _day(1),
      ) as DailyStepsSuccess<DailyStepRecord?>).value!.stepCount,
      100,
    );
  });

  test(
    'conditional delete does not remove a record changed after details loaded',
    () async {
      final saved = (await repository.create(
        _draft(0, 1500),
      )) as DailyStepsSuccess<DailyStepRecord>;
      gateway.records[saved.value.id]!['updated_at'] = stepsTestNow
          .add(const Duration(minutes: 1))
          .toIso8601String();

      final result = await repository.delete(
        saved.value.id,
        expectedUpdatedAt: saved.value.updatedAt,
      );

      expect(
        (result as DailyStepsFailure).kind,
        DailyStepsFailureKind.conflict,
      );
      expect(gateway.records.containsKey(saved.value.id), isTrue);
    },
  );

  test(
    'bounded inclusive range is newest first and cursor is exclusive',
    () async {
      for (var day = 1; day <= 4; day++) {
        await repository.create(_draft(day, day * 100));
      }
      final page = await repository.list(
        from: _day(4),
        through: _day(1),
        limit: 2,
      );
      final records = (page as DailyStepsSuccess<List<DailyStepRecord>>).value;
      expect(records.map((record) => record.stepCount), [100, 200]);
      final next = await repository.list(
        from: _day(4),
        through: _day(1),
        beforeDate: records.last.calendarDate,
        limit: 2,
      );
      expect(
        (next as DailyStepsSuccess<List<DailyStepRecord>>).value.map(
          (record) => record.stepCount,
        ),
        [300, 400],
      );
    },
  );

  test('rejects a nondeterministically ordered gateway page', () async {
    await repository.create(_draft(1, 100));
    await repository.create(_draft(2, 200));
    gateway.unorderedRangeRows = gateway.records.values
        .toList()
        .reversed
        .toList();
    gateway.skipRangeSorting = true;
    final result = await repository.list(from: _day(2), through: _day(1));
    expect(
      (result as DailyStepsFailure).kind,
      DailyStepsFailureKind.invalidData,
    );
  });

  test('repository rejects invalid ranges, cursors and page limits before querying', () async {
    final calls = gateway.ownerArguments.length;
    expect(
      (await repository.list(
        from: _day(1),
        through: _day(2),
      ) as DailyStepsFailure).kind,
      DailyStepsFailureKind.invalidData,
    );
    expect(
      (await repository.list(
        from: _day(3),
        through: _day(1),
        limit: 0,
      ) as DailyStepsFailure).kind,
      DailyStepsFailureKind.invalidData,
    );
    expect(
      (await repository.list(
        from: _day(3),
        through: _day(1),
        limit: 101,
      ) as DailyStepsFailure).kind,
      DailyStepsFailureKind.invalidData,
    );
    expect(
      (await repository.list(
        from: _day(3),
        through: _day(1),
        beforeDate: _day(4),
      ) as DailyStepsFailure).kind,
      DailyStepsFailureKind.invalidData,
    );
    expect(gateway.ownerArguments.length, calls);
    expect(
      (await repository.getForDate(
        _day(-1),
      ) as DailyStepsSuccess<DailyStepRecord?>).value,
      isNull,
    );
  });

  test(
    'daily goal is nullable, owner scoped, and can be created then updated',
    () async {
      expect(
        (await repository.getGoal() as DailyStepsSuccess<StepGoal?>).value,
        isNull,
      );
      final first = (await repository.saveGoal(
        StepGoalDraft(dailyTarget: 7000),
      )) as DailyStepsSuccess<StepGoal>;
      expect(first.value.userId, stepsTestOwner);
      final second = (await repository.saveGoal(
        StepGoalDraft(dailyTarget: 9000),
      )) as DailyStepsSuccess<StepGoal>;
      expect(second.value.dailyTarget, 9000);
      expect(
        (await repository.getGoal() as DailyStepsSuccess<StepGoal?>)
            .value
            ?.dailyTarget,
        9000,
      );
      expect(gateway.ownerArguments, everyElement(stepsTestOwner));
    },
  );

  test('delete removes only the owned record', () async {
    final record = (await repository.create(
      _draft(0, 500),
    )) as DailyStepsSuccess<DailyStepRecord>;
    expect(
      await repository.delete(record.value.id),
      isA<DailyStepsSuccess<void>>(),
    );
    expect(
      (await repository.getForDate(
        _day(0),
      ) as DailyStepsSuccess<DailyStepRecord?>).value,
      isNull,
    );
  });

  test(
    'missing session, session changes, and foreign rows remain safe',
    () async {
      gateway.userId = null;
      expect(
        (await repository.list(
          from: _day(1),
          through: _day(0),
        ) as DailyStepsFailure).kind,
        DailyStepsFailureKind.unauthenticated,
      );
      expect(
        (await repository.saveGoal(
          StepGoalDraft(dailyTarget: 5000),
        ) as DailyStepsFailure).kind,
        DailyStepsFailureKind.unauthenticated,
      );
      expect(gateway.ownerArguments, isEmpty);

      gateway.userId = stepsTestOwner;
      gateway.switchUserAfterNextCall = true;
      expect(
        (await repository.create(_draft(0, 100)) as DailyStepsFailure).kind,
        DailyStepsFailureKind.ownershipMismatch,
      );

      gateway.userId = stepsTestOwner;
      final forged = DailyStepRecord(
        id: '123e4567-e89b-42d3-a456-426614174110',
        ownerUserId: stepsOtherOwner,
        calendarDate: _day(1),
        stepCount: 300,
        source: StepRecordingSource.manual,
        createdAt: stepsTestNow,
        updatedAt: stepsTestNow,
      ).toJson();
      gateway.records[forged['id']! as String] = forged;
      gateway.returnForeignRowForDate = true;
      final loaded = await repository.getForDate(_day(1));
      expect(
        (loaded as DailyStepsFailure).kind,
        DailyStepsFailureKind.invalidData,
      );
    },
  );

  test(
    'save does not cross an authentication change between lookup and write',
    () async {
      gateway.switchUserAfterNextCall = true;
      final result = await repository.saveForDate(_draft(0, 100));
      expect(
        (result as DailyStepsFailure).kind,
        DailyStepsFailureKind.ownershipMismatch,
      );
      expect(gateway.records, isEmpty);
      expect(gateway.ownerArguments, hasLength(1));
    },
  );

  test('gateway failures are mapped and sanitized', () async {
    gateway.failure = const DailyStepsGatewayException(
      DailyStepsGatewayFailureKind.permissionDenied,
    );
    expect(
      (await repository.create(_draft(0, 10)) as DailyStepsFailure).kind,
      DailyStepsFailureKind.permissionDenied,
    );
    gateway.failure = const DailyStepsGatewayException(
      DailyStepsGatewayFailureKind.unavailable,
    );
    expect(
      (await repository.getGoal() as DailyStepsFailure).kind,
      DailyStepsFailureKind.unavailable,
    );
  });

  test(
    'getForDate and list return invalidData for out-of-range calendar years',
    () async {
      final calls = gateway.ownerArguments.length;
      expect(
        (await repository.getForDate(
          DateTime.utc(10000, 1, 1),
        ) as DailyStepsFailure).kind,
        DailyStepsFailureKind.invalidData,
      );
      expect(
        (await repository.list(
          from: DateTime.utc(10000, 1, 1),
          through: DateTime.utc(10000, 1, 2),
        ) as DailyStepsFailure).kind,
        DailyStepsFailureKind.invalidData,
      );
      expect(gateway.ownerArguments.length, calls);
    },
  );

  test(
    'non-Exception throws from steps gateway map to unexpected',
    () async {
      final throwingRepo = SupabaseDailyStepsRepository(
        _ThrowingDailyStepsGateway(),
      );
      expect(
        (await throwingRepo.getForDate(_day(0)) as DailyStepsFailure).kind,
        DailyStepsFailureKind.unexpected,
      );
      expect(
        (await throwingRepo.getGoal() as DailyStepsFailure).kind,
        DailyStepsFailureKind.unexpected,
      );
    },
  );
}

class _ThrowingDailyStepsGateway extends FakeDailyStepsGateway {
  @override
  Future<DailyStepsDataRow?> selectDate(String ownerId, String date) async {
    throw StateError('boom');
  }

  @override
  Future<DailyStepsDataRow?> selectGoal(String ownerId) async {
    throw StateError('boom');
  }
}
