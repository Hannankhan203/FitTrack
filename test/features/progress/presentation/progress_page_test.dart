import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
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
      expect(find.text('Weighted volume'), findsOneWidget);
      expect(find.textContaining('400 kg × reps'), findsOneWidget);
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
    await tester.tap(find.text('Retry'));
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
}
