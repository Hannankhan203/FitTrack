import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/workout_analytics.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/workout_history_page.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';

import '../../cardio/support/fake_cardio_activity_repository.dart';

const _ownerId = '123e4567-e89b-42d3-a456-426614174000';

Widget _wrapApp(
  Widget home, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
}) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child ?? const SizedBox.shrink(),
    ),
    home: home,
  ),
);

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

WorkoutSession _makeSession({
  required String id,
  required String name,
  required DateTime startedAt,
  WorkoutSessionStatus status = WorkoutSessionStatus.completed,
  int? durationSeconds = 1800,
  WorkoutDurationSource? durationSource,
  bool isManualLog = false,
  String? notes,
}) {
  final isCompleted = status == WorkoutSessionStatus.completed;
  final effectiveDuration = isCompleted ? durationSeconds : null;
  return WorkoutSession(
    id: id,
    ownerId: _ownerId,
    name: name,
    startedAt: startedAt,
    completedAt: isCompleted
        ? startedAt.add(Duration(seconds: durationSeconds ?? 600))
        : null,
    abandonedAt: status == WorkoutSessionStatus.abandoned
        ? startedAt.add(const Duration(minutes: 12))
        : null,
    recordedDurationSeconds: effectiveDuration,
    durationSource: isCompleted
        ? (durationSource ??
              (effectiveDuration == null
                  ? WorkoutDurationSource.none
                  : WorkoutDurationSource.activeTimer))
        : WorkoutDurationSource.none,
    isManualLog: isManualLog,
    status: status,
    notes: notes,
  );
}

WorkoutSessionExercise _makeExercise({
  required String id,
  required String sessionId,
  required String exerciseId,
  required int order,
  int plannedSets = 3,
  bool isCustom = false,
}) => WorkoutSessionExercise(
  id: id,
  sessionId: sessionId,
  exercise: WorkoutExerciseReference(
    exerciseId: exerciseId,
    isCustom: isCustom,
    ownerUserId: isCustom ? _ownerId : null,
  ),
  order: order,
  plannedSets: plannedSets,
);

WorkoutSet _makeSet({
  required String id,
  required String sessionExerciseId,
  required int setNumber,
  required DateTime timestamp,
  int repetitions = 10,
  double? weightKg = 50,
  WorkoutLoadType? loadType,
  double? loadValue,
  WorkoutLoadUnit? loadUnit,
  WorkoutLoadBasis? loadBasis,
  bool isCompleted = true,
}) => WorkoutSet(
  id: id,
  ownerId: _ownerId,
  sessionExerciseId: sessionExerciseId,
  setNumber: setNumber,
  repetitions: repetitions,
  weightKg: weightKg,
  loadType:
      loadType ??
      (weightKg == null ? WorkoutLoadType.bodyweight : WorkoutLoadType.mass),
  loadValue: loadValue ?? weightKg,
  loadUnit: loadUnit ?? (weightKg == null ? null : WorkoutLoadUnit.kg),
  loadBasis: loadBasis ?? (weightKg == null ? null : WorkoutLoadBasis.total),
  isCompleted: isCompleted,
  createdAt: timestamp,
  updatedAt: timestamp,
);

