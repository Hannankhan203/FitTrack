import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/active_workout_page.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';

const _ownerId = '123e4567-e89b-42d3-a456-426614174000';
const _sessionId = '123e4567-e89b-42d3-a456-426614174100';
const _exerciseRowId = '123e4567-e89b-42d3-a456-426614174101';
const _setId = '123e4567-e89b-42d3-a456-426614174102';
final _referenceTime = DateTime.utc(2026, 12, 22, 10);

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

AmbientTickerController _controllerOfBackdrop(
  WidgetTester tester,
  Key backdropKey,
) {
  return AmbientMotionScope.maybeControllerOf(
    tester.element(find.byKey(backdropKey)),
  )!;
}

WorkoutSession _buildSession({
  WorkoutSessionStatus status = WorkoutSessionStatus.unfinished,
  DateTime? startedAt,
  DateTime? completedAt,
  int? recordedDurationSeconds,
  WorkoutDurationSource durationSource = WorkoutDurationSource.none,
}) => WorkoutSession(
  id: _sessionId,
  ownerId: _ownerId,
  name: 'Upper Body Session',
  startedAt: startedAt ?? _referenceTime,
  completedAt: completedAt,
  recordedDurationSeconds: recordedDurationSeconds,
  durationSource: durationSource,
  status: status,
  notes: 'Steady tempo.',
);

class _FakeSessionRepository implements WorkoutSessionRepository {
  _FakeSessionRepository({required this.session, this.exercises = const []});

  WorkoutSession session;
  final List<WorkoutSessionExercise> exercises;

  @override
  Future<WorkoutResult<WorkoutSession>> logManualExercise(
    WorkoutManualExerciseDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession>> logManualTemplate(
    WorkoutManualTemplateDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<void>> deleteManualExercise(String sessionId) async =>
      const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession>> startSession({
    String? templateId,
    String? name,
  }) async => WorkoutSuccess(session);

  @override
  Future<WorkoutResult<WorkoutSession?>> activeSession() async =>
      WorkoutSuccess(
        session.status == WorkoutSessionStatus.unfinished ? session : null,
      );

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String id) async =>
      WorkoutSuccess(session.id == id ? session : null);

  @override
  Future<WorkoutResult<WorkoutSession>> updateSession(
    String id, {
    required String name,
    required String? notes,
  }) async => WorkoutSuccess(session);

  @override
  Future<WorkoutResult<WorkoutSession>> completeSession(
    String id, {
    int? recordedDurationSeconds,
    WorkoutDurationSource durationSource = WorkoutDurationSource.none,
  }) async {
    session = _buildSession(
      status: WorkoutSessionStatus.completed,
      startedAt: session.startedAt,
      completedAt: session.startedAt.add(
        Duration(seconds: recordedDurationSeconds ?? 1800),
      ),
      recordedDurationSeconds: recordedDurationSeconds ?? 1800,
      durationSource: durationSource,
    );
    return WorkoutSuccess(session);
  }

  @override
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id) async {
    session = _buildSession(
      status: WorkoutSessionStatus.abandoned,
      startedAt: session.startedAt,
    );
    return WorkoutSuccess(session);
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  ) async => WorkoutSuccess(exercises);

  @override
  Future<WorkoutResult<WorkoutSessionExercise>> addExercise(
    String sessionId,
    WorkoutSessionExerciseDraft draft,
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
  ) async => WorkoutSuccess(exercises);
}

class _FakeSetRepository implements WorkoutSetRepository {
  _FakeSetRepository({this.setsByExercise = const {}});

  final Map<String, List<WorkoutSet>> setsByExercise;

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async => WorkoutSuccess(setsByExercise[sessionExerciseId] ?? const []);

