import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';

const _ownerA = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _ownerB = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const _recordId = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';

void main() {
  test(
    'daily aggregation preserves zero, empty meals, and unset goals',
    () async {
      var mealDate = DateTime.utc(2024, 2, 29);
      var stepDate = DateTime.utc(2024, 2, 29);
      final meals = _Meals(onDate: (value) => mealDate = value);
      final steps = _Steps(
        onDate: (value) => stepDate = value,
        record: _zeroSteps(),
        goal: null,
      );
      final repository = HomeDashboardRepository(
        currentUserId: () => _ownerA,
        meals: meals,
        nutritionGoals: _NutritionGoals(null),
        hydrationEntries: _HydrationTotal(0),
        steps: steps,
      );
      final result = await repository.loadDaily(DateTime(2024, 2, 29, 23, 59));

      expect(result, isA<HomeDashboardLoaded>());
      final summary = (result as HomeDashboardLoaded).summary;
      expect(summary.date, DateTime.utc(2024, 2, 29));
      expect(mealDate, DateTime.utc(2024, 2, 29));
      expect(stepDate, DateTime.utc(2024, 2, 29));
      final nutrition =
          (summary.nutrition
                  as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
              .value;
      expect(nutrition.intake.entryCount, 0);
      expect(nutrition.intake.caloriesKcal, 0);
      expect(nutrition.goals, isA<HomeDashboardAvailable<NutritionGoals?>>());
      expect(
        (summary.steps as HomeDashboardAvailable<HomeDashboardStepsSummary>)
            .value
            .record
            ?.stepCount,
        0,
      );
      expect(
        (summary.hydration
                as HomeDashboardAvailable<HomeDashboardHydrationSummary>)
            .value
            .consumedMl,
        0,
      );
      expect(summary.isPartial, isTrue); // Other sources are not configured.
    },
  );

  test(
    'one feature failure stays local and other loaded zeroes survive',
    () async {
      final repository = HomeDashboardRepository(
        currentUserId: () => _ownerA,
        meals: _Meals(failure: true),
        hydrationEntries: _HydrationTotal(0),
        steps: _Steps(record: _zeroSteps(), goal: null),
      );
      final result = await repository.loadDaily(DateTime(2024, 2, 29));
      final summary = (result as HomeDashboardLoaded).summary;

      expect(summary.nutrition, isA<HomeDashboardUnavailable>());
      expect(
        (summary.steps as HomeDashboardAvailable<HomeDashboardStepsSummary>)
            .value
            .record
            ?.stepCount,
        0,
      );
      expect(
        (summary.hydration
                as HomeDashboardAvailable<HomeDashboardHydrationSummary>)
            .value
            .consumedMl,
        0,
      );
    },
  );

  test('future selected date is rejected before repository reads', () async {
    final meals = _Meals();
    final result = await HomeDashboardRepository(
      currentUserId: () => _ownerA,
      meals: meals,
    ).loadDaily(DateTime.now().add(const Duration(days: 2)));

    expect(result, isA<HomeDashboardLoadFailure>());
    expect(meals.calls, 0);
  });

  test(
    'signed-out aggregation performs no reads and reports unauthenticated',
    () async {
      final meals = _Meals();
      final result = await HomeDashboardRepository(
        currentUserId: () => null,
        meals: meals,
      ).loadDaily(DateTime(2024, 2, 29));

      expect(meals.calls, 0);
      expect(result, isA<HomeDashboardLoaded>());
      expect(
        ((result as HomeDashboardLoaded).summary.nutrition
                as HomeDashboardUnavailable<HomeDashboardNutritionSummary>)
            .reason,
        HomeDashboardUnavailableReason.unauthenticated,
      );
    },
  );

  test('account change discards an in-flight daily result', () async {
    var owner = _ownerA;
    final gate = Completer<DailyStepsResult<DailyStepRecord?>>();
    final changes = StreamController<String?>.broadcast();
    final steps = _Steps(gate: gate, record: _zeroSteps(), goal: null);
    final repository = HomeDashboardRepository(
      currentUserId: () => owner,
      authenticatedUserChanges: changes.stream,
      steps: steps,
    );
    final pending = repository.loadDaily(DateTime(2024, 3, 1));
    owner = _ownerB;
    changes.add(owner);
    gate.complete(DailyStepsSuccess(_zeroSteps(owner: _ownerA)));

    expect(await pending, isA<HomeDashboardSuperseded>());
    repository.dispose();
    await changes.close();
  });
}

DailyStepRecord _zeroSteps({String owner = _ownerA}) => DailyStepRecord(
  id: _recordId,
  ownerUserId: owner,
  calendarDate: DateTime.utc(2024, 2, 29),
  stepCount: 0,
  source: StepRecordingSource.manual,
  createdAt: DateTime.utc(2024, 2, 29),
  updatedAt: DateTime.utc(2024, 2, 29),
);

class _Meals implements MealRepository {
  _Meals({this.failure = false, this.onDate});
  final bool failure;
  final void Function(DateTime)? onDate;
  int calls = 0;

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listForDate(
    DateTime date, {
    MealType? mealType,
    int limit = 100,
  }) async {
    calls++;
    onDate?.call(date);
    return failure
        ? const MealRepositoryFailure(MealRepositoryFailureKind.unavailable)
        : const MealRepositorySuccess(<MealEntry>[]);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NutritionGoals implements NutritionGoalsRepository {
  _NutritionGoals(this.value);
  final NutritionGoals? value;
  @override
  String? get currentUserId => _ownerA;
  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async =>
      NutritionGoalsSuccess(value);
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HydrationTotal implements HydrationEntryRepository {
  _HydrationTotal(this.total);
  final int total;
  @override
  Future<HydrationResult<int>> totalForDate(DateTime date) async =>
      HydrationSuccess(total);
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Steps implements DailyStepsRepository {
  _Steps({this.onDate, this.record, required this.goal, this.gate});
  final void Function(DateTime)? onDate;
  final DailyStepRecord? record;
  final StepGoal? goal;
  final Completer<DailyStepsResult<DailyStepRecord?>>? gate;
  DateTime? requestedDate;
  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(DateTime date) {
    requestedDate = date;
    onDate?.call(date);
    return gate?.future ?? Future.value(DailyStepsSuccess(record));
  }

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async =>
      DailyStepsSuccess(goal);
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
