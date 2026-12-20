import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fittrack/features/nutrition/data/nutrition_goals_gateway.dart';
import 'package:fittrack/features/nutrition/data/supabase_nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
const _other = '123e4567-e89b-42d3-a456-426614174001';

void main() {
  test('Supabase nutrition-goal gateway rejects a non-session owner', () async {
    final client = SupabaseClient(
      'https://fittrack-test.supabase.co',
      'test-publishable-key',
    );
    addTearDown(client.dispose);
    final gateway = SupabaseNutritionGoalsGateway(client);

    await expectLater(
      gateway.selectOwned(_owner),
      throwsA(
        isA<NutritionGoalsGatewayException>().having(
          (error) => error.kind,
          'failure kind',
          NutritionGoalsGatewayFailure.permissionDenied,
        ),
      ),
    );
  });

  testWidgets('nutrition validation does not expose raw model errors', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NutritionGoalsPage(repository: _EmptyGoalsRepository()),
      ),
    );
    await tester.pumpAndSettle();
    final saveButton = find.text('Save goals');
    await tester.scrollUntilVisible(
      saveButton,
      200,
      scrollable: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    expect(
      find.text('Set at least one valid goal and check the target values.'),
      findsOneWidget,
    );
    expect(
      find.text('At least one nutrition target is required.'),
      findsNothing,
    );
    expect(find.text('Set at least one nutrition goal.'), findsNothing);
  });

  test(
    'derives owner, handles missing record, creates and updates goals',
    () async {
      final gateway = _FakeGoalsGateway()..authenticatedUserId = _owner;
      final repository = SupabaseNutritionGoalsRepository(gateway);
      expect(repository.currentUserId, _owner);
      expect(
        (await repository.loadCurrent()
                as NutritionGoalsSuccess<NutritionGoals?>)
            .value,
        isNull,
      );
      final created = await repository.save(
        NutritionGoalsDraft(dailyCaloriesKcal: 2100),
      );
      expect(created, isA<NutritionGoalsSuccess<NutritionGoals>>());
      expect(gateway.row!['user_id'], _owner);
      expect(
        (created as NutritionGoalsSuccess<NutritionGoals>).value.dailyProteinG,
        isNull,
      );
      final updated = await repository.save(
        NutritionGoalsDraft(dailyProteinG: 123.5, dailyFatG: 65),
        expectedUpdatedAt: created.value.updatedAt,
      );
      expect(updated, isA<NutritionGoalsSuccess<NutritionGoals>>());
      final saved = (updated as NutritionGoalsSuccess<NutritionGoals>).value;
      expect(saved.dailyCaloriesKcal, isNull);
      expect(saved.dailyProteinG, 123.5);
      expect(gateway.writes, 2);
    },
  );

  test(
    'rejects unauthenticated use and detects session change during read',
    () async {
      final gateway = _FakeGoalsGateway();
      final repository = SupabaseNutritionGoalsRepository(gateway);
      expect(
        (await repository.loadCurrent() as NutritionGoalsFailure).kind,
        NutritionGoalsFailureKind.unauthenticated,
      );
      gateway.authenticatedUserId = _owner;
      gateway.changeUserOnRead = true;
      expect(
        (await repository.loadCurrent() as NutritionGoalsFailure).kind,
        NutritionGoalsFailureKind.ownershipMismatch,
      );
    },
  );

  test(
    'stale writes return conflict and do not overwrite newer goals',
    () async {
      final gateway = _FakeGoalsGateway()..authenticatedUserId = _owner;
      final repository = SupabaseNutritionGoalsRepository(gateway);
      final initial = (await repository.save(
        NutritionGoalsDraft(dailyFatG: 50),
      )) as NutritionGoalsSuccess<NutritionGoals>;
      final changed = (await repository.save(
        NutritionGoalsDraft(dailyFatG: 60),
        expectedUpdatedAt: initial.value.updatedAt,
      )) as NutritionGoalsSuccess<NutritionGoals>;
      final stale = await repository.save(
        NutritionGoalsDraft(dailyFatG: 70),
        expectedUpdatedAt: initial.value.updatedAt,
      );
      expect(
        (stale as NutritionGoalsFailure<NutritionGoals>).kind,
        NutritionGoalsFailureKind.conflict,
      );
      expect(gateway.row!['daily_fat_g'], changed.value.dailyFatG);
    },
  );

  test(
    'refuses a row for another owner and rechecks session after writes',
    () async {
      final gateway = _FakeGoalsGateway()..authenticatedUserId = _owner;
      final repository = SupabaseNutritionGoalsRepository(gateway);
      final now = DateTime.now().toUtc().toIso8601String();
      gateway.row = {
        'user_id': _other,
        'daily_calories_kcal': 2000,
        'daily_protein_g': null,
        'daily_carbohydrates_g': null,
        'daily_fat_g': null,
        'created_at': now,
        'updated_at': now,
      };
      gateway.returnForeignRow = true;
      expect(
        (await repository.loadCurrent() as NutritionGoalsFailure).kind,
        NutritionGoalsFailureKind.ownershipMismatch,
      );
      gateway.row = null;
      gateway.changeUserOnInsert = true;
      expect(
        (await repository.save(
          NutritionGoalsDraft(dailyProteinG: 100),
        ) as NutritionGoalsFailure<NutritionGoals>).kind,
        NutritionGoalsFailureKind.ownershipMismatch,
      );
    },
  );

  test('sanitizes gateway failures into typed result', () async {
    final gateway = _FakeGoalsGateway()..authenticatedUserId = _owner;
    gateway.failure = NutritionGoalsGatewayFailure.unavailable;
    final result = await SupabaseNutritionGoalsRepository(gateway)
        .loadCurrent();
    expect(
      (result as NutritionGoalsFailure).kind,
      NutritionGoalsFailureKind.unavailable,
    );
  });
}