  @override
  Future<WorkoutResult<WorkoutSet>> saveSet(
    String sessionExerciseId,
    WorkoutSetDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<void>> deleteSet(String id) async =>
      const WorkoutSuccess(null);
}

Widget _wrap({
  required ThemeData theme,
  required Widget child,
  MediaQueryData? mediaQueryData,
  bool ambientEnabled = true,
  bool? reducedMotion,
}) {
  final scoped = FitTrackMotionScope(
    config: FitTrackMotionConfig(
      ambientEnabled: ambientEnabled,
      reducedMotion: reducedMotion,
    ),
    child: child,
  );
  return MaterialApp(
    theme: theme,
    home: mediaQueryData == null
        ? scoped
        : MediaQuery(data: mediaQueryData, child: scoped),
  );
}

void main() {
  const exerciseRepository = LocalExerciseRepository();
  final builtIn = exerciseRepository.getAllBuiltInExercises().first;

  WorkoutSessionExercise sampleExercise() => WorkoutSessionExercise(
    id: _exerciseRowId,
    sessionId: _sessionId,
    exercise: WorkoutExerciseReference(exerciseId: builtIn.id, isCustom: false),
    order: 1,
    plannedSets: 3,
    targetRepetitions: 10,
    targetWeightKg: 60,
  );

  WorkoutSet sampleSet() => WorkoutSet(
    id: _setId,
    ownerId: _ownerId,
    sessionExerciseId: _exerciseRowId,
    setNumber: 1,
    repetitions: 10,
    weightKg: 60,
    isCompleted: true,
    createdAt: _referenceTime,
    updatedAt: _referenceTime,
  );

  group('ActiveWorkoutPage ambient animations', () {
    testWidgets(
      'active session shares one controller across Style D heart-rate rings and Style A energy pulse in light and dark themes while keeping exercise cards static',
      (tester) async {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final brand = theme.extension<AppBrandColors>()!;
          final session = _buildSession();
          final sessions = _FakeSessionRepository(
            session: session,
            exercises: [sampleExercise()],
          );
          final sets = _FakeSetRepository(
            setsByExercise: {
              _exerciseRowId: [sampleSet()],
            },
          );

          await tester.pumpWidget(
            _wrap(
              theme: theme,
              child: ActiveWorkoutPage(
                session: session,
                sessionRepository: sessions,
                setRepository: sets,
                exerciseRepository: exerciseRepository,
              ),
            ),
          );
          await _pumpSettleSafe(tester);

          final backdropKey = const Key(
            'active_workout_header_motion_backdrop',
          );
          final backdropFinder = find.byKey(backdropKey);
          expect(
            find.byKey(const Key('active_workout_motion_host')),
            findsOneWidget,
          );
          expect(find.byType(AmbientMotionHost), findsOneWidget);
          expect(backdropFinder, findsOneWidget);

          final header = tester.widget<Container>(
            find.byKey(const Key('active_workout_status_header')),
          );
          expect(header.color, brand.surface);

          final rings = tester.widget<FitTrackHeartRateRings>(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(FitTrackHeartRateRings),
            ),
          );
          final pulse = tester.widget<FitTrackEnergyPulse>(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(FitTrackEnergyPulse),
            ),
          );
          final controller = _controllerOfBackdrop(tester, backdropKey);
          expect(identical(rings.progress, controller.progress), isTrue);
          expect(identical(pulse.progress, controller.progress), isTrue);
          expect(controller.isAnimating, isTrue);

          // Decorative layer blocks pointer hits and excludes semantics.
          expect(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(IgnorePointer),
            ),
            findsAtLeastNWidgets(1),
          );
          expect(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(ExcludeSemantics),
            ),
            findsAtLeastNWidgets(1),
          );

          // Exercise cards stay completely static.
          final exerciseCard = find.byKey(
            const Key('active_exercise_$_exerciseRowId'),
          );
          await tester.scrollUntilVisible(
            exerciseCard,
            200,
            scrollable: find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await _pumpSettleSafe(tester);
          expect(
            find.descendant(
              of: exerciseCard,
              matching: find.byType(FitTrackHeartRateRings),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: exerciseCard,
              matching: find.byType(FitTrackEnergyPulse),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'completed session uses restrained semantic success accent and abandoned session disables ambient motion',
      (tester) async {
        final semantic = AppTheme.light.extension<AppSemanticColors>()!;
        final completed = _buildSession(
          status: WorkoutSessionStatus.completed,
          completedAt: _referenceTime.add(const Duration(minutes: 30)),
          recordedDurationSeconds: 1800,
          durationSource: WorkoutDurationSource.activeTimer,
        );
        await tester.pumpWidget(
          _wrap(
            theme: AppTheme.light,
            child: ActiveWorkoutPage(
              key: const ValueKey('completed_session'),
              session: completed,
              sessionRepository: _FakeSessionRepository(session: completed),
              setRepository: _FakeSetRepository(),
              exerciseRepository: exerciseRepository,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final backdrop = tester.widget<FitTrackAmbientBackdrop>(
          find.byKey(const Key('active_workout_header_motion_backdrop')),
        );
        expect(backdrop.accentColor, semantic.success);
        expect(backdrop.intensity, lessThan(0.5));
        expect(backdrop.enabled, isTrue);
        expect(
          tester
              .widget<Container>(
                find.byKey(const Key('active_workout_status_header')),
              )
              .color,
          semantic.successContainer,
        );

        final abandoned = _buildSession(status: WorkoutSessionStatus.abandoned);
        await tester.pumpWidget(
          _wrap(
            theme: AppTheme.light,
            child: ActiveWorkoutPage(
              key: const ValueKey('abandoned_session'),
              session: abandoned,
              sessionRepository: _FakeSessionRepository(session: abandoned),
              setRepository: _FakeSetRepository(),
              exerciseRepository: exerciseRepository,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final abandonedController = _controllerOfBackdrop(
          tester,
          const Key('active_workout_header_motion_backdrop'),
        );
        expect(abandonedController.isEnabled, isFalse);
        expect(abandonedController.isAnimating, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'elapsed timer runs independently of ambient motion, respects reduced motion/visibility/lifecycle, and disposes cleanly',
      (tester) async {
        addTearDown(() {
          switch (tester.binding.lifecycleState) {
            case AppLifecycleState.paused:
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.hidden,
              );
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.inactive,
              );
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
            case AppLifecycleState.hidden:
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.inactive,
              );
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
            case AppLifecycleState.inactive:
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
            case AppLifecycleState.detached:
            case AppLifecycleState.resumed:
            case null:
              break;
          }
        });

        final session = _buildSession(
          startedAt: DateTime.now().toUtc().subtract(
            const Duration(seconds: 65),
          ),
        );
        final sessions = _FakeSessionRepository(session: session);
        final sets = _FakeSetRepository();

        // With ambient motion disabled via reduced motion, timer text still renders accurately.
        await tester.pumpWidget(
          _wrap(
            theme: AppTheme.dark,
            mediaQueryData: const MediaQueryData(disableAnimations: true),
            child: ActiveWorkoutPage(
              session: session,
              sessionRepository: sessions,
              setRepository: sets,
              exerciseRepository: exerciseRepository,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final reducedController = _controllerOfBackdrop(
          tester,
          const Key('active_workout_header_motion_backdrop'),
        );
        expect(reducedController.isReducedMotion, isTrue);
        expect(reducedController.isAnimating, isFalse);
        expect(
          reducedController.value,
          FitTrackMotion.reducedMotionStaticProgress,
        );
        expect(find.textContaining('Elapsed '), findsOneWidget);

        // Normal mode: pause/resume via visible gate, lifecycle, and route coverage.
        await tester.pumpWidget(
          _wrap(
            theme: AppTheme.dark,
            child: ActiveWorkoutPage(
              session: session,
              sessionRepository: sessions,
              setRepository: sets,
              exerciseRepository: exerciseRepository,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final controller = _controllerOfBackdrop(
          tester,
          const Key('active_workout_header_motion_backdrop'),
        );
        expect(controller.isAnimating, isTrue);

        // Updating visible to false pauses ticking without recreating controller.
        await tester.pumpWidget(
          _wrap(
            theme: AppTheme.dark,
            child: ActiveWorkoutPage(
              visible: false,
              session: session,
              sessionRepository: sessions,
              setRepository: sets,
              exerciseRepository: exerciseRepository,
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(controller.isAnimating, isFalse);
        expect(controller.isVisible, isFalse);

        await tester.pumpWidget(
          _wrap(
            theme: AppTheme.dark,
            child: ActiveWorkoutPage(
              visible: true,
              session: session,
              sessionRepository: sessions,
              setRepository: sets,
              exerciseRepository: exerciseRepository,
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(
          identical(
            controller,
            _controllerOfBackdrop(
              tester,
              const Key('active_workout_header_motion_backdrop'),
            ),
          ),
          isTrue,
        );
        expect(controller.isAnimating, isTrue);

        // App lifecycle pause/resume.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(controller.isAnimating, isFalse);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(controller.isAnimating, isTrue);

        // Unmounting disposes controller safely.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(controller.isDisposed, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'survives 320x640 with 2.0x text scale without overflow and keeps workout name input intact across frames',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);

        final session = _buildSession();
        await tester.pumpWidget(
          _wrap(
            theme: AppTheme.dark,
            mediaQueryData: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(2.0),
            ),
            child: ActiveWorkoutPage(
              session: session,
              sessionRepository: _FakeSessionRepository(session: session),
              setRepository: _FakeSetRepository(),
              exerciseRepository: exerciseRepository,
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final nameField = find.widgetWithText(TextField, 'Workout name');
        final textControllerBefore = tester
            .widget<TextField>(nameField)
            .controller;
        final motionController = _controllerOfBackdrop(
          tester,
          const Key('active_workout_header_motion_backdrop'),
        );
        final valueBefore = motionController.value;
        await tester.pump(const Duration(milliseconds: 500));
        expect(motionController.value, isNot(equals(valueBefore)));
        expect(
          identical(
            tester.widget<TextField>(nameField).controller,
            textControllerBefore,
          ),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
