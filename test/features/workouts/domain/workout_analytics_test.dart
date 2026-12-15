import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/workouts/domain/workout_analytics.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';

const owner = '123e4567-e89b-42d3-a456-426614174000';
const sessionA = '123e4567-e89b-42d3-a456-426614174010';
const sessionB = '123e4567-e89b-42d3-a456-426614174011';
const rowA = '123e4567-e89b-42d3-a456-426614174020';
const rowB = '123e4567-e89b-42d3-a456-426614174021';
const setA = '123e4567-e89b-42d3-a456-426614174030';
const customId = '123e4567-e89b-42d3-a456-426614174099';
final dayOne = DateTime.utc(2026, 1, 5, 10);

WorkoutSession _session(
  String id,
  DateTime started,
  WorkoutSessionStatus status,
) => WorkoutSession(
  id: id,
  ownerId: owner,
  name: 'Workout',
  startedAt: started,
  completedAt: status == WorkoutSessionStatus.completed
      ? started.add(const Duration(minutes: 40))
      : null,
  status: status,
);

WorkoutAnalyticsRecord _record({
  required WorkoutSession session,
  required String exerciseId,
  bool custom = false,
  int order = 1,
  WorkoutSet? set,
  String? category = 'chest',
  String? exerciseOwner,
}) {
  final entryId = order == 1 ? rowA : rowB;
  return WorkoutAnalyticsRecord(
    session: session,
    exercise: WorkoutSessionExercise(
      id: entryId,
      sessionId: session.id,
      exercise: WorkoutExerciseReference(
        exerciseId: exerciseId,
        isCustom: custom,
        ownerUserId: exerciseOwner,
      ),
      order: order,
    ),
    set: set,
    categoryId: category,
  );
}

WorkoutSet _set({
  required String id,
  required String parent,
  required double kg,
  required int reps,
  bool complete = true,
}) => WorkoutSet(
  id: id,
  ownerId: owner,
  sessionExerciseId: parent,
  setNumber: 1,
  repetitions: reps,
  weightKg: kg,
  isCompleted: complete,
  createdAt: dayOne,
  updatedAt: dayOne,
);

