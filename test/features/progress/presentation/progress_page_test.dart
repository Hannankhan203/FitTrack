import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_details_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_section_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_repository_scope.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';

import '../../hydration/support/fake_hydration_repository.dart';

import '../../cardio/support/fake_cardio_activity_repository.dart';

import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';

const owner = '123e4567-e89b-42d3-a456-426614174000';
const session = '123e4567-e89b-42d3-a456-426614174010';
const entry = '123e4567-e89b-42d3-a456-426614174020';
const setId = '123e4567-e89b-42d3-a456-426614174030';
final started = DateTime.utc(2026, 12, 1, 10);

class _Analytics implements WorkoutAnalyticsRepository {
  _Analytics(this.records);
  List<WorkoutAnalyticsRecord> records;
  bool fail = false;
  DateTime? from, through;
  @override
  Future<WorkoutResult<List<WorkoutAnalyticsRecord>>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    this.from = from;
    this.through = through;
    return fail
        ? const WorkoutFailure(WorkoutFailureKind.unavailable)
        : WorkoutSuccess(records);
  }
}

WorkoutAnalyticsRecord _record(Exercise exercise) {
  final workout = WorkoutSession(
    id: session,
    ownerId: owner,
    name: 'Push day',
    startedAt: started,
    completedAt: started.add(const Duration(minutes: 45)),
    status: WorkoutSessionStatus.completed,
    notes: null,
  );
  final workoutExercise = WorkoutSessionExercise(
    id: entry,
    sessionId: session,
    exercise: WorkoutExerciseReference(
      exerciseId: exercise.id,
      isCustom: false,
    ),
    order: 1,
    plannedSets: 3,
    targetRepetitions: 8,
    targetWeightKg: 50,
  );
  final set = WorkoutSet(
    id: setId,
    ownerId: owner,
    sessionExerciseId: entry,
    setNumber: 1,
    repetitions: 8,
    weightKg: 50,
    isCompleted: true,
    createdAt: started,
    updatedAt: started,
  );
  return WorkoutAnalyticsRecord(
    session: workout,
    exercise: workoutExercise,
    set: set,
    categoryId: exercise.categoryId,
  );
}

