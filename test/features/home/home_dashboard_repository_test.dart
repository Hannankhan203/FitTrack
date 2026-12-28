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

  group('canonical completed-exercise counting', () {
    final fixedNow = DateTime(2026, 3, 18, 18); // Wednesday
    final wednesday = DateTime(2026, 3, 18);
    final tuesday = DateTime(2026, 3, 17);
    final monday = DateTime(2026, 3, 16);

    String uuid(int n) =>
        '11111111-1111-4111-8111-${n.toString().padLeft(12, '0')}';

    WorkoutSession makeSession(
      int idSeed, {
      required DateTime localStart,
      WorkoutSessionStatus status = WorkoutSessionStatus.completed,
      String ownerId = _ownerA,
      String name = 'Upper Body Template',
    }) {
      final startedUtc = localStart.toUtc();
      return WorkoutSession(
        id: uuid(idSeed),
        ownerId: ownerId,
        name: name,
        startedAt: startedUtc,
        completedAt: status == WorkoutSessionStatus.completed
            ? startedUtc.add(const Duration(minutes: 45))
            : null,
        status: status,
      );
    }

    WorkoutAnalyticsRecord makeExerciseRecord({
      required WorkoutSession session,
      required int exerciseEntrySeed,
      required String exerciseId,
      required int order,
      int? setSeed,
      bool setCompleted = true,
      int setNumber = 1,
    }) {
      final entryId = uuid(exerciseEntrySeed);
      return WorkoutAnalyticsRecord(
        session: session,
        exercise: WorkoutSessionExercise(
          id: entryId,
          sessionId: session.id,
          exercise: WorkoutExerciseReference(
            exerciseId: exerciseId,
            isCustom: false,
          ),
          order: order,
        ),
        set: setSeed == null
            ? null
            : WorkoutSet(
                id: uuid(setSeed),
                ownerId: session.ownerId,
                sessionExerciseId: entryId,
                setNumber: setNumber,
                repetitions: 10,
                weightKg: 60,
                isCompleted: setCompleted,
                createdAt: session.startedAt,
                updatedAt: session.startedAt,
              ),
      );
    }

    test(
      '1 completed template session with 5 completed exercises yields 1 workout and 5 exercises in daily and weekly summaries',
      () async {
        final session = makeSession(
          1,
          localStart: DateTime(2026, 3, 18, 9),
        );
        final records = [
          for (var i = 0; i < 5; i++)
            makeExerciseRecord(
              session: session,
              exerciseEntrySeed: 100 + i,
              exerciseId: 'exercise_$i',
              order: i + 1,
              setSeed: 200 + i,
              setCompleted: true,
            ),
        ];
        final workouts = _WorkoutHistoryAndAnalytics(
          sessions: [session],
          analyticsRecords: records,
        );
        final repository = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          workouts: workouts,
          cardio: FakeCardioActivityRepository(ownerId: _ownerA),
          clock: () => fixedNow,
        );

        final daily =
            (await repository.loadDaily(wednesday) as HomeDashboardLoaded)
                .summary;
        final workoutSummary =
            (daily.workouts
                    as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                .value;
        expect(
          (workoutSummary.completedStrengthSessions
                  as HomeDashboardAvailable<int>)
              .value,
          1,
        );
        expect(
          (workoutSummary.completedStrengthExercises
                  as HomeDashboardAvailable<int>)
              .value,
          5,
        );
        expect(
          (workoutSummary.cardio as HomeDashboardAvailable<CardioAnalytics>)
              .value
              .activityCount,
          0,
        );

        final weekly =
            (await repository.loadWeekly(wednesday)
                    as HomeDashboardWeeklyLoaded)
                .summary;
        final wedDay = weekly.days.singleWhere(
          (day) => day.date == DateTime.utc(2026, 3, 18),
        );
        expect(wedDay.completedStrengthWorkouts, 1);
        expect(wedDay.completedStrengthExercises, 5);
        expect(weekly.completedStrengthWorkouts, 1);
        expect(weekly.completedStrengthExercises, 5);
        expect(workouts.analyticsCalls, 2);
      },
    );

    test(
      '1 completed session with 5 planned exercises where only 3 have completed sets yields 1 workout and 3 exercises',
      () async {
        final session = makeSession(
          2,
          localStart: DateTime(2026, 3, 18, 10),
        );
        final records = [
          for (var i = 0; i < 3; i++)
            makeExerciseRecord(
              session: session,
              exerciseEntrySeed: 300 + i,
              exerciseId: 'completed_ex_$i',
              order: i + 1,
              setSeed: 400 + i,
              setCompleted: true,
            ),
          // Planned exercise with only an incomplete set.
          makeExerciseRecord(
            session: session,
            exerciseEntrySeed: 303,
            exerciseId: 'incomplete_ex',
            order: 4,
            setSeed: 403,
            setCompleted: false,
          ),
          // Planned exercise with no sets logged.
          makeExerciseRecord(
            session: session,
            exerciseEntrySeed: 304,
            exerciseId: 'unlogged_ex',
            order: 5,
            setSeed: null,
          ),
        ];
        final repository = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          workouts: _WorkoutHistoryAndAnalytics(
            sessions: [session],
            analyticsRecords: records,
          ),
          cardio: FakeCardioActivityRepository(ownerId: _ownerA),
          clock: () => fixedNow,
        );

        final daily =
            (await repository.loadDaily(wednesday) as HomeDashboardLoaded)
                .summary;
        final workoutSummary =
            (daily.workouts
                    as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                .value;
        expect(
          (workoutSummary.completedStrengthSessions
                  as HomeDashboardAvailable<int>)
              .value,
          1,
        );
        expect(
          (workoutSummary.completedStrengthExercises
                  as HomeDashboardAvailable<int>)
              .value,
          3,
        );

        final weekly =
            (await repository.loadWeekly(wednesday)
                    as HomeDashboardWeeklyLoaded)
                .summary;
        expect(weekly.completedStrengthWorkouts, 1);
        expect(weekly.completedStrengthExercises, 3);
      },
    );

    test(
      '1 completed session with 0 completed exercises yields 1 workout and 0 exercises',
      () async {
        final session = makeSession(
          3,
          localStart: DateTime(2026, 3, 18, 11),
        );
        final records = [
          makeExerciseRecord(
            session: session,
            exerciseEntrySeed: 500,
            exerciseId: 'bench_press',
            order: 1,
            setSeed: 600,
            setCompleted: false,
          ),
          WorkoutAnalyticsRecord(session: session),
        ];
        final repository = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          workouts: _WorkoutHistoryAndAnalytics(
            sessions: [session],
            analyticsRecords: records,
          ),
          cardio: FakeCardioActivityRepository(ownerId: _ownerA),
          clock: () => fixedNow,
        );

        final daily =
            (await repository.loadDaily(wednesday) as HomeDashboardLoaded)
                .summary;
        final workoutSummary =
            (daily.workouts
                    as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                .value;
        expect(
          (workoutSummary.completedStrengthSessions
                  as HomeDashboardAvailable<int>)
              .value,
          1,
        );
        expect(
          (workoutSummary.completedStrengthExercises
                  as HomeDashboardAvailable<int>)
              .value,
          0,
        );

        final weekly =
            (await repository.loadWeekly(wednesday)
                    as HomeDashboardWeeklyLoaded)
                .summary;
        final wedDay = weekly.days.singleWhere(
          (day) => day.date == DateTime.utc(2026, 3, 18),
        );
        expect(wedDay.completedStrengthWorkouts, 1);
        expect(wedDay.completedStrengthExercises, 0);
      },
    );

    test(
      'multiple completed sets and duplicate join rows for 1 exercise count once, while repeated exercise identities in 1 session count separately',
      () async {
        final session = makeSession(
          4,
          localStart: DateTime(2026, 3, 18, 12),
        );
        final firstSetRow = makeExerciseRecord(
          session: session,
          exerciseEntrySeed: 700,
          exerciseId: 'bench_press',
          order: 1,
          setSeed: 800,
          setNumber: 1,
          setCompleted: true,
        );
        final records = [
          // First exercise entry with 3 completed sets + a duplicate join row.
          firstSetRow,
          firstSetRow,
          makeExerciseRecord(
            session: session,
            exerciseEntrySeed: 700,
            exerciseId: 'bench_press',
            order: 1,
            setSeed: 801,
            setNumber: 2,
            setCompleted: true,
          ),
          makeExerciseRecord(
            session: session,
            exerciseEntrySeed: 700,
            exerciseId: 'bench_press',
            order: 1,
            setSeed: 802,
            setNumber: 3,
            setCompleted: true,
          ),
          // Second distinct workout_session_exercises entry with the same exercise identity.
          makeExerciseRecord(
            session: session,
            exerciseEntrySeed: 701,
            exerciseId: 'bench_press',
            order: 2,
            setSeed: 803,
            setNumber: 1,
            setCompleted: true,
          ),
        ];
        final repository = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          workouts: _WorkoutHistoryAndAnalytics(
            sessions: [session],
            analyticsRecords: records,
          ),
          cardio: FakeCardioActivityRepository(ownerId: _ownerA),
          clock: () => fixedNow,
        );

        final daily =
            (await repository.loadDaily(wednesday) as HomeDashboardLoaded)
                .summary;
        final workoutSummary =
            (daily.workouts
                    as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                .value;
        expect(
          (workoutSummary.completedStrengthSessions
                  as HomeDashboardAvailable<int>)
              .value,
          1,
        );
        expect(
          (workoutSummary.completedStrengthExercises
                  as HomeDashboardAvailable<int>)
              .value,
          2,
        );

        final weekly =
            (await repository.loadWeekly(wednesday)
                    as HomeDashboardWeeklyLoaded)
                .summary;
        expect(weekly.completedStrengthWorkouts, 1);
        expect(weekly.completedStrengthExercises, 2);
      },
    );

    test(
      'unfinished and abandoned sessions are excluded even when they contain completed sets',
      () async {
        final unfinished = makeSession(
          5,
          localStart: DateTime(2026, 3, 18, 8),
          status: WorkoutSessionStatus.unfinished,
        );
        final abandoned = makeSession(
          6,
          localStart: DateTime(2026, 3, 18, 9),
          status: WorkoutSessionStatus.abandoned,
        );
        final records = [
          makeExerciseRecord(
            session: unfinished,
            exerciseEntrySeed: 900,
            exerciseId: 'squat',
            order: 1,
            setSeed: 950,
            setCompleted: true,
          ),
          makeExerciseRecord(
            session: abandoned,
            exerciseEntrySeed: 901,
            exerciseId: 'deadlift',
            order: 1,
            setSeed: 951,
            setCompleted: true,
          ),
        ];
        final repository = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          workouts: _WorkoutHistoryAndAnalytics(
            sessions: [unfinished, abandoned],
            analyticsRecords: records,
          ),
          cardio: FakeCardioActivityRepository(ownerId: _ownerA),
          clock: () => fixedNow,
        );

        final daily =
            (await repository.loadDaily(wednesday) as HomeDashboardLoaded)
                .summary;
        final workoutSummary =
            (daily.workouts
                    as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                .value;
        expect(
          (workoutSummary.completedStrengthSessions
                  as HomeDashboardAvailable<int>)
              .value,
          0,
        );
        expect(
          (workoutSummary.completedStrengthExercises
                  as HomeDashboardAvailable<int>)
              .value,
          0,
        );

        final weekly =
            (await repository.loadWeekly(wednesday)
                    as HomeDashboardWeeklyLoaded)
                .summary;
        expect(weekly.completedStrengthWorkouts, 0);
        expect(weekly.completedStrengthExercises, 0);
      },
    );

    test(
      'daily and weekly summaries align across multiple days while keeping cardio independent',
      () async {
        final mondaySession = makeSession(
          10,
          localStart: DateTime(2026, 3, 16, 8),
        );
        final tuesdaySession = makeSession(
          11,
          localStart: DateTime(2026, 3, 17, 17),
        );
        final wednesdaySession = makeSession(
          12,
          localStart: DateTime(2026, 3, 18, 9),
        );
        final cardioMon = CardioActivity(
          id: uuid(1001),
          ownerUserId: _ownerA,
          activityType: CardioActivityType.running,
          activityAt: DateTime(2026, 3, 16, 18).toUtc(),
          durationSeconds: 1800,
          createdAt: DateTime(2026, 3, 16, 18).toUtc(),
          updatedAt: DateTime(2026, 3, 16, 18).toUtc(),
        );
        final cardioWed = CardioActivity(
          id: uuid(1002),
          ownerUserId: _ownerA,
          activityType: CardioActivityType.outdoorCycling,
          activityAt: DateTime(2026, 3, 18, 15).toUtc(),
          durationSeconds: 2400,
          createdAt: DateTime(2026, 3, 18, 15).toUtc(),
          updatedAt: DateTime(2026, 3, 18, 15).toUtc(),
        );

        final records = [
          // Monday: 1 session, 2 completed exercises.
          makeExerciseRecord(
            session: mondaySession,
            exerciseEntrySeed: 1100,
            exerciseId: 'squat',
            order: 1,
            setSeed: 1200,
          ),
          makeExerciseRecord(
            session: mondaySession,
            exerciseEntrySeed: 1101,
            exerciseId: 'lunge',
            order: 2,
            setSeed: 1201,
          ),
          // Tuesday: 1 session, 0 completed exercises.
          makeExerciseRecord(
            session: tuesdaySession,
            exerciseEntrySeed: 1102,
            exerciseId: 'pull_up',
            order: 1,
            setSeed: 1202,
            setCompleted: false,
          ),
          // Wednesday: 1 session, 4 completed exercises (1 incomplete excluded).
          for (var i = 0; i < 4; i++)
            makeExerciseRecord(
              session: wednesdaySession,
              exerciseEntrySeed: 1110 + i,
              exerciseId: 'wed_ex_$i',
              order: i + 1,
              setSeed: 1210 + i,
            ),
          makeExerciseRecord(
            session: wednesdaySession,
            exerciseEntrySeed: 1114,
            exerciseId: 'wed_incomplete',
            order: 5,
            setSeed: 1214,
            setCompleted: false,
          ),
        ];

        final repository = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          workouts: _WorkoutHistoryAndAnalytics(
            sessions: [mondaySession, tuesdaySession, wednesdaySession],
            analyticsRecords: records,
          ),
          cardio: FakeCardioActivityRepository(
            ownerId: _ownerA,
            initial: [cardioMon, cardioWed],
          ),
          clock: () => fixedNow,
        );

        final dailyMon =
            (await repository.loadDaily(monday) as HomeDashboardLoaded).summary;
        final dailyTue =
            (await repository.loadDaily(tuesday) as HomeDashboardLoaded)
                .summary;
        final dailyWed =
            (await repository.loadDaily(wednesday) as HomeDashboardLoaded)
                .summary;

        int dailyExercises(HomeDashboardDailySummary s) =>
            ((s.workouts as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                        .value
                        .completedStrengthExercises
                    as HomeDashboardAvailable<int>)
                .value;
        int dailyWorkouts(HomeDashboardDailySummary s) =>
            ((s.workouts as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                        .value
                        .completedStrengthSessions
                    as HomeDashboardAvailable<int>)
                .value;
        int dailyCardio(HomeDashboardDailySummary s) =>
            ((s.workouts as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                        .value
                        .cardio
                    as HomeDashboardAvailable<CardioAnalytics>)
                .value
                .activityCount;

        expect(dailyWorkouts(dailyMon), 1);
        expect(dailyExercises(dailyMon), 2);
        expect(dailyCardio(dailyMon), 1);

        expect(dailyWorkouts(dailyTue), 1);
        expect(dailyExercises(dailyTue), 0);
        expect(dailyCardio(dailyTue), 0);

        expect(dailyWorkouts(dailyWed), 1);
        expect(dailyExercises(dailyWed), 4);
        expect(dailyCardio(dailyWed), 1);

        final weekly =
            (await repository.loadWeekly(wednesday)
                    as HomeDashboardWeeklyLoaded)
                .summary;
        expect(weekly.days.length, 3);
        expect(weekly.days[0].completedStrengthWorkouts, 1);
        expect(weekly.days[0].completedStrengthExercises, 2);
        expect(weekly.days[0].cardioActivities, 1);

        expect(weekly.days[1].completedStrengthWorkouts, 1);
        expect(weekly.days[1].completedStrengthExercises, 0);
        expect(weekly.days[1].cardioActivities, 0);

        expect(weekly.days[2].completedStrengthWorkouts, 1);
        expect(weekly.days[2].completedStrengthExercises, 4);
        expect(weekly.days[2].cardioActivities, 1);

        expect(weekly.completedStrengthWorkouts, 3);
        expect(weekly.completedStrengthExercises, 6);
        expect(weekly.cardioActivities, 2);
      },
    );

    test(
      'analytics failure or ownership mismatch marks completed exercises unavailable without discarding workout session count',
      () async {
        final session = makeSession(
          20,
          localStart: DateTime(2026, 3, 18, 9),
        );
        final failedRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          workouts: _WorkoutHistoryAndAnalytics(
            sessions: [session],
            analyticsRecords: const [],
            analyticsFailure: WorkoutFailureKind.unavailable,
          ),
          cardio: FakeCardioActivityRepository(ownerId: _ownerA),
          clock: () => fixedNow,
        );

        final failedDaily =
            (await failedRepo.loadDaily(wednesday) as HomeDashboardLoaded)
                .summary;
        expect(failedDaily.workouts.isPartial, isTrue);
        final failedWorkouts =
            (failedDaily.workouts
                    as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                .value;
        expect(
          (failedWorkouts.completedStrengthSessions
                  as HomeDashboardAvailable<int>)
              .value,
          1,
        );
        expect(
          (failedWorkouts.completedStrengthExercises
                  as HomeDashboardUnavailable<int>)
              .reason,
          HomeDashboardUnavailableReason.unavailable,
        );

        final failedWeekly =
            (await failedRepo.loadWeekly(wednesday)
                    as HomeDashboardWeeklyLoaded)
                .summary;
        expect(failedWeekly.workoutsPartial, isTrue);
        expect(failedWeekly.completedStrengthWorkouts, 1);
        expect(failedWeekly.completedStrengthExercises, isNull);

        final foreignSession = makeSession(
          21,
          localStart: DateTime(2026, 3, 18, 9),
          ownerId: _ownerB,
        );
        final mismatchRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          workouts: _WorkoutHistoryAndAnalytics(
            sessions: [session],
            analyticsRecords: [
              makeExerciseRecord(
                session: foreignSession,
                exerciseEntrySeed: 1300,
                exerciseId: 'bench_press',
                order: 1,
                setSeed: 1400,
              ),
            ],
          ),
          cardio: FakeCardioActivityRepository(ownerId: _ownerA),
          clock: () => fixedNow,
        );

        final mismatchDaily =
            (await mismatchRepo.loadDaily(wednesday) as HomeDashboardLoaded)
                .summary;
        final mismatchWorkouts =
            (mismatchDaily.workouts
                    as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                .value;
        expect(
          (mismatchWorkouts.completedStrengthExercises
                  as HomeDashboardUnavailable<int>)
              .reason,
          HomeDashboardUnavailableReason.ownershipMismatch,
        );

        final mismatchWeekly =
            (await mismatchRepo.loadWeekly(wednesday)
                    as HomeDashboardWeeklyLoaded)
                .summary;
        expect(mismatchWeekly.workoutsPartial, isTrue);
        expect(mismatchWeekly.completedStrengthExercises, isNull);
      },
    );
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

class _WorkoutHistoryAndAnalytics
    implements WorkoutHistoryRepository, WorkoutAnalyticsRepository {
  _WorkoutHistoryAndAnalytics({
    required this.sessions,
    required this.analyticsRecords,
    this.analyticsFailure,
  });

  final List<WorkoutSession> sessions;
  final List<WorkoutAnalyticsRecord> analyticsRecords;
  final WorkoutFailureKind? analyticsFailure;
  int analyticsCalls = 0;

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
                  (from == null || !session.startedAt.isBefore(from.toUtc())) &&
                  (through == null ||
                      !session.startedAt.isAfter(through.toUtc())),
            )
            .toList()
          ..sort((left, right) => right.startedAt.compareTo(left.startedAt)))
        .take(limit)
        .toList(),
  );

  @override
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    analyticsCalls++;
    if (analyticsFailure != null) {
      return WorkoutFailure(analyticsFailure!);
    }
    final filtered = analyticsRecords
        .where(
          (record) =>
              (from == null ||
                  !record.session.startedAt.isBefore(from.toUtc())) &&
              (through == null ||
                  record.session.startedAt.isBefore(through.toUtc())),
        )
        .toList();
    return WorkoutSuccess(WorkoutAnalyticsData(records: filtered));
  }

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
