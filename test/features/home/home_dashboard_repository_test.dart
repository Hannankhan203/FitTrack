import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';

import '../cardio/support/fake_cardio_activity_repository.dart';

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
    'weekly aggregation keeps saved zero steps separate from a missing day',
    () async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      final repository = HomeDashboardRepository(
        currentUserId: () => _ownerA,
        meals: _Meals(),
        hydrationEntries: _HydrationTotal(0),
        steps: _Steps(
          record: null,
          goal: null,
          weeklyRecords: [_stepsAt(date, 0)],
        ),
      );
      final result = await repository.loadWeekly(today);
      expect(result, isA<HomeDashboardWeeklyLoaded>());
      final summary = (result as HomeDashboardWeeklyLoaded).summary;
      final stepRepository = repository.steps as _Steps;
      final bounds = homeDashboardWeekBounds(today);
      expect(stepRepository.requestedFrom, bounds.from);
      expect(stepRepository.requestedThrough, bounds.through);
      expect(stepRepository.requestedLimit, 100);
      expect(summary.through, date);
      expect(summary.days.last.steps, 0);
      expect(summary.stepsRecordedDays, 1);
      expect(summary.days.last.hydrationMl, isNull);
      expect(
        summary.isPartial,
        isTrue,
      ); // Other repositories are intentionally absent.
    },
  );

  test(
    'weekly aggregation exposes cardio duration and recorded distance',
    () async {
      final now = DateTime.now();
      final date = DateTime.utc(now.year, now.month, now.day);
      final localActivityAt = DateTime(
        now.year,
        now.month,
        now.day,
        12,
      ).toUtc();
      final activity = CardioActivity(
        id: '123e4567-e89b-42d3-a456-426614174101',
        ownerUserId: cardioTestOwner,
        activityType: CardioActivityType.running,
        activityAt: localActivityAt,
        durationSeconds: 1800,
        distanceKm: 4.25,
        createdAt: localActivityAt,
        updatedAt: localActivityAt,
      );
      final result = await HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        cardio: FakeCardioActivityRepository(initial: [activity]),
      ).loadWeekly(now);

      final summary = (result as HomeDashboardWeeklyLoaded).summary;
      final day = summary.days.singleWhere((value) => value.date == date);
      expect(day.cardioActivities, 1);
      expect(day.cardioDurationSeconds, 1800);
      expect(day.cardioDistanceKm, 4.25);
      expect(day.cardioDistanceRecordedActivities, 1);
    },
  );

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

  test('account change discards an in-flight weekly result', () async {
    var owner = _ownerA;
    final today = DateTime.now();
    final date = DateTime.utc(today.year, today.month, today.day);
    final gate = Completer<DailyStepsResult<List<DailyStepRecord>>>();
    final changes = StreamController<String?>.broadcast();
    final repository = HomeDashboardRepository(
      currentUserId: () => owner,
      authenticatedUserChanges: changes.stream,
      steps: _Steps(record: null, goal: null, weeklyGate: gate),
    );
    final pending = repository.loadWeekly(today);
    owner = _ownerB;
    changes.add(owner);
    gate.complete(DailyStepsSuccess([_stepsAt(date, 100, owner: _ownerA)]));
    expect(await pending, isA<HomeDashboardWeeklySuperseded>());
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

DailyStepRecord _stepsAt(DateTime date, int count, {String owner = _ownerA}) =>
    DailyStepRecord(
      id: _recordId,
      ownerUserId: owner,
      calendarDate: date,
      stepCount: count,
      source: StepRecordingSource.manual,
      createdAt: date,
      updatedAt: date,
    );

class _Meals implements MealRepository {
  _Meals({this.failure = false, this.onDate});
  final bool failure;
  final void Function(DateTime)? onDate;
  int calls = 0;

  @override
  String? get currentUserId => _ownerA;

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async => const MealRepositorySuccess(<MealEntry>[]);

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
  Future<HydrationResult<List<HydrationEntry>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async => const HydrationSuccess(<HydrationEntry>[]);
  @override
  Future<HydrationResult<int>> totalForDate(DateTime date) async =>
      HydrationSuccess(total);
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Steps implements DailyStepsRepository {
  _Steps({
    this.onDate,
    this.record,
    required this.goal,
    this.gate,
    this.weeklyRecords = const [],
    this.weeklyGate,
  });
  final void Function(DateTime)? onDate;
  final DailyStepRecord? record;
  final StepGoal? goal;
  final Completer<DailyStepsResult<DailyStepRecord?>>? gate;
  final List<DailyStepRecord> weeklyRecords;
  final Completer<DailyStepsResult<List<DailyStepRecord>>>? weeklyGate;
  DateTime? requestedFrom;
  DateTime? requestedThrough;
  int? requestedLimit;
  DateTime? requestedDate;
  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) => _loadWeekly(from, through, limit);

  Future<DailyStepsResult<List<DailyStepRecord>>> _loadWeekly(
    DateTime from,
    DateTime through,
    int limit,
  ) {
    requestedFrom = from;
    requestedThrough = through;
    requestedLimit = limit;
    return weeklyGate?.future ??
        Future.value(
          DailyStepsSuccess(
            weeklyRecords
                .where(
                  (r) =>
                      !r.calendarDate.isBefore(from) &&
                      !r.calendarDate.isAfter(through),
                )
                .toList(),
          ),
        );
  }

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