void main() {
  const calculator = WorkoutAnalyticsCalculator();
  final current = _session(sessionA, dayOne, WorkoutSessionStatus.completed);
  final later = _session(
    sessionB,
    dayOne.add(const Duration(days: 7)),
    WorkoutSessionStatus.completed,
  );

  test(
    'exact exercise identity keeps built-in and custom UUID/owner separate',
    () {
      final builtIn = WorkoutExerciseReference(
        exerciseId: 'bench_press',
        isCustom: false,
      );
      final custom = WorkoutExerciseReference(
        exerciseId: customId,
        isCustom: true,
        ownerUserId: owner,
      );
      expect(exerciseIdentity(builtIn), isNot(exerciseIdentity(custom)));
      expect(exerciseIdentity(custom), contains('$customId:$owner'));
    },
  );

  test(
    'only completed sessions contribute, while empty exercise sessions count',
    () {
      final records = [
        _record(session: current, exerciseId: 'bench_press'),
        _record(
          session: _session(
            '123e4567-e89b-42d3-a456-426614174014',
            dayOne.subtract(const Duration(seconds: 1)),
            WorkoutSessionStatus.completed,
          ),
          exerciseId: 'bench_press',
        ),
        _record(
          session: _session(
            '123e4567-e89b-42d3-a456-426614174015',
            dayOne.add(const Duration(days: 7)),
            WorkoutSessionStatus.completed,
          ),
          exerciseId: 'bench_press',
        ),
        WorkoutAnalyticsRecord(
          session: _session(
            '123e4567-e89b-42d3-a456-426614174012',
            dayOne.add(const Duration(days: 1)),
            WorkoutSessionStatus.abandoned,
          ),
        ),
        WorkoutAnalyticsRecord(
          session: _session(
            '123e4567-e89b-42d3-a456-426614174013',
            dayOne.add(const Duration(days: 2)),
            WorkoutSessionStatus.unfinished,
          ),
        ),
      ];
      final result = calculator.calculate(
        records,
        periodStart: dayOne,
        periodEndExclusive: dayOne.add(const Duration(days: 7)),
        allHistory: false,
      );
      expect(result.completedWorkouts, 1);
      expect(result.exerciseFrequency, {'built_in:bench_press:': 1});
    },
  );

  test('future completed rows are excluded even in all-history bounds', () {
    final future = _session(
      '123e4567-e89b-42d3-a456-426614174018',
      DateTime.now().toUtc().add(const Duration(hours: 1)),
      WorkoutSessionStatus.completed,
    );
    final result = calculator.calculate(
      [_record(session: future, exerciseId: 'bench_press')],
      periodStart: DateTime.utc(1),
      periodEndExclusive: DateTime.now().toUtc().add(const Duration(days: 1)),
      allHistory: true,
    );
    expect(result.completedWorkouts, 0);
    expect(result.exerciseFrequency, isEmpty);
  });

  test('volume, set totals, frequency and Epley records use eligible completed sets', () {
    final records = [
      _record(
        session: current,
        exerciseId: 'bench_press',
        set: _set(id: setA, parent: rowA, kg: 60, reps: 8),
      ),
      // Malformed duplicate join rows must not inflate totals or chart volume.
      _record(
        session: current,
        exerciseId: 'bench_press',
        set: _set(id: setA, parent: rowA, kg: 60, reps: 8),
      ),
      _record(
        session: later,
        exerciseId: 'bench_press',
        set: _set(
          id: '123e4567-e89b-42d3-a456-426614174031',
          parent: rowA,
          kg: 0,
          reps: 20,
        ),
        category: 'chest',
      ),
      _record(
        session: later,
        exerciseId: 'bench_press',
        order: 2,
        set: _set(
          id: '123e4567-e89b-42d3-a456-426614174032',
          parent: rowB,
          kg: 65,
          reps: 5,
          complete: false,
        ),
      ),
    ];
    final result = calculator.calculate(
      records,
      periodStart: dayOne,
      periodEndExclusive: dayOne.add(const Duration(days: 14)),
      allHistory: false,
    );
    final p = result.performanceByIdentity['built_in:bench_press:']!;
    expect(result.completedWorkouts, 2);
    expect(result.completedSets, 2);
    expect(result.repetitions, 28);
    expect(result.weightedVolumeKgReps, 480);
    expect(result.volume.fold(0.0, (sum, point) => sum + point.value), 480);
    expect(p.sessions, 2);
    expect(p.loggedSets, 3);
    expect(p.repetitions, 33);
    expect(p.heaviest?.value, 60);
    expect(p.highestRepetitions?.value, 20);
    expect(p.bestEstimatedOneRepMax?.value, closeTo(76, 0.001));
    expect(p.trend, hasLength(1));
    expect(result.averageWorkoutsPerWeek, 1);
  });

  test('bodyweight sets have no estimated 1RM or weighted volume', () {
    final records = [
      _record(
        session: current,
        exerciseId: 'push_up',
        set: _set(id: setA, parent: rowA, kg: 0, reps: 15),
      ),
    ];
    final result = calculator.calculate(
      records,
      periodStart: dayOne,
      periodEndExclusive: dayOne.add(const Duration(days: 7)),
      allHistory: false,
    );
    final performance = result.performanceByIdentity.values.single;
    expect(performance.bestEstimatedOneRepMax, isNull);
    expect(performance.heaviest, isNull);
    expect(result.weightedVolumeKgReps, 0);
  });

  test('estimated 1RM rejects sets over the documented 12 rep range', () {
    final records = [
      _record(
        session: current,
        exerciseId: 'squat',
        set: _set(id: setA, parent: rowA, kg: 40, reps: 13),
      ),
    ];
    final result = calculator.calculate(
      records,
      periodStart: dayOne,
      periodEndExclusive: dayOne.add(const Duration(days: 7)),
      allHistory: false,
    );
    expect(
      result.performanceByIdentity.values.single.bestEstimatedOneRepMax,
      isNull,
    );
  });

  test('legacy elapsed timestamps do not become exercise duration', () {
    final otherDay = _session(
      '123e4567-e89b-42d3-a456-426614174016',
      dayOne.add(const Duration(days: 2)),
      WorkoutSessionStatus.completed,
    );
    final records = [
      _record(
        session: current,
        exerciseId: 'bench_press',
        set: _set(id: setA, parent: rowA, kg: 60, reps: 8),
      ),
      _record(
        session: current,
        exerciseId: 'bench_press',
        order: 2,
        set: _set(
          id: '123e4567-e89b-42d3-a456-426614174033',
          parent: rowB,
          kg: 62,
          reps: 6,
        ),
      ),
      _record(
        session: otherDay,
        exerciseId: 'bench_press',
        set: _set(
          id: '123e4567-e89b-42d3-a456-426614174034',
          parent: rowA,
          kg: 65,
          reps: 5,
        ),
      ),
    ];
    final result = calculator.calculate(
      records,
      periodStart: dayOne.subtract(const Duration(days: 1)),
      periodEndExclusive: otherDay.startedAt.add(const Duration(days: 1)),
      allHistory: false,
      isPartial: true,
    );
    final summary = result.performanceByIdentity.values.single;
    expect(result.completedWorkouts, 2);
    expect(result.activeWorkoutDays, 2);
    expect(result.duration, Duration.zero);
    expect(result.durationRecords, 0);
    expect(result.averageDuration, isNull);
    expect(result.isPartial, isTrue);
    expect(summary.trend, hasLength(2));
    expect(summary.trend.first.date, current.startedAt);
    expect(summary.trend.last.date, otherDay.startedAt);
    expect(summary.heaviest?.value, 65);
    expect(summary.bestEstimatedOneRepMax?.value, closeTo(76, .01));
  });

  test('custom category distribution and all-history period aggregate exact identities', () {
    final records = [
      _record(
        session: current,
        exerciseId: customId,
        custom: true,
        exerciseOwner: owner,
        category: 'legs',
        set: _set(id: setA, parent: rowA, kg: 20, reps: 10),
      ),
      _record(
        session: later,
        exerciseId: customId,
        custom: true,
        exerciseOwner: owner,
        category: 'legs',
      ),
      _record(
        session: later,
        exerciseId: customId,
        custom: true,
        exerciseOwner: '123e4567-e89b-42d3-a456-426614174001',
        category: 'back',
        order: 2,
      ),
    ];
    final result = calculator.calculate(
      records,
      periodStart: dayOne,
      periodEndExclusive: later.startedAt.add(const Duration(days: 1)),
      allHistory: true,
    );
    expect(result.categoryFrequency, {'legs': 2, 'back': 1});
    expect(
      result.performanceByIdentity.keys,
      contains('custom:$customId:$owner'),
    );
    expect(result.performanceByIdentity.length, 2);
    expect(result.frequency, hasLength(2));
  });

  test(
    'explicit recorded duration is summarized without timestamp inference',
    () {
      final manual = WorkoutSession(
        id: sessionA,
        ownerId: owner,
        name: 'Squat',
        startedAt: dayOne,
        completedAt: dayOne,
        recordedDurationSeconds: 118,
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      );
      final summary = calculator.calculate(
        [_record(session: manual, exerciseId: 'squat')],
        periodStart: dayOne.subtract(const Duration(days: 1)),
        periodEndExclusive: dayOne.add(const Duration(days: 1)),
        allHistory: false,
      );
      expect(summary.duration, const Duration(seconds: 118));
      expect(summary.durationRecords, 1);
    },
  );
}