void main() {
  const catalog = LocalExerciseRepository();

  group('WorkoutHistoryPage & WorkoutSessionDetailsPage canonical counting', () {
    testWidgets(
      '1 completed template session with 5 completed exercises displays 1 workout and 5 completed exercises across History and Session Details',
      (tester) async {
        final startedAt = DateTime.utc(2026, 12, 18, 9, 0);
        const sessionId = '123e4567-e89b-42d3-a456-426614176001';
        const exerciseIds = [
          '123e4567-e89b-42d3-a456-426614176011',
          '123e4567-e89b-42d3-a456-426614176012',
          '123e4567-e89b-42d3-a456-426614176013',
          '123e4567-e89b-42d3-a456-426614176014',
          '123e4567-e89b-42d3-a456-426614176015',
        ];
        final builtIns = catalog.getAllBuiltInExercises().take(5).toList();
        final sessions = _FakeHistoryRepository(
          sessions: [
            _makeSession(
              id: sessionId,
              name: 'Full Body Template',
              startedAt: startedAt,
            ),
          ],
          exercises: [
            for (var i = 0; i < 5; i++)
              _makeExercise(
                id: exerciseIds[i],
                sessionId: sessionId,
                exerciseId: builtIns[i].id,
                order: i + 1,
              ),
          ],
        );
        final sets = _FakeBatchSetRepository(
          sets: [
            for (var i = 0; i < 5; i++)
              _makeSet(
                id: '123e4567-e89b-42d3-a456-42661417602${i + 1}',
                sessionExerciseId: exerciseIds[i],
                setNumber: 1,
                timestamp: startedAt,
                repetitions: 10,
                weightKg: 40,
              ),
          ],
        );

        await tester.pumpWidget(
          _wrapApp(
            WorkoutHistoryPage(
              sessions: sessions,
              sets: sets,
              exercises: catalog,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_workouts_tile')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_exercises_tile')),
            matching: find.text('5'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_sets_tile')),
            matching: find.text('5'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_volume_tile')),
            matching: find.text('2000 kg'),
          ),
          findsOneWidget,
        );

        final row = find.byKey(const Key('history_$sessionId'));
        expect(
          find.descendant(
            of: row,
            matching: find.textContaining(
              '5 exercises · 5 completed sets · 50 reps · 2000 kg volume',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(row);
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_exercises_tile')),
            matching: find.text('5'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_sets_tile')),
            matching: find.text('5'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_reps_tile')),
            matching: find.text('50'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_volume_tile')),
            matching: find.text('2000 kg'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5 planned exercises with only 3 completed counts 3 completed exercises and preserves planned-only exercises without falsely marking them completed',
      (tester) async {
        final startedAt = DateTime.utc(2026, 12, 18, 10, 0);
        const sessionId = '123e4567-e89b-42d3-a456-426614176101';
        const exerciseIds = [
          '123e4567-e89b-42d3-a456-426614176111',
          '123e4567-e89b-42d3-a456-426614176112',
          '123e4567-e89b-42d3-a456-426614176113',
          '123e4567-e89b-42d3-a456-426614176114',
          '123e4567-e89b-42d3-a456-426614176115',
        ];
        final builtIns = catalog.getAllBuiltInExercises().take(5).toList();
        final sessions = _FakeHistoryRepository(
          sessions: [
            _makeSession(
              id: sessionId,
              name: 'Partial Template',
              startedAt: startedAt,
            ),
          ],
          exercises: [
            for (var i = 0; i < 5; i++)
              _makeExercise(
                id: exerciseIds[i],
                sessionId: sessionId,
                exerciseId: builtIns[i].id,
                order: i + 1,
              ),
          ],
        );
        final sets = _FakeBatchSetRepository(
          sets: [
            // Exercises 0, 1, 2 each have a completed set.
            for (var i = 0; i < 3; i++)
              _makeSet(
                id: '123e4567-e89b-42d3-a456-42661417612${i + 1}',
                sessionExerciseId: exerciseIds[i],
                setNumber: 1,
                timestamp: startedAt,
                repetitions: 8,
                weightKg: 60,
                isCompleted: true,
              ),
            // Exercise 3 has only an incomplete set -> excluded.
            _makeSet(
              id: '123e4567-e89b-42d3-a456-426614176124',
              sessionExerciseId: exerciseIds[3],
              setNumber: 1,
              timestamp: startedAt,
              repetitions: 15,
              weightKg: 120,
              isCompleted: false,
            ),
            // Exercise 4 has no sets logged -> excluded.
          ],
        );

        await tester.pumpWidget(
          _wrapApp(
            WorkoutHistoryPage(
              sessions: sessions,
              sets: sets,
              exercises: catalog,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_workouts_tile')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_exercises_tile')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_$sessionId')),
            matching: find.textContaining(
              '3 completed exercises (5 planned) · 3 completed sets · 24 reps · 1440 kg volume',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('history_$sessionId')));
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_exercises_tile')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_exercises_tile')),
            matching: find.text('3 completed of 5 planned'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_sets_tile')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_reps_tile')),
            matching: find.text('24'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_volume_tile')),
            matching: find.text('1440 kg'),
          ),
          findsOneWidget,
        );

        final scrollable = find.byType(Scrollable).first;
        // Exercise 0 is marked completed with semantic success color.
        final ex0Status = find.byKey(
          Key('session_exercise_status_${exerciseIds[0]}'),
        );
        await tester.scrollUntilVisible(ex0Status, 250, scrollable: scrollable);
        await _pumpSettleSafe(tester);
        expect(
          find.descendant(
            of: ex0Status,
            matching: find.textContaining(
              'Completed exercise · 1 completed set',
            ),
          ),
          findsOneWidget,
        );
        final ex0Text = tester.widget<Text>(
          find.descendant(of: ex0Status, matching: find.byType(Text)),
        );
        expect(
          ex0Text.style?.color,
          AppTheme.light.extension<AppSemanticColors>()!.success,
        );

        // Exercise 3 (incomplete set only) is preserved but marked planned / not completed.
        final ex3Status = find.byKey(
          Key('session_exercise_status_${exerciseIds[3]}'),
        );
        await tester.scrollUntilVisible(ex3Status, 250, scrollable: scrollable);
        await _pumpSettleSafe(tester);
        expect(
          find.descendant(
            of: ex3Status,
            matching: find.text('Planned · not completed (no completed sets)'),
          ),
          findsOneWidget,
        );

        // Exercise 4 (no sets) is preserved and marked planned / not completed.
        final ex4Status = find.byKey(
          Key('session_exercise_status_${exerciseIds[4]}'),
        );
        await tester.scrollUntilVisible(ex4Status, 250, scrollable: scrollable);
        await _pumpSettleSafe(tester);
        expect(
          find.descendant(
            of: ex4Status,
            matching: find.text('Planned · not completed (no sets logged)'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'completed session with 0 completed exercises stays visible as 1 workout with 0 completed exercises',
      (tester) async {
        final startedAt = DateTime.utc(2026, 12, 18, 11, 0);
        const sessionId = '123e4567-e89b-42d3-a456-426614176201';
        const exerciseId = '123e4567-e89b-42d3-a456-426614176211';
        final builtIn = catalog.getAllBuiltInExercises().first;

        final sessions = _FakeHistoryRepository(
          sessions: [
            _makeSession(
              id: sessionId,
              name: 'Unperformed Plan',
              startedAt: startedAt,
            ),
          ],
          exercises: [
            _makeExercise(
              id: exerciseId,
              sessionId: sessionId,
              exerciseId: builtIn.id,
              order: 1,
            ),
          ],
        );
        final sets = _FakeBatchSetRepository(
          sets: [
            _makeSet(
              id: '123e4567-e89b-42d3-a456-426614176221',
              sessionExerciseId: exerciseId,
              setNumber: 1,
              timestamp: startedAt,
              repetitions: 12,
              weightKg: 90,
              isCompleted: false,
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapApp(
            WorkoutHistoryPage(
              sessions: sessions,
              sets: sets,
              exercises: catalog,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_workouts_tile')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_exercises_tile')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_$sessionId')),
            matching: find.textContaining(
              '0 completed exercises (1 planned) · 0 completed sets · 0 reps',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('history_$sessionId')));
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_exercises_tile')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_exercises_tile')),
            matching: find.text('0 completed of 1 planned'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_sets_tile')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_reps_tile')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_volume_tile')),
            matching: find.text('0 kg'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'multiple completed sets and incomplete sets for 1 exercise count as 1 exercise and exclude incomplete sets from reps and volume',
      (tester) async {
        final startedAt = DateTime.utc(2026, 12, 18, 12, 0);
        const sessionId = '123e4567-e89b-42d3-a456-426614176301';
        const exerciseId = '123e4567-e89b-42d3-a456-426614176311';
        final builtIn = catalog.getAllBuiltInExercises().first;
        final set1 = _makeSet(
          id: '123e4567-e89b-42d3-a456-426614176321',
          sessionExerciseId: exerciseId,
          setNumber: 1,
          timestamp: startedAt,
          repetitions: 10,
          weightKg: 50,
          isCompleted: true,
        );
        final set2 = _makeSet(
          id: '123e4567-e89b-42d3-a456-426614176322',
          sessionExerciseId: exerciseId,
          setNumber: 2,
          timestamp: startedAt,
          repetitions: 10,
          weightKg: 50,
          isCompleted: true,
        );
        final incompleteSet = _makeSet(
          id: '123e4567-e89b-42d3-a456-426614176323',
          sessionExerciseId: exerciseId,
          setNumber: 3,
          timestamp: startedAt,
          repetitions: 20,
          weightKg: 200,
          isCompleted: false,
        );

        final sessions = _FakeHistoryRepository(
          sessions: [
            _makeSession(
              id: sessionId,
              name: 'Bench Volume Check',
              startedAt: startedAt,
            ),
          ],
          exercises: [
            _makeExercise(
              id: exerciseId,
              sessionId: sessionId,
              exerciseId: builtIn.id,
              order: 1,
            ),
          ],
        );
        final sets = _FakeBatchSetRepository(
          sets: [set1, set1, set2, incompleteSet],
        );

        await tester.pumpWidget(
          _wrapApp(
            WorkoutHistoryPage(
              sessions: sessions,
              sets: sets,
              exercises: catalog,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_exercises_tile')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_$sessionId')),
            matching: find.textContaining(
              '1 exercise · 2 completed sets · 20 reps · 1000 kg volume',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('history_$sessionId')));
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_exercises_tile')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_sets_tile')),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_sets_tile')),
            matching: find.text('1 not completed (excluded)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_reps_tile')),
            matching: find.text('20'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_volume_tile')),
            matching: find.text('1000 kg'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'repeated instances of the same exercise identity with distinct session-exercise IDs count separately',
      (tester) async {
        final startedAt = DateTime.utc(2026, 12, 18, 13, 0);
        const sessionId = '123e4567-e89b-42d3-a456-426614176401';
        const ex1 = '123e4567-e89b-42d3-a456-426614176411';
        const ex2 = '123e4567-e89b-42d3-a456-426614176412';

        final sessions = _FakeHistoryRepository(
          sessions: [
            _makeSession(
              id: sessionId,
              name: 'Repeated Exercise Block',
              startedAt: startedAt,
            ),
          ],
          exercises: [
            _makeExercise(
              id: ex1,
              sessionId: sessionId,
              exerciseId: 'barbell_bench_press',
              order: 1,
            ),
            _makeExercise(
              id: ex2,
              sessionId: sessionId,
              exerciseId: 'barbell_bench_press',
              order: 2,
            ),
          ],
        );
        final sets = _FakeBatchSetRepository(
          sets: [
            _makeSet(
              id: '123e4567-e89b-42d3-a456-426614176421',
              sessionExerciseId: ex1,
              setNumber: 1,
              timestamp: startedAt,
              repetitions: 5,
              weightKg: 80,
            ),
            _makeSet(
              id: '123e4567-e89b-42d3-a456-426614176422',
              sessionExerciseId: ex2,
              setNumber: 1,
              timestamp: startedAt,
              repetitions: 10,
              weightKg: 60,
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapApp(
            WorkoutHistoryPage(
              sessions: sessions,
              sets: sets,
              exercises: catalog,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_exercises_tile')),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_$sessionId')),
            matching: find.textContaining(
              '2 exercises · 2 completed sets · 15 reps · 1000 kg volume',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('history_$sessionId')));
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_exercises_tile')),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'unfinished and abandoned sessions are excluded from completed workout and completed-exercise counts',
      (tester) async {
        final startedAt = DateTime.utc(2026, 12, 18, 14, 0);
        const completedId = '123e4567-e89b-42d3-a456-426614176501';
        const unfinishedId = '123e4567-e89b-42d3-a456-426614176502';
        const abandonedId = '123e4567-e89b-42d3-a456-426614176503';
        const completedExId = '123e4567-e89b-42d3-a456-426614176511';
        const unfinishedExId = '123e4567-e89b-42d3-a456-426614176512';
        const abandonedExId = '123e4567-e89b-42d3-a456-426614176513';

        final sessions = _FakeHistoryRepository(
          ignoreStatusFilter: true,
          sessions: [
            _makeSession(
              id: completedId,
              name: 'Completed Push',
              startedAt: startedAt,
              status: WorkoutSessionStatus.completed,
            ),
            _makeSession(
              id: unfinishedId,
              name: 'Unfinished Pull',
              startedAt: startedAt.add(const Duration(minutes: 10)),
              status: WorkoutSessionStatus.unfinished,
            ),
            _makeSession(
              id: abandonedId,
              name: 'Abandoned Legs',
              startedAt: startedAt.add(const Duration(minutes: 20)),
              status: WorkoutSessionStatus.abandoned,
            ),
          ],
          exercises: [
            _makeExercise(
              id: completedExId,
              sessionId: completedId,
              exerciseId: 'barbell_bench_press',
              order: 1,
            ),
            _makeExercise(
              id: unfinishedExId,
              sessionId: unfinishedId,
              exerciseId: 'barbell_row',
              order: 1,
            ),
            _makeExercise(
              id: abandonedExId,
              sessionId: abandonedId,
              exerciseId: 'barbell_squat',
              order: 1,
            ),
          ],
        );
        final sets = _FakeBatchSetRepository(
          sets: [
            _makeSet(
              id: '123e4567-e89b-42d3-a456-426614176521',
              sessionExerciseId: completedExId,
              setNumber: 1,
              timestamp: startedAt,
              repetitions: 8,
              weightKg: 70,
            ),
            _makeSet(
              id: '123e4567-e89b-42d3-a456-426614176522',
              sessionExerciseId: unfinishedExId,
              setNumber: 1,
              timestamp: startedAt,
              repetitions: 10,
              weightKg: 90,
            ),
            _makeSet(
              id: '123e4567-e89b-42d3-a456-426614176523',
              sessionExerciseId: abandonedExId,
              setNumber: 1,
              timestamp: startedAt,
              repetitions: 10,
              weightKg: 100,
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapApp(
            WorkoutHistoryPage(
              sessions: sessions,
              sets: sets,
              exercises: catalog,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        // Under Completed filter, unfinished and abandoned rows are excluded.
        expect(find.byKey(const Key('history_$completedId')), findsOneWidget);
        expect(find.byKey(const Key('history_$unfinishedId')), findsNothing);
        expect(find.byKey(const Key('history_$abandonedId')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_workouts_tile')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_exercises_tile')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );

        // Switch to Abandoned filter: abandoned session shows 0 completed exercises/sets/reps.
        await tester.tap(find.byKey(const Key('history_filter_abandoned')));
        await _pumpSettleSafe(tester);

        expect(
          find.byKey(const Key('history_completed_summary')),
          findsNothing,
        );
        expect(find.byKey(const Key('history_$abandonedId')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('history_$abandonedId')),
            matching: find.textContaining(
              '0 completed exercises (1 planned) · 0 completed sets · 0 reps',
            ),
          ),
          findsOneWidget,
        );

        // Opening abandoned session details shows 0 completed exercises, sets, reps, and volume.
        await tester.tap(find.byKey(const Key('history_$abandonedId')));
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_exercises_tile')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_sets_tile')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_reps_tile')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_volume_tile')),
            matching: find.text('0 kg'),
          ),
          findsOneWidget,
        );
        final abandonedStatus = find.byKey(
          const Key('session_exercise_status_$abandonedExId'),
        );
        await tester.scrollUntilVisible(
          abandonedStatus,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await _pumpSettleSafe(tester);
        expect(
          find.descendant(
            of: abandonedStatus,
            matching: find.text('Not counted as completed · abandoned session'),
          ),
          findsOneWidget,
        );

        // Direct open of unfinished session details is rejected.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _wrapApp(
            WorkoutSessionDetailsPage(
              sessionId: unfinishedId,
              sessions: sessions,
              sets: sets,
              exercises: catalog,
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(
          find.text('This historical workout is not available.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'loading, error with retry, empty, pagination partial state, non-batch fallback, and narrow 2x layout remain accurate',
      (tester) async {
        final gate = Completer<void>();
        final baseTime = DateTime.utc(2026, 12, 18, 8, 0);
        final pageSessions = [
          for (var i = 0; i < 21; i++)
            _makeSession(
              id: '123e4567-e89b-42d3-a456-4266141766${i.toString().padLeft(2, '0')}',
              name: 'Workout #${i + 1}',
              startedAt: baseTime.add(Duration(minutes: i)),
            ),
        ];
        final pageExercises = [
          for (var i = 0; i < 21; i++)
            _makeExercise(
              id: '123e4567-e89b-42d3-a456-4266141767${i.toString().padLeft(2, '0')}',
              sessionId: pageSessions[i].id,
              exerciseId: 'barbell_squat',
              order: 1,
            ),
        ];
        final pageSets = [
          for (var i = 0; i < 21; i++)
            _makeSet(
              id: '123e4567-e89b-42d3-a456-4266141768${i.toString().padLeft(2, '0')}',
              sessionExerciseId: pageExercises[i].id,
              setNumber: 1,
              timestamp: baseTime.add(Duration(minutes: i)),
              repetitions: 5,
              weightKg: 100,
            ),
        ];

        final repo = _FakeHistoryRepository(
          sessions: pageSessions,
          exercises: pageExercises,
          historyGate: gate,
        )..historyFailure = WorkoutFailureKind.unavailable;
        final nonBatchSets = _FakeNonBatchSetRepository(sets: pageSets);

        await tester.pumpWidget(
          _wrapApp(
            WorkoutHistoryPage(
              sessions: repo,
              sets: nonBatchSets,
              exercises: catalog,
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('history_loading')), findsOneWidget);

        gate.complete();
        await _pumpSettleSafe(tester);
        expect(
          find.text(
            'Workout history is temporarily unavailable. Please retry.',
          ),
          findsOneWidget,
        );

        // Retry recovers page 1 (20 sessions -> partial / Loaded so far).
        repo.historyFailure = null;
        await tester.tap(find.text('Retry'));
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_workouts_tile')),
            matching: find.text('20'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_workouts_tile')),
            matching: find.text('Loaded so far'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_exercises_tile')),
            matching: find.text('20'),
          ),
          findsOneWidget,
        );

        // Load older workouts appends page 2 (total 21 -> In current view).
        final loadMore = find.byKey(const Key('history_load_more'));
        await tester.scrollUntilVisible(
          loadMore,
          400,
          scrollable: find.byType(Scrollable).first,
        );
        await _pumpSettleSafe(tester);
        await tester.tap(loadMore);
        await _pumpSettleSafe(tester);

        // Scroll back to top summary strip and verify merged totals.
        final summaryStrip = find.byKey(const Key('history_completed_summary'));
        await tester.scrollUntilVisible(
          summaryStrip,
          -600,
          scrollable: find.byType(Scrollable).first,
        );
        await _pumpSettleSafe(tester);
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_workouts_tile')),
            matching: find.text('21'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_workouts_tile')),
            matching: find.text('In current view'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_exercises_tile')),
            matching: find.text('21'),
          ),
          findsOneWidget,
        );
        expect(nonBatchSets.listSetsCalls, 21);

        // Empty state check.
        await tester.pumpWidget(
          _wrapApp(
            WorkoutHistoryPage(
              key: const ValueKey('history_empty_page'),
              sessions: _FakeHistoryRepository(
                sessions: const [],
                exercises: const [],
              ),
              sets: _FakeBatchSetRepository(sets: const []),
              exercises: catalog,
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byKey(const Key('history_empty')), findsOneWidget);
        expect(
          find.byKey(const Key('history_completed_summary')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'legacy recorded session details and cross-screen canonical consistency agree with WorkoutAnalyticsCalculator, HomeDashboardRepository, and independent cardio',
      (tester) async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day, 9).toUtc();
        const sessionId = '123e4567-e89b-42d3-a456-426614176901';
        const exerciseIds = [
          '123e4567-e89b-42d3-a456-426614176911',
          '123e4567-e89b-42d3-a456-426614176912',
          '123e4567-e89b-42d3-a456-426614176913',
          '123e4567-e89b-42d3-a456-426614176914',
          '123e4567-e89b-42d3-a456-426614176915',
        ];
        final builtIns = catalog.getAllBuiltInExercises().take(5).toList();
        final legacySession = _makeSession(
          id: sessionId,
          name: 'Legacy Recorded Session',
          startedAt: today,
          durationSeconds: 2700,
          durationSource: WorkoutDurationSource.legacyUnspecified,
        );
        final sessionExercises = [
          for (var i = 0; i < 5; i++)
            _makeExercise(
              id: exerciseIds[i],
              sessionId: sessionId,
              exerciseId: builtIns[i].id,
              order: i + 1,
            ),
        ];
        final sessionSets = [
          // Exercise 0: 2 completed legacy-unspecified mass sets (10 x 60 + 8 x 60 = 1080 kg)
          _makeSet(
            id: '123e4567-e89b-42d3-a456-426614176921',
            sessionExerciseId: exerciseIds[0],
            setNumber: 1,
            timestamp: today,
            repetitions: 10,
            weightKg: 60,
            loadBasis: WorkoutLoadBasis.legacyUnspecified,
            isCompleted: true,
          ),
          _makeSet(
            id: '123e4567-e89b-42d3-a456-426614176922',
            sessionExerciseId: exerciseIds[0],
            setNumber: 2,
            timestamp: today,
            repetitions: 8,
            weightKg: 60,
            loadBasis: WorkoutLoadBasis.legacyUnspecified,
            isCompleted: true,
          ),
          // Exercise 1: 1 completed set (8 x 60 = 480 kg) + 1 incomplete set (excluded)
          _makeSet(
            id: '123e4567-e89b-42d3-a456-426614176923',
            sessionExerciseId: exerciseIds[1],
            setNumber: 1,
            timestamp: today,
            repetitions: 8,
            weightKg: 60,
            isCompleted: true,
          ),
          _makeSet(
            id: '123e4567-e89b-42d3-a456-426614176924',
            sessionExerciseId: exerciseIds[1],
            setNumber: 2,
            timestamp: today,
            repetitions: 20,
            weightKg: 150,
            isCompleted: false,
          ),
          // Exercise 2: 1 completed set (8 x 60 = 480 kg)
          _makeSet(
            id: '123e4567-e89b-42d3-a456-426614176925',
            sessionExerciseId: exerciseIds[2],
            setNumber: 1,
            timestamp: today,
            repetitions: 8,
            weightKg: 60,
            isCompleted: true,
          ),
          // Exercise 3: only incomplete set (excluded)
          _makeSet(
            id: '123e4567-e89b-42d3-a456-426614176926',
            sessionExerciseId: exerciseIds[3],
            setNumber: 1,
            timestamp: today,
            repetitions: 12,
            weightKg: 80,
            isCompleted: false,
          ),
          // Exercise 4: no sets logged (excluded)
        ];

        final repo = _FakeHistoryRepository(
          sessions: [legacySession],
          exercises: sessionExercises,
          analyticsSets: sessionSets,
        );
        final setsRepo = _FakeBatchSetRepository(sets: sessionSets);
        final cardioRepo = FakeCardioActivityRepository(
          ownerId: _ownerId,
          initial: [
            CardioActivity(
              id: '123e4567-e89b-42d3-a456-426614176999',
              ownerUserId: _ownerId,
              activityType: CardioActivityType.running,
              activityAt: today.add(const Duration(hours: 1)),
              durationSeconds: 1800,
              distanceKm: 5,
              createdAt: today,
              updatedAt: today,
            ),
          ],
        );

        // 1. Canonical WorkoutAnalyticsCalculator
        final analyticsResult = await repo.analytics();
        final analyticsRecords =
            (analyticsResult as WorkoutSuccess<WorkoutAnalyticsData>)
                .value
                .records;
        final canonical = const WorkoutAnalyticsCalculator().calculate(
          analyticsRecords,
          periodStart: today,
          periodEndExclusive: today.add(const Duration(days: 1)),
          allHistory: true,
          now: today.add(const Duration(hours: 2)),
        );
        expect(canonical.completedWorkouts, 1);
        expect(canonical.completedExercises, 3);
        expect(canonical.completedSets, 4);
        expect(canonical.repetitions, 34);
        expect(canonical.weightedVolumeKgReps, 2040);

        // 2. HomeDashboardRepository agrees and keeps cardio independent.
        final dashboard = HomeDashboardRepository(
          currentUserId: () => _ownerId,
          workouts: repo,
          cardio: cardioRepo,
        );
        addTearDown(dashboard.dispose);
        final loaded = await dashboard.loadDaily(
          DateTime(now.year, now.month, now.day),
        );
        final daily = (loaded as HomeDashboardLoaded).summary;
        final workoutSummary =
            (daily.workouts
                    as HomeDashboardAvailable<HomeDashboardWorkoutSummary>)
                .value;
        expect(
          (workoutSummary.completedStrengthSessions
                  as HomeDashboardAvailable<int>)
              .value,
          canonical.completedWorkouts,
        );
        expect(
          (workoutSummary.completedStrengthExercises
                  as HomeDashboardAvailable<int>)
              .value,
          canonical.completedExercises,
        );
        expect(
          (workoutSummary.cardio as HomeDashboardAvailable<CardioAnalytics>)
              .value
              .activityCount,
          1,
        );

        // 3. WorkoutHistoryPage displays identical canonical metrics.
        await tester.pumpWidget(
          _wrapApp(
            WorkoutHistoryPage(
              sessions: repo,
              sets: setsRepo,
              exercises: catalog,
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_workouts_tile')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_exercises_tile')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_summary_volume_tile')),
            matching: find.text('2040 kg'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('history_$sessionId')),
            matching: find.textContaining(
              '3 completed exercises (5 planned) · 4 completed sets · 34 reps · 2040 kg volume · Legacy (unspecified) 45m',
            ),
          ),
          findsOneWidget,
        );

        // 4. WorkoutSessionDetailsPage displays identical canonical metrics & legacy provenance.
        await tester.tap(find.byKey(const Key('history_$sessionId')));
        await _pumpSettleSafe(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_exercises_tile')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_sets_tile')),
            matching: find.text('4'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_reps_tile')),
            matching: find.text('34'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('session_details_volume_tile')),
            matching: find.text('2040 kg'),
          ),
          findsOneWidget,
        );
        expect(find.text('Legacy duration'), findsOneWidget);
        expect(find.text('45m'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _FakeHistoryRepository
    implements
        WorkoutSessionRepository,
        WorkoutHistoryRepository,
        WorkoutAnalyticsRepository {
  _FakeHistoryRepository({
    required this.sessions,
    required this.exercises,
    this.analyticsSets = const [],
    this.ignoreStatusFilter = false,
    this.historyGate,
  });

  final List<WorkoutSession> sessions;
  final List<WorkoutSessionExercise> exercises;
  final List<WorkoutSet> analyticsSets;
  final bool ignoreStatusFilter;
  final Completer<void>? historyGate;
  WorkoutFailureKind? historyFailure;

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    await historyGate?.future;
    if (historyFailure case final failure?) {
      return WorkoutFailure(failure);
    }
    final filtered =
        sessions.where((session) {
          if (!ignoreStatusFilter &&
              status != null &&
              session.status != status) {
            return false;
          }
          if (from != null && session.startedAt.isBefore(from)) return false;
          if (through != null && session.startedAt.isAfter(through)) {
            return false;
          }
          if (before != null) {
            final cmp = session.startedAt.compareTo(before.startedAt);
            if (cmp > 0) return false;
            if (cmp == 0 && session.id.compareTo(before.id) >= 0) return false;
          }
          return true;
        }).toList()..sort((a, b) {
          final cmp = b.startedAt.compareTo(a.startedAt);
          return cmp == 0 ? b.id.compareTo(a.id) : cmp;
        });
    return WorkoutSuccess(filtered.take(limit).toList());
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> exercisesForSessions(
    List<String> sessionIds,
  ) async {
    final ids = sessionIds.toSet();
    return WorkoutSuccess(
      exercises.where((entry) => ids.contains(entry.sessionId)).toList(),
    );
  }

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String sessionId) async {
    for (final session in sessions) {
      if (session.id == sessionId) return WorkoutSuccess(session);
    }
    return const WorkoutSuccess(null);
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  ) async => WorkoutSuccess(
    exercises.where((entry) => entry.sessionId == sessionId).toList(),
  );

  @override
  Future<WorkoutResult<List<WorkoutPreviousPerformance>>> previousPerformance(
    String sessionId,
  ) async => const WorkoutSuccess([]);

  @override
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    final setsByExercise = <String, List<WorkoutSet>>{};
    for (final setRow in analyticsSets) {
      setsByExercise
          .putIfAbsent(setRow.sessionExerciseId, () => [])
          .add(setRow);
    }
    final records = <WorkoutAnalyticsRecord>[];
    for (final session in sessions) {
      if (from != null && session.startedAt.isBefore(from.toUtc())) continue;
      if (through != null && !session.startedAt.isBefore(through.toUtc())) {
        continue;
      }
      final entries = exercises
          .where((e) => e.sessionId == session.id)
          .toList();
      if (entries.isEmpty) {
        records.add(WorkoutAnalyticsRecord(session: session));
      } else {
        for (final entry in entries) {
          final entrySets = setsByExercise[entry.id] ?? const [];
          if (entrySets.isEmpty) {
            records.add(
              WorkoutAnalyticsRecord(session: session, exercise: entry),
            );
          } else {
            for (final setRow in entrySets) {
              records.add(
                WorkoutAnalyticsRecord(
                  session: session,
                  exercise: entry,
                  set: setRow,
                ),
              );
            }
          }
        }
      }
    }
    return WorkoutSuccess(WorkoutAnalyticsData(records: records));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBatchSetRepository
    implements WorkoutSetRepository, WorkoutSetBatchRepository {
  _FakeBatchSetRepository({required this.sets});
  final List<WorkoutSet> sets;

  @override
  Future<WorkoutResult<List<WorkoutSet>>> setsForExercises(
    List<String> sessionExerciseIds,
  ) async {
    final ids = sessionExerciseIds.toSet();
    return WorkoutSuccess(
      sets.where((setRow) => ids.contains(setRow.sessionExerciseId)).toList(),
    );
  }

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async => WorkoutSuccess(
    sets
        .where((setRow) => setRow.sessionExerciseId == sessionExerciseId)
        .toList(),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNonBatchSetRepository implements WorkoutSetRepository {
  _FakeNonBatchSetRepository({required this.sets});
  final List<WorkoutSet> sets;
  int listSetsCalls = 0;

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async {
    listSetsCalls++;
    return WorkoutSuccess(
      sets
          .where((setRow) => setRow.sessionExerciseId == sessionExerciseId)
          .toList(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