class _EmptyGoalsRepository implements NutritionGoalsRepository {
  @override
  String? get currentUserId => _owner;

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async =>
      const NutritionGoalsSuccess(null);

  @override
  Future<NutritionGoalsResult<NutritionGoals>> save(
    NutritionGoalsDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async => const NutritionGoalsFailure(NutritionGoalsFailureKind.unexpected);
}

class _FakeGoalsGateway implements NutritionGoalsGateway {
  @override
  String? authenticatedUserId;
  bool changeUserOnRead = false;
  bool changeUserOnInsert = false;
  bool returnForeignRow = false;
  NutritionGoalsGatewayFailure? failure;
  NutritionGoalRow? row;
  int writes = 0;

  @override
  Future<NutritionGoalRow?> selectOwned(String userId) async {
    _throwIfFailed();
    if (changeUserOnRead) authenticatedUserId = _other;
    if (row?['user_id'] != userId && !returnForeignRow) return null;
    return row;
  }

  @override
  Future<NutritionGoalRow> insertOwned(
    String userId,
    NutritionGoalRow values,
  ) async {
    _throwIfFailed();
    row = {...values, 'user_id': userId};
    writes++;
    if (changeUserOnInsert) authenticatedUserId = _other;
    return row!;
  }

  @override
  Future<NutritionGoalRow?> updateOwned(
    String userId,
    NutritionGoalRow values, {
    required DateTime expectedUpdatedAt,
  }) async {
    _throwIfFailed();
    if (row?['user_id'] != userId ||
        DateTime.parse(row!['updated_at'] as String) != expectedUpdatedAt) {
      return null;
    }
    final now = DateTime.now().toUtc().add(Duration(milliseconds: writes + 1));
    row = {...row!, ...values, 'updated_at': now.toIso8601String()};
    writes++;
    return row;
  }

  void _throwIfFailed() {
    if (failure case final kind?) throw NutritionGoalsGatewayException(kind);
  }
}
