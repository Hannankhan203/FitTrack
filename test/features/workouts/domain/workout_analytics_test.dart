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
  String? sessionExerciseId,
  bool custom = false,
  int order = 1,
  WorkoutSet? set,
  String? category = 'chest',
  String? exerciseOwner,
}) {
  final entryId = sessionExerciseId ?? (order == 1 ? rowA : rowB);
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
    'only completed sessions contribute, while exercises without completed sets are excluded',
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
          set: _set(
            id: '123e4567-e89b-42d3-a456-426614174035',
            parent: rowA,
            kg: 60,
            reps: 8,
          ),
        ),
        _record(
          session: _session(
            '123e4567-e89b-42d3-a456-426614174015',
            dayOne.add(const Duration(days: 7)),
            WorkoutSessionStatus.completed,
          ),
          exerciseId: 'bench_press',
          set: _set(
            id: '123e4567-e89b-42d3-a456-426614174036',
            parent: rowA,
            kg: 60,
            reps: 8,
          ),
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
      expect(result.completedExercises, 0);
      expect(result.exerciseFrequency, isEmpty);
      expect(result.categoryFrequency, isEmpty);
      expect(result.performanceByIdentity, isEmpty);
    },
  );

  test('future completed rows are excluded even in all-history bounds', () {
    final future = _session(
      '123e4567-e89b-42d3-a456-426614174018',
      DateTime.now().toUtc().add(const Duration(hours: 1)),
      WorkoutSessionStatus.completed,
    );
    final result = calculator.calculate(
      [
        _record(
          session: future,
          exerciseId: 'bench_press',
          set: _set(id: setA, parent: rowA, kg: 60, reps: 8),
        ),
      ],
      periodStart: DateTime.utc(1),
      periodEndExclusive: DateTime.now().toUtc().add(const Duration(days: 1)),
      allHistory: true,
    );
    expect(result.completedWorkouts, 0);
    expect(result.completedExercises, 0);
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
    expect(result.completedExercises, 2);
    expect(result.completedSets, 2);
    expect(result.repetitions, 28);
    expect(result.weightedVolumeKgReps, 480);
    expect(result.volume.fold(0.0, (sum, point) => sum + point.value), 480);
    expect(p.sessions, 2);
    expect(p.loggedSets, 2);
    expect(p.repetitions, 28);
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
        set: _set(
          id: '123e4567-e89b-42d3-a456-426614174037',
          parent: rowA,
          kg: 22,
          reps: 10,
        ),
      ),
      _record(
        session: later,
        exerciseId: customId,
        custom: true,
        exerciseOwner: '123e4567-e89b-42d3-a456-426614174001',
        category: 'back',
        order: 2,
        set: _set(
          id: '123e4567-e89b-42d3-a456-426614174038',
          parent: rowB,
          kg: 30,
          reps: 8,
        ),
      ),
    ];
    final result = calculator.calculate(
      records,
      periodStart: dayOne,
      periodEndExclusive: later.startedAt.add(const Duration(days: 1)),
      allHistory: true,
    );
    expect(result.completedWorkouts, 2);
    expect(result.completedExercises, 3);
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

  test('separates non-mass sets from volume/E1RM and uses canonical total kg for per_hand and legacy rows', () {
    final plateSet = WorkoutSet(
      id: '123e4567-e89b-42d3-a456-426614174040',
      ownerId: owner,
      sessionExerciseId: rowA,
      setNumber: 1,
      repetitions: 12,
      loadType: WorkoutLoadType.plateCount,
      loadValue: 6,
      loadUnit: WorkoutLoadUnit.plate,
      loadBasis: WorkoutLoadBasis.notApplicable,
      isCompleted: true,
      createdAt: dayOne,
      updatedAt: dayOne,
    );
    final perHandSet = WorkoutSet(
      id: '123e4567-e89b-42d3-a456-426614174041',
      ownerId: owner,
      sessionExerciseId: rowB,
      setNumber: 1,
      repetitions: 10,
      loadType: WorkoutLoadType.mass,
      loadValue: 12.5,
      loadUnit: WorkoutLoadUnit.kg,
      loadBasis: WorkoutLoadBasis.perHand,
      isCompleted: true,
      createdAt: dayOne,
      updatedAt: dayOne,
    );
    final legacySet = WorkoutSet.fromJson({
      'id': '123e4567-e89b-42d3-a456-426614174042',
      'owner_user_id': owner,
      'session_exercise_id': rowB,
      'set_number': 2,
      'repetitions': 5,
      'weight_kg': 20.0,
      'is_completed': true,
      'created_at': dayOne.toIso8601String(),
      'updated_at': dayOne.toIso8601String(),
    });

    final summary = calculator.calculate(
      [
        _record(session: current, exerciseId: 'butterfly', set: plateSet),
        _record(
          session: current,
          exerciseId: 'incline_dumbbell_chest_press',
          order: 2,
          set: perHandSet,
        ),
        _record(
          session: current,
          exerciseId: 'incline_dumbbell_chest_press',
          order: 2,
          set: legacySet,
        ),
      ],
      periodStart: dayOne.subtract(const Duration(days: 1)),
      periodEndExclusive: dayOne.add(const Duration(days: 1)),
      allHistory: false,
    );

    expect(summary.completedSets, 3);
    expect(summary.massCompletedSets, 2);
    expect(summary.nonMassCompletedSets, 1);
    // 25.0 kg (2 x 12.5 kg) * 10 reps + 20.0 kg * 5 reps = 350.0 kg*reps.
    expect(summary.weightedVolumeKgReps, 350.0);

    final butterflyPerf = summary.performanceByIdentity['built_in:butterfly:']!;
    expect(butterflyPerf.hasNonMassSets, isTrue);
    expect(butterflyPerf.heaviest, isNull);
    expect(butterflyPerf.bestEstimatedOneRepMax, isNull);
    expect(butterflyPerf.highestRepetitions?.value, 12);

    final dbPerf = summary
        .performanceByIdentity['built_in:incline_dumbbell_chest_press:']!;
    expect(dbPerf.hasPerHandMassSets, isTrue);
    expect(dbPerf.hasLegacyUnspecifiedLoad, isTrue);
    expect(dbPerf.heaviest?.value, 25.0);
    expect(
      dbPerf.bestEstimatedOneRepMax?.value,
      closeTo(25.0 * (1 + 10 / 30), 0.001),
    );
  });

  test('duration summary includes only activeTimer and userEntered while isolating estimated and legacy durations', () {
    final active = WorkoutSession(
      id: '123e4567-e89b-42d3-a456-426614174050',
      ownerId: owner,
      name: 'Active Timer',
      startedAt: dayOne,
      completedAt: dayOne.add(const Duration(minutes: 30)),
      recordedDurationSeconds: 1800,
      durationSource: WorkoutDurationSource.activeTimer,
      status: WorkoutSessionStatus.completed,
    );
    final userEntered = WorkoutSession(
      id: '123e4567-e89b-42d3-a456-426614174051',
      ownerId: owner,
      name: 'Manual User Duration',
      startedAt: dayOne.add(const Duration(hours: 2)),
      completedAt: dayOne.add(const Duration(hours: 2)),
      recordedDurationSeconds: 600,
      durationSource: WorkoutDurationSource.userEntered,
      isManualLog: true,
      status: WorkoutSessionStatus.completed,
    );
    final estimated = WorkoutSession(
      id: '123e4567-e89b-42d3-a456-426614174052',
      ownerId: owner,
      name: 'Manual Estimated',
      startedAt: dayOne.add(const Duration(hours: 3)),
      completedAt: dayOne.add(const Duration(hours: 3)),
      recordedDurationSeconds: 300,
      durationSource: WorkoutDurationSource.estimated,
      isManualLog: true,
      status: WorkoutSessionStatus.completed,
    );
    final legacy = WorkoutSession(
      id: '123e4567-e89b-42d3-a456-426614174053',
      ownerId: owner,
      name: 'Legacy Row',
      startedAt: dayOne.add(const Duration(hours: 4)),
      completedAt: dayOne.add(const Duration(hours: 5)),
      recordedDurationSeconds: 2400,
      durationSource: WorkoutDurationSource.legacyUnspecified,
      status: WorkoutSessionStatus.completed,
    );
    final unrecorded = _session(
      '123e4567-e89b-42d3-a456-426614174054',
      dayOne.add(const Duration(hours: 6)),
      WorkoutSessionStatus.completed,
    );

    final summary = calculator.calculate(
      [
        _record(session: active, exerciseId: 'squat'),
        _record(session: userEntered, exerciseId: 'squat'),
        _record(session: estimated, exerciseId: 'squat'),
        _record(session: legacy, exerciseId: 'squat'),
        _record(session: unrecorded, exerciseId: 'squat'),
      ],
      periodStart: dayOne.subtract(const Duration(days: 1)),
      periodEndExclusive: dayOne.add(const Duration(days: 1)),
      allHistory: false,
    );

    expect(summary.completedWorkouts, 5);
    expect(summary.duration, const Duration(seconds: 2400));
    expect(summary.durationRecords, 2);
    expect(summary.averageDuration, const Duration(seconds: 1200));
    expect(summary.activeTimerDuration, const Duration(seconds: 1800));
    expect(summary.activeTimerDurationRecords, 1);
    expect(summary.userEnteredDuration, const Duration(seconds: 600));
    expect(summary.userEnteredDurationRecords, 1);
    expect(summary.estimatedDuration, const Duration(seconds: 300));
    expect(summary.estimatedDurationRecords, 1);
    expect(summary.legacyUnspecifiedDuration, const Duration(seconds: 2400));
    expect(summary.legacyUnspecifiedDurationRecords, 1);
    expect(summary.unrecordedDurationRecords, 1);
  });

  test('daily and weekly buckets stay aligned to local midnight across DST boundaries', () {
    final dailyStart = DateTime(2025, 3, 1);
    final dailyEnd = DateTime(2025, 3, 31);
    final dailyRecords = <WorkoutAnalyticsRecord>[];
    for (var day = 0; day < 30; day++) {
      final sessionStart = DateTime(2025, 3, 1 + day, 9).toUtc();
      final idSuffix = day.toString().padLeft(3, '0');
      final session = _session(
        '123e4567-e89b-42d3-a456-426614173$idSuffix',
        sessionStart,
        WorkoutSessionStatus.completed,
      );
      dailyRecords.add(
        _record(
          session: session,
          exerciseId: 'bench_press',
          set: WorkoutSet(
            id: '123e4567-e89b-42d3-a456-426614174$idSuffix',
            ownerId: owner,
            sessionExerciseId: rowA,
            setNumber: 1,
            repetitions: 1,
            weightKg: 10,
            isCompleted: true,
            createdAt: sessionStart,
            updatedAt: sessionStart,
          ),
        ),
      );
    }

    final daily = calculator.calculate(
      dailyRecords,
      periodStart: dailyStart,
      periodEndExclusive: dailyEnd,
      allHistory: false,
    );
    expect(daily.volume, hasLength(30));
    expect(
      daily.volume.every(
        (point) => point.date.hour == 0 && point.date.minute == 0,
      ),
      isTrue,
    );
    expect(daily.volume.fold(0.0, (sum, point) => sum + point.value), 300);

    final start = DateTime(2025, 1, 1);
    final end = DateTime(2026, 1, 1);
    final records = <WorkoutAnalyticsRecord>[];
    for (var day = 0; day < 365; day++) {
      final sessionStart = DateTime(2025, 1, 1 + day, 9).toUtc();
      final idSuffix = day.toString().padLeft(3, '0');
      final session = _session(
        '123e4567-e89b-42d3-a456-426614175$idSuffix',
        sessionStart,
        WorkoutSessionStatus.completed,
      );
      records.add(
        _record(
          session: session,
          exerciseId: 'bench_press',
          set: WorkoutSet(
            id: '123e4567-e89b-42d3-a456-426614176$idSuffix',
            ownerId: owner,
            sessionExerciseId: rowA,
            setNumber: 1,
            repetitions: 1,
            weightKg: 10,
            isCompleted: true,
            createdAt: sessionStart,
            updatedAt: sessionStart,
          ),
        ),
      );
    }

    final weekly = calculator.calculate(
      records,
      periodStart: start,
      periodEndExclusive: end,
      allHistory: false,
    );
    expect(
      weekly.volume.every(
        (point) => point.date.hour == 0 && point.date.minute == 0,
      ),
      isTrue,
    );
    expect(weekly.volume.fold(0.0, (sum, point) => sum + point.value), 3650);
  });

  group('exercise performance completed-set filtering', () {
    test('mixed completed and incomplete sets count only completed sets and match summary totals', () {
      final incompleteHeavy = _set(
        id: '123e4567-e89b-42d3-a456-426614174060',
        parent: rowA,
        kg: 120,
        reps: 15,
        complete: false,
      );
      final completedSet = _set(
        id: setA,
        parent: rowA,
        kg: 80,
        reps: 6,
        complete: true,
      );
      final laterCompleted = _set(
        id: '123e4567-e89b-42d3-a456-426614174061',
        parent: rowB,
        kg: 85,
        reps: 4,
        complete: true,
      );

      final result = calculator.calculate(
        [
          _record(
            session: current,
            exerciseId: 'bench_press',
            set: completedSet,
          ),
          _record(
            session: current,
            exerciseId: 'bench_press',
            set: incompleteHeavy,
          ),
          _record(
            session: later,
            exerciseId: 'bench_press',
            order: 2,
            set: laterCompleted,
          ),
        ],
        periodStart: dayOne,
        periodEndExclusive: later.startedAt.add(const Duration(days: 1)),
        allHistory: false,
      );

      final perf = result.performanceByIdentity['built_in:bench_press:']!;
      expect(perf.sessions, 2);
      expect(perf.loggedSets, result.completedSets);
      expect(perf.loggedSets, 2);
      expect(perf.repetitions, result.repetitions);
      expect(perf.repetitions, 10);
      expect(perf.heaviest?.value, 85);
      expect(perf.highestRepetitions?.value, 6);
      expect(
        perf.bestEstimatedOneRepMax?.value,
        closeTo(85 * (1 + 4 / 30), 0.0001),
      );
    });

    test('duplicate joined rows for completed and incomplete sets deduplicate cleanly', () {
      final completed = _set(
        id: setA,
        parent: rowA,
        kg: 70,
        reps: 5,
        complete: true,
      );
      final incomplete = _set(
        id: '123e4567-e89b-42d3-a456-426614174062',
        parent: rowA,
        kg: 90,
        reps: 10,
        complete: false,
      );

      final result = calculator.calculate(
        [
          _record(session: current, exerciseId: 'squat', set: completed),
          _record(session: current, exerciseId: 'squat', set: completed),
          _record(session: current, exerciseId: 'squat', set: incomplete),
          _record(session: current, exerciseId: 'squat', set: incomplete),
        ],
        periodStart: dayOne,
        periodEndExclusive: dayOne.add(const Duration(days: 1)),
        allHistory: false,
      );

      final perf = result.performanceByIdentity['built_in:squat:']!;
      expect(result.completedWorkouts, 1);
      expect(result.completedSets, 1);
      expect(result.repetitions, 5);
      expect(perf.sessions, 1);
      expect(perf.loggedSets, 1);
      expect(perf.repetitions, 5);
      expect(perf.heaviest?.value, 70);
      expect(perf.highestRepetitions?.value, 5);
    });

    test('all-incomplete sets preserve completed session count while excluding unperformed exercise', () {
      final incompleteOne = _set(
        id: '123e4567-e89b-42d3-a456-426614174063',
        parent: rowA,
        kg: 100,
        reps: 8,
        complete: false,
      );
      final incompleteTwo = _set(
        id: '123e4567-e89b-42d3-a456-426614174064',
        parent: rowA,
        kg: 105,
        reps: 3,
        complete: false,
      );

      final result = calculator.calculate(
        [
          _record(session: current, exerciseId: 'deadlift', set: incompleteOne),
          _record(session: current, exerciseId: 'deadlift', set: incompleteTwo),
        ],
        periodStart: dayOne,
        periodEndExclusive: dayOne.add(const Duration(days: 1)),
        allHistory: false,
      );

      expect(result.completedWorkouts, 1);
      expect(result.completedExercises, 0);
      expect(result.completedSets, 0);
      expect(result.repetitions, 0);
      expect(result.weightedVolumeKgReps, 0);
      expect(result.volume, isEmpty);
      expect(result.weightedVolume, isEmpty);
      expect(result.exerciseFrequency, isEmpty);
      expect(result.categoryFrequency, isEmpty);
      expect(result.performanceByIdentity, isEmpty);
    });

    test('exercise with no sets at all preserves completed session count while excluding exercise', () {
      final result = calculator.calculate(
        [_record(session: current, exerciseId: 'overhead_press')],
        periodStart: dayOne,
        periodEndExclusive: dayOne.add(const Duration(days: 1)),
        allHistory: false,
      );

      expect(result.completedWorkouts, 1);
      expect(result.completedExercises, 0);
      expect(result.completedSets, 0);
      expect(result.repetitions, 0);
      expect(result.weightedVolumeKgReps, 0);
      expect(result.exerciseFrequency, isEmpty);
      expect(result.categoryFrequency, isEmpty);
      expect(result.performanceByIdentity, isEmpty);
    });
  });

  group('Epley estimated 1RM calculation', () {
    test('100 kg x 1 completed repetition equals exact 100 kg E1RM', () {
      final result = calculator.calculate(
        [
          _record(
            session: current,
            exerciseId: 'squat',
            set: _set(id: setA, parent: rowA, kg: 100, reps: 1, complete: true),
          ),
        ],
        periodStart: dayOne,
        periodEndExclusive: dayOne.add(const Duration(days: 1)),
        allHistory: false,
      );

      final perf = result.performanceByIdentity['built_in:squat:']!;
      expect(perf.heaviest?.value, 100.0);
      expect(perf.bestEstimatedOneRepMax?.value, 100.0);
      expect(perf.trend, hasLength(1));
      expect(perf.trend.single.value, 100.0);
    });

    test('2 through 12 completed repetitions preserve Epley formula', () {
      final result = calculator.calculate(
        [
          _record(
            session: current,
            exerciseId: 'squat',
            set: _set(id: setA, parent: rowA, kg: 100, reps: 5, complete: true),
          ),
          _record(
            session: later,
            exerciseId: 'squat',
            order: 2,
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174065',
              parent: rowB,
              kg: 80,
              reps: 2,
              complete: true,
            ),
          ),
        ],
        periodStart: dayOne,
        periodEndExclusive: later.startedAt.add(const Duration(days: 1)),
        allHistory: false,
      );

      final perf = result.performanceByIdentity['built_in:squat:']!;
      expect(
        perf.bestEstimatedOneRepMax?.value,
        closeTo(100 * (1 + 5 / 30), 0.0001),
      );
      expect(perf.trend, hasLength(2));
      expect(perf.trend.first.value, closeTo(100 * (1 + 5 / 30), 0.0001));
      expect(perf.trend.last.value, closeTo(80 * (1 + 2 / 30), 0.0001));
    });

    test(
      'incomplete single-repetition set is excluded from E1RM and trend',
      () {
        final result = calculator.calculate(
          [
            _record(
              session: current,
              exerciseId: 'bench_press',
              set: _set(
                id: setA,
                parent: rowA,
                kg: 140,
                reps: 1,
                complete: false,
              ),
            ),
            _record(
              session: current,
              exerciseId: 'bench_press',
              set: _set(
                id: '123e4567-e89b-42d3-a456-426614174066',
                parent: rowA,
                kg: 100,
                reps: 1,
                complete: true,
              ),
            ),
            _record(
              session: current,
              exerciseId: 'overhead_press',
              order: 2,
              set: _set(
                id: '123e4567-e89b-42d3-a456-426614174069',
                parent: rowB,
                kg: 90,
                reps: 1,
                complete: false,
              ),
            ),
          ],
          periodStart: dayOne,
          periodEndExclusive: dayOne.add(const Duration(days: 1)),
          allHistory: false,
        );

        final perf = result.performanceByIdentity['built_in:bench_press:']!;
        expect(result.completedWorkouts, 1);
        expect(result.completedExercises, 1);
        expect(result.exerciseFrequency, {'built_in:bench_press:': 1});
        expect(perf.loggedSets, 1);
        expect(perf.repetitions, 1);
        expect(perf.bestEstimatedOneRepMax?.value, 100.0);
        expect(perf.trend.single.value, 100.0);

        expect(
          result.performanceByIdentity['built_in:overhead_press:'],
          isNull,
        );
      },
    );

    test('unsupported repetition count over 12 returns null E1RM', () {
      final result = calculator.calculate(
        [
          _record(
            session: current,
            exerciseId: 'deadlift',
            set: _set(
              id: setA,
              parent: rowA,
              kg: 100,
              reps: 13,
              complete: true,
            ),
          ),
        ],
        periodStart: dayOne,
        periodEndExclusive: dayOne.add(const Duration(days: 1)),
        allHistory: false,
      );

      final perf = result.performanceByIdentity['built_in:deadlift:']!;
      expect(perf.heaviest?.value, 100.0);
      expect(perf.highestRepetitions?.value, 13);
      expect(perf.bestEstimatedOneRepMax, isNull);
      expect(perf.trend, isEmpty);
    });

    test('non-mass single-repetition sets return null E1RM', () {
      final nonMassPlate = WorkoutSet(
        id: '123e4567-e89b-42d3-a456-426614174067',
        ownerId: owner,
        sessionExerciseId: rowA,
        setNumber: 1,
        repetitions: 1,
        loadType: WorkoutLoadType.plateCount,
        loadValue: 10,
        loadUnit: WorkoutLoadUnit.plate,
        loadBasis: WorkoutLoadBasis.notApplicable,
        isCompleted: true,
        createdAt: dayOne,
        updatedAt: dayOne,
      );
      final nonMassBodyweight = WorkoutSet(
        id: '123e4567-e89b-42d3-a456-426614174068',
        ownerId: owner,
        sessionExerciseId: rowB,
        setNumber: 1,
        repetitions: 1,
        loadType: WorkoutLoadType.bodyweight,
        loadValue: 0,
        loadUnit: WorkoutLoadUnit.none,
        loadBasis: WorkoutLoadBasis.notApplicable,
        isCompleted: true,
        createdAt: dayOne,
        updatedAt: dayOne,
      );

      final result = calculator.calculate(
        [
          _record(session: current, exerciseId: 'butterfly', set: nonMassPlate),
          _record(
            session: current,
            exerciseId: 'push_up',
            order: 2,
            set: nonMassBodyweight,
          ),
        ],
        periodStart: dayOne,
        periodEndExclusive: dayOne.add(const Duration(days: 1)),
        allHistory: false,
      );

      final platePerf = result.performanceByIdentity['built_in:butterfly:']!;
      expect(platePerf.loggedSets, 1);
      expect(platePerf.heaviest, isNull);
      expect(platePerf.bestEstimatedOneRepMax, isNull);
      expect(platePerf.trend, isEmpty);

      final bwPerf = result.performanceByIdentity['built_in:push_up:']!;
      expect(bwPerf.loggedSets, 1);
      expect(bwPerf.heaviest, isNull);
      expect(bwPerf.bestEstimatedOneRepMax, isNull);
      expect(bwPerf.trend, isEmpty);
    });
  });

  group('clock injection and weekly workout frequency', () {
    test('injected now controls future cutoff and all-history elapsed span deterministically', () {
      final firstDay = DateTime.utc(2026, 2, 1, 10);
      final dayThree = DateTime.utc(2026, 2, 3, 10);
      final futureRelative = DateTime.utc(2026, 2, 10, 10);

      final records = [
        _record(
          session: _session(sessionA, firstDay, WorkoutSessionStatus.completed),
          exerciseId: 'squat',
        ),
        _record(
          session: _session(sessionB, dayThree, WorkoutSessionStatus.completed),
          exerciseId: 'bench_press',
        ),
        _record(
          session: _session(
            '123e4567-e89b-42d3-a456-426614174070',
            futureRelative,
            WorkoutSessionStatus.completed,
          ),
          exerciseId: 'deadlift',
        ),
      ];

      final atDayFour = calculator.calculate(
        records,
        periodStart: firstDay,
        periodEndExclusive: DateTime.utc(2026, 12, 31),
        allHistory: true,
        now: DateTime.utc(2026, 2, 4, 12),
      );
      expect(atDayFour.completedWorkouts, 2);
      expect(atDayFour.averageWorkoutsPerWeek, 2.0);

      final fourWeeksLater = calculator.calculate(
        records,
        periodStart: firstDay,
        periodEndExclusive: DateTime.utc(2026, 12, 31),
        allHistory: true,
        now: DateTime.utc(2026, 2, 28, 12),
      );
      // All 3 sessions are <= Feb 28; inclusive local span Feb 1..Feb 28 = 28 days = 4 weeks.
      expect(fourWeeksLater.completedWorkouts, 3);
      expect(fourWeeksLater.averageWorkoutsPerWeek, closeTo(3 / 4, 0.0001));
    });

    test('7-day and 30-day bounded windows use exact window weeks', () {
      final start = DateTime(2026, 6, 1);
      final records = [
        _record(
          session: _session(
            sessionA,
            DateTime(2026, 6, 2, 9).toUtc(),
            WorkoutSessionStatus.completed,
          ),
          exerciseId: 'bench_press',
        ),
        _record(
          session: _session(
            sessionB,
            DateTime(2026, 6, 5, 9).toUtc(),
            WorkoutSessionStatus.completed,
          ),
          exerciseId: 'squat',
        ),
      ];

      final sevenDay = calculator.calculate(
        records,
        periodStart: start,
        periodEndExclusive: DateTime(2026, 6, 8),
        allHistory: false,
        now: DateTime(2026, 6, 7, 23),
      );
      expect(sevenDay.averageWorkoutsPerWeek, closeTo(2.0, 0.0001));

      final thirtyDay = calculator.calculate(
        records,
        periodStart: DateTime(2026, 5, 9),
        periodEndExclusive: DateTime(2026, 6, 8),
        allHistory: false,
        now: DateTime(2026, 6, 7, 23),
      );
      expect(thirtyDay.averageWorkoutsPerWeek, closeTo(2 / (30 / 7), 0.0001));
    });

    test('all-history handles empty, single old workout, spread history, and old clustered workouts', () {
      final anchorNow = DateTime(2026, 6, 28, 12).toUtc();

      final empty = calculator.calculate(
        const [],
        periodStart: DateTime.utc(2026, 1, 1),
        periodEndExclusive: DateTime.utc(2026, 6, 29),
        allHistory: true,
        now: anchorNow,
      );
      expect(empty.completedWorkouts, 0);
      expect(empty.averageWorkoutsPerWeek, 0.0);

      // Single workout 27 days earlier (inclusive 28-day span = 4 weeks -> 0.25/week).
      final singleOld = calculator.calculate(
        [
          _record(
            session: _session(
              sessionA,
              DateTime(2026, 6, 1, 9).toUtc(),
              WorkoutSessionStatus.completed,
            ),
            exerciseId: 'squat',
          ),
        ],
        periodStart: DateTime.utc(2026, 1, 1),
        periodEndExclusive: DateTime.utc(2026, 6, 29),
        allHistory: true,
        now: anchorNow,
      );
      expect(singleOld.averageWorkoutsPerWeek, closeTo(0.25, 0.0001));

      // Four workouts clustered inside the first week, none in the next 3 weeks -> 4 / 4 = 1.0/week.
      final clustered = calculator.calculate(
        [
          for (var i = 0; i < 4; i++)
            _record(
              session: _session(
                '123e4567-e89b-42d3-a456-42661417408$i',
                DateTime(2026, 6, 1 + i, 9).toUtc(),
                WorkoutSessionStatus.completed,
              ),
              exerciseId: 'bench_press',
            ),
        ],
        periodStart: DateTime.utc(2026, 1, 1),
        periodEndExclusive: DateTime.utc(2026, 6, 29),
        allHistory: true,
        now: anchorNow,
      );
      expect(clustered.completedWorkouts, 4);
      expect(clustered.averageWorkoutsPerWeek, closeTo(1.0, 0.0001));

      // Two workouts spread across 14 inclusive days -> 2 / 2 = 1.0/week.
      final spread = calculator.calculate(
        [
          _record(
            session: _session(
              sessionA,
              DateTime(2026, 6, 15, 9).toUtc(),
              WorkoutSessionStatus.completed,
            ),
            exerciseId: 'squat',
          ),
          _record(
            session: _session(
              sessionB,
              DateTime(2026, 6, 28, 9).toUtc(),
              WorkoutSessionStatus.completed,
            ),
            exerciseId: 'squat',
          ),
        ],
        periodStart: DateTime.utc(2026, 1, 1),
        periodEndExclusive: DateTime.utc(2026, 6, 29),
        allHistory: true,
        now: anchorNow,
      );
      expect(spread.averageWorkoutsPerWeek, closeTo(1.0, 0.0001));
    });

    test(
      'DST local-midnight 30-day window keeps exact 30/7 week denominator',
      () {
        final result = calculator.calculate(
          [
            _record(
              session: _session(
                sessionA,
                DateTime(2025, 3, 15, 9).toUtc(),
                WorkoutSessionStatus.completed,
              ),
              exerciseId: 'squat',
            ),
          ],
          periodStart: DateTime(2025, 3, 1),
          periodEndExclusive: DateTime(2025, 3, 31),
          allHistory: false,
          now: DateTime(2025, 3, 30, 23).toUtc(),
        );
        expect(result.averageWorkoutsPerWeek, closeTo(1 / (30 / 7), 0.0001));
      },
    );
  });

  group('duration source isolation without fallback promotion', () {
    test('estimated-only, legacy-only, and none sessions keep recorded duration zero while preserving counts', () {
      final estimatedSession = WorkoutSession(
        id: '123e4567-e89b-42d3-a456-426614174090',
        ownerId: owner,
        name: 'Estimated Session',
        startedAt: dayOne,
        completedAt: dayOne,
        recordedDurationSeconds: 1500,
        durationSource: WorkoutDurationSource.estimated,
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      );
      final legacySession = WorkoutSession(
        id: '123e4567-e89b-42d3-a456-426614174091',
        ownerId: owner,
        name: 'Legacy Session',
        startedAt: dayOne.add(const Duration(hours: 2)),
        completedAt: dayOne.add(const Duration(hours: 3)),
        recordedDurationSeconds: 2100,
        durationSource: WorkoutDurationSource.legacyUnspecified,
        status: WorkoutSessionStatus.completed,
      );
      final unrecordedSession = _session(
        '123e4567-e89b-42d3-a456-426614174092',
        dayOne.add(const Duration(hours: 4)),
        WorkoutSessionStatus.completed,
      );

      final summary = calculator.calculate(
        [
          _record(session: estimatedSession, exerciseId: 'squat'),
          _record(session: legacySession, exerciseId: 'bench_press'),
          _record(session: unrecordedSession, exerciseId: 'deadlift'),
        ],
        periodStart: dayOne.subtract(const Duration(days: 1)),
        periodEndExclusive: dayOne.add(const Duration(days: 1)),
        allHistory: false,
        now: dayOne.add(const Duration(days: 1)),
      );

      expect(summary.completedWorkouts, 3);
      expect(summary.duration, Duration.zero);
      expect(summary.durationRecords, 0);
      expect(summary.averageDuration, isNull);
      expect(summary.estimatedDuration, const Duration(seconds: 1500));
      expect(summary.estimatedDurationRecords, 1);
      expect(summary.legacyUnspecifiedDuration, const Duration(seconds: 2100));
      expect(summary.legacyUnspecifiedDurationRecords, 1);
      expect(summary.unrecordedDurationRecords, 1);
    });
  });

  group('canonical completed-exercise counting', () {
    const entry1 = '123e4567-e89b-42d3-a456-426614174101';
    const entry2 = '123e4567-e89b-42d3-a456-426614174102';
    const entry3 = '123e4567-e89b-42d3-a456-426614174103';
    const entry4 = '123e4567-e89b-42d3-a456-426614174104';
    const entry5 = '123e4567-e89b-42d3-a456-426614174105';

    test(
      'five completed exercises in one completed session count as one workout and five completed exercises',
      () {
        final duplicateSet = _set(
          id: '123e4567-e89b-42d3-a456-426614174201',
          parent: entry1,
          kg: 60,
          reps: 8,
        );
        final records = [
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
            category: 'chest',
            set: duplicateSet,
          ),
          // Duplicate join row and second completed set for the same entry must
          // still count entry1 exactly once.
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
            category: 'chest',
            set: duplicateSet,
          ),
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174202',
              parent: entry1,
              kg: 60,
              reps: 6,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry2,
            exerciseId: 'squat',
            order: 2,
            category: 'legs',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174203',
              parent: entry2,
              kg: 80,
              reps: 5,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry3,
            exerciseId: 'barbell_row',
            order: 3,
            category: 'back',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174204',
              parent: entry3,
              kg: 50,
              reps: 10,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry4,
            exerciseId: 'overhead_press',
            order: 4,
            category: 'shoulders',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174205',
              parent: entry4,
              kg: 40,
              reps: 8,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry5,
            exerciseId: 'deadlift',
            order: 5,
            category: 'back',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174206',
              parent: entry5,
              kg: 100,
              reps: 5,
            ),
          ),
        ];

        final result = calculator.calculate(
          records,
          periodStart: dayOne,
          periodEndExclusive: dayOne.add(const Duration(days: 1)),
          allHistory: false,
        );

        expect(result.completedWorkouts, 1);
        expect(result.completedExercises, 5);
        expect(result.completedSets, 6);
        expect(result.repetitions, 42);
        expect(result.weightedVolumeKgReps, 2560);
        expect(result.exerciseFrequency, {
          'built_in:bench_press:': 1,
          'built_in:squat:': 1,
          'built_in:barbell_row:': 1,
          'built_in:overhead_press:': 1,
          'built_in:deadlift:': 1,
        });
        expect(result.categoryFrequency, {
          'chest': 1,
          'legs': 1,
          'back': 2,
          'shoulders': 1,
        });
        expect(result.performanceByIdentity.length, 5);
        for (final perf in result.performanceByIdentity.values) {
          expect(perf.sessions, 1);
        }
      },
    );

    test(
      'three completed exercises in a five-exercise session exclude unperformed planned exercises',
      () {
        final records = [
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174211',
              parent: entry1,
              kg: 60,
              reps: 8,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry2,
            exerciseId: 'squat',
            order: 2,
            category: 'legs',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174212',
              parent: entry2,
              kg: 80,
              reps: 5,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry2,
            exerciseId: 'squat',
            order: 2,
            category: 'legs',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174213',
              parent: entry2,
              kg: 90,
              reps: 10,
              complete: false,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry3,
            exerciseId: 'barbell_row',
            order: 3,
            category: 'back',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174214',
              parent: entry3,
              kg: 50,
              reps: 10,
            ),
          ),
          // Planned exercise 4 has no sets at all.
          _record(
            session: current,
            sessionExerciseId: entry4,
            exerciseId: 'overhead_press',
            order: 4,
            category: 'shoulders',
          ),
          // Planned exercise 5 has only an incomplete set.
          _record(
            session: current,
            sessionExerciseId: entry5,
            exerciseId: 'deadlift',
            order: 5,
            category: 'back',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174215',
              parent: entry5,
              kg: 120,
              reps: 5,
              complete: false,
            ),
          ),
        ];

        final result = calculator.calculate(
          records,
          periodStart: dayOne,
          periodEndExclusive: dayOne.add(const Duration(days: 1)),
          allHistory: false,
        );

        expect(result.completedWorkouts, 1);
        expect(result.completedExercises, 3);
        expect(result.completedSets, 3);
        expect(result.repetitions, 23);
        expect(result.weightedVolumeKgReps, 1380);
        expect(result.exerciseFrequency, {
          'built_in:bench_press:': 1,
          'built_in:squat:': 1,
          'built_in:barbell_row:': 1,
        });
        expect(result.categoryFrequency, {'chest': 1, 'legs': 1, 'back': 1});
        expect(result.performanceByIdentity.keys.toSet(), {
          'built_in:bench_press:',
          'built_in:squat:',
          'built_in:barbell_row:',
        });
      },
    );

    test(
      'completed sessions with zero completed exercises count sessions without counting exercises',
      () {
        final records = [
          WorkoutAnalyticsRecord(session: current),
          _record(
            session: later,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
          ),
          _record(
            session: later,
            sessionExerciseId: entry2,
            exerciseId: 'squat',
            order: 2,
            category: 'legs',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174221',
              parent: entry2,
              kg: 100,
              reps: 5,
              complete: false,
            ),
          ),
        ];

        final result = calculator.calculate(
          records,
          periodStart: dayOne,
          periodEndExclusive: later.startedAt.add(const Duration(days: 1)),
          allHistory: false,
        );

        expect(result.completedWorkouts, 2);
        expect(result.completedExercises, 0);
        expect(result.completedSets, 0);
        expect(result.repetitions, 0);
        expect(result.weightedVolumeKgReps, 0);
        expect(result.volume, isEmpty);
        expect(result.weightedVolume, isEmpty);
        expect(result.exerciseFrequency, isEmpty);
        expect(result.categoryFrequency, isEmpty);
        expect(result.performanceByIdentity, isEmpty);
      },
    );

    test(
      'exercise with no sets does not count or advance mostRecent session for that identity',
      () {
        final records = [
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'overhead_press',
            order: 1,
            category: 'shoulders',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174231',
              parent: entry1,
              kg: 45,
              reps: 8,
            ),
          ),
          // Same exercise planned in a later completed session with no sets.
          _record(
            session: later,
            sessionExerciseId: entry2,
            exerciseId: 'overhead_press',
            order: 1,
            category: 'shoulders',
          ),
        ];

        final result = calculator.calculate(
          records,
          periodStart: dayOne,
          periodEndExclusive: later.startedAt.add(const Duration(days: 1)),
          allHistory: false,
        );

        final perf = result.performanceByIdentity['built_in:overhead_press:']!;
        expect(result.completedWorkouts, 2);
        expect(result.completedExercises, 1);
        expect(result.exerciseFrequency, {'built_in:overhead_press:': 1});
        expect(result.categoryFrequency, {'shoulders': 1});
        expect(perf.sessions, 1);
        expect(perf.mostRecent?.id, current.id);
        expect(perf.loggedSets, 1);
        expect(perf.repetitions, 8);
      },
    );

    test(
      'exercise with only incomplete sets is excluded from completed exercises, frequency, performance, and volume',
      () {
        final records = [
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'deadlift',
            order: 1,
            category: 'back',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174241',
              parent: entry1,
              kg: 120,
              reps: 5,
              complete: false,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'deadlift',
            order: 1,
            category: 'back',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174242',
              parent: entry1,
              kg: 130,
              reps: 3,
              complete: false,
            ),
          ),
        ];

        final result = calculator.calculate(
          records,
          periodStart: dayOne,
          periodEndExclusive: dayOne.add(const Duration(days: 1)),
          allHistory: false,
        );

        expect(result.completedWorkouts, 1);
        expect(result.completedExercises, 0);
        expect(result.completedSets, 0);
        expect(result.repetitions, 0);
        expect(result.weightedVolumeKgReps, 0);
        expect(result.volume, isEmpty);
        expect(result.weightedVolume, isEmpty);
        expect(result.exerciseFrequency, isEmpty);
        expect(result.categoryFrequency, isEmpty);
        expect(result.performanceByIdentity, isEmpty);
      },
    );

    test(
      'exercise with partially completed sets counts once and excludes incomplete sets from reps, sets, and volume',
      () {
        final records = [
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174251',
              parent: entry1,
              kg: 60,
              reps: 8,
              complete: true,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174252',
              parent: entry1,
              kg: 70,
              reps: 6,
              complete: true,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174253',
              parent: entry1,
              kg: 110,
              reps: 12,
              complete: false,
            ),
          ),
        ];

        final result = calculator.calculate(
          records,
          periodStart: dayOne,
          periodEndExclusive: dayOne.add(const Duration(days: 1)),
          allHistory: false,
        );

        final perf = result.performanceByIdentity['built_in:bench_press:']!;
        expect(result.completedWorkouts, 1);
        expect(result.completedExercises, 1);
        expect(result.completedSets, 2);
        expect(result.repetitions, 14);
        // 60*8 + 70*6 = 480 + 420 = 900; incomplete 110*12 excluded.
        expect(result.weightedVolumeKgReps, 900);
        expect(result.volume.fold(0.0, (sum, point) => sum + point.value), 900);
        expect(
          result.weightedVolume.fold(0.0, (sum, point) => sum + point.value),
          900,
        );
        expect(result.exerciseFrequency, {'built_in:bench_press:': 1});
        expect(perf.sessions, 1);
        expect(perf.loggedSets, 2);
        expect(perf.repetitions, 14);
        expect(perf.heaviest?.value, 70);
        expect(perf.highestRepetitions?.value, 8);
      },
    );

    test(
      'unfinished and abandoned sessions with completed sets are completely excluded',
      () {
        final unfinished = _session(
          '123e4567-e89b-42d3-a456-426614174261',
          dayOne,
          WorkoutSessionStatus.unfinished,
        );
        final abandoned = _session(
          '123e4567-e89b-42d3-a456-426614174262',
          dayOne.add(const Duration(hours: 2)),
          WorkoutSessionStatus.abandoned,
        );
        final records = [
          _record(
            session: unfinished,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174263',
              parent: entry1,
              kg: 80,
              reps: 8,
              complete: true,
            ),
          ),
          _record(
            session: abandoned,
            sessionExerciseId: entry2,
            exerciseId: 'squat',
            order: 1,
            category: 'legs',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174264',
              parent: entry2,
              kg: 100,
              reps: 5,
              complete: true,
            ),
          ),
        ];

        final result = calculator.calculate(
          records,
          periodStart: dayOne,
          periodEndExclusive: dayOne.add(const Duration(days: 1)),
          allHistory: false,
        );

        expect(result.completedWorkouts, 0);
        expect(result.completedExercises, 0);
        expect(result.completedSets, 0);
        expect(result.repetitions, 0);
        expect(result.weightedVolumeKgReps, 0);
        expect(result.volume, isEmpty);
        expect(result.weightedVolume, isEmpty);
        expect(result.exerciseFrequency, isEmpty);
        expect(result.categoryFrequency, isEmpty);
        expect(result.performanceByIdentity, isEmpty);
      },
    );

    test(
      'repeated exercise identities in the same session count each qualifying entry once while preserving identity grouping',
      () {
        final records = [
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174271',
              parent: entry1,
              kg: 60,
              reps: 8,
              complete: true,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry1,
            exerciseId: 'bench_press',
            order: 1,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174272',
              parent: entry1,
              kg: 65,
              reps: 6,
              complete: true,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry2,
            exerciseId: 'bench_press',
            order: 2,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174273',
              parent: entry2,
              kg: 70,
              reps: 5,
              complete: true,
            ),
          ),
          _record(
            session: current,
            sessionExerciseId: entry2,
            exerciseId: 'bench_press',
            order: 2,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174274',
              parent: entry2,
              kg: 95,
              reps: 10,
              complete: false,
            ),
          ),
          // Third repeated entry in the same session has only an incomplete set
          // and must not be counted.
          _record(
            session: current,
            sessionExerciseId: entry3,
            exerciseId: 'bench_press',
            order: 3,
            category: 'chest',
            set: _set(
              id: '123e4567-e89b-42d3-a456-426614174275',
              parent: entry3,
              kg: 100,
              reps: 12,
              complete: false,
            ),
          ),
        ];

        final result = calculator.calculate(
          records,
          periodStart: dayOne,
          periodEndExclusive: dayOne.add(const Duration(days: 1)),
          allHistory: false,
        );

        final perf = result.performanceByIdentity['built_in:bench_press:']!;
        expect(result.completedWorkouts, 1);
        expect(result.completedExercises, 2);
        expect(result.completedSets, 3);
        expect(result.repetitions, 19);
        // 60*8 + 65*6 + 70*5 = 480 + 390 + 350 = 1220.
        expect(result.weightedVolumeKgReps, 1220);
        expect(result.exerciseFrequency, {'built_in:bench_press:': 1});
        expect(result.categoryFrequency, {'chest': 1});
        expect(perf.sessions, 1);
        expect(perf.loggedSets, 3);
        expect(perf.repetitions, 19);
        expect(perf.heaviest?.value, 70);
        expect(perf.highestRepetitions?.value, 8);
        expect(
          perf.bestEstimatedOneRepMax?.value,
          closeTo(70 * (1 + 5 / 30), 0.0001),
        );
        expect(perf.trend, hasLength(1));
      },
    );
  });
}
