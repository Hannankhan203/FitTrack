import 'package:fittrack/features/hydration/data/hydration_gateway.dart';
import 'package:fittrack/features/hydration/data/supabase_hydration_repositories.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_hydration_gateway.dart';

void main() {
  late FakeHydrationGateway gateway;
  late SupabaseHydrationEntryRepository entries;
  late SupabaseHydrationGoalRepository goals;
  final day = DateTime(2026, 12, 9, 18);

  setUp(() {
    gateway = FakeHydrationGateway();
    entries = SupabaseHydrationEntryRepository(gateway);
    goals = SupabaseHydrationGoalRepository(gateway);
  });

  HydrationEntryDraft draft(int ml, {DateTime? date}) => HydrationEntryDraft(
    amountMl: ml,
    consumedDate: date ?? day,
    consumedAt: DateTime.utc(2026, 12, 9, 15),
  );

  test(
    'entry creation derives owner from session; get-by-date and total work',
    () async {
      final created = await entries.create(draft(400));
      expect(created, isA<HydrationSuccess<HydrationEntry>>());
      expect(gateway.entries.values.single['user_id'], hydrationOwner);
      expect(gateway.entries.values.single['consumed_date'], '2026-12-09');
      expect(
        await entries.getForDate(day),
        isA<HydrationSuccess<List<HydrationEntry>>>(),
      );
      expect(
        (await entries.totalForDate(day) as HydrationSuccess<int>).value,
        400,
      );
      expect(gateway.userId, hydrationOwner);
    },
  );

  test('missing goal is successful null and can be created once', () async {
    expect(await goals.getCurrent(), isA<HydrationSuccess<HydrationGoal?>>());
    expect(
      (await goals.getCurrent() as HydrationSuccess<HydrationGoal?>).value,
      isNull,
    );
    final created = await goals.create(HydrationGoalDraft(targetMl: 2200));
    expect(
      (created as HydrationSuccess<HydrationGoal>).value.userId,
      hydrationOwner,
    );
    expect(
      await goals.create(HydrationGoalDraft(targetMl: 2400)),
      isA<HydrationFailure<HydrationGoal>>(),
    );
  });

  test(
    'gateway errors map to sanitized typed failures; empty stays distinct',
    () async {
      gateway.failure = const HydrationGatewayException(
        HydrationGatewayFailureKind.unavailable,
      );
      final result = await goals.getCurrent();
      expect(
        (result as HydrationFailure<HydrationGoal?>).kind,
        HydrationFailureKind.unavailable,
      );
      gateway.failure = const HydrationGatewayException(
        HydrationGatewayFailureKind.permissionDenied,
      );
      expect(
        (await entries.getForDate(
          day,
        ) as HydrationFailure<List<HydrationEntry>>).kind,
        HydrationFailureKind.permissionDenied,
      );
    },
  );

  test('session change during read rejects result and invalid session is unauthenticated', () async {
    gateway.switchUserAfterCall = true;
    expect(
      (await goals.getCurrent() as HydrationFailure<HydrationGoal?>).kind,
      HydrationFailureKind.ownershipMismatch,
    );
    gateway.userId = 'invalid';
    expect(
      (await entries.create(
        draft(100),
      ) as HydrationFailure<HydrationEntry>).kind,
      HydrationFailureKind.unauthenticated,
    );
  });

  test(
    'updates use expected version and return conflict after a stale write',
    () async {
      final created = (await entries.create(
        draft(250),
      ) as HydrationSuccess<HydrationEntry>).value;
      final updated = await entries.update(
        created.id,
        HydrationEntryDraft.editing(created, amountMl: 300),
        expectedUpdatedAt: created.updatedAt,
      );
      expect(updated, isA<HydrationSuccess<HydrationEntry>>());
      final stale = await entries.update(
        created.id,
        draft(350),
        expectedUpdatedAt: created.updatedAt,
      );
      expect(
        (stale as HydrationFailure<HydrationEntry>).kind,
        HydrationFailureKind.conflict,
      );
      final row = gateway.entries[created.id]!;
      expect(row['consumed_date'], '2026-12-09');
      expect(
        row['consumed_at'],
        DateTime.utc(2026, 12, 9, 15).toIso8601String(),
      );
    },
  );

  test('invalid paging and malformed server data are rejected', () async {
    expect(
      (await entries.listHistory(
        limit: 101,
      ) as HydrationFailure<List<HydrationEntry>>).kind,
      HydrationFailureKind.invalidData,
    );
    gateway.entries['123e4567-e89b-42d3-a456-426614174010'] = {
      'id': '123e4567-e89b-42d3-a456-426614174010',
      'user_id': hydrationOwner,
      'amount_ml': -1,
      'consumed_date': '2026-12-09',
      'consumed_at': hydrationNow.toIso8601String(),
      'created_at': hydrationNow.toIso8601String(),
      'updated_at': hydrationNow.toIso8601String(),
    };
    expect(
      (await entries.getForDate(
        day,
      ) as HydrationFailure<List<HydrationEntry>>).kind,
      HydrationFailureKind.invalidData,
    );
  });

  test(
    'maps StateError throws to unexpected, TypeError decode to invalidData, and accepts mixed-case owner UUIDs',
    () async {
      gateway.failure = StateError('hydration gateway crash');
      expect(
        (await entries.getForDate(
          day,
        ) as HydrationFailure<List<HydrationEntry>>).kind,
        HydrationFailureKind.unexpected,
      );
      expect(
        (await goals.getCurrent() as HydrationFailure<HydrationGoal?>).kind,
        HydrationFailureKind.unexpected,
      );

      gateway.failure = null;
      gateway.goal = {
        'user_id': hydrationOwner,
        'target_ml': 'not-an-int',
        'created_at': hydrationNow.toIso8601String(),
        'updated_at': hydrationNow.toIso8601String(),
      };
      expect(
        (await goals.getCurrent() as HydrationFailure<HydrationGoal?>).kind,
        HydrationFailureKind.invalidData,
      );

      gateway.goal = {
        'user_id': hydrationOwner,
        'target_ml': 2500,
        'created_at': hydrationNow.toIso8601String(),
        'updated_at': hydrationNow.toIso8601String(),
      };
      gateway.userId = hydrationOwner.toUpperCase();
      final loadedGoal = await goals.getCurrent();
      expect(loadedGoal, isA<HydrationSuccess<HydrationGoal?>>());
      expect(
        (loadedGoal as HydrationSuccess<HydrationGoal?>).value?.targetMl,
        2500,
      );
    },
  );
}
