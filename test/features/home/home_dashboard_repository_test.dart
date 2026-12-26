import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';

import '../cardio/support/fake_cardio_activity_repository.dart';

const _ownerA = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _ownerB = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const _recordId = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const _workoutId = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const _manualWorkoutId = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';

void main() {
  test(
    'Home includes only explicitly recorded strength duration plus cardio',
    () async {
      final now = DateTime.now();
      final date = DateTime(now.year, now.month, now.day);
      final started = DateTime(now.year, now.month, now.day, 10).toUtc();
      final legacy = WorkoutSession(
        id: _workoutId,
        ownerId: _ownerA,
        name: 'Historical workout',
        startedAt: started,
        completedAt: started.add(const Duration(minutes: 45)),
        status: WorkoutSessionStatus.completed,
      );
      final manual = WorkoutSession(
        id: _manualWorkoutId,
        ownerId: _ownerA,
        name: 'Manual workout',
        startedAt: started.add(const Duration(hours: 1)),
        completedAt: started.add(const Duration(hours: 1)),
        recordedDurationSeconds: 600,
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      );
      final cardio = CardioActivity(
        id: _recordId,
        ownerUserId: _ownerA,
        activityType: CardioActivityType.running,
        activityAt: started,
        durationSeconds: 900,
        createdAt: started,
        updatedAt: started,
      );
      final repository = HomeDashboardRepository(
        currentUserId: () => _ownerA,
        workouts: _WorkoutHistory([legacy, manual]),
        cardio: FakeCardioActivityRepository(
          ownerId: _ownerA,
          initial: [cardio],
        ),
      );

      final dailyResult = await repository.loadDaily(date);
      final daily = (dailyResult as HomeDashboardLoaded).summary;
      final workoutSummary =
          (daily.workouts
                  as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
              .value;
      expect(
        (workoutSummary.completedStrengthDurationSeconds
                as HomeDashboardAvailable<int?>)
            .value,
        600,
      );
      expect(
        (workoutSummary.cardio as HomeDashboardAvailable<CardioAnalytics>)
            .value
            .durationSeconds,
        900,
      );

      final weeklyResult = await repository.loadWeekly(date);
      final weekly = (weeklyResult as HomeDashboardWeeklyLoaded).summary;
      final day = weekly.days.singleWhere(
        (item) => item.date == DateTime.utc(date.year, date.month, date.day),
      );
      expect(day.completedStrengthWorkouts, 2, reason: 'day=${day.date}');
      expect(day.strengthDurationSeconds, 600);
      expect(day.cardioDurationSeconds, 900);
      expect(day.workoutDurationSeconds, 1500);
      expect(day.completedStrengthWorkouts, 2);
    },
  );

  test(
    'Home leaves strength duration unknown when a completed record omits it',
    () async {
      final now = DateTime.now();
      final date = DateTime(now.year, now.month, now.day);
      final started = DateTime(now.year, now.month, now.day, 10).toUtc();
      final legacy = WorkoutSession(
        id: _workoutId,
        ownerId: _ownerA,
        name: 'Historical workout',
        startedAt: started,
        completedAt: started.add(const Duration(minutes: 45)),
        status: WorkoutSessionStatus.completed,
      );
      final repository = HomeDashboardRepository(
        currentUserId: () => _ownerA,
        workouts: _WorkoutHistory([legacy]),
        cardio: FakeCardioActivityRepository(),
      );

      final result = await repository.loadWeekly(date);
      final weekly = (result as HomeDashboardWeeklyLoaded).summary;
      final day = weekly.days.singleWhere(
        (item) => item.date == DateTime.utc(date.year, date.month, date.day),
      );
      expect(day.completedStrengthWorkouts, 1);
      expect(day.strengthDurationSeconds, isNull);
      expect(day.cardioDurationSeconds, isNull);
      expect(day.workoutDurationSeconds, isNull);
    },
  );

  test('Home excludes estimated and legacyUnspecified strength durations while including activeTimer', () async {
    final now = DateTime.now();
    final date = DateTime(now.year, now.month, now.day);
    final started = DateTime(now.year, now.month, now.day, 10).toUtc();
    final estimated = WorkoutSession(
      id: '11111111-1111-4111-8111-111111111111',
      ownerId: _ownerA,
      name: 'Estimated manual workout',
      startedAt: started,
      completedAt: started,
      recordedDurationSeconds: 900,
      durationSource: WorkoutDurationSource.estimated,
      isManualLog: true,
      status: WorkoutSessionStatus.completed,
    );
    final legacyDuration = WorkoutSession(
      id: '22222222-2222-4222-8222-222222222222',
      ownerId: _ownerA,
      name: 'Legacy duration workout',
      startedAt: started.add(const Duration(hours: 1)),
      completedAt: started.add(const Duration(hours: 2)),
      recordedDurationSeconds: 1800,
      durationSource: WorkoutDurationSource.legacyUnspecified,
      status: WorkoutSessionStatus.completed,
    );
    final measured = WorkoutSession(
      id: '33333333-3333-4333-8333-333333333333',
      ownerId: _ownerA,
      name: 'Active timer workout',
      startedAt: started.add(const Duration(hours: 3)),
      completedAt: started.add(const Duration(hours: 3, minutes: 20)),
      recordedDurationSeconds: 1200,
      durationSource: WorkoutDurationSource.activeTimer,
      status: WorkoutSessionStatus.completed,
    );
    final repository = HomeDashboardRepository(
      currentUserId: () => _ownerA,
      workouts: _WorkoutHistory([estimated, legacyDuration, measured]),
      cardio: FakeCardioActivityRepository(ownerId: _ownerA),
    );

    final daily =
        (await repository.loadDaily(date) as HomeDashboardLoaded).summary;
    final workoutSummary =
        (daily.workouts as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
            .value;
    expect(
      (workoutSummary.completedStrengthDurationSeconds
              as HomeDashboardAvailable<int?>)
          .value,
      1200,
    );
    expect(
      (workoutSummary.estimatedStrengthDurationSeconds
              as HomeDashboardAvailable<int?>)
          .value,
      900,
    );

    final weekly = (await repository.loadWeekly(
      date,
    ) as HomeDashboardWeeklyLoaded).summary;
    final day = weekly.days.singleWhere(
      (item) => item.date == DateTime.utc(date.year, date.month, date.day),
    );
    expect(day.completedStrengthWorkouts, 3);
    expect(day.strengthDurationSeconds, 1200);
    expect(day.estimatedStrengthDurationSeconds, 900);
  });

  test('Friday regression keeps 4 estimated strength logs separate from 10m recorded cardio', () async {
    final now = DateTime.now();
    final date = DateTime(now.year, now.month, now.day);
    final started = DateTime(now.year, now.month, now.day, 9).toUtc();
    final estimatedSessions = [
      for (var i = 0; i < 4; i++)
        WorkoutSession(
          id: '11111111-1111-4111-8111-11111111120$i',
          ownerId: _ownerA,
          name: 'Strength Exercise ${i + 1}',
          startedAt: started.add(Duration(minutes: i * 10)),
          completedAt: started.add(Duration(minutes: i * 10)),
          recordedDurationSeconds: 210,
          durationSource: WorkoutDurationSource.estimated,
          isManualLog: true,
          status: WorkoutSessionStatus.completed,
        ),
    ];
    final cardio = CardioActivity(
      id: '22222222-2222-4222-8222-222222222201',
      ownerUserId: _ownerA,
      activityType: CardioActivityType.running,
      activityAt: started.add(const Duration(hours: 1)),
      durationSeconds: 600,
      createdAt: started.add(const Duration(hours: 1)),
      updatedAt: started.add(const Duration(hours: 1)),
    );
    final repository = HomeDashboardRepository(
      currentUserId: () => _ownerA,
      workouts: _WorkoutHistory(estimatedSessions),
      cardio: FakeCardioActivityRepository(ownerId: _ownerA, initial: [cardio]),
    );

    final daily =
        (await repository.loadDaily(date) as HomeDashboardLoaded).summary;
    final workoutSummary =
        (daily.workouts as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
            .value;
    expect(
      (workoutSummary.completedStrengthSessions as HomeDashboardAvailable<int>)
          .value,
      4,
    );
    expect(
      (workoutSummary.completedStrengthDurationSeconds
              as HomeDashboardAvailable<int?>)
          .value,
      isNull,
    );
    expect(
      (workoutSummary.estimatedStrengthDurationSeconds
              as HomeDashboardAvailable<int?>)
          .value,
      840,
    );
    expect(
      (workoutSummary.cardio as HomeDashboardAvailable<CardioAnalytics>)
          .value
          .durationSeconds,
      600,
    );

    final weekly = (await repository.loadWeekly(
      date,
    ) as HomeDashboardWeeklyLoaded).summary;
    final day = weekly.days.singleWhere(
      (item) => item.date == DateTime.utc(date.year, date.month, date.day),
    );
    expect(day.completedStrengthWorkouts, 4);
    expect(day.cardioActivities, 1);
    expect(day.strengthDurationSeconds, isNull);
    expect(day.estimatedStrengthDurationSeconds, 840);
    expect(day.cardioDurationSeconds, 600);
    expect(day.workoutDurationSeconds, 600);
    expect(weekly.estimatedStrengthDurationSeconds, 840);
    expect(weekly.workoutDurationSeconds, 600);
  });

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

  test('same-user auth emission including case variant does not supersede in-flight weekly load', () async {
    final today = DateTime.now();
    final date = DateTime.utc(today.year, today.month, today.day);
    final gate = Completer<DailyStepsResult<List<DailyStepRecord>>>();
    final changes = StreamController<String?>.broadcast();
    final repository = HomeDashboardRepository(
      currentUserId: () => _ownerA,
      authenticatedUserChanges: changes.stream,
      steps: _Steps(record: null, goal: null, weeklyGate: gate),
    );
    final pending = repository.loadWeekly(today);
    changes.add(_ownerA);
    changes.add(_ownerA.toUpperCase());
    await Future<void>.delayed(Duration.zero);
    gate.complete(DailyStepsSuccess([_stepsAt(date, 250, owner: _ownerA)]));

    final result = await pending;
    expect(result, isA<HomeDashboardWeeklyLoaded>());
    final loaded = result as HomeDashboardWeeklyLoaded;
    final day = loaded.summary.days.firstWhere((d) => d.date == date);
    expect(day.steps, 250);
    repository.dispose();
    await changes.close();
  });

  test(
    'sign-out and sign-in null transitions supersede in-flight weekly requests',
    () async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);

      // ownerA -> null transition
      String? ownerOut = _ownerA;
      final gateOut = Completer<DailyStepsResult<List<DailyStepRecord>>>();
      final changesOut = StreamController<String?>.broadcast();
      final repoOut = HomeDashboardRepository(
        currentUserId: () => ownerOut,
        authenticatedUserChanges: changesOut.stream,
        steps: _Steps(record: null, goal: null, weeklyGate: gateOut),
      );
      final pendingOut = repoOut.loadWeekly(today);
      ownerOut = null;
      changesOut.add(null);
      await Future<void>.delayed(Duration.zero);
      gateOut.complete(
        DailyStepsSuccess([_stepsAt(date, 100, owner: _ownerA)]),
      );
      expect(await pendingOut, isA<HomeDashboardWeeklySuperseded>());
      repoOut.dispose();
      await changesOut.close();

      // null -> ownerA transition after construction before auth stream emits
      String? ownerIn;
      final gateIn = Completer<DailyStepsResult<List<DailyStepRecord>>>();
      final changesIn = StreamController<String?>.broadcast();
      final repoIn = HomeDashboardRepository(
        currentUserId: () => ownerIn,
        authenticatedUserChanges: changesIn.stream,
        steps: _Steps(record: null, goal: null, weeklyGate: gateIn),
      );
      expect(
        await repoIn.loadWeekly(today),
        const HomeDashboardWeeklyFailure(
          HomeDashboardLoadFailureReason.unauthenticated,
        ),
      );
      ownerIn = _ownerA;
      final pendingIn = repoIn.loadWeekly(today);
      // Same-user emission matching the newly synced _knownOwner must not supersede.
      changesIn.add(_ownerA);
      await Future<void>.delayed(Duration.zero);
      gateIn.complete(DailyStepsSuccess([_stepsAt(date, 400, owner: _ownerA)]));
      expect(await pendingIn, isA<HomeDashboardWeeklyLoaded>());
      repoIn.dispose();
      await changesIn.close();
    },
  );

  test('overlapping loadWeekly calls supersede the older request without overwriting newer data', () async {
    final today = DateTime.now();
    final date = DateTime.utc(today.year, today.month, today.day);
    final firstGate = Completer<DailyStepsResult<List<DailyStepRecord>>>();
    final secondGate = Completer<DailyStepsResult<List<DailyStepRecord>>>();
    var call = 0;
    final steps = _SequencedWeeklySteps(
      onList: () => (++call == 1 ? firstGate : secondGate).future,
    );
    final repository = HomeDashboardRepository(
      currentUserId: () => _ownerA,
      steps: steps,
    );

    final older = repository.loadWeekly(today);
    final newer = repository.loadWeekly(today);
    secondGate.complete(
      DailyStepsSuccess([_stepsAt(date, 900, owner: _ownerA)]),
    );
    final newerResult = await newer;
    firstGate.complete(
      DailyStepsSuccess([_stepsAt(date, 100, owner: _ownerA)]),
    );
    final olderResult = await older;

    expect(newerResult, isA<HomeDashboardWeeklyLoaded>());
    final day = (newerResult as HomeDashboardWeeklyLoaded).summary.days
        .firstWhere((d) => d.date == date);
    expect(day.steps, 900);
    expect(olderResult, isA<HomeDashboardWeeklySuperseded>());
    repository.dispose();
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

class _WorkoutHistory implements WorkoutHistoryRepository {
  _WorkoutHistory(this.sessions);

  final List<WorkoutSession> sessions;

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async => WorkoutSuccess(
    (sessions
            .where(
              (session) =>
                  (status == null || session.status == status) &&
                  (from == null || !session.startedAt.isBefore(from)) &&
                  (through == null || !session.startedAt.isAfter(through)),
            )
            .toList()
          ..sort((left, right) => right.startedAt.compareTo(left.startedAt)))
        .take(limit)
        .toList(),
  );

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

class _SequencedWeeklySteps implements DailyStepsRepository {
  _SequencedWeeklySteps({required this.onList});

  final Future<DailyStepsResult<List<DailyStepRecord>>> Function() onList;

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) => onList();

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async =>
      const DailyStepsSuccess(null);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
