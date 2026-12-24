import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/exercise_details_page.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workout_history_page.dart';
import 'package:fittrack/shared/widgets/metric_tile.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';
import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';
import 'package:fittrack/shared/widgets/timeline_row.dart';

const _ownerId = '123e4567-e89b-42d3-a456-426614174000';
const _sessionId = '123e4567-e89b-42d3-a456-426614174100';
const _exerciseRowId = '123e4567-e89b-42d3-a456-426614174101';
const _setId = '123e4567-e89b-42d3-a456-426614174102';
final _referenceTime = DateTime.utc(2026, 12, 18, 9);

const _historyHostKey = Key('workout_history_header_motion_host');
const _historyBackdropKey = Key('workout_history_header_motion_backdrop');
const _detailsHostKey = Key('workout_session_details_motion_host');
const _detailsBackdropKey = Key('workout_session_details_motion_backdrop');
const _exerciseHostKey = Key('exercise_details_header_motion_host');
const _exerciseBackdropKey = Key('exercise_details_header_motion_backdrop');

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

AmbientTickerController _controllerOf(WidgetTester tester, Key backdropKey) =>
    AmbientMotionScope.maybeControllerOf(
      tester.element(find.byKey(backdropKey)),
    )!;

Widget _wrapApp(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
  ExerciseRepository exercises = const LocalExerciseRepository(),
}) {
  Widget wrapped = ExerciseRepositoryScope(repository: exercises, child: child);
  if (motionConfig != null) {
    wrapped = FitTrackMotionScope(config: motionConfig, child: wrapped);
  }
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner ?? const SizedBox.shrink(),
    ),
    home: wrapped,
  );
}