void main() {
  testWidgets(
    'Progress includes persisted hydration summary and daily details',
    (tester) async {
      final hydration = FakeHydrationRepository();
      final now = DateTime.now();
      final todayKey = DateTime.utc(
        now.year,
        now.month,
        now.day,
      ).toIso8601String();
      hydration.goal = HydrationGoal(
        userId: hydrationUiOwner,
        targetMl: 500,
        createdAt: hydrationUiNow,
        updatedAt: hydrationUiNow,
      );
      hydration.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174041',
          userId: hydrationUiOwner,
          amountMl: 650,
          consumedDate: now,
          consumedAt: hydrationUiNow,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HydrationRepositoryScope(
              entries: hydration.entryRepository,
              goals: hydration.goalRepository,
              child: ProgressPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hydration progress'), findsOneWidget);
      expect(find.textContaining('Total 650 ml'), findsOneWidget);
      expect(find.textContaining('1 goal-achieved days'), findsOneWidget);
      expect(
        find.byKey(Key('progress_hydration_day_$todayKey')),
        findsOneWidget,
      );
    },
  );

  final exercises = const LocalExerciseRepository();
  final exercise = exercises.getAllBuiltInExercises().first;

  testWidgets(
    'renders real metrics, frequency, category and selected exercise performance',
    (tester) async {
      final repository = _Analytics([_record(exercise)]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProgressPage(repository: repository, exercises: exercises),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Workout progress'), findsOneWidget);
      expect(find.text('Completed workouts'), findsOneWidget);
      for (
        var i = 0;
        i < 8 &&
            find
                .byKey(const Key('analytics_exercise_selector'))
                .evaluate()
                .isEmpty;
        i++
      ) {
        await tester.drag(find.byType(ListView), const Offset(0, -500));
        await tester.pumpAndSettle();
      }
      expect(
        find.byKey(const Key('analytics_exercise_selector')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(find.text(exercise.name), findsWidgets);
      expect(find.textContaining('Estimated 1RM · Epley:'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selected date ranges and all history use consistent repository bounds',
    (tester) async {
      final repository = _Analytics([_record(exercise)]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProgressPage(repository: repository, exercises: exercises),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.from, isNotNull);
      expect(repository.through, isNotNull);
      await tester.tap(find.byKey(const Key('analytics_range_ninetyDays')));
      await tester.pumpAndSettle();
      expect(repository.through!.difference(repository.from!).inDays, 90);
      await tester.tap(find.byKey(const Key('analytics_range_allHistory')));
      await tester.pumpAndSettle();
      expect(repository.from, isNull);
      expect(repository.through, isNull);
    },
  );

  testWidgets('empty and sanitized error states allow retry', (tester) async {
    final repository = _Analytics(const [])..fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProgressPage(repository: repository, exercises: exercises),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    repository.fail = false;
    await tester.tap(find.byKey(const Key('retry_workout_analytics')));
    await tester.pumpAndSettle();
    expect(find.text('No completed workouts in this range'), findsOneWidget);
  });

  testWidgets(
    'renders in light and dark themes and stays scrollable on a narrow screen',
    (tester) async {
      final repository = _Analytics([_record(exercise)]);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final theme in [
        ThemeData.light(useMaterial3: true),
        ThemeData.dark(useMaterial3: true),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: ProgressPage(repository: repository, exercises: exercises),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('progress_analytics_list')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(ListView), const Offset(0, -300));
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'shows cardio aggregates without mixing strength metrics and preserves missing versus zero',
    (tester) async {
      final cardio =
          FakeCardioActivityRepository(clock: () => DateTime.utc(2026, 12, 8))
            ..activities.addAll([
              _cardio(
                '123e4567-e89b-42d3-a456-426614174101',
                CardioActivityType.running,
                distance: 0,
                calories: 0,
              ),
              _cardio(
                '123e4567-e89b-42d3-a456-426614174102',
                CardioActivityType.running,
              ),
              _cardio(
                '123e4567-e89b-42d3-a456-426614174103',
                CardioActivityType.swimming,
                distance: 1.25,
                calories: 80,
              ),
            ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CardioRepositoryScope(
              repository: cardio,
              child: ProgressPage(
                repository: _Analytics([_record(exercise)]),
                exercises: exercises,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('cardio_progress_heading')),
        400,
      );
      expect(find.text('Cardio progress'), findsOneWidget);
      expect(find.text('Recorded activities'), findsOneWidget);
      expect(find.text('3'), findsWidgets);
      expect(find.textContaining('1 missing'), findsWidgets);
      expect(find.textContaining('1.25 km'), findsWidgets);
      expect(find.textContaining('80 kcal'), findsWidgets);
      expect(cardio.listQueries.single.limit, 5);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(
          const Key(
            'progress_recent_cardio_123e4567-e89b-42d3-a456-426614174101',
          ),
        ),
        300,
      );
      await tester.ensureVisible(
        find.byKey(
          const Key(
            'progress_recent_cardio_123e4567-e89b-42d3-a456-426614174101',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const Key(
            'progress_recent_cardio_123e4567-e89b-42d3-a456-426614174101',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CardioActivityDetailsPage), findsOneWidget);
      expect(find.text('Activity details'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cardio_progress_heading')), findsOneWidget);
    },
  );

  testWidgets(
    'cardio retry, empty state, range bounds, history, detail and theme render',
    (tester) async {
      final cardio = FakeCardioActivityRepository()
        ..analyticsFailure = CardioFailureKind.unavailable;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            body: CardioRepositoryScope(
              repository: cardio,
              child: ProgressPage(
                repository: _Analytics(const []),
                exercises: exercises,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('temporarily unavailable'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('retry_cardio_progress')),
        400,
      );
      cardio.analyticsFailure = null;
      await tester.tap(find.byKey(const Key('retry_cardio_progress')));
      await tester.pumpAndSettle();
      expect(find.text('No cardio activities in this range.'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, 4000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('analytics_range_sevenDays')));
      await tester.pumpAndSettle();
      expect(cardio.analyticsQueries.last.$1, isNotNull);
      expect(
        cardio.analyticsQueries.last.$2!
            .difference(cardio.analyticsQueries.last.$1!)
            .inDays,
        7,
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('open_cardio_history_from_progress')),
        400,
      );
      await tester.tap(
        find.byKey(const Key('open_cardio_history_from_progress')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CardioSectionPage), findsOneWidget);
    },
  );

  testWidgets('late cardio range response cannot replace the newer selection', (
    tester,
  ) async {
    final cardio = FakeCardioActivityRepository();
    final first = Completer<CardioResult<CardioAnalytics>>();
    final second = Completer<CardioResult<CardioAnalytics>>();
    cardio.analyticsResponses.addAll([first, second]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CardioRepositoryScope(
            repository: cardio,
            child: ProgressPage(
              repository: _Analytics(const []),
              exercises: exercises,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('analytics_range_ninetyDays')));
    await tester.pump();
    second.complete(CardioSuccess(_summary(2)));
    await tester.pumpAndSettle();
    first.complete(CardioSuccess(_summary(1)));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsWidgets);
    expect(cardio.analyticsQueries, hasLength(2));
  });
}

CardioAnalytics _summary(int count) => CardioAnalytics(
  activityCount: count,
  durationSeconds: count * 60,
  distance: const CardioMetricTotal(value: 0, recordedCount: 0),
  calories: const CardioMetricTotal(value: 0, recordedCount: 0),
  byType: [
    CardioActivityTypeAnalytics(
      activityType: CardioActivityType.running,
      activityCount: count,
      durationSeconds: count * 60,
      distance: const CardioMetricTotal(value: 0, recordedCount: 0),
      calories: const CardioMetricTotal(value: 0, recordedCount: 0),
    ),
  ],
);

CardioActivity _cardio(
  String id,
  CardioActivityType type, {
  double? distance,
  int? calories,
}) => CardioActivity(
  id: id,
  ownerUserId: cardioTestOwner,
  activityType: type,
  activityAt: DateTime.utc(2026, 12, 7, 10),
  durationSeconds: 600,
  distanceKm: distance,
  caloriesBurnedKcal: calories,
  createdAt: DateTime.utc(2026, 12, 7, 11),
  updatedAt: DateTime.utc(2026, 12, 7, 11),
);