class _FakeSessionRepository
    implements WorkoutSessionRepository, WorkoutHistoryRepository {
  _FakeSessionRepository({required this.session, required this.exercises});

  final WorkoutSession? session;
  final List<WorkoutSessionExercise> exercises;

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    final item = session;
    if (item == null ||
        item.status == WorkoutSessionStatus.unfinished ||
        (status != null && item.status != status)) {
      return const WorkoutSuccess([]);
    }
    return WorkoutSuccess([item].take(limit).toList());
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> exercisesForSessions(
    List<String> sessionIds,
  ) async => WorkoutSuccess(
    exercises.where((e) => sessionIds.contains(e.sessionId)).toList(),
  );

  @override
  Future<WorkoutResult<List<WorkoutPreviousPerformance>>> previousPerformance(
    String sessionId,
  ) async => WorkoutSuccess([
    for (final entry in exercises)
      WorkoutPreviousPerformance(currentExerciseId: entry.id),
  ]);

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String id) async =>
      WorkoutSuccess(session?.id == id ? session : null);

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  ) async => WorkoutSuccess(exercises);

  @override
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id) async =>
      const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession?>> activeSession() async =>
      const WorkoutSuccess(null);

  @override
  Future<WorkoutResult<WorkoutSessionExercise>> addExercise(
    String sessionId,
    WorkoutSessionExerciseDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession>> completeSession(
    String id, {
    int? recordedDurationSeconds,
    WorkoutDurationSource durationSource = WorkoutDurationSource.none,
  }) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<void>> deleteManualExercise(String sessionId) async =>
      const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession>> logManualExercise(
    WorkoutManualExerciseDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession>> logManualTemplate(
    WorkoutManualTemplateDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<void>> removeExercise(
    String sessionId,
    String sessionExerciseId,
  ) async => const WorkoutSuccess(null);

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> reorderExercises(
    String sessionId,
    List<String> sessionExerciseIds,
  ) async => const WorkoutSuccess([]);

  @override
  Future<WorkoutResult<WorkoutSession>> startSession({
    String? templateId,
    String? name,
  }) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession>> updateSession(
    String id, {
    required String name,
    required String? notes,
  }) async => const WorkoutFailure(WorkoutFailureKind.unexpected);
}

class _FakeSetRepository
    implements WorkoutSetRepository, WorkoutSetBatchRepository {
  _FakeSetRepository({this.setsByExercise = const {}});

  final Map<String, List<WorkoutSet>> setsByExercise;

  @override
  Future<WorkoutResult<List<WorkoutSet>>> setsForExercises(
    List<String> sessionExerciseIds,
  ) async => WorkoutSuccess(
    sessionExerciseIds
        .expand((id) => setsByExercise[id] ?? const <WorkoutSet>[])
        .toList(),
  );

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async => WorkoutSuccess(setsByExercise[sessionExerciseId] ?? const []);

  @override
  Future<WorkoutResult<void>> deleteSet(String id) async =>
      const WorkoutSuccess(null);

  @override
  Future<WorkoutResult<WorkoutSet>> saveSet(
    String sessionExerciseId,
    WorkoutSetDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);
}

({
  LocalExerciseRepository exercises,
  _FakeSessionRepository sessions,
  _FakeSetRepository sets,
})
_createWorkoutFixtures() {
  const exercises = LocalExerciseRepository();
  final builtIn = exercises.getAllBuiltInExercises().first;
  final completedSession = WorkoutSession(
    id: _sessionId,
    ownerId: _ownerId,
    name: 'Upper Body Strength',
    startedAt: _referenceTime,
    completedAt: _referenceTime.add(const Duration(minutes: 45)),
    recordedDurationSeconds: 2700,
    durationSource: WorkoutDurationSource.activeTimer,
    status: WorkoutSessionStatus.completed,
    notes: 'Controlled eccentrics throughout.',
  );
  final sessionExercise = WorkoutSessionExercise(
    id: _exerciseRowId,
    sessionId: _sessionId,
    exercise: WorkoutExerciseReference(exerciseId: builtIn.id, isCustom: false),
    order: 1,
    plannedSets: 3,
    targetRepetitions: 8,
    targetWeightKg: 60,
  );
  final workoutSet = WorkoutSet(
    id: _setId,
    ownerId: _ownerId,
    sessionExerciseId: _exerciseRowId,
    setNumber: 1,
    repetitions: 8,
    weightKg: 60,
    isCompleted: true,
    createdAt: _referenceTime,
    updatedAt: _referenceTime,
  );
  return (
    exercises: exercises,
    sessions: _FakeSessionRepository(
      session: completedSession,
      exercises: [sessionExercise],
    ),
    sets: _FakeSetRepository(
      setsByExercise: {
        _exerciseRowId: [workoutSet],
      },
    ),
  );
}

void main() {
  testWidgets(
    'WorkoutHistoryPage integrates Style E + Style C on top header with shared controller and keeps filter controls and session cards static',
    (tester) async {
      final fixtures = _createWorkoutFixtures();
      await tester.pumpWidget(
        _wrapApp(
          WorkoutHistoryPage(
            sessions: fixtures.sessions,
            sets: fixtures.sets,
            exercises: fixtures.exercises,
          ),
          exercises: fixtures.exercises,
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_historyHostKey), findsOneWidget);
      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_historyBackdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);
      expect(find.byType(FitTrackHeartRateRings), findsNothing);

      final controller = _controllerOf(tester, _historyBackdropKey);
      final gradient = tester.widget<FitTrackAnimatedGradient>(
        find.descendant(
          of: find.byKey(_historyBackdropKey),
          matching: find.byType(FitTrackAnimatedGradient),
        ),
      );
      final lines = tester.widget<FitTrackFlowingLines>(
        find.descendant(
          of: find.byKey(_historyBackdropKey),
          matching: find.byType(FitTrackFlowingLines),
        ),
      );
      expect(identical(gradient.progress, controller.progress), isTrue);
      expect(identical(lines.progress, controller.progress), isTrue);
      expect(controller.isAnimating, isTrue);

      for (final key in const [
        Key('history_filter_all'),
        Key('history_filter_abandoned'),
        Key('history_date_filter'),
        Key('history_$_sessionId'),
      ]) {
        expect(find.byKey(key), findsOneWidget);
        expect(
          find.ancestor(
            of: find.byKey(key),
            matching: find.byType(FitTrackAmbientBackdrop),
          ),
          findsNothing,
        );
      }
      expect(
        find.ancestor(
          of: find.byType(TimelineRow),
          matching: find.byType(FitTrackAmbientBackdrop),
        ),
        findsNothing,
      );

      // Tapping a workout row pushes WorkoutSessionDetailsPage, pausing the covered history host.
      await tester.tap(find.byKey(const Key('history_$_sessionId')));
      await _pumpSettleSafe(tester);
      expect(find.byType(WorkoutSessionDetailsPage), findsOneWidget);
      expect(controller.isAnimating, isFalse);

      await tester.pageBack();
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);
    },
  );

  testWidgets(
    'WorkoutSessionDetailsPage pairs Style E + Style C on completed workout header while keeping MetricTiles, notes, and set rows static',
    (tester) async {
      final fixtures = _createWorkoutFixtures();
      await tester.pumpWidget(
        _wrapApp(
          WorkoutSessionDetailsPage(
            sessionId: _sessionId,
            sessions: fixtures.sessions,
            sets: fixtures.sets,
            exercises: fixtures.exercises,
          ),
          exercises: fixtures.exercises,
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_detailsHostKey), findsOneWidget);
      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_detailsBackdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);

      final controller = _controllerOf(tester, _detailsBackdropKey);
      final gradient = tester.widget<FitTrackAnimatedGradient>(
        find.descendant(
          of: find.byKey(_detailsBackdropKey),
          matching: find.byType(FitTrackAnimatedGradient),
        ),
      );
      final lines = tester.widget<FitTrackFlowingLines>(
        find.descendant(
          of: find.byKey(_detailsBackdropKey),
          matching: find.byType(FitTrackFlowingLines),
        ),
      );
      expect(identical(gradient.progress, controller.progress), isTrue);
      expect(identical(lines.progress, controller.progress), isTrue);
      expect(controller.isAnimating, isTrue);

      expect(
        find.descendant(
          of: find.byKey(_detailsBackdropKey),
          matching: find.byKey(const Key('completed_workout_heading')),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.byType(MetricTile),
          matching: find.byType(FitTrackAmbientBackdrop),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.text('Controlled eccentrics throughout.'),
          matching: find.byType(FitTrackAmbientBackdrop),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'ExerciseDetailsPage integrates Style E + Style C on hero header, keeps instructions/muscles static, and stays static when missing',
    (tester) async {
      await tester.pumpWidget(
        _wrapApp(const ExerciseDetailsPage(exerciseId: 'barbell_bench_press')),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_exerciseHostKey), findsOneWidget);
      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_exerciseBackdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);
      expect(find.byType(FitTrackHeartRateRings), findsNothing);

      final controller = _controllerOf(tester, _exerciseBackdropKey);
      final gradient = tester.widget<FitTrackAnimatedGradient>(
        find.descendant(
          of: find.byKey(_exerciseBackdropKey),
          matching: find.byType(FitTrackAnimatedGradient),
        ),
      );
      final lines = tester.widget<FitTrackFlowingLines>(
        find.descendant(
          of: find.byKey(_exerciseBackdropKey),
          matching: find.byType(FitTrackFlowingLines),
        ),
      );
      expect(identical(gradient.progress, controller.progress), isTrue);
      expect(identical(lines.progress, controller.progress), isTrue);
      expect(controller.isAnimating, isTrue);

      expect(
        find.descendant(
          of: find.byKey(_exerciseBackdropKey),
          matching: find.byKey(const Key('exercise_details_name')),
        ),
        findsOneWidget,
      );
      for (final finder in [
        find.byKey(const Key('exercise_primary_muscles')),
        find.byKey(const Key('exercise_instruction_1')),
        find.text('Difficulty'),
        find.text('Exercise type'),
      ]) {
        expect(finder, findsOneWidget);
        expect(
          find.ancestor(
            of: finder,
            matching: find.byType(FitTrackAmbientBackdrop),
          ),
          findsNothing,
        );
      }

      expect(
        find.descendant(
          of: find.byKey(_exerciseBackdropKey),
          matching: find.byType(IgnorePointer),
        ),
        findsAtLeastNWidgets(1),
      );
      expect(
        find.descendant(
          of: find.byKey(_exerciseBackdropKey),
          matching: find.byType(ExcludeSemantics),
        ),
        findsAtLeastNWidgets(1),
      );

      // Missing exercise ID keeps error view static.
      await tester.pumpWidget(
        _wrapApp(const ExerciseDetailsPage(exerciseId: 'missing_exercise')),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('Exercise not found'), findsOneWidget);
      expect(find.byType(AmbientMotionHost), findsNothing);
    },
  );

  testWidgets(
    'Workout history, session details, and exercise details respect reduced motion, visible gate, lifecycle, TickerMode, disposal, and responsive themes',
    (tester) async {
      final fixtures = _createWorkoutFixtures();

      // Reduced motion across all three pages.
      for (final entry in <(Widget, Key)>[
        (
          WorkoutHistoryPage(
            sessions: fixtures.sessions,
            sets: fixtures.sets,
            exercises: fixtures.exercises,
          ),
          _historyBackdropKey,
        ),
        (
          WorkoutSessionDetailsPage(
            sessionId: _sessionId,
            sessions: fixtures.sessions,
            sets: fixtures.sets,
            exercises: fixtures.exercises,
          ),
          _detailsBackdropKey,
        ),
        (
          const ExerciseDetailsPage(exerciseId: 'barbell_curl'),
          _exerciseBackdropKey,
        ),
      ]) {
        await tester.pumpWidget(
          _wrapApp(
            entry.$1,
            exercises: fixtures.exercises,
            motionConfig: const FitTrackMotionConfig(reducedMotion: true),
          ),
        );
        await _pumpSettleSafe(tester);
        final reduced = _controllerOf(tester, entry.$2);
        expect(reduced.isAnimating, isFalse);
        expect(reduced.value, FitTrackMotion.reducedMotionStaticProgress);
      }

      // Visible gate, lifecycle, opaque route, and disposal on ExerciseDetailsPage.
      const exerciseKey = ValueKey('live_exercise_details');
      await tester.pumpWidget(
        _wrapApp(
          const ExerciseDetailsPage(
            key: exerciseKey,
            exerciseId: 'barbell_curl',
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      final exerciseController = _controllerOf(tester, _exerciseBackdropKey);
      expect(exerciseController.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          const ExerciseDetailsPage(
            key: exerciseKey,
            exerciseId: 'barbell_curl',
            visible: false,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(
        identical(
          _controllerOf(tester, _exerciseBackdropKey),
          exerciseController,
        ),
        isTrue,
      );
      expect(exerciseController.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrapApp(
          const ExerciseDetailsPage(
            key: exerciseKey,
            exerciseId: 'barbell_curl',
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(exerciseController.isAnimating, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpSettleSafe(tester);
      expect(exerciseController.isAnimating, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      expect(exerciseController.isAnimating, isTrue);

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      expect(exerciseController.isDisposed, isTrue);

      // Light/dark themes and compact/Galaxy A55/Chrome viewports across all three screens.
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const viewports = [
        (size: Size(320, 640), scale: 2.0),
        (size: Size(412, 915), scale: 1.0),
        (size: Size(720, 1600), scale: 1.0),
      ];
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final vp in viewports) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = vp.size;
          for (final screen in [
            WorkoutHistoryPage(
              key: ValueKey('hist_${mode.name}_${vp.size.width}'),
              sessions: fixtures.sessions,
              sets: fixtures.sets,
              exercises: fixtures.exercises,
            ),
            WorkoutSessionDetailsPage(
              key: ValueKey('sdet_${mode.name}_${vp.size.width}'),
              sessionId: _sessionId,
              sessions: fixtures.sessions,
              sets: fixtures.sets,
              exercises: fixtures.exercises,
            ),
            ExerciseDetailsPage(
              key: ValueKey('edet_${mode.name}_${vp.size.width}'),
              exerciseId: 'barbell_bench_press',
            ),
          ]) {
            await tester.pumpWidget(
              _wrapApp(
                screen,
                themeMode: mode,
                textScale: vp.scale,
                exercises: fixtures.exercises,
              ),
            );
            await _pumpSettleSafe(tester);
            expect(tester.takeException(), isNull);
            expect(find.byType(AmbientMotionHost), findsOneWidget);
          }
        }
      }
    },
  );
}
